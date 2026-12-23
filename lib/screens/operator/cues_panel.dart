import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/dock.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/collab_sync.dart';
import '../../services/cue_macros.dart';
import '../../services/hardware_control.dart';
import '../../services/timed_cues.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'timed_cues_dialog.dart';

/// The Cues panel: one big button per cue. Click to run; ⋯ to edit, copy or delete; drag to reorder.
class CuesPanel extends StatelessWidget {
  const CuesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final m = CueMacros.to;
    return Obx(() {
      final cues = m.cues.toList();
      final running = m.running.toSet();
      final mainCues = Presenter.to.joinedToMain ? CollabSync.to.mainCues.toList() : const <Map<String, dynamic>>[];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Joined to the main laptop: its cues, run there.
        if (mainCues.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Text('ON THE MAIN LAPTOP', style: TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in mainCues)
                ActionChip(
                  avatar: Icon(Icons.bolt_rounded, size: 16, color: CueMacros.colors[((c['color'] as num?)?.toInt() ?? 0).clamp(0, CueMacros.colors.length - 1)]),
                  label: Text('${c['name'] ?? 'Cue'}'),
                  tooltip: '${c['steps'] ?? 0} steps, run on the main laptop',
                  onPressed: () => m.runOnMain(null, mainId: '${c['id']}'),
                ),
            ]),
          ),
          if (cues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: Text('THIS LAPTOP’S CUES (RUN ON THE MAIN LAPTOP)', style: TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
            ),
        ],
        Expanded(
          child: cues.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('A cue does several things with one click: clear the words, change the background, start a countdown…',
                        textAlign: TextAlign.center, style: TextStyle(color: k.muted, fontSize: 12)),
                  ),
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                  buildDefaultDragHandles: false,
                  itemCount: cues.length,
                  onReorder: (a, b) => m.reorder(a, b > a ? b - 1 : b),
                  itemBuilder: (context, i) => _CueButton(
                    key: ValueKey(cues[i].id),
                    cue: cues[i],
                    index: i,
                    running: running.contains(cues[i].id),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Row(children: [
            TextButton.icon(
              onPressed: () => CueEditor.open(context, null),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New cue'),
            ),
            const Spacer(),
            // Timed cues: the next one, and the dialog to set them.
            Builder(builder: (context) {
              final tc = TimedCues.to;
              final next = tc.next.value;
              final label = tc.pausedToday
                  ? 'Timed: off today'
                  : next == null
                      ? 'Timed…'
                      : 'Next ${next.time} · ${tc.cueOf(next)?.name ?? ''}';
              return TextButton.icon(
                onPressed: () => TimedCuesDialog.open(context),
                icon: Icon(Icons.schedule_rounded, size: 16, color: tc.pausedToday ? k.amber : null),
                label: Text(label, overflow: TextOverflow.ellipsis),
              );
            }),
          ]),
        ),
      ]);
    });
  }
}

class _CueButton extends StatefulWidget {
  const _CueButton({super.key, required this.cue, required this.index, required this.running});

  final Cue cue;
  final int index;
  final bool running;

  @override
  State<_CueButton> createState() => _CueButtonState();
}

