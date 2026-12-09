import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'bible_import.dart';
import 'models.dart';

/// The 66 books in order, and the short names people type ("Jn", "1 Cor", "Ps").
class BibleBooks {
  BibleBooks._();

  static const names = [
    'Genesis', 'Exodus', 'Leviticus', 'Numbers', 'Deuteronomy', 'Joshua', 'Judges', 'Ruth', '1 Samuel', '2 Samuel', //
    '1 Kings', '2 Kings', '1 Chronicles', '2 Chronicles', 'Ezra', 'Nehemiah', 'Esther', 'Job', 'Psalms', 'Proverbs', //
    'Ecclesiastes', 'Song of Solomon', 'Isaiah', 'Jeremiah', 'Lamentations', 'Ezekiel', 'Daniel', 'Hosea', 'Joel', 'Amos', //
    'Obadiah', 'Jonah', 'Micah', 'Nahum', 'Habakkuk', 'Zephaniah', 'Haggai', 'Zechariah', 'Malachi', 'Matthew', //
    'Mark', 'Luke', 'John', 'Acts', 'Romans', '1 Corinthians', '2 Corinthians', 'Galatians', 'Ephesians', 'Philippians', //
    'Colossians', '1 Thessalonians', '2 Thessalonians', '1 Timothy', '2 Timothy', 'Titus', 'Philemon', 'Hebrews', 'James', '1 Peter', //
    '2 Peter', '1 John', '2 John', '3 John', 'Jude', 'Revelation',
  ];

  /// Short forms that a plain "starts with" match would get wrong or miss.
  static const _aliases = {
    'jn': 'John', 'jhn': 'John', 'joh': 'John', 'mt': 'Matthew', 'mat': 'Matthew', 'mk': 'Mark', 'mrk': 'Mark', 'lk': 'Luke', 'luk': 'Luke',
    'ps': 'Psalms', 'psa': 'Psalms', 'psalm': 'Psalms', 'pss': 'Psalms', 'pr': 'Proverbs', 'prov': 'Proverbs', 'prv': 'Proverbs',
    'ex': 'Exodus', 'exo': 'Exodus', 'gn': 'Genesis', 'ge': 'Genesis', 'lv': 'Leviticus', 'nm': 'Numbers', 'dt': 'Deuteronomy',
    'jos': 'Joshua', 'josh': 'Joshua', 'jdg': 'Judges', 'judg': 'Judges', 'jud': 'Jude', 'jude': 'Jude',
    'song': 'Song of Solomon', 'songs': 'Song of Solomon', 'sos': 'Song of Solomon', 'songofsongs': 'Song of Solomon', 'canticles': 'Song of Solomon',
    'eccl': 'Ecclesiastes', 'ecc': 'Ecclesiastes', 'qoh': 'Ecclesiastes', 'is': 'Isaiah', 'isa': 'Isaiah', 'jer': 'Jeremiah', 'lam': 'Lamentations',
    'ezk': 'Ezekiel', 'eze': 'Ezekiel', 'ezek': 'Ezekiel', 'dn': 'Daniel', 'hos': 'Hosea', 'jl': 'Joel', 'am': 'Amos', 'ob': 'Obadiah', 'obad': 'Obadiah',
    'jon': 'Jonah', 'mic': 'Micah', 'na': 'Nahum', 'nah': 'Nahum', 'hab': 'Habakkuk', 'zep': 'Zephaniah', 'zeph': 'Zephaniah', 'hag': 'Haggai',
    'zec': 'Zechariah', 'zech': 'Zechariah', 'mal': 'Malachi', 'ac': 'Acts', 'rom': 'Romans', 'rm': 'Romans', 'gal': 'Galatians', 'eph': 'Ephesians',
    'phil': 'Philippians', 'php': 'Philippians', 'phl': 'Philippians', 'col': 'Colossians', 'tit': 'Titus', 'phm': 'Philemon', 'philem': 'Philemon',
    'heb': 'Hebrews', 'jas': 'James', 'jm': 'James', 'rev': 'Revelation', 'revelations': 'Revelation', 'rv': 'Revelation', 'est': 'Esther',
    'neh': 'Nehemiah', 'jb': 'Job',
    '1sam': '1 Samuel', '2sam': '2 Samuel', '1sa': '1 Samuel', '2sa': '2 Samuel', '1kgs': '1 Kings', '2kgs': '2 Kings', '1ki': '1 Kings', '2ki': '2 Kings',
    '1chr': '1 Chronicles', '2chr': '2 Chronicles', '1ch': '1 Chronicles', '2ch': '2 Chronicles', '1cor': '1 Corinthians', '2cor': '2 Corinthians',
    '1co': '1 Corinthians', '2co': '2 Corinthians', '1thess': '1 Thessalonians', '2thess': '2 Thessalonians', '1th': '1 Thessalonians', '2th': '2 Thessalonians',
    '1tim': '1 Timothy', '2tim': '2 Timothy', '1ti': '1 Timothy', '2ti': '2 Timothy', '1pet': '1 Peter', '2pet': '2 Peter', '1pe': '1 Peter', '2pe': '2 Peter',
    '1pt': '1 Peter', '2pt': '2 Peter', '1jn': '1 John', '2jn': '2 John', '3jn': '3 John', '1jo': '1 John', '2jo': '2 John', '3jo': '3 John',
  };

