import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

import 'bible.dart';

/// A cross-reference: a verse (or passage) related to the one being read.
class CrossRef {
  const CrossRef(this.ref, {this.endChapter, this.endVerse});

  /// Where it starts (a verse, or a range within one chapter).
  final BibleRef ref;

  /// For a passage running into another chapter ("Genesis 1:1–2:3").
  final int? endChapter;
  final int? endVerse;

  String get label {
    if (endChapter != null && endChapter != ref.chapter) return '${ref.bookName} ${ref.chapter}:${ref.from}–$endChapter:$endVerse';
    return ref.label;
  }

  /// Short label for chips: "Jn 1:1–3".
  String get short {
    final b = BibleBooks.short[ref.book];
    if (endChapter != null && endChapter != ref.chapter) return '$b ${ref.chapter}:${ref.from}–$endChapter:$endVerse';
    if (ref.to != null && ref.to != ref.from) return '$b ${ref.chapter}:${ref.from}–${ref.to}';
    return '$b ${ref.chapter}:${ref.from}';
  }
}

/// Bible cross-references (Treasury-style), from OpenBible.info (CC BY): for a verse, the verses most
/// often linked to it, best first (up to ten). Loaded once, the first time they are asked for.
///
/// The data (assets/bible/crossrefs.txt.gz) is "book.chapter.verse|ref;ref;…" with books numbered as
/// in [BibleBooks.names]; a ref is "b.c.v", "b.c.v-v" (same chapter) or "b.c.v-b.c.v".
class CrossRefs {
  CrossRefs._();

  static const credit = 'Cross references: OpenBible.info (CC BY)';

  static Map<String, String>? _raw;
  static Future<void>? _loading;

  static bool get loaded => _raw != null;

  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final data = await rootBundle.load('assets/bible/crossrefs.txt.gz');
      final text = String.fromCharCodes(GZipCodec().decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)));
      final map = <String, String>{};
      for (final line in text.split('\n')) {
        if (line.isEmpty || line.startsWith('#')) continue;
        final bar = line.indexOf('|');
        if (bar > 0) map[line.substring(0, bar)] = line.substring(bar + 1);
      }
      _raw = map;
    } catch (_) {
      _raw = const {};
    }
  }

  /// Loads from [text] (tests).
  static void useText(String text) {
    final map = <String, String>{};
    for (final line in text.split('\n')) {
      final bar = line.indexOf('|');
      if (bar > 0 && !line.startsWith('#')) map[line.substring(0, bar)] = line.substring(bar + 1);
    }
    _raw = map;
  }

  /// The cross-references of one verse (book index, chapter, verse), best first. Empty until loaded.
  static List<CrossRef> of(int book, int chapter, int verse) {
    final s = _raw?['$book.$chapter.$verse'];
    if (s == null || s.isEmpty) return const [];
    final out = <CrossRef>[];
    for (final part in s.split(';')) {
      final r = parse(part);
      if (r != null) out.add(r);
    }
    return out;
  }

  /// The cross-references of a selection (verses [from]–[to]): each verse's, merged, without repeats
  /// or the selection itself.
  static List<CrossRef> ofRange(int book, int chapter, int from, int to, {int max = 12}) {
    final seen = <String>{};
    final lists = [for (var v = from; v <= to && v < from + 12; v++) of(book, chapter, v)];
    final out = <CrossRef>[];
    // Round-robin, so each selected verse's best links come first.
    for (var i = 0; i < 10 && out.length < max; i++) {
      for (final l in lists) {
        if (i >= l.length || out.length >= max) continue;
        final r = l[i];
        final inside = r.ref.book == book && r.ref.chapter == chapter && (r.ref.from ?? 0) >= from && (r.ref.from ?? 0) <= to;
        if (!inside && seen.add(r.label)) out.add(r);
      }
    }
    return out;
  }

  static CrossRef? parse(String s) {
    final dash = s.indexOf('-');
    final a = (dash < 0 ? s : s.substring(0, dash)).split('.');
    if (a.length != 3) return null;
    final book = int.tryParse(a[0]), ch = int.tryParse(a[1]), v = int.tryParse(a[2]);
    if (book == null || ch == null || v == null || book < 0 || book >= BibleBooks.names.length) return null;
    if (dash < 0) return CrossRef(BibleRef(book: book, chapter: ch, from: v));
    final rest = s.substring(dash + 1).split('.');
    if (rest.length == 1) {
      final to = int.tryParse(rest[0]);
      return CrossRef(BibleRef(book: book, chapter: ch, from: v, to: to));
    }
    if (rest.length == 3) {
      final ec = int.tryParse(rest[1]), ev = int.tryParse(rest[2]);
      if (ec == ch) return CrossRef(BibleRef(book: book, chapter: ch, from: v, to: ev));
      // Into the next chapter: the first verse range on its own, with the end kept for the label.
      return CrossRef(BibleRef(book: book, chapter: ch, from: v), endChapter: ec, endVerse: ev);
    }
    return CrossRef(BibleRef(book: book, chapter: ch, from: v));
  }
}
