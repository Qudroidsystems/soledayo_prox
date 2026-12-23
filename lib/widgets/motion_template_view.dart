import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/fonts.dart';
import '../data/motion_templates.dart';

/// A motion template playing: the words come in, then the background keeps moving. Live on the output
/// windows; [still] shows one settled frame (thumbnails, the operator's preview).
class MotionTemplateView extends StatefulWidget {
  const MotionTemplateView({super.key, required this.spec, this.still = false, this.demoClock = false});

  final MotionSpec spec;
  final bool still;

  /// Countdowns run from 5:00 (galleries, previews) instead of to the real start time.
  final bool demoClock;

  @override
  State<MotionTemplateView> createState() => _MotionTemplateViewState();
}

class _MotionTemplateViewState extends State<MotionTemplateView> with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  double _t = 0;

  @override
  void initState() {
    super.initState();
    if (widget.still) {
      _t = 4.2;
    } else {
      _ticker = createTicker((e) => setState(() => _t = e.inMicroseconds / 1e6))..start();
    }
  }

  @override
  void didUpdateWidget(MotionTemplateView old) {
    super.didUpdateWidget(old);
    // A different template or different words: play the entrance again.
    if (!widget.still && (old.spec.media != widget.spec.media)) {
      _ticker?.stop();
      _ticker?.start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: MotionTemplateCanvas(spec: widget.spec, t: _t, demoClock: widget.demoClock || widget.still));
}

/// One frame of a motion template at [t] seconds, drawn at 1920×1080 and scaled to fit. Everything is
/// worked out from [t] alone, so a video export can step through the frames one by one.
class MotionTemplateCanvas extends StatelessWidget {
  const MotionTemplateCanvas({super.key, required this.spec, required this.t, this.demoClock = false});

  final MotionSpec spec;
  final double t;
  final bool demoClock;

  static double _ease(double x) => Curves.easeOutCubic.transform(x.clamp(0.0, 1.0));
  static double _p(double t, double start, double length) => _ease((t - start) / length);

  TextStyle _font(String family, double size, FontWeight w, Color c, {double spacing = 0, List<Shadow>? shadows}) =>
      AppFonts.style(family, TextStyle(fontSize: size, fontWeight: w, color: c, letterSpacing: spacing, height: 1.1, shadows: shadows));

  /// Text that fades and rises in from [start].
  Widget _fadeUp(Widget child, double start, {double length = 0.8, double rise = 30}) {
    final e = _p(t, start, length);
    return Opacity(opacity: e, child: Transform.translate(offset: Offset(0, rise * (1 - e)), child: child));
  }

