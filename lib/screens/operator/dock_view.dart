import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/dock.dart';
import '../../core/cockpit.dart';
import '../../services/output_history.dart';
import '../../widgets/animated_menu.dart';
import '../../widgets/glass.dart';
import '../../widgets/cockpit_widgets.dart';
import 'cues_panel.dart';
import 'library_panel.dart';
import 'music_panel.dart';
import 'points_panel.dart';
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
      'controls' => const ScreenButtons(),
      'preview' => const SingleChildScrollView(child: PreviewPane()),
      'slides' => const SlideGrid(),
      'announce' => const AnnouncePanel(),
      'detect' => const DetectPanel(),
      'queue' => const SchedulePanel(),
      'cues' => const CuesPanel(),
      'points' => const PointsPanel(),
      'music' => const MusicPanel(),
      _ => const SizedBox.shrink(),
    };

/// What is carried while a panel's tab is dragged.
class DockDrag {
  const DockDrag(this.panel, this.from);

  final String panel;
  final String from;
}

/// Height of a place's header; a folded place takes only this much.
const double _headerHeight = 38;
const double _foldedHeight = 40;

/// Each place keeps its widgets (scroll positions, search boxes…) when the layout around it changes.
final Map<String, GlobalKey> _slotKeys = {};
GlobalKey _slotKey(String id) => _slotKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'dock-$id'));

bool _folded(DockNode n) => n is DockSlot ? n.collapsed : (n as DockSplit).children.every(_folded);

/// The console: places holding panels as tabs, laid out in splits that can take any shape.
/// Drag a tab onto a place or its edge to move it; drag the lines between places to resize.
class DockArea extends StatelessWidget {
  const DockArea({super.key});

  @override
  Widget build(BuildContext context) {
    final d = DockController.to;
    return Obx(() {
      d.version.value;
      final root = d.root.value;
      final dragging = d.dragging.value != null;
      final max = d.maximized.value;
      final shown = d.slots.where((s) => s.panels.isNotEmpty).toList();
      if (shown.isEmpty) {
        return Center(child: Text('Every panel is hidden. Choose panels in DOCKS at the top.', style: TextStyle(color: Cockpit.of(context).muted)));
      }
      final maxSlot = max == null ? null : shown.firstWhereOrNull((s) => s.id == max);
      return Stack(fit: StackFit.expand, children: [
        maxSlot != null ? _SlotView(key: _slotKey(maxSlot.id), slot: maxSlot) : _NodeView(node: root),
        // While a tab is dragged: the rim of the console takes a full-height column or full-width row.
        if (dragging && maxSlot == null) ...const [
          Positioned(left: 0, top: 0, bottom: 0, width: 18, child: _EdgeTarget(zone: DockZone.left)),
          Positioned(right: 0, top: 0, bottom: 0, width: 18, child: _EdgeTarget(zone: DockZone.right)),
          Positioned(left: 18, right: 18, top: 0, height: 14, child: _EdgeTarget(zone: DockZone.top)),
          Positioned(left: 18, right: 18, bottom: 0, height: 14, child: _EdgeTarget(zone: DockZone.bottom)),
        ],
      ]);
    });
  }
}

class _NodeView extends StatelessWidget {
  const _NodeView({required this.node});

  final DockNode node;

  @override
  Widget build(BuildContext context) {
    final n = node;
    return n is DockSlot ? _SlotView(key: _slotKey(n.id), slot: n) : _SplitView(split: n as DockSplit);
  }
}

/// Parts side by side or one above the other, with a line between each two to resize them.
class _SplitView extends StatelessWidget {
  const _SplitView({required this.split});

  final DockSplit split;

