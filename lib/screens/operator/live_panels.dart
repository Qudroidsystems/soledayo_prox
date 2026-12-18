import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/models.dart';
import '../../services/media_store.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/camera_feed.dart';
import '../../widgets/motion_background.dart';
import '../../widgets/arrival_frame.dart';
import '../../widgets/slide_view.dart';
import 'song_editor.dart';
import 'mark_words_dialog.dart';
import 'read_aloud_dialog.dart';
import 'social_button.dart';
import '../../services/emphasis.dart';
import '../../services/read_aloud.dart';
import 'message_dialog.dart';
import 'name_tag_dialog.dart';
import 'template_gallery.dart';
import 'theme_editor.dart';
import 'timer_dialog.dart';
import '../../widgets/countdown_text.dart';

/// Preview (what comes next) and Live (what the congregation sees), side by side.
class PreviewLivePanes extends StatelessWidget {
  const PreviewLivePanes({super.key});

  @override
  Widget build(BuildContext context) {
    return const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: PreviewPane()),
      SizedBox(width: 12),
      Expanded(child: LivePane()),
    ]);
  }
}

/// The next slide (click it to go on).
class PreviewPane extends StatelessWidget {
  const PreviewPane({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return CPanel(
          title: 'Preview',
          trailing: CTag('NEXT', color: k.cyan),
          padding: const EdgeInsets.all(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Obx(() {
              p.version.value;
              final pv = p.previewState;
              return GestureDetector(
                onTap: p.next,
                child: ArrivalFrame(
                  signature: '${pv.text}|${pv.media}|${pv.footer}|${pv.logo}|${pv.black}|${pv.theme.length}',
                  color: k.cyan,
                  child: SlideView(rounded: 6, thumbnail: true, state: pv),
                ),
              );
            }),
          ),
        );
  }
}

/// What is on the screens now.
class LivePane extends StatelessWidget {
  const LivePane({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return CPanel(
          title: 'Live',
          trailing: Obx(() {
            p.version.value;
            final off = p.black.value ? 'BLACK' : (p.logo.value ? 'LOGO' : (p.clearText.value ? 'CLEAR' : null));
            final tag = CTag(off ?? 'ON AIR', color: off == null ? k.red : k.amber);
            if (p.liveBy.value.isEmpty) return tag;
            return Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text('from ${p.liveBy.value}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11))),
              const SizedBox(width: 8),
              tag,
            ]);
          }),
          borderColor: k.red,
          padding: const EdgeInsets.all(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Obx(() {
              p.version.value;
              // Videos play here silently; the sound comes from the main output.
              final live = p.liveState;
              return Stack(fit: StackFit.expand, children: [
                ArrivalFrame(
                  signature: '${live.text}|${live.media}|${live.footer}|${live.logo}|${live.black}|${live.clearText}',
                  color: k.red,
                  child: SlideView(rounded: 6, playVideo: true, forceMute: true, state: live, onVideoDuration: p.reportVideoDuration),
                ),
                if (p.liveIsVideo) const Positioned(left: 8, right: 8, bottom: 6, child: _VideoBar(compact: true)),
              ]);
            }),
          ),
        );
  }
}

/// The slides of the selected song, scripture, picture, video or presentation. Click one to put it live.
class SlideGrid extends StatelessWidget {
  const SlideGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Obx(() {
      p.version.value;
      final item = p.showing.value;
      final slides = p.slidesOf(item);
      final isLiveItem = item != null && item.id == p.liveItem.value?.id;
      final song = item?.kind == ScheduleKind.song ? p.songById(item?.songId) : null;
      final inSchedule = p.showingIndex.value >= 0;
      final theme = p.themeFor(item);
      final textItem = item != null && (item.kind == ScheduleKind.song || item.kind == ScheduleKind.scripture);

      return CPanel(
        title: item == null ? 'Slides' : item.title,
        trailing: item == null
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: [
                if (song != null)
                  Flexible(
                    child: Text([song.credit, song.copyright].where((x) => x.isNotEmpty).join(' · '),
                        overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
                  ),
                const SizedBox(width: 10),
                if (textItem) _ThemePicker(item: item),
                if (textItem) const SizedBox(width: 6),
                if (!inSchedule)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: CButton('Add to schedule', icon: Icons.playlist_add_rounded, color: k.green, height: 30, onPressed: () => p.addToSchedule(item)),
                  ),
                if (song != null) CButton('Edit song', icon: Icons.edit_outlined, height: 30, onPressed: () => SongEditor.open(context, song: song)),
              ]),
        child: Expanded(
          child: slides.isEmpty
              ? Center(
                  child: Text(item == null ? 'Pick a song, scripture, picture or presentation from the library or the schedule.' : 'This item has no slides.',
                      style: TextStyle(color: k.muted)),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (c, a) => Motion.slide('slide', c, a),
                      layoutBuilder: Motion.stack,
                      child: GridView.builder(
                        key: ValueKey('grid-${item?.id}-${theme.id}'),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 250, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 16 / 11.2),
                        itemCount: slides.length,
                        itemBuilder: (_, i) => Appear(
                          delayMs: (i < 12 ? i : 12) * 18,
                          offset: 8,
                          child: _SlideThumb(
                            index: i,
                            slide: slides[i],
                            label: item?.kind == ScheduleKind.song ? Song.partLabel(slides, i) : slides[i].group,
                            state: LiveStateFor.slide(slides[i], theme, item?.kind ?? ScheduleKind.song),
                            live: isLiveItem && p.liveSlide.value == i,
                            next: isLiveItem && p.liveSlide.value + 1 == i,
                            onTap: () => p.goLiveShowing(i),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('Click a slide to put it live · → or space: next · ←: back · Esc: clear text · B: black · L: logo',
                      textAlign: TextAlign.center, style: AppFonts.label(k.muted, size: 10)),
                ]),
        ),
      );
    });
  }
}

