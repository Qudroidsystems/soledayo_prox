import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/led_wall.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/led.dart';
import '../../services/output_service.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'led_common.dart';

/// LED outputs: which screen (cable) each opens on, its canvas size, brightness, sound, the layout
/// it shows, and a test pattern for lining up the LED processor.
class LedOutputsPage extends StatelessWidget {
  const LedOutputsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final led = LedWall.to;
    return Obx(() {
      led.version.value;
      led.outputs.length;
      led.selectedOutput.value;
      OutputService.to.screens.length;
      final o = led.currentOutput;
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 340,
          child: CPanel(
            padding: const EdgeInsets.all(12),
            child: ListView(children: [
              SectionTitle('LED outputs · ${led.outputs.length}',
                  trailing: TextButton.icon(onPressed: led.addOutput, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add'))),
              for (final x in led.outputs) _OutputTile(output: x, selected: x.id == o?.id),
              if (led.outputs.isEmpty) Text('Add the LED wall, a side screen or a TV.', style: TextStyle(color: k.muted, fontSize: 12)),
              const SectionTitle('Also on this laptop'),
              _Info(icon: Icons.connected_tv_rounded, title: 'Main output', text: 'The normal slides window (open it from the Presenter top bar).'),
              _Info(icon: Icons.speaker_notes_outlined, title: 'Stage display', text: 'The confidence monitor (Presenter top bar).'),
              const SectionTitle('Graphics'),
              Text('Everything is drawn by the graphics card (Metal on the Mac) and videos are decoded in hardware. '
                  'Each output runs in its own window, so a busy wall does not slow the operator\'s screen.', style: TextStyle(color: k.muted, fontSize: 12)),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: o == null ? Center(child: Text('Add an output to set it up.', style: TextStyle(color: k.muted))) : _OutputForm(key: ValueKey(o.id), output: o)),
      ]);
    });
  }
}

class _OutputTile extends StatelessWidget {
  const _OutputTile({required this.output, required this.selected});

  final LedOutput output;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final ch = OutputService.to.ledChannel(output.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? k.cyan.withValues(alpha: 0.12) : k.bezel,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => LedWall.to.selectedOutput.value = output.id,
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: selected ? k.cyan : k.line)),
            child: Row(children: [
              Obx(() => Dot(switch (ch.status.value) {
                    OutputStatus.running => k.green,
                    OutputStatus.starting => k.amber,
                    OutputStatus.failed => k.red,
                    OutputStatus.off => k.muted,
                  })),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(output.name, style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w600)),
                  Text('${output.sizeLabel} · ${LedWall.to.layout(output.layoutId)?.name ?? 'no layout'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: k.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w600)),
            Text(text, style: TextStyle(color: k.muted, fontSize: 11)),
          ]),
        ),
      ]),
    );
  }
}

/// One output's settings. Every change is saved and reaches its window at once.
class _OutputForm extends StatelessWidget {
  const _OutputForm({super.key, required this.output});

  final LedOutput output;

