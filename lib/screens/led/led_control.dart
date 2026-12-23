import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/led.dart';
import '../../services/output_service.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/led_canvas.dart';
import 'led_common.dart';
import 'led_wall_screen.dart';
import 'zone_editor.dart';

/// The operator's LED wall screen: pick a layout into Preview, Take it live, and work each zone
/// on its own (the lyrics change while the video next to it keeps playing).
class LedControl extends StatelessWidget {
  const LedControl({super.key, required this.onOpenOutputs});

  final VoidCallback onOpenOutputs;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final led = LedWall.to;
    return Obx(() {
      // Anything that changes what this page shows.
      led.version.value;
      led.outputs.length;
      led.selectedOutput.value;
      led.selectedZone.value;
      led.preview.length;
      led.emergency.value;
      Presenter.to.media.length;
      final o = led.currentOutput;
      if (o == null) {
        return Center(
          child: CPanel(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.view_quilt_outlined, size: 48, color: k.muted),
              const SizedBox(height: 10),
              Text('No LED output yet', style: TextStyle(color: k.text, fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('Add the LED wall (or another screen) and set its canvas size to match the LED processor.', style: TextStyle(color: k.muted)),
              const SizedBox(height: 14),
              CButton('Set up an output', icon: Icons.add_rounded, color: k.cyan, filled: true, onPressed: () {
                led.addOutput();
                onOpenOutputs();
              }),
            ]),
          ),
        );
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 280, child: _Side(output: o)),
        const SizedBox(width: 12),
        Expanded(child: _Centre(output: o)),
      ]);
    });
  }
}

/// Output picker, layouts, and the zones of what is live.
class _Side extends StatelessWidget {
  const _Side({required this.output});

  final LedOutput output;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final led = LedWall.to;
    final live = led.liveOf(output);
    final cued = led.preview[output.id];
    return CPanel(
      padding: const EdgeInsets.all(12),
      child: ListView(children: [
        if (led.outputs.length > 1) ...[
          const SectionTitle('Output'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final x in led.outputs)
              ChoiceChip(label: Text(x.name), selected: x.id == output.id, onSelected: (_) {
                led.selectedOutput.value = x.id;
                led.selectedZone.value = null;
              }),
          ]),
        ],
        SectionTitle('Layouts · ${canvasLabel(output.width, output.height)}'),
        for (final l in led.layouts)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: l.id == (cued ?? output.layoutId) && cued != null ? k.cyan.withValues(alpha: 0.12) : k.bezel,
              borderRadius: BorderRadius.circular(9),
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => led.cue(output.id, l.id),
                onDoubleTap: () => led.goLive(output, l.id),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: l.id == cued ? k.cyan : (l.id == output.layoutId ? k.red : k.line)),
                  ),
                  child: Row(children: [
                    LayoutThumb(layout: l, width: 56),
                    const SizedBox(width: 10),
                    Expanded(child: Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 13))),
                    if (l.id == output.layoutId) CTag('LIVE', color: k.red),
                    if (l.id == cued && l.id != output.layoutId) CTag('NEXT', color: k.cyan),
                  ]),
                ),
              ),
            ),
          ),
        Text('Click to line up in Preview · double-click to put live at once.', style: TextStyle(color: k.muted, fontSize: 11)),
        if (live != null) ...[
          const SectionTitle('Zones on the wall now'),
          for (final z in live.zones.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: k.bezel,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => led.selectedZone.value = z.id,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: led.selectedZone.value == z.id ? z.kind.color : k.line),
                    ),
                    child: Row(children: [
                      Dot(z.kind.color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(z.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w600)),
                          Text(z.hidden ? 'Cleared' : _summary(z), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ],
      ]),
    );
  }

  static String _summary(LedZone z) => switch (z.kind) {
        ZoneKind.live => 'Follows the live slide',
        ZoneKind.media => z.items.isEmpty ? 'Nothing chosen' : z.items.first.title,
        ZoneKind.playlist => '${z.items.length} items · ${z.seconds} s each',
        ZoneKind.announcements => '${z.items.length} announcements · ${z.seconds} s each',
        ZoneKind.scripture => z.reference.isEmpty ? 'No verse chosen' : z.reference,
        ZoneKind.clock => z.clock24 ? '24-hour' : '12-hour',
        ZoneKind.countdown => 'SoleXpro countdown',
        ZoneKind.ticker => z.text,
        ZoneKind.camera => z.cameraName.isEmpty ? 'Default camera' : z.cameraName,
      };
}

/// Preview and live copies of the output, the Take button, and the selected zone's controls.
class _Centre extends StatelessWidget {
  const _Centre({required this.output});

  final LedOutput output;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final led = LedWall.to;
    final p = Presenter.to;
    final live = led.liveOf(output);
    final next = led.previewOf(output);
    final waiting = led.preview[output.id] != null && led.preview[output.id] != output.layoutId;
    final ratio = output.width / output.height;

