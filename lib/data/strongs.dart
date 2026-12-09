import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

/// One word of Strong's Greek or Hebrew dictionary ("G26" agápē, "H853" ʼêth).
class StrongsEntry {
  const StrongsEntry({
    required this.id,
    required this.lemma,
    required this.translit,
    this.pron = '',
    this.definition = '',
    this.kjvUsage = '',
    this.derivation = '',
  });

  final String id; // G26, H853
  final String lemma; // ἀγάπη
  final String translit; // agápē
  final String pron; // pronunciation help (Hebrew)
  final String definition; // Strong's definition
  final String kjvUsage; // how the KJV translates it
  final String derivation; // "from G25 (ἀγαπάω);"

  bool get isGreek => id.startsWith('G');
  String get language => isGreek ? 'Greek' : 'Hebrew';

  /// A short title for the card: the first words of the KJV usage ("charity, dear, love").
  String get gloss {
    final k = kjvUsage.replaceAll(RegExp(r'\([^)]*\)'), '').replaceAll(RegExp(r'[×.]'), '').trim();
    final parts = k.split(RegExp(r'\s*,\s*')).where((x) => x.isNotEmpty).take(3).toList();
    return parts.isEmpty ? translit : parts.join(', ');
  }

  /// The Strong's numbers named in the derivation, so the card can link to them.
  List<String> get related => [for (final m in RegExp(r'\b([GH]\d+)\b').allMatches(derivation)) m.group(1)!];

  Map<String, dynamic> toJson() => {'id': id, 'lemma': lemma, 'translit': translit, 'pron': pron, 'def': definition, 'kjv': kjvUsage, 'der': derivation};

  static StrongsEntry fromJson(Map<String, dynamic> j) => StrongsEntry(
        id: '${j['id'] ?? ''}',
        lemma: '${j['lemma'] ?? ''}',
        translit: '${j['translit'] ?? ''}',
        pron: '${j['pron'] ?? ''}',
        definition: '${j['def'] ?? ''}',
        kjvUsage: '${j['kjv'] ?? ''}',
        derivation: '${j['der'] ?? ''}',
      );
}

/// A piece of a verse with the Strong's numbers behind it: "In the beginning" [H7225].
class StrongsToken {
  const StrongsToken(this.text, [this.numbers = const []]);

  final String text;
  final List<String> numbers;
}

/// A spoken Greek or Hebrew word recognised in the sermon ("agapi" → G26 agápē).
class SpokenWord {
  const SpokenWord(this.entry, {required this.heard, required this.score});

  final StrongsEntry entry;
  final String heard;
  final double score; // 0–1
}

/// The KJV with Strong's numbers (CrossWire's KJV module) and Strong's Greek and Hebrew
/// dictionaries (Open Scriptures, CC BY-SA). Both are inside the app and work offline.
class Strongs {
  Strongs._(this._books, this._dict, this._freq);

  static Strongs? _loaded;
  static Future<Strongs>? _loading;

  /// The data once loaded (null until [load] finished).
  static Strongs? get loaded => _loaded;

  final List<List<List<String>>> _books; // book → chapter → verse with <G123 G456> tags
  final Map<String, List<String>> _dict; // G26 → [lemma, translit, pron, def, kjv, derivation]
  final Map<String, int> _freq; // how often each number is used (to prefer common words)

  /// Loads both files (about 2.5 MB packed) in the background, once.
  static Future<Strongs> load() {
    if (_loaded != null) return Future.value(_loaded);
    return _loading ??= () async {
      final bible = (await rootBundle.load('assets/bible/strongs/kjv_strongs.json.gz')).buffer.asUint8List();
      final dict = (await rootBundle.load('assets/bible/strongs/strongs_dictionary.json.gz')).buffer.asUint8List();
      final s = await Isolate.run(() => fromBytes(bible, dict));
      _loaded = s;
      return s;
    }();
  }