  @override
  Widget build(BuildContext context) {
    final d = DockController.to;
    final horizontal = split.axis == Axis.horizontal;
    return LayoutBuilder(builder: (_, box) {
      final extent = horizontal ? box.maxWidth : box.maxHeight;
      final kids = split.children;
      final children = <Widget>[];
      for (var i = 0; i < kids.length; i++) {
        if (i > 0) {
          children.add(_Splitter(vertical: horizontal, onDrag: (delta) => d.resize(split.id, i, delta, extent)));
        }
        final c = kids[i];
        final view = _NodeView(node: c);
        if (!horizontal && _folded(c)) {
          // A folded part above or below others takes only its header's height.
          children.add(SizedBox(height: _foldedHeight, child: view));
        } else {
          children.add(Expanded(flex: (c.flex * 100).round().clamp(1, 1 << 20), child: view));
        }
      }
      return Flex(direction: split.axis, crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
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

/// One place: a header with the tabs, the ⤢ button, the ☰ menu and the fold arrow, then the panel in front.
/// It is also a drop target: while a tab is dragged over it, it shows where the panel would go.
class _SlotView extends StatefulWidget {
  const _SlotView({super.key, required this.slot});

  final DockSlot slot;

  @override
  State<_SlotView> createState() => _SlotViewState();
}

class _SlotViewState extends State<_SlotView> {
  DockZone? _zone;
  DateTime? _lastUp;
  Offset? _lastUpAt;

  /// Which part of the place the pointer is over: the header and the middle add a tab, the edges split.
  DockZone _zoneAt(Offset global) {
    final rb = context.findRenderObject() as RenderBox?;
    if (rb == null || !rb.hasSize || widget.slot.collapsed) return DockZone.center;
    final p = rb.globalToLocal(global);
    if (p.dy <= _headerHeight + 2) return DockZone.center;
    final w = rb.size.width, h = rb.size.height;
    final options = <(DockZone, double)>[
      (DockZone.left, p.dx / w),
      (DockZone.right, 1 - p.dx / w),
      (DockZone.top, (p.dy - _headerHeight) / (h - _headerHeight)),
      (DockZone.bottom, 1 - p.dy / h),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return options.first.$2 < 0.28 ? options.first.$1 : DockZone.center;
  }

  void _setZone(DockZone? z) {
    if (z != _zone && mounted) setState(() => _zone = z);
  }

  /// Double-click on the header fills the console with this place (a Listener, so single clicks on tabs stay instant).
  void _onHeaderUp(PointerUpEvent e) {
    final now = DateTime.now();
    if (_lastUp != null && now.difference(_lastUp!) < const Duration(milliseconds: 320) && (e.position - _lastUpAt!).distance < 6) {
      _lastUp = null;
      DockController.to.toggleMaximized(widget.slot.id);
      return;
    }
    _lastUp = now;
    _lastUpAt = e.position;
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = DockController.to;
    final slot = widget.slot;
    final active = slot.activePanel;
    final isMax = d.maximized.value == slot.id;
    final card = Glass(
      radius: k.radius,
      border: k.apple && !k.isDark && !k.glass ? Colors.transparent : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: _headerHeight,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            // A faint sheen on the header, so each panel reads as a card.
            gradient: LinearGradient(
              colors: k.glass
                  ? [Colors.white.withValues(alpha: k.isDark ? 0.04 : 0.2), Colors.transparent]
                  : [Color.lerp(k.panel, k.text, k.isDark ? 0.035 : 0.015)!, k.panel],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            border: Border(bottom: BorderSide(color: slot.collapsed ? Colors.transparent : k.edge)),
          ),
          child: Row(children: [
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerUp: _onHeaderUp,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (var i = 0; i < slot.panels.length; i++) _Tab(slot: slot, index: i, active: i == slot.active),
                    _TabEnd(slot: slot),
                  ]),
                ),
              ),
            ),
            _HeaderButton(
              tooltip: isMax ? 'Back to the layout (double-click the header)' : 'Fill the console (double-click the header)',
              icon: isMax ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
              onTap: () => d.toggleMaximized(slot.id),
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
              // Switching tabs: the new panel fades and slides in a little; unfolding grows it in.
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                reverseDuration: const Duration(milliseconds: 120),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0.03, 0), end: Offset.zero).animate(a), child: c),
                ),
                child: KeyedSubtree(key: ValueKey('panel-$active'), child: _panelBody(active)),
              ),
            ),
          ),
      ]),
    );

    return DragTarget<DockDrag>(
      onWillAcceptWithDetails: (det) => !d.locked.value,
      onMove: (det) => _setZone(_zoneAt(det.offset)),
      onLeave: (_) => _setZone(null),
      onAcceptWithDetails: (det) {
        final z = _zoneAt(det.offset);
        _setZone(null);
        d.drop(det.data.panel, slot.id, z);
      },
      builder: (context, candidates, _) => Stack(fit: StackFit.expand, children: [
        card,
        if (_zone != null && candidates.isNotEmpty)
          Positioned.fill(child: IgnorePointer(child: _DropHint(zone: _zone!, alone: candidates.first?.from == slot.id && slot.panels.length == 1))),
      ]),
    );
  }
}

/// Shows where a dropped panel would go: the whole place (a new tab) or the half on one side (a new place).
class _DropHint extends StatelessWidget {
  const _DropHint({required this.zone, required this.alone});

