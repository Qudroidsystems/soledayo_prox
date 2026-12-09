import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/strongs.dart';

/// A Greek or Hebrew word study as a slide: the original word, how to say it, its Strong's number
/// and meaning on the left; derivation, Strong's definition and KJV usage on the right.
/// It travels to the screens as slide text that starts with [marker].
class WordStudy {
  WordStudy._();

  static const marker = '⁣WORDSTUDY:';

  static String encode(StrongsEntry e) => '$marker${jsonEncode(e.toJson())}';

  static StrongsEntry? decode(String text) {
    if (!text.startsWith(marker)) return null;
    try {
      return StrongsEntry.fromJson(Map<String, dynamic>.from(jsonDecode(text.substring(marker.length)) as Map));
    } catch (_) {
      return null;
    }
  }

  static bool isWordStudy(String text) => text.startsWith(marker);

  /// For screens that show plain text (the stage display): "ἀγάπη · agápē · G26" and the meaning.
  static String plain(String text) {
    if (!isWordStudy(text)) return text;
    final e = decode(text);
    if (e == null) return '';
    return [
      [e.lemma, e.translit, e.id].where((x) => x.isNotEmpty).join('  ·  '),
      e.gloss,
      if (e.definition.isNotEmpty) e.definition,
    ].join('\n');
  }

  /// "Word study: Agápē".
  static String title(StrongsEntry e) => 'Word study: ${e.translit.isEmpty ? e.id : e.translit[0].toUpperCase() + e.translit.substring(1)}';
}

/// The word study drawn on a 1920 × 1080 canvas (scaled by the slide view).
class WordStudySlide extends StatelessWidget {
  const WordStudySlide({super.key, required this.entry, this.accent = const Color(0xFFFFC14D)});

  final StrongsEntry entry;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.65);
    Widget heading(IconData icon, String t) => Row(children: [
          Icon(icon, size: 26, color: soft),
          const SizedBox(width: 10),
          Text(t.toUpperCase(), style: TextStyle(color: soft, fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: 2)),
        ]);
    Widget boxed(String t, {double size = 30, bool serif = false}) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white.withValues(alpha: 0.14))),
          child: Text(t, style: TextStyle(color: white, fontSize: size, height: 1.35, fontFamily: serif ? 'serif' : null, fontStyle: serif ? FontStyle.italic : FontStyle.normal)),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(140, 120, 140, 120),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          flex: 4,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(entry.lemma, style: TextStyle(color: accent, fontSize: 150, fontWeight: FontWeight.w700, height: 1.1))),
            const SizedBox(height: 8),
            Text('/ ${entry.translit} /', style: TextStyle(color: soft, fontSize: 40, fontStyle: FontStyle.italic)),
            if (entry.pron.isNotEmpty) Text(entry.pron, style: TextStyle(color: soft, fontSize: 26)),
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              decoration: BoxDecoration(color: accent.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8), border: Border.all(color: accent)),
              child: Text('${entry.id} (${entry.language})', style: TextStyle(color: accent, fontSize: 26, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 22),
            Text(entry.gloss[0].toUpperCase() + entry.gloss.substring(1), style: const TextStyle(color: white, fontSize: 54, fontWeight: FontWeight.w800, height: 1.15)),
          ]),
        ),
        Container(width: 2, height: 620, margin: const EdgeInsets.symmetric(horizontal: 60), color: Colors.white.withValues(alpha: 0.14)),
        Expanded(
          flex: 5,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (entry.derivation.isNotEmpty) ...[
              heading(Icons.link_rounded, 'Derivation & etymology'),
              const SizedBox(height: 12),
              boxed(entry.derivation, size: 30, serif: true),
              const SizedBox(height: 34),
            ],
            heading(Icons.menu_book_outlined, 'Strong\'s definition'),
            const SizedBox(height: 12),
            Text(entry.definition, maxLines: 6, overflow: TextOverflow.ellipsis, style: const TextStyle(color: white, fontSize: 38, height: 1.35, fontFamily: 'serif')),
            if (entry.kjvUsage.isNotEmpty) ...[
              const SizedBox(height: 34),
              heading(Icons.sell_outlined, 'KJV translation usage'),
              const SizedBox(height: 12),
              boxed(entry.kjvUsage, size: 30),
            ],
          ]),
        ),
      ]),
    );
  }
}
