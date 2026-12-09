import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/dock.dart';
import '../../core/cockpit.dart';
import '../../widgets/cockpit_widgets.dart';
import 'library_panel.dart';
import 'detect_panel.dart';
import 'live_panels.dart';
import 'schedule_panel.dart';
import 'studio_panels.dart';

/// The content of each panel.
Widget _panelBody(String id) => switch (id) {
      'transcript' => const TranscriptPanel(),
      'bible' => const LibraryPanel(only: 'Bible'),
      'songs' => const LibraryPanel(only: 'Songs'),
      'presentations' => const LibraryPanel(only: 'Slides'),
      'media' => const LibraryPanel(only: 'Media'),
      'output' => const OutputPanel(),
      'preview' => const SingleChildScrollView(child: PreviewPane()),
      'slides' => const SlideGrid(),
      'announce' => const AnnouncePanel(),
      'detect' => const DetectPanel(),
      'queue' => const SchedulePanel(),
      _ => const SizedBox.shrink(),
    };

/// The console: two rows of places, each holding panels as tabs. Lines between places can be dragged
/// (unless the layout is locked); empty places disappear and the others take the room.
class DockArea extends StatelessWidget {
  const DockArea({super.key});

  @override
  Widget build(BuildContext context) {
    final d = DockController.to;
    return Obx(() {
      d.version.value;
      final top = d.slots.where((s) => s.row == 0 && s.panels.isNotEmpty).toList();
      final bottom = d.slots.where((s) => s.row == 1 && s.panels.isNotEmpty).toList();
      return LayoutBuilder(builder: (_, box) {
        Widget row(List<DockSlot> slots) => LayoutBuilder(builder: (_, rb) {
              final children = <Widget>[];
              for (var i = 0; i < slots.length; i++) {
                if (i > 0) children.add(_Splitter(vertical: true, onDrag: (dx) => d.resize(slots[i - 1].id, slots[i].id, dx, rb.maxWidth)));
                children.add(Expanded(flex: (slots[i].flex * 100).round().clamp(1, 1 << 20), child: _SlotView(slot: slots[i])));
              }
              return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
            });
        // A row where every place is folded takes only its headers' height.
        bool folded(List<DockSlot> r) => r.isNotEmpty && r.every((s) => s.collapsed);
        if (top.isEmpty && bottom.isEmpty) {
          return Center(child: Text('Every panel is hidden. Choose panels in DOCKS at the top.', style: TextStyle(color: Cockpit.of(context).muted)));
        }
        if (top.isEmpty) return row(bottom);
        if (bottom.isEmpty) return row(top);
        if (folded(top)) return Column(children: [SizedBox(height: 40, child: row(top)), const SizedBox(height: 8), Expanded(child: row(bottom))]);
        if (folded(bottom)) return Column(children: [Expanded(child: row(top)), const SizedBox(height: 8), SizedBox(height: 40, child: row(bottom))]);
        final h = box.maxHeight;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(height: (h - 8) * d.topShare.value, child: row(top)),
          _Splitter(vertical: false, onDrag: (dy) => d.setTopShare(d.topShare.value + dy / h)),
          Expanded(child: row(bottom)),
        ]);
      });
    });
  }
}

/// The line between two places: drag it to resize (not while locked).
class _Splitter extends StatelessWidget {
  const _Splitter({required this.vertical, required this.onDrag});

  final bool vertical;
  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) {
    final d = DockController.to;
    return Obx(() {
      final locked = d.locked.value;
      return MouseRegion(
        cursor: locked ? SystemMouseCursors.basic : (vertical ? SystemMouseCursors.resizeColumn : SystemMouseCursors.resizeRow),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: vertical && !locked ? (e) => onDrag(e.delta.dx) : null,
          onVerticalDragUpdate: !vertical && !locked ? (e) => onDrag(e.delta.dy) : null,
          onHorizontalDragEnd: vertical && !locked ? (_) => d.commit() : null,
          onVerticalDragEnd: !vertical && !locked ? (_) => d.commit() : null,
          child: SizedBox(width: vertical ? 8 : null, height: vertical ? null : 8),
        ),
      );
    });
  }
}

/// One place: a header with the tabs, the ☰ menu and the fold arrow, then the panel in front.
class _SlotView extends StatelessWidget {
  const _SlotView({required this.slot});

  final DockSlot slot;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = DockController.to;
    final active = slot.panels[slot.active.clamp(0, slot.panels.length - 1)];
    return Container(
      decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.line)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 38,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: slot.collapsed ? Colors.transparent : k.line))),
          child: Row(children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (var i = 0; i < slot.panels.length; i++) _Tab(slot: slot, index: i, active: i == slot.active),
                ]),
              ),
            ),
            _PanelMenu(slot: slot, panel: active),
            Tooltip(
              message: slot.collapsed ? 'Unfold' : 'Fold',
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => d.toggleCollapsed(slot.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(slot.collapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded, size: 16, color: k.muted),
                    Text('${slot.panels.length}', style: TextStyle(color: k.muted, fontSize: 11)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
        if (!slot.collapsed)
          Expanded(
            child: DockFlat(
              on: true,
              child: KeyedSubtree(key: ValueKey('panel-$active'), child: _panelBody(active)),
            ),
          ),
      ]),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.slot, required this.index, required this.active});

  final DockSlot slot;
  final int index;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final info = DockController.info(slot.panels[index]);
    return InkWell(
      onTap: () => DockController.to.activate(slot.id, index),
      child: Container(
        height: 38,
        margin: const EdgeInsets.only(right: 14),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: active ? k.text : Colors.transparent, width: 2))),
        alignment: Alignment.center,
        child: Text(info.title,
            style: TextStyle(color: active ? k.text : k.muted, fontSize: 12.5, fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
      ),
    );
  }
}

