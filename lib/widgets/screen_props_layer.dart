import 'package:flutter/material.dart';

import '../services/media_store.dart';

/// The logo in the corner and the social line, over the main screen (see ScreenProps).
/// Drawn at 1920 × 1080 and scaled, so it sits the same on every screen size.
class ScreenPropsLayer extends StatelessWidget {
  const ScreenPropsLayer({super.key, required this.props, this.hidden = false});

  /// The hub's 'props' state.
  final Map<String, dynamic> props;

  /// Black screen or the full logo: the props step away too.
  final bool hidden;

  static Alignment _align(String c) => switch (c) {
        'tl' => Alignment.topLeft,
        'bl' => Alignment.bottomLeft,
        'br' => Alignment.bottomRight,
        _ => Alignment.topRight,
      };

  @override
  Widget build(BuildContext context) {
    final bug = props['bug'] == true && !hidden;
    final social = props['social'] == true && !hidden;
    final bugSize = ((props['bugSize'] as num?)?.toDouble() ?? 0.09) * 1080;
    final bugOpacity = ((props['bugOpacity'] as num?)?.toDouble() ?? 0.85).clamp(0.0, 1.0);
    final style = (props['socialStyle'] as num?)?.toInt() ?? 0;
    final text = '${props['socialText'] ?? ''}';
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 1920,
          height: 1080,
          child: Stack(children: [
            Align(
              alignment: _align('${props['bugCorner'] ?? 'tr'}'),
              child: Padding(
                padding: const EdgeInsets.all(48),
                child: AnimatedOpacity(
                  opacity: bug ? bugOpacity : 0,
                  duration: const Duration(milliseconds: 400),
                  child: SizedBox(
                    height: bugSize,
                    child: '${props['bugImage'] ?? ''}'.isEmpty
                        ? null
                        : Image.file(MediaStore.fileOf('${props['bugImage']}'), fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                  ),
                ),
              ),
            ),
            Align(
              alignment: _align('${props['socialCorner'] ?? 'bl'}'),
              child: Padding(
                padding: const EdgeInsets.all(48),
                child: AnimatedSlide(
                  offset: social ? Offset.zero : const Offset(0, 0.4),
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: social ? 1 : 0,
                    duration: const Duration(milliseconds: 320),
                    child: _Social(text: text, style: style),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Social extends StatelessWidget {
  const _Social({required this.text, required this.style});

  final String text;
  final int style;

  @override
  Widget build(BuildContext context) {
    final words = Text(
      text,
      style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontSize: 34, fontWeight: FontWeight.w600, shadows: [Shadow(color: Colors.black54, blurRadius: 10)]),
    );
    if (style == 2) return words;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(40),
        color: style == 0 ? Colors.black.withValues(alpha: 0.55) : null,
        gradient: style == 1 ? const LinearGradient(colors: [Color(0xFF5B67E8), Color(0xFFFF8A3D)]) : null,
      ),
      child: words,
    );
  }
}

/// A test pattern for lining up projectors and TVs: a grid with the edges and centre marked,
/// colour bars, or plain white or black. Shows the window's size in pixels.
class ScreenTestPattern extends StatelessWidget {
  const ScreenTestPattern({super.key, required this.kind});

  final String kind;

  @override
  Widget build(BuildContext context) {
    if (kind == 'white') return const ColoredBox(color: Colors.white);
    if (kind == 'black') return const ColoredBox(color: Colors.black);
    return LayoutBuilder(builder: (context, box) {
      final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1;
      final label = '${(box.maxWidth * dpr).round()} × ${(box.maxHeight * dpr).round()}';
      return CustomPaint(
        painter: kind == 'bars' ? _BarsPainter() : _GridPainter(),
        child: Center(
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: box.maxHeight * 0.04, vertical: box.maxHeight * 0.02),
            color: Colors.black,
            child: Text(label, style: TextStyle(color: Colors.white, fontSize: box.maxHeight * 0.07, fontWeight: FontWeight.w700)),
          ),
        ),
      );
    });
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF101010));
    final grid = Paint()
      ..color = const Color(0xFF3A3A3A)
      ..strokeWidth = 2;
    for (var i = 1; i < 16; i++) {
      final x = size.width * i / 16;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var i = 1; i < 9; i++) {
      final y = size.height * i / 9;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final centre = Paint()
      ..color = const Color(0xFF4FC3F7)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(size.width / 2, 0), Offset(size.width / 2, size.height), centre);
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), centre);
    // A circle shows a squashed or stretched picture at once.
    canvas.drawCircle(size.center(Offset.zero), size.height * 0.4, centre);
    // The very edge of the picture, and a "title safe" line 5% inside it.
    canvas.drawRect(
      (Offset.zero & size).deflate(3),
      Paint()
        ..color = const Color(0xFFFF6B5E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6,
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width * 0.05, size.height * 0.05, size.width * 0.9, size.height * 0.9),
      Paint()
        ..color = const Color(0xFFFFC14D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // Corner arrows.
    final arrow = Paint()..color = const Color(0xFFFF6B5E);
    final a = size.height * 0.06;
    for (final (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (size.width, 0.0, -1.0, 1.0), (0.0, size.height, 1.0, -1.0), (size.width, size.height, -1.0, -1.0)]) {
      canvas.drawPath(Path()
        ..moveTo(x, y)
        ..lineTo(x + a * dx, y)
        ..lineTo(x, y + a * dy)
        ..close(), arrow);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

class _BarsPainter extends CustomPainter {
  static const colors = [
    Color(0xFFFFFFFF),
    Color(0xFFFFFF00),
    Color(0xFF00FFFF),
    Color(0xFF00FF00),
    Color(0xFFFF00FF),
    Color(0xFFFF0000),
    Color(0xFF0000FF),
    Color(0xFF000000),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / colors.length;
    for (var i = 0; i < colors.length; i++) {
      canvas.drawRect(Rect.fromLTWH(i * w, 0, w + 1, size.height * 0.72), Paint()..color = colors[i]);
    }
    // A grey ramp underneath, for brightness and contrast.
    const steps = 11;
    final sw = size.width / steps;
    for (var i = 0; i < steps; i++) {
      final v = (255 * i / (steps - 1)).round();
      canvas.drawRect(Rect.fromLTWH(i * sw, size.height * 0.72, sw + 1, size.height * 0.28), Paint()..color = Color.fromARGB(255, v, v, v));
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => false;
}