/// "Theme: Classic ▾" for the item in the slide grid.
class _ThemePicker extends StatelessWidget {
  const _ThemePicker({required this.item});

  final ScheduleItem item;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final current = p.themeFor(item);
    return PopupMenuButton<int>(
      tooltip: 'Theme for this item',
      color: k.panel,
      onSelected: (id) {
        if (id == -1) {
          p.setShowingTheme(null);
        } else if (id == -2) {
          ThemeEditor.open(context);
        } else if (id == -3) {
          TemplateGallery.open(context);
        } else {
          p.setShowingTheme(id);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: -1,
          child: Text('Default (${p.themeById(item.kind == ScheduleKind.scripture ? p.scriptureThemeId.value : p.songThemeId.value).name})',
              style: TextStyle(color: k.text, fontWeight: item.themeId == null ? FontWeight.w700 : FontWeight.w400)),
        ),
        const PopupMenuDivider(),
        for (final t in p.themes)
          PopupMenuItem(
            value: t.id ?? 0,
            child: Row(children: [
              Expanded(child: Text(t.name, style: TextStyle(color: k.text))),
              if (item.themeId == t.id) Icon(Icons.check_rounded, size: 16, color: k.green),
            ]),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(value: -3, child: Text('Template gallery…', style: TextStyle(color: k.cyan))),
        PopupMenuItem(value: -2, child: Text('Edit themes…', style: TextStyle(color: k.cyan))),
      ],
      child: _MenuChip(label: current.name, leading: Icon(Icons.style_outlined, size: 16, color: k.muted), height: 30),
    );
  }
}

class _SlideThumb extends StatefulWidget {
  const _SlideThumb({required this.index, required this.slide, required this.state, required this.live, required this.next, required this.onTap, this.label});

  final String? label;
  final int index;
  final SlideData slide;
  final LiveState state;
  final bool live;
  final bool next;
  final VoidCallback onTap;

  @override
  State<_SlideThumb> createState() => _SlideThumbState();
}