  void _set(void Function(LedOutput o) change) {
    final o = output.copy();
    change(o);
    LedWall.to.saveOutput(o);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final led = LedWall.to;
    final out = OutputService.to;
    final ch = out.ledChannel(output.id);
    final o = output;
    return CPanel(
      padding: const EdgeInsets.all(16),
      child: ListView(children: [
        Row(children: [
          Expanded(child: TextCommitField(key: ValueKey('on-${o.id}'), label: 'Name', value: o.name, onCommit: (v) => _set((x) => x.name = v.trim().isEmpty ? x.name : v.trim()))),
          const SizedBox(width: 12),
          Obx(() {
            final s = ch.status.value;
            final on = s == OutputStatus.running || s == OutputStatus.starting;
            return Row(mainAxisSize: MainAxisSize.min, children: [
              Annunciator(
                switch (s) {
                  OutputStatus.running => 'On air',
                  OutputStatus.starting => 'Opening…',
                  OutputStatus.failed => 'Failed',
                  OutputStatus.off => 'Closed',
                },
                color: switch (s) {
                  OutputStatus.running => k.green,
                  OutputStatus.starting => k.amber,
                  OutputStatus.failed => k.red,
                  OutputStatus.off => k.muted,
                },
                dim: s == OutputStatus.off,
              ),
              const SizedBox(width: 8),
              if (ch.log.isNotEmpty) CButton('Log', height: 34, onPressed: () => _showLog(context, ch)),
              const SizedBox(width: 8),
              on
                  ? CButton('Close window', icon: Icons.close_rounded, height: 34, color: k.red, onPressed: () => led.closeOutput(o))
                  : CButton('Open window', icon: Icons.open_in_new_rounded, height: 34, color: k.amber, filled: true, onPressed: () => led.openOutput(o)),
            ]);
          }),
        ]),
        const SectionTitle('Screen (cable)'),
        DropdownButtonFormField<String?>(
          initialValue: out.screens.any((s) => s.id == o.screenId) ? o.screenId : null,
          dropdownColor: k.panel,
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, labelText: 'Opens on'),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text('The first spare screen', style: TextStyle(color: k.text))),
            for (final s in out.screens)
              DropdownMenuItem<String?>(
                value: s.id,
                child: Text('${s.name} · ${s.size}${s.isPrimary ? ' (this laptop)' : ''}', style: TextStyle(color: k.text)),
              ),
          ],
          onChanged: (v) => _set((x) => x.screenId = v),
        ),
        const SizedBox(height: 4),
        Text('Reopen the window after changing the screen.', style: TextStyle(color: k.muted, fontSize: 11)),
        const SectionTitle('Canvas (match the LED processor\'s input)'),
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          PopupMenuButton<(int, int)>(
            tooltip: 'Common sizes',
            color: k.panel,
            onSelected: (s) => _set((x) {
              x
                ..width = s.$1
                ..height = s.$2;
            }),
            itemBuilder: (_) => [
              for (final (name, w, h) in LedTemplates.canvasPresets)
                PopupMenuItem(value: (w, h), child: Text('$name · $w × $h', style: TextStyle(color: k.text))),
            ],
            child: Chip(avatar: Icon(Icons.aspect_ratio_rounded, size: 16, color: k.muted), label: Text(canvasLabel(o.width, o.height))),
          ),
          IntField(key: ValueKey('ow-${o.id}'), label: 'Width', value: o.width, min: 64, onCommit: (v) => _set((x) => x.width = v)),
          IntField(key: ValueKey('oh-${o.id}'), label: 'Height', value: o.height, min: 64, onCommit: (v) => _set((x) => x.height = v)),
        ]),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'contain', label: Text('Pixel for pixel'), icon: Icon(Icons.crop_free_rounded)),
            ButtonSegment(value: 'stretch', label: Text('Stretch to the screen'), icon: Icon(Icons.fit_screen_rounded)),
          ],
          selected: {o.fit == 'stretch' ? 'stretch' : 'contain'},
          onSelectionChanged: (v) => _set((x) => x.fit = v.first),
        ),
        const SizedBox(height: 6),
        Text(
          o.fit == 'stretch'
              ? 'The canvas is stretched to fill the screen, whatever its mode.'
              : 'Set the computer\'s screen mode (or the processor\'s input) to ${o.sizeLabel}: the canvas then goes out unscaled. Otherwise it is fitted inside with black bars.',
          style: TextStyle(color: k.muted, fontSize: 11),
        ),
        const SectionTitle('Shows'),
        DropdownButtonFormField<String>(
          initialValue: led.layout(o.layoutId) == null ? null : o.layoutId,
          dropdownColor: k.panel,
          isExpanded: true,
          decoration: const InputDecoration(isDense: true, labelText: 'Layout live on this output'),
          items: [for (final l in led.layouts) DropdownMenuItem(value: l.id, child: Text('${l.name} · ${l.width} × ${l.height}', style: TextStyle(color: k.text)))],
          onChanged: (v) {
            if (v != null) led.goLive(o, v);
          },
        ),
        const SectionTitle('Picture and sound'),
        Row(children: [
          SizedBox(width: 90, child: Text('Brightness', style: TextStyle(color: k.text, fontSize: 13))),
          Expanded(
            child: Slider(
              value: o.brightness.clamp(0.1, 1.0),
              min: 0.1,
              max: 1.0,
              divisions: 18,
              label: '${(o.brightness * 100).round()}%',
              onChanged: (v) => _set((x) => x.brightness = v),
            ),
          ),
          SizedBox(width: 44, child: Text('${(o.brightness * 100).round()}%', style: AppFonts.readout(k.text, size: 13))),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: o.sound,
          onChanged: (v) => _set((x) => x.sound = v),
          title: Text('Play video sound from this output', style: TextStyle(color: k.text, fontSize: 13)),
          subtitle: Text('Usually off: the main output carries the sound.', style: TextStyle(color: k.muted, fontSize: 11)),
        ),
        const SectionTitle('LED processor'),
        TextCommitField(
          key: ValueKey('op-${o.id}'),
          label: 'Model and notes',
          hint: 'NovaStar VX600 · input 5120 × 1080 · 10 × 2 cabinets',
          value: o.processor,
          onCommit: (v) => _set((x) => x.processor = v.trim()),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: o.testPattern,
          onChanged: (v) => _set((x) => x.testPattern = v),
          title: Text('Test pattern on this output', style: TextStyle(color: k.text, fontSize: 13)),
          subtitle: Text('Edges in red, centre lines in blue, the canvas size, and a line at every cabinet.', style: TextStyle(color: k.muted, fontSize: 11)),
        ),
        Wrap(spacing: 10, runSpacing: 10, children: [
          IntField(key: ValueKey('cw-${o.id}'), label: 'Cabinet width', value: o.cabinetW, width: 120, onCommit: (v) => _set((x) => x.cabinetW = v)),
          IntField(key: ValueKey('chh-${o.id}'), label: 'Cabinet height', value: o.cabinetH, width: 120, onCommit: (v) => _set((x) => x.cabinetH = v)),
        ]),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.line)),
          child: Text(
            'ProX sends the whole ${o.sizeLabel} canvas to the screen you chose; the LED processor maps those pixels to the cabinets. '
            'Splitting one canvas across several cables (for walls bigger than one cable carries) comes in part 2.',
            style: TextStyle(color: k.muted, fontSize: 12),
          ),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: CButton('Remove this output', icon: Icons.delete_outline_rounded, height: 34, color: k.red, onPressed: () async {
            final ok = await showSmoothDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: k.panel,
                content: Text('Remove “${o.name}”? Its window closes.', style: TextStyle(color: k.text)),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                  TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Remove', style: TextStyle(color: k.red))),
                ],
              ),
            );
            if (ok == true) led.deleteOutput(o.id);
          }),
        ),
      ]),
    );
  }

  static void _showLog(BuildContext context, OutputChannel ch) {
    final k = Cockpit.of(context);
    showSmoothDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('${ch.label} · window log', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 640,
          height: 360,
          child: SingleChildScrollView(child: SelectableText(ch.log.join('\n'), style: AppFonts.readout(k.muted, size: 12, weight: FontWeight.w400))),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }
}
