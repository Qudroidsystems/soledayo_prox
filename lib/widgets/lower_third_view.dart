import 'package:flutter/material.dart';

import '../data/models.dart';

/// The livestream lower third, drawn on a see-through 1920 × 1080 page: the words of the live slide in a
/// band near the bottom, with the song title or Bible reference in a tag above it. The same look as the
/// browser page at /lower, for NDI (vMix, OBS, Qudroid) where the transparency is kept.
class LowerThirdView extends StatefulWidget {
  const LowerThirdView({super.key, required this.state});

  final LiveState state;

  /// The words to show, or '' when nothing should be on screen.
  static String wordsOf(LiveState l) {
    if (l.black || l.logo || l.clearText) return '';
    // Parallel Bible versions: only the main one fits on a livestream band.
    final words = l.text.replaceAll('⁠', '').split('\n⸻\n').first.trim();
    if (words.isEmpty) return '';
    // Two long lines at most: join the slide's lines in pairs.
    final lines = words.split('\n');
    return [for (var i = 0; i < lines.length; i += 2) lines.skip(i).take(2).join(' ')].join('\n');
  }

  static String tagOf(LiveState l) => l.kind == 'scripture' ? (l.footer.isNotEmpty ? l.footer : l.group) : l.itemTitle;

  @override
  State<LowerThirdView> createState() => _LowerThirdViewState();
}

class _LowerThirdViewState extends State<LowerThirdView> {
  // The last words shown stay in the band while it fades out.
  String _words = '';
  String _tag = '';

  @override
  Widget build(BuildContext context) {
    final now = LowerThirdView.wordsOf(widget.state);
    final on = now.isNotEmpty;
    if (on) {
      _words = now;
      _tag = LowerThirdView.tagOf(widget.state);
    }
    final words = _words;
    final tag = _tag;
    // Sizes follow the browser page: vh = 10.8 px and vw = 19.2 px on a 1920 × 1080 page.
    return SizedBox(
      width: 1920,
      height: 1080,
      child: Stack(children: [
        Positioned(
          left: 96,
          right: 96,
          bottom: 65,
          child: AnimatedSlide(
            offset: on ? Offset.zero : const Offset(0, 0.12),
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
            child: AnimatedOpacity(
              opacity: on ? 1 : 0,
              duration: const Duration(milliseconds: 350),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (tag.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 11),
                    padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 6.5),
                    decoration: BoxDecoration(color: const Color(0xFFFFB020), borderRadius: BorderRadius.circular(6.5)),
                    child: Text(tag.toUpperCase(),
                        style: const TextStyle(fontFamily: 'Poppins', color: Color(0xFF111111), fontWeight: FontWeight.w700, fontSize: 26, letterSpacing: 2)),
                  ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 21.6),
                  decoration: BoxDecoration(color: const Color(0xD60A0E13), borderRadius: BorderRadius.circular(10.8)),
                  child: Text(words.isEmpty ? ' ' : words,
                      style: const TextStyle(fontFamily: 'Poppins', color: Colors.white, fontWeight: FontWeight.w600, fontSize: 42, height: 1.4)),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
