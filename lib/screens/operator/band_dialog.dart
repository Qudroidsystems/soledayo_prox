import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/chords.dart';
import '../../services/band_view.dart';
import 'captions_dialog.dart' show hubUrl;
import 'feature_kit.dart';

/// Musician stage view: the link for the band's tablet or TV, and a preview of what it shows now.
class BandDialog extends StatelessWidget {
  const BandDialog({super.key});

  static const color = Color(0xFFF5A524);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const BandDialog());

  static final _chord = RegExp(r'\[([^\]]*)\]');

  /// A line with its chords drawn above the words, as on the band's screen.
  static Widget line(String l, Color ink, Color chordInk, double size) {
    final spans = <Widget>[];
    var last = 0;
    var chord = '';
    for (final m in _chord.allMatches(l)) {
      if (m.start > last || chord.isNotEmpty) spans.add(_seg(chord, l.substring(last, m.start), ink, chordInk, size));
      chord = m.group(1)!;
      last = m.end;
    }
    spans.add(_seg(chord, l.substring(last), ink, chordInk, size));
    return Padding(padding: const EdgeInsets.only(bottom: 6), child: Wrap(crossAxisAlignment: WrapCrossAlignment.end, children: spans));
  }

  static Widget _seg(String chord, String text, Color ink, Color chordInk, double size) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(chord.isEmpty ? ' ' : chord, style: TextStyle(color: chordInk, fontWeight: FontWeight.w800, fontSize: size * 0.8)),
          Text(text.isEmpty ? ' ' : text, style: TextStyle(color: ink, fontWeight: FontWeight.w600, fontSize: size)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    const color = BandDialog.color;
    return FeatureDialog(
      icon: CupertinoIcons.music_mic,
      title: 'Musician stage view',
      subtitle: 'Chords, key and the next part for the band, on any tablet or TV',
      color: color,
      width: 700,
      child: Obx(() {
        p.version.value;
        p.songs.length;
        BandView.to.todayKeys.length;
        final b = BandView.to.state();
        final song = b['song'] as Map?;
        final now = b['now'] as Map?;
        final next = b['next'] as Map?;
        return SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: const Color(0xFF0B1020),
                border: Border.all(color: const Color(0xFF5B67E8), width: 1.5),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text('${song?['title'] ?? b['title'] ?? ''}'.isEmpty ? 'Nothing live' : '${song?['title'] ?? b['title']}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                  ),
                  if ('${song?['today'] ?? ''}'.isNotEmpty) _pill('Key ${song!['today']}', const [Color(0xFFF0610F), Color(0xFFFF8A3D)]),
                  if ('${song?['bpm'] ?? ''}'.isNotEmpty) ...[const SizedBox(width: 6), _pill('${song!['bpm']} bpm', const [Color(0xFF1E2745), Color(0xFF1E2745)])],
                ]),
                const SizedBox(height: 10),
                if (now != null) ...[
                  Text('${now['label']}'.toUpperCase(), style: const TextStyle(color: Color(0xFF8A96FF), fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1.2)),
                  const SizedBox(height: 4),
                  for (final l in (now['lines'] as List)) line(Chords.transposeText('$l', (song?['shift'] as int?) ?? 0, toKey: '${song?['today'] ?? ''}'), Colors.white, const Color(0xFFFFB15C), 15),
                ],
                if (next != null) ...[
                  const SizedBox(height: 6),
                  Text('NEXT · ${next['label']}', style: const TextStyle(color: Color(0xFFFF8A3D), fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1.2)),
                  for (final l in (next['lines'] as List).take(2)) line(Chords.transposeText('$l', (song?['shift'] as int?) ?? 0, toKey: '${song?['today'] ?? ''}'), Colors.white54, const Color(0xFFFFB15C), 12),
                ],
              ]),
            ),
            if (song != null && song['chords'] != true)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('This song has no chords yet: add them in the song editor (Chords tab), or import a ChordPro file. The band still sees the words, key and road map.',
                    style: TextStyle(color: k.amber, fontSize: 12)),
              ),
            ..._todayKeys(k),
            FSection('Open on the band’s tablet or TV', color: color),
            LinkRow('Band view', hubUrl('/band'), color: color, hint: 'On the page: ♭ ♯ to transpose, Capo, Words only for singers, 1·4·5 for Nashville numbers, A− A+ for size'),
            LinkRow('Chord sheet', hubUrl('/band/charts'), color: color, hint: 'Every song in today’s schedule with chords in today’s keys, ready to print'),
            FSection('What the band sees', color: k.brand),
            for (final t in const [
              'The song’s key and tempo, and the key to play with a capo',
              'The part being sung with chords over the words, the second half too',
              'The next part, and the road map (V1 C V2 C B C) with the current part lit',
              'Messages sent to the stage, and a clock',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(children: [
                  const Icon(CupertinoIcons.music_note_2, size: 14, color: color),
                  const SizedBox(width: 6),
                  Expanded(child: Text(t, style: TextStyle(color: k.text, fontSize: 12.5))),
                ]),
              ),
          ]),
        );
      }),
    );
  }

  /// Today's key for each song in the schedule: every band screen and the chord sheet follow it.
  static List<Widget> _todayKeys(Cockpit k) {
    final p = Presenter.to;
    final b = BandView.to;
    final songs = [
      for (final item in p.schedule)
        if (b.songOf(item) case final song?) (item, song),
    ];
    if (songs.isEmpty) return const [];
    final liveId = p.liveItem.value?.id;
    return [
      FSection('Today’s keys', color: k.accent),
      Text('Set the key a song is sung in today: the band screens and the chord sheet follow. Each player can still transpose or use a capo on their own screen.',
          style: TextStyle(color: k.muted, fontSize: 12)),
      const SizedBox(height: 6),
      for (final (item, song) in songs)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            if (item.id == liveId) const Icon(CupertinoIcons.dot_radiowaves_left_right, size: 14, color: Color(0xFFEF4466)) else const SizedBox(width: 14),
            const SizedBox(width: 6),
            Expanded(child: Text(song.title, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 13, fontWeight: item.id == liveId ? FontWeight.w700 : FontWeight.w400))),
            if (song.key.isEmpty)
              Text('No key in the song', style: TextStyle(color: k.muted, fontSize: 12))
            else ...[
              IconButton(
                tooltip: 'Down a half step',
                visualDensity: VisualDensity.compact,
                onPressed: () => b.setTodayKey(item, Chords.transposeKey(b.todayKey(item, song), -1)),
                icon: const Text('♭', style: TextStyle(fontSize: 17)),
              ),
              SizedBox(
                width: 64,
                child: Text(b.todayKey(item, song), textAlign: TextAlign.center, style: TextStyle(color: b.todayKeys.containsKey(item.id) ? k.accent : k.text, fontWeight: FontWeight.w800, fontSize: 14)),
              ),
              IconButton(
                tooltip: 'Up a half step',
                visualDensity: VisualDensity.compact,
                onPressed: () => b.setTodayKey(item, Chords.transposeKey(b.todayKey(item, song), 1)),
                icon: const Text('♯', style: TextStyle(fontSize: 15)),
              ),
              SizedBox(
                width: 110,
                child: b.todayKeys.containsKey(item.id)
                    ? TextButton(onPressed: () => b.setTodayKey(item, song.key), child: Text('Back to ${song.key}'))
                    : Text('  as written', style: TextStyle(color: k.muted, fontSize: 12)),
              ),
            ],
          ]),
        ),
    ];
  }

  static Widget _pill(String t, List<Color> c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(gradient: LinearGradient(colors: c), borderRadius: BorderRadius.circular(99)),
        child: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
      );
}
