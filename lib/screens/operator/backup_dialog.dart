import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/cloud_backup.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'church_kit.dart';

/// Backup & sync: the library copied to the church server and/or a synced folder, restored by
/// merging, and pulled from the church's other computers.
class BackupDialog extends StatefulWidget {
  const BackupDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const BackupDialog());

  @override
  State<BackupDialog> createState() => _BackupDialogState();
}

class _BackupDialogState extends State<BackupDialog> {
  final b = CloudBackup.to;

  @override
  void initState() {
    super.initState();
    b.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return ChurchDialog(
      icon: CupertinoIcons.cloud_upload_fill,
      color: ChurchColors.backup,
      title: 'Backup & sync',
      subtitle: 'Songs, themes, saved services, sermons and settings: kept safe and shared between your computers',
      width: 860,
      actions: [
        Obx(() => CButton('Sync from my other computers', icon: CupertinoIcons.arrow_2_circlepath, onPressed: b.busy.value ? null : b.syncFromOthers)),
        Obx(() => CButton(b.busy.value ? 'Working…' : 'Back up now', icon: CupertinoIcons.cloud_upload, filled: true, color: ChurchColors.backup, onPressed: b.busy.value
            ? null
            : () async {
                await b.backUp(label: 'Backup');
                await b.refresh();
              })),
      ],
      child: Obx(() {
        final last = DateTime.tryParse(b.lastBackup.value);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: _Where(
                icon: CupertinoIcons.cloud_fill,
                title: 'Church server',
                on: b.serverReady,
                detail: b.serverReady ? 'Signed in: backups go to your church server' : 'Sign in under Settings › Church account to back up online',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Where(
                icon: CupertinoIcons.folder_fill,
                title: 'Folder',
                on: b.folder.value.isNotEmpty,
                detail: b.folder.value.isEmpty ? 'iCloud Drive, Dropbox, Google Drive or a USB stick' : b.folder.value,
                action: Row(mainAxisSize: MainAxisSize.min, children: [
                  TextButton(onPressed: b.chooseFolder, child: Text(b.folder.value.isEmpty ? 'Choose…' : 'Change', style: const TextStyle(color: ChurchColors.backup))),
                  if (b.folder.value.isNotEmpty) TextButton(onPressed: b.clearFolder, child: Text('Stop', style: TextStyle(color: k.muted))),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Switch(value: b.auto.value, activeThumbColor: ChurchColors.backup, onChanged: b.setAuto),
            Expanded(child: Text('Back up by itself every day', style: TextStyle(color: k.text))),
            Text(last == null ? 'Never backed up' : 'Last backup ${churchWhen(last)}', style: TextStyle(color: last == null ? k.amber : k.green, fontSize: 12.5)),
          ]),
          if (b.status.value.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(b.status.value, style: TextStyle(color: k.muted, fontSize: 12.5))),
          ChurchHead('Backups', trailing: IconButton(onPressed: b.refresh, icon: Icon(CupertinoIcons.refresh, size: 16, color: k.muted), tooltip: 'Refresh')),
          if (b.backups.isEmpty) Text('No backups yet.', style: TextStyle(color: k.muted)),
          for (final x in b.backups.take(40))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ChurchCard(
                color: ChurchColors.backup,
                selected: !b.isThisComputer(x),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  Icon(x.local ? CupertinoIcons.folder : CupertinoIcons.cloud, size: 18, color: ChurchColors.backup),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${x.device}${b.isThisComputer(x) ? ' (this computer)' : ''} · ${churchWhen(x.at)}',
                          style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13)),
                      Text([x.label, if (x.songs > 0) '${x.songs} songs', _size(x.size)].join(' · '), style: TextStyle(color: k.muted, fontSize: 12)),
                    ]),
                  ),
                  TextButton(onPressed: b.busy.value ? null : () => _restore(x), child: const Text('Restore', style: TextStyle(color: ChurchColors.backup))),
                  IconButton(
                    tooltip: 'Delete this backup',
                    onPressed: () => b.deleteServerBackup(x),
                    icon: Icon(CupertinoIcons.trash, size: 15, color: k.muted),
                  ),
                ]),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'Restoring adds what this computer does not have (songs, themes, saved services, sermons); nothing here is deleted. '
            'Pictures and videos are not in the backup: copy the media folder for those.',
            style: TextStyle(color: k.muted, fontSize: 11.5),
          ),
        ]);
      }),
    );
  }

  static String _size(int n) => n > 1 << 20 ? '${(n / (1 << 20)).toStringAsFixed(1)} MB' : '${(n / 1024).ceil()} KB';

  Future<void> _restore(BackupInfo x) async {
    final settings = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) {
        final k = Cockpit.of(ctx);
        return AlertDialog(
          backgroundColor: k.panel,
          title: Text('Restore from ${x.device}?', style: TextStyle(color: k.text)),
          content: SizedBox(
            width: 460,
            child: Text(
              'Songs, themes, saved services and sermons this computer does not have are added. '
              'You can also take the announcements, giving slide, rooms and team from the backup (they replace the ones here).',
              style: TextStyle(color: k.muted),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add library + replace settings')),
            FilledButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Add the library')),
          ],
        );
      },
    );
    if (settings == null) return;
    await b.restore(x, settings: settings);
  }
}

class _Where extends StatelessWidget {
  const _Where({required this.icon, required this.title, required this.on, required this.detail, this.action});

  final IconData icon;
  final String title;
  final bool on;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return ChurchCard(
      color: ChurchColors.backup,
      selected: on,
      child: Row(children: [
        Icon(icon, color: on ? ChurchColors.backup : k.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(title, style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              Icon(on ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle, size: 14, color: on ? k.green : k.muted),
            ]),
            Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
          ]),
        ),
        ?action,
      ]),
    );
  }
}
