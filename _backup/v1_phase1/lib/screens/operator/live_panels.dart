import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/backgrounds.dart';
import '../../data/models.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/slide_view.dart';
import 'song_editor.dart';

/// Preview (what comes next) and Live (what the congregation sees), side by side.
class PreviewLivePanes extends StatelessWidget {
  const PreviewLivePanes({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: CPanel(
          title: 'Preview',
          trailing: CTag('NEXT', color: k.cyan),
          padding: const EdgeInsets.all(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Obx(() {
              p.version.value;
              final s = p.previewSlide;
              final scripture = (p.showing.value?.kind == ScheduleKind.scripture && p.showing.value?.id != p.liveItem.value?.id) ||
                  (p.showing.value?.id == p.liveItem.value?.id && p.liveItem.value?.kind == ScheduleKind.scripture);
              return GestureDetector(
                onTap: p.next,
                child: SlideView(
                  rounded: 6,
                  state: SlideView.stateFor(s, background: p.background.value, font: p.font.value, showFooter: p.showFooter.value, scripture: scripture),
                ),
              );
            }),
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: CPanel(
          title: 'Live',
          trailing: Obx(() {
            p.version.value;
            final off = p.black.value ? 'BLACK' : (p.logo.value ? 'LOGO' : (p.clearText.value ? 'CLEAR' : null));
            return CTag(off ?? 'ON AIR', color: off == null ? k.red : k.amber);
          }),
          borderColor: k.red,
          padding: const EdgeInsets.all(12),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Obx(() {
              p.version.value;
              return SlideView(rounded: 6, state: p.liveState);
            }),
          ),
        ),
      ),
    ]);
  }
}

