import 'easyworship_import.dart';
import 'lyrics_tidy.dart';
import 'models.dart';

/// Reads song files from other programs into the library:
///  - CCLI SongSelect: lyrics .txt (title, "Verse 1" headings, CCLI footer) and .usr files
///  - OpenLyrics .xml (OpenLP, and other programs that export OpenLyrics)
///  - plain text: headings like "Verse 1", "Chorus" or "[Chorus]", or verses separated by blank lines
///
/// The church must hold the right licence (e.g. CCLI) to project songs that are not public domain;
/// the CCLI song number is kept with the song's copyright line.
class SongImport {
  SongImport._();

  static const extensions = ['txt', 'usr', 'xml', 'pro', 'cho', 'chordpro', 'crd'];

  /// The song in [content] (from a file called [fileName]), or null if it holds no lyrics.
  static Song? parse(String fileName, String content) {
    final text = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceFirst('﻿', '');
    final lower = fileName.toLowerCase();
    Song? song;
    if (lower.endsWith('.pro') || lower.endsWith('.cho') || lower.endsWith('.chordpro') || lower.endsWith('.crd') || RegExp(r'^\s*\{\s*(title|t)\s*:', multiLine: true).hasMatch(text)) {
      song = ChordProImport.parse(_stem(fileName), text);
    } else if (lower.endsWith('.usr') || (text.contains('[File]') && text.contains('Words='))) {
      song = _usr(text);
    } else if (lower.endsWith('.xml') || text.trimLeft().startsWith('<?xml') || text.contains('<song')) {
      song = _openLyrics(text);
    } else {
      song = _plain(_stem(fileName), text);
    }
    if (song == null || song.sections.isEmpty) return null;
    return song;
  }

  static String _stem(String name) {
    final base = name.split(RegExp(r'[/\\]')).last;
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(0, dot) : base;
  }

  /// "Verse 1", "Chorus:", "VERSE 2", "Pre-Chorus", "Bridge 2", "Tag" on a line of their own.
  static final _heading = RegExp(r'^\s*\[?((?:verse|chorus|refrain|bridge|pre-?chorus|tag|ending|intro|outro|coda|interlude|vamp)(?:\s*\d+)?)\]?\s*:?\s*$',
      caseSensitive: false);

  static String _niceLabel(String raw) {
    final t = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    final m = RegExp(r'^([A-Za-z-]+)\s*(\d*)$').firstMatch(t);
    if (m == null) return t;
    var word = m.group(1)!.toLowerCase();
    if (word == 'prechorus' || word == 'pre-chorus') word = 'Pre-Chorus';
    word = word[0].toUpperCase() + word.substring(1);
    final n = m.group(2)!;
    return n.isEmpty ? word : '$word $n';
  }

  /// Plain text, including SongSelect's lyrics .txt export.
  static Song? _plain(String fallbackTitle, String text) {
    final lines = text.split('\n');
    var title = fallbackTitle;
    var author = '';
    final notes = <String>[];
    final body = <String>[];

    // SongSelect: the title is the first line, before the first heading.
    final firstHeading = lines.indexWhere((l) => _heading.hasMatch(l));
    var start = 0;
    if (firstHeading > 0) {
      final before = lines.sublist(0, firstHeading).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (before.isNotEmpty && before.length <= 2) {
        title = before.first;
        start = firstHeading;
      }
    }

    for (final raw in lines.sublist(start)) {
      final l = raw.trim();
      // SongSelect footer lines.
      if (RegExp(r'^CCLI (Song|License)', caseSensitive: false).hasMatch(l) || l.startsWith('©') || l.toLowerCase().startsWith('for use solely')) {
        notes.add(l);
        continue;
      }
      final h = _heading.firstMatch(raw);
      body.add(h != null ? '[${_niceLabel(h.group(1)!)}]' : raw.trimRight());
    }

    // SongSelect puts the writers just above "CCLI Song #": a line with "|" or commas, after the lyrics.
    while (body.isNotEmpty && body.last.trim().isEmpty) {
      body.removeLast();
    }
    if (notes.isNotEmpty && body.isNotEmpty && !body.last.startsWith('[') && (body.last.contains('|') || body.last.contains(','))) {
      final maybe = body.last.trim();
      final blankBefore = body.length >= 2 && body[body.length - 2].trim().isEmpty;
      if (blankBefore) {
        author = maybe.replaceAll(' | ', ', ');
        body.removeLast();
      }
    }

    // No headings at all (lyrics copied from a website or a message): find the chorus, verses and bridge.
    var lyrics = body.join('\n');
    var order = '';
    if (firstHeading < 0) {
      final (tidy, sung) = LyricsTidy.tidy(lyrics);
      if (tidy.trim().isNotEmpty) {
        lyrics = tidy;
        order = sung;
      }
    }
    final sections = Song.parseLyrics(lyrics);
    String? ccli;
    var copy = '';
    for (final n in notes) {
      ccli ??= RegExp(r'CCLI Song #?\s*(\d+)', caseSensitive: false).firstMatch(n)?.group(1);
      if (copy.isEmpty && n.startsWith('©')) copy = n;
    }
    final copyright = [copy, if (ccli != null) 'CCLI Song #$ccli'].where((x) => x.isNotEmpty).join(' · ');
    final song = Song(title: title.trim(), author: author, copyright: copyright, sections: sections);
    return order.isEmpty ? song : song.copyWith(arrangement: song.parseArrangement(order));
  }