  final DockZone zone;

  /// The panel is the only one in this place: dropping here changes nothing.
  final bool alone;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final color = alone ? k.muted : k.brand;
    final (label, icon) = switch (zone) {
      DockZone.center => ('Add as a tab', Icons.tab_rounded),
      DockZone.left => ('New place on the left', Icons.border_left_rounded),
      DockZone.right => ('New place on the right', Icons.border_right_rounded),
      DockZone.top => ('New place above', Icons.border_top_rounded),
      DockZone.bottom => ('New place below', Icons.border_bottom_rounded),
    };
    return LayoutBuilder(builder: (_, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final r = switch (zone) {
        DockZone.center => Rect.fromLTWH(0, 0, w, h),
        DockZone.left => Rect.fromLTWH(0, 0, w / 2, h),
        DockZone.right => Rect.fromLTWH(w / 2, 0, w / 2, h),
        DockZone.top => Rect.fromLTWH(0, 0, w, h / 2),
        DockZone.bottom => Rect.fromLTWH(0, h / 2, w, h / 2),
      };
      return Stack(children: [
        AnimatedPositioned.fromRect(
          rect: r.deflate(4),
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
          child: Container(
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              border: Border.all(color: color.withValues(alpha: 0.85), width: 2),
              borderRadius: BorderRadius.circular(k.radius),
            ),
            alignment: Alignment.center,
            child: alone
                ? null
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: k.panel.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(20)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icon, size: 15, color: color),
                        const SizedBox(width: 6),
                        Text(label, style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
          ),
        ),
      ]);
    });
  }
}

/// A strip on the rim of the console, shown while a tab is dragged: drop here for a full-height
/// column (left/right) or a full-width row (top/bottom).
class _EdgeTarget extends StatelessWidget {
  const _EdgeTarget({required this.zone});

  final DockZone zone;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = DockController.to;
    final side = zone == DockZone.left || zone == DockZone.right;
    return DragTarget<DockDrag>(
      onWillAcceptWithDetails: (_) => !d.locked.value,
      onAcceptWithDetails: (det) => d.dropAtEdge(det.data.panel, zone),
      builder: (context, candidates, _) {
        final over = candidates.isNotEmpty;
        return Tooltip(
          message: side ? 'Full-height column' : 'Full-width row',
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              color: k.brand.withValues(alpha: over ? 0.55 : 0.14),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Center(
              child: Icon(
                switch (zone) {
                  DockZone.left => Icons.chevron_left_rounded,
                  DockZone.right => Icons.chevron_right_rounded,
                  DockZone.top => Icons.expand_less_rounded,
                  _ => Icons.expand_more_rounded,
                },
                size: side ? 16 : 12,
                color: k.text.withValues(alpha: over ? 0.95 : 0.5),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A tab: click to bring the panel to the front, drag it to another place or along the header.
/// Dropping another tab on it puts that tab just before it.
class _Tab extends StatelessWidget {
  const _Tab({required this.slot, required this.index, required this.active});

  final DockSlot slot;
  final int index;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = DockController.to;
    final panel = slot.panels[index];
    final info = DockController.info(panel);
    final locked = d.locked.value;
    final label = InkWell(
      mouseCursor: locked ? SystemMouseCursors.click : SystemMouseCursors.grab,
      onTap: () => d.activate(slot.id, index),
      child: SizedBox(
        height: _headerHeight,
        child: Padding(
          padding: const EdgeInsets.only(right: 14),
          child: Stack(alignment: Alignment.center, children: [
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: TextStyle(color: active ? k.text : k.muted, fontSize: 12.5, fontWeight: active ? FontWeight.w700 : FontWeight.w500),
              child: Text(info.title),
            ),
            // The underline grows out from the middle of the chosen tab.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedScale(
                scale: active ? 1 : 0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                child: Container(height: 2, color: k.brand),
              ),
            ),
          ]),
        ),
      ),
    );

    return DragTarget<DockDrag>(
      onWillAcceptWithDetails: (det) => !d.locked.value && det.data.panel != panel,
      onAcceptWithDetails: (det) => d.drop(det.data.panel, slot.id, DockZone.center, index: index),
      builder: (context, candidates, _) => Row(mainAxisSize: MainAxisSize.min, children: [
        _InsertMark(on: candidates.isNotEmpty),
        Draggable<DockDrag>(
          data: DockDrag(panel, slot.id),
          maxSimultaneousDrags: locked ? 0 : 1,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () => d.dragging.value = panel,
          onDragEnd: (_) => d.dragging.value = null,
          feedback: _DragChip(info: info, k: k),
          childWhenDragging: Opacity(opacity: 0.35, child: label),
          child: label,
        ),
      ]),
    );
  }
}

/// After the last tab: dropping a tab here puts it at the end of this place's tabs.
class _TabEnd extends StatelessWidget {
  const _TabEnd({required this.slot});

  final DockSlot slot;

  @override
  Widget build(BuildContext context) {
    final d = DockController.to;
    return DragTarget<DockDrag>(
      onWillAcceptWithDetails: (det) => !d.locked.value && !(det.data.from == slot.id && slot.panels.last == det.data.panel),
      onAcceptWithDetails: (det) => d.drop(det.data.panel, slot.id, DockZone.center, index: slot.panels.length),
      builder: (context, candidates, _) => SizedBox(
        height: _headerHeight,
        child: Row(mainAxisSize: MainAxisSize.min, children: [_InsertMark(on: candidates.isNotEmpty), const SizedBox(width: 40)]),
      ),
    );
  }
}

/// The bar that shows where a dragged tab will be put among the tabs.
class _InsertMark extends StatelessWidget {
  const _InsertMark({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      width: on ? 3 : 0,
      height: 22,
      margin: EdgeInsets.only(right: on ? 8 : 0),
      decoration: BoxDecoration(color: k.brand, borderRadius: BorderRadius.circular(2)),
    );
  }
}

/// What follows the pointer while a tab is dragged.
class _DragChip extends StatelessWidget {
  const _DragChip({required this.info, required this.k});

  final DockPanelInfo info;
  final Cockpit k;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(12, 10),
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: k.panel,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: k.brand, width: 1.5),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 6))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(info.icon, size: 16, color: k.brand),
            const SizedBox(width: 8),
            Text(info.title, style: TextStyle(color: k.text, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.tooltip, required this.icon, required this.onTap});

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(6), child: Icon(icon, size: 15, color: k.muted)),
      ),
    );
  }
}