  /// Builds from the two gzip files (also used by tests).
  static Strongs fromBytes(List<int> bibleGz, List<int> dictGz) {
    final b = jsonDecode(utf8.decode(GZipCodec().decode(bibleGz))) as Map<String, dynamic>;
    final books = [
      for (final book in b['books'] as List)
        [
          for (final ch in book as List) [for (final v in ch as List) '$v'],
        ],
    ];
    final d = jsonDecode(utf8.decode(GZipCodec().decode(dictGz))) as Map<String, dynamic>;
    final dict = {for (final e in d.entries) e.key: [for (final x in e.value as List) '$x']};
    final freq = <String, int>{};
    final tag = RegExp(r'<([^>]+)>');
    for (final book in books) {
      for (final ch in book) {
        for (final v in ch) {
          for (final m in tag.allMatches(v)) {
            for (final n in m.group(1)!.split(' ')) {
              freq[n] = (freq[n] ?? 0) + 1;
            }
          }
        }
      }
    }
    return Strongs._(books, dict, freq);
  }

  /// Builds from data in memory (tests).
  static Strongs fromData(List<List<List<String>>> books, Map<String, List<String>> dict) => Strongs._(books, dict, const {});

  StrongsEntry? entry(String id) {
    final e = _dict[id];
    if (e == null) return null;
    String at(int i) => i < e.length ? e[i] : '';
    return StrongsEntry(id: id, lemma: at(0), translit: at(1), pron: at(2), definition: at(3), kjvUsage: at(4), derivation: at(5));
  }

  bool hasVerse(int book, int chapter, int verse) =>
      book >= 0 && book < _books.length && chapter >= 1 && chapter <= _books[book].length && verse >= 1 && verse <= _books[book][chapter - 1].length;

  /// The pieces of one verse with their Strong's numbers.
  List<StrongsToken> verse(int book, int chapter, int verse) {
    if (!hasVerse(book, chapter, verse)) return const [];
    return parseTagged(_books[book][chapter - 1][verse - 1]);
  }

  /// "In the beginning<H7225> God<H430>." → [In the beginning·H7225] [ God·H430] [.]
  static List<StrongsToken> parseTagged(String s) {
    final out = <StrongsToken>[];
    var at = 0;
    for (final m in RegExp(r'<([^>]+)>').allMatches(s)) {
      final text = s.substring(at, m.start);
      out.add(StrongsToken(text, m.group(1)!.split(' ')));
      at = m.end;
    }
    if (at < s.length) out.add(StrongsToken(s.substring(at)));
    return out;
  }

  // ------------------------------------------------------------------ spoken words