class _SlideThumbState extends State<_SlideThumb> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final w = widget;
    final ring = w.live ? k.red : (w.next ? k.cyan : (_hover ? k.muted : (k.apple ? Colors.transparent : k.edge)));
    final gc = w.slide.hasMedia ? (w.slide.isVideo ? k.amber : k.muted) : groupColor(k, w.slide.group);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _down = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: GestureDetector(
        onTap: w.onTap,
        child: AnimatedScale(
          scale: _down ? 0.95 : (_hover ? 1.02 : 1),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(k.apple ? 10 : 8),
              border: Border.all(color: ring, width: w.live || w.next ? 3 : 1.5),
              color: k.chip,
              boxShadow: w.live ? [BoxShadow(color: k.red.withValues(alpha: 0.45), blurRadius: 14)] : const [],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AspectRatio(aspectRatio: 16 / 9, child: SlideView(animate: false, thumbnail: true, state: w.state)),
              Expanded(
                child: Container(
                  color: gc,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(children: [
                    if (w.slide.isVideo) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.movie_outlined, size: 14, color: Color(0xFF0A0E13))),
                    Expanded(
                      child: Text(w.label ?? w.slide.group,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF0A0E13), fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                    if (w.live) const Text('LIVE  ', style: TextStyle(color: Color(0xFF0A0E13), fontSize: 11, fontWeight: FontWeight.w800)),
                    Text('${w.index + 1}', style: AppFonts.readout(const Color(0xFF0A0E13), size: 11)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      ),
      ),
    );
  }
}

/// Bottom strip: clear / logo / black, the background layer, video controls, themes, and the stage message.
class ControlBar extends StatefulWidget {
  const ControlBar({super.key, this.screenButtons = true});

  /// Clear text, clear background, logo and black. Left out when they have their own panel.
  final bool screenButtons;

  @override
  State<ControlBar> createState() => _ControlBarState();
}

class _ControlBarState extends State<ControlBar> {
  final _message = TextEditingController();
  List<CameraSource> _cams = const [];

  @override
  void initState() {
    super.initState();
    CameraHub.list().then((c) {
      if (mounted) setState(() => _cams = c);
    });
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return CPanel(
      padding: const EdgeInsets.all(10),
      child: Obx(() {
        p.version.value;
        final bg = p.bgMedia.value;
        final bgName = bg.isEmpty
            ? 'Theme background'
            : bg.startsWith('motion:')
                ? MotionBackgrounds.nameOf(bg)
                : bg.startsWith('camera:')
                    ? 'Live camera${_cams.where((c) => 'camera:${c.id}' == bg).map((c) => ' · ${c.name}').join()}'
                    : _shortName(bg);
        final sizing = ScreenButtons.size.value;
        final small = sizing != 'full';
        return ControlSize(size: sizing, child: Wrap(spacing: small ? 6 : 8, runSpacing: small ? 6 : 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (widget.screenButtons) ...[
            ...ScreenButtons.buttons(context, ScreenButtons.size.value),
            Container(width: 1, height: 30, color: k.edge),
          ],

          // ---- background layer
          PopupMenuButton<String>(
            tooltip: 'Background behind the words',
            color: k.panel,
            onSelected: (file) {
              if (file.isEmpty) {
                p.setBackgroundMedia(null);
              } else if (file.startsWith('motion:')) {
                p.setBackgroundMotion(MotionBackgrounds.indexOf(file) ?? 0);
              } else if (file.startsWith('camera:')) {
                p.setBackgroundCamera(file.substring(7));
              } else {
                for (final m in p.media) {
                  if (m.file == file) p.setBackgroundMedia(m);
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: '', child: Text('Theme background', style: TextStyle(color: k.text, fontWeight: p.bgMedia.value.isEmpty ? FontWeight.w700 : FontWeight.w400))),
              if (CameraHub.supported) ...[
                const PopupMenuDivider(),
                for (final c in _cams.isEmpty ? const [CameraSource('', 'Default camera')] : _cams)
                  PopupMenuItem(
                    value: 'camera:${c.id}',
                    child: Row(children: [
                      Icon(Icons.videocam_outlined, size: 18, color: k.red),
                      const SizedBox(width: 8),
                      Flexible(child: Text('Live camera · ${c.name}', overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
                      if (p.bgMedia.value == 'camera:${c.id}') ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 16, color: k.green)],
                    ]),
                  ),
              ],
              const PopupMenuDivider(),
              for (var i = 0; i < MotionBackgrounds.names.length; i++)
                PopupMenuItem(
                  value: 'motion:$i',
                  child: Row(children: [
                    SizedBox(width: 40, height: 22, child: ClipRRect(borderRadius: BorderRadius.circular(3), child: MotionBackground(index: i, still: true))),
                    const SizedBox(width: 8),
                    Flexible(child: Text(MotionBackgrounds.names[i], overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
                    if (p.bgMedia.value == 'motion:$i') ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 16, color: k.green)],
                  ]),
                ),
              if (p.media.isNotEmpty) const PopupMenuDivider(),
              for (final m in p.media)
                PopupMenuItem(
                  value: m.file,
                  child: Row(children: [
                    Icon(m.isVideo ? Icons.movie_outlined : Icons.image_outlined, size: 18, color: m.isVideo ? k.amber : k.cyan),
                    const SizedBox(width: 8),
                    Flexible(child: Text(m.title, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
                    if (p.bgMedia.value == m.file) ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 16, color: k.green)],
                  ]),
                ),
              if (p.media.isEmpty) PopupMenuItem(enabled: false, value: '_', child: Text('Add pictures or videos in Library › Media', style: TextStyle(color: k.muted))),
            ],
            child: _MenuChip(
              label: bgName,
              leading: Icon(p.bgMediaType.value == 'video' ? Icons.movie_outlined : Icons.wallpaper_rounded, size: 16, color: k.muted),
            ),
          ),
          CButton(Emphasis.to.marks.isEmpty ? 'Bold / underline' : 'Bold / underline (${Emphasis.to.marks.length})',
              icon: Icons.format_bold_rounded,
              color: Emphasis.to.marks.isEmpty ? null : k.brand,
              tooltip: 'Make words on the screens bold or underlined',
              onPressed: () => MarkWordsDialog.open(context)),
          CButton(ReadAloud.to.speaking.value ? 'Reading…' : 'Read aloud',
              icon: ReadAloud.to.speaking.value ? Icons.graphic_eq_rounded : Icons.record_voice_over_outlined,
              color: ReadAloud.to.speaking.value || ReadAloud.to.autoRead.value ? k.accent : null,
              tooltip: 'The computer reads the passage on the screens, in the voice you choose',
              onPressed: () => ReadAloudDialog.open(context)),
          const ReadAloudQuick(),
          const SocialButton(),
          CButton('Themes', icon: Icons.style_outlined, onPressed: () => ThemeEditor.open(context)),
          CButton('Templates', icon: Icons.auto_awesome_mosaic_outlined, color: k.cyan, onPressed: () => TemplateGallery.open(context)),
          CButton(p.nameTag.value.isEmpty ? 'Name tag' : 'Name tag (on)',
              icon: Icons.badge_outlined, color: p.nameTag.value.isEmpty ? null : k.amber, onPressed: () => NameTagDialog.open(context)),
          _TimerChip(state: p.liveState),
          _TransitionChip(kind: p.transition.value, ms: p.transitionMs.value),

          // ---- video transport (only while a video is live)
          if (p.liveIsVideo) ...[
            Container(width: 1, height: 30, color: k.edge),
            const _VideoTransport(),
          ],
          Container(width: 1, height: 30, color: k.edge),
          // ---- messages: to the main screen (ticker, banner, alert), the stage display, or both
          PopupMenuButton<String>(
            tooltip: 'Where the message goes',
            color: k.panel,
            onSelected: (v) => p.setMessageLook(target: v),
            itemBuilder: (_) => [
              for (final (v, label, icon) in const [
                ('screen', 'Main screen (congregation)', Icons.tv_rounded),
                ('stage', 'Stage display (pulpit and band)', Icons.speaker_notes_outlined),
                ('both', 'Both', Icons.call_split_rounded),
              ])
                CheckedPopupMenuItem(
                  value: v,
                  checked: p.messageTarget.value == v,
                  child: Row(children: [
                    Icon(icon, size: 18, color: k.muted),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: k.text),
                      ),
                    ),
                  ]),
                ),
            ],
            child: _MenuChip(
              label: switch (p.messageTarget.value) { 'stage' => 'To stage', 'both' => 'To both', _ => 'To screen' },
              leading: Icon(p.messageTarget.value == 'stage' ? Icons.speaker_notes_outlined : Icons.tv_rounded, size: 16, color: k.muted),
            ),
          ),
          SizedBox(
            width: small ? 200 : 260,
            child: TextField(
              controller: _message,
              style: TextStyle(color: k.text, fontSize: small ? 12 : null),
              onSubmitted: (v) {
                p.sendMessage(v);
                _message.clear();
              },
              decoration: InputDecoration(
                isDense: true,
                hintText: p.screenMessage.value.isNotEmpty
                    ? 'On screen: ${p.screenMessage.value}'
                    : (p.stageMessage.value.isNotEmpty ? 'On stage: ${p.stageMessage.value}' : (p.messageTarget.value == 'stage' ? 'Message to the stage display…' : 'Message on the screen…')),
                prefixIcon: Icon(Icons.campaign_outlined, size: small ? 15 : 18),
                hintStyle: small ? TextStyle(fontSize: 12, color: k.muted) : null,
                contentPadding: small ? const EdgeInsets.symmetric(horizontal: 8, vertical: 8) : null,
                prefixIconConstraints: small ? const BoxConstraints(minWidth: 30, minHeight: 30) : null,
              ),
            ),
          ),
          CButton('Send', color: k.cyan, onPressed: () {
            p.sendMessage(_message.text);
            _message.clear();
          }),
          IconButton(
            tooltip: 'How screen messages look: ticker, banner or alert, colour, speed',
            icon: Icon(Icons.tune_rounded, color: k.muted, size: 20),
            onPressed: () => MessageDialog.open(context),
          ),
          if (p.screenMessage.value.isNotEmpty || p.stageMessage.value.isNotEmpty)
            CButton('Clear message', color: k.amber, onPressed: () {
              _message.clear();
              p.clearScreenMessage();
              if (p.stageMessage.value.isNotEmpty) p.sendStageMessage('');
            }),
        ]));
      }),
    );
  }

  static String _shortName(String rel) {
    final n = rel.split('/').last.replaceFirst(RegExp(r'^\d{10,}_'), '');
    final dot = n.lastIndexOf('.');
    return dot > 0 ? n.substring(0, dot) : n;
  }
}

