import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/output_service.dart';
import '../../services/verse_listener.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/screen_message.dart';
import 'library_panel.dart';
import 'live_panels.dart';

/// Small studio buttons used in the new panels: an icon and a short label, quiet until hovered.
class StudioChip extends StatelessWidget {
  const StudioChip({super.key, required this.label, this.icon, this.onTap, this.selected = false, this.tooltip});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool selected;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final fg = onTap == null ? k.muted.withValues(alpha: 0.5) : (selected ? k.bg : k.text);
    final chip = Material(
      color: selected ? k.text : k.bezel,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: selected ? k.text : k.line)),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) Icon(icon, size: 15, color: fg),
            if (icon != null && label.isNotEmpty) const SizedBox(width: 5),
            if (label.isNotEmpty) Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600))),
          ]),
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}

String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

// ==================================================================== live transcript

/// What the preacher says, as text, with the time of each phrase. Uses the computer's own speech
/// recognition (on a Mac it can work offline). The same listening also finds the verses (Live panel).
class TranscriptPanel extends StatefulWidget {
  const TranscriptPanel({super.key});

  @override
  State<TranscriptPanel> createState() => _TranscriptPanelState();
}

class _TranscriptPanelState extends State<TranscriptPanel> {
  final _scroll = ScrollController();
  bool _follow = true; // keep the newest line in view
  Worker? _w;

  VerseListener get l => VerseListener.to;

  @override
  void initState() {
    super.initState();
    _w = ever(l.lines, (_) => _toEnd());
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final atEnd = _scroll.position.pixels >= _scroll.position.maxScrollExtent - 24;
      if (atEnd != _follow) setState(() => _follow = atEnd);
    });
  }

  void _toEnd() {
    if (!_follow) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    _w?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String get _text => [for (final t in l.lines) '[${_clock(t.at)}] ${t.text}'].join('\n');

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    Presenter.to.say('Transcript copied');
  }

  /// Saves the transcript as a text file in Documents › SoleXpro Transcripts and shows it.
  Future<void> _export() async {
    if (l.lines.isEmpty) return;
    try {
      final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
      final dir = Directory('$home/Documents/SoleXpro Transcripts');
      await dir.create(recursive: true);
      final t = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final f = File('${dir.path}/Transcript ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}.${two(t.minute)}.txt');
      await f.writeAsString(_text);
      if (Platform.isMacOS) await Process.run('open', ['-R', f.path]);
      Presenter.to.say('Transcript saved: ${f.path}');
    } catch (e) {
      Presenter.to.say('Could not save the transcript: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Obx(() {
      final on = l.listening.value;
      final lines = l.lines.toList();
      final partial = l.partial.value;
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            StudioChip(label: on ? 'Live' : 'Off', icon: on ? Icons.graphic_eq_rounded : Icons.mic_off_outlined, selected: on, onTap: l.toggle,
                tooltip: on ? 'Stop transcribing' : 'Start transcribing'),
            StudioChip(label: 'Copy', icon: Icons.copy_rounded, onTap: lines.isEmpty ? null : _copy),
            StudioChip(label: 'Export', icon: Icons.download_rounded, onTap: lines.isEmpty ? null : _export, tooltip: 'Save as a text file'),
            StudioChip(label: 'Clear', icon: Icons.delete_outline_rounded, onTap: lines.isEmpty ? null : l.clearTranscript),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: lines.isEmpty && partial.isEmpty
                ? Center(child: Text(on ? 'Listening…' : 'Transcript appears here', style: TextStyle(color: k.muted, fontSize: 12)))
                : ListView(controller: _scroll, children: [
                    for (final t in lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: '${_clock(t.at)}  ', style: TextStyle(color: k.muted, fontSize: 10, fontFeatures: const [FontFeature.tabularFigures()])),
                          TextSpan(text: t.text, style: TextStyle(color: k.text, fontSize: 13, height: 1.35)),
                        ])),
                      ),
                    if (partial.isNotEmpty)
                      Text(partial, style: TextStyle(color: k.muted, fontSize: 13, fontStyle: FontStyle.italic, height: 1.35)),
                  ]),
          ),
          if (l.error.value != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(l.error.value!, style: TextStyle(color: k.red, fontSize: 11))),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: StudioChip(
                label: on ? 'Stop transcribing' : 'Start transcribing',
                icon: on ? Icons.stop_rounded : Icons.mic_none_rounded,
                selected: on,
                onTap: l.toggle,
              ),
            ),
            const SizedBox(width: 8),
            _Dot(on: on),
          ]),
        ]),
      );
    });
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 12,
      height: 12,
      decoration: BoxDecoration(shape: BoxShape.circle, color: on ? k.text : k.line, border: Border.all(color: k.muted)),
    );
  }
}

