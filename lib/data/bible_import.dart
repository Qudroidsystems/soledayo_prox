import 'dart:convert';

/// One Bible translation as plain data: [books] is [book][chapter][verse] → text (all 0-based),
/// always 66 books in the usual order (Genesis … Revelation). Books a file doesn't have are empty.
class BibleData {
  BibleData({required this.abbr, required this.name, this.copyright = '', required this.books});

  /// Short name shown on the chip and the slide footer: "KJV", "YCB", "WEB".
  final String abbr;

  /// Full name: "Yoruba Contemporary Bible".
  final String name;

  /// Copyright / licence line (may be empty for public-domain texts).
  final String copyright;

  final List<List<List<String>>> books;

  int get bookCount => books.where((b) => b.isNotEmpty).length;

  int get verseCount {
    var n = 0;
    for (final b in books) {
      for (final c in b) {
        n += c.where((v) => v.isNotEmpty).length;
      }
    }
    return n;
  }

  /// Old Testament / New Testament / whole Bible, for the confirmation dialog.
  String get coverage {
    final n = bookCount;
    final ot = books.take(39).where((b) => b.isNotEmpty).length;
    if (n == 66) return 'Whole Bible';
    if (n == 39 && ot == 39) return 'Old Testament';
    if (n == 27 && ot == 0) return 'New Testament';
    return n == 1 ? '1 book' : '$n books';
  }

  BibleData copyWith({String? abbr, String? name, String? copyright}) =>
      BibleData(abbr: abbr ?? this.abbr, name: name ?? this.name, copyright: copyright ?? this.copyright, books: books);

  Map<String, dynamic> toJson() => {
        'format': 'soledayo-prox-bible',
        'version': 1,
        'abbr': abbr,
        'name': name,
        'copyright': copyright,
        'books': [
          for (final b in books) {'c': b},
        ],
      };

  static BibleData fromJson(Map m) => BibleData(
        abbr: '${m['abbr'] ?? 'BIBLE'}',
        name: '${m['name'] ?? m['abbr'] ?? 'Bible'}',
        copyright: '${m['copyright'] ?? ''}',
        books: _booksFromJson(m['books'] as List),
      );

  static List<List<List<String>>> _booksFromJson(List list) {
    final books = [
      for (final b in list)
        [
          for (final c in ((b is Map ? b['c'] : b) as List)) [for (final v in c as List) '$v'],
        ],
    ];
    while (books.length < 66) {
      books.add([]);
    }
    return books.take(66).toList();
  }
}

/// Reads Bible files into [BibleData].
///
/// Formats:
///  - USFM (`.usfm`, `.sfm`, `.txt`) — one file per book, as in the eBible.org downloads; pass all the books together
///  - USFX (`.xml`) — eBible.org's one-file XML
///  - OSIS (`.xml`) — CrossWire / SWORD, open-bibles
///  - Zefania XML (`.xml`)
///  - OpenSong Bibles (`.xmm` / `.xml`)
///  - VPL (`GEN 1:1 In the beginning…`, one verse per line)
///  - SoleXpro's own `.json` (and the built-in kjv.json layout)
///
/// Everything here is pure Dart (no Flutter), so it can run on a background isolate and in tests.
class BibleImport {
  BibleImport._();

  /// Reads one or more files that together make one Bible (for USFM: one file per book).
  /// [files] maps file name → file contents. Returns null if no verses were found.
  static BibleData? parse(Map<String, String> files) {
    final b = _Builder();
    final meta = _Meta();
    for (final e in files.entries) {
      _parseOne(e.key, _stripBom(e.value), b, meta);
    }
    if (b.json != null) return b.json;
    if (b.count == 0) return null;
    final first = files.keys.isEmpty ? 'Bible' : files.keys.first;
    final name = (meta.name ?? '').trim().isNotEmpty ? meta.name!.trim() : _nameFromFile(first);
    final abbr = _cleanAbbr(meta.abbr ?? '').isNotEmpty ? _cleanAbbr(meta.abbr!) : _abbrFromFile(first);
    return BibleData(abbr: abbr, name: name, copyright: _plain(meta.rights ?? ''), books: b.books);
  }

