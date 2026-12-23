import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';

import '../../controllers/output_client.dart';
import '../../core/fonts.dart';
import '../../widgets/lower_third_view.dart';
import '../../widgets/slide_view.dart';
import '../../services/ndi.dart';

/// The NDI output window: draws the main output and the see-through lower third at 1920 × 1080 and sends
/// both as NDI sources ("SoleXpro Main" and "SoleXpro Lower Third"), for vMix, OBS (DistroAV) and Qudroid.
/// The window itself is a small monitor of what is being sent.
class NdiOutputScreen extends StatefulWidget {
  const NdiOutputScreen({super.key});

  /// The names on the network; receivers show them as "COMPUTER (SoleXpro Main)".
  static const String mainName = 'SoleXpro Main';
  static const String lowerName = 'SoleXpro Lower Third';
  static const int fps = 30;

  @override
  State<NdiOutputScreen> createState() => _NdiOutputScreenState();
}

class _Feed {
  _Feed(this.label, this.sender);

  final String label;
  final NdiSender? sender;
  final GlobalKey key = GlobalKey();
  DateTime lastSent = DateTime(0);

  /// Frames are drawn and sent until this time; after it the last frame is repeated (a still page).
  DateTime liveUntil = DateTime.now().add(const Duration(seconds: 2));
}

class _NdiOutputScreenState extends State<NdiOutputScreen> {
  final c = Get.find<OutputClient>();
  late final _Feed _main = _Feed('MAIN', NdiSender.create(NdiOutputScreen.mainName));
  late final _Feed _lower = _Feed('LOWER THIRD', NdiSender.create(NdiOutputScreen.lowerName));
  Timer? _timer;
  Worker? _watch;
  Worker? _watchCaption;
  Worker? _watchStream;
  bool _busy = false;
  int _frames = 0;
  int _fps = 0;
  int _viewers = 0;
  DateTime _second = DateTime.now();
  final Stopwatch _cost = Stopwatch();
  int _costMs = 0;

  @override
  void initState() {
    super.initState();
    stdout.writeln(NdiSender.available ? 'NDI: sending "${NdiOutputScreen.mainName}" and "${NdiOutputScreen.lowerName}"' : 'NDI: ${NdiSender.problem}');
    // The lower third only moves for a moment after each change; in between its last frame is repeated.
    _watch = ever(c.live, (_) => _lower.liveUntil = DateTime.now().add(const Duration(milliseconds: 900)));
    _watchCaption = ever(c.caption, (_) => _lower.liveUntil = DateTime.now().add(const Duration(milliseconds: 900)));
    _watchStream = ever(c.extras, (_) => _lower.liveUntil = DateTime.now().add(const Duration(milliseconds: 900)));
    _timer = Timer.periodic(const Duration(microseconds: 1000000 ~/ NdiOutputScreen.fps), (_) => _tick());
  }

  DateTime _busySince = DateTime(0);

  Future<void> _tick() async {
    if (_busy) {
      // A read-back that never finishes must not stop the output for good.
      if (DateTime.now().difference(_busySince).inSeconds < 2) return;
      stdout.writeln('NDI: a frame took too long; carrying on');
    }
    _busySince = DateTime.now();
    _busy = true;
    _cost
      ..reset()
      ..start();
    try {
      // Keep frames coming even while the window is covered.
      WidgetsBinding.instance.scheduleFrame();
      await _send(_main, always: true);
      await _send(_lower);
      _frames++;
    } catch (e) {
      stdout.writeln('NDI frame failed: $e');
    } finally {
      _busy = false;
      _costMs = _cost.elapsedMilliseconds;
    }
    final now = DateTime.now();
    if (now.difference(_second).inMilliseconds >= 1000) {
      _second = now;
      final viewers = (_main.sender?.connections ?? 0) + (_lower.sender?.connections ?? 0);
      if (now.second % 10 == 0) stdout.writeln('NDI: $_frames fps, ${_costMs}ms a frame, $viewers receiving');
      if (mounted && (_fps != _frames || viewers != _viewers)) setState(() {
          _fps = _frames;
          _viewers = viewers;
        });
      _frames = 0;
    }
  }

  Future<void> _send(_Feed f, {bool always = false}) async {
    final sender = f.sender;
    if (sender == null) return;
    final now = DateTime.now();
    if (!always && now.isAfter(f.liveUntil)) {
      // A still page: repeat the last frame a few times a second so receivers keep it.
      if (now.difference(f.lastSent).inMilliseconds >= 200) {
        sender.repeat();
        f.lastSent = now;
      }
      return;
    }
    final box = f.key.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || box.layer == null) return; // not drawn yet
    final ui.Image img = await box.toImage(pixelRatio: 1.0);
    try {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      if (bytes != null) sender.send(bytes, img.width, img.height, fpsN: NdiOutputScreen.fps);
      f.lastSent = now;
    } finally {
      img.dispose();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _watch?.dispose();
    _watchCaption?.dispose();
    _watchStream?.dispose();
    _main.sender?.dispose();
    _lower.sender?.dispose();
    super.dispose();
  }

  Widget _page(_Feed f, Widget child, {required bool seeThrough}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.label, style: AppFonts.label(Colors.white54, size: 11)),
          const SizedBox(height: 4),
          AspectRatio(
            aspectRatio: 16 / 9,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white24),
                // A checkerboard behind the see-through page, as in graphics software.
                color: seeThrough ? const Color(0xFF3A3A3A) : Colors.black,
              ),
              child: Stack(fit: StackFit.expand, children: [
                if (seeThrough) const _Checker(),
                FittedBox(
                  fit: BoxFit.contain,
                  child: RepaintBoundary(
                    key: f.key,
                    child: SizedBox(width: 1920, height: 1080, child: child),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final ok = NdiSender.available;
    return Scaffold(
      backgroundColor: const Color(0xFF101418),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.circle, size: 10, color: ok ? (_viewers > 0 ? Colors.greenAccent : Colors.amber) : Colors.redAccent),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                ok
                    ? 'NDI: "${NdiOutputScreen.mainName}" and "${NdiOutputScreen.lowerName}" · $_fps fps · ${_viewers == 0 ? 'no receivers yet' : '$_viewers receiving'}'
                    : NdiSender.problem,
                style: AppFonts.label(Colors.white70, size: 12),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (ok) Text('${_costMs}ms', style: AppFonts.label(Colors.white30, size: 11)),
          ]),
          const SizedBox(height: 12),
          Obx(() {
            final l = c.live.value;
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // The video's sound comes from the main output window, so NDI's copy is silent.
              _page(_main, ColoredBox(color: Colors.black, child: c.connected.value ? SlideView(state: l, playVideo: true, forceMute: true) : null),
                  seeThrough: false),
              const SizedBox(width: 12),
              _page(_lower, Material(type: MaterialType.transparency, child: LowerThirdView(
                    state: l,
                    stream: c.extras['stream'] is Map ? Map<String, dynamic>.from(c.extras['stream'] as Map) : const {},
                    caption: Map<String, dynamic>.of(c.caption),
                  )), seeThrough: true),
            ]);
          }),
          const Spacer(),
          Text('Keep this window open while streaming. Minimising it is fine.', style: AppFonts.label(Colors.white30, size: 11)),
        ]),
      ),
    );
  }
}

class _Checker extends StatelessWidget {
  const _Checker();

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _CheckerPainter());
}

class _CheckerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF555555);
    const s = 10.0;
    for (var y = 0.0; y < size.height; y += s) {
      for (var x = ((y / s).floor().isEven ? 0.0 : s); x < size.width; x += 2 * s) {
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), p);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter old) => false;
}