/// ☰ beside the tabs: hide this panel, move it to another place, or show another panel here.
class _PanelMenu extends StatelessWidget {
  const _PanelMenu({required this.slot, required this.panel});

  final DockSlot slot;
  final String panel;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = DockController.to;
    final locked = d.locked.value;
    final hidden = [for (final p in DockController.panels) if (!d.isShown(p.id)) p];
    return PopupMenuButton<String>(
      tooltip: 'Panel menu',
      color: k.panel,
      padding: EdgeInsets.zero,
      icon: Icon(Icons.menu_rounded, size: 17, color: k.muted),
      onSelected: (v) {
        if (v == 'hide') {
          d.setShown(panel, false);
        } else if (v.startsWith('move:')) {
          d.move(panel, v.substring(5));
        } else if (v.startsWith('add:')) {
          final id = v.substring(4);
          d.setShown(id, true);
          d.move(id, slot.id);
        } else if (v == 'lock') {
          d.toggleLock();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(enabled: false, height: 30, child: Text(DockController.info(panel).title.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 11, letterSpacing: 1))),
        PopupMenuItem(
          value: 'hide',
          enabled: !locked,
          child: Row(children: [Icon(Icons.visibility_off_outlined, size: 18, color: k.text), const SizedBox(width: 10), Text('Hide ${DockController.info(panel).title}', style: TextStyle(color: k.text))]),
        ),
        if (!locked) ...[
          const PopupMenuDivider(),
          PopupMenuItem(enabled: false, height: 28, child: Text('Move to', style: TextStyle(color: k.muted, fontSize: 12))),
          for (final (id, label) in d.places(except: slot.id))
            PopupMenuItem(value: 'move:$id', child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 13))),
          if (hidden.isNotEmpty) ...[
            const PopupMenuDivider(),
            PopupMenuItem(enabled: false, height: 28, child: Text('Show here', style: TextStyle(color: k.muted, fontSize: 12))),
            for (final p in hidden)
              PopupMenuItem(
                value: 'add:${p.id}',
                child: Row(children: [Icon(p.icon, size: 18, color: k.text), const SizedBox(width: 10), Text(p.title, style: TextStyle(color: k.text))]),
              ),
          ],
        ],
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'lock',
          child: Row(children: [
            Icon(locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded, size: 18, color: k.text),
            const SizedBox(width: 10),
            Text(locked ? 'Unlock layout' : 'Lock layout', style: TextStyle(color: k.text)),
          ]),
        ),
      ],
    );
  }
}

/// DOCKS in the top bar: every panel with a tick. Untick to hide it, tick to bring it back.
class DocksMenu extends StatelessWidget {
  const DocksMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = DockController.to;
    return Obx(() {
      d.version.value;
      final locked = d.locked.value;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        MenuAnchor(
          style: MenuStyle(backgroundColor: WidgetStatePropertyAll(k.panel)),
          menuChildren: [
            for (final p in DockController.panels)
              CheckboxMenuButton(
                value: d.isShown(p.id),
                onChanged: locked ? null : (_) => d.toggle(p.id),
                closeOnActivate: false,
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(p.icon, size: 16, color: k.muted),
                    const SizedBox(width: 8),
                    Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.title, style: TextStyle(color: k.text, fontSize: 13)),
                      if (p.description.isNotEmpty) Text(p.description, style: TextStyle(color: k.muted, fontSize: 11)),
                    ]),
                  ]),
                ),
              ),
            const Divider(height: 8),
            MenuItemButton(
              onPressed: locked ? null : d.reset,
              leadingIcon: Icon(Icons.restart_alt_rounded, size: 16, color: k.muted),
              child: Text('Reset layout', style: TextStyle(color: k.text, fontSize: 13)),
            ),
          ],
          builder: (_, ctl, __) => Tooltip(
            message: locked ? 'Panels (the layout is locked)' : 'Choose the panels on the console',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => ctl.isOpen ? ctl.close() : ctl.open(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('DOCKS', style: TextStyle(color: k.text, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
                  const SizedBox(width: 6),
                  Icon(Icons.view_sidebar_outlined, size: 16, color: k.muted),
                  Icon(Icons.arrow_drop_down_rounded, size: 18, color: k.muted),
                ]),
              ),
            ),
          ),
        ),
        Tooltip(
          message: locked ? 'Layout locked: click to unlock' : 'Lock the layout',
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: d.toggleLock,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(locked ? Icons.lock_rounded : Icons.lock_open_rounded, size: 16, color: locked ? k.text : k.muted),
            ),
          ),
        ),
      ]);
    });
  }
}