  Widget _title(MotionTemplate tpl, MotionPalette pal) {
    final text = spec.title.trim();
    final len = text.length.clamp(1, 200);
    final size = (len <= 12 ? 164.0 : 164.0 * 12 / len).clamp(80.0, 164.0);
    final glow = t > 2 ? 18 + 10 * math.sin(t * 1.6) : 18.0;
    final style = _font(tpl.font, size, tpl.font == 'Playfair Display' ? FontWeight.w700 : FontWeight.w800, pal.text,
        shadows: [Shadow(color: pal.accent.withValues(alpha: 0.45), blurRadius: glow), const Shadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 4))]);
    switch (tpl.fx) {
      case TitleFx.rise:
        final words = text.split(RegExp(r'\s+'));
        return Wrap(alignment: WrapAlignment.center, spacing: size * 0.28, children: [
          for (var i = 0; i < words.length; i++)
            Builder(builder: (_) {
              final e = _p(t, 0.5 + i * 0.13, 0.75);
              return Opacity(opacity: e, child: Transform.translate(offset: Offset(0, 70 * (1 - e)), child: Text(words[i], style: style)));
            }),
        ]);
      case TitleFx.letters:
        final words = text.split(RegExp(r'\s+'));
        var n = 0;
        return Wrap(alignment: WrapAlignment.center, spacing: size * 0.28, children: [
          for (final w in words)
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (final ch in w.split(''))
                Builder(builder: (_) {
                  final e = _p(t, 0.45 + (n++) * 0.045, 0.55);
                  return Opacity(opacity: e, child: Transform.scale(scale: 0.55 + 0.45 * e, child: Text(ch, style: style)));
                }),
            ]),
        ]);
      case TitleFx.zoom:
        final e = _p(t, 0.4, 1.4);
        return Opacity(
          opacity: e,
          child: Transform.scale(
            scale: 1.22 - 0.22 * e,
            child: Text(text, textAlign: TextAlign.center, style: style.copyWith(letterSpacing: 18 * (1 - e) + 1)),
          ),
        );
      case TitleFx.type:
        final shown = ((t - 0.5) * 16).floor().clamp(0, text.length);
        final cursor = shown < text.length || (t * 2).floor().isEven;
        return Text.rich(
          TextSpan(children: [
            TextSpan(text: text.substring(0, shown)),
            TextSpan(text: '▍', style: TextStyle(color: cursor ? pal.accent : Colors.transparent)),
          ]),
          textAlign: TextAlign.center,
          style: style,
        );
    }
  }

  /// The countdown's digits: to the start time ("10:00" in the extra line), or from 5:00 in previews.
  (String, double) _countdown() {
    Duration left;
    if (demoClock) {
      left = Duration(milliseconds: math.max(0, (300 - t) * 1000).round());
    } else {
      final m = RegExp(r'^\s*(\d{1,2})[:.](\d{2})\s*$').firstMatch(spec.line);
      final now = DateTime.now();
      if (m == null) {
        left = Duration.zero;
      } else {
        var at = DateTime(now.year, now.month, now.day, int.parse(m.group(1)!), int.parse(m.group(2)!));
        if (at.difference(now).inHours < -6) at = at.add(const Duration(days: 1));
        left = at.difference(now);
        if (left.isNegative) left = Duration.zero;
      }
    }
    final s = left.inSeconds;
    final text = s >= 3600 ? '${s ~/ 3600}:${(s % 3600 ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    final frac = (left.inMilliseconds % 60000) / 60000;
    return (s == 0 ? 'Starting now' : text, frac);
  }

  @override
  Widget build(BuildContext context) {
    final tpl = spec.template;
    final pal = MotionPalette.at(spec.palette);
    final isCountdown = tpl.style == MotionStyle.countdown;
    final (clock, minuteFrac) = isCountdown ? _countdown() : ('', 0.0);
    final lineGrow = _p(t, 1.3, 0.9);

    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: 1920,
        height: 1080,
        child: Stack(fit: StackFit.expand, children: [
          CustomPaint(painter: MotionStylePainter(tpl.style, pal, t)),
          if (isCountdown) CustomPaint(painter: _RingPainter(pal, minuteFrac, _p(t, 0.3, 1.2))),
          CustomPaint(painter: _SweepPainter(pal, t)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 150, vertical: 90),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (spec.kicker.trim().isNotEmpty)
                _fadeUp(
                  Text(spec.kicker.trim().toUpperCase(),
                      textAlign: TextAlign.center, style: _font('Poppins', 40, FontWeight.w600, pal.accent, spacing: 4 + 8 * _p(t, 0.2, 1.2))),
                  0.2,
                ),
              const SizedBox(height: 26),
              if (isCountdown) ...[
                _fadeUp(
                  Text(clock,
                      style: _font('Poppins', clock.length > 8 ? 150 : 250, FontWeight.w800, pal.text,
                          shadows: [Shadow(color: pal.accent.withValues(alpha: 0.5), blurRadius: 30)]).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  0.4,
                  rise: 50,
                ),
                const SizedBox(height: 10),
                _fadeUp(Text(spec.title.trim(), textAlign: TextAlign.center, style: _font(tpl.font, 64, FontWeight.w700, pal.text)), 0.9),
              ] else
                _title(tpl, pal),
              const SizedBox(height: 34),
              Container(
                width: 280 * lineGrow,
                height: 5,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  gradient: LinearGradient(colors: [pal.accent.withValues(alpha: 0), pal.accent, pal.accent.withValues(alpha: 0)]),
                ),
              ),
              const SizedBox(height: 34),
              if (spec.subtitle.trim().isNotEmpty)
                _fadeUp(
                  Text(spec.subtitle.trim(), textAlign: TextAlign.center, style: _font('Poppins', 50, FontWeight.w400, pal.text.withValues(alpha: 0.9))),
                  1.6,
                ),
              if (!isCountdown && spec.line.trim().isNotEmpty) ...[
                const SizedBox(height: 30),
                _fadeUp(
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: pal.accent.withValues(alpha: 0.6), width: 2),
                    ),
                    child: Text(spec.line.trim(), textAlign: TextAlign.center, style: _font('Poppins', 48, FontWeight.w600, pal.text)),
                  ),
                  2.0,
                ),
              ],
            ]),
          ),
          if (spec.church.trim().isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 56,
              child: _fadeUp(
                Text(spec.church.trim().toUpperCase(), textAlign: TextAlign.center, style: _font('Poppins', 30, FontWeight.w600, pal.text.withValues(alpha: 0.75), spacing: 6)),
                2.4,
              ),
            ),
        ]),
      ),
    );
  }
}

/// A steady pseudo-random number in 0..1 for item [i], value [k] (the same every frame).
double _rnd(int i, int k) {
  final x = math.sin(i * 127.1 + k * 311.7) * 43758.5453;
  return x - x.floorToDouble();
}

/// The moving background of each style, at [t] seconds (also the template backgrounds behind words).
class MotionStylePainter extends CustomPainter {
  MotionStylePainter(this.style, this.pal, this.t);

