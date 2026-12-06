import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/models.dart';
import '../../services/library_db.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';

/// Middle column: tonight's service, in order. Drag to reorder; click to view; double-click to go live.
class SchedulePanel extends StatelessWidget {
  const SchedulePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return CPanel(
      title: 'Service schedule',
      trailing: PopupMenuButton<String>(
        tooltip: 'Schedule',
        color: k.panel,
        icon: Icon(Icons.more_horiz_rounded, color: k.muted, size: 20),
        onSelected: (v) {
          switch (v) {
            case 'rename':
              _rename(context);
            case 'save':
              p.saveScheduleToLibrary();
            case 'open':
              _open(context);
            case 'new':
              p.newSchedule();
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'rename', child: Text('Rename service', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'save', child: Text('Save schedule', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'open', child: Text('Open a saved schedule…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'new', child: Text('New empty schedule', style: TextStyle(color: k.text))),
        ],
      ),
      child: Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            onTap: () => _rename(context),
            child: Obx(() => Text(p.serviceName.value,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 15, fontWeight: FontWeight.w700))),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Obx(() {
              p.version.value;
              final items = p.schedule.toList();
              if (items.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Add songs, scriptures, pictures, videos and presentations from the library.',
                        textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
                  ),
                );
              }
              return ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: items.length,
                onReorder: p.moveScheduleItem,
                proxyDecorator: (child, _, __) => Material(color: Colors.transparent, elevation: 6, child: child),
                itemBuilder: (_, i) => _ScheduleRow(
                  key: ValueKey(items[i].id),
                  index: i,
                  item: items[i],
                  live: p.liveItemIndex.value == i,
                  selected: p.showingIndex.value == i,
                ),
              );
            }),
          ),
          const SizedBox(height: 6),
          Text('Drag ⠿ to reorder · double-click to go live', textAlign: TextAlign.center, style: AppFonts.label(k.muted, size: 10)),
        ]),
      ),
    );
  }

  static Future<void> _rename(BuildContext context) async {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final ctl = TextEditingController(text: p.serviceName.value);
    final name = await showSmoothDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('Service name', style: TextStyle(color: k.text)),
        content: TextField(controller: ctl, autofocus: true, style: TextStyle(color: k.text), onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('OK')),
        ],
      ),
    );
    ctl.dispose();
    if (name != null) p.renameService(name);
  }

  static Future<void> _open(BuildContext context) async {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final list = await p.savedSchedules();
    if (!context.mounted) return;
    final chosen = await showSmoothDialog<SavedSchedule>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('Saved schedules', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 420,
          height: 380,
          child: list.isEmpty
              ? Center(child: Text('Nothing saved yet. Use “Save schedule”.', style: TextStyle(color: k.muted)))
              : ListView(children: [
                  for (final s in list)
                    ListTile(
                      title: Text(s.name, style: TextStyle(color: k.text)),
                      subtitle: Text(
                          '${s.items.length} items · ${s.updatedAt.day}/${s.updatedAt.month}/${s.updatedAt.year}',
                          style: TextStyle(color: k.muted)),
                      onTap: () => Navigator.pop(ctx, s),
                      trailing: IconButton(
                        tooltip: 'Delete',
                        icon: Icon(Icons.delete_outline_rounded, color: k.red),
                        onPressed: () async {
                          await p.deleteSavedSchedule(s);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      ),
                    ),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
    if (chosen != null) p.openSchedule(chosen);
  }
}

class _ScheduleRow extends StatefulWidget {
  const _ScheduleRow({super.key, required this.index, required this.item, required this.live, required this.selected});

  final int index;
  final ScheduleItem item;
  final bool live;
  final bool selected;

  @override
  State<_ScheduleRow> createState() => _ScheduleRowState();
}

class _ScheduleRowState extends State<_ScheduleRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final w = widget;
    final tagColor = switch (w.item.kind) {
      ScheduleKind.song => k.cyan,
      ScheduleKind.scripture => k.green,
      ScheduleKind.media => const Color(0xFFFF9F7A),
      ScheduleKind.presentation => const Color(0xFFB98CFF),
    };
    final border = w.live ? k.red : (w.selected ? k.cyan : (k.apple ? Colors.transparent : k.line));
    final bg = w.live
        ? k.red.withValues(alpha: 0.10)
        : w.selected
            ? k.cyan.withValues(alpha: 0.10)
            : (_hover ? k.bezel : Colors.transparent);
    return Appear(
      offset: 8,
      child: Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => p.selectScheduleItem(w.index),
          onDoubleTap: () => p.goLiveScheduleItem(w.index),
          child: Pressable(
            child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(k.apple ? 10 : 8), border: Border.all(color: border)),
            child: Row(children: [
              ReorderableDragStartListener(
                index: w.index,
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.drag_indicator_rounded, size: 18, color: k.muted)),
                ),
              ),
              SizedBox(width: 58, child: CTag(w.item.kind.tag, color: tagColor, outline: true)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(w.item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: w.live ? k.red : k.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  if (w.item.subtitle.isNotEmpty)
                    Text(w.item.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11.5)),
                ]),
              ),
              if (w.live) Padding(padding: const EdgeInsets.only(right: 4), child: CTag('LIVE', color: k.red)),
              AnimatedOpacity(
                opacity: _hover ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: IconButton(
                  tooltip: 'Remove from schedule',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close_rounded, size: 18, color: k.muted),
                  onPressed: () => p.removeFromSchedule(w.index),
                ),
              ),
            ]),
          ),
          ),
        ),
      ),
      ),
    );
  }
}