  /// SongSelect .usr: Title=…, Author=A | B, Copyright=…, Fields=Verse 1/tChorus, Words=line/nline/t…
  static Song? _usr(String text) {
    String field(String key) {
      final m = RegExp('^${RegExp.escape(key)}=(.*)\$', multiLine: true).firstMatch(text);
      return m?.group(1)?.trim() ?? '';
    }

    final headerId = RegExp(r'^\[S A?(\d+)\]', multiLine: true).firstMatch(text)?.group(1);
    final labels = field('Fields').split('/t');
    final words = field('Words').split('/t');
    final sections = <SongSection>[];
    for (var i = 0; i < words.length; i++) {
      final body = words[i].replaceAll('/n', '\n').trim();
      if (body.isEmpty) continue;
      final label = i < labels.length && labels[i].trim().isNotEmpty ? _niceLabel(labels[i]) : 'Verse ${i + 1}';
      sections.add(SongSection(label: label, text: body));
    }
    final copyright = [field('Copyright'), if (headerId != null) 'CCLI Song #$headerId'].where((x) => x.isNotEmpty).join(' · ');
    return Song(title: field('Title'), author: field('Author').replaceAll(' | ', ', ').replaceAll('|', ', '), copyright: copyright, sections: sections);
  }

  /// OpenLyrics XML.
  static Song? _openLyrics(String xml) {
    String unescape(String s) => s
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
    String first(String tag) {
      final m = RegExp('<$tag(?:\\s[^>]*)?>(.*?)</$tag>', dotAll: true).firstMatch(xml);
      return m == null ? '' : unescape(m.group(1)!.replaceAll(RegExp(r'<[^>]+>'), '').trim());
    }

    final title = first('title');
    final authors = RegExp(r'<author(?:\s[^>]*)?>(.*?)</author>', dotAll: true).allMatches(xml).map((m) => unescape(m.group(1)!.trim())).join(', ');
    final ccli = first('ccliNo');
    final copyright = [first('copyright'), if (ccli.isNotEmpty) 'CCLI Song #$ccli'].where((x) => x.isNotEmpty).join(' · ');
    final year = first('released');

    final sections = <SongSection>[];
    final verseTag = RegExp(r'<verse\s+[^>]*name="([^"]+)"[^>]*>(.*?)</verse>', dotAll: true);
    for (final m in verseTag.allMatches(xml)) {
      final name = m.group(1)!;
      final linesBlocks = RegExp(r'<lines(?:\s[^>]*)?>(.*?)</lines>', dotAll: true).allMatches(m.group(2)!).map((x) => x.group(1)!);
      final text = linesBlocks
          .map((b) => unescape(b.replaceAll(RegExp(r'<br\s*/?>'), '\n').replaceAll(RegExp(r'<comment>.*?</comment>', dotAll: true), '').replaceAll(RegExp(r'<[^>]+>'), '')))
          .join('\n')
          .split('\n')
          .map((l) => l.trim())
          .join('\n')
          .trim();
      if (text.isEmpty) continue;
      sections.add(SongSection(label: _openLyricsLabel(name), text: text));
    }
    return Song(title: title, author: authors, year: year, copyright: copyright, sections: sections);
  }

  /// OpenLyrics verse names: v1, c, c2, b1, p1, e …
  static String _openLyricsLabel(String name) {
    final m = RegExp(r'^([a-zA-Z]+)(\d*)([a-z]?)$').firstMatch(name.trim());
    if (m == null) return name;
    final kind = switch (m.group(1)!.toLowerCase()) {
      'v' => 'Verse',
      'c' => 'Chorus',
      'b' => 'Bridge',
      'p' => 'Pre-Chorus',
      'e' => 'Ending',
      'i' => 'Intro',
      'o' => 'Outro',
      _ => m.group(1)!,
    };
    final n = m.group(2)!;
    if (kind == 'Verse' && n.isEmpty) return 'Verse 1';
    return n.isEmpty ? kind : '$kind $n';
  }
}
