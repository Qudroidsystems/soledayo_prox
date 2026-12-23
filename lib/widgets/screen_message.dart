import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Looks for messages on the main screen.
class ScreenMessages {
  ScreenMessages._();

  static const styles = {'ticker': 'Scrolling ticker', 'banner': 'Banner', 'alert': 'Alert in the middle'};

  /// id → (accent, label)
  static const colors = <String, (int, String)>{
    'gold': (0xFFE8B04B, 'Gold'),
    'red': (0xFFE53935, 'Red'),
    'blue': (0xFF29B6F6, 'Blue'),
    'green': (0xFF43D17A, 'Green'),
    'purple': (0xFF9C7BFF, 'Purple'),
    'white': (0xFFFFFFFF, 'White'),
  };

  static Color accent(String id) => Color((colors[id] ?? colors['gold']!).$1);

  /// Scrolling speed in canvas pixels per second (1 slow, 2 normal, 3 fast).
  static double speed(int s) => switch (s) { 1 => 110.0, 3 => 300.0, _ => 190.0 };
}

/// A message for the congregation over whatever is on the screen (parking, a child's parent,
/// a notice), drawn on the 1920 × 1080 page. It slides in, scrolls or holds, and slides away.
class ScreenMessageLayer extends StatefulWidget {
  const ScreenMessageLayer({
    super.key,
    required this.text,
    this.style = 'ticker',
    this.color = 'gold',
    this.label = '',
    this.speed = 2,
    this.id = 0,
    this.animate = true,
  });

  final String text;
  final String style;
  final String color;
  final String label;
  final int speed;
  final int id;

  /// Thumbnails and previews: drawn still.
  final bool animate;

  @override
  State<ScreenMessageLayer> createState() => _ScreenMessageLayerState();
}

class _ScreenMessageLayerState extends State<ScreenMessageLayer> with TickerProviderStateMixin {
  late final AnimationController _show; // in and out
  late final Ticker _ticker; // the scrolling
  Duration _elapsed = Duration.zero;

  // What is drawn (kept while it leaves the screen).
  String _text = '', _style = 'ticker', _color = 'gold', _label = '';
  int _speed = 2;

