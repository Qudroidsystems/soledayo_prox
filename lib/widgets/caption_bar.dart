import 'package:flutter/material.dart';

/// Live captions on a screen: what the preacher is saying, in a band near the bottom (or top).
/// [cap] is the hub's caption state ({on, text, pos, size, look}). New words fade in.
class CaptionBar extends StatelessWidget {
  const CaptionBar({super.key, required this.cap, this.preview = false});

  final Map<String, dynamic> cap;

  /// In the operator's preview: shown even when the main screen has them off.
  final bool preview;

  static const brand = Color(0xFF8A96FF);
  static const accent = Color(0xFFFF8A3D);

  @override
  Widget build(BuildContext context) {
    final on = preview || cap['on'] == true;
    final text = '${cap['text'] ?? ''}'.trim();
    final top = cap['pos'] == 'top';
    final size = ((cap['size'] as num?) ?? 1).toDouble().clamp(0.6, 1.8);
    final look = '${cap['look'] ?? 'band'}';
    final show = on && text.isNotEmpty;
    return LayoutBuilder(builder: (context, box) {
      // Sizes follow the screen: 4.4% of its height for normal text.
      final h = box.maxHeight.isFinite ? box.maxHeight : 1080.0;
      final fs = h * 0.044 * size;
      final words = Text(
        text.isEmpty ? ' ' : text,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.clip,
        style: TextStyle(
          fontFamily: 'Poppins',
          color: Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: fs,
          height: 1.35,
          shadows: look == 'outline'
              ? const [Shadow(color: Colors.black, blurRadius: 6), Shadow(color: Colors.black, blurRadius: 2, offset: Offset(1, 1))]
              : null,
        ),
      );
      final Widget body = switch (look) {
        'outline' => words,
        'brand' => Container(
            padding: EdgeInsets.symmetric(horizontal: fs * 0.9, vertical: fs * 0.4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(fs * 0.35),
              gradient: LinearGradient(colors: [brand.withValues(alpha: 0.92), const Color(0xFF5B67E8).withValues(alpha: 0.92)]),
              border: Border(bottom: BorderSide(color: accent, width: fs * 0.08)),
            ),
            child: words,
          ),
        _ => Container(
            padding: EdgeInsets.symmetric(horizontal: fs * 0.8, vertical: fs * 0.35),
            decoration: BoxDecoration(color: const Color(0xD9080A14), borderRadius: BorderRadius.circular(fs * 0.3)),
            child: words,
          ),
      };
      return Align(
        alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: box.maxWidth * 0.08, vertical: h * 0.06),
          child: AnimatedSlide(
            offset: show ? Offset.zero : Offset(0, top ? -0.3 : 0.3),
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: show ? 1 : 0,
              duration: const Duration(milliseconds: 320),
              child: AnimatedSize(duration: const Duration(milliseconds: 220), curve: Curves.easeOut, child: body),
            ),
          ),
        ),
      );
    });
  }
}
