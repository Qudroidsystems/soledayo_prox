import 'bible.dart';

/// A Bible passage heard in the preacher's words.
class DetectedVerse {
  const DetectedVerse(this.ref,
      {required this.how, required this.heard, this.confidence = 1, this.text = '', this.relative = false, this.steps = 0, this.chapterSteps = 0});

  /// A step from the passage on the screens ("the next verse"), not a passage named.
  final bool relative;

  /// For a step: how many verses on (+) or back (−), or chapters.
  final int steps;
  final int chapterSteps;

  final BibleRef ref;

  /// 'reference' ("John chapter three verse sixteen"), 'quote' (the words of a verse being read) or
  /// 'phrase' (words close to a verse: a paraphrase, a half-remembered line, another version).
  final String how;

  /// How sure, 0–1 (a spoken reference is 1).
  final double confidence;

  /// The verse's words, when known.
  final String text;

  bool get isReference => how == 'reference';

  /// The words that were recognised, to show the operator why.
  final String heard;
}

/// Finds Bible passages in speech-to-text: spoken references and verses being read aloud.
///
/// It only ever suggests — the operator decides what goes on the screen.
class VerseDetector {
  VerseDetector._();

  static const _units = {
    'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9,
  };
  static const _teens = {
    'ten': 10, 'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16, 'seventeen': 17,
    'eighteen': 18, 'nineteen': 19,
  };
  static const _tens = {'twenty': 20, 'thirty': 30, 'forty': 40, 'fourty': 40, 'fifty': 50, 'sixty': 60, 'seventy': 70, 'eighty': 80, 'ninety': 90};