    Widget screen(LedLayout? l, {required bool isLive}) => LayoutBuilder(builder: (_, box) {
          // As wide as the space, as tall as the canvas shape allows (never more than 34% of the height).
          var w = box.maxWidth;
          var h = w / ratio;
          final maxH = MediaQuery.sizeOf(context).height * 0.30;
          if (h > maxH) {
            h = maxH;
            w = h * ratio;
          }
          return Center(
            child: Container(
              width: w,
              height: h,
              decoration: BoxDecoration(border: Border.all(color: isLive ? k.red : k.cyan, width: 2), borderRadius: BorderRadius.circular(6)),
              clipBehavior: Clip.antiAlias,
              child: Obx(() {
                p.version.value;
                return LedCanvas(
                  layout: l,
                  canvas: output.size,
                  live: p.liveState,
                  zoneStart: Map<String, int>.from(led.zoneStart),
                  themes: {for (final t in p.themes) if (t.id != null) t.id!: t.toJson()},
                  emergency: isLive && led.emergency.value.covers(output.id) ? led.emergency.value : null,
                  thumbnail: true,
                  selectedZone: isLive ? led.selectedZone.value : null,
                  onZoneTap: isLive ? (id) => led.selectedZone.value = id : null,
                  testPattern: isLive && output.testPattern,
                  cabinet: Size(output.cabinetW.toDouble(), output.cabinetH.toDouble()),
                );
              }),
            ),
          );
        });

    final zone = live?.zone(led.selectedZone.value);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text('PREVIEW', style: AppFonts.label(k.cyan, size: 12)),
        const SizedBox(width: 10),
        Expanded(child: Text(next?.name ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12))),
        CButton('Take ▸ Live', color: k.amber, filled: waiting, height: 34, onPressed: waiting ? () => led.take(output) : null),
      ]),
      const SizedBox(height: 6),
      screen(next, isLive: false),
      const SizedBox(height: 12),
      Row(children: [
        Text('● LIVE ON ${output.name.toUpperCase()}', style: AppFonts.label(k.red, size: 12)),
        const SizedBox(width: 10),
        Expanded(child: Text(live?.name ?? 'Nothing live', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12))),
        _WindowState(output: output),
      ]),
      const SizedBox(height: 6),
      screen(live, isLive: true),
      const SizedBox(height: 12),
      Expanded(
        child: live == null
            ? Center(child: Text('Line up a layout and press Take.', style: TextStyle(color: k.muted)))
            : zone == null
                ? Center(child: Text('Click a zone on the live screen to work on it.', style: TextStyle(color: k.muted)))
                : ZoneControls(layout: live, zone: zone),
      ),
    ]);
  }
}

/// "Window open on DELL U2720Q" / "Open window".
class _WindowState extends StatelessWidget {
  const _WindowState({required this.output});

  final LedOutput output;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final ch = OutputService.to.ledChannel(output.id);
    return Obx(() {
      final s = ch.status.value;
      final on = s == OutputStatus.running || s == OutputStatus.starting;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Annunciator(
          switch (s) {
            OutputStatus.running => 'Window open',
            OutputStatus.starting => 'Opening…',
            OutputStatus.failed => 'Window failed',
            OutputStatus.off => 'Window closed',
          },
          color: switch (s) {
            OutputStatus.running => k.green,
            OutputStatus.starting => k.amber,
            OutputStatus.failed => k.red,
            OutputStatus.off => k.muted,
          },
          dim: s == OutputStatus.off,
          blink: s == OutputStatus.starting || s == OutputStatus.failed,
        ),
        const SizedBox(width: 6),
        on
            ? CButton('', icon: Icons.close_rounded, height: 32, tooltip: 'Close the window', onPressed: () => LedWall.to.closeOutput(output))
            : CButton('Open', icon: Icons.open_in_new_rounded, height: 32, color: k.amber, onPressed: () => LedWall.to.openOutput(output)),
      ]);
    });
  }
}

/// What the operator can do with one zone while it is live.
class ZoneControls extends StatelessWidget {
  const ZoneControls({super.key, required this.layout, required this.zone});

