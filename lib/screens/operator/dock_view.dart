import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/dock.dart';
import '../../core/cockpit.dart';
import '../../widgets/animated_menu.dart';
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
      decoration: BoxDecoration(
        color: k.panel,
        borderRadius: BorderRadius.circular(k.apple ? 12 : 10),
        border: Border.all(color: k.apple && !k.isDark ? Colors.transparent : k.line),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: k.isDark ? 0.28 : 0.06), blurRadius: 14, offset: const Offset(0, 4))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 38,
          padding: const EdgeInsets.only(left: 10, right: 4),
          decoration: BoxDecoration(
            // A faint sheen on the header, so each panel reads as a card.
            gradient: LinearGradient(
              colors: [Color.lerp(k.panel, k.text, k.isDark ? 0.035 : 0.015)!, k.panel],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            border: Border(bottom: BorderSide(color: slot.collapsed ? Colors.transparent : k.line)),
          ),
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
      child: SizedBox(
        height: 38,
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
  }
}

/// ☰ beside the tabs: hide this panel, move it to another place, or show another panel here.
class _PanelMenu extends StatelessWidget {
  const _PanelMenu({required this.slot, required this.panel});

  final DockSlot slot;
  final String panel;

  void _open(BuildContext anchor) {
    final d = DockController.to;
    final title = DockController.info(panel).title;
    showAnimatedMenu<void>(
      anchor: anchor,
      width: 260,
      alignRight: true,
      builder: (context, close) {
        final locked = d.locked.value;
        final hidden = [for (final p in DockController.panels) if (!d.isShown(p.id)) p];
        final k = Cockpit.of(context);
        var i = 0;
        void run(VoidCallback f) {
          close();
          f();
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            MenuHeading(title, index: i++),
            MenuItemRow(index: i++, title: 'Hide $title', icon: Icons.visibility_off_outlined, onTap: locked ? null : () => run(() => d.setShown(panel, false))),
            if (!locked) ...[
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
            Staggered(index: i++, child: Divider(height: 10, color: k.line)),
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