/// The slides of the selected song or scripture. Click one to put it live.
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
      final scripture = item?.kind == ScheduleKind.scripture;

      return CPanel(
        title: item == null ? 'Slides' : item.title,
        trailing: item == null
            ? null
            : Row(mainAxisSize: MainAxisSize.min, children: [
                if (song != null) Text(song.credit, style: TextStyle(color: k.muted, fontSize: 12)),
                if (song != null && song.copyright.isNotEmpty) Text(' · ${song.copyright}', style: TextStyle(color: k.muted, fontSize: 12)),
                const SizedBox(width: 10),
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
                  child: Text(item == null ? 'Pick a song or scripture from the library or the schedule.' : 'This item has no slides.',
                      style: TextStyle(color: k.muted)),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: GridView.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 250, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 16 / 11.2),
                      itemCount: slides.length,
                      itemBuilder: (_, i) => _SlideThumb(
                        index: i,
                        slide: slides[i],
                        scripture: scripture,
                        live: isLiveItem && p.liveSlide.value == i,
                        next: isLiveItem && p.liveSlide.value + 1 == i,
                        onTap: () => p.goLiveShowing(i),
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

class _SlideThumb extends StatefulWidget {
  const _SlideThumb({required this.index, required this.slide, required this.scripture, required this.live, required this.next, required this.onTap});

  final int index;
  final SlideData slide;
  final bool scripture;
  final bool live;
  final bool next;
  final VoidCallback onTap;

  @override
  State<_SlideThumb> createState() => _SlideThumbState();
}

class _SlideThumbState extends State<_SlideThumb> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final w = widget;
    final ring = w.live ? k.red : (w.next ? k.cyan : (_hover ? k.muted : (k.apple ? Colors.transparent : k.line)));
    final gc = groupColor(k, w.slide.group);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: w.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1,
          duration: const Duration(milliseconds: 140),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(k.apple ? 10 : 8),
              border: Border.all(color: ring, width: w.live || w.next ? 3 : 1.5),
              color: k.bezel,
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: SlideView(
                  animate: false,
                  state: SlideView.stateFor(w.slide, background: p.background.value, font: p.font.value, showFooter: false, scripture: w.scripture),
                ),
              ),
              Expanded(
                child: Container(
                  color: gc,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(children: [
                    Expanded(
                      child: Text(w.slide.group,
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
    );
  }
}

/// Bottom strip: clear / logo / black, background and font, and the message to the stage display.
class ControlBar extends StatefulWidget {
  const ControlBar({super.key});

  @override
  State<ControlBar> createState() => _ControlBarState();
}

class _ControlBarState extends State<ControlBar> {
  final _message = TextEditingController();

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
        return Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          CButton(p.clearText.value ? 'Show text' : 'Clear text', icon: Icons.text_fields_rounded, color: p.clearText.value ? k.amber : k.red, onPressed: p.toggleClearText),
          CButton('Clear background', icon: Icons.format_color_reset_outlined, color: p.clearBackground.value ? k.amber : null, onPressed: p.toggleClearBackground),
          CButton('Logo', icon: Icons.church_outlined, color: p.logo.value ? k.amber : null, onPressed: p.toggleLogo),
          CButton('Black', icon: Icons.tv_off_outlined, color: p.black.value ? k.amber : null, onPressed: p.toggleBlack),
          Container(width: 1, height: 30, color: k.line),
          PopupMenuButton<int>(
            tooltip: 'Background',
            color: k.panel,
            onSelected: p.setBackground,
            itemBuilder: (_) => [
              for (var i = 0; i < SlideBackgrounds.presets.length; i++)
                PopupMenuItem(
                  value: i,
                  child: Row(children: [
                    Container(
                      width: 36,
                      height: 22,
                      decoration: BoxDecoration(gradient: SlideBackgrounds.presets[i].gradient, borderRadius: BorderRadius.circular(4)),
                    ),
                    const SizedBox(width: 10),
                    Text(SlideBackgrounds.presets[i].name, style: TextStyle(color: k.text)),
                    if (p.background.value == i) ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 16, color: k.green)],
                  ]),
                ),
            ],
            child: _MenuChip(
              label: SlideBackgrounds.at(p.background.value).name,
              leading: Container(
                width: 22,
                height: 14,
                decoration: BoxDecoration(gradient: SlideBackgrounds.at(p.background.value).gradient, borderRadius: BorderRadius.circular(3)),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Slide font',
            color: k.panel,
            onSelected: p.setFont,
            itemBuilder: (_) => [
              for (final f in AppFonts.all)
                PopupMenuItem(value: f, child: Text(f, style: AppFonts.style(f, TextStyle(color: k.text, fontSize: 15)))),
            ],
            child: _MenuChip(label: p.font.value, leading: Icon(Icons.font_download_outlined, size: 16, color: k.muted)),
          ),
          Tooltip(
            message: 'Show the song title / Bible reference under the words',
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('Credit line', style: TextStyle(color: k.muted, fontSize: 13)),
              Switch(value: p.showFooter.value, onChanged: p.setShowFooter),
            ]),
          ),
          Container(width: 1, height: 30, color: k.line),
          SizedBox(
            width: 300,
            child: TextField(
              controller: _message,
              style: TextStyle(color: k.text),
              onSubmitted: (v) => p.sendStageMessage(v),
              decoration: InputDecoration(
                isDense: true,
                hintText: p.stageMessage.value.isEmpty ? 'Message to the stage display…' : 'On stage: ${p.stageMessage.value}',
                prefixIcon: const Icon(Icons.campaign_outlined, size: 18),
              ),
            ),
          ),
          CButton('Send', color: k.cyan, onPressed: () => p.sendStageMessage(_message.text)),
          if (p.stageMessage.value.isNotEmpty)
            CButton('Clear message', onPressed: () {
              _message.clear();
              p.sendStageMessage('');
            }),
        ]);
      }),
    );
  }
}

class _MenuChip extends StatelessWidget {
  const _MenuChip({required this.label, required this.leading});

  final String label;
  final Widget leading;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(k.apple ? 10 : 8), border: Border.all(color: k.apple ? Colors.transparent : k.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        leading,
        const SizedBox(width: 8),
        Text(label, style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w500)),
        Icon(Icons.arrow_drop_down_rounded, color: k.muted),
      ]),
    );
  }
}