  /// Lower-case words with numbers as digits: "Psalm one hundred and nineteen verse 105" → "psalm 119 verse 105".
  /// "3:16" becomes "3 : 16".
  static List<String> tokens(String text) {
    final raw = text
        .toLowerCase()
        .replaceAll('-', ' ')
        .replaceAllMapped(RegExp(r'(\d+):(\d+)'), (m) => '${m[1]} : ${m[2]}')
        .replaceAll(RegExp(r"[^a-z0-9: ]"), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        // Speech engines write "verses" as "versus", and run "next verse" together.
        .expand((w) => switch (w) { 'versus' => ['verses'], 'nextverse' => ['next', 'verse'], 'vers' => ['verse'], _ => [w] })
        .toList();
    final out = <String>[];
    var i = 0;
    while (i < raw.length) {
      final w = raw[i];
      if (!_isNumberWord(w)) {
        out.add(w);
        i++;
        continue;
      }
      var value = 0;
      String? last; // unit | teen | tens | hundred
      var j = i;
      while (j < raw.length) {
        final t = raw[j];
        if (_units.containsKey(t) && last != 'unit' && last != 'teen') {
          value += _units[t]!;
          last = 'unit';
        } else if (_teens.containsKey(t) && last != 'unit' && last != 'teen' && last != 'tens') {
          value += _teens[t]!;
          last = 'teen';
        } else if (_tens.containsKey(t) && last != 'unit' && last != 'teen' && last != 'tens') {
          value += _tens[t]!;
          last = 'tens';
        } else if (t == 'hundred' && (last == 'unit' || last == null)) {
          value = (value == 0 ? 1 : value) * 100;
          last = 'hundred';
        } else if (t == 'and' && last == 'hundred' && j + 1 < raw.length && _isNumberWord(raw[j + 1]) && raw[j + 1] != 'hundred') {
          // "one hundred and nineteen"
        } else {
          break;
        }
        j++;
      }
      out.add('$value');
      i = j;
    }
    return out;
  }

  static bool _isNumberWord(String w) => _units.containsKey(w) || _teens.containsKey(w) || _tens.containsKey(w) || w == 'hundred';

  static int? _num(String t) => RegExp(r'^\d{1,3}$').hasMatch(t) ? int.parse(t) : null;

  /// Chapters in each book (Protestant canon), to check what was heard and to split run-together
  /// numbers: speech engines often write "John three sixteen" as "John 316".
  static const chapters = [
    50, 40, 27, 36, 34, 24, 21, 4, 31, 24, 22, 25, 29, 36, 10, 13, 10, 42, 150, 31, 12, 8, 66, 52, 5, 48, 12, 14, 3, 9, 1, 4, //
    7, 3, 3, 3, 2, 14, 4, 28, 16, 24, 21, 28, 16, 16, 13, 6, 6, 4, 4, 5, 3, 6, 4, 3, 1, 13, 5, 5, 3, 5, 1, 1, 1, 22,
  ];

  static const _ordinals = {
    'first': 1, 'second': 2, 'third': 3, 'fourth': 4, 'fifth': 5, 'sixth': 6, 'seventh': 7, 'eighth': 8, 'ninth': 9, 'tenth': 10,
    'eleventh': 11, 'twelfth': 12, 'thirteenth': 13, 'fourteenth': 14, 'fifteenth': 15, 'sixteenth': 16, 'seventeenth': 17,
    'eighteenth': 18, 'nineteenth': 19, 'twentieth': 20,
  };

  /// "8th", "23rd", "eighth" → 8, 23, 8.
  static int? _ordinal(String t) {
    final m = RegExp(r'^(\d{1,3})(st|nd|rd|th)$').firstMatch(t);
    if (m != null) return int.parse(m[1]!);
    return _ordinals[t];
  }

  /// Words that may sit between a book and its chapter: "John's gospel chapter 3", "Romans ch 8".
  static const _afterBook = {'s', 'gospel', 'chapter', 'chapters', 'ch', 'epistle', 'letter'};

  /// Words before a verse number: "and verse 5", "from verse 3", "at verse 2", "verse number 16".
  static const _beforeVerse = {'and', 'from', 'at', 'starting', 'beginning', 'with', 'in', 'number', 'reading'};
  static const _verseWords = {'verse', 'verses', 'vs', 'v', ':'};

  static int? _book(List<String> t, int i) {
    for (var n = 4; n >= 1; n--) {
      if (i + n > t.length) continue;
      final words = t.sublist(i, i + n);
      // The name must be words, apart from a leading 1 / 2 / 3.
      if (words.skip(1).any((w) => _num(w) != null) || words.any((w) => w == ':')) continue;
      final b = BibleBooks.findSpoken(words.join(' '));
      if (b >= 0) return b * 10 + n;
    }
    return null;
  }

  /// Spoken references in [text], in the order heard. [context] is the passage on the screens (or
  /// the last one heard), so "verse seventeen", "chapter four" and "the next verse" need no book.
  ///
  /// [relative]: also read steps such as "the next verse", "go back a verse", "the next chapter"
  /// (marked [DetectedVerse.relative]). The caller must act on each step only once.
  static List<DetectedVerse> references(String text, {BibleRef? context, bool relative = false}) {
    final t = tokens(text);
    final out = <DetectedVerse>[];
    var ctx = context;
    void add(BibleRef ref, int from, int to) {
      out.add(DetectedVerse(ref, how: 'reference', heard: t.sublist(from, to.clamp(from, t.length)).join(' ')));
      ctx = ref;
    }

    var i = 0;
    while (i < t.length) {
      // ---- "the 23rd psalm", "the eighth chapter of Romans"
      final ord = _ordinal(t[i]);
      if (ord != null && i + 1 < t.length) {
        if (t[i + 1] == 'psalm' && ord <= 150) {
          add(BibleRef(book: 18, chapter: ord), i, i + 2);
          i += 2;
          continue;
        }
        if (t[i + 1] == 'chapter' && i + 3 < t.length && (t[i + 2] == 'of' || t[i + 2] == 'in')) {
          var j = i + 3;
          if (j < t.length && t[j] == 'the') j++;
          if (j + 1 < t.length && t[j] == 'book' && t[j + 1] == 'of') j += 2;
          final bn = _book(t, j);
          if (bn != null && ord <= chapters[bn ~/ 10]) {
            j += bn % 10;
            final (from, to, used) = _verses(t, j);
            add(BibleRef(book: bn ~/ 10, chapter: ord, from: from, to: to), i, used);
            i = used;
            continue;
          }
        }
      }
      // ---- a book name (1 to 4 words: "john", "1 corinthians", "song of solomon") and its chapter
      final bn = _book(t, i);
      if (bn != null) {
        final book = bn ~/ 10;
        var j = i + bn % 10;
        var skipped = 0;
        while (j < t.length && skipped < 3 && _afterBook.contains(t[j])) {
          j++;
          skipped++;
        }
        final raw = j < t.length ? t[j] : '';
        final chapter = _num(raw);
        final max = chapters[book];
        if (chapter != null && chapter > 0 && chapter <= max) {
          j++;
          final (from, to, used) = _verses(t, j);
          add(BibleRef(book: book, chapter: chapter, from: from, to: to), i, used);
          i = used;
          continue;
        }
        // "Jude 24", "Obadiah 3": a one-chapter book's number is the verse.
        if (max == 1 && chapter != null && chapter > 1) {
          add(BibleRef(book: book, chapter: 1, from: chapter), i, j + 1);
          i = j + 1;
          continue;
        }
        // "John 316", "Romans 828": the chapter and verse heard as one number.
        final split = _split(raw, max);
        if (split != null) {
          add(BibleRef(book: book, chapter: split.$1, from: split.$2), i, j + 1);
          i = j + 1;
          continue;
        }
      }
      // ---- "chapter 4", "chapter 4 verse 2", "chapter 8 of Romans": the book heard after, or the one on the screens
      if (t[i] == 'chapter' && i + 1 < t.length && _num(t[i + 1]) != null) {
        final chapter = _num(t[i + 1])!;
        final (from, to, used) = _verses(t, i + 2);
        int? book;
        var end = used;
        if (used < t.length && (t[used] == 'of' || t[used] == 'in')) {
          var j = used + 1;
          if (j < t.length && t[j] == 'the') j++;
          if (j + 1 < t.length && t[j] == 'book' && t[j + 1] == 'of') j += 2;
          final b = _book(t, j);
          if (b != null) {
            book = b ~/ 10;
            end = j + b % 10;
          }
        }
        book ??= ctx?.book;
        if (book != null && chapter > 0 && chapter <= chapters[book]) {
          add(BibleRef(book: book, chapter: chapter, from: from, to: to), i, end);
          i = end;
          continue;
        }
      }
      // ---- "verse seventeen" with no book: the same chapter as the passage on the screens
      final c = ctx;
      if (c != null && (t[i] == 'verse' || t[i] == 'verses' || t[i] == 'vs') && i + 1 < t.length && _num(t[i + 1]) != null) {
        final (from, to, used) = _verses(t, i);
        if (from != null) {
          add(BibleRef(book: c.book, chapter: c.chapter, from: from, to: to), i, used);
          i = used;
          continue;
        }
      }
      // ---- "the next verse", "go back a verse", "two verses down", "the next chapter"
      if (relative && c != null) {
        final step = _step(t, i);
        if (step != null) {
          final (verses, chapters, used) = step;
          BibleRef? ref;
          if (chapters != 0) {
            final ch = c.chapter + chapters;
            if (ch >= 1 && ch <= VerseDetector.chapters[c.book]) ref = BibleRef(book: c.book, chapter: ch, from: 1);
          } else {
            final from = verses > 0 ? (c.to ?? c.from ?? 0) + verses : (c.from ?? 1) + verses;
            if (from >= 1) {
              ref = BibleRef(book: c.book, chapter: c.chapter, from: from);
            } else if (c.chapter > 1) {
              ref = BibleRef(book: c.book, chapter: c.chapter - 1, from: 1); // the listener finds the chapter's last verse
            }
          }
          if (ref != null) {
            out.add(DetectedVerse(ref, how: 'reference', heard: t.sublist(i, used).join(' '), relative: true, steps: verses, chapterSteps: chapters));
            ctx = ref;
            i = used;
            continue;
          }
        }
      }
      i++;
    }
    return out;
  }

  static const _forward = {'next', 'following', 'subsequent'};
  static const _back = {'previous', 'preceding', 'prior', 'previews'};

  /// "verse" as speech engines sometimes write it after "next" / "previous".
  static const _verseHeard = {'verse', 'verses', 'scripture', 'first', 'birth', 'vers', 'worse', 'purse', 'nurse', 'vs'};

  /// A step through the passage at [i]: (verses, chapters, next index), or null.
  /// "next verse", "the following verse", "verse after that", "one more verse", "another verse",
  /// "go back a verse", "back one verse", "one verse back", "previous verse", "the verse before",
  /// "2 verses down", "two verses back", "next chapter", "previous chapter".
  static (int, int, int)? _step(List<String> t, int i) {
    String at(int k) => k < t.length ? t[k] : '';
    final a = at(i), b = at(i + 1), c = at(i + 2);
    // next / previous verse or chapter
    if (_forward.contains(a) || _back.contains(a)) {
      final sign = _forward.contains(a) ? 1 : -1;
      if (b == 'chapter') return (0, sign, i + 2);
      if (_verseHeard.contains(b)) return (sign, 0, i + 2);
      // "the next two verses" is the next verse (and the one after: shown from the first)
      if (_num(b) != null && c == 'verses') return (sign, 0, i + 3);
    }
    // "verse after that" / "verse before that"
    if (a == 'verse' && (b == 'after' || b == 'before') && !RegExp(r'^\d').hasMatch(c)) {
      return (b == 'after' ? 1 : -1, 0, i + 2);
    }
    // "one more verse", "another verse"
    if ((a == '1' && b == 'more' && c == 'verse') || (a == 'another' && b == 'verse')) return (1, 0, a == '1' ? i + 3 : i + 2);
    // "forward a verse", "forward one verse", "go on a verse"
    if ((a == 'forward' || a == 'on' || a == 'ahead') && (b == 'a' || b == '1') && (c == 'verse' || c == 'more')) return (1, 0, i + 3);
    // "go back a verse", "back one verse", "back 2 verses", "back up a verse"
    if (a == 'back') {
      var k = i + 1;
      if (at(k) == 'up' || at(k) == 'to') k++;
      final n = at(k) == 'a' || at(k) == 'the' ? 1 : _num(at(k));
      if (n != null && (at(k + 1) == 'verse' || at(k + 1) == 'verses') && n <= 10) return (-n, 0, k + 2);
      if (at(k) == 'the' && _back.contains(at(k + 1)) && at(k + 2) == 'verse') return (-1, 0, k + 3);
    }
    // "1 verse back", "2 verses down / on / later / ahead / up / earlier"
    final n = _num(a);
    if (n != null && n <= 10 && (b == 'verse' || b == 'verses')) {
      if (const {'down', 'on', 'later', 'ahead', 'forward', 'further'}.contains(c)) return (n, 0, i + 3);
      if (const {'back', 'up', 'earlier', 'before', 'backward', 'backwards'}.contains(c)) return (-n, 0, i + 3);
    }
    // "skip a verse": the one after next
    if (a == 'skip' && (b == 'a' || b == '1') && c == 'verse') return (2, 0, i + 3);
    return null;
  }

  /// "316" for a book of 21 chapters → (3, 16). The longest chapter that the book has wins:
  /// Psalm "11910" → 119:10.
  static (int, int)? _split(String raw, int max) {
    if (!RegExp(r'^\d{2,6}$').hasMatch(raw)) return null;
    for (var k = raw.length - 1; k >= 1; k--) {
      final ch = int.parse(raw.substring(0, k));
      final rest = raw.substring(k);
      if (rest.startsWith('0')) continue;
      final v = int.parse(rest);
      if (ch >= 1 && ch <= max && v >= 1 && v <= 176) return (ch, v);
    }
    return null;
  }

  /// Reads "verse 16", ": 16", "16", "and verse 16", "from verse 3 to 5", "verses 16 to 18",
  /// "16 and 17" from [j]. Returns (from, to, next index).
  static (int?, int?, int) _verses(List<String> t, int j) {
    var k = j;
    // "and verse", "from verse", "at verse": the filler only counts before a verse word.
    var f = k;
    while (f < t.length && f - k < 2 && _beforeVerse.contains(t[f])) {
      f++;
    }
    if (f > k && f < t.length && _verseWords.contains(t[f])) k = f;
    if (k < t.length && _verseWords.contains(t[k])) {
      k++;
      if (k < t.length && t[k] == 'number') k++;
    }
    final from = k < t.length ? _num(t[k]) : null;
    if (from == null || from == 0) return (null, null, j);
    k++;
    int? to;
    var m = k;
    if (m < t.length && (t[m] == 'verse' || t[m] == 'verses')) m++; // "16 to verse 18"
    if (m + 1 < t.length && const ['to', 'through', 'till', 'until', 'and', 'thru'].contains(t[m])) {
      var n = m + 1;
      if (n < t.length && (t[n] == 'verse' || t[n] == 'verses')) n++;
      final v = n < t.length ? _num(t[n]) : null;
      if (v != null && v > from && v - from < 60) {
        to = v;
        k = n + 1;
      }
    }
    return (from, to, k);
  }

  /// Verses being read aloud: the last [words] words heard, matched against the Bible's text.
  static List<DetectedVerse> quotes(Bible bible, String text, {int words = 7}) {
    final plain = Bible.plain(text).split(' ').where((w) => w.isNotEmpty).toList();
    if (plain.length < words) return const [];
    final phrase = plain.sublist(plain.length - words).join(' ');
    final hits = bible.findPhrase(phrase, limit: 2);
    // Several verses with the same words: too common to be sure.
    if (hits.length != 1) return const [];
    return [DetectedVerse(hits.first, how: 'quote', heard: phrase)];
  }
}