  /// A sound-alike key for a transliteration or a heard word: no accents, similar sounds joined
  /// ("agápē" and "agapi" → "akapi"; "chesed" and "hesed" → "hesit").
  static String soundKey(String s) {
    var t = s.toLowerCase();
    const accents = {
      'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ā': 'a', 'ă': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ĕ': 'e', //
      'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'ō': 'o', 'ú': 'u', 'ù': 'u', //
      'û': 'u', 'ü': 'u', 'ū': 'u', 'ý': 'y', 'ç': 's', 'ñ': 'n', 'š': 'sh', 'ṣ': 's', 'ṭ': 't', 'ḥ': 'h', 'ʻ': '', 'ʼ': '', 'ʽ': '', '’': '', "'": '',
    };
    final b = StringBuffer();
    for (final ch in t.split('')) {
      b.write(accents[ch] ?? ch);
    }
    t = b.toString().replaceAll(RegExp(r'[^a-z]'), '');
    t = t
        .replaceAll('ph', 'f')
        .replaceAll('ch', 'h')
        .replaceAll('kh', 'h')
        .replaceAll('th', 't')
        .replaceAll('sh', 's')
        .replaceAll('ts', 's')
        .replaceAll('tz', 's')
        .replaceAll('c', 'k')
        .replaceAll('q', 'k')
        .replaceAll('g', 'k')
        .replaceAll('d', 't')
        .replaceAll('b', 'p')
        .replaceAll('v', 'f')
        .replaceAll('ow', 'o')
        .replaceAll('w', 'u')
        .replaceAll('y', 'i')
        .replaceAll('e', 'i')
        .replaceAll('ou', 'u');
    t = t.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);
    return t;
  }

  static int _distance(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 0; i < a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0);
      cur[0] = i + 1;
      for (var j = 0; j < b.length; j++) {
        final cost = a[i] == b[j] ? 0 : 1;
        cur[j + 1] = [cur[j] + 1, prev[j + 1] + 1, prev[j] + cost].reduce((x, y) => x < y ? x : y);
      }
      prev = cur;
    }
    return prev[b.length];
  }

  Map<String, List<String>>? _byKey;

  /// Sound-alike key → numbers (built on first use).
  Map<String, List<String>> get _keys {
    final k = _byKey;
    if (k != null) return k;
    final m = <String, List<String>>{};
    for (final e in _dict.entries) {
      final key = soundKey(e.value.length > 1 ? e.value[1] : '');
      if (key.length < 3) continue;
      (m[key] ??= []).add(e.key);
    }
    for (final l in m.values) {
      l.sort((a, b) => (_freq[b] ?? 0).compareTo(_freq[a] ?? 0));
    }
    return _byKey = m;
  }

  /// English words of the KJV (not names), so a heard English word is never taken for Greek or Hebrew.
  Set<String>? _english;
  Set<String> get english {
    final e = _english;
    if (e != null) return e;
    final s = <String>{};
    final word = RegExp(r"[A-Za-z]+(?:[-–][A-Za-z]+)*"); // "Jehovah-shalom" stays one name
    for (final book in _books) {
      for (final ch in book) {
        for (final v in ch) {
          for (final m in word.allMatches(v.replaceAll(RegExp(r'<[^>]+>'), ' '))) {
            final w = m.group(0)!;
            // Names (capitalised) do not count: "Chesed" is a man in Genesis, "chesed" is Hebrew for mercy.
            if (w[0] == w[0].toLowerCase()) s.add(w.toLowerCase());
          }
        }
      }
    }
    return _english = s;
  }

  /// Greek or Hebrew words in [text] (what the preacher just said). A word counts when it is not
  /// an English word of the KJV and sounds like a Strong's transliteration; when the preacher says
  /// "Greek", "Hebrew" or "word" nearby, looser matches count too.
  List<SpokenWord> spokenWords(String text, {int max = 3}) {
    final words = text.toLowerCase().split(RegExp(r"[^a-zà-ÿ']+")).where((w) => w.isNotEmpty).toList();
    final cue = words.any((w) => w == 'greek' || w == 'hebrew' || w == 'word' || w == 'means' || w == 'original');
    // "the Greek word…" / "in the Hebrew…": prefer that language when both have a sound-alike.
    final lang = words.contains('greek') ? 'G' : (words.contains('hebrew') ? 'H' : '');
    String pick(List<String> ids) => ids.firstWhere((x) => lang.isNotEmpty && x.startsWith(lang), orElse: () => ids.first);
    final out = <SpokenWord>[];
    final seen = <String>{};
    for (final w in words) {
      if (w.length < 4 || english.contains(w) || _common.contains(w)) continue;
      final key = soundKey(w);
      if (key.length < 4) continue;
      String? best;
      var bestScore = 0.0;
      final exact = _keys[key];
      if (exact != null && exact.isNotEmpty) {
        best = pick(exact);
        bestScore = 0.95;
      } else {
        final allowed = cue ? 2 : 1;
        for (final e in _keys.entries) {
          if ((e.key.length - key.length).abs() > allowed) continue;
          final d = _distance(e.key, key);
          if (d > allowed) continue;
          final score = 1 - d / (key.length + 1) - (cue ? 0 : 0.1);
          final id = pick(e.value);
          final better = score > bestScore || (score == bestScore && best != null && (_freq[id] ?? 0) > (_freq[best] ?? 0));
          if (better) {
            best = id;
            bestScore = score;
          }
        }
      }
      if (best == null || bestScore < 0.6 || !seen.add(best)) continue;
      final entry = this.entry(best);
      if (entry != null) out.add(SpokenWord(entry, heard: w, score: bestScore));
      if (out.length >= max) break;
    }
    return out;
  }

  /// Everyday words speech recognition hears that are not in the KJV.
  static const _common = {
    'okay', 'yeah', 'gonna', 'wanna', 'gotta', 'today', 'church', 'pastor', 'amen', 'hallelujah', 'jesus', 'christ', 'please', 'really',
    'actually', 'something', 'everybody', 'anybody', 'somebody', 'nobody', 'maybe', 'internet', 'phone', 'video', 'music', 'about',
    'greek', 'greeks', 'hebrew', 'hebrews', 'original', 'meaning', 'language', 'translated', 'translation',
    'because', 'people', 'little', 'thank', 'thanks', 'sunday', 'monday', 'service', 'listen', 'bible', 'scripture', 'chapter', 'verse',
  };
}