// ==================================================================== live detection

/// Verses found while the preacher speaks: the best match in front, the other close matches beside it.
class DetectPanel extends StatelessWidget {
  const DetectPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final l = VerseListener.to;
    final p = Presenter.to;
    Widget box(String title, Widget trailing, Widget child) => Container(
          decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.line)),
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const ListenBar(),
        const SizedBox(height: 8),
        Expanded(
          child: Obx(() {
            final list = l.suggestions.toList();
            final best = list.isEmpty ? null : list.first;
            final rest = list.length > 1 ? list.sublist(1) : const <dynamic>[];
            return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: box(
                  'Best match',
                  CTag(l.listening.value ? 'TRACKING' : 'IDLE', color: l.listening.value ? k.text : k.muted, outline: !l.listening.value),
                  best == null
                      ? Center(child: Text('Top detected verse will appear here.', textAlign: TextAlign.center, style: TextStyle(color: k.muted, fontSize: 12)))
                      : InkWell(
                          onTap: () => p.showPassage(best.ref),
                          onDoubleTap: () => p.showPassage(best.ref, live: true),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(best.ref.label, style: TextStyle(color: k.text, fontWeight: FontWeight.w800, fontSize: 16)),
                            const SizedBox(height: 4),
                            Text(best.how == 'quote' ? 'Read aloud' : 'Spoken reference', style: TextStyle(color: k.muted, fontSize: 11)),
                            const SizedBox(height: 6),
                            Expanded(child: Text('“${best.heard}”', overflow: TextOverflow.fade, style: TextStyle(color: k.muted, fontSize: 12, fontStyle: FontStyle.italic))),
                            Row(children: [
                              StudioChip(label: 'Show', icon: Icons.visibility_outlined, onTap: () => p.showPassage(best.ref)),
                              const SizedBox(width: 6),
                              StudioChip(label: 'Live', icon: Icons.play_arrow_rounded, selected: true, onTap: () => p.showPassage(best.ref, live: true)),
                            ]),
                          ]),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: box(
                  'Candidate index',
                  Text('${rest.length} matches', style: TextStyle(color: k.muted, fontSize: 11)),
                  rest.isEmpty
                      ? Center(child: Text('Close matches will be indexed here as words arrive.', textAlign: TextAlign.center, style: TextStyle(color: k.muted, fontSize: 12)))
                      : ListView(children: [
                          for (final v in list.skip(1))
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(v.ref.label, style: TextStyle(color: k.text, fontWeight: FontWeight.w600)),
                              subtitle: Text(v.heard, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11)),
                              onTap: () => p.showPassage(v.ref),
                              trailing: IconButton(
                                tooltip: 'Live',
                                icon: Icon(Icons.play_arrow_rounded, color: k.text, size: 18),
                                onPressed: () => p.showPassage(v.ref, live: true),
                              ),
                            ),
                        ]),
                ),
              ),
            ]);
          }),
        ),
      ]),
    );
  }
}

// ==================================================================== announce

/// Messages for the congregation: a scrolling ticker, a banner or an alert, on the main screen,
/// the stage display or both. Notes are the recent messages, one click to load.
class AnnouncePanel extends StatefulWidget {
  const AnnouncePanel({super.key});

  @override
  State<AnnouncePanel> createState() => _AnnouncePanelState();
}