class _MenuChip extends StatelessWidget {
  const _MenuChip({required this.label, required this.leading, this.height = 44});

  final String label;
  final Widget leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final sizing = ControlSize.of(context);
    final small = sizing != 'full';
    if (sizing == 'icons') {
      return Tooltip(
        message: label,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(k.apple ? 9 : 7), border: Border.all(color: k.apple ? Colors.transparent : k.edge)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [leading, Icon(Icons.arrow_drop_down_rounded, size: 16, color: k.muted)]),
        ),
      );
    }
    return Container(
      height: small ? 30 : height,
      constraints: BoxConstraints(maxWidth: small ? 190 : 240),
      padding: EdgeInsets.symmetric(horizontal: small ? 9 : 12),
      decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(k.apple ? 10 : 8), border: Border.all(color: k.apple ? Colors.transparent : k.edge)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        leading,
        SizedBox(width: small ? 6 : 8),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: small ? 12 : 13, fontWeight: FontWeight.w500))),
        Icon(Icons.arrow_drop_down_rounded, color: k.muted),
      ]),
    );
  }
}

/// Used by the media library tiles too.
String mediaPath(String rel) => MediaStore.pathOf(rel);

/// The timer in the bottom bar (ticking), opens the timer settings.
class _TimerChip extends StatelessWidget {
  const _TimerChip({required this.state});

