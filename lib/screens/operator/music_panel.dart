import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/file_chooser.dart';
import '../../services/walk_in_music.dart';
import '../../widgets/cockpit_widgets.dart';

/// The Walk-in music panel: play, fade out, next, volume, shuffle, "fade out when the service starts",
/// and the playlist (add, drag to reorder, double-click to play from there).
class MusicPanel extends StatelessWidget {
  const MusicPanel({super.key});

  static String _t(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _add() async {
    final paths = await FileChooser.pickPaths(extensions: WalkInMusic.audioTypes, prompt: 'Choose music for walk-in', multiple: true);
    if (paths.isNotEmpty) WalkInMusic.to.addTracks(paths);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final m = WalkInMusic.to;
    return Obx(() {
      final tracks = m.tracks.toList();
      final playing = m.playing.value;
      final dur = m.duration.value;
      final pos = m.position.value;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
          child: Row(children: [
            Icon(playing ? CupertinoIcons.music_note_2 : CupertinoIcons.music_note, size: 18, color: playing ? k.green : k.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                m.nowTitle.isEmpty ? 'Nothing playing' : m.nowTitle,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
            if (m.fading.value) Text('fading…', style: TextStyle(color: k.amber, fontSize: 11, fontWeight: FontWeight.w600)),
            if (dur > Duration.zero) Text('  ${_t(pos)} / ${_t(dur)}', style: TextStyle(color: k.muted, fontSize: 11.5)),
          ]),
        ),
        if (dur > Duration.zero)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: LinearProgressIndicator(value: dur.inMilliseconds == 0 ? 0 : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0), minHeight: 3),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Row(children: [
            IconButton(tooltip: 'Previous', onPressed: tracks.isEmpty ? null : m.previous, icon: const Icon(Icons.skip_previous_rounded)),
            IconButton.filledTonal(
              tooltip: playing ? 'Pause' : 'Play (fades in)',
              onPressed: tracks.isEmpty ? null : m.togglePlay,
              icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            IconButton(tooltip: 'Next', onPressed: tracks.isEmpty ? null : m.next, icon: const Icon(Icons.skip_next_rounded)),
            const SizedBox(width: 4),
            CButton('Fade out', icon: CupertinoIcons.speaker_slash, height: 30, color: k.amber, onPressed: playing && !m.fading.value ? () => m.fadeOut(reason: 'the operator') : null),
            const Spacer(),
            IconButton(
              tooltip: m.shuffle.value ? 'Shuffle on' : 'Shuffle off',
              onPressed: () => m.setShuffle(!m.shuffle.value),
              icon: Icon(Icons.shuffle_rounded, color: m.shuffle.value ? k.accent : k.muted),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            Icon(Icons.volume_down_rounded, size: 18, color: k.muted),
            Expanded(child: Slider(value: m.volume.value, min: 0, max: 100, onChanged: m.setVolume)),
            SizedBox(width: 34, child: Text('${m.volume.value.round()}', style: TextStyle(color: k.muted, fontSize: 12))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            Checkbox(
              value: m.fadeOnLive.value,
              onChanged: (v) {
                m.fadeOnLive.value = v ?? true;
                m.save();
              },
            ),
            Expanded(
              child: Text('Fade out when the service starts (a song or reading goes live, or the countdown ends)',
                  style: TextStyle(color: k.text, fontSize: 12)),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: Row(children: [
            Text('Fade', style: TextStyle(color: k.muted, fontSize: 12)),
            Expanded(
              child: Slider(
                value: m.fadeSeconds.value,
                min: 1,
                max: 12,
                divisions: 11,
                onChanged: (v) => m.fadeSeconds.value = v,
                onChangeEnd: (_) => m.save(),
              ),
            ),
            Text('${m.fadeSeconds.value.round()} s', style: TextStyle(color: k.muted, fontSize: 12)),
          ]),
        ),
        Divider(height: 1, color: k.edge),
        Expanded(
          child: tracks.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('Add music for before and after the service. It plays through this laptop\'s sound output, to the sound desk.',
                        textAlign: TextAlign.center, style: TextStyle(color: k.muted, fontSize: 12)),
                  ),
                )
              : ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: tracks.length,
                  onReorder: m.move,
                  itemBuilder: (context, i) {
                    final now = playing && i == m.index.value;
                    return ReorderableDragStartListener(
                      key: ValueKey(tracks[i]),
                      index: i,
                      child: InkWell(
                        onDoubleTap: () => m.play(from: i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          child: Row(children: [
                            SizedBox(
                              width: 22,
                              child: now
                                  ? Icon(Icons.graphic_eq_rounded, size: 16, color: k.green)
                                  : Text('${i + 1}', style: TextStyle(color: k.muted, fontSize: 11.5)),
                            ),
                            Expanded(
                              child: Text(WalkInMusic.titleOf(tracks[i]),
                                  overflow: TextOverflow.ellipsis, style: TextStyle(color: now ? k.green : k.text, fontSize: 12.5, fontWeight: now ? FontWeight.w700 : FontWeight.w400)),
                            ),
                            IconButton(
                              tooltip: 'Play from here',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => m.play(from: i),
                              icon: Icon(Icons.play_circle_outline_rounded, size: 18, color: k.muted),
                            ),
                            IconButton(
                              tooltip: 'Take out of the list',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => m.removeAt(i),
                              icon: Icon(Icons.close_rounded, size: 16, color: k.muted),
                            ),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: TextButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add music')),
        ),
      ]);
    });
  }
}
