import 'dart:convert';
import 'dart:typed_data';

import 'easyworship_import.dart';
import 'lyrics_tidy.dart';
import 'models.dart';

/// Songs from the programs churches move from:
///
///  - **ProPresenter 6** (.pro6): an XML file; each group ("Verse 1", "Chorus") holds slides whose
///    words are stored as base64 text or RTF; the song's arrangement is kept when there is one.
///  - **ProPresenter 7** (.pro): a binary file. The words of each slide are RTF inside it; they are read
///    in order, repeated slides are dropped, and the parts are named by the lyric tidy-up
///    (chorus, verses, bridge), because the group names cannot be read reliably.
///  - **FreeShow** (.show): JSON; slides in the order of the active layout, with their groups.
///  - **OpenSong** (an XML file with a `<song>` root): [V1] headings, chord lines starting with ".",
///    and the order in `<presentation>`.
/// ChordPro also uses .pro; those are text and are left to the ChordPro reader.
class SongMigration {
  SongMigration._();

  static const extensions = ['pro6', 'pro', 'show', 'xml'];

  /// True when [bytes] is a file this reader handles (so the plain-text readers should not).
  static bool handles(String fileName, Uint8List bytes) {
    final ext = _ext(fileName);
    if (ext == 'pro6' || ext == 'show') return true;
    if (ext == 'pro') return _isBinary(bytes);
    if (ext == 'xml') {
      final head = latin1.decode(bytes.length > 600 ? bytes.sublist(0, 600) : bytes);
      return RegExp(r'<song[\s>]').hasMatch(head) && !head.contains('openlyrics');
    }
    return false;
  }