  final LiveState state;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Tooltip(
      message: state.hasTimer ? '${state.timerLabel}${state.timerSource == 'x' ? ' (SOLEDAYO X)' : ''}' : 'Countdown, or the SOLEDAYO X timer',
      child: InkWell(
        borderRadius: BorderRadius.circular(k.apple ? 10 : 8),
        onTap: () => TimerDialog.open(context),
        child: Container(
          height: ControlSize.of(context) == 'full' ? 44 : 30,
          padding: EdgeInsets.symmetric(horizontal: ControlSize.of(context) == 'full' ? 12 : 9),
          decoration: BoxDecoration(
            color: k.chip,
            borderRadius: BorderRadius.circular(k.apple ? 10 : 8),
            border: Border.all(color: state.hasTimer ? k.amber : (k.apple ? Colors.transparent : k.edge)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.timer_outlined, size: 18, color: state.hasTimer ? k.amber : k.muted),
            const SizedBox(width: 8),
            state.hasTimer
                ? CountdownText(state: state, normal: k.text, style: AppFonts.readout(k.text, size: 16))
                : (ControlSize.of(context) == 'icons' ? const SizedBox.shrink() : Text('Timer', style: TextStyle(color: k.text, fontSize: ControlSize.of(context) == 'full' ? 13 : 12, fontWeight: FontWeight.w500))),
            if (state.timerOnMain) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.connected_tv_rounded, size: 14, color: k.amber)),
          ]),
        ),
      ),
    );
  }
}

/// How slides change on the screens: Cut / Fade / Slide up / Zoom, Fast / Normal / Slow.
class _TransitionChip extends StatelessWidget {
  const _TransitionChip({required this.kind, required this.ms});

