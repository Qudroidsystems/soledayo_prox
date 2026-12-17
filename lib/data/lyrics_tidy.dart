/// Turns lyrics pasted from anywhere (a website, WhatsApp, a Word document) into a song SoleXpro can use:
///
///  - chord lines ("G  D/F#  Em  C") and chords in brackets ("[G]Amazing grace") are taken out;
///  - "x2", "(Repeat)", "2x" are understood and the part is sung that many times;
///  - parts are the blocks between blank lines; a block sung more than once is the Chorus,
///    a block that always comes just before the chorus is the Pre-Chorus, a new block after the
///    choruses have started is the Bridge, and the rest are Verse 1, Verse 2…;
///  - lyrics that already have headings ("Verse 1", "[Chorus]") only lose their chords.
/// The result is the editor's [Verse 1] text and the order it is sung ("V1 C V2 C B C").
class LyricsTidy {
  LyricsTidy._();

  static final _heading = RegExp(
      r'^\s*\[?\s*(verse|chorus|refrain|bridge|pre-?chorus|tag|ending|intro|outro|coda|interlude|vamp)(\s*\d+)?\s*\]?\s*:?\s*$',
      caseSensitive: false);

  static final _chord = RegExp(r'^[A-G](?:#|b)?(?:maj|min|m|sus|dim|aug|add|M)?\d*(?:sus\d*|add\d*)?(?:/[A-G](?:#|b)?)?$');
  static final _inlineChords = RegExp(r'\[[A-G](?:#|b)?[^\]\s]{0,8}\]');
  static final _repeat = RegExp(r'\(?\s*(?:x\s*(\d)|(\d)\s*x|repeat(?:\s*x?\s*(\d))?)\s*\)?\s*$', caseSensitive: false);

  /// True for a line made only of chords ("G   D/F#  Em7").
  static bool isChordLine(String line) {
    final tokens = line.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty && t != '|' && t != '-').toList();
    return tokens.isNotEmpty && tokens.every((t) => _chord.hasMatch(t));
  }

  static String _key(String block) => block.toLowerCase().replaceAll(RegExp(r'[^a-z]+'), '');

  /// (lyrics with [headings], arrangement codes). The arrangement is '' when headings were already there.
  static (String, String) tidy(String raw) {
    final lines = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final clean = <String>[];
    for (final l in lines) {
      if (isChordLine(l)) continue;
      clean.add(l.replaceAll(_inlineChords, '').replaceAll(RegExp(r'[ \t]+'), ' ').trimRight());
    }
    // Already labelled: keep the church's own headings.
    if (clean.any((l) => _heading.hasMatch(l))) {
      return (_squeeze(clean.map((l) {
        final h = _heading.firstMatch(l);
        if (h == null) return l;
        final name = h.group(1)!.toLowerCase();
        final n = (h.group(2) ?? '').trim();
        final label = switch (name) {
          'refrain' => 'Chorus',
          'prechorus' || 'pre-chorus' => 'Pre-Chorus',
          _ => name[0].toUpperCase() + name.substring(1),
        };
        return '[$label${n.isEmpty ? '' : ' $n'}]';
      }).join('\n')), '');
    }

    // Blocks between blank lines, with how many times each is sung.
    final blocks = <(String, int)>[];
    final buf = <String>[];
    void flush() {
      if (buf.isEmpty) return;
      var times = 1;
      final last = buf.last;
      final m = _repeat.firstMatch(last);
      if (m != null) {
        times = int.tryParse(m.group(1) ?? m.group(2) ?? m.group(3) ?? '2') ?? 2;
        final rest = last.substring(0, m.start).trim();
        if (rest.isEmpty) {
          buf.removeLast();
        } else {
          buf[buf.length - 1] = rest;
        }
      }
      // "1." or "2)" at the start of a numbered verse.
      if (buf.isNotEmpty) buf[0] = buf[0].replaceFirst(RegExp(r'^\s*\d+[.)]\s+'), '');
      final text = buf.where((l) => l.trim().isNotEmpty).join('\n').trim();
      if (text.isNotEmpty) blocks.add((text, times.clamp(1, 6)));
      buf.clear();
    }

    for (final l in clean) {
      if (l.trim().isEmpty) {
        flush();
      } else {
        buf.add(l.trim());
      }
    }
    flush();
    if (blocks.isEmpty) return ('', '');

    // How often each block comes back.
    final count = <String, int>{};
    for (final (t, n) in blocks) {
      count[_key(t)] = (count[_key(t)] ?? 0) + n;
    }
    final firstSeen = <String, int>{};
    for (var i = 0; i < blocks.length; i++) {
      firstSeen.putIfAbsent(_key(blocks[i].$1), () => i);
    }
    // The chorus: the block sung most often (at least twice); first one wins a tie.
    String? chorus;
    var most = 1;
    for (final e in count.entries) {
      if (e.value > most || (e.value == most && chorus != null && firstSeen[e.key]! < firstSeen[chorus]!)) {
        if (e.value >= 2) {
          most = e.value;
          chorus = e.key;
        }
      }
    }
    // A block that comes back but is not the chorus: a second chorus (or a tag).
    final labels = <String, String>{};
    if (chorus != null) labels[chorus] = 'Chorus';
    // The pre-chorus: a block that is always just before the chorus and appears more than once.
    if (chorus != null) {
      final before = <String>{};
      var all = true;
      for (var i = 0; i < blocks.length; i++) {
        if (_key(blocks[i].$1) != chorus) continue;
        if (i == 0) {
          all = false;
          break;
        }
        before.add(_key(blocks[i - 1].$1));
      }
      if (all && before.length == 1) {
        final pre = before.first;
        if (pre != chorus && (count[pre] ?? 0) >= 2) labels[pre] = 'Pre-Chorus';
      }
    }
    var verse = 0, chorusNo = 1, bridge = 0;
    var choruses = 0;
    for (final (t, _) in blocks) {
      final k = _key(t);
      if (k == chorus) {
        choruses++;
        continue;
      }
      if (labels.containsKey(k)) continue;
      if ((count[k] ?? 0) >= 2) {
        chorusNo++;
        labels[k] = 'Chorus $chorusNo';
      } else if (choruses >= 2) {
        bridge++;
        labels[k] = bridge == 1 ? 'Bridge' : 'Bridge $bridge';
      } else {
        verse++;
        labels[k] = 'Verse $verse';
      }
    }

    // The parts once each, in the order first sung; the arrangement as sung.
    final written = <String>{};
    final out = StringBuffer();
    final order = <String>[];
    for (final (t, n) in blocks) {
      final k = _key(t);
      final label = labels[k]!;
      if (written.add(k)) {
        if (out.isNotEmpty) out.write('\n\n');
        out
          ..write('[$label]\n')
          ..write(t);
      }
      for (var i = 0; i < n; i++) {
        order.add(_code(label));
      }
    }
    return (out.toString(), order.join(' '));
  }

  static String _code(String label) {
    final l = label.toLowerCase();
    final digits = RegExp(r'\d+').firstMatch(l)?.group(0) ?? '';
    if (l.startsWith('pre')) return 'P$digits';
    if (l.startsWith('verse')) return 'V$digits';
    if (l.startsWith('chorus')) return 'C$digits';
    if (l.startsWith('bridge')) return 'B$digits';
    return label[0].toUpperCase() + digits;
  }

  static String _squeeze(String s) => s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}
