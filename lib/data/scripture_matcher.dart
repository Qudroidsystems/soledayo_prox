import 'dart:math' as math;

import 'bible.dart';

/// How a match was found.
enum MatchTier {
  /// A spoken reference: "John three sixteen".
  direct('Direct reference'),

  /// The exact words of one verse, read aloud.
  quote('Read aloud'),

  /// Words close to a verse, in any order (paraphrase, a modern version, a half-remembered verse).
  semantic('Semantic match');

  const MatchTier(this.label);
  final String label;
}

/// One possible verse for what was just said.
class VerseCandidate {
  const VerseCandidate({
    required this.ref,
    required this.text,
    required this.confidence,
    required this.tier,
    this.wordsMatched = 0,
    this.wordsHeard = 0,
  });

  final BibleRef ref;
  final String text;

  /// 0–1.
  final double confidence;
  final MatchTier tier;
  final int wordsMatched;
  final int wordsHeard;

  int get percent => (confidence * 100).round().clamp(0, 100);

  VerseCandidate copyWith({double? confidence, MatchTier? tier}) => VerseCandidate(
        ref: ref,
        text: text,
        confidence: confidence ?? this.confidence,
        tier: tier ?? this.tier,
        wordsMatched: wordsMatched,
        wordsHeard: wordsHeard,
      );
}

/// Finds the verses closest to a stretch of speech, even when the words are paraphrased or in
/// another order: each word is weighed by how rare it is in the Bible (TF-IDF), and words heard
/// side by side that also sit side by side in the verse count extra.
///
/// The index is built once per Bible (about a third of a second for the whole KJV) and kept.
class ScriptureMatcher {
  ScriptureMatcher._(this._refs, this._texts, this._tokens, this._postings, this._idf, this._norm);

  static final Expando<ScriptureMatcher> _cache = Expando();

  final List<(int, int, int)> _refs;
  final List<String> _texts;
  final List<List<String>> _tokens; // per verse, in order
  final Map<String, List<int>> _postings;
  final Map<String, double> _idf;
  final List<double> _norm; // sum of idf of each verse's distinct words

  static ScriptureMatcher of(Bible b) => _cache[b] ??= _build(b);

  /// Builds the index now (call when listening starts, so the first match is quick).
  static void warm(Bible b) => of(b);

  static ScriptureMatcher _build(Bible b) {
    final refs = <(int, int, int)>[];
    final texts = <String>[];
    final tokens = <List<String>>[];
    final postings = <String, List<int>>{};
    for (final (book, c, v, t) in b.allVerses) {
      final id = refs.length;
      refs.add((book, c, v));
      texts.add(t);
      final w = words(t);
      tokens.add(w);
      for (final x in w.toSet()) {
        (postings[x] ??= <int>[]).add(id);
      }
    }
    final n = refs.length.toDouble();
    final idf = {for (final e in postings.entries) e.key: math.log(n / e.value.length)};
    final norm = [for (final w in tokens) w.toSet().fold<double>(0, (a, x) => a + (idf[x] ?? 0))];
    return ScriptureMatcher._(refs, texts, tokens, postings, idf, norm);
  }

  static const _stop = {
    'the', 'and', 'of', 'to', 'a', 'an', 'in', 'that', 'is', 'it', 'for', 'be', 'was', 'are', 'as', 'with', 'his', 'he', 'they', 'i',
    'at', 'by', 'this', 'had', 'not', 'but', 'from', 'or', 'have', 'on', 'which', 'you', 'were', 'her', 'she', 'there', 'their', 'all',
    'we', 'him', 'been', 'has', 'when', 'who', 'will', 'more', 'no', 'if', 'out', 'so', 'said', 'what', 'up', 'its', 'about', 'into',
    'than', 'them', 'can', 'only', 'other', 'new', 'some', 'could', 'these', 'two', 'may', 'then', 'do', 'first', 'any', 'my', 'now',
    'such', 'like', 'our', 'over', 'man', 'me', 'even', 'most', 'made', 'after', 'also', 'did', 'many', 'before', 'must', 'through',
    'unto', 'thee', 'thou', 'thy', 'ye', 'shall', 'hath', 'saith', 'upon', 'us', 'your', 'let', 'o', 'oh', 'say', 'yes', 'yeah',
    'um', 'uh', 'okay', 'amen', 'hallelujah', 'praise', 'church', 'look', 'know', 'going', 'gonna', 'just', 'really', 'very',
    'thing', 'things', 'somebody', 'everybody', 'turn', 'neighbor', 'neighbour', 'bible', 'verse', 'chapter', 'read', 'reading',
  };

  /// Modern words and their KJV counterparts count as the same word.
  static const _same = {
    'hath': 'has', 'doth': 'does', 'saith': 'says', 'spake': 'spoke', 'art': 'are', 'wast': 'was', 'shalt': 'shall', 'wilt': 'will',
    'whoever': 'whosoever', 'whatever': 'whatsoever', 'wherever': 'whithersoever', 'everlasting': 'eternal', 'begotten': 'only',
    'loveth': 'loves', 'children': 'child', 'sons': 'son', 'brethren': 'brother', 'brothers': 'brother', 'kindness': 'mercy',
    'lovingkindness': 'mercy', 'charity': 'love', 'beloved': 'love', 'loved': 'love', 'trust': 'faith', 'sin': 'sins', 'sinned': 'sins',
    'sinners': 'sins', 'iniquity': 'sins', 'iniquities': 'sins', 'transgressions': 'sins', 'christ': 'jesus', 'messiah': 'jesus',
    'heavens': 'heaven', 'quickened': 'alive', 'hearken': 'listen', 'behold': 'see', 'lo': 'see', 'verily': 'truly', 'ere': 'before',
    'yea': 'yes', 'nay': 'no', 'raiment': 'clothes', 'apparel': 'clothes', 'sore': 'very', 'thine': 'your', 'mine': 'my',
  };