  /// Turns file bytes into text: UTF-8 if possible, otherwise Latin-1 (some older Zefania files).
  static String decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  }

  /// True for files worth reading inside a folder or .zip (skips images, HTML pages, licences…).
  static bool isBibleFile(String name) {
    final n = name.toLowerCase();
    if (n.contains('__macosx') || n.split('/').last.startsWith('.')) return false;
    return const ['.usfm', '.sfm', '.ptx', '.xml', '.xmm', '.osis', '.zef', '.json', '.vpl', '.txt']
        .any(n.endsWith);
  }

  // ------------------------------------------------------------------ book names

  /// USFM / USFX / VPL book codes, Genesis … Revelation.
  static const usfmCodes = [
    'GEN', 'EXO', 'LEV', 'NUM', 'DEU', 'JOS', 'JDG', 'RUT', '1SA', '2SA', '1KI', '2KI', '1CH', '2CH', 'EZR', 'NEH', //
    'EST', 'JOB', 'PSA', 'PRO', 'ECC', 'SNG', 'ISA', 'JER', 'LAM', 'EZK', 'DAN', 'HOS', 'JOL', 'AMO', 'OBA', 'JON', //
    'MIC', 'NAM', 'HAB', 'ZEP', 'HAG', 'ZEC', 'MAL', //
    'MAT', 'MRK', 'LUK', 'JHN', 'ACT', 'ROM', '1CO', '2CO', 'GAL', 'EPH', 'PHP', 'COL', '1TH', '2TH', '1TI', '2TI', //
    'TIT', 'PHM', 'HEB', 'JAS', '1PE', '2PE', '1JN', '2JN', '3JN', 'JUD', 'REV',
  ];

  /// OSIS book codes, Genesis … Revelation.
  static const osisCodes = [
    'Gen', 'Exod', 'Lev', 'Num', 'Deut', 'Josh', 'Judg', 'Ruth', '1Sam', '2Sam', '1Kgs', '2Kgs', '1Chr', '2Chr', //
    'Ezra', 'Neh', 'Esth', 'Job', 'Ps', 'Prov', 'Eccl', 'Song', 'Isa', 'Jer', 'Lam', 'Ezek', 'Dan', 'Hos', 'Joel', //
    'Amos', 'Obad', 'Jonah', 'Mic', 'Nah', 'Hab', 'Zeph', 'Hag', 'Zech', 'Mal', //
    'Matt', 'Mark', 'Luke', 'John', 'Acts', 'Rom', '1Cor', '2Cor', 'Gal', 'Eph', 'Phil', 'Col', '1Thess', '2Thess', //
    '1Tim', '2Tim', 'Titus', 'Phlm', 'Heb', 'Jas', '1Pet', '2Pet', '1John', '2John', '3John', 'Jude', 'Rev',
  ];

  /// English names (for OpenSong and Zefania files that have names but no numbers).
  static const englishNames = [
    'Genesis', 'Exodus', 'Leviticus', 'Numbers', 'Deuteronomy', 'Joshua', 'Judges', 'Ruth', '1 Samuel', '2 Samuel', //
    '1 Kings', '2 Kings', '1 Chronicles', '2 Chronicles', 'Ezra', 'Nehemiah', 'Esther', 'Job', 'Psalms', 'Proverbs', //
    'Ecclesiastes', 'Song of Solomon', 'Isaiah', 'Jeremiah', 'Lamentations', 'Ezekiel', 'Daniel', 'Hosea', 'Joel', //
    'Amos', 'Obadiah', 'Jonah', 'Micah', 'Nahum', 'Habakkuk', 'Zephaniah', 'Haggai', 'Zechariah', 'Malachi', //
    'Matthew', 'Mark', 'Luke', 'John', 'Acts', 'Romans', '1 Corinthians', '2 Corinthians', 'Galatians', 'Ephesians', //
    'Philippians', 'Colossians', '1 Thessalonians', '2 Thessalonians', '1 Timothy', '2 Timothy', 'Titus', 'Philemon', //
    'Hebrews', 'James', '1 Peter', '2 Peter', '1 John', '2 John', '3 John', 'Jude', 'Revelation',
  ];

  static const _osisAliases = {'psa': 'ps', 'psalm': 'ps', 'psalms': 'ps', 'sng': 'song', 'ezk': 'ezek', 'jdg': 'judg'};

  static int _usfmBook(String code) => usfmCodes.indexOf(code.trim().toUpperCase());

  static int _osisBook(String code) {
    var c = code.trim().toLowerCase();
    c = _osisAliases[c] ?? c;
    for (var i = 0; i < osisCodes.length; i++) {
      if (osisCodes[i].toLowerCase() == c) return i;
    }
    final u = _usfmBook(code);
    return u;
  }

  static String _normName(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static int _englishBook(String name) {
    var n = name.trim();
    n = n.replaceFirst(RegExp(r'^III\s+', caseSensitive: false), '3 ');
    n = n.replaceFirst(RegExp(r'^II\s+', caseSensitive: false), '2 ');
    n = n.replaceFirst(RegExp(r'^I\s+', caseSensitive: false), '1 ');
    final t = _normName(n);
    if (t.isEmpty) return -1;
    const extra = {'psalm': 18, 'songofsongs': 21, 'canticles': 21, 'revelations': 65, 'revelationofjohn': 65};
    if (extra.containsKey(t)) return extra[t]!;
    for (var i = 0; i < englishNames.length; i++) {
      if (_normName(englishNames[i]) == t) return i;
    }
    return -1;
  }

  // ------------------------------------------------------------------ dispatch

  static void _parseOne(String fileName, String text, _Builder b, _Meta meta) {
    final lower = fileName.toLowerCase();
    final head = text.length > 4000 ? text.substring(0, 4000) : text;
    if (lower.endsWith('.json') || head.trimLeft().startsWith('{') || head.trimLeft().startsWith('[')) {
      _json(text, b);
    } else if (head.contains('<XMLBIBLE') || head.contains('<xmlbible')) {
      _zefania(text, b, meta);
    } else if (head.contains('<osis')) {
      _osis(text, b, meta);
    } else if (head.contains('<usfx')) {
      _usfx(text, b, meta);
    } else if (RegExp(r'<bible[\s>]').hasMatch(head)) {
      _openSong(text, b);
    } else if (RegExp(r'^\s*\\(id|c|v|h|mt\d?)\s', multiLine: true).hasMatch(head) || text.contains('\\v ')) {
      _usfm(fileName, text, b, meta);
    } else if (RegExp(r'^[1-4A-Z]{3} \d+:\d+ ', multiLine: true).hasMatch(head)) {
      _vpl(text, b);
    }
  }

  // ------------------------------------------------------------------ JSON

  static void _json(String text, _Builder b) {
    try {
      final data = jsonDecode(text);
      if (data is Map && data['books'] is List) {
        b.json = BibleData.fromJson(data);
      } else if (data is List) {
        b.json = BibleData(abbr: 'BIBLE', name: 'Bible', books: BibleData._booksFromJson(data));
      }
    } on FormatException {
      // not JSON after all
    }
  }

  // ------------------------------------------------------------------ Zefania XML

  static void _zefania(String text, _Builder b, _Meta meta) {
    final root = RegExp(r'<XMLBIBLE\b([^>]*)>', caseSensitive: false).firstMatch(text);
    meta.name ??= _attr(root?[1] ?? '', 'biblename');
    final info = RegExp(r'<INFORMATION\b[^>]*>([\s\S]*?)</INFORMATION>', caseSensitive: false).firstMatch(text)?[1] ?? '';
    meta.name ??= _element(info, 'title');
    meta.abbr ??= _element(info, 'identifier');
    meta.rights ??= _element(info, 'rights');

    final bookRe = RegExp(r'<BIBLEBOOK\b([^>]*)>([\s\S]*?)</BIBLEBOOK>', caseSensitive: false);
    final chapRe = RegExp(r'<CHAPTER\b([^>]*)>([\s\S]*?)</CHAPTER>', caseSensitive: false);
    final versRe = RegExp(r'<VERS\b([^>]*?)(?:/>|>([\s\S]*?)</VERS>)', caseSensitive: false);
    var order = 0;
    for (final bm in bookRe.allMatches(text)) {
      final attrs = bm[1]!;
      var book = (_int(_attr(attrs, 'bnumber')) ?? 0) - 1;
      if (book < 0 || book > 65) book = _englishBook(_attr(attrs, 'bname') ?? '');
      if (book < 0) book = order;
      order = book + 1;
      if (book > 65) continue;
      for (final cm in chapRe.allMatches(bm[2]!)) {
        final chapter = _int(_attr(cm[1]!, 'cnumber'));
        if (chapter == null) continue;
        for (final vm in versRe.allMatches(cm[2]!)) {
          final verse = _int(_attr(vm[1]!, 'vnumber'));
          if (verse == null) continue;
          b.add(book, chapter, verse, _plain(_dropNotes(vm[2] ?? '')));
        }
      }
    }
  }

  // ------------------------------------------------------------------ OpenSong

  static void _openSong(String text, _Builder b) {
    final bookRe = RegExp(r'<b\b([^>]*)>([\s\S]*?)</b>');
    final chapRe = RegExp(r'<c\b([^>]*)>([\s\S]*?)</c>');
    final versRe = RegExp(r'<v\b([^>]*?)(?:/>|>([\s\S]*?)</v>)');
    final books = bookRe.allMatches(text).toList();
    // Books named in another language are matched by position (a New Testament on its own starts at Matthew).
    final offset = books.length == 27 ? 39 : 0;
    for (var i = 0; i < books.length; i++) {
      var book = _englishBook(_attr(books[i][1]!, 'n') ?? '');
      if (book < 0) book = i + offset;
      if (book > 65) continue;
      var chapterNo = 0;
      for (final cm in chapRe.allMatches(books[i][2]!)) {
        chapterNo = _int(_attr(cm[1]!, 'n')) ?? chapterNo + 1;
        var verseNo = 0;
        for (final vm in versRe.allMatches(cm[2]!)) {
          verseNo = _int(_attr(vm[1]!, 'n')) ?? verseNo + 1;
          b.add(book, chapterNo, verseNo, _plain(_dropNotes(vm[2] ?? '')));
        }
      }
    }
  }

  // ------------------------------------------------------------------ OSIS

  static void _osis(String text, _Builder b, _Meta meta) {
    final osisText = RegExp(r'<osisText\b([^>]*)>').firstMatch(text);
    final work = _attr(osisText?[1] ?? '', 'osisIDWork');
    if (work != null && work.isNotEmpty) meta.abbr ??= work.split('.').last;
    final header = RegExp(r'<header\b[^>]*>([\s\S]*?)</header>').firstMatch(text)?[1] ?? '';
    final workEl = RegExp(r'<work\b[^>]*>([\s\S]*?)</work>').firstMatch(header)?[1] ?? '';
    meta.name ??= _element(workEl, 'title');
    meta.rights ??= _element(workEl, 'rights');

    final tagRe = RegExp(r'<verse\b([^>]*?)(/?)>|</verse>');
    String? ref;
    var start = 0;
    void close(int end) {
      final r = ref;
      if (r == null) return;
      ref = null;
      var t = text.substring(start, end);
      // A milestone verse with no end marker stops at the next chapter or book.
      final stop = RegExp(r'<chapter\b|<div\b|</div>').firstMatch(t);
      if (stop != null) t = t.substring(0, stop.start);
      final parts = r.split(RegExp(r'\s+')).first.split(':').last.split('.');
      if (parts.length < 3) return;
      final book = _osisBook(parts[0]);
      final chapter = _int(parts[1]);
      final verse = _int(parts[2]);
      if (book < 0 || chapter == null || verse == null) return;
      b.add(book, chapter, verse, _plain(_dropNotes(t)));
    }

    for (final m in tagRe.allMatches(text)) {
      final attrs = m[1];
      if (attrs == null) {
        close(m.start); // </verse>
        continue;
      }
      final osisId = _attr(attrs, 'osisID');
      final eId = _attr(attrs, 'eID');
      close(m.start);
      if (eId != null || osisId == null) continue;
      ref = osisId;
      start = m.end;
    }
    close(text.length);
  }

  // ------------------------------------------------------------------ USFX

  static void _usfx(String text, _Builder b, _Meta meta) {
    final bookRe = RegExp(r'<book\b([^>]*)>([\s\S]*?)</book>');
    final markRe = RegExp(r'<(c|v)\b([^>]*?)/>|<ve\s*/>');
    for (final bm in bookRe.allMatches(text)) {
      final book = _usfmBook(_attr(bm[1]!, 'id') ?? '');
      final body = bm[2]!;
      if (book < 0) continue;
      final idLine = RegExp(r'<id\b[^>]*>([^<]*)</id>').firstMatch(body)?[1]?.trim();
      if (idLine != null && idLine.isNotEmpty) meta.name ??= idLine;
      int? chapter;
      int? verse;
      var start = 0;
      void close(int end) {
        if (chapter != null && verse != null) b.add(book, chapter, verse!, _plain(_dropNotes(body.substring(start, end))));
        verse = null;
      }

      for (final m in markRe.allMatches(body)) {
        close(m.start);
        if (m[1] == 'c') {
          chapter = _int(_attr(m[2]!, 'id'));
        } else if (m[1] == 'v') {
          verse = _int(_attr(m[2]!, 'id'));
          start = m.end;
        }
      }
      close(body.length);
    }
  }

  // ------------------------------------------------------------------ USFM

  static final _usfmDropLines = RegExp(
    r'^[ \t]*\\(?:id|ide|rem|h\d*|toc\d*|toca\d*|mt\d*|mte\d*|imt\d*|imte\d*|is\d*|ip|ipi|im|imi|ipq|imq|ipr|iq\d*|ib|ili\d*|iot|io\d*|iex|ie|s\d*|ms\d*|mr|r|sr|sd\d*|sp|d|cl|cd|sts|usfm|periph|lit|restore)\b[^\n]*',
    multiLine: true,
  );
  static final _usfmNotes = RegExp(r'\\(fe|f|ef|ex|x|fig|va|vp|ca|rq|cat)\s[\s\S]*?\\\1\*');
  static final _usfmAttrs = RegExp(r'\|[^\\|]*?(?=\\\+?[a-z]+\d*\*)');
  static final _usfmClose = RegExp(r'\\\+?[a-z]+\d*\*');
  static final _usfmMark = RegExp(r'\\c\s+(\d+)|\\v\s+(\d+)\S*\s?');
  static final _usfmAny = RegExp(r'\\\+?[a-z]+\d*\s?');

  static void _usfm(String fileName, String text, _Builder b, _Meta meta) {
    var s = text.replaceAll('\r', '');
    final id = RegExp(r'^\s*\\id\s+([0-9A-Za-z]{3})([^\n]*)', multiLine: true).firstMatch(s);
    var book = id == null ? -1 : _usfmBook(id[1]!);
    if (book < 0) {
      // eBible.org names files like "02-GENyor.usfm" or "41MATWEB.SFM".
      final m = RegExp(r'(?:^|[^A-Z0-9])\d*-?([1-3A-Z][A-Z]{2})', caseSensitive: false).firstMatch(fileName.split('/').last);
      if (m != null) book = _usfmBook(m[1]!);
    }
    if (book < 0) return;
    // "\id JHN 43-JHN-yor.sfm Yoruba Contemporary Bible" → "Yoruba Contemporary Bible"
    final rest = (id?[2] ?? '')
        .replaceFirst(RegExp(r'^[\s\-–—:]+'), '')
        .replaceFirst(RegExp(r'^\S+\.(?:u?sfm|ptx|txt)\b\s*', caseSensitive: false), '')
        .trim();
    if (rest.isNotEmpty) meta.name ??= rest;

    s = s.replaceAll(_usfmDropLines, '');
    s = s.replaceAll(_usfmNotes, '');
    s = s.replaceAll(_usfmAttrs, '');
    s = s.replaceAll(_usfmClose, '');

    int? chapter;
    int? verse;
    var start = 0;
    void close(int end) {
      if (chapter != null && verse != null) {
        final t = s.substring(start, end).replaceAll(_usfmAny, ' ').replaceAll('~', ' ').replaceAll('//', ' ');
        b.add(book, chapter, verse!, _plain(t));
      }
      verse = null;
    }

    for (final m in _usfmMark.allMatches(s)) {
      close(m.start);
      if (m[1] != null) {
        chapter = int.parse(m[1]!);
      } else {
        verse = int.parse(m[2]!);
        start = m.end;
      }
    }
    close(s.length);
  }

  // ------------------------------------------------------------------ VPL

  static void _vpl(String text, _Builder b) {
    final re = RegExp(r'^([1-4A-Z]{3})\s+(\d+):(\d+)\s+(.*)$', multiLine: true);
    for (final m in re.allMatches(text)) {
      final book = _usfmBook(m[1]!);
      if (book < 0) continue;
      b.add(book, int.parse(m[2]!), int.parse(m[3]!), _plain(m[4]!));
    }
  }

  // ------------------------------------------------------------------ helpers

  static String _stripBom(String s) => s.startsWith('\uFEFF') ? s.substring(1) : s;

  static String? _attr(String tagAttrs, String name) {
    final m = RegExp('\\b$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')').firstMatch(tagAttrs);
    if (m == null) return null;
    return _entities(m[1] ?? m[2] ?? '');
  }

  static String? _element(String xml, String name) {
    final m = RegExp('<$name\\b[^>]*>([\\s\\S]*?)</$name>', caseSensitive: false).firstMatch(xml);
    final t = m == null ? '' : _plain(m[1]!);
    return t.isEmpty ? null : t;
  }

  static int? _int(String? s) => s == null ? null : int.tryParse(RegExp(r'\d+').firstMatch(s)?[0] ?? '');

  /// Footnotes, cross references, headings inside a verse and other text that is not read aloud.
  static final _notes = RegExp(
    r'<(note|NOTE|f|fe|x|fig|title|rdg|s|DIV|XREF)\b[^>]*?(?<!/)>[\s\S]*?</\1>',
  );

  static String _dropNotes(String s) => s.replaceAll(_notes, ' ');

  /// Text without tags, entities decoded, spaces tidied.
  static String _plain(String s) => _entities(s.replaceAll(RegExp(r'<[^>]*>'), ' '))
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r' ([,.;:!?)])'), (m) => m[1]!)
      .trim();

  static String _entities(String s) => s.replaceAllMapped(
        RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos|nbsp);'),
        (m) {
          final g = m[1]!;
          if (g.startsWith('#x')) return String.fromCharCode(int.parse(g.substring(2), radix: 16));
          if (g.startsWith('#')) return String.fromCharCode(int.parse(g.substring(1)));
          return const {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' '}[g]!;
        },
      );

  static String _baseName(String fileName) {
    var n = fileName.split(RegExp(r'[/\\]')).last;
    final dot = n.lastIndexOf('.');
    if (dot > 0) n = n.substring(0, dot);
    return n.replaceAll(RegExp(r'[_\-]?(usfm|usfx|osis|zefania|sfm|vpl|xml|html?)$', caseSensitive: false), '');
  }

  static String _nameFromFile(String fileName) {
    final n = _baseName(fileName).replaceAll(RegExp(r'[_\-.]+'), ' ').trim();
    return n.isEmpty ? 'Bible' : n;
  }

  static String _abbrFromFile(String fileName) {
    final first = _baseName(fileName).split(RegExp(r'[_\-. ]+')).firstWhere((p) => p.isNotEmpty, orElse: () => 'BIBLE');
    final a = _cleanAbbr(first);
    return a.isEmpty ? 'BIBLE' : a;
  }

  /// "Bible.en.kjv" → "KJV"; keeps letters and digits, at most 8.
  static String _cleanAbbr(String s) {
    final a = s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return a.length > 8 ? a.substring(0, 8) : a;
  }
}

class _Meta {
  String? name;
  String? abbr;
  String? rights;
}

/// Collects verses into the 66-book layout, filling any gaps with empty verses.
class _Builder {
  final books = List.generate(66, (_) => <List<String>>[]);
  int count = 0;
  BibleData? json;

  void add(int book, int chapter, int verse, String text) {
    if (book < 0 || book > 65 || chapter < 1 || verse < 1 || chapter > 200 || verse > 200) return;
    final chapters = books[book];
    while (chapters.length < chapter) {
      chapters.add(<String>[]);
    }
    final verses = chapters[chapter - 1];
    while (verses.length < verse) {
      verses.add('');
    }
    if (text.isEmpty) return;
    final old = verses[verse - 1];
    if (old.isEmpty) count++;
    verses[verse - 1] = old.isEmpty ? text : '$old $text';
  }
}
