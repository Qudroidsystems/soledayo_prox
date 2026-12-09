import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/config.dart';

/// "SoleXpro", animated: the X turns and settles in with a warm glow, the letters rise in one
/// after another while the spacing draws together, a gold line opens underneath, then a light passes
/// across the name every few seconds and the X glows softly.
///
/// [play] false draws the finished logo without moving (thumbnails, small previews).
class AnimatedLogo extends StatefulWidget {
  const AnimatedLogo({super.key, this.size = 90, this.play = true, this.loop = true, this.tagline, this.onDark = true, this.delay = Duration.zero});

  /// Height of the letters.
  final double size;
  final bool play;

  /// Keep the light sweep and glow going after the entrance.
  final bool loop;

  /// A line under the name ("Presentation · THE EXPRESSION CHURCH"), fades in last.
  final String? tagline;
  final bool onDark;

  /// Wait before starting (to follow another animation).
  final Duration delay;

  static const intro = Duration(milliseconds: 2600);

  @override
  State<AnimatedLogo> createState() => _AnimatedLogoState();
}

class _AnimatedLogoState extends State<AnimatedLogo> with TickerProviderStateMixin {
  late final AnimationController _in;
  late final AnimationController _loop;

  @override
  void initState() {
    super.initState();
    _loop = AnimationController(vsync: this, duration: const Duration(seconds: 6));
    _in = AnimationController(vsync: this, duration: AnimatedLogo.intro);
    if (!widget.play) {
      _in.value = 1;
      return;
    }
    Future.delayed(widget.delay, () {
      if (!mounted) return;
      _in.forward().whenComplete(() {
        if (mounted && widget.loop) _loop.repeat();
      });
    });
  }

  @override
  void dispose() {
    _in.dispose();
    _loop.dispose();
    super.dispose();
  }

  /// 0 → 1 between [from] and [to] (fractions of the entrance), with a curve.
  double _part(double from, double to, [Curve curve = Curves.easeOutCubic]) {
    final t = ((_in.value - from) / (to - from)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final base = widget.onDark ? Colors.white : const Color(0xFF111827);
    final gold = base; // SoleXpro is black, white and greys only
    const word = AppConfig.nameMain; // Sole (then the X, then pro)
    const end = AppConfig.nameEnd;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: Listenable.merge([_in, _loop]),
        builder: (_, __) {
          // ---- the letters
          final spread = 1 - _part(0.25, 0.95, Curves.easeInOutCubic); // 1 = wide apart, 0 = settled
          final letterGap = s * (0.04 + 0.45 * spread);
          final letters = <Widget>[];
          for (var i = 0; i < word.length; i++) {
            final ch = word[i];
            if (ch == ' ') {
              letters.add(SizedBox(width: s * 0.35));
              continue;
            }
            final start = 0.22 + i * 0.035;
            final v = _part(start, start + 0.32, Curves.easeOutBack);
            final o = _part(start, start + 0.22);
            letters.add(Padding(
              padding: EdgeInsets.only(right: i == word.length - 1 ? 0 : letterGap),
              child: Opacity(
                opacity: o,
                child: Transform.translate(
                  offset: Offset(0, s * 0.45 * (1 - v)),
                  child: Text(ch, style: TextStyle(fontFamily: 'Poppins', fontSize: s, fontWeight: FontWeight.w300, color: base, height: 1.1)),
                ),
              ),
            ));
          }

          // ---- "pro" after the X: rises in last, a little smaller and bolder
          final after = <Widget>[];
          for (var i = 0; i < end.length; i++) {
            final start = 0.5 + i * 0.05;
            final v = _part(start, start + 0.3, Curves.easeOutBack);
            final o = _part(start, start + 0.2);
            after.add(Padding(
              padding: EdgeInsets.only(right: i == end.length - 1 ? 0 : letterGap * 0.8),
              child: Opacity(
                opacity: o,
                child: Transform.translate(
                  offset: Offset(0, s * 0.45 * (1 - v)),
                  child: Text(end[i], style: TextStyle(fontFamily: 'Poppins', fontSize: s, fontWeight: FontWeight.w500, color: gold.withValues(alpha: 0.7), height: 1.1)),
                ),
              ),
            ));
          }

          // ---- the X
          final xIn = _part(0.0, 0.42, Curves.easeOutBack);
          final xOpacity = _part(0.0, 0.2);
          final glowPulse = widget.loop && _loop.isAnimating ? 0.5 + 0.5 * math.sin(_loop.value * 2 * math.pi) : 1.0;
          final glow = _part(0.1, 0.5) * (0.35 + 0.25 * glowPulse) * (1 - 0.6 * _part(0.6, 1.0));
          final mark = SizedBox(
            width: s * 0.95,
            height: s * 1.2,
            child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
              // Soft glow behind the X.
              Container(
                width: s * 1.6,
                height: s * 1.6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [gold.withValues(alpha: glow), gold.withValues(alpha: 0)]),
                ),
              ),
              Opacity(
                opacity: xOpacity,
                child: Transform.rotate(
                  angle: -0.6 * (1 - xIn),
                  child: Transform.scale(
                    scale: 0.4 + 0.6 * xIn,
                    child: ShaderMask(
                      shaderCallback: (r) => LinearGradient(
                        colors: [gold, gold.withValues(alpha: 0.8), gold.withValues(alpha: 0.5)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ).createShader(r),
                      child: Text('X', style: TextStyle(fontFamily: 'Poppins', fontSize: s * 1.05, fontWeight: FontWeight.w700, color: Colors.white, height: 1.1)),
                    ),
                  ),
                ),
              ),
            ]),
          );