  static String _norm(String s) {
    var t = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    // "first corinthians", "1st cor", "i cor", "ii tim"
    t = t.replaceFirst(RegExp(r'^(first|1st)'), '1').replaceFirst(RegExp(r'^(second|2nd)'), '2').replaceFirst(RegExp(r'^(third|3rd)'), '3');
    t = t.replaceFirst(RegExp(r'^iii(?=[a-z])'), '3').replaceFirst(RegExp(r'^ii(?=[a-z])'), '2').replaceFirst(RegExp(r'^i(?=[a-z]{2})(?!s)'), '1');
    return t;
  }

  /// Short names for the book buttons.
  static const short = [
    'Gen', 'Exo', 'Lev', 'Num', 'Deu', 'Josh', 'Judg', 'Ruth', '1 Sam', '2 Sam', '1 Kgs', '2 Kgs', '1 Chr', '2 Chr', 'Ezra', 'Neh', 'Esth', //
    'Job', 'Ps', 'Prov', 'Eccl', 'Song', 'Isa', 'Jer', 'Lam', 'Ezek', 'Dan', 'Hos', 'Joel', 'Amos', 'Obad', 'Jon', 'Mic', 'Nah', 'Hab', //
    'Zeph', 'Hag', 'Zech', 'Mal', 'Matt', 'Mark', 'Luke', 'John', 'Acts', 'Rom', '1 Cor', '2 Cor', 'Gal', 'Eph', 'Phil', 'Col', '1 Thess', //
    '2 Thess', '1 Tim', '2 Tim', 'Titus', 'Phlm', 'Heb', 'Jas', '1 Pet', '2 Pet', '1 John', '2 John', '3 John', 'Jude', 'Rev',
  ];

  /// Books that [typed] could be the start of, in Bible order: "1 th" → 1 Thessalonians; "jo" → Joshua, Job, Joel, John, Jonah…
  /// A known short form ("jn", "ps", "phil") comes first.
  static List<int> complete(String typed) {
    final t = _norm(typed);
    if (t.isEmpty) return const [];
    final out = <int>[];
    final alias = _aliases[t];
    if (alias != null) out.add(names.indexOf(alias));
    for (var i = 0; i < names.length; i++) {
      if (!out.contains(i) && _norm(names[i]).startsWith(t)) out.add(i);
    }
    return out;
  }

  /// Spoken names that are not just the book name.
  static const _spoken = {
    'psalm': 'Psalms', 'revelations': 'Revelation', 'songofsongs': 'Song of Solomon', 'songsofsolomon': 'Song of Solomon',
    'actsoftheapostles': 'Acts', 'thepsalms': 'Psalms', 'thebookofpsalms': 'Psalms',
  };

  /// For speech: only a book's full name (or a common spoken form) counts — "is" or "am" must not
  /// become Isaiah or Amos. "First Corinthians", "1 John", "Song of Solomon" work.
  static int findSpoken(String heard) {
    final t = _norm(heard);
    if (t.isEmpty) return -1;
    final alias = _spoken[t];
    if (alias != null) return names.indexOf(alias);
    for (var i = 0; i < names.length; i++) {
      if (_norm(names[i]) == t) return i;
    }
    return -1;
  }

  /// Index of the book that [typed] names, or -1. "Jn" → John, "1 cor" → 1 Corinthians, "phil" → Philippians.
  static int find(String typed) {
    final t = _norm(typed);
    if (t.isEmpty) return -1;
    final alias = _aliases[t];
    if (alias != null) return names.indexOf(alias);
    for (var i = 0; i < names.length; i++) {
      if (_norm(names[i]) == t) return i;
    }
    for (var i = 0; i < names.length; i++) {
      if (_norm(names[i]).startsWith(t)) return i;
    }
    return -1;
  }
}

