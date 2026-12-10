import 'package:flutter/material.dart';

import 'qr_code.dart';

/// "Scan to follow along": a QR code card in a corner of the main screen, gently floating in.
class FollowQrCard extends StatelessWidget {
  const FollowQrCard({super.key, required this.follow});

  /// The hub's follow state ({qr, url, corner, caption}).
  final Map<String, dynamic> follow;

  @override
  Widget build(BuildContext context) {
    final on = follow['qr'] == true && '${follow['url'] ?? ''}'.isNotEmpty;
    final corner = '${follow['corner'] ?? 'br'}';
    final align = switch (corner) {
      'bl' => Alignment.bottomLeft,
      'tr' => Alignment.topRight,
      'tl' => Alignment.topLeft,
      _ => Alignment.bottomRight,
    };
    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight.isFinite ? box.maxHeight : 1080.0;
      final qr = h * 0.2;
      return Align(
        alignment: align,
        child: Padding(
          padding: EdgeInsets.all(h * 0.04),
          child: AnimatedScale(
            scale: on ? 1 : 0.6,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            child: AnimatedOpacity(
              opacity: on ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: Container(
                padding: EdgeInsets.all(h * 0.012),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(h * 0.02),
                  gradient: const LinearGradient(colors: [Color(0xFF5B67E8), Color(0xFF8A96FF), Color(0xFFFF8A3D)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 20, offset: Offset(0, 6))],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  QrCode('${follow['url'] ?? ''}', size: qr),
                  SizedBox(height: h * 0.008),
                  SizedBox(
                    width: qr,
                    child: Text('${follow['caption'] ?? 'Scan to follow along'}',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w700, fontSize: h * 0.02)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
    });
  }
}
