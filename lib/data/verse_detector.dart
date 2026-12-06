import 'bible.dart';

/// A Bible passage heard in the preacher's words.
class DetectedVerse {
  const DetectedVerse(this.ref, {required this.how, required this.heard});

  final BibleRef ref;

  /// 'reference' ("John chapter three verse sixteen") or 'quote' (the words of a verse being read).
  final String how;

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

  /// Spoken references in [text], in the order heard. [context] is the last passage, so
  /// "verse seventeen" on its own means the next verse of the same chapter.
  static List<DetectedVerse> references(String text, {BibleRef? context}) {
    final t = tokens(text);
    final out = <DetectedVerse>[];
    var ctx = context;
    var i = 0;
    while (i < t.length) {
      // ---- a book name (1 to 4 words: "john", "1 corinthians", "song of solomon")
      int book = -1, len = 0;
      for (var n = 4; n >= 1; n--) {
        if (i + n > t.length) continue;
        final words = t.sublist(i, i + n);
        // The name must be words, apart from a leading 1 / 2 / 3.
        if (words.skip(1).any((w) => _num(w) != null) || words.any((w) => w == ':')) continue;
        final b = BibleBooks.findSpoken(words.join(' '));
        if (b >= 0) {
          book = b;
          len = n;
          break;
        }
      }
      if (book >= 0) {
        var j = i + len;
        if (j < t.length && t[j] == 'chapter') j++;
        final chapter = j < t.length ? _num(t[j]) : null;
        if (chapter != null && chapter > 0) {
          j++;
          final (from, to, used) = _verses(t, j);
          final ref = BibleRef(book: book, chapter: chapter, from: from, to: to);
          out.add(DetectedVerse(ref, how: 'reference', heard: t.sublist(i, used).join(' ')));
          ctx = ref;
          i = used;
          continue;
        }
      }
      // ---- "verse seventeen" with no book: the same chapter as the last passage
      if (ctx != null && (t[i] == 'verse' || t[i] == 'verses') && i + 1 < t.length && _num(t[i + 1]) != null) {
        final (from, to, used) = _verses(t, i);
        if (from != null) {
          final ref = BibleRef(book: ctx.book, chapter: ctx.chapter, from: from, to: to);
          out.add(DetectedVerse(ref, how: 'reference', heard: t.sublist(i, used).join(' ')));
          ctx = ref;
          i = used;
          continue;
        }
      }
      i++;
    }
    return out;
  }

  /// Reads "verse 16", ": 16", "16", "verses 16 to 18", "16 and 17" from [j]. Returns (from, to, next index).
  static (int?, int?, int) _verses(List<String> t, int j) {
    var k = j;
    if (k < t.length && (t[k] == 'verse' || t[k] == 'verses' || t[k] == 'vs' || t[k] == ':')) k++;
    final from = k < t.length ? _num(t[k]) : null;
    if (from == null || from == 0) return (null, null, j);
    k++;
    int? to;
    if (k + 1 < t.length && const ['to', 'through', 'till', 'until', 'and'].contains(t[k]) && _num(t[k + 1]) != null) {
      final v = _num(t[k + 1])!;
      if (v > from && v - from < 60) {
        to = v;
        k += 2;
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
