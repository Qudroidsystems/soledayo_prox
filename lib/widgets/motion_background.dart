import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/motion_templates.dart';
import 'motion_template_view.dart';

/// Built-in moving backgrounds for worship, drawn live by the graphics card (no video files needed):
/// soft light, particles, rays, bokeh, aurora, stars, waves and embers. Slow and calm, so the words
/// stay readable. Chosen as the live background ('motion:3') or in a theme.
class MotionBackgrounds {
  MotionBackgrounds._();

  static const names = [
    'Flowing light',
    'Golden particles',
    'Light rays',
    'Bokeh',
    'Aurora',
    'Starfield',
    'Ocean waves',
    'Embers',
    // From the motion templates (index 8 on): the same moving backgrounds, without the words.
    'Celebration confetti',
    'Glory rays',
    'Rising gold',
    'Halo rings',
    'Night sky',
    'Flowing lines',
    'Soft glow',
    'Crimson rays',
  ];

  /// Index 8 on: a motion template's background (its style and colours).
  static const templateStyles = [
    (MotionStyle.confetti, 6),
    (MotionStyle.rays, 2),
    (MotionStyle.particles, 0),
    (MotionStyle.rings, 1),
    (MotionStyle.stars, 5),
    (MotionStyle.waves, 1),
    (MotionStyle.glow, 3),
    (MotionStyle.rays, 4),
  ];
  static const firstTemplate = 8;

  /// "motion:3" → 3, anything else → null.
  static int? indexOf(String bg) => bg.startsWith('motion:') ? int.tryParse(bg.substring(7)) : null;

  static String nameOf(String bg) {
    final i = indexOf(bg);
    return i == null ? bg : names[i.clamp(0, names.length - 1)];
  }
}

class MotionBackground extends StatefulWidget {
  const MotionBackground({super.key, required this.index, this.still = false});

  final int index;

  /// Thumbnails: one still frame.
  final bool still;

  @override
  State<MotionBackground> createState() => _MotionBackgroundState();
}

