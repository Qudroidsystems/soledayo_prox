import 'package:flutter/material.dart';

import '../data/models.dart';

/// The livestream lower third, drawn on a see-through 1920 × 1080 page: the words of the live slide in a
/// band near the bottom, with the song title or Bible reference in a tag above it. The same look as the
/// browser page at /lower, for NDI (vMix, OBS, Qudroid) where the transparency is kept.
///
/// [stream] holds the operator's livestream settings (Tools › Livestream): look, alignment, size, and
/// whether songs, scriptures and captions go on the stream. [caption] is the live caption state.
class LowerThirdView extends StatefulWidget {
  const LowerThirdView({super.key, required this.state, this.stream = const {}, this.caption = const {}});

  final LiveState state;
  final Map<String, dynamic> stream;
  final Map<String, dynamic> caption;

  /// The words to show, or '' when nothing should be on screen.
  static String wordsOf(LiveState l, [Map<String, dynamic> stream = const {}]) {
    if (l.black || l.logo || l.clearText) return '';
    if (l.kind == 'song' && stream['songs'] == false) return '';
    if (l.kind == 'scripture' && stream['scripture'] == false) return '';
    // Parallel Bible versions: only the main one fits on a livestream band.
    final words = l.text.replaceAll('⁠', '').split('\n⸻\n').first.trim();
    if (words.isEmpty) return '';
    // Two long lines at most: join the slide's lines in pairs.
    final lines = words.split('\n');
    return [for (var i = 0; i < lines.length; i += 2) lines.skip(i).take(2).join(' ')].join('\n');
  }

  static String tagOf(LiveState l) => l.kind == 'scripture' ? (l.footer.isNotEmpty ? l.footer : l.group) : l.itemTitle;

  /// Colours of each look: (band, words, tag, tag words).
  static (Gradient, Color, Gradient, Color) colours(String look) => switch (look) {
        'brand' => (
            const LinearGradient(colors: [Color(0xE65B67E8), Color(0xE68A96FF)]),
            Colors.white,
            const LinearGradient(colors: [Color(0xFFF0610F), Color(0xFFFF8A3D)]),
            Colors.white,
          ),
        'light' => (
            const LinearGradient(colors: [Color(0xF2FFFFFF), Color(0xF2EEF1FF)]),
            const Color(0xFF141A2E),
            const LinearGradient(colors: [Color(0xFF4B57D6), Color(0xFF8A96FF)]),
            Colors.white,
          ),
        'sunset' => (
            const LinearGradient(colors: [Color(0xE62A0B3A), Color(0xE65A1426)]),
            Colors.white,
            const LinearGradient(colors: [Color(0xFFFF8A3D), Color(0xFFFFB15C)]),
            const Color(0xFF111111),
          ),
        _ => (
            const LinearGradient(colors: [Color(0xD60A0E13), Color(0xD60A0E13)]),
            Colors.white,
            const LinearGradient(colors: [Color(0xFFFFB020), Color(0xFFFFB020)]),
            const Color(0xFF111111),
          ),
      };

  @override
  State<LowerThirdView> createState() => _LowerThirdViewState();
}

class _LowerThirdViewState extends State<LowerThirdView> {
  // The last words shown stay in the band while it fades out.
  String _words = '';
  String _tag = '';

  @override
  Widget build(BuildContext context) {
    final s = widget.stream;
    var now = LowerThirdView.wordsOf(widget.state, s);
    var tag = LowerThirdView.tagOf(widget.state);
    // Nothing with words is live: the sermon's captions, when asked for.
    if (now.isEmpty && s['captions'] == true && !widget.state.black) {
      now = '${widget.caption['text'] ?? ''}'.trim();
      tag = '';
    }
    final on = now.isNotEmpty;
    if (on) {
      _words = now;
      _tag = tag;
    }
    final words = _words;
    final tagText = _tag;
    final size = ((s['size'] as num?) ?? 1).toDouble().clamp(0.7, 1.5);
    final center = s['align'] == 'center';
    final (band, ink, tagFill, tagInk) = LowerThirdView.colours('${s['look'] ?? 'gold'}');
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
              child: Column(crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (tagText.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 11),
                    padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 6.5),
                    decoration: BoxDecoration(gradient: tagFill, borderRadius: BorderRadius.circular(6.5)),
                    child: Text(tagText.toUpperCase(),
                        style: TextStyle(fontFamily: 'Poppins', color: tagInk, fontWeight: FontWeight.w700, fontSize: 26 * size, letterSpacing: 2)),
                  ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 21.6),
                    decoration: BoxDecoration(gradient: band, borderRadius: BorderRadius.circular(10.8)),
                    child: Text(words.isEmpty ? ' ' : words,
                        textAlign: center ? TextAlign.center : TextAlign.start,
                        style: TextStyle(fontFamily: 'Poppins', color: ink, fontWeight: FontWeight.w600, fontSize: 42 * size, height: 1.4)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
