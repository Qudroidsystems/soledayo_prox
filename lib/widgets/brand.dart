import 'package:flutter/material.dart';

import '../core/config.dart';

/// "SOLEDAYO X PRO": the name in light, wide capitals, the X in the brand colour, then PRO in gold.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 28, this.onDark = false, this.letterSpacing});

  final double size;
  final bool onDark;
  final double? letterSpacing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final base = onDark ? Colors.white : t.colorScheme.onSurface;
    final spacing = letterSpacing ?? size * 0.22;
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: AppConfig.nameMain, style: TextStyle(fontWeight: FontWeight.w300, color: base, letterSpacing: spacing)),
        const TextSpan(text: ' '),
        WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: XMark(size: size)),
        TextSpan(text: AppConfig.nameEnd, style: TextStyle(fontWeight: FontWeight.w500, color: const Color(0xFFF7B84B), fontSize: size * 0.82, letterSpacing: spacing * 0.8)),
      ]),
      style: TextStyle(fontSize: size, fontFamily: 'Poppins'),
    );
  }
}

/// The "X", filled with a warm gold-to-brand gradient.
class XMark extends StatelessWidget {
  const XMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ShaderMask(
      shaderCallback: (r) => LinearGradient(
        colors: [const Color(0xFFF7B84B), Color.lerp(primary, Colors.white, 0.25)!],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(r),
      child: Text(
        'X',
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: Colors.white, fontFamily: 'Poppins'),
      ),
    );
  }
}

/// "Developed by Qudroid Systems" and "Owned by THE EXPRESSION CHURCH" (adapted from UniVite's BrandFooter).
class BrandFooter extends StatelessWidget {
  const BrandFooter({super.key, this.onDark = false});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final soft = onDark ? Colors.white.withValues(alpha: 0.6) : t.colorScheme.outline;
    final strong = onDark ? Colors.white : t.colorScheme.onSurface;
    TextSpan line(String label, String name) => TextSpan(children: [
          TextSpan(text: label, style: TextStyle(color: soft)),
          TextSpan(text: name, style: TextStyle(fontWeight: FontWeight.w600, color: strong)),
        ]);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text.rich(line('Developed by ', AppConfig.vendor), style: const TextStyle(fontSize: 12, letterSpacing: 0.2)),
      const SizedBox(height: 2),
      Text.rich(line('Owned by ', AppConfig.owner), style: const TextStyle(fontSize: 12, letterSpacing: 0.2)),
    ]);
  }
}

/// The line portrait of Pastor Soledayo Ilemobayo: lines on a transparent background, tinted with [color].
/// Light backgrounds use dark lines (thicker where the photo is dark). Dark backgrounds use [onDark]:
/// light lines that are thicker where the photo is bright, so it never looks like a negative.
class HonoreePortrait extends StatelessWidget {
  const HonoreePortrait({super.key, this.height = 240, this.color, this.onDark = false});

  final double height;
  final Color? color;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      onDark ? AppConfig.portraitOnDark : AppConfig.portrait,
      height: height,
      fit: BoxFit.contain,
      color: color ?? (onDark ? Colors.white : Theme.of(context).colorScheme.onSurface),
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Portrait of ${AppConfig.honoree}',
    );
  }
}
