import 'models.dart';

/// EasyWorship 6 and 7 songs: Songs.db holds the titles and credits, SongWords.db the lyrics as
/// RTF. This reads the RTF into plain lines and the lines into sections ("Verse 1", "Chorus"…).
class EasyWorshipImport {
  EasyWorshipImport._();

  /// "Verse 1", "Chorus 2", "Pre-Chorus", "Bridge", "Tag", "Ending", "Intro"… on a line of their own.
  static final _heading = RegExp(
      r'^\s*((?:verse|chorus|refrain|bridge|pre-?chorus|tag|ending|intro|outro|coda|interlude|vamp|misc)(?:\s*\d+)?)\s*:?\s*$',
      caseSensitive: false);

  static final _control = RegExp(r'\\([a-zA-Z]+)(-?\d+)? ?');

  /// The plain text in EasyWorship's RTF: paragraphs become lines; fonts, colours and its own
  /// \sd… settings are dropped; \uN? and \'hh characters are kept.
  static String rtfToText(String rtf) {
    if (!rtf.trimLeft().startsWith('{\\rtf')) return rtf.replaceAll('\r\n', '\n');
    final out = StringBuffer();
    final skipDepth = <int>[]; // group depths whose text is not lyrics (font table, \* groups…)
    var depth = 0;
    var skipNext = 0; // characters after \uN (the fallback)
    var i = 0;
    bool skipping() => skipDepth.isNotEmpty;
    while (i < rtf.length) {
      final c = rtf[i];
      if (c == '{') {
        depth++;
        // {\* … } and the tables are not text.
        final rest = rtf.substring(i + 1, (i + 14).clamp(0, rtf.length));
        if (rest.startsWith('\\*') || rest.startsWith('\\fonttbl') || rest.startsWith('\\colortbl') || rest.startsWith('\\stylesheet') || rest.startsWith('\\info')) {
          skipDepth.add(depth);
        }
        i++;
        continue;
      }
      if (c == '}') {
        if (skipDepth.isNotEmpty && skipDepth.last == depth) skipDepth.removeLast();
        depth--;
        i++;
        continue;
      }
      if (c == '\\') {
        if (i + 1 >= rtf.length) break;
        final n = rtf[i + 1];
        if (n == '\\' || n == '{' || n == '}') {
          if (!skipping()) out.write(n);
          i += 2;
          continue;
        }
        if (n == "'") {
          final hex = rtf.substring(i + 2, (i + 4).clamp(0, rtf.length));
          final v = int.tryParse(hex, radix: 16);
          if (!skipping() && v != null) {
            if (skipNext > 0) {
              skipNext--;
            } else {
              out.writeCharCode(_cp1252(v));
            }
          }
          i += 4;
          continue;
        }
        if (n == '~') {
          if (!skipping()) out.write(' ');
          i += 2;
          continue;
        }
        if (n == '\n' || n == '\r') {
          if (!skipping()) out.write('\n');
          i += 2;
          continue;
        }
        final m = _control.matchAsPrefix(rtf, i);
        if (m == null) {
          i += 2;
          continue;
        }
        final word = m.group(1)!;
        final arg = m.group(2);
        i = m.end;
        if (skipping()) continue;
        switch (word) {
          case 'par' || 'line':
            out.write('\n');
          case 'tab':
            out.write(' ');
          case 'u':
            var code = int.tryParse(arg ?? '') ?? 0;
            if (code < 0) code += 65536;
            out.writeCharCode(code);
            skipNext = 1;
          case 'emdash':
            out.write('—');
          case 'endash':
            out.write('–');
          case 'lquote':
            out.write('‘');
          case 'rquote':
            out.write('’');
          case 'ldblquote':
            out.write('“');
          case 'rdblquote':
            out.write('”');
        }
        continue;
      }
      if (c == '\r' || c == '\n') {
        i++;
        continue;
      }
      if (!skipping()) {
        if (skipNext > 0) {
          skipNext--;
        } else {
          out.write(c);
        }
      }
      i++;
    }
    return out.toString();
  }

  /// Windows-1252 characters 0x80–0x9F (curly quotes, dashes) to Unicode.
  static int _cp1252(int b) {
    const map = {
      0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030,
      0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019, 0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022,
      0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
    };
    return map[b] ?? b;
  }

  static String _nice(String raw) {
    final m = RegExp(r'^([A-Za-z-]+)\s*(\d*)$').firstMatch(raw.trim());
    if (m == null) return raw.trim();
    var w = m.group(1)!.toLowerCase();
    w = (w == 'prechorus' || w == 'pre-chorus') ? 'Pre-Chorus' : w[0].toUpperCase() + w.substring(1);
    return m.group(2)!.isEmpty ? w : '$w ${m.group(2)}';
  }

