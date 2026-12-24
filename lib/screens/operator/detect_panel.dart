import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/models.dart';
import '../../data/scripture_matcher.dart';
import '../../data/strongs.dart';
import '../../services/song_follower.dart';
import '../../services/ai_assist.dart';
import '../../services/verse_listener.dart';
import '../../services/read_along.dart';
import '../../widgets/animated_menu.dart';
import '../../widgets/cockpit_widgets.dart';
import 'studio_panels.dart';
import 'speech_setup_dialog.dart';

/// Live detection: listens to the sermon (or the singing) and shows the best match with how sure
/// it is, every close match below it, and Greek or Hebrew words as word studies.
class DetectPanel extends StatefulWidget {
  const DetectPanel({super.key});

  @override
  State<DetectPanel> createState() => _DetectPanelState();
}

class _DetectPanelState extends State<DetectPanel> {
  double _split = 0.5; // share of the height for Best Match

  VerseListener get l => VerseListener.to;
  Presenter get p => Presenter.to;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _controls(k),
        const SizedBox(height: 8),
        Obx(() => l.mode.value == 'bible' && l.spoken.isNotEmpty ? _WordCard(word: l.spoken.first) : const SizedBox.shrink()),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            final h = box.maxHeight;
            // Both halves get room; on a short panel the index is left out rather than squeezed.
            if (h < 150) return Obx(() => l.mode.value == 'songs' ? _bestSong(k) : _bestVerse(k));
            final minTop = math.min(90.0, (h - 12) / 2);
            final top = (h * _split).clamp(minTop, math.max(minTop, h - 12 - minTop)).toDouble();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: top, child: Obx(() => l.mode.value == 'songs' ? _bestSong(k) : _bestVerse(k))),
              MouseRegion(
                cursor: SystemMouseCursors.resizeRow,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: (d) => setState(() => _split = ((top + d.delta.dy) / h).clamp(0.15, 0.85)),
                  onDoubleTap: () => setState(() => _split = 0.5),
                  child: SizedBox(
                    height: 12,
                    child: Center(child: Container(width: 36, height: 3, decoration: BoxDecoration(color: k.line, borderRadius: BorderRadius.circular(2)))),
                  ),
                ),
              ),
              Expanded(child: Obx(() => l.mode.value == 'songs' ? _songIndex(k) : _verseIndex(k))),
            ]);
          }),
        ),
      ]),
    );
  }

  /// A chip that opens a menu of choices: (id, name, what happens).
  Widget _choiceChip({
    required String label,
    required IconData icon,
    required bool selected,
    required String tooltip,
    required String heading,
    required List<(String, String, String)> options,
    required String current,
    required void Function(String id) onPick,
    List<Widget> Function(void Function() close)? extra,
  }) {
    return Builder(
      builder: (anchor) => StudioChip(
        label: label,
        icon: icon,
        selected: selected,
        tooltip: tooltip,
        onTap: () => showAnimatedMenu<String>(
          anchor: anchor,
          width: 320,
          builder: (context, close) {
            var i = 0;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              MenuHeading(heading),
              for (final (id, name, about) in options)
                MenuItemRow(
                  index: i++,
                  title: name,
                  subtitle: about,
                  checked: current == id,
                  onTap: () {
                    onPick(id);
                    close(id);
                  },
                ),
              ...?extra?.call(() => close(null)),
              const SizedBox(height: 4),
            ]);
          },
        ),
      ),
    );
  }

  /// Auto-live delay: a sure verse waits on a countdown card (Cancel / Now) before it goes live.
  Widget _delayChip() {
    final a = AiAssist.to;
    final d = a.liveDelay.value;
    return _choiceChip(
      label: 'Delay · ${delayLabel(d)}',
      icon: Icons.timer_outlined,
      selected: d > 0,
      tooltip: 'A verse that goes live by itself waits this long on a card first, so you can cancel it (Esc)',
      heading: 'Before a verse goes live by itself',
      options: const [
        ('0', 'At once', 'No waiting'),
        ('1', '1 second', 'A quick look'),
        ('2', '2 seconds', 'Time to press Esc'),
        ('3', '3 seconds', 'Time to read it'),
        ('5', '5 seconds', 'Careful'),
      ],
      current: '$d',
      onPick: (id) => a.setLiveDelay(int.parse(id)),
      extra: (close) => [
        MenuItemRow(
          index: 6,
          title: 'Forget what it learned',
          subtitle: a.learnedCount == 0 ? 'Nothing learned yet' : 'From ${a.learnedCount} verses you took or turned down',
          icon: Icons.restart_alt_rounded,
          onTap: a.learnedCount == 0
              ? null
              : () {
                  a.forget();
                  close();
                },
        ),
      ],
    );
  }

  /// Voice commands from the sermon microphone.
  Widget _voiceChip() {
    final a = AiAssist.to;
    const options = [
      ('off', 'Off', 'Only verses and words are listened for'),
      ('short', 'Short phrases', '"Next slide", "go back", "clear the screen", "switch to NIV", "show song Way Maker", said on their own'),
      ('wake', 'After "Hey Xpro"', '"Hey Xpro, next slide": safest in a lively sermon'),
    ];
    final cur = options.firstWhere((o) => o.$1 == a.voiceMode.value, orElse: () => options.first);
    return _choiceChip(
      label: 'Voice · ${cur.$2}',
      icon: Icons.record_voice_over_outlined,
      selected: a.voiceMode.value != 'off',
      tooltip: 'Run the screens by voice: next, back, clear, black, logo, switch Bible version, show a song, go live',
      heading: 'Voice commands',
      options: options,
      current: a.voiceMode.value,
      onPick: a.setVoiceMode,
    );
  }

  /// Songs mode: a library song being sung that is not live.
  Widget _songLoadChip() {
    final a = AiAssist.to;
    const options = [
      ('ask', 'Ask', 'A card offers to load it live'),
      ('auto', 'Load by itself', 'It goes live at the part being sung'),
      ('off', 'Off', 'Only listed in the matches'),
    ];
    final cur = options.firstWhere((o) => o.$1 == a.songLoad.value, orElse: () => options.first);
    return _choiceChip(
      label: 'New songs · ${cur.$2}',
      icon: Icons.library_music_outlined,
      selected: a.songLoad.value != 'off',
      tooltip: 'When a song from the library is sung but is not the live one (out of order, or not in the schedule)',
      heading: 'Songs not live',
      options: options,
      current: a.songLoad.value,
      onPick: a.setSongLoad,
    );
  }

  Widget _controls(Cockpit k) {
    return Obx(() {
      final on = l.listening.value;
      final songs = l.mode.value == 'songs';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          StudioChip(
            label: on ? 'Listening' : 'Listen',
            icon: on ? Icons.mic_rounded : Icons.mic_none_rounded,
            selected: on,
            tooltip: 'Listen to the sermon or the singing',
            onTap: l.toggle,
          ),
          const SizedBox(width: 6),
          _Segment(
            items: const {'bible': 'Bible', 'songs': 'Songs'},
            value: l.mode.value,
            onChanged: (v) {
              l.mode.value = v;
              if (v == 'songs') SongFollower.to.on.value = true;
            },
          ),
          const Spacer(),
          Tooltip(
            message: 'Live scripture setup: speech engine, microphone, gain, what verses do, words to expect',
            child: IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.tune_rounded, size: 18, color: k.muted),
              onPressed: () => SpeechSetupDialog.open(context),
            ),
          ),
          Tooltip(
            message: 'Clear the matches',
            child: IconButton(visualDensity: VisualDensity.compact, icon: Icon(Icons.clear_all_rounded, size: 18, color: k.muted), onPressed: l.clear),
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (!songs) ...[
            StudioChip(
              label: 'Auto-live',
              icon: Icons.bolt_rounded,
              live: true,
              selected: l.autoLive.value,
              tooltip: 'Spoken references ("John three sixteen", "verse 17", "the next verse") and Greek or Hebrew words go straight to the screens',
              onTap: () => l.autoLive.toggle(),
            ),
            StudioChip(
              label: 'Auto-preview',
              icon: Icons.visibility_outlined,
              selected: l.autoPreview.value,
              tooltip: 'Show each verse found in the slides straight away (never live)',
              onTap: () => l.autoPreview.toggle(),
            ),
            // A verse found from a phrase ("all things work together for good"): ask, or put it up.
            Builder(
              builder: (anchor) => StudioChip(
                label: 'Phrases · ${_phraseModes.firstWhere((m) => m.$1 == l.phraseMode.value, orElse: () => _phraseModes.first).$2}',
                icon: Icons.format_quote_rounded,
                selected: l.phraseMode.value != 'off',
                tooltip: 'When the preacher quotes or paraphrases a verse without giving the reference',
                onTap: () => showAnimatedMenu<String>(
                  anchor: anchor,
                  width: 300,
                  builder: (context, close) {
                    var i = 0;
                    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const MenuHeading('Verses from phrases'),
                      for (final (id, name, about) in _phraseModes)
                        MenuItemRow(
                          index: i++,
                          title: name,
                          subtitle: about,
                          checked: l.phraseMode.value == id,
                          onTap: () {
                            l.setPhraseMode(id);
                            close(id);
                          },
                        ),
                      const SizedBox(height: 4),
                    ]);
                  },
                ),
              ),
            ),
            _delayChip(),
          ] else ...[
            StudioChip(
              label: SongFollower.to.following.value.isEmpty ? 'Follow singing' : 'Following · ${SongFollower.to.following.value}',
              icon: Icons.queue_music_rounded,
              selected: SongFollower.to.on.value,
              tooltip: 'The live song moves to the slide being sung',
              onTap: () => SongFollower.to.on.toggle(),
            ),
            _songLoadChip(),
          ],
          _voiceChip(),
          // The words on the screens light up as they are read or sung.
          StudioChip(
            label: 'Highlight words',
            icon: Icons.format_color_text_rounded,
            selected: ReadAlong.to.enabled.value,
            tooltip: 'Colour the words on the screens as they are read (scripture) or sung (songs)',
            onTap: () => ReadAlong.to.setEnabled(!ReadAlong.to.enabled.value),
          ),
          Builder(
            builder: (anchor) => Tooltip(
              message: 'Highlight colour',
              child: GestureDetector(
                onTap: () => showAnimatedMenu<int>(
                  anchor: anchor,
                  width: 220,
                  builder: (context, close) {
                    var i = 0;
                    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const MenuHeading('Highlight colour'),
                      for (final (name, c) in _readColors)
                        MenuItemRow(
                          index: i++,
                          title: name,
                          checked: ReadAlong.to.color.value == c,
                          leading: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: c == 0 ? k.accent : Color(c), border: Border.all(color: Colors.white24)),
                          ),
                          onTap: () {
                            ReadAlong.to.setColor(c);
                            close(c);
                          },
                        ),
                      const SizedBox(height: 4),
                    ]);
                  },
                ),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(7), border: Border.all(color: k.edge)),
                    alignment: Alignment.center,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ReadAlong.to.color.value == 0 ? k.accent : Color(ReadAlong.to.color.value),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _swap(
            l.error.value,
            l.error.value == null
                ? const SizedBox(width: double.infinity)
                : Padding(padding: const EdgeInsets.only(top: 6), child: Text(l.error.value!, style: TextStyle(color: k.red, fontSize: 12))),
          ),
        ),
        if (on && l.onComputer.value)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('No internet: listening on this computer until Deepgram is back', style: TextStyle(color: k.amber, fontSize: 12)),
          ),
        if (on && l.heard.value.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('… ${l.heard.value}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11, fontStyle: FontStyle.italic)),
          ),
      ]);
    });
  }

  Widget _box(Cockpit k, String title, Widget trailing, Widget child) => Container(
        decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.edge)),
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(title, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13))),
            trailing,
          ]),
          const SizedBox(height: 8),
          Expanded(child: child),
        ]),
      );

  Widget _status(Cockpit k, bool hasMatch) {
    final on = l.listening.value;
    if (!on && !hasMatch) return CTag('IDLE', color: k.muted, outline: true);
    if (hasMatch && l.bestFinal.value) return CTag('FINAL', color: k.text);
    return CTag('TRACKING', color: k.text, outline: true);
  }

  Widget _empty(Cockpit k, String text) =>
      Center(child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: k.muted, fontSize: 12)));

  Widget _bestVerse(Cockpit k) {
    final b = l.best.value;
    return _box(
      k,
      'Best Match',
      _status(k, b != null),
      _swap(b?.ref.label, b == null
          ? _empty(k, l.listening.value ? 'Listening… the closest verse appears here.' : 'Start listening to find the verses being preached.')
          : SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(b.ref.label, style: TextStyle(color: k.text, fontWeight: FontWeight.w800, fontSize: 18))),
                  _Percent(b.percent, style: TextStyle(color: _tone(k, b.percent), fontWeight: FontWeight.w800, fontSize: 18)),
                ]),
                const SizedBox(height: 4),
                Text(b.text, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12, height: 1.35)),
                const SizedBox(height: 8),
                Wrap(spacing: 14, runSpacing: 6, children: [
                  _stat(k, 'Confidence', '${b.percent}%'),
                  _stat(k, 'Match tier', b.tier.label),
                  _stat(k, 'Words matched', b.tier == MatchTier.direct ? 'Reference' : '${b.wordsMatched} of ${b.wordsHeard}'),
                  _stat(k, 'Search time', '${l.searchMs.value} ms'),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  StudioChip(label: 'Show', icon: Icons.visibility_outlined, onTap: () => p.showPassage(b.ref)),
                  const SizedBox(width: 6),
                  StudioChip(label: 'Live', icon: Icons.play_arrow_rounded, selected: true, live: true, onTap: () => p.showPassage(b.ref, live: true)),
                ]),
              ]),
            )),
    );
  }

  /// Swaps content with a short fade, rise and scale whenever [key] changes.
  Widget _swap(Object? key, Widget child) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, fit: StackFit.passthrough, children: [...previous, ?current]),
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a),
            child: ScaleTransition(scale: Tween(begin: 0.98, end: 1.0).animate(a), alignment: Alignment.topCenter, child: c),
          ),
        ),
        child: KeyedSubtree(key: ValueKey(key ?? '—'), child: child),
      );

  /// Confidence colour: green when sure, orange when likely, muted below.
  static Color _tone(Cockpit k, int percent) => percent >= 80 ? k.green : (percent >= 55 ? k.accent : k.muted);

  Widget _stat(Cockpit k, String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 9, letterSpacing: 0.6, fontWeight: FontWeight.w600)),
        Text(value, style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600)),
      ]);

  Widget _verseIndex(Cockpit k) {
    final list = l.candidates.toList();
    final version = p.kjv.value?.translation ?? 'KJV';
    return _box(
      k,
      'Candidate Index',
      Text('${list.length} ${list.length == 1 ? 'match' : 'matches'}', style: TextStyle(color: k.muted, fontSize: 11)),
      list.isEmpty
          ? _empty(k, 'Close matches are ranked here as words arrive.')
          : ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final c = list[i];
                return Appear(key: ValueKey('v${c.ref.label}'), delayMs: i * 35, child: _Card(
                  rank: i + 1,
                  title: c.ref.label,
                  percent: c.percent,
                  tag: switch (c.tier) { MatchTier.direct => 'DR', MatchTier.quote => 'RA', MatchTier.semantic => 'SM' },
                  tagTip: c.tier.label,
                  meta: version,
                  snippet: c.text,
                  onTap: () => p.showPassage(c.ref),
                  onLive: () => p.showPassage(c.ref, live: true),
                ));
              },
            ),
    );
  }

  // ------------------------------------------------------------------ songs

  Song? _song(int id) => p.songs.firstWhereOrNull((s) => s.id == id);

  void _showSong(SongCandidate c, {bool live = false}) {
    final s = _song(c.songId);
    if (s == null) return;
    p.showSong(s);
    if (live) {
      final slides = s.slides();
      final i = slides.indexWhere((x) => x.group == c.section);
      p.goLiveShowing(i < 0 ? 0 : i);
    }
  }

  Widget _bestSong(Cockpit k) {
    final list = l.songCandidates.toList();
    final b = list.isEmpty ? null : list.first;
    return _box(
      k,
      'Best Match',
      _status(k, b != null),
      _swap(b == null ? null : '${b.songId}|${b.section}', b == null
          ? _empty(k, 'Start listening to match what is being sung.')
          : SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontWeight: FontWeight.w800, fontSize: 18))),
                  _Percent(b.percent, style: TextStyle(color: _tone(k, b.percent), fontWeight: FontWeight.w800, fontSize: 18)),
                ]),
                Text([if (b.artist.isNotEmpty) b.artist, b.section].join(' · '), style: TextStyle(color: k.muted, fontSize: 12)),
                const SizedBox(height: 4),
                Text(b.text, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12, height: 1.35)),
                const SizedBox(height: 8),
                Wrap(spacing: 14, runSpacing: 6, children: [
                  _stat(k, 'Confidence', '${b.percent}%'),
                  _stat(k, 'Section', b.section),
                  _stat(k, 'Search time', '${l.searchMs.value} ms'),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  StudioChip(label: 'Show', icon: Icons.visibility_outlined, onTap: () => _showSong(b)),
                  const SizedBox(width: 6),
                  StudioChip(label: 'Live', icon: Icons.play_arrow_rounded, selected: true, live: true, onTap: () => _showSong(b, live: true)),
                ]),
              ]),
            )),
    );
  }

  Widget _songIndex(Cockpit k) {
    final list = l.songCandidates.toList();
    return _box(
      k,
      'Candidate Index',
      Text('${list.length} ${list.length == 1 ? 'song' : 'songs'}', style: TextStyle(color: k.muted, fontSize: 11)),
      list.isEmpty
          ? _empty(k, p.songs.isEmpty ? 'Add songs to the library to match them.' : 'Songs from your library are ranked here as they are sung.')
          : ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final c = list[i];
                return Appear(key: ValueKey('s${c.songId}|${c.section}'), delayMs: i * 35, child: _Card(
                  rank: i + 1,
                  title: c.title,
                  percent: c.percent,
                  tag: c.section,
                  tagTip: 'Section',
                  meta: c.artist,
                  snippet: c.text.replaceAll('\n', ' / '),
                  onTap: () => _showSong(c),
                  onLive: () => _showSong(c, live: true),
                ));
              },
            ),
    );
  }
}