  /// The song in [bytes], or null when it cannot be read.
  static Song? parse(String fileName, Uint8List bytes) {
    try {
      return switch (_ext(fileName)) {
        'pro6' => _pro6(fileName, _text(bytes)),
        'pro' => _pro7(fileName, bytes),
        'show' => _freeShow(fileName, _text(bytes)),
        'xml' => _openSong(fileName, _text(bytes)),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  static String _ext(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  static String _stem(String name) {
    final slash = name.lastIndexOf(RegExp(r'[/\\]'));
    final n = slash < 0 ? name : name.substring(slash + 1);
    final dot = n.lastIndexOf('.');
    return (dot <= 0 ? n : n.substring(0, dot)).trim();
  }

  static String _text(Uint8List bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  /// ProPresenter 7 files are protobuf (binary); ChordPro files are text.
  static bool _isBinary(Uint8List bytes) {
    final n = bytes.length < 2000 ? bytes.length : 2000;
    var zeros = 0;
    for (var i = 0; i < n; i++) {
      if (bytes[i] == 0) zeros++;
    }
    return zeros > 2 || (n > 0 && bytes[0] == 0x0a && !latin1.decode(bytes.sublist(0, n)).contains('{title'));
  }

  static String _attr(String tag, String name) {
    final m = RegExp('\\b$name="([^"]*)"').firstMatch(tag);
    return m == null ? '' : _unescape(m.group(1)!);
  }

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#10;', '\n')
      .replaceAll('&#13;', '')
      .replaceAll('&amp;', '&');

  static String _clean(String words) => words
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(' ', '\n')
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .join('\n');

  /// Builds the song from parts in order: (label, words). Parts with the same label and words are
  /// kept once; the order they come in becomes the arrangement when a part repeats.
  static Song? _build(String title, List<(String, String)> parts, {String author = '', String copyright = '', String ccli = '', List<String>? order}) {
    final sections = <String, String>{};
    final sung = <String>[];
    final used = <String, int>{};
    for (final (raw, words) in parts) {
      final text = _clean(words);
      if (text.isEmpty) continue;
      var label = raw.trim().isEmpty ? 'Verse' : raw.trim();
      // The same name with different words ("Verse", "Verse"): number them.
      if (sections.containsKey(label) && sections[label] != text) {
        final n = (used[label] ?? 1) + 1;
        used[label] = n;
        label = '$label $n';
      }
      final had = sections[label];
      sections[label] = had == null ? text : (had == text ? had : '$had\n$text');
      sung.add(label);
    }
    if (sections.isEmpty) return null;
    // "Verse" and "Verse 2": the first one is "Verse 1".
    for (final base in [...sections.keys]) {
      if (!RegExp(r'\d$').hasMatch(base) && sections.containsKey('$base 2') && !sections.containsKey('$base 1')) {
        final entries = [for (final e in sections.entries) MapEntry(e.key == base ? '$base 1' : e.key, e.value)];
        sections
          ..clear()
          ..addEntries(entries);
        for (var i = 0; i < sung.length; i++) {
          if (sung[i] == base) sung[i] = '$base 1';
        }
        if (order != null) order = [for (final o in order) o == base ? '$base 1' : o];
      }
    }
    final lyrics = [for (final e in sections.entries) '[${e.key}]\n${e.value}'].join('\n\n');
    final song = Song(
      title: title.trim().isEmpty ? 'Untitled' : title.trim(),
      author: author.trim(),
      copyright: copyright.trim(),
      sections: Song.parseLyrics(lyrics),
      meta: ccli.trim().isEmpty ? const {} : {'ccli': ccli.trim()},
    );
    final arrangement = order ?? sung;
    final repeats = arrangement.length != arrangement.toSet().length;
    final labels = {for (final s in song.sections) s.label};
    final valid = [for (final a in arrangement) if (labels.contains(a)) a];
    return repeats && valid.isNotEmpty ? song.copyWith(arrangement: valid) : song;
  }

  // ------------------------------------------------------------------ ProPresenter 6

  static Song? _pro6(String fileName, String xml) {
    final doc = RegExp(r'<RVPresentationDocument\b[^>]*>').firstMatch(xml)?.group(0) ?? '';
    final title = _attr(doc, 'CCLISongTitle').isNotEmpty ? _attr(doc, 'CCLISongTitle') : _stem(fileName);
    final author = _attr(doc, 'CCLIAuthor');
    final year = _attr(doc, 'CCLICopyrightYear');
    final publisher = _attr(doc, 'CCLIPublisher');
    final ccli = _attr(doc, 'CCLISongNumber');

    final parts = <(String, String)>[];
    final groupNames = <String, String>{}; // uuid → name
    final groups = RegExp(r'<RVSlideGrouping\b([^>]*)>([\s\S]*?)</RVSlideGrouping>').allMatches(xml);
    for (final g in groups) {
      final name = _attr(g.group(1)!, 'name');
      final uuid = _attr(g.group(1)!, 'uuid');
      if (uuid.isNotEmpty) groupNames[uuid] = name;
      final slideTexts = <String>[];
      for (final s in RegExp(r'<RVDisplaySlide\b[\s\S]*?</RVDisplaySlide>').allMatches(g.group(2)!)) {
        final words = _pro6Words(s.group(0)!);
        if (words.isNotEmpty) slideTexts.add(words);
      }
      if (slideTexts.isNotEmpty) parts.add((name, slideTexts.join('\n')));
    }
    // The arrangement, when the song has one: group ids in the order sung.
    List<String>? order;
    final arr = RegExp(r'<RVSongArrangement\b[\s\S]*?</RVSongArrangement>').firstMatch(xml)?.group(0);
    if (arr != null) {
      final ids = [for (final m in RegExp(r'<NSMutableString[^>]*>([^<]+)</NSMutableString>').allMatches(arr)) m.group(1)!.trim()];
      final names = [for (final id in ids) if (groupNames.containsKey(id)) groupNames[id]!];
      if (names.isNotEmpty) order = names;
    }
    return _build(title, parts, author: author, copyright: [year, publisher].where((x) => x.isNotEmpty).join(' '), ccli: ccli, order: order);
  }

  /// The words of one ProPresenter 6 slide: its text elements' plain text (base64), or their RTF.
  static String _pro6Words(String slide) {
    final out = <String>[];
    for (final m in RegExp(r'<RVTextElement\b[\s\S]*?</RVTextElement>').allMatches(slide)) {
      final el = m.group(0)!;
      String? words;
      final plain = RegExp(r'rvXMLIvarName="PlainText"[^>]*>([^<]*)<').firstMatch(el)?.group(1);
      if (plain != null && plain.trim().isNotEmpty) words = _b64(plain);
      if (words == null || words.trim().isEmpty) {
        final rtf = RegExp(r'rvXMLIvarName="RTFData"[^>]*>([^<]*)<').firstMatch(el)?.group(1) ?? RegExp(r'\bRTFData="([^"]*)"').firstMatch(el)?.group(1);
        if (rtf != null && rtf.trim().isNotEmpty) words = EasyWorshipImport.rtfToText(_b64(rtf));
      }
      if (words != null && words.trim().isNotEmpty) out.add(words);
    }
    return out.join('\n');
  }

  static String _b64(String s) {
    final bytes = base64.decode(s.trim().replaceAll(RegExp(r'\s+'), ''));
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return latin1.decode(bytes);
    }
  }

  // ------------------------------------------------------------------ ProPresenter 7

  static Song? _pro7(String fileName, Uint8List bytes) {
    final s = latin1.decode(bytes);
    final slides = <String>[];
    var i = 0;
    while (true) {
      final start = s.indexOf(r'{\rtf', i);
      if (start < 0) break;
      // The RTF ends where its braces close.
      var depth = 0, end = -1;
      for (var j = start; j < s.length; j++) {
        final c = s.codeUnitAt(j);
        if (c == 0x5c) {
          j++; // an escaped character
        } else if (c == 0x7b) {
          depth++;
        } else if (c == 0x7d) {
          depth--;
          if (depth == 0) {
            end = j + 1;
            break;
          }
        }
      }
      if (end < 0) break;
      // RTF in a .pro file is UTF-8 bytes read as Latin-1 here: read it again as UTF-8.
      var rtf = s.substring(start, end);
      try {
        rtf = utf8.decode(latin1.encode(rtf));
      } catch (_) {}
      final words = _clean(EasyWorshipImport.rtfToText(rtf));
      if (words.isNotEmpty && (slides.isEmpty || slides.last != words)) slides.add(words);
      i = end;
    }
    if (slides.isEmpty) return null;
    // Group names are not read; the tidy-up finds the chorus, verses and bridge from the words.
    final (lyrics, order) = LyricsTidy.tidy(slides.join('\n\n'));
    final song = Song(title: _stem(fileName), sections: Song.parseLyrics(lyrics.isEmpty ? slides.join('\n\n') : lyrics));
    return order.isEmpty ? song : song.copyWith(arrangement: song.parseArrangement(order));
  }

  // ------------------------------------------------------------------ FreeShow

  static Song? _freeShow(String fileName, String json) {
    final root = jsonDecode(json);
    final show = root is List && root.length >= 2 ? root[1] : root;
    if (show is! Map) return null;
    final meta = show['meta'] is Map ? show['meta'] as Map : const {};
    final title = '${meta['title'] ?? show['name'] ?? ''}'.trim().isEmpty ? _stem(fileName) : '${meta['title'] ?? show['name']}';
    final slides = show['slides'] is Map ? show['slides'] as Map : const {};

    String words(Object? slide) {
      if (slide is! Map) return '';
      final lines = <String>[];
      for (final item in (slide['items'] as List? ?? const [])) {
        if (item is! Map) continue;
        for (final line in (item['lines'] as List? ?? const [])) {
          if (line is! Map) continue;
          final t = [for (final x in (line['text'] as List? ?? const [])) if (x is Map) '${x['value'] ?? ''}'].join();
          lines.add(t.replaceAll(RegExp(r'<[^>]+>'), ''));
        }
      }
      return lines.join('\n');
    }

    // The order: the active layout's slides (or the slides as stored).
    final layouts = show['layouts'] is Map ? show['layouts'] as Map : const {};
    final active = show['settings'] is Map ? '${(show['settings'] as Map)['activeLayout'] ?? ''}' : '';
    final layout = layouts[active] ?? (layouts.isEmpty ? null : layouts.values.first);
    final ids = <String>[
      if (layout is Map)
        for (final x in (layout['slides'] as List? ?? const []))
          if (x is Map && x['id'] != null) '${x['id']}',
    ];
    if (ids.isEmpty) ids.addAll(slides.keys.map((k) => '$k'));

    final parts = <(String, String)>[];
    for (final id in ids) {
      final s = slides[id];
      if (s is! Map) continue;
      final group = '${s['group'] ?? s['globalGroup'] ?? ''}'.trim();
      final label = group.isEmpty ? 'Verse' : group[0].toUpperCase() + group.substring(1);
      final text = [
        words(s),
        for (final c in (s['children'] as List? ?? const [])) words(slides['$c']),
      ].where((t) => t.trim().isNotEmpty).join('\n');
      parts.add((label, text));
    }
    return _build(
      title,
      parts,
      author: '${meta['author'] ?? meta['artist'] ?? ''}',
      copyright: '${meta['copyright'] ?? ''}',
      ccli: '${meta['CCLI'] ?? meta['ccli'] ?? ''}',
    );
  }

  // ------------------------------------------------------------------ OpenSong

  static String _tag(String xml, String name) {
    final m = RegExp('<$name>([\\s\\S]*?)</$name>').firstMatch(xml);
    return m == null ? '' : _unescape(m.group(1)!).trim();
  }

  static Song? _openSong(String fileName, String xml) {
    final title = _tag(xml, 'title').isEmpty ? _stem(fileName) : _tag(xml, 'title');
    final raw = _tag(xml, 'lyrics');
    if (raw.isEmpty) return null;
    final labels = {'V': 'Verse', 'C': 'Chorus', 'B': 'Bridge', 'P': 'Pre-Chorus', 'T': 'Tag', 'E': 'Ending', 'I': 'Intro'};
    String nice(String code) {
      final m = RegExp(r'^([A-Za-z])(\d*)$').firstMatch(code.trim());
      if (m == null) return code.trim();
      final name = labels[m.group(1)!.toUpperCase()] ?? m.group(1)!;
      return m.group(2)!.isEmpty ? name : '$name ${m.group(2)}';
    }

    final parts = <(String, String)>[];
    var label = 'Verse';
    final buf = <String>[];
    // Lines starting with a digit belong to numbered verses: "1 Amazing grace", "2 Twas grace".
    final numbered = <String, List<String>>{};
    void flush() {
      if (buf.isNotEmpty) parts.add((label, buf.join('\n')));
      buf.clear();
      for (final e in numbered.entries) {
        parts.add(('$label ${e.key}'.replaceAll(RegExp(r'(\d)\s+(\d)'), r'$2'), e.value.join('\n')));
      }
      numbered.clear();
    }

    for (final line in raw.split('\n')) {
      final h = RegExp(r'^\[([^\]]+)\]').firstMatch(line.trim());
      if (h != null) {
        flush();
        label = nice(h.group(1)!);
        continue;
      }
      if (line.startsWith('.') || line.startsWith(';')) continue; // chords, comments
      final n = RegExp(r'^(\d)\s?(.*)$').firstMatch(line);
      if (n != null) {
        numbered.putIfAbsent(n.group(1)!, () => []).add(n.group(2)!.replaceAll('|', ' ').replaceAll('_', '').trim());
        continue;
      }
      final t = line.replaceAll('|', ' ').replaceAll('_', '').trim();
      if (t.isNotEmpty) buf.add(t);
    }
    flush();
    final presentation = _tag(xml, 'presentation');
    final order = presentation.isEmpty ? null : [for (final c in presentation.split(RegExp(r'\s+'))) if (c.isNotEmpty) nice(c)];
    return _build(title, parts, author: _tag(xml, 'author'), copyright: _tag(xml, 'copyright'), ccli: _tag(xml, 'ccli'), order: order);
  }
}
