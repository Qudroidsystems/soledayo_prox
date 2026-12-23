import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart' as wf;
import 'package:webview_windows/webview_windows.dart' as ww;

/// A web page slide's address and how much to zoom it. Kept in the slide's media field as
/// "https://site/page#xpro-zoom=125" so it travels with schedules, packages and joined laptops.
class WebSlide {
  const WebSlide(this.url, {this.zoom = 100});

  final String url;

  /// Percent (50–300).
  final int zoom;

  static final _zoomRe = RegExp(r'#xpro-zoom=(\d{2,3})$');

  static WebSlide parse(String media) {
    final m = _zoomRe.firstMatch(media);
    final url = media.replaceFirst(_zoomRe, '');
    return WebSlide(url, zoom: m == null ? 100 : int.parse(m.group(1)!).clamp(50, 300));
  }

  String get media => zoom == 100 ? url : '$url#xpro-zoom=$zoom';

  /// "www.example.org" for labels.
  String get host => Uri.tryParse(url)?.host ?? url;

  /// A web address as typed ("example.org/give") made into a full one, or null when it is not one.
  static String? normalise(String typed) {
    var t = typed.trim();
    if (t.isEmpty || t.contains(' ')) return null;
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null || (u.scheme != 'https' && u.scheme != 'http') || u.host.isEmpty || !u.host.contains('.') && u.host != 'localhost') return null;
    return u.toString();
  }
}

/// A live web page on an output window (a giving page, a website, a registration form): Safari's engine
/// on a Mac (webview_flutter), Edge WebView2 on Windows (webview_windows). Nobody clicks on a projector,
/// so the page ignores the mouse.
class WebPageLayer extends StatefulWidget {
  const WebPageLayer({super.key, required this.slide});

  final WebSlide slide;

  @override
  State<WebPageLayer> createState() => _WebPageLayerState();
}

class _WebPageLayerState extends State<WebPageLayer> {
  wf.WebViewController? _mac;
  ww.WebviewController? _win;
  String _problem = '';
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(WebPageLayer old) {
    super.didUpdateWidget(old);
    if (old.slide.url != widget.slide.url) {
      _load();
    } else if (old.slide.zoom != widget.slide.zoom) {
      _applyZoom();
    }
  }

  Future<void> _start() async {
    try {
      if (Platform.isMacOS) {
        final c = wf.WebViewController()
          ..setJavaScriptMode(wf.JavaScriptMode.unrestricted)
          ..setNavigationDelegate(wf.NavigationDelegate(
            onPageFinished: (_) => _applyZoom(),
            onWebResourceError: (e) {
              if (e.isForMainFrame ?? true) _fail('The page did not load (${e.description})');
            },
          ));
        _mac = c;
        setState(() => _ready = true);
        await _load();
      } else if (Platform.isWindows) {
        if (await ww.WebviewController.getWebViewVersion() == null) {
          _fail('Showing web pages needs Microsoft Edge WebView2: install it from microsoft.com/edge/webview2');
          return;
        }
        final c = ww.WebviewController();
        _win = c;
        await c.initialize();
        await c.setBackgroundColor(Colors.black);
        c.loadingState.listen((s) {
          if (s == ww.LoadingState.navigationCompleted) _applyZoom();
        });
        if (!mounted) return;
        setState(() => _ready = true);
        await _load();
      } else {
        _fail('Web pages show on Mac and Windows.');
      }
    } catch (e) {
      _fail('The web page could not open: $e');
    }
  }

  Future<void> _load() async {
    final url = widget.slide.url;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      _fail('Not a web address: $url');
      return;
    }
    if (mounted && _problem.isNotEmpty) setState(() => _problem = '');
    try {
      if (_mac != null) await _mac!.loadRequest(uri);
      if (_win != null) await _win!.loadUrl(url);
    } catch (e) {
      _fail('The page did not load: $e');
    }
  }

  Future<void> _applyZoom() async {
    final z = widget.slide.zoom / 100;
    try {
      if (_win != null) await _win!.setZoomFactor(z);
      if (_mac != null) await _mac!.runJavaScript("document.documentElement.style.zoom='$z';");
    } catch (_) {}
  }

  void _fail(String why) {
    if (mounted) setState(() => _problem = why);
  }

  @override
  void dispose() {
    _win?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_problem.isNotEmpty) return WebPageCard(slide: widget.slide, note: _problem);
    if (!_ready) return WebPageCard(slide: widget.slide, note: 'Opening…');
    final Widget page = _mac != null ? wf.WebViewWidget(controller: _mac!) : ww.Webview(_win!);
    return ColoredBox(color: Colors.black, child: IgnorePointer(child: page));
  }
}

/// What a web page slide looks like where the page itself is not opened (thumbnails, the operator's
/// preview), or when it cannot open.
class WebPageCard extends StatelessWidget {
  const WebPageCard({super.key, required this.slide, this.note = ''});

  final WebSlide slide;
  final String note;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF0E1A2B), Color(0xFF1B2E4A)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
      child: Center(
        child: FittedBox(
          child: Padding(
            padding: const EdgeInsets.all(40),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.public_rounded, color: Colors.white70, size: 110),
              const SizedBox(height: 16),
              Text(slide.host, style: const TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w700)),
              if (slide.zoom != 100) Text('${slide.zoom}%', style: const TextStyle(color: Colors.white54, fontSize: 26)),
              if (note.isNotEmpty) ...[
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Text(note, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 26)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