/// One ranked match: rank, title, %, tag, version or artist, and a snippet.
class _Card extends StatelessWidget {
  const _Card({
    required this.rank,
    required this.title,
    required this.percent,
    required this.tag,
    required this.tagTip,
    required this.meta,
    required this.snippet,
    required this.onTap,
    required this.onLive,
  });

  final int rank;
  final String title;
  final int percent;
  final String tag;
  final String tagTip;
  final String meta;
  final String snippet;
  final VoidCallback onTap;
  final VoidCallback onLive;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Material(
      color: k.panel,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        onDoubleTap: onLive,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 22, child: Text('$rank', style: TextStyle(color: k.muted, fontSize: 12, fontWeight: FontWeight.w700))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13))),
                  const SizedBox(width: 6),
                  Tooltip(message: tagTip, child: CTag(tag, color: k.muted, outline: true)),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Flexible(child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11))),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(snippet, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11, height: 1.3)),
              ]),
            ),
            Column(children: [
              Text('$percent%', style: TextStyle(color: k.text, fontWeight: FontWeight.w800, fontSize: 13)),
              IconButton(
                tooltip: 'Live',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.play_arrow_rounded, size: 18, color: k.text),
                onPressed: onLive,
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// A Greek or Hebrew word heard in the sermon, with its word study.
class _WordCard extends StatelessWidget {
  const _WordCard({required this.word});

  final SpokenWord word;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final e = word.entry;
    final p = Presenter.to;
    final greek = e.id.startsWith('G');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.text.withValues(alpha: 0.5))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CTag(greek ? 'GREEK' : 'HEBREW', color: k.text),
          const SizedBox(width: 8),
          Text(e.id, style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w700)),
          const Spacer(),
          Text('heard “${word.heard}” · ${(word.score * 100).round()}%', style: TextStyle(color: k.muted, fontSize: 11)),
          IconButton(
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 16, color: k.muted),
            onPressed: () => VerseListener.to.spoken.remove(word),
          ),
        ]),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(e.lemma, style: TextStyle(color: k.text, fontSize: 22, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Flexible(child: Text(e.translit, style: TextStyle(color: k.text, fontSize: 14, fontStyle: FontStyle.italic))),
        ]),
        Text(e.gloss, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600)),
        if (e.definition.isNotEmpty)
          Text(e.definition, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11, height: 1.3)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          StudioChip(label: 'Show', icon: Icons.visibility_outlined, onTap: () => p.showWordStudy(e)),
          StudioChip(label: 'Live', icon: Icons.play_arrow_rounded, selected: true, live: true, onTap: () => p.showWordStudy(e, live: true)),
          StudioChip(label: 'Clear From Display', icon: Icons.layers_clear_outlined, onTap: p.clearWordStudy),
        ]),
      ]),
    );
  }
}