/// A Bible reference: book, chapter, and a verse or verse range (no verse = the whole chapter).
class BibleRef {
  const BibleRef({required this.book, required this.chapter, this.from, this.to});

  final int book; // index into BibleBooks.names
  final int chapter; // 1-based
  final int? from; // 1-based verse; null = whole chapter
  final int? to;

  String get bookName => BibleBooks.names[book];

  String get label {
    if (from == null) return '$bookName $chapter';
    if (to == null || to == from) return '$bookName $chapter:$from';
    return '$bookName $chapter:$from–$to';
  }

  /// Space after a chapter number adds the colon, so the verse can be typed next:
  /// "john 3" → "John 3:", "1 cor 13" → "1 Corinthians 13:", "ps 23" → "Psalms 23:".
  /// null when [typed] is not a book followed by a chapter (it already has a verse, or is a word search).
  static String? withColon(String typed) {
    final m = RegExp(r'^\s*([1-3]?\s*[A-Za-z][A-Za-z. ]*?)\s*(\d+)\s*$').firstMatch(typed);
    if (m == null) return null;
    final book = BibleBooks.find(m.group(1)!.trim());
    if (book < 0) return null;
    final chapter = int.parse(m.group(2)!);
    if (chapter < 1) return null;
    return '${BibleBooks.names[book]} $chapter:';
  }

  /// Reads what the operator types: "John 3:16", "Jn 3 16-17", "1 Cor 13:4-7", "Ps 23", "psalm 23.1".
  static BibleRef? parse(String input) {
    final m = RegExp(r'^\s*([1-3]?\s*[A-Za-z][A-Za-z. ]*?)\s*(\d+)(?:\s*[:. ]\s*(\d+)(?:\s*[-–—]\s*(\d+))?)?\s*$').firstMatch(input);
    if (m == null) return null;
    final book = BibleBooks.find(m.group(1)!);
    if (book < 0) return null;
    final chapter = int.parse(m.group(2)!);
    final from = m.group(3) == null ? null : int.parse(m.group(3)!);
    var to = m.group(4) == null ? null : int.parse(m.group(4)!);
    if (from != null && to != null && to < from) to = from;
    if (chapter < 1 || (from != null && from < 1)) return null;
    return BibleRef(book: book, chapter: chapter, from: from, to: to);
  }
}

/// One verse found by a word search.
class VerseHit {
  const VerseHit(this.ref, this.text);

  final BibleRef ref;
  final String text;
}

/// One Bible version. The King James Version (public domain) is inside the app as assets/bible/kjv.json;
/// others are added from files (see BibleImport / BibleStore) — only versions the church may use.
class Bible {
  Bible(this.translation, this._books, {this.name = '', this.copyright = ''});

  /// From an added version (always 66 books, empty where the file had none).
  factory Bible.fromData(BibleData d) => Bible(d.abbr, d.books, name: d.name, copyright: d.copyright);

  /// The abbreviation shown on slides: "KJV", "YCB".
  final String translation;

  /// Full name and copyright line, for the version menu.
  final String name;
  final String copyright;

  /// Does this version have [book] at all? (A New Testament on its own has no Genesis.)
  bool hasBook(int book) => chapterCount(book) > 0;

  /// [book][chapter][verse] → text (all 0-based).
  final List<List<List<String>>> _books;

  static Bible? _kjv;

  /// Loads the KJV once (about 4 MB; read on a background thread).
  static Future<Bible> kjv() async {
    final cached = _kjv;
    if (cached != null) return cached;
    final raw = await rootBundle.loadString('assets/bible/kjv.json');
    final books = await compute(_decode, raw);
    return _kjv = Bible('KJV', books, name: 'King James Version', copyright: 'Public domain');
  }

  static List<List<List<String>>> _decode(String raw) {
    final list = jsonDecode(raw) as List;
    return [
      for (final b in list)
        [
          for (final c in (b as Map)['c'] as List) [for (final v in c as List) v as String],
        ],
    ];
  }

  /// A small Bible for tests.
  @visibleForTesting
  factory Bible.fromBooks(List<List<List<String>>> books) => Bible('KJV', books);

  int chapterCount(int book) => book >= 0 && book < _books.length ? _books[book].length : 0;
  int verseCount(int book, int chapter) {
    if (chapter < 1 || chapter > chapterCount(book)) return 0;
    return _books[book][chapter - 1].length;
  }

