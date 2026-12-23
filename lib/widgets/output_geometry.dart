import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/screen_geometry.dart';

/// Fits an output window to its projector: flip, corner pin (keystone) and soft edges (edge blending).
/// [fit] is the window's entry of the 'geom' extra, or null for none. Draws the child once.
class OutputGeometry extends StatelessWidget {
  const OutputGeometry({super.key, required this.fit, required this.child});

  final Map<String, dynamic>? fit;
  final Widget child;

  /// The window's entry of the 'geom' extra.
  static Map<String, dynamic>? pick(Object? geom, String window) {
    if (geom is! Map) return null;
    final f = geom[window];
    return f is Map ? Map<String, dynamic>.from(f) : null;
  }

  @override
  Widget build(BuildContext context) {
    final f = fit == null ? ScreenFit.none : ScreenFit.fromJson(fit!);
    if (f.isNone) return child;
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      Widget out = child;
      if (f.flipH || f.flipV) {
        out = Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(f.flipH ? -1 : 1, f.flipV ? -1 : 1, 1),
          child: out,
        );
      }
      if (f.pinned && size.isFinite && size.width > 0 && size.height > 0) {
        out = ClipRect(child: Transform(transform: cornerPin(size, f.quad), child: out));
      }
      if (f.blends) {
        out = Stack(fit: StackFit.expand, children: [
          out,
          IgnorePointer(child: CustomPaint(painter: SoftEdgePainter(f))),
        ]);
      }
      return ColoredBox(color: Colors.black, child: out);
    });
  }

  /// The perspective transform that takes the [size] rectangle to [quad] (fractions of [size],
  /// in the order top-left, top-right, bottom-right, bottom-left). Heckbert's square-to-quad mapping.
  static Matrix4 cornerPin(Size size, List<Offset> quad) {
    final p = [for (final q in quad) Offset(q.dx * size.width, q.dy * size.height)];
    final x0 = p[0].dx, y0 = p[0].dy, x1 = p[1].dx, y1 = p[1].dy, x2 = p[2].dx, y2 = p[2].dy, x3 = p[3].dx, y3 = p[3].dy;
    final dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3;
    final dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3;
    double a, b, c, d, e, f, g, h;
    final den = dx1 * dy2 - dx2 * dy1;
    if ((dx3.abs() < 1e-9 && dy3.abs() < 1e-9) || den.abs() < 1e-9) {
      a = x1 - x0;
      b = x3 - x0;
      c = x0;
      d = y1 - y0;
      e = y3 - y0;
      f = y0;
      g = 0;
      h = 0;
    } else {
      g = (dx3 * dy2 - dx2 * dy3) / den;
      h = (dx1 * dy3 - dx3 * dy1) / den;
      a = x1 - x0 + g * x1;
      b = x3 - x0 + h * x3;
      c = x0;
      d = y1 - y0 + g * y1;
      e = y3 - y0 + h * y3;
      f = y0;
    }
    // Unit square → quad, after scaling the window down to the unit square. Column-major.
    final m = Matrix4(a, d, 0, g, b, e, 0, h, 0, 0, 1, 0, c, f, 0, 1);
    return m..multiply(Matrix4.diagonal3Values(1 / size.width, 1 / size.height, 1));
  }
}

/// Black fades over the soft edges. Across the overlap, light from this projector goes from 0 to 1 along
/// an S curve; added to the neighbour's mirror curve it makes 1 everywhere. The curve is in light, so it
/// is turned into the picture's values with the projector's gamma.
class SoftEdgePainter extends CustomPainter {
  SoftEdgePainter(this.fit);

  final ScreenFit fit;

  /// How much of the picture shows at [t] (0 at the outer edge, 1 where the overlap ends).
  static double level(double t, double gamma) {
    final x = t.clamp(0.0, 1.0);
    const p = 2.0;
    final light = x < 0.5 ? 0.5 * math.pow(2 * x, p) : 1 - 0.5 * math.pow(2 * (1 - x), p);
    return math.pow(light, 1 / gamma).toDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const steps = 24;
    final stops = [for (var i = 0; i <= steps; i++) i / steps];
    final colors = [for (final t in stops) Colors.black.withValues(alpha: 1 - level(t, fit.gamma))];
    void edge(Rect r, Alignment from, Alignment to) {
      if (r.isEmpty) return;
      canvas.drawRect(r, Paint()..shader = LinearGradient(begin: from, end: to, colors: colors, stops: stops).createShader(r));
    }

    final w = size.width, h = size.height;
    edge(Rect.fromLTWH(0, 0, w * fit.left, h), Alignment.centerLeft, Alignment.centerRight);
    edge(Rect.fromLTWH(w * (1 - fit.right), 0, w * fit.right, h), Alignment.centerRight, Alignment.centerLeft);
    edge(Rect.fromLTWH(0, 0, w, h * fit.top), Alignment.topCenter, Alignment.bottomCenter);
    edge(Rect.fromLTWH(0, h * (1 - fit.bottom), w, h * fit.bottom), Alignment.bottomCenter, Alignment.topCenter);
  }

  @override
  bool shouldRepaint(SoftEdgePainter old) => old.fit.toJson().toString() != fit.toJson().toString();
}
