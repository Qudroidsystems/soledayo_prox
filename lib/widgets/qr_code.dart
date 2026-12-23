import 'package:flutter/material.dart';
import 'package:qr/qr.dart' as qr;

/// A QR code drawn by the app (no internet needed), dark modules on a white card.
class QrCode extends StatelessWidget {
  const QrCode(this.data, {super.key, this.size = 200, this.color = const Color(0xFF111827), this.background = Colors.white});

  final String data;
  final double size;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    qr.QrImage? img;
    try {
      img = qr.QrImage(qr.QrCode.fromData(data: data, errorCorrectLevel: qr.QrErrorCorrectLevel.M));
    } catch (_) {}
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.06),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(size * 0.06)),
      child: img == null ? const SizedBox.shrink() : CustomPaint(painter: _QrPainter(img, color)),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.img, this.color);

  final qr.QrImage img;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = img.moduleCount;
    final cell = size.width / n;
    final paint = Paint()..color = color;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.img != img || old.color != color;
}