  final LedLayout layout;
  final LedZone zone;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final led = LedWall.to;
    final z = zone;
    return CPanel(
      borderColor: z.kind.color.withValues(alpha: 0.6),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Dot(z.kind.color, size: 12),
            const SizedBox(width: 10),
            Text(z.name, style: TextStyle(color: k.text, fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(width: 10),
            Flexible(
              child: Text('${z.kind.label} · ${z.x.round()}, ${z.y.round()} · ${z.w.round()} × ${z.h.round()}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
            ),
            const Spacer(),
            Text('Changes here touch this zone only', style: TextStyle(color: k.muted, fontSize: 11)),
          ]),
          const SizedBox(height: 10),
          ..._specific(context, k),
          const SizedBox(height: 12),
          Row(children: [
            CButton(z.hidden ? 'Show zone' : 'Clear zone', icon: z.hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, height: 34,
                onPressed: () => led.toggleHidden(layout, z)),
            const SizedBox(width: 8),
            CButton('Edit content…', icon: Icons.edit_outlined, height: 34, onPressed: () async {
              final changed = await ZoneEditor.open(context, z);
              if (changed != null) led.updateZone(layout, changed);
            }),
            const SizedBox(width: 14),
            Text('Background', style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(width: 8),
            Flexible(child: ColorDots(colors: ColorDots.backgrounds, value: z.background, size: 20, onPick: (c) => led.updateZone(layout, z.copy()..background = c))),
          ]),
        ]),
      ),
    );
  }

  List<Widget> _specific(BuildContext context, Cockpit k) {
    final led = LedWall.to;
    final z = zone;
    switch (z.kind) {
      case ZoneKind.live:
        return [Text('Shows what is live in Presenter: changing slides there changes this zone.', style: TextStyle(color: k.muted, fontSize: 13))];
      case ZoneKind.playlist:
      case ZoneKind.announcements:
        if (z.items.isEmpty) return [Text('Nothing in this zone yet: Edit content… to add some.', style: TextStyle(color: k.muted, fontSize: 13))];
        return [
          Ticking(builder: (_) {
            final now = led.itemIndex(layout, z);
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (var i = 0; i < z.items.length; i++)
                InkWell(
                  onTap: () => led.jump(layout, z, i),
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    width: 150,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: i == now ? z.kind.color.withValues(alpha: 0.15) : k.bezel,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: i == now ? z.kind.color : k.line),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(z.items[i].title.isEmpty ? 'Item ${i + 1}' : z.items[i].title,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600)),
                      Text(i == now ? 'showing' : (z.items[i].isVideo ? 'video' : (z.items[i].media.isNotEmpty ? 'picture' : '${z.seconds} s')),
                          style: TextStyle(color: i == now ? z.kind.color : k.muted, fontSize: 11)),
                    ]),
                  ),
                ),
            ]);
          }),
          const SizedBox(height: 10),
          Row(children: [
            CButton('Previous', icon: Icons.skip_previous_rounded, height: 34, onPressed: () => led.step(layout, z, -1)),
            const SizedBox(width: 8),
            CButton('Next', icon: Icons.skip_next_rounded, height: 34, onPressed: () => led.step(layout, z, 1)),
            const SizedBox(width: 14),
            Text('Each for', style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(width: 8),
            DropdownButton<int>(
              value: const [4, 5, 8, 10, 15, 20, 30, 60].contains(z.seconds) ? z.seconds : 10,
              dropdownColor: k.panel,
              underline: const SizedBox.shrink(),
              items: [for (final s in const [4, 5, 8, 10, 15, 20, 30, 60]) DropdownMenuItem(value: s, child: Text('$s s', style: TextStyle(color: k.text, fontSize: 13)))],
              onChanged: (v) => led.updateZone(layout, z.copy()..seconds = v ?? 10),
            ),
          ]),
        ];
      case ZoneKind.scripture:
        return [
          Row(children: [
            Expanded(
              child: TextCommitField(
                key: ValueKey('ref-${z.id}'),
                label: 'Bible verse (type and press Enter)',
                value: z.reference.split(' · ').first,
                onCommit: (v) => led.setScripture(layout, z, v),
              ),
            ),
          ]),
          if (z.passage.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(z.passage, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
          ],
        ];
      case ZoneKind.ticker:
        return [
          TextCommitField(
            key: ValueKey('tick-${z.id}'),
            label: 'Scrolling text (press Enter to show it)',
            value: z.text,
            onCommit: (v) => led.updateZone(layout, z.copy()..text = v.trim()),
          ),
        ];
      case ZoneKind.clock:
        return [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: z.clock24,
            onChanged: (v) => led.updateZone(layout, z.copy()..clock24 = v),
            title: Text('24-hour clock', style: TextStyle(color: k.text, fontSize: 13)),
          ),
        ];
      case ZoneKind.media:
        final media = Presenter.to.media;
        final current = z.items.isEmpty ? '' : z.items.first.media;
        return [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in media.take(24))
              ChoiceChip(
                avatar: Icon(m.isVideo ? Icons.movie_outlined : Icons.image_outlined, size: 16),
                label: Text(m.title),
                selected: m.file == current,
                onSelected: (_) => led.updateZone(layout, z.copy()..items = [ZoneItem(title: m.title, media: m.file, mediaType: m.type)]),
              ),
            if (media.isEmpty) Text('Add pictures or videos in Presenter › Media.', style: TextStyle(color: k.muted, fontSize: 13)),
          ]),
        ];
      case ZoneKind.countdown:
        return [Text('Shows the countdown from the Timer button in Presenter (or the SOLEDAYO X timer).', style: TextStyle(color: k.muted, fontSize: 13))];
      case ZoneKind.camera:
        return [Text('Shows ${z.cameraName.isEmpty ? 'the default camera' : z.cameraName} live on the LED output. Change the camera in Design › Edit zone. The previews here show a placeholder, so the camera stays free for the wall.', style: TextStyle(color: k.muted, fontSize: 13))];
    }
  }
}