class _MotionBackgroundState extends State<MotionBackground> with SingleTickerProviderStateMixin {
  // One slow loop of two minutes; every style is drawn from this one clock.
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 120));
    if (widget.still) {
      _c.value = 0.137;
    } else {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.index.clamp(0, MotionBackgrounds.names.length - 1);
    if (i >= MotionBackgrounds.firstTemplate) {
      final (style, palette) = MotionBackgrounds.templateStyles[i - MotionBackgrounds.firstTemplate];
      return RepaintBoundary(child: _TemplateBackground(style: style, palette: MotionPalette.at(palette), still: widget.still));
    }
    return RepaintBoundary(
      child: CustomPaint(
        painter: _MotionPainter(i, _c),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _MotionPainter extends CustomPainter {
  _MotionPainter(this.style, this.clock) : super(repaint: clock);

  final int style;
  final Animation<double> clock;

  // Fixed "random" numbers, the same on every screen.
  static final List<double> _r = List.generate(400, (i) {
    final x = math.sin(i * 12.9898 + 78.233) * 43758.5453;
    return x - x.floorToDouble();
  });

  double r(int i) => _r[i % _r.length];

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * 120; // seconds
    final w = size.width, h = size.height;
    switch (style) {
      case 0:
        _flowing(canvas, size, t, const [Color(0xFF0B1030), Color(0xFF3A2A7A), Color(0xFF1F5F8B), Color(0xFF6B2F6B)]);
      case 1:
        canvas.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF140C02), Color(0xFF2A1A06)]).createShader(Offset.zero & size));
        _particles(canvas, size, t, 90, const Color(0xFFFFC14D), rise: true);
      case 2:
        _rays(canvas, size, t);
      case 3:
        canvas.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(colors: [Color(0xFF0E1A2B), Color(0xFF1B2A4A)]).createShader(Offset.zero & size));
        for (var i = 0; i < 26; i++) {
          final rad = (0.04 + 0.1 * r(i * 3)) * h;
          final x = (r(i) * w + math.sin(t * 0.05 + i) * w * 0.05) % w;
          final y = (r(i + 50) * h + math.cos(t * 0.04 + i * 2) * h * 0.06) % h;
          final hue = [const Color(0xFF4FC3F7), const Color(0xFFB98CFF), const Color(0xFFFFC14D)][i % 3];
          final a = 0.08 + 0.12 * (0.5 + 0.5 * math.sin(t * 0.3 + i));
          canvas.drawCircle(Offset(x, y), rad, Paint()..shader = RadialGradient(colors: [hue.withValues(alpha: a), hue.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset(x, y), radius: rad)));
        }
      case 4:
        canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF04101A));
        for (var band = 0; band < 3; band++) {
          final path = Path()..moveTo(0, h);
          for (var x = 0.0; x <= w; x += w / 60) {
            final y = h * (0.35 + band * 0.12) + math.sin(x / w * 4 + t * 0.12 + band) * h * 0.08 + math.sin(x / w * 9 - t * 0.07) * h * 0.03;
            path.lineTo(x, y);
          }
          path
            ..lineTo(w, h)
            ..close();
          final c = [const Color(0xFF2EE6A8), const Color(0xFF2B9BD8), const Color(0xFF8E5BE8)][band];
          canvas.drawPath(path, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.35), c.withValues(alpha: 0)]).createShader(Offset.zero & size));
        }
      case 5:
        canvas.drawRect(Offset.zero & size, Paint()..shader = const RadialGradient(radius: 1.2, colors: [Color(0xFF0D1633), Color(0xFF020409)]).createShader(Offset.zero & size));
        for (var i = 0; i < 220; i++) {
          final x = (r(i) * w + t * (2 + r(i + 1) * 6)) % w;
          final y = r(i + 200) * h;
          final tw = 0.4 + 0.6 * (0.5 + 0.5 * math.sin(t * (0.8 + r(i + 5) * 2) + i));
          canvas.drawCircle(Offset(x, y), 0.6 + r(i + 9) * 1.8 * (h / 1080), Paint()..color = Colors.white.withValues(alpha: 0.7 * tw));
        }
      case 6:
        canvas.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF06233A), Color(0xFF021019)]).createShader(Offset.zero & size));
        for (var layer = 0; layer < 5; layer++) {
          final base = h * (0.45 + layer * 0.11);
          final path = Path()..moveTo(0, h);
          for (var x = 0.0; x <= w; x += w / 80) {
            path.lineTo(x, base + math.sin(x / w * (3 + layer) * math.pi + t * (0.25 + layer * 0.05)) * h * 0.025);
          }
          path
            ..lineTo(w, h)
            ..close();
          canvas.drawPath(path, Paint()..color = const Color(0xFF1C6FA8).withValues(alpha: 0.12 + layer * 0.05));
        }
      default:
        canvas.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xFF2A0B06), Color(0xFF0A0303)]).createShader(Offset.zero & size));
        _particles(canvas, size, t, 70, const Color(0xFFFF7A2F), rise: true, fast: true);
    }
  }

  /// Large soft blobs of colour drifting slowly over each other.
  void _flowing(Canvas canvas, Size size, double t, List<Color> c) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = c[0]);
    for (var i = 1; i < c.length; i++) {
      final x = w * (0.5 + 0.38 * math.sin(t * 0.04 * i + i));
      final y = h * (0.5 + 0.34 * math.cos(t * 0.035 * i + i * 2));
      final rad = math.max(w, h) * (0.45 + 0.1 * math.sin(t * 0.05 + i));
      canvas.drawCircle(Offset(x, y), rad,
          Paint()..shader = RadialGradient(colors: [c[i].withValues(alpha: 0.55), c[i].withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset(x, y), radius: rad)));
    }
  }

  /// Glowing dots floating upward (particles, embers).
  void _particles(Canvas canvas, Size size, double t, int n, Color color, {bool rise = true, bool fast = false}) {
    final w = size.width, h = size.height;
    final scale = h / 1080;
    for (var i = 0; i < n; i++) {
      final speed = (fast ? 40 : 18) + r(i + 3) * (fast ? 60 : 30);
      final y = h - ((r(i + 100) * h + t * speed * scale) % (h * 1.1));
      final x = r(i) * w + math.sin(t * 0.3 + i) * 30 * scale;
      final rad = (2 + r(i + 7) * (fast ? 4 : 7)) * scale;
      final a = 0.25 + 0.55 * (0.5 + 0.5 * math.sin(t * 0.7 + i * 1.3));
      final glow = rad * 5;
      canvas.drawCircle(Offset(x, y), glow, Paint()..shader = RadialGradient(colors: [color.withValues(alpha: a * 0.35), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset(x, y), radius: glow)));
      canvas.drawCircle(Offset(x, y), rad, Paint()..color = color.withValues(alpha: a));
    }
  }

  /// Soft beams of light from above, turning slowly.
  void _rays(Canvas canvas, Size size, double t) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1B2A4A), Color(0xFF070B14)]).createShader(Offset.zero & size));
    final origin = Offset(w * 0.5, -h * 0.2);
    for (var i = 0; i < 9; i++) {
      final angle = math.pi / 2 + (i - 4) * 0.16 + math.sin(t * 0.05 + i) * 0.05;
      final spread = 0.05 + 0.03 * r(i);
      final len = h * 1.6;
      final path = Path()
        ..moveTo(origin.dx, origin.dy)
        ..lineTo(origin.dx + math.cos(angle - spread) * len, origin.dy + math.sin(angle - spread) * len)
        ..lineTo(origin.dx + math.cos(angle + spread) * len, origin.dy + math.sin(angle + spread) * len)
        ..close();
      final a = 0.05 + 0.07 * (0.5 + 0.5 * math.sin(t * 0.2 + i * 1.7));
      canvas.drawPath(
        path,
        Paint()..shader = RadialGradient(center: const Alignment(0, -1.4), radius: 1.6, colors: [const Color(0xFFFFF1C9).withValues(alpha: a * 2), const Color(0xFFFFF1C9).withValues(alpha: 0)]).createShader(Offset.zero & size),
      );
    }
  }

  @override
  bool shouldRepaint(_MotionPainter old) => old.style != style;
}

/// A motion template's background on its own (behind songs and scripture), on a clock that never jumps.
class _TemplateBackground extends StatefulWidget {
  const _TemplateBackground({required this.style, required this.palette, required this.still});

  final MotionStyle style;
  final MotionPalette palette;
  final bool still;

  @override
  State<_TemplateBackground> createState() => _TemplateBackgroundState();
}

class _TemplateBackgroundState extends State<_TemplateBackground> with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  double _t = 30;

  @override
  void initState() {
    super.initState();
    if (!widget.still) _ticker = createTicker((e) => setState(() => _t = 30 + e.inMicroseconds / 1e6))..start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: MotionStylePainter(widget.style, widget.palette, _t), child: const SizedBox.expand());
}