          // ---- a light passing across the name (first second of every loop)
          Widget name = Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
            ...letters,
            SizedBox(width: s * 0.04),
            mark,
            SizedBox(width: s * 0.04),
            ...after,
          ]);
          final sweep = _loop.isAnimating ? (_loop.value * 4).clamp(0.0, 1.0) : (_in.value >= 1 ? 1.0 : _part(0.75, 1.0));
          if (sweep > 0 && sweep < 1) {
            final x = -0.3 + sweep * 1.6;
            name = ShaderMask(
              blendMode: BlendMode.srcATop,
              shaderCallback: (r) => LinearGradient(
                colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: widget.onDark ? 0.75 : 0.5), Colors.white.withValues(alpha: 0)],
                stops: [(x - 0.12).clamp(0.0, 1.0), x.clamp(0.0, 1.0), (x + 0.12).clamp(0.0, 1.0)],
              ).createShader(r),
              child: name,
            );
          }

          // ---- the gold line and the tagline
          final line = _part(0.62, 0.95, Curves.easeInOutCubic);
          final tag = _part(0.8, 1.0);
          final blur = (1 - _part(0.0, 0.5)) * 6;
          return Column(mainAxisSize: MainAxisSize.min, children: [
            ImageFiltered(enabled: blur > 0.2, imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: name),
            SizedBox(height: s * 0.18),
            Container(
              width: s * 8.0 * line,
              height: math.max(1.5, s * 0.03),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(s),
                gradient: LinearGradient(colors: [gold.withValues(alpha: 0), gold, gold.withValues(alpha: 0.6), gold.withValues(alpha: 0)]),
              ),
            ),
            if (widget.tagline != null) ...[
              SizedBox(height: s * 0.22),
              Opacity(
                opacity: tag,
                child: Transform.translate(
                  offset: Offset(0, s * 0.15 * (1 - tag)),
                  child: Text(
                    widget.tagline!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: 'Poppins', fontSize: s * 0.22, letterSpacing: s * 0.04, color: base.withValues(alpha: 0.7)),
                  ),
                ),
              ),
            ],
          ]);
        },
      ),
    );
  }
}