  final MotionStyle style;
  final MotionPalette pal;
  final double t;

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final full = Offset.zero & s;
    // Base: the two colours, turning very slowly.
    final ang = t * 0.05;
    c.drawRect(
      full,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(math.cos(ang), math.sin(ang)),
          end: Alignment(-math.cos(ang), -math.sin(ang)),
          colors: [pal.a, pal.b],
        ).createShader(full),
    );
    void blob(Offset at, double r, Color col, double a) => c.drawCircle(
          at,
          r,
          Paint()..shader = RadialGradient(colors: [col.withValues(alpha: a), col.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: at, radius: r)),
        );

    switch (style) {
      case MotionStyle.glow:
      case MotionStyle.countdown:
        for (var i = 0; i < 4; i++) {
          final sp = 0.07 + i * 0.025;
          blob(Offset(w * (0.5 + 0.38 * math.sin(t * sp + i * 1.7)), h * (0.5 + 0.34 * math.cos(t * sp * 1.3 + i))), w * (0.32 + 0.06 * i),
              i.isEven ? pal.accent : pal.a, i.isEven ? 0.20 : 0.35);
        }
      case MotionStyle.particles:
        blob(Offset(w * 0.5, h * 0.62), w * 0.6, pal.accent, 0.12);
        for (var i = 0; i < 110; i++) {
          final speed = 0.02 + _rnd(i, 1) * 0.05;
          final y = (1.1 - ((_rnd(i, 2) + t * speed) % 1.2)) * h;
          final x = w * _rnd(i, 3) + 30 * math.sin(t * 0.6 + i);
          final r = 2 + _rnd(i, 4) * 7;
          final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * (1 + _rnd(i, 5) * 2) + i));
          blob(Offset(x, y), r * 4, pal.accent, 0.10 * tw);
          c.drawCircle(Offset(x, y), r * 0.6, Paint()..color = pal.accent.withValues(alpha: 0.75 * tw));
        }
      case MotionStyle.rays:
        final top = Offset(w * 0.5, -h * 0.15);
        for (var i = 0; i < 14; i++) {
          final a0 = math.pi / 2 + (i - 7) * 0.13 + 0.05 * math.sin(t * 0.25 + i);
          final width = 0.035 + 0.02 * _rnd(i, 1);
          final path = Path()
            ..moveTo(top.dx, top.dy)
            ..lineTo(top.dx + math.cos(a0 - width) * h * 1.6, top.dy + math.sin(a0 - width) * h * 1.6)
            ..lineTo(top.dx + math.cos(a0 + width) * h * 1.6, top.dy + math.sin(a0 + width) * h * 1.6)
            ..close();
          final a = 0.05 + 0.05 * (0.5 + 0.5 * math.sin(t * 0.7 + i * 1.3));
          c.drawPath(
            path,
            Paint()
              ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [pal.accent.withValues(alpha: a * 2), pal.accent.withValues(alpha: 0)])
                  .createShader(full),
          );
        }
        for (var i = 0; i < 60; i++) {
          final x = w * _rnd(i, 7) + 20 * math.sin(t * 0.3 + i);
          final y = h * ((_rnd(i, 8) + t * 0.01 * (1 + _rnd(i, 9))) % 1);
          c.drawCircle(Offset(x, y), 1.5 + 2 * _rnd(i, 6), Paint()..color = Colors.white.withValues(alpha: 0.25 + 0.3 * _rnd(i, 5)));
        }
      case MotionStyle.confetti:
        blob(Offset(w * 0.5, h * 0.5), w * 0.55, pal.accent, 0.10);
        final colors = [pal.accent, Colors.white, const Color(0xFFFF6B9A), const Color(0xFF5CE1E6), const Color(0xFFFFD166), const Color(0xFF9B8CFF)];
        for (var i = 0; i < 130; i++) {
          final fall = 0.06 + _rnd(i, 1) * 0.08;
          final y = (((_rnd(i, 2) + t * fall) % 1.15) - 0.08) * h;
          final x = w * _rnd(i, 3) + 50 * math.sin(t * (0.8 + _rnd(i, 4)) + i);
          c.save();
          c.translate(x, y);
          c.rotate(t * (1 + 3 * _rnd(i, 5)) + i);
          final sw = 10 + 12 * _rnd(i, 6);
          final flip = math.cos(t * (2 + 3 * _rnd(i, 7)) + i).abs();
          c.drawRRect(
            RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: sw, height: sw * 0.5 * (0.25 + flip)), const Radius.circular(2)),
            Paint()..color = colors[i % colors.length].withValues(alpha: 0.85),
          );
          c.restore();
        }
      case MotionStyle.stars:
        blob(Offset(w * 0.5, h * 1.1), w * 0.7, pal.a, 0.5);
        for (var i = 0; i < 220; i++) {
          final x = w * _rnd(i, 1), y = h * _rnd(i, 2);
          final tw = 0.2 + 0.8 * (0.5 + 0.5 * math.sin(t * (0.8 + 2 * _rnd(i, 3)) + i * 2.1));
          final r = 0.8 + 2.2 * _rnd(i, 4);
          c.drawCircle(Offset(x, y), r, Paint()..color = Colors.white.withValues(alpha: 0.85 * tw));
          if (r > 2.6) blob(Offset(x, y), r * 6, pal.accent, 0.18 * tw);
        }
        // A shooting star every 7 seconds.
        final k = (t / 7).floor();
        final f = (t % 7) / 1.2;
        if (f < 1) {
          final sx = w * (0.15 + 0.6 * _rnd(k, 11)), sy = h * (0.08 + 0.25 * _rnd(k, 12));
          final head = Offset(sx + f * 520, sy + f * 220);
          c.drawLine(head, head - const Offset(220, 93), Paint()
            ..strokeWidth = 3
            ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0.9 * (1 - f)), Colors.white.withValues(alpha: 0)]).createShader(Rect.fromPoints(head, head - const Offset(220, 93))));
        }
      case MotionStyle.waves:
        blob(Offset(w * 0.3, h * 0.3), w * 0.45, pal.accent, 0.10);
        for (var j = 0; j < 6; j++) {
          final path = Path();
          final base = h * (0.62 + j * 0.065);
          final amp = 26.0 + j * 9;
          for (var x = 0.0; x <= w; x += 12) {
            final y = base + amp * math.sin(x / w * math.pi * (2 + j * 0.4) + t * (0.5 + j * 0.12) + j);
            x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
          }
          c.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3 + j * 0.8
              ..color = (j.isEven ? pal.accent : Colors.white).withValues(alpha: 0.16 + 0.04 * j),
          );
        }
      case MotionStyle.rings:
        final ctr = Offset(w * 0.5, h * 0.5);
        blob(ctr, w * 0.5, pal.accent, 0.10);
        for (var j = 0; j < 7; j++) {
          final r = 230.0 + j * 95;
          final start = t * (0.12 + j * 0.03) * (j.isEven ? 1 : -1) + j;
          c.drawArc(
            Rect.fromCircle(center: ctr, radius: r),
            start,
            math.pi * (0.5 + 0.9 * _rnd(j, 1)),
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5 + (j % 3)
              ..strokeCap = StrokeCap.round
              ..color = (j.isEven ? pal.accent : Colors.white).withValues(alpha: 0.10 + 0.05 * (j % 3)),
          );
          final dot = Offset(ctr.dx + math.cos(start) * r, ctr.dy + math.sin(start) * r);
          c.drawCircle(dot, 5, Paint()..color = pal.accent.withValues(alpha: 0.7));
        }
    }
    // Vignette: the edges a little darker, so the words stand out.
    c.drawRect(
      full,
      Paint()..shader = RadialGradient(radius: 0.9, colors: [Colors.transparent, Colors.black.withValues(alpha: 0.45)], stops: const [0.55, 1]).createShader(full),
    );
  }

  @override
  bool shouldRepaint(MotionStylePainter old) => old.t != t || old.style != style || old.pal != pal;
}