  final String kind;
  final int ms;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final speed = Motion.speeds[ms] ?? '${ms}ms';
    return PopupMenuButton<String>(
      tooltip: 'Transition between slides',
      color: k.panel,
      onSelected: (v) {
        if (v.startsWith('k:')) p.setTransition(kind: v.substring(2));
        if (v.startsWith('d:')) p.setTransition(ms: int.parse(v.substring(2)));
      },
      itemBuilder: (_) => [
        for (final e in Motion.transitions.entries)
          PopupMenuItem(
            value: 'k:${e.key}',
            child: Row(children: [
              Expanded(child: Text(e.value, style: TextStyle(color: k.text, fontWeight: e.key == kind ? FontWeight.w700 : FontWeight.w400))),
              if (e.key == kind) Icon(Icons.check_rounded, size: 16, color: k.green),
            ]),
          ),
        const PopupMenuDivider(),
        for (final e in Motion.speeds.entries)
          PopupMenuItem(
            value: 'd:${e.key}',
            enabled: kind != 'cut',
            child: Row(children: [
              Expanded(child: Text('${e.value} (${(e.key / 1000).toStringAsFixed(1)} s)', style: TextStyle(color: k.text, fontWeight: e.key == ms ? FontWeight.w700 : FontWeight.w400))),
              if (e.key == ms && kind != 'cut') Icon(Icons.check_rounded, size: 16, color: k.green),
            ]),
          ),
      ],
      child: _MenuChip(
        label: kind == 'cut' ? 'Cut' : '${Motion.transitions[kind] ?? 'Fade'} · $speed',
        leading: Icon(Icons.animation_rounded, size: 16, color: k.muted),
      ),
    );
  }
}

/// Video controls while a video is live: play / pause, restart, progress with time left (drag to seek),
/// loop, volume, fade out, and what happens at the end.
class _VideoTransport extends StatelessWidget {
  const _VideoTransport();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    const ends = {'hold': 'Hold last picture', 'next': 'Go to next item', 'black': 'Black screen', 'logo': 'Show logo'};
    return Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      CButton('', icon: p.videoPlaying.value ? Icons.pause_rounded : Icons.play_arrow_rounded, color: k.green, tooltip: p.videoPlaying.value ? 'Pause' : 'Play', onPressed: p.toggleVideoPlay),
      CButton('', icon: Icons.replay_rounded, tooltip: 'Restart', onPressed: p.restartVideo),
      const SizedBox(width: 260, child: _VideoBar()),
      CButton('', icon: Icons.repeat_rounded, color: p.videoLoop.value ? k.amber : null, tooltip: p.videoLoop.value ? 'Looping' : 'Loop', onPressed: p.toggleVideoLoop),
      // volume
      PopupMenuButton<int>(
        tooltip: 'Volume ${p.videoVolume.value}%',
        color: k.panel,
        itemBuilder: (_) => [
          PopupMenuItem<int>(
            enabled: false,
            child: SizedBox(
              width: 220,
              child: Obx(() => Row(children: [
                    Icon(p.videoVolume.value == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 18, color: k.text),
                    Expanded(child: Slider(value: p.videoVolume.value.toDouble(), max: 100, divisions: 20, onChanged: (v) => p.setVideoVolume(v.round()))),
                    SizedBox(width: 38, child: Text('${p.videoVolume.value}%', style: AppFonts.readout(k.text, size: 12))),
                  ])),
            ),
          ),
        ],
        child: _MenuChip(
          label: '${p.videoVolume.value}%',
          leading: Icon(p.videoVolume.value == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 16, color: k.muted),
        ),
      ),
      CButton('Fade out', icon: Icons.blur_on_rounded, tooltip: 'Fade the sound and picture out, then stop', onPressed: () => p.fadeOutVideo()),
      PopupMenuButton<String>(
        tooltip: 'When the video ends',
        color: k.panel,
        onSelected: p.setVideoEndAction,
        itemBuilder: (_) => [
          for (final e in ends.entries)
            PopupMenuItem(
              value: e.key,
              child: Row(children: [
                Expanded(child: Text(e.value, style: TextStyle(color: k.text))),
                if (p.videoEndAction.value == e.key) Icon(Icons.check_rounded, size: 16, color: k.green),
              ]),
            ),
        ],
        child: _MenuChip(label: 'End: ${ends[p.videoEndAction.value] ?? 'Hold'}', leading: Icon(Icons.last_page_rounded, size: 16, color: k.muted)),
      ),
    ]);
  }
}

