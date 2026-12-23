/// Chords: transposing, keys, and turning a chart with chords above the words into [bracket] chords.
class Chords {
  Chords._();

  static const sharps = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
  static const flats = ['C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B'];
  static const _index = {
    'C': 0, 'B#': 0, 'C#': 1, 'Db': 1, 'D': 2, 'D#': 3, 'Eb': 3, 'E': 4, 'Fb': 4, 'F': 5, 'E#': 5, //
    'F#': 6, 'Gb': 6, 'G': 7, 'G#': 8, 'Ab': 8, 'A': 9, 'A#': 10, 'Bb': 10, 'B': 11, 'Cb': 11,
  };

  /// Keys written with flats (major and their relative minors): F Bb Eb Ab Db Gb, Dm Gm Cm Fm Bbm Ebm.
  static const _flatKeys = {5, 10, 3, 8, 1, 6};

  /// The note number (0 = C) of a note name, or null.
  static int? noteOf(String n) => _index[n];

  /// A key's root and whether it is minor: "Bbm" → (10, true), "G" → (7, false).
  static (int, bool)? parseKey(String key) {
    final m = RegExp(r'^\s*([A-G](?:#|b)?)\s*(m|min|minor)?\s*$').firstMatch(key);
    if (m == null) return null;
    final i = _index[m.group(1)!];
    return i == null ? null : (i, m.group(2) != null);
  }

  /// Whether chords in [key] are best written with flats.
  static bool flatKey(String key) {
    final k = parseKey(key);
    if (k == null) return key.contains('b');
    final major = k.$2 ? (k.$1 + 3) % 12 : k.$1;
    return _flatKeys.contains(major);
  }

  /// [key] moved by [by] half steps ("G" +2 → "A", "Em" +1 → "Fm").
  static String transposeKey(String key, int by) {
    final k = parseKey(key);
    if (k == null) return key;
    final j = ((k.$1 + by) % 12 + 12) % 12;
    final major = k.$2 ? (j + 3) % 12 : j;
    final name = (_flatKeys.contains(major) ? flats : sharps)[j];
    return '$name${k.$2 ? 'm' : ''}';
  }

  /// Half steps from [from] to [to] (−5 … +6, the shorter way), or 0 when either is not a key.
  static int distance(String from, String to) {
    final a = parseKey(from), b = parseKey(to);
    if (a == null || b == null) return 0;
    var d = ((b.$1 - a.$1) % 12 + 12) % 12;
    if (d > 6) d -= 12;
    return d;
  }

  static final _noteRe = RegExp(r'[A-G](?:#|b)?');

  /// One chord moved by [by] half steps: "D/F#" +2 → "E/G#". [flatsWanted] picks Bb over A#.
  static String transposeChord(String chord, int by, {bool? flatsWanted}) {
    if (by % 12 == 0) return chord;
    return chord.replaceAllMapped(_noteRe, (m) {
      final i = _index[m[0]!];
      if (i == null) return m[0]!;
      final j = ((i + by) % 12 + 12) % 12;
      final useFlats = flatsWanted ?? m[0]!.contains('b');
      return (useFlats ? flats : sharps)[j];
    });
  }

  static final _bracket = RegExp(r'\[([^\]]*)\]');

  /// Every [chord] in [text] moved by [by]; part headings ([Verse 1]) are left alone.
  static String transposeText(String text, int by, {String toKey = ''}) {
    if (by % 12 == 0) return text;
    final flatsWanted = toKey.isEmpty ? null : flatKey(toKey);
    return text.replaceAllMapped(_bracket, (m) {
      final inside = m[1]!;
      if (!isChord(inside)) return m[0]!;
      return '[${transposeChord(inside, by, flatsWanted: flatsWanted)}]';
    });
  }

  static final _chordRe = RegExp(
      r'^(N\.?C\.?|[A-G](?:#|b)?(?:maj|min|mi|m|M|sus|dim|aug|add|\+|°|ø)?\d*(?:(?:sus|add|maj|b|#|no)\d+)*(?:\([^)]*\))?(?:/[A-G](?:#|b)?)?)$');

  /// True for a chord ("G", "D/F#", "Bbmaj7", "Csus4", "N.C.") and false for a word or a heading.
  static bool isChord(String s) => _chordRe.hasMatch(s.trim());