/// A soft band of light crossing the screen every few seconds.
class _SweepPainter extends CustomPainter {
  _SweepPainter(this.pal, this.t);

  final MotionPalette pal;
  final double t;

  @override
  void paint(Canvas c, Size s) {
    if (t < 2.2) return;
    final f = ((t - 2.2) % 7) / 2.4;
    if (f > 1) return;
    final x = -s.width * 0.3 + f * s.width * 1.6;
    final rect = Rect.fromLTWH(x - 260, 0, 520, s.height);
    c.save();
    c.translate(x, s.height / 2);
    c.skew(-0.35, 0);
    c.translate(-x, -s.height / 2);
    c.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.07), Colors.white.withValues(alpha: 0)]).createShader(rect),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_SweepPainter old) => old.t != t;
}

/// The countdown's ring: the current minute running out around the digits.
class _RingPainter extends CustomPainter {
  _RingPainter(this.pal, this.frac, this.reveal);

  final MotionPalette pal;
  final double frac, reveal;

  @override
  void paint(Canvas c, Size s) {
    final ctr = Offset(s.width / 2, s.height / 2 - 10);
    const r = 500.0;
    c.drawCircle(ctr, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..color = Colors.white.withValues(alpha: 0.08 * reveal));
    c.drawArc(
      Rect.fromCircle(center: ctr, radius: r),
      -math.pi / 2,
      math.pi * 2 * frac * reveal,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = pal.accent.withValues(alpha: 0.85 * reveal),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.frac != frac || old.reveal != reveal;
}