class _AnnouncePanelState extends State<AnnouncePanel> {
  final p = Presenter.to;
  late final _text = TextEditingController(text: p.screenMessage.value);
  bool _history = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Widget label(String t) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t, style: TextStyle(color: k.muted, fontSize: 11)));
    Widget pick<T>(String title, T value, Map<T, String> items, ValueChanged<T> onChanged) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            label(title),
            Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.line)),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<T>(
                  value: items.containsKey(value) ? value : items.keys.first,
                  isExpanded: true,
                  isDense: true,
                  dropdownColor: k.panel,
                  style: TextStyle(color: k.text, fontSize: 12),
                  items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) {
                    if (v != null) onChanged(v);
                  },
                ),
              ),
            ),
          ]),
        );
    return Obx(() {
      final live = p.screenMessage.value.isNotEmpty;
      final recent = p.recentMessages.toList();
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            StudioChip(label: live ? 'Live' : 'Off air', icon: Icons.podcasts_rounded, selected: live, onTap: live ? p.clearScreenMessage : null,
                tooltip: live ? 'On the screen now: click to clear' : 'Nothing on the screen'),
            const Spacer(),
            StudioChip(label: 'History (${recent.length})', icon: Icons.history_rounded, selected: _history, onTap: () => setState(() => _history = !_history)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            for (final e in ScreenMessages.styles.entries) ...[
              Expanded(
                child: StudioChip(
                  label: switch (e.key) { 'ticker' => 'Ticker', 'banner' => 'Banner', _ => 'Alert' },
                  icon: switch (e.key) { 'ticker' => Icons.view_day_outlined, 'banner' => Icons.call_to_action_outlined, _ => Icons.crop_square_rounded },
                  selected: p.messageStyle.value == e.key,
                  tooltip: e.value,
                  onTap: () => p.setMessageLook(style: e.key),
                ),
              ),
              if (e.key != ScreenMessages.styles.keys.last) const SizedBox(width: 6),
            ],
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: _history
                ? (recent.isEmpty
                    ? Center(child: Text('Messages you send are kept here.', style: TextStyle(color: k.muted, fontSize: 12)))
                    : ListView(children: [
                        for (final m in recent)
                          ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                            title: Text(m, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12)),
                            onTap: () => setState(() {
                              _text.text = m;
                              _history = false;
                            }),
                          ),
                      ]))
                : TextField(
                    controller: _text,
                    expands: true,
                    maxLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(color: k.text, fontSize: 13),
                    decoration: const InputDecoration(hintText: 'Type an announcement…', contentPadding: EdgeInsets.all(10)),
                  ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            pick<String>('Show on', p.messageTarget.value, const {'screen': 'Screen', 'stage': 'Stage', 'both': 'Both'}, (v) => p.setMessageLook(target: v)),
            const SizedBox(width: 6),
            pick<int>('Speed', p.messageSpeed.value, const {1: 'Slow', 2: 'Normal', 3: 'Fast'}, (v) => p.setMessageLook(speed: v)),
            const SizedBox(width: 6),
            pick<int>('Stays', p.messageSeconds.value, const {0: 'Until cleared', 15: '15 s', 30: '30 s', 60: '1 min', 120: '2 min', 300: '5 min'},
                (v) => p.setMessageLook(seconds: v)),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: StudioChip(label: 'Broadcast live', icon: Icons.play_arrow_rounded, selected: true, onTap: () => p.sendMessage(_text.text)),
            ),
            const SizedBox(width: 6),
            StudioChip(label: 'Clear', icon: Icons.close_rounded, onTap: live ? p.clearScreenMessage : null),
          ]),
        ]),
      );
    });
  }
}

// ==================================================================== output

/// The program monitor (what is on the screens) with the screen controls under it.
class OutputPanel extends StatelessWidget {
  const OutputPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return const SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LivePane(),
        ControlBar(),
      ]),
    );
  }
}

// ==================================================================== status bar

/// The line at the bottom: outputs, transcription, what is live.
class StudioStatusBar extends StatelessWidget {
  const StudioStatusBar({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final out = OutputService.to;
    final l = VerseListener.to;
    Widget item(String text, {IconData? icon, bool on = false}) => Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon == null)
              Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: on ? k.text : k.muted.withValues(alpha: 0.5)))
            else
              Icon(icon, size: 12, color: on ? k.text : k.muted),
            const SizedBox(width: 6),
            Text(text, style: TextStyle(color: on ? k.text : k.muted, fontSize: 11)),
          ]),
        );
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: k.line))),
      child: Obx(() {
        p.version.value;
        final main = out.channel(OutputKind.main).status.value == OutputStatus.running;
        final stage = out.channel(OutputKind.stage).status.value == OutputStatus.running;
        final liveLabel = p.black.value
            ? 'Black'
            : p.logo.value
                ? 'Logo'
                : (p.liveItem.value?.title ?? '—');
        return Row(children: [
          item(main ? 'Audience output on' : 'Audience output off', on: main),
          item(stage ? 'Stage display on' : 'Stage display off', on: stage),
          item('NDI off'),
          item(l.listening.value ? 'Transcribing' : 'Transcription off', icon: Icons.schedule_rounded, on: l.listening.value),
          item('${p.schedule.length} in queue'),
          Flexible(child: Text('Live: $liveLabel', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 11))),
          const Spacer(),
          Text(Platform.operatingSystem == 'macos' ? 'macOS' : Platform.operatingSystem, style: TextStyle(color: k.muted, fontSize: 11)),
          const SizedBox(width: 12),
          Text('SoleXpro', style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w600)),
        ]);
      }),
    );
  }
}