  /// True for a line made only of chords (and bar marks): "G    D/F#   Em7  C" or "| G | D |".
  static bool isChordLine(String line) {
    final tokens = line.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty && t != '|' && t != '-' && t != '/' && t != '%').toList();
    return tokens.isNotEmpty && tokens.every(isChord);
  }

  static bool _heading(String line) =>
      RegExp(r'^\s*[\[(]?\s*(verse|chorus|bridge|pre[- ]?chorus|intro|outro|tag|ending|interlude|refrain|instrumental|hook|vamp|turnaround|coda)\b[^\n]*$', caseSensitive: false)
          .hasMatch(line);

  /// A chart with chords on their own line above the words (as on most websites and in WhatsApp) turned
  /// into [bracket] chords before the syllable they sit over:
  ///
  ///     G          C        G               [G]Amazing [C]grace, how [G]sweet
  ///     Amazing grace, how sweet      →
  ///
  /// Headings become [Verse 1] style; a chord line with no words under it stays as a line of chords.
  static String fromChordsOverWords(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').replaceAll('\t', '    ').split('\n');
    final out = <String>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trim().isEmpty) {
        out.add('');
        continue;
      }
      if (_heading(line) && !isChordLine(line)) {
        final h = line.trim().replaceAll(RegExp(r'^[\[(]|[\])]:?$|:$'), '').trim();
        out.add('[${h[0].toUpperCase()}${h.substring(1)}]');
        continue;
      }
      if (isChordLine(line)) {
        final next = i + 1 < lines.length ? lines[i + 1] : '';
        final wordsBelow = next.trim().isNotEmpty && !isChordLine(next) && !_heading(next);
        final chords = [for (final m in RegExp(r'\S+').allMatches(line)) if (isChord(m[0]!)) (m.start, m[0]!)];
        if (!wordsBelow) {
          out.add(chords.map((c) => '[${c.$2}]').join(' '));
          continue;
        }
        out.add(_merge(chords, next));
        i++; // the words line is used
        continue;
      }
      out.add(line.trimRight());
    }
    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// The words with each chord put in at its column. A chord over the first two letters of a word, or
  /// over the space before it, goes before that word; one past the end of the words goes after them.
  static String _merge(List<(int, String)> chords, String words) {
    final w = words.trimRight();
    final b = StringBuffer();
    var at = 0;
    for (final (col, chord) in chords) {
      var c = col;
      if (c >= w.length) {
        b.write(w.substring(at));
        if (w.isNotEmpty && !b.toString().endsWith(' ')) b.write(' ');
        b.write('[$chord]');
        at = w.length;
        continue;
      }
      if (w[c] == ' ') {
        while (c < w.length && w[c] == ' ') {
          c++;
        }
      } else {
        var s = c;
        while (s > 0 && w[s - 1] != ' ' && c - s < 2) {
          s--;
        }
        if (s == 0 || w[s - 1] == ' ') c = s;
      }
      if (c < at) c = at;
      b.write(w.substring(at, c));
      b.write('[$chord]');
      at = c;
    }
    b.write(w.substring(at));
    return b.toString().trimRight();
  }

  /// The words only, from a [bracket] chart (for filling the lyrics from a chart). Headings stay;
  /// lines that were only chords go.
  static String wordsOf(String chart) {
    final out = <String>[];
    for (final l in chart.split('\n')) {
      final hadChords = _bracket.allMatches(l).any((m) => isChord(m[1]!));
      final words = l.replaceAllMapped(_bracket, (m) => isChord(m[1]!) ? '' : m[0]!).replaceAll(RegExp(r' {2,}'), ' ').trim();
      if (words.isEmpty && hadChords) continue;
      out.add(words);
    }
    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// Nashville number of [chord] in [key]: "D" in G → "5", "Em7" in G → "6m7", "C/E" in C → "1/3".
  static String nashville(String chord, String key) {
    final k = parseKey(key);
    if (k == null) return chord;
    final root = k.$2 ? (k.$1 + 3) % 12 : k.$1; // minor keys numbered from the relative major
    const degrees = ['1', 'b2', '2', 'b3', '3', '4', '#4', '5', 'b6', '6', 'b7', '7'];
    String num(String note) {
      final i = _index[note];
      return i == null ? note : degrees[((i - root) % 12 + 12) % 12];
    }

    final m = RegExp(r'^([A-G](?:#|b)?)(.*?)(?:/([A-G](?:#|b)?))?$').firstMatch(chord.trim());
    if (m == null) return chord;
    return '${num(m[1]!)}${m[2]}${m[3] == null ? '' : '/${num(m[3]!)}'}';
  }
}