  @override
  void initState() {
    super.initState();
    _show = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), reverseDuration: const Duration(milliseconds: 600));
    _ticker = createTicker((d) => setState(() => _elapsed = d));
    _take();
    if (_text.isNotEmpty) _enter();
  }

  void _take() {
    _text = widget.text.trim();
    _style = widget.style;
    _color = widget.color;
    _label = widget.label;
    _speed = widget.speed;
  }

  void _enter() {
    _elapsed = Duration.zero;
    if (!widget.animate) {
      _show.value = 1;
      return;
    }
    _show.forward(from: 0);
    if (_ticker.isActive) _ticker.stop();
    if (_style == 'ticker' || _style == 'banner') _ticker.start();
  }

  @override
  void didUpdateWidget(ScreenMessageLayer old) {
    super.didUpdateWidget(old);
    final w = widget;
    if (w.text.trim().isEmpty) {
      if (old.text.trim().isNotEmpty) {
        if (w.animate) {
          _show.reverse().whenComplete(() {
            if (mounted && widget.text.trim().isEmpty) {
              _ticker.stop();
              setState(() => _text = '');
            }
          });
        } else {
          setState(() => _text = '');
        }
      }
      return;
    }
    if (w.id != old.id || w.text != old.text || w.style != old.style) {
      setState(_take);
      _enter();
    } else if (w.color != old.color || w.label != old.label || w.speed != old.speed) {
      setState(_take);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _show.dispose();
    super.dispose();
  }

  double _seg(double a, double b) => Curves.easeOutCubic.transform(((_show.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    if (_text.isEmpty) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _show,
      builder: (context, _) {
        if (_show.value == 0) return const SizedBox.shrink();
        return switch (_style) {
          'alert' => _alert(),
          'banner' => _banner(),
          _ => _tickerBar(),
        };
      },
    );
  }

  Color get _accent => ScreenMessages.accent(_color);
  Color get _onAccent => _color == 'white' || _color == 'gold' ? const Color(0xFF111111) : Colors.white;

  static const _textStyle = TextStyle(color: Colors.white, fontSize: 52, fontWeight: FontWeight.w600, height: 1.2);

  double _textWidth(String t, TextStyle s) {
    final tp = TextPainter(text: TextSpan(text: t, style: s), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    return tp.width;
  }

  /// The words moving right to left without end: they come in from the right edge, and a new copy
  /// follows each one, a gap behind.
  Widget _marquee(double width, double height, TextStyle style, {bool loop = true}) {
    final w = _textWidth(_text, style);
    final gap = math.max(240.0, width * 0.25);
    final speed = ScreenMessages.speed(_speed);
    // Still pictures (thumbnails) and short words in a banner stay put.
    if (!widget.animate || (!loop && w <= width)) {
      return SizedBox(
        width: width,
        height: height,
        child: Align(alignment: loop ? Alignment.centerLeft : Alignment.center, child: Text(_text, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: style)),
      );
    }
    final moved = _elapsed.inMicroseconds / 1e6 * speed;
    final period = w + gap;
    final start = width - moved; // x of the first copy
    final children = <Widget>[];
    // First copy still on screen: k = 0; later ones every [period].
    var k = start + w < 0 ? ((-(start + w)) / period).ceil() : 0;
    for (;; k++) {
      final x = start + k * period;
      if (x > width) break;
      children.add(Positioned(left: x, top: 0, bottom: 0, child: Center(child: Text(_text, maxLines: 1, softWrap: false, style: style))));
      if (!loop) break;
    }
    return SizedBox(width: width, height: height, child: ClipRect(child: Stack(clipBehavior: Clip.hardEdge, children: children)));
  }

  /// A band along the bottom with a label and the words scrolling.
  Widget _tickerBar() {
    final slide = _seg(0, 0.7);
    final labelIn = _seg(0.3, 1);
    const h = 116.0;
    final hasLabel = _label.trim().isNotEmpty;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Transform.translate(
        offset: Offset(0, h * 1.2 * (1 - slide)),
        child: Opacity(
          opacity: slide,
          child: Container(
            height: h,
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [const Color(0xF0101622), const Color(0xF8070A10)]),
              border: Border(top: BorderSide(color: _accent, width: 5)),
              boxShadow: [BoxShadow(color: _accent.withValues(alpha: 0.25), blurRadius: 40, offset: const Offset(0, -6))],
            ),
            child: LayoutBuilder(
              builder: (context, c) => Row(children: [
                if (hasLabel)
                  ClipRect(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: labelIn,
                      child: Container(
                        height: h,
                        padding: const EdgeInsets.symmetric(horizontal: 36),
                        alignment: Alignment.center,
                        color: _accent,
                        child: Text(_label.toUpperCase(), style: TextStyle(color: _onAccent, fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 3)),
                      ),
                    ),
                  ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, cc) => Padding(
                      padding: const EdgeInsets.only(left: 24),
                      child: _marquee(cc.maxWidth - 24, h, _textStyle),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// A band in the lower part that opens from the left; long words scroll through it.
  Widget _banner() {
    final open = _seg(0, 0.6);
    final words = _seg(0.35, 1);
    return Align(
      alignment: const Alignment(0, 0.78),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 120),
        child: ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: open,
            child: Container(
              height: 150,
              decoration: BoxDecoration(
                color: const Color(0xE6101622),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: _accent.withValues(alpha: 0.9), width: 3),
                boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 50)],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 44),
              child: Row(children: [
                Container(width: 14, height: 90, decoration: BoxDecoration(color: _accent, borderRadius: BorderRadius.circular(7))),
                const SizedBox(width: 32),
                Expanded(
                  child: Opacity(
                    opacity: words,
                    child: Transform.translate(
                      offset: Offset(0, 30 * (1 - words)),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (_label.trim().isNotEmpty)
                          Text(_label.toUpperCase(), style: TextStyle(color: _accent, fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 4)),
                        LayoutBuilder(builder: (context, c) => _marquee(c.maxWidth, 68, _textStyle, loop: true)),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// A card in the middle that pops up, the screen behind dimmed (urgent notices).
  Widget _alert() {
    final dim = _seg(0, 0.5);
    final pop = Curves.elasticOut.transform(((_show.value - 0.1) / 0.9).clamp(0.0, 1.0));
    final fade = _seg(0.1, 0.5);
    return Stack(fit: StackFit.expand, children: [
      ColoredBox(color: Colors.black.withValues(alpha: 0.45 * dim)),
      Center(
        child: Opacity(
          opacity: fade,
          child: Transform.scale(
            scale: 0.6 + 0.4 * pop,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1400),
              padding: const EdgeInsets.fromLTRB(70, 56, 70, 60),
              decoration: BoxDecoration(
                color: const Color(0xF2101622),
                borderRadius: BorderRadius.circular(36),
                border: Border.all(color: _accent, width: 5),
                boxShadow: [BoxShadow(color: _accent.withValues(alpha: 0.35), blurRadius: 90, spreadRadius: 6)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_label.trim().isEmpty ? 'NOTICE' : _label.toUpperCase(), style: TextStyle(color: _accent, fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 6)),
                const SizedBox(height: 24),
                Text(_text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w600, height: 1.25)),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }
}