  /// Lyrics text (after [rtfToText]) into sections. Blank lines separate slides; a heading line
  /// starts a section. Slides under one heading join into that section; slides with no heading
  /// become "Verse 1", "Verse 2"…
  static List<SongSection> sections(String text) {
    final out = <SongSection>[];
    String? label;
    final buf = <String>[];
    var auto = 0;
    void flush({bool block = false}) {
      final t = buf.map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n');
      buf.clear();
      if (t.isEmpty) return;
      if (label == null) {
        auto++;
        out.add(SongSection(label: 'Verse $auto', text: t));
      } else {
        final i = out.indexWhere((s) => s.label == label);
        if (i >= 0 && out.last.label == label) {
          out[i] = SongSection(label: label!, text: '${out[i].text}\n$t');
        } else {
          out.add(SongSection(label: label!, text: t));
        }
      }
      if (block && label == null) label = null;
    }

    for (final raw in text.replaceAll('\r\n', '\n').split('\n')) {
      final line = raw.trimRight();
      final h = _heading.firstMatch(line);
      if (h != null) {
        flush();
        label = _nice(h.group(1)!);
        // A repeated label ("Chorus" sung twice) is the same section.
        continue;
      }
      if (line.trim().isEmpty) {
        flush(block: true);
        continue;
      }
      buf.add(line);
    }
    flush();
    // Same label appearing twice with the same words: keep one.
    final seen = <String>{};
    return [
      for (final s in out)
        if (seen.add('${s.label}|${s.text}')) s,
    ];
  }

  /// One EasyWorship song.
  static Song? song({required String title, String author = '', String copyright = '', required String words}) {
    final secs = sections(rtfToText(words));
    if (title.trim().isEmpty || secs.isEmpty) return null;
    return Song(title: title.trim(), author: author.trim(), copyright: copyright.trim(), sections: secs);
  }
}

/// ChordPro (.pro, .cho, .chordpro): {title: …}, {artist: …}, {start_of_chorus} / {soc},
/// {comment: Verse 1}, {key: G}, {tempo: 72}, {ccli: 1234567}; chords in [brackets] are kept for the band view, not the screens.
class ChordProImport {
  ChordProImport._();

  static final _directive = RegExp(r'^\s*\{\s*([a-z_]+)\s*(?::\s*(.*?))?\s*\}\s*$', caseSensitive: false);

  static Song? parse(String fallbackTitle, String text) {
    var title = fallbackTitle;
    var author = '';
    var copyright = '';
    var key = '';
    var bpm = '';
    var ccli = '';
    final out = <SongSection>[];
    final chords = <String, String>{};
    String? label;
    final buf = <String>[];
    final chordBuf = <String>[];
    var verses = 0;
    var choruses = 0;
    void flush() {
      final t = buf.map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n');
      final c = chordBuf.map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n');
      buf.clear();
      chordBuf.clear();
      if (t.isEmpty) return;
      final name = label ?? 'Verse ${++verses}';
      out.add(SongSection(label: name, text: t));
      if (c.contains('[')) chords[name] = c;
      label = null;
    }

    for (final raw in text.replaceAll('\r\n', '\n').split('\n')) {
      if (raw.trimLeft().startsWith('#')) continue;
      final d = _directive.firstMatch(raw);
      if (d != null) {
        final name = d.group(1)!.toLowerCase();
        final value = (d.group(2) ?? '').trim();
        switch (name) {
          case 'title' || 't':
            title = value;
          case 'artist' || 'subtitle' || 'st' || 'composer' || 'lyricist':
            if (author.isEmpty) author = value;
          case 'copyright':
            copyright = value;
          case 'key':
            key = value;
          case 'tempo' || 'bpm':
            bpm = value;
          case 'ccli' || 'ccli_number' || 'ccli_song':
            ccli = value;
          case 'start_of_chorus' || 'soc':
            flush();
            choruses++;
            label = choruses == 1 ? 'Chorus' : 'Chorus $choruses';
          case 'start_of_verse' || 'sov':
            flush();
            label = value.isNotEmpty ? value : 'Verse ${++verses}';
          case 'start_of_bridge' || 'sob':
            flush();
            label = value.isNotEmpty ? value : 'Bridge';
          case 'end_of_chorus' || 'eoc' || 'end_of_verse' || 'eov' || 'end_of_bridge' || 'eob':
            flush();
          case 'comment' || 'c' || 'comment_italic' || 'ci':
            flush();
            final m = RegExp(r'^(verse|chorus|bridge|pre-?chorus|tag|ending|intro|outro)\s*(\d*)', caseSensitive: false).firstMatch(value);
            if (m != null) {
              label = value;
              if (value.toLowerCase().startsWith('verse')) verses++;
            }
        }
        continue;
      }
      final line = raw.replaceAll(RegExp(r'\[[^\]]*\]'), '').replaceAll(RegExp(r'\s{2,}'), ' ');
      if (line.trim().isEmpty) {
        if (label == null) flush();
        continue;
      }
      buf.add(line);
      chordBuf.add(raw.replaceAll(RegExp(r'\s{2,}'), ' '));
    }
    flush();
    if (out.isEmpty || title.trim().isEmpty) return null;
    return Song(title: title.trim(), author: author, copyright: copyright, sections: out, meta: {
      if (key.isNotEmpty) 'key': key,
      if (bpm.isNotEmpty) 'bpm': bpm,
      if (ccli.isNotEmpty) 'ccli': ccli,
      if (chords.isNotEmpty) 'chords': chords,
    });
  }
}
