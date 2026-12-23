import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../services/collab_sync.dart';
import '../../services/operator_link.dart';
import '../../services/file_chooser.dart';
import '../../services/service_package.dart';
import '../../services/service_templates.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/models.dart';
import '../../services/library_db.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'motion_templates_dialog.dart';
import 'sermon_outline_dialog.dart';
import 'web_page_dialog.dart';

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
            case 'template':
              _fromTemplate(context);
            case 'save_template':
              _saveTemplate(context);
            case 'follow':
              CollabSync.to.setFollow(!CollabSync.to.followMain.value);
            case 'takeover':
              _confirmTakeOver(context);
            case 'web':
              WebPageDialog.open(context);
            case 'motion':
              MotionTemplatesDialog.open(context);
            case 'notes':
              SermonOutlineDialog.open(context);
            case 'pkg_save':
              _savePackage(context);
            case 'pkg_open':
              _openPackage(context);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'rename', child: Text('Rename service', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'save', child: Text('Save schedule', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'open', child: Text('Open a saved schedule…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'new', child: Text('New empty schedule', style: TextStyle(color: k.text))),
          if (p.joinedToMain)
            CheckedPopupMenuItem(
              value: 'follow',
              checked: CollabSync.to.followMain.value,
              child: Text('Use the main laptop’s schedule', style: TextStyle(color: k.text)),
            ),
          if (p.joinedToMain) PopupMenuItem(value: 'takeover', child: Text('Take over the screens…', style: TextStyle(color: k.text))),
          const PopupMenuDivider(),
          PopupMenuItem(value: 'template', child: Text('New from a template…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'save_template', child: Text('Save as a template…', style: TextStyle(color: k.text))),
          const PopupMenuDivider(),
          PopupMenuItem(value: 'notes', child: Text('Add sermon notes…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'motion', child: Text('Add a motion template…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'web', child: Text('Add a web page…', style: TextStyle(color: k.text))),
          const PopupMenuDivider(),
          PopupMenuItem(value: 'pkg_save', child: Text('Save as a service package…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'pkg_open', child: Text('Open a service package…', style: TextStyle(color: k.text))),
        ],
      ),
      child: Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            onTap: () => _rename(context),
            child: Obx(() => Text(p.serviceName.value,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 15, fontWeight: FontWeight.w700))),
          ),
          Obx(() {
            p.version.value;
            if (!CollabSync.to.following) return const SizedBox(height: 10);
            return Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Row(children: [
                Icon(Icons.groups_2_outlined, size: 14, color: k.cyan),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Shared with the main laptop: changes here change everyone’s schedule',
                      maxLines: 2, style: TextStyle(color: k.muted, fontSize: 11)),
                ),
              ]),
            );
          }),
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

  /// The whole service in one file: schedule, songs and media, for another laptop.
  static Future<void> _savePackage(BuildContext context) async {
    final p = Presenter.to;
    if (p.schedule.isEmpty) {
      p.say('The schedule is empty');
      return;
    }
    final safe = p.serviceName.value.replaceAll(RegExp(r'[^\w .\-]'), '').trim();
    final path = await FileChooser.save(
      name: '${safe.isEmpty ? 'Service' : safe}.${ServicePackage.extension}',
      bytes: Uint8List(0),
      prompt: 'Save the service package',
    );
    if (path == null || !context.mounted) return;
    final status = ValueNotifier('Starting…');
    final done = ValueNotifier<String?>(null);
    _progressDialog(context, 'Saving the service package', status, done);
    final err = await ServicePackage.export(path, progress: (m) => status.value = m);
    done.value = err.isEmpty ? 'Saved. Copy the file to the other laptop and open it there (Schedule ⋯ › Open a service package).' : err;
  }

  static Future<void> _openPackage(BuildContext context) async {
    final paths = await FileChooser.pickPaths(extensions: [ServicePackage.extension, 'zip'], prompt: 'Open a service package');
    if (paths.isEmpty || !context.mounted) return;
    final status = ValueNotifier('Starting…');
    final done = ValueNotifier<String?>(null);
    _progressDialog(context, 'Opening the service package', status, done);
    final r = await ServicePackage.open(paths.first, progress: (m) => status.value = m);
    done.value = !r.ok
        ? r.error
        : [
            'Opened: ${r.items} item${r.items == 1 ? '' : 's'}.',
            if (r.songsAdded > 0) '${r.songsAdded} song${r.songsAdded == 1 ? '' : 's'} added to the library.',
            if (r.songsKept > 0) '${r.songsKept} already in the library (the library’s copy is used).',
            if (r.media > 0) '${r.media} media file${r.media == 1 ? '' : 's'} copied.',
            if (r.missing.isNotEmpty) 'Not in the package (missing on the laptop that made it): ${r.missing.join(', ')}.',
          ].join(' ');
  }

  static void _progressDialog(BuildContext context, String title, ValueNotifier<String> status, ValueNotifier<String?> done) {
    final k = Cockpit.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (d) => ValueListenableBuilder<String?>(
        valueListenable: done,
        builder: (_, result, _) => AlertDialog(
          backgroundColor: k.panel,
          title: Text(title, style: TextStyle(color: k.text)),
          content: SizedBox(
            width: 420,
            child: result == null
                ? Row(children: [
                    const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 12),
                    Expanded(child: ValueListenableBuilder<String>(valueListenable: status, builder: (_, s, _) => Text(s, style: TextStyle(color: k.muted)))),
                  ])
                : Text(result, style: TextStyle(color: k.text)),
          ),
          actions: [if (result != null) FilledButton(onPressed: () => Navigator.pop(d), child: const Text('OK'))],
        ),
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

  /// Hands the screens over to this joined laptop, on purpose.
  static Future<void> _confirmTakeOver(BuildContext context) async {
    final k = Cockpit.of(context);
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('Take over the screens?', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 420,
          child: Text(
            'This laptop will drive the screens with the shared schedule and what is live now, and leave the main laptop. '
            'Move the projector cable to this laptop, or point the TVs and rooms to it.',
            style: TextStyle(color: k.muted),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Take over')),
        ],
      ),
    );
    if (ok == true) await CollabSync.to.takeOver();
  }

  /// Saves the schedule as a template to start from each week.
  static Future<void> _saveTemplate(BuildContext context) async {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    if (p.schedule.isEmpty) {
      p.say('Add items to the schedule first: the template keeps them.');
      return;
    }
    final base = p.serviceName.value.split(' · ').first;
    final ctl = TextEditingController(text: base);
    final name = await showSmoothDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('Save as a template', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('The ${p.schedule.length} items now in the schedule, to start each new service from.', style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(height: 10),
            TextField(
              controller: ctl,
              autofocus: true,
              style: TextStyle(color: k.text),
              decoration: const InputDecoration(labelText: 'Template name', hintText: 'Sunday Service'),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) ServiceTemplates.to.saveCurrent(name);
  }

  /// Starts a new schedule from a template.
  static Future<void> _fromTemplate(BuildContext context) async {
    final k = Cockpit.of(context);
    final t = ServiceTemplates.to;
    final chosen = await showSmoothDialog<ServiceTemplate>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('New from a template', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 420,
          height: 360,
          child: Obx(() {
            final list = t.templates.toList();
            final mainList = CollabSync.to.following ? CollabSync.to.mainTemplates.toList() : const <String>[];
            if (mainList.isNotEmpty) {
              return ListView(children: [
                Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('On the main laptop', style: TextStyle(color: k.muted, fontSize: 12))),
                for (final name in mainList)
                  ListTile(
                    leading: Icon(Icons.view_agenda_outlined, color: k.cyan),
                    title: Text(name, style: TextStyle(color: k.text)),
                    subtitle: Text('Starts a new service for everyone', style: TextStyle(color: k.muted)),
                    onTap: () {
                      OperatorLink.to.command('template.start', {'name': name});
                      Navigator.pop(ctx);
                    },
                  ),
              ]);
            }
            if (list.isEmpty) {
              return Center(
                child: Text('No templates yet. Build a schedule, then use “Save as a template…”.', textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
              );
            }
            return ListView(children: [
              for (final x in list)
                ListTile(
                  leading: Icon(Icons.view_agenda_outlined, color: k.muted),
                  title: Text(x.name, style: TextStyle(color: k.text)),
                  subtitle: Text(
                    '${x.items.length} items · ${x.items.take(4).map((i) => i.title).join(', ')}${x.items.length > 4 ? '…' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: k.muted),
                  ),
                  onTap: () => Navigator.pop(ctx, x),
                  trailing: IconButton(tooltip: 'Delete the template', icon: Icon(Icons.delete_outline_rounded, color: k.red), onPressed: () => t.delete(x)),
                ),
            ]);
          }),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
    if (chosen != null) t.start(chosen);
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
      ScheduleKind.media => k.amber,
      ScheduleKind.presentation => k.text,
    };
    final border = w.live ? k.red : (w.selected ? k.brand : (k.apple ? Colors.transparent : k.edge));
    final bg = w.live
        ? k.red.withValues(alpha: 0.10)
        : w.selected
            ? k.cyan.withValues(alpha: 0.10)
            : (_hover ? k.chip : Colors.transparent);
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
              // Who else has this item in their preview (other laptops working on the service).
              for (final name in CollabSync.to.previewing(w.item.id).take(3))
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Tooltip(message: '$name is looking at this', child: CTag(name.length > 10 ? '${name.substring(0, 9)}…' : name, color: k.cyan, outline: true)),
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