/// ☰ beside the tabs: hide this panel, split it off, move it to another place, or show another panel here.
class _PanelMenu extends StatelessWidget {
  const _PanelMenu({required this.slot, required this.panel});

  final DockSlot slot;
  final String panel;

  void _open(BuildContext anchor) {
    final d = DockController.to;
    final title = DockController.info(panel).title;
    showAnimatedMenu<void>(
      anchor: anchor,
      width: 270,
      alignRight: true,
      builder: (context, close) {
        final locked = d.locked.value;
        final hidden = [for (final p in DockController.panels) if (!d.isShown(p.id)) p];
        final k = Cockpit.of(context);
        final isMax = d.maximized.value == slot.id;
        var i = 0;
        void run(VoidCallback f) {
          close();
          f();
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            MenuHeading(title, index: i++),
            MenuItemRow(
              index: i++,
              title: isMax ? 'Back to the layout' : 'Fill the console',
              icon: isMax ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
              onTap: () => run(() => d.toggleMaximized(slot.id)),
            ),
            MenuItemRow(index: i++, title: 'Hide $title', icon: Icons.visibility_off_outlined, onTap: locked ? null : () => run(() => d.setShown(panel, false))),
            if (!locked) ...[
              if (slot.panels.length > 1) ...[
                MenuHeading('Split off into a new place', index: i++),
                MenuItemRow(index: i++, title: 'On the right', icon: Icons.border_right_rounded, onTap: () => run(() => d.drop(panel, slot.id, DockZone.right))),
                MenuItemRow(index: i++, title: 'Below', icon: Icons.border_bottom_rounded, onTap: () => run(() => d.drop(panel, slot.id, DockZone.bottom))),
              ],
              MenuHeading('Move to', index: i++),
              for (final (id, label) in d.places(except: slot.id))
                MenuItemRow(index: i++, title: label, icon: Icons.open_with_rounded, onTap: () => run(() => d.move(panel, id))),
              if (hidden.isNotEmpty) ...[
                MenuHeading('Show here', index: i++),
                for (final p in hidden)
                  MenuItemRow(
                    index: i++,
                    title: p.title,
                    icon: p.icon,
                    onTap: () => run(() {
                      d.setShown(p.id, true);
                      d.move(p.id, slot.id);
                    }),
                  ),
              ],
            ],
            Staggered(index: i++, child: Divider(height: 10, color: k.edge)),
            MenuItemRow(
              index: i++,
              title: locked ? 'Unlock layout' : 'Lock layout',
              icon: locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
              onTap: () => run(d.toggleLock),
            ),
          ]),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Builder(
      builder: (anchor) => IconButton(
        tooltip: 'Panel menu',
        visualDensity: VisualDensity.compact,
        icon: Icon(Icons.menu_rounded, size: 17, color: k.muted),
        onPressed: () => _open(anchor),
      ),
    );
  }
}

/// Asks for a workspace's name; null when cancelled.
Future<String?> _askWorkspaceName(BuildContext context, String current) {
  final ctl = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Save the layout as a workspace'),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: ctl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name', hintText: 'Sunday Service'),
          onSubmitted: (v) => Navigator.pop(d, v.trim().isEmpty ? null : v.trim()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, ctl.text.trim().isEmpty ? null : ctl.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

/// DOCKS in the top bar: every panel with a tick. Untick to hide it, tick to bring it back.
/// The list drops down with an animation, its rows arriving one after another.
class DocksMenu extends StatelessWidget {
  const DocksMenu({super.key});

  static void _open(BuildContext anchor) {
    final d = DockController.to;
    showAnimatedMenu<void>(
      anchor: anchor,
      width: 320,
      builder: (context, close) => Obx(() {
        d.version.value;
        final locked = d.locked.value;
        var i = 0;
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            MenuHeading(locked ? 'Panels · layout locked' : 'Panels on the console', index: i++),
            for (final p in DockController.panels)
              MenuItemRow(
                index: i++,
                title: p.title,
                subtitle: p.description,
                icon: p.icon,
                checked: d.isShown(p.id),
                onTap: locked ? null : () => d.toggle(p.id),
              ),
            Staggered(index: i++, child: Divider(height: 10, color: Cockpit.of(context).line)),
            MenuHeading('Workspaces', index: i++),
            for (var w = 0; w < d.workspaceNames.length; w++)
              MenuItemRow(
                index: i++,
                title: d.workspaceNames[w],
                subtitle: w < 9 ? '${OutputHistory.mod}${Platform.isMacOS ? '⌥' : 'Alt+'}${w + 1}' : null,
                icon: Icons.dashboard_customize_outlined,
                checked: d.workspace.value == d.workspaceNames[w],
                onTap: locked ? null : () => d.applyWorkspace(d.workspaceNames[w]),
                trailing: IconButton(
                  tooltip: 'Delete this workspace',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline_rounded, size: 16, color: Cockpit.of(context).muted),
                  onPressed: () => d.deleteWorkspace(d.workspaceNames[w]),
                ),
              ),
            MenuItemRow(
              index: i++,
              title: d.workspace.value.isEmpty ? 'Save this layout as a workspace…' : 'Save this layout…',
              subtitle: d.workspace.value.isEmpty ? 'Sunday Service, Rehearsal, Midweek…' : 'Update "${d.workspace.value}" or save it under a new name',
              icon: Icons.save_outlined,
              onTap: () async {
                close();
                final name = await _askWorkspaceName(anchor, d.workspace.value);
                if (name != null) d.saveWorkspace(name);
              },
            ),
            Staggered(index: i++, child: Divider(height: 10, color: Cockpit.of(context).line)),
            if (!locked)
              Staggered(
                index: i++,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
                  child: Text(
                    'Tip: drag a panel\'s tab onto another panel to add it as a tab, or onto its edge to split. '
                    'Drop it on the rim of the console for a full column or row. Double-click a header to fill the console.',
                    style: TextStyle(color: Cockpit.of(context).muted, fontSize: 11, height: 1.35),
                  ),
                ),
              ),
            MenuItemRow(index: i++, title: 'Reset layout', icon: Icons.restart_alt_rounded, onTap: locked ? null : d.reset),
            MenuItemRow(
              index: i++,
              title: locked ? 'Unlock layout' : 'Lock layout',
              icon: locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
              onTap: d.toggleLock,
            ),
          ]),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = DockController.to;
    return Obx(() {
      d.version.value;
      final locked = d.locked.value;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Builder(
          builder: (anchor) => Tooltip(
            message: locked ? 'Panels (the layout is locked)' : 'Choose the panels on the console',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _open(anchor),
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
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                transitionBuilder: (c, a) => RotationTransition(turns: Tween(begin: -0.15, end: 0.0).animate(a), child: ScaleTransition(scale: a, child: c)),
                child: Icon(locked ? Icons.lock_rounded : Icons.lock_open_rounded, key: ValueKey(locked), size: 16, color: locked ? k.text : k.muted),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}