class _CueButtonState extends State<_CueButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final c = widget.cue;
    final color = CueMacros.colors[c.color.clamp(0, CueMacros.colors.length - 1)];
    final keys = HardwareControl.to.keys['cue:${c.id}'] ?? const <int>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() {
          _hover = false;
          _down = false;
        }),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _down = true),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          onTap: () => CueMacros.to.run(c),
          onSecondaryTapUp: (d) => _menu(context, d.globalPosition),
          child: AnimatedScale(
            scale: _down ? 0.97 : 1,
            duration: const Duration(milliseconds: 110),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: widget.running ? 0.32 : (_hover ? 0.22 : 0.14)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: widget.running ? 0.95 : 0.5), width: widget.running ? 2 : 1),
              ),
              child: Row(children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: widget.running
                      ? SizedBox(key: const ValueKey('run'), width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: color))
                      : Icon(Icons.bolt_rounded, key: const ValueKey('idle'), size: 18, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w700)),
                    Text(
                      [
                        '${c.steps.length} step${c.steps.length == 1 ? '' : 's'}',
                        if (keys.isNotEmpty) 'key ${keys.map(HardwareControl.keyName).join(', ')}',
                      ].join(' · '),
                      style: TextStyle(color: k.muted, fontSize: 11),
                    ),
                  ]),
                ),
                Builder(
                  builder: (b) => IconButton(
                    tooltip: 'Edit, copy, delete',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.more_horiz_rounded, size: 18, color: k.muted),
                    onPressed: () {
                      final box = b.findRenderObject() as RenderBox;
                      _menu(context, box.localToGlobal(box.size.bottomLeft(Offset.zero)));
                    },
                  ),
                ),
                ReorderableDragStartListener(
                  index: widget.index,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.drag_indicator_rounded, size: 16, color: k.muted)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, Offset at) async {
    final c = widget.cue;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: const [
        PopupMenuItem(value: 'run', child: Text('Run')),
        PopupMenuItem(value: 'edit', child: Text('Edit…')),
        PopupMenuItem(value: 'copy', child: Text('Duplicate')),
        PopupMenuItem(value: 'key', child: Text('Set a key in Controllers…')),
        PopupMenuItem(value: 'delete', child: Text('Delete')),
      ],
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'run':
        CueMacros.to.run(c);
      case 'edit':
        CueEditor.open(context, c);
      case 'copy':
        CueMacros.to.duplicate(c);
      case 'key':
        HardwareControl.to.learn('cue:${c.id}');
        Presenter.to.say('Press the key for "${c.name}" (Esc to stop)');
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: Text('Delete "${c.name}"?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
            ],
          ),
        );
        if (ok == true) CueMacros.to.delete(c);
    }
  }
}

/// Makes or changes a cue: its name, colour and steps.
class CueEditor extends StatefulWidget {
  const CueEditor({super.key, required this.cue, required this.isNew});

  final Cue cue;
  final bool isNew;

  static Future<void> open(BuildContext context, Cue? cue) async {
    if (!Presenter.to.may('cues.edit', 'making or changing cues')) return;
    await _show(context, cue);
  }

  static Future<void> _show(BuildContext context, Cue? cue) => showSmoothDialog<void>(
        context: context,
        builder: (_) => CueEditor(cue: cue?.copy() ?? Cue(id: CueMacros.newId(), name: 'New cue'), isNew: cue == null),
      );

  @override
  State<CueEditor> createState() => _CueEditorState();
}

class _CueEditorState extends State<CueEditor> {
  late final _name = TextEditingController(text: widget.cue.name);

  Cue get cue => widget.cue;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add(CueStepKind kind) {
    final args = <String, dynamic>{};
    final p = Presenter.to;
    switch (kind.field) {
      case CueField.item:
        if (p.schedule.isNotEmpty) {
          args['i'] = 0;
          args['t'] = p.schedule.first.title;
        }
      case CueField.seconds:
        args['s'] = 2;
      case CueField.countdown:
        args['min'] = 5;
      case CueField.panel:
        args['id'] = DockController.panels.first.id;
      case CueField.workspace:
        if (DockController.to.workspaceNames.isNotEmpty) args['name'] = DockController.to.workspaceNames.first;
      case CueField.action:
        args['id'] = 'captions';
      case CueField.osc:
        args['addr'] = '/';
      case CueField.media:
        final m = p.media.isEmpty ? null : p.media.first;
        if (m != null) {
          args['f'] = m.file;
          args['title'] = m.title;
        }
      default:
        break;
    }
    setState(() => cue.steps.add(CueStep(kind.id, args)));
  }