/// Two or three choices side by side.
class _Segment extends StatelessWidget {
  const _Segment({required this.items, required this.value, required this.onChanged});

  final Map<String, String> items;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Container(
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final e in items.entries)
          GestureDetector(
            onTap: () => onChanged(e.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: e.key == value ? k.brand : Colors.transparent, borderRadius: BorderRadius.circular(4)),
              child: Text(e.value, style: TextStyle(color: e.key == value ? k.onBrand : k.muted, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
      ]),
    );
  }
}

/// A percentage that counts up or down to its new value.
const _readColors = <(String, int)>[
  ('Gold', 0xFFFFC14D),
  ('Orange', 0xFFFF8A3D),
  ('Sky blue', 0xFF5CC8FF),
  ('Green', 0xFF4ADE80),
  ('Pink', 0xFFFF6FAE),
  ('Theme accent', 0),
];

class _Percent extends StatelessWidget {
  const _Percent(this.value, {required this.style});

  final int value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value.toDouble()),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 300),
          style: style,
          child: Text('${v.round()}%'),
        ),
      );
}

/// Live detection › Phrases: (id, name, what happens).
const _phraseModes = [
  ('ask', 'Ask first', 'A card asks before the verse goes up'),
  ('auto', 'Show automatically', 'Goes live when Auto-live is on and the match is sure; otherwise to the slides'),
  ('off', 'Off', 'Only listed in the matches'),
];
