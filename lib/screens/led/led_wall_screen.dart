import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/led.dart';
import '../../widgets/brand.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'led_control.dart';
import 'led_designer.dart';
import 'led_outputs.dart';

/// The LED wall workspace: Control (what is on the walls), Screen Designer (layouts and zones),
/// Outputs (LED outputs and their canvas). Opened from the Presenter's top bar.
class LedWallScreen extends StatefulWidget {
  const LedWallScreen({super.key});

  @override
  State<LedWallScreen> createState() => _LedWallScreenState();
}

class _LedWallScreenState extends State<LedWallScreen> {
  String _tab = 'control';
  final List<Worker> _workers = [];

  @override
  void initState() {
    super.initState();
    // Messages ("Your role does not allow…") show here as well.
    _workers.add(ever<String?>(Presenter.to.notice, (m) {
      if (m == null || !mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 3)));
    }));
  }

  @override
  void dispose() {
    for (final w in _workers) {
      w.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final led = LedWall.to;
    return Scaffold(
      backgroundColor: k.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CPanel(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                CButton('Presenter', icon: Icons.arrow_back_rounded, height: 36, onPressed: () => Get.back()),
                const SizedBox(width: 14),
                const Wordmark(size: 13),
                const SizedBox(width: 18),
                for (final (id, label, icon) in const [
                  ('control', 'LED Wall', Icons.view_quilt_outlined),
                  ('designer', 'Screen Designer', Icons.dashboard_customize_outlined),
                  ('outputs', 'Outputs', Icons.settings_input_hdmi_outlined),
                ]) ...[
                  CButton(label, icon: icon, height: 36, color: _tab == id ? k.cyan : null, filled: _tab == id, onPressed: () => setState(() => _tab = id)),
                  const SizedBox(width: 6),
                ],
                const Spacer(),
                Obx(() {
                  final on = led.emergency.value.on;
                  return CButton(
                    on ? 'Emergency on' : 'Emergency',
                    icon: Icons.warning_amber_rounded,
                    color: k.red,
                    filled: on,
                    height: 36,
                    tooltip: 'Hold ⌘E for a second to start or end it',
                    onPressed: () => EmergencyDialog.open(context),
                  );
                }),
              ]),
            ),
            Obx(() {
              final e = led.emergency.value;
              if (!e.on) return const SizedBox.shrink();
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: const Color(0xFF5B1414), borderRadius: BorderRadius.circular(10), border: Border.all(color: k.red)),
                child: Row(children: [
                  const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFD2CC)),
                  const SizedBox(width: 10),
                  Text('EMERGENCY MESSAGE IS ON', style: AppFonts.label(Colors.white, size: 13)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('${e.headline}  ·  ${_coverage(e)}  ·  started by ${e.by}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFFFD2CC), fontSize: 13)),
                  ),
                  TextButton(onPressed: () => EmergencyDialog.open(context), child: const Text('Change', style: TextStyle(color: Colors.white))),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF5B1414)),
                    onPressed: led.endEmergency,
                    child: const Text('End'),
                  ),
                ]),
              );
            }),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(
                  key: ValueKey(_tab),
                  child: switch (_tab) {
                    'designer' => const LedDesigner(),
                    'outputs' => const LedOutputsPage(),
                    _ => LedControl(onOpenOutputs: () => setState(() => _tab = 'outputs')),
                  },
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  static String _coverage(LedEmergency e) {
    if (e.outputs.isEmpty) return 'all screens';
    return '${e.outputs.length} screen${e.outputs.length == 1 ? '' : 's'}';
  }
}

/// Write the emergency message, choose the screens it covers, start / update / end it.
class EmergencyDialog extends StatefulWidget {
  const EmergencyDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const EmergencyDialog());

  @override
  State<EmergencyDialog> createState() => _EmergencyDialogState();
}

class _EmergencyDialogState extends State<EmergencyDialog> {
  final led = LedWall.to;
  late final LedEmergency _start = led.emergency.value.on ? led.emergency.value : led.lastMessage;
  late final TextEditingController _headline = TextEditingController(text: _start.headline);
  late final TextEditingController _line2 = TextEditingController(text: _start.line2);
  late String _color = _start.color;

  /// Ticked screens: LED output ids, 'main' and 'stage'.
  late final Set<String> _on = {..._all.map((t) => t.$1)}..retainWhere((id) => _start.outputs.isEmpty || _start.outputs.contains(id));

  List<(String, String)> get _all => [
        for (final o in led.outputs) (o.id, o.name),
        ('main', 'Main output'),
        ('stage', 'Stage display'),
      ];

  @override
  void dispose() {
    _headline.dispose();
    _line2.dispose();
    super.dispose();
  }

  LedEmergency get _message => LedEmergency(
        headline: _headline.text.trim(),
        line2: _line2.text.trim(),
        color: _color,
        outputs: _on.length == _all.length ? const [] : _on.toList(),
      );

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final on = led.emergency.value.on;
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.warning_amber_rounded, color: k.red),
        const SizedBox(width: 10),
        Text(on ? 'Emergency message (on)' : 'Emergency message', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Covers every zone of the screens you tick with one message. What was showing carries on underneath and comes back when you end it.',
                style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (name, headline, line2) in LedEmergency.presets)
                ActionChip(
                  label: Text(name),
                  onPressed: () => setState(() {
                    _headline.text = headline;
                    _line2.text = line2;
                  }),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(controller: _headline, maxLines: 2, onChanged: (_) => setState(() {}), style: TextStyle(color: k.text, fontSize: 16, fontWeight: FontWeight.w700), decoration: const InputDecoration(labelText: 'Message')),
            const SizedBox(height: 8),
            TextField(controller: _line2, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Second line (optional)')),
            const SizedBox(height: 14),
            Row(children: [
              Text('Colour', style: TextStyle(color: k.muted, fontSize: 12)),
              const SizedBox(width: 12),
              for (final (id, label, c) in const [('red', 'Red', Color(0xFF7A0E0E)), ('amber', 'Amber', Color(0xFF8A5300)), ('blue', 'Calm blue', Color(0xFF0E3A7A))]) ...[
                ChoiceChip(
                  label: Text(label),
                  selected: _color == id,
                  avatar: CircleAvatar(backgroundColor: c, radius: 7),
                  onSelected: (_) => setState(() => _color = id),
                ),
                const SizedBox(width: 6),
              ],
            ]),
            const SizedBox(height: 10),
            Text('Show on', style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (id, name) in _all)
                FilterChip(
                  label: Text(name),
                  selected: _on.contains(id),
                  onSelected: (v) => setState(() => v ? _on.add(id) : _on.remove(id)),
                ),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        if (on)
          TextButton(
            onPressed: () {
              led.endEmergency();
              Navigator.pop(context);
            },
            child: Text('End emergency', style: TextStyle(color: k.red)),
          ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: k.red, foregroundColor: Colors.white),
          onPressed: _headline.text.trim().isEmpty || _on.isEmpty
              ? null
              : () {
                  led.startEmergency(_message);
                  Navigator.pop(context);
                },
          child: Text(on ? 'Update message' : 'Show on screens now'),
        ),
      ],
    );
  }
}

/// Redraws its child every [seconds] (zone controls that show which item is on now).
class Ticking extends StatefulWidget {
  const Ticking({super.key, required this.builder, this.seconds = 1});

  final WidgetBuilder builder;
  final int seconds;

  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(Duration(seconds: widget.seconds), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