/// Progress of the live video with elapsed and remaining time; drag to jump. Ticks by itself.
class _VideoBar extends StatefulWidget {
  const _VideoBar({this.compact = false});

  /// The thin version drawn over the Live pane.
  final bool compact;

  @override
  State<_VideoBar> createState() => _VideoBarState();
}

class _VideoBarState extends State<_VideoBar> {
  Timer? _tick;
  double? _drag; // while the operator drags, in ms

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && _drag == null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static String _t(int ms) => formatCountdown(ms).replaceFirst('-', '');

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final len = p.liveVideoLengthMs;
    final pos = _drag?.round() ?? p.videoPositionMs;
    final left = len > 0 ? len - pos : 0;
    final fraction = len > 0 ? (pos / len).clamp(0.0, 1.0) : 0.0;
    final warn = len > 0 && left <= 10000;

    if (widget.compact) {
      return IgnorePointer(
        child: Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: len > 0 ? fraction : null, minHeight: 4, backgroundColor: Colors.white24, color: warn ? k.red : Colors.white),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(4)),
            child: Text(len > 0 ? '-${_t(left)}' : '…', style: AppFonts.readout(warn ? k.red : Colors.white, size: 11)),
          ),
        ]),
      );
    }
    return Row(children: [
      SizedBox(width: 44, child: Text(_t(pos), style: AppFonts.readout(k.muted, size: 12))),
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(trackHeight: 3, overlayShape: SliderComponentShape.noOverlay, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
          child: Slider(
            value: len > 0 ? pos.clamp(0, len).toDouble() : 0,
            max: len > 0 ? len.toDouble() : 1,
            activeColor: warn ? k.red : k.green,
            onChanged: len > 0 ? (v) => setState(() => _drag = v) : null,
            onChangeEnd: (v) {
              p.seekVideo(v.round());
              setState(() => _drag = null);
            },
          ),
        ),
      ),
      SizedBox(width: 50, child: Text(len > 0 ? '-${_t(left)}' : '…', textAlign: TextAlign.right, style: AppFonts.readout(warn ? k.red : k.text, size: 12))),
    ]);
  }
}

/// Clear text, clear background, logo and black: in the Output panel, or docked as their own
/// "Screen controls" panel (DOCKS menu), in three sizes: full buttons, compact chips or icons only.
class ScreenButtons extends StatelessWidget {
  const ScreenButtons({super.key});

  static final _box = GetStorage();

  /// 'full' | 'compact' | 'icons'.
  static final RxString size = (_box.read<String>('screen_buttons_size') ?? 'compact').obs;

  static void setSize(String v) {
    size.value = v;
    _box.write('screen_buttons_size', v);
  }

  static List<Widget> buttons(BuildContext context, String size) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final items = <(String, IconData, bool, Color?, VoidCallback, String)>[
      (p.clearText.value ? 'Show text' : 'Clear text', Icons.text_fields_rounded, p.clearText.value, p.clearText.value ? k.amber : k.red, p.toggleClearText, 'Hide or show the words on the screens'),
      ('Clear background', Icons.format_color_reset_outlined, p.clearBackground.value, p.clearBackground.value ? k.amber : null, p.toggleClearBackground, 'Hide or show the background'),
      ('Logo', Icons.church_outlined, p.logo.value, p.logo.value ? k.amber : null, p.toggleLogo, 'Show the church logo (L)'),
      ('Black', Icons.tv_off_outlined, p.black.value, p.black.value ? k.amber : null, p.toggleBlack, 'Blank the screens (B)'),
    ];
    return [
      for (final (label, icon, on, color, tap, tip) in items)
        CButton(label, icon: icon, color: color, filled: on && size != 'full', onPressed: tap, tooltip: tip),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Obx(() {
      p.version.value;
      final s = size.value;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Size', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11.5, fontWeight: FontWeight.w600))),
            for (final (v, icon, tip) in const [
              ('full', Icons.view_agenda_outlined, 'Full buttons'),
              ('compact', Icons.view_list_rounded, 'Compact'),
              ('icons', Icons.apps_rounded, 'Icons only'),
            ])
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: SoftChip(icon: icon, selected: s == v, onTap: () => setSize(v), tooltip: tip, height: 24, iconSize: 14),
              ),
          ]),
          const SizedBox(height: 8),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topLeft,
            child: const ControlBar(),
          ),
        ]),
      );
    });
  }
}