  /// Old and modern spellings meet: "believeth", "believes", "believed" → "believ".
  static String stem(String w) {
    w = _same[w] ?? w;
    for (final end in const ['eth', 'est', 'ing', 'edst', 'ed', 'es', 's']) {
      if (w.length > end.length + 3 && w.endsWith(end)) return w.substring(0, w.length - end.length);
    }
    return w;
  }

  /// The words that carry meaning, stemmed, in order.
  static List<String> words(String s) => [
        for (final w in s.toLowerCase().replaceAll(RegExp(r"[^a-z' ]"), ' ').replaceAll("'", '').split(' '))
          if (w.length > 1 && !_stop.contains(w) && !_stop.contains(_same[w])) stem(w),
      ];

  int get verseCount => _refs.length;

  /// The closest verses to [heard] (the last 30 or so words), best first.
  /// [focus]: how much the share of [heard] found in the verse counts against the share of the
  /// verse that was heard. Speech (a long running window) uses 0.4; a typed search, where every
  /// word was chosen, uses more.
  List<VerseCandidate> rank(String heard, {int limit = 8, double floor = 0.34, double focus = 0.4}) {
    final q = words(heard);
    // Two rare words are enough ("Christ … strengtheneth"); hits below still needs both.
    if (q.length < 2) return const [];
    final distinct = q.toSet();
    final qMass = distinct.fold<double>(0, (a, x) => a + (_idf[x] ?? 0));
    if (qMass <= 0) return const [];
    final score = <int, double>{};
    final hits = <int, int>{};
    for (final w in distinct) {
      final list = _postings[w];
      if (list == null || list.length > 4000) continue; // too common to say anything
      final weight = _idf[w]!;
      for (final id in list) {
        score[id] = (score[id] ?? 0) + weight;
        hits[id] = (hits[id] ?? 0) + 1;
      }
    }
    if (score.isEmpty) return const [];
    // How much of the verse was heard: a long sermon window should not swamp a short verse.
    final scored = <(int, double)>[];
    for (final e in score.entries) {
      if (hits[e.key]! < 2) continue;
      final verseMass = _norm[e.key];
      if (verseMass <= 0) continue;
      final cover = e.value / verseMass; // share of the verse heard
      final said = e.value / qMass; // share of what was said that is in the verse
      scored.add((e.key, (1 - focus) * cover + focus * said));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    final pairs = {for (var i = 0; i + 1 < q.length; i++) '${q[i]} ${q[i + 1]}'};
    final out = <VerseCandidate>[];
    for (final (id, s) in scored.take(40)) {
      final t = _tokens[id];
      final vp = {for (var i = 0; i + 1 < t.length; i++) '${t[i]} ${t[i + 1]}'};
      // Words side by side in both: as a share of the verse, and (for a short quote) of what was said.
      final same = pairs.where(vp.contains).length;
      final verseOrder = vp.isEmpty ? 0.0 : same / vp.length;
      final saidOrder = pairs.isEmpty ? 0.0 : same / pairs.length;
      final inOrder = (1 - focus) * verseOrder + focus * saidOrder;
      final c = (s * 0.8 + inOrder * 0.35).clamp(0.0, 0.97);
      if (c < floor) continue;
      final (b, ch, v) = _refs[id];
      out.add(VerseCandidate(
        ref: BibleRef(book: b, chapter: ch, from: v),
        text: _texts[id],
        confidence: c,
        tier: c > 0.85 && inOrder > 0.6 ? MatchTier.quote : MatchTier.semantic,
        wordsMatched: hits[id]!,
        wordsHeard: distinct.length,
      ));
    }
    out.sort((a, b) => b.confidence.compareTo(a.confidence));
    return out.take(limit).toList();
  }
}

/// A song section close to what is being sung.
class SongCandidate {
  const SongCandidate({required this.songId, required this.title, required this.artist, required this.section, required this.slide, required this.text, required this.confidence});

  final int songId;
  final String title;
  final String artist;
  final String section;
  final int slide;
  final String text;
  final double confidence;

  int get percent => (confidence * 100).round().clamp(0, 100);
}

/// Matches what is being sung against every song in the library: pairs of words in order.
class SongMatcher {
  SongMatcher._();

  static List<String> _w(String s) =>
      s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9 ]"), ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// [songs]: (id, title, artist, [(section label, text)]).
  static List<SongCandidate> rank(List<(int, String, String, List<(String, String)>)> songs, String heard, {int limit = 8}) {
    final h = _w(heard);
    if (h.length < 3) return const [];
    final tail = h.length > 14 ? h.sublist(h.length - 14) : h;
    final pairs = {for (var i = 0; i + 1 < tail.length; i++) '${tail[i]} ${tail[i + 1]}'};
    final out = <SongCandidate>[];
    for (final (id, title, artist, sections) in songs) {
      SongCandidate? best;
      for (var i = 0; i < sections.length; i++) {
        final (label, text) = sections[i];
        final w = _w(text);
        if (w.length < 2) continue;
        final sp = {for (var j = 0; j + 1 < w.length; j++) '${w[j]} ${w[j + 1]}'};
        final hits = pairs.where(sp.contains).length;
        if (hits < 2) continue;
        final c = (hits / math.min(pairs.length, sp.length)).clamp(0.0, 0.98);
        if (best == null || c > best.confidence) {
          best = SongCandidate(songId: id, title: title, artist: artist, section: label, slide: i, text: text, confidence: c);
        }
      }
      if (best != null && best.confidence >= 0.25) out.add(best);
    }
    out.sort((a, b) => b.confidence.compareTo(a.confidence));
    return out.take(limit).toList();
  }
}