  void _save() {
    cue.name = _name.text.trim().isEmpty ? 'Cue' : _name.text.trim();
    CueMacros.to.save(cue);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.bolt_rounded, color: CueMacros.colors[cue.color.clamp(0, CueMacros.colors.length - 1)]),
        const SizedBox(width: 10),
        Text(widget.isNew ? 'New cue' : 'Edit cue', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 640,
        height: 520,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _name, autofocus: widget.isNew, decoration: const InputDecoration(labelText: 'Name', hintText: 'Sermon, Altar call, Offering…')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (var i = 0; i < CueMacros.colors.length; i++)
              GestureDetector(
                onTap: () => setState(() => cue.color = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: CueMacros.colors[i],
                    shape: BoxShape.circle,
                    border: Border.all(color: cue.color == i ? k.text : Colors.transparent, width: 2),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            CLabel('Steps, in order'),
            const Spacer(),
            _AddStepButton(onPick: _add),
          ]),
          const SizedBox(height: 6),
          Expanded(
            child: cue.steps.isEmpty
                ? Center(child: Text('Add the first step.', style: TextStyle(color: k.muted)))
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    itemCount: cue.steps.length,
                    onReorder: (a, b) => setState(() {
                      final s = cue.steps.removeAt(a);
                      cue.steps.insert(b > a ? b - 1 : b, s);
                    }),
                    itemBuilder: (context, i) => _StepRow(
                      key: ObjectKey(cue.steps[i]),
                      step: cue.steps[i],
                      index: i,
                      onChanged: () => setState(() {}),
                      onDelete: () => setState(() => cue.steps.removeAt(i)),
                    ),
                  ),
          ),
        ]),
      ),
      actions: [
        TextButton.icon(
          onPressed: cue.steps.isEmpty ? null : () => CueMacros.to.run(cue),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Try it'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _AddStepButton extends StatelessWidget {
  const _AddStepButton({required this.onPick});

  final ValueChanged<CueStepKind> onPick;

  @override
  Widget build(BuildContext context) {
    final items = <PopupMenuEntry<CueStepKind>>[];
    String? group;
    for (final kind in CueMacros.kinds) {
      if (kind.group != group) {
        if (group != null) items.add(const PopupMenuDivider());
        group = kind.group;
        items.add(PopupMenuItem<CueStepKind>(enabled: false, height: 28, child: Text(kind.group.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1))));
      }
      items.add(PopupMenuItem<CueStepKind>(
        value: kind,
        height: 36,
        child: Row(children: [Icon(kind.icon, size: 17), const SizedBox(width: 10), Text(kind.label)]),
      ));
    }
    return PopupMenuButton<CueStepKind>(
      tooltip: 'Add a step',
      onSelected: onPick,
      itemBuilder: (_) => items,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_rounded, size: 18), SizedBox(width: 4), Text('Add step')]),
      ),
    );
  }
}