  /// The verses of [ref] as (verse number, text). Out-of-range verses are left out.
  List<(int, String)> verses(BibleRef ref) {
    final n = verseCount(ref.book, ref.chapter);
    if (n == 0) return const [];
    final from = (ref.from ?? 1).clamp(1, n);
    final to = (ref.to ?? (ref.from == null ? n : from)).clamp(from, n);
    final chapter = _books[ref.book][ref.chapter - 1];
    return [for (var v = from; v <= to; v++) (v, chapter[v - 1])];
  }

  /// Slides for [ref], with "John 3:16 · KJV" underneath. [perSlide] verses share a slide
  /// (each starting with its number when there is more than one).
  List<SlideData> slides(BibleRef ref, {int perSlide = 1}) {
    final all = verses(ref);
    final n = perSlide < 1 ? 1 : perSlide;
    final out = <SlideData>[];
    for (var i = 0; i < all.length; i += n) {
      final part = all.sublist(i, i + n > all.length ? all.length : i + n);
      final first = part.first.$1, last = part.last.$1;
      final label = first == last ? '${ref.bookName} ${ref.chapter}:$first' : '${ref.bookName} ${ref.chapter}:$first–$last';
      final text = part.length == 1 ? part.first.$2 : part.map((v) => '${v.$1} ${v.$2}').join('\n');
      out.add(SlideData(group: label, text: text, footer: '$label · $translation'));
    }
    return out;
  }

  /// Every verse in plain lower-case words, for matching what the preacher reads aloud (built once).
  List<String>? _plain;
  final List<(int, int, int)> _plainRefs = [];

  /// Lower-case letters and single spaces only: "He restoreth my soul:" → "he restoreth my soul".
  static String plain(String s) =>
      s.toLowerCase().replaceAll(RegExp(r"[’']"), '').replaceAll(RegExp(r'[^a-z]+'), ' ').trim();

  /// Verses whose words contain [phrase] (already [plain]), first [limit].
  List<BibleRef> findPhrase(String phrase, {int limit = 3}) {
    if (phrase.split(' ').length < 4) return const [];
    _plainVerses();
    final out = <BibleRef>[];
    final all = _plain!;
    for (var i = 0; i < all.length; i++) {
      if (all[i].contains(phrase)) {
        final (b, c, v) = _plainRefs[i];
        out.add(BibleRef(book: b, chapter: c, from: v));
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  /// For each of [grams] (plain lower-case words), up to [cap] verses that contain it, in one pass.
  Map<String, List<BibleRef>> phraseHits(List<String> grams, {int cap = 6}) {
    _plainVerses();
    final out = {for (final g in grams) g: <BibleRef>[]};
    final all = _plain!;
    for (var i = 0; i < all.length; i++) {
      final t = all[i];
      for (final g in grams) {
        final list = out[g]!;
        if (list.length < cap && t.contains(g)) {
          final (b, c, v) = _plainRefs[i];
          list.add(BibleRef(book: b, chapter: c, from: v));
        }
      }
    }
    return out;
  }

  void _plainVerses() {
    if (_plain == null) {
      final list = <String>[];
      for (var b = 0; b < _books.length; b++) {
        for (var c = 0; c < _books[b].length; c++) {
          for (var v = 0; v < _books[b][c].length; v++) {
            list.add(plain(_books[b][c][v]));
            _plainRefs.add((b, c + 1, v + 1));
          }
        }
      }
      _plain = list;
    }
  }

  /// Verses containing every word of [query] ("love neighbour"), first [limit] in Bible order.
  /// Every verse in order: (book index, chapter, verse, text).
  Iterable<(int, int, int, String)> get allVerses sync* {
    for (var b = 0; b < _books.length; b++) {
      for (var c = 0; c < _books[b].length; c++) {
        for (var v = 0; v < _books[b][c].length; v++) {
          yield (b, c + 1, v + 1, _books[b][c][v]);
        }
      }
    }
  }

  List<VerseHit> search(String query, {int limit = 60}) {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.length > 1).toList();
    if (words.isEmpty) return const [];
    final hits = <VerseHit>[];
    for (var b = 0; b < _books.length; b++) {
      for (var c = 0; c < _books[b].length; c++) {
        final chapter = _books[b][c];
        for (var v = 0; v < chapter.length; v++) {
          final low = chapter[v].toLowerCase();
          if (words.every(low.contains)) {
            hits.add(VerseHit(BibleRef(book: b, chapter: c + 1, from: v + 1), chapter[v]));
            if (hits.length >= limit) return hits;
          }
        }
      }
    }
    return hits;
  }
}
