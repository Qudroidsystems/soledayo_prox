import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/dock.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/os_open.dart';
import '../../data/models.dart';
import '../../services/sermon_points.dart';
import '../../services/output_service.dart';
import '../../services/file_chooser.dart';
import '../../services/transcript_export.dart';
import '../../services/verse_listener.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/screen_message.dart';
import 'live_panels.dart';
import 'quote_cards_dialog.dart';

/// Small studio buttons used in the new panels: an icon and a short label, quiet until hovered.
class StudioChip extends StatelessWidget {
  const StudioChip({super.key, this.live = false, required this.label, this.icon, this.onTap, this.selected = false, this.tooltip});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool selected;
  final String? tooltip;

  /// A go-live / output action: filled with the live colour (orange) instead of the brand colour.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return SoftChip(icon: icon, label: label, selected: selected, color: live ? k.accent : k.brand, onTap: onTap, tooltip: tooltip);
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

  /// A line of the transcript: up as a quote, into the sermon points, or copied.
  Future<void> _lineMenu(String text, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: const [
        PopupMenuItem(value: 'live', child: Text('Show as a quote, live')),
        PopupMenuItem(value: 'show', child: Text('Show as a quote in the slides')),
        PopupMenuItem(value: 'point', child: Text('Add to the sermon points')),
        PopupMenuItem(value: 'card', child: Text('Make a quote card…')),
        PopupMenuItem(value: 'copy', child: Text('Copy')),
      ],
    );
    switch (choice) {
      case 'live':
        SermonPoints.to.quote(text);
      case 'show':
        SermonPoints.to.quote(text, live: false);
      case 'point':
        SermonPoints.to.add(text);
        DockController.to.reveal('points');
      case 'card':
        if (mounted) QuoteCardsDialog.open(context, text: text);
      case 'copy':
        Clipboard.setData(ClipboardData(text: text));
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _text));
    Presenter.to.say('Transcript copied');
  }

  /// Saves the transcript as a PDF or a text file, where the operator chooses.
  Future<void> _export(String kind) async {
    if (l.lines.isEmpty) return;
    final lines = l.lines.toList();
    final p = Presenter.to;
    final when = lines.first.at;
    try {
      final service = p.serviceName.value;
      final bytes = kind == 'pdf'
          ? await TranscriptExport.pdf(lines, title: 'Sermon transcript', subtitle: service)
          : Uint8List.fromList(utf8.encode(TranscriptExport.text(lines, title: service.isEmpty ? 'Transcript' : '$service transcript')));
      final path = await FileChooser.save(
        name: TranscriptExport.fileName(when, kind),
        bytes: bytes,
        prompt: 'Save the transcript',
        mime: kind == 'pdf' ? 'application/pdf' : 'text/plain',
      );
      if (path == null) return;
      await OsOpen.revealFile(path);
      p.say('Transcript saved: $path');
    } catch (e) {
      p.say('Could not save the transcript: $e');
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
            PopupMenuButton<String>(
              enabled: lines.isNotEmpty,
              tooltip: 'Save the transcript',
              color: k.panel,
              onSelected: _export,
              itemBuilder: (_) => [
                PopupMenuItem(value: 'pdf', child: Text('Export as PDF…', style: TextStyle(color: k.text))),
                PopupMenuItem(value: 'txt', child: Text('Export as text…', style: TextStyle(color: k.text))),
              ],
              child: IgnorePointer(child: StudioChip(label: 'Export', icon: Icons.download_rounded, onTap: lines.isEmpty ? null : () {})),
            ),
            StudioChip(label: 'Clear', icon: Icons.delete_outline_rounded, onTap: lines.isEmpty ? null : l.clearTranscript),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: lines.isEmpty && partial.isEmpty
                ? Center(child: Text(on ? 'Listening…' : 'Transcript appears here', style: TextStyle(color: k.muted, fontSize: 12)))
                : ListView(controller: _scroll, children: [
                    for (final t in lines)
                      // Click a line: show it as a quote, add it to the sermon points, or copy it.
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) => _lineMenu(t.text, d.globalPosition),
                          onSecondaryTapUp: (d) => _lineMenu(t.text, d.globalPosition),
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text.rich(TextSpan(children: [
                              TextSpan(text: '${_clock(t.at)}  ', style: TextStyle(color: k.muted, fontSize: 10, fontFeatures: const [FontFeature.tabularFigures()])),
                              TextSpan(text: t.text, style: TextStyle(color: k.text, fontSize: 13, height: 1.35)),
                            ])),
                          ),
                        ),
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
            Tooltip(
              message: switch (l.engine.value) { 'deepgram' => 'Deepgram (cloud) · change in Settings', 'whisper' => 'Whisper (offline) · change in Settings', _ => 'This computer · change in Settings' },
              child: CTag(switch (l.engine.value) { 'deepgram' => 'DG', 'whisper' => 'WHISPER', _ => 'LOCAL' }, color: k.muted, outline: true),
            ),
            const SizedBox(width: 6),
            _Meter(level: on ? l.level.value : 0),
          ]),
        ]),
      );
    });
  }
}

/// The input signal: five bars that light with the level.
class _Meter extends StatelessWidget {
  const _Meter({required this.level});

  final double level;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Tooltip(
      message: 'Microphone signal',
      child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < 5; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: 3,
            height: 6.0 + i * 3,
            margin: const EdgeInsets.only(left: 2),
            decoration: BoxDecoration(color: level > i / 5 + 0.05 ? (i >= 4 ? k.red : i >= 3 ? k.amber : k.green) : k.line, borderRadius: BorderRadius.circular(1)),
          ),
      ]),
    );
  }
}

// ==================================================================== live detection

/// "Amazing Grace - Verse 2 (1/3)", or the item's title.
String _liveText(Presenter p) {
  final item = p.liveItem.value;
  if (item == null) return '—';
  final i = p.liveSlide.value;
  final slides = p.liveSlides;
  if (item.kind == ScheduleKind.song && i >= 0 && i < slides.length) return '${item.title} - ${Song.partLabel(slides, i)}';
  return item.title;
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
              decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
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
              child: StudioChip(label: 'Broadcast live', icon: Icons.play_arrow_rounded, selected: true, live: true, onTap: () => p.sendMessage(_text.text)),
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
    final d = DockController.to;
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const LivePane(),
        // The screen buttons move to their own panel when it is shown in DOCKS.
        // The button bar has its own panel ("Screen controls"); here only while that panel is hidden.
        Obx(() {
          d.version.value;
          return AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            child: d.isShown('controls') ? const SizedBox(width: double.infinity) : const ControlBar(),
          );
        }),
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
              Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: on ? k.green : k.muted.withValues(alpha: 0.5)))
            else
              Icon(icon, size: 12, color: on ? k.green : k.muted),
            const SizedBox(width: 6),
            Text(text, style: TextStyle(color: on ? k.text : k.muted, fontSize: 11)),
          ]),
        );
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: k.edge))),
      child: Obx(() {
        p.version.value;
        final main = out.channel(OutputKind.main).status.value == OutputStatus.running;
        final stage = out.channel(OutputKind.stage).status.value == OutputStatus.running;
        final liveLabel = p.black.value
            ? 'Black'
            : p.logo.value
                ? 'Logo'
                : _liveText(p);
        return Row(children: [
          item(main ? 'Audience output on' : 'Audience output off', on: main),
          item(stage ? 'Stage display on' : 'Stage display off', on: stage),
          item(out.channel(OutputKind.ndi).status.value == OutputStatus.running ? 'NDI on' : 'NDI off', on: out.channel(OutputKind.ndi).status.value == OutputStatus.running),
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