/// One step in the editor: its kind, what it needs, a handle to drag and a delete button.
class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.step, required this.index, required this.onChanged, required this.onDelete});

  final CueStep step;
  final int index;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final kind = CueMacros.kind(step.kind);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
      decoration: BoxDecoration(color: k.text.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(8), border: Border.all(color: k.edge)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        ReorderableDragStartListener(
          index: index,
          child: MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.drag_indicator_rounded, size: 16, color: k.muted))),
        ),
        SizedBox(width: 22, child: Text('${index + 1}', style: TextStyle(color: k.muted, fontSize: 12))),
        Icon(kind?.icon ?? Icons.help_outline, size: 17, color: k.muted),
        const SizedBox(width: 8),
        SizedBox(width: 190, child: Text(kind?.label ?? step.kind, style: TextStyle(color: k.text, fontSize: 13))),
        Expanded(child: _fields(context, kind?.field ?? CueField.none)),
        IconButton(tooltip: 'Remove this step', visualDensity: VisualDensity.compact, icon: Icon(Icons.close_rounded, size: 16, color: k.muted), onPressed: onDelete),
      ]),
    );
  }

  Widget _text(String key, String hint, {double? width, bool number = false}) {
    final field = TextFormField(
      initialValue: '${step.args[key] ?? ''}',
      keyboardType: number ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(isDense: true, hintText: hint),
      onChanged: (v) => step.args[key] = number ? (num.tryParse(v.trim()) ?? v.trim()) : v,
    );
    return width == null ? field : SizedBox(width: width, child: field);
  }

  Widget _drop<T>(List<(T, String)> options, T? value, void Function(T v) set) {
    final has = options.any((o) => o.$1 == value);
    return DropdownButton<T>(
      isExpanded: true,
      isDense: true,
      value: has ? value : null,
      hint: const Text('Choose…'),
      items: [for (final (v, label) in options) DropdownMenuItem<T>(value: v, child: Text(label, overflow: TextOverflow.ellipsis))],
      onChanged: (v) {
        if (v == null) return;
        set(v);
        onChanged();
      },
    );
  }

  Widget _fields(BuildContext context, CueField field) {
    final p = Presenter.to;
    final a = step.args;
    switch (field) {
      case CueField.text:
        return _text('text', step.kind == 'stage' ? 'Pastor, 5 minutes left' : 'Welcome to church!');
      case CueField.nameTitle:
        return Row(children: [Expanded(child: _text('name', 'Name')), const SizedBox(width: 8), Expanded(child: _text('title', 'Title'))]);
      case CueField.countdown:
        return Row(children: [_text('min', 'Minutes', width: 70, number: true), const SizedBox(width: 8), Expanded(child: _text('text', 'Label (optional)'))]);
      case CueField.seconds:
        return Row(children: [_text('s', 'Seconds', width: 80, number: true), const SizedBox(width: 6), const Text('seconds')]);
      case CueField.item:
        // Matched by title when it runs, so the cue still works when the schedule order changes.
        final options = <(int, String)>[for (var i = 0; i < p.schedule.length; i++) (i, '${i + 1}. ${p.schedule[i].title}')];
        if (options.isEmpty) return Text('Item ${(int.tryParse('${a['i'] ?? 0}') ?? 0) + 1} of the schedule', style: const TextStyle(fontSize: 12));
        final t = '${a['t'] ?? ''}';
        var cur = p.schedule.indexWhere((x) => x.title == t);
        if (cur < 0) cur = int.tryParse('${a['i'] ?? -1}') ?? -1;
        return _drop<int>(options, cur, (i) {
          a['i'] = i;
          a['t'] = p.schedule[i].title;
        });
      case CueField.media:
        return _drop<String>([for (final m in p.media) (m.file, m.title)], '${a['f'] ?? ''}', (f) {
          a['f'] = f;
          a['title'] = p.media.firstWhereOrNull((m) => m.file == f)?.title ?? '';
        });
      case CueField.panel:
        return _drop<String>([for (final x in DockController.panels) (x.id, x.title)], '${a['id'] ?? ''}', (v) => a['id'] = v);
      case CueField.workspace:
        final names = DockController.to.workspaceNames;
        if (names.isEmpty) return const Text('Save a workspace in DOCKS first', style: TextStyle(fontSize: 12));
        return _drop<String>([for (final n in names) (n, n)], '${a['name'] ?? ''}', (v) => a['name'] = v);
      case CueField.action:
        return _drop<String>([
          for (final x in HardwareControl.actions)
            if (!x.id.startsWith('cue:') && x.id != 'undo' && x.id != 'panic') (x.id, x.label),
        ], '${a['id'] ?? ''}', (v) => a['id'] = v);
      case CueField.osc:
        return Row(children: [
          Expanded(flex: 3, child: _text('addr', '/eos/cue/1/fire')),
          const SizedBox(width: 6),
          Expanded(flex: 2, child: _text('args', 'Values (optional)')),
          const SizedBox(width: 6),
          Expanded(flex: 2, child: _text('host', 'Desk address')),
          const SizedBox(width: 6),
          _text('port', 'Port', width: 64, number: true),
        ]);
      case CueField.none:
        return const SizedBox.shrink();
    }
  }
}
