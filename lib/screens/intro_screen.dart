import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../core/config.dart';
import '../widgets/animated_logo.dart';
import '../widgets/brand.dart';

/// The opening when SoleXpro starts: the logo animates in over a slow, dark glow, the dedication fades in,
/// then the operator's screen fades up. A click or any key skips it.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _bg;
  Timer? _done;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _bg = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))..forward();
    _done = Timer(const Duration(milliseconds: 4000), _go);
  }

  @override
  void dispose() {
    _done?.cancel();
    _bg.dispose();
    super.dispose();
  }

  void _go() {
    if (_leaving || !mounted) return;
    _leaving = true;
    _done?.cancel();
    Get.offAllNamed('/operator');
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent) _go();
        return KeyEventResult.handled;
      },
      child: GestureDetector(
        onTap: _go,
        child: Scaffold(
          backgroundColor: const Color(0xFF05070B),
          body: AnimatedBuilder(
            animation: _bg,
            builder: (_, child) {
              final t = Curves.easeOut.transform(_bg.value);
              return DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0, -0.1 + 0.1 * t),
                    radius: 0.6 + 0.5 * t,
                    colors: [Color.lerp(const Color(0xFF05070B), const Color(0xFF1E1E1E), t)!, const Color(0xFF05070B)],
                  ),
                ),
                child: child,
              );
            },
            child: Stack(fit: StackFit.expand, children: [
              // The pastor's line portrait, very faint, on the right.
              Positioned(
                right: 40,
                bottom: 0,
                child: _FadeIn(
                  delay: const Duration(milliseconds: 1400),
                  duration: const Duration(milliseconds: 1600),
                  to: 0.12,
                  child: const HonoreePortrait(height: 380, onDark: true),
                ),
              ),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const _AppIconIn(),
                      const SizedBox(height: 18),
                      const AnimatedLogo(size: 64, loop: false, tagline: 'CHURCH PRESENTATION'),
                      const SizedBox(height: 36),
                      _FadeIn(
                        delay: const Duration(milliseconds: 2300),
                        child: Text(
                          'In loving memory of ${AppConfig.honoree}',
                          style: TextStyle(fontFamily: 'Poppins', fontSize: 14, fontStyle: FontStyle.italic, color: Colors.white.withValues(alpha: 0.6)),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 28,
                child: _FadeIn(delay: Duration(milliseconds: 2600), child: BrandFooter(onDark: true)),
              ),
              Positioned(
                right: 18,
                top: 14,
                child: _FadeIn(
                  delay: const Duration(milliseconds: 800),
                  child: Text('Click to skip', style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.3))),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Fades its child in after [delay].
class _FadeIn extends StatefulWidget {
  const _FadeIn({required this.child, this.delay = Duration.zero, this.duration = const Duration(milliseconds: 900), this.to = 1.0});

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double to;

  @override
  State<_FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<_FadeIn> {
  double _o = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer(widget.delay, () {
      if (mounted) setState(() => _o = widget.to);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(opacity: _o, duration: widget.duration, curve: Curves.easeOut, child: widget.child);
}

/// The SoleXpro app icon grows in with a warm glow, above the name.
class _AppIconIn extends StatelessWidget {
  const _AppIconIn();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1100),
        builder: (context, t, child) {
          final grow = Curves.easeOutBack.transform(t);
          return Opacity(
            opacity: Curves.easeOut.transform(t),
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: const Color(0xFFFF8A3D).withValues(alpha: 0.22 * t), blurRadius: 90, spreadRadius: 6)],
              ),
              child: Transform.scale(scale: 0.6 + 0.4 * grow, child: child),
            ),
          );
        },
        child: Image.asset('assets/brand/app_icon_mark.png', width: 128, height: 128, filterQuality: FilterQuality.high),
      );
}
