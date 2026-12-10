import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/account.dart';
import '../controllers/presenter.dart';
import '../data/models.dart';
import '../data/slide_theme.dart';
import 'activity_log.dart';
import 'announcements.dart';
import 'giving.dart';
import 'library_db.dart';
import 'rooms.dart';
import 'sermon_archive.dart';
import 'team.dart';

/// A backup kept on the church server or in a folder.
class BackupInfo {
  const BackupInfo({required this.id, required this.label, required this.device, required this.at, required this.size, this.songs = 0, this.path = ''});

  final String id;
  final String label;
  final String device;
  final DateTime at;
  final int size;
  final int songs;

  /// In a folder: the file's path ('' = on the server).
  final String path;

  bool get local => path.isNotEmpty;
}

/// What a restore brought in.
class RestoreResult {
  int songs = 0, songsKept = 0, themes = 0, schedules = 0, sermons = 0;
  bool settings = false;

  @override
  String toString() => [
        '$songs song${songs == 1 ? '' : 's'} added${songsKept > 0 ? ' ($songsKept already here)' : ''}',
        '$themes theme${themes == 1 ? '' : 's'}',
        '$schedules saved service${schedules == 1 ? '' : 's'}',
        if (sermons > 0) '$sermons sermon${sermons == 1 ? '' : 's'}',
        if (settings) 'announcements, giving, rooms and team',
      ].join(' · ');
}

/// Backup and sync: songs, themes, saved services, sermons, announcements, giving, rooms and the
/// team, copied to the church server and/or a folder (iCloud Drive, Dropbox, Google Drive, a USB
/// stick). Restoring merges: nothing on this laptop is deleted, so two laptops can share one library
/// by backing up and pulling each other's backups.
class CloudBackup extends GetxService {
  static CloudBackup get to => Get.isRegistered<CloudBackup>() ? Get.find() : Get.put(CloudBackup(), permanent: true);

  static final _box = GetStorage();

  /// A folder backups are also written to ('' = none).
  final RxString folder = ''.obs;

  /// Back up by itself once a day (and when the app closes, if it changed).
  final RxBool auto = true.obs;
  final RxString lastBackup = ''.obs;
  final RxString status = ''.obs;
  final RxBool busy = false.obs;
  final RxList<BackupInfo> backups = <BackupInfo>[].obs;

  Timer? _daily;

  Future<CloudBackup> start() async {
    folder.value = _box.read<String>('backup_folder') ?? '';
    auto.value = _box.read<bool>('backup_auto') ?? true;
    lastBackup.value = _box.read<String>('backup_last') ?? '';
    _daily = Timer.periodic(const Duration(minutes: 30), (_) => _maybeAuto());
    Timer(const Duration(minutes: 2), _maybeAuto);
    return this;
  }

  bool get allowed => !Get.isRegistered<Account>() || Account.to.can('backup.manage');
  bool get serverReady => Get.isRegistered<Account>() && Account.to.signedIn.value && Account.to.server.value.isNotEmpty;

  void setAuto(bool v) {
    auto.value = v;
    _box.write('backup_auto', v);
  }

  Future<String?> chooseFolder() async {
    String? path;
    if (Platform.isMacOS) {
      final r = await Process.run('/usr/bin/osascript', ['-e', 'POSIX path of (choose folder with prompt "Choose a folder for SoleXpro backups (iCloud Drive, Dropbox, Google Drive or a USB stick)")']);
      if (r.exitCode == 0) path = '${r.stdout}'.trim();
    } else {
      path = await FilePicker.getDirectoryPath(dialogTitle: 'Choose a folder for SoleXpro backups');
    }
    if (path == null || path.isEmpty) return null;
    folder.value = path.replaceAll(RegExp(r'[/\\]+$'), '');
    _box.write('backup_folder', folder.value);
    return folder.value;
  }

  void clearFolder() {
    folder.value = '';
    _box.remove('backup_folder');
  }

  Future<void> _maybeAuto() async {
    if (!auto.value || busy.value) return;
    if (!serverReady && folder.value.isEmpty) return;
    final last = DateTime.tryParse(lastBackup.value);
    if (last != null && DateTime.now().difference(last).inHours < 20) return;
    await backUp(label: 'Daily backup', quiet: true);
  }

  static String _device() {
    try {
      return Platform.localHostname.replaceAll(RegExp(r'\.local$'), '');
    } catch (_) {
      return 'SoleXpro';
    }
  }

  // ------------------------------------------------------------------ making a backup

  Future<Map<String, dynamic>> collect() async {
    final p = Presenter.to;
    List<Map<String, dynamic>> schedules = const [];
    try {
      schedules = [
        for (final s in await p.savedSchedules()) {'name': s.name, 'items': [for (final i in s.items) i.toJson()]},
      ];
    } catch (_) {}
    return {
      'format': 'solexpro-backup',
      'version': 1,
      'made': DateTime.now().toIso8601String(),
      'device': _device(),
      'songs': [for (final s in p.songs) s.toRow()..remove('updated_at')],
      'themes': [for (final t in p.themes) t.toJson()],
      'schedules': schedules,
      'current': {'name': p.serviceName.value, 'items': [for (final i in p.schedule) i.toJson()]},
      'sermons': SermonArchive.to.exportJson(),
      'announcements': Announcements.to.toJson(),
      'giving': Giving.to.toJson(),
      'rooms': [for (final r in Rooms.to.rooms) r.toJson()],
      'team': Team.to.exportJson(),
    };
  }

  /// Backs up to the server (when signed in) and the chosen folder. Returns an error or null.
  Future<String?> backUp({String label = '', bool quiet = false}) async {
    if (!allowed) return 'Your role does not allow backups.';
    if (!serverReady && folder.value.isEmpty) return 'Sign in to the church server or choose a backup folder first.';
    busy.value = true;
    status.value = 'Backing up…';
    final errors = <String>[];
    try {
      final data = await collect();
      final bytes = gzip.encode(utf8.encode(jsonEncode(data)));
      final songs = (data['songs'] as List).length;
      final name = label.trim().isEmpty ? 'Backup' : label.trim();
      if (folder.value.isNotEmpty) {
        try {
          final stamp = DateTime.now().toIso8601String().substring(0, 16).replaceAll(':', '-');
          final f = File('${folder.value}${Platform.pathSeparator}solexpro-${_safe(_device())}-$stamp.solexpro-backup');
          await f.writeAsBytes(bytes, flush: true);
          await _prune();
        } catch (e) {
          errors.add('Folder: $e');
        }
      }
      if (serverReady) {
        try {
          await Account.to.api.post('/backups', {'label': name, 'device': _device(), 'songs': songs, 'data': base64Encode(bytes)});
        } catch (e) {
          errors.add('Server: $e');
        }
      }
      if (errors.length < (serverReady ? 1 : 0) + (folder.value.isNotEmpty ? 1 : 0)) {
        lastBackup.value = DateTime.now().toIso8601String();
        _box.write('backup_last', lastBackup.value);
        if (!quiet) ActivityLog.to.add('backup', '$name: $songs songs');
      }
      status.value = errors.isEmpty ? 'Backed up $songs songs · ${_kb(bytes.length)}' : errors.join(' · ');
      return errors.isEmpty ? null : errors.join('\n');
    } catch (e) {
      status.value = 'Backup failed: $e';
      return '$e';
    } finally {
      busy.value = false;
    }
  }

  /// Keeps the newest 30 backups of this computer in the folder.
  Future<void> _prune() async {
    final mine = (await _folderBackups()).where((b) => b.device == _safe(_device())).toList();
    for (final b in mine.skip(30)) {
      try {
        await File(b.path).delete();
      } catch (_) {}
    }
  }

  static String _safe(String s) => s.replaceAll(RegExp(r'[^\w\-]'), '_');
  static String _kb(int n) => n > 1 << 20 ? '${(n / (1 << 20)).toStringAsFixed(1)} MB' : '${(n / 1024).ceil()} KB';

  // ------------------------------------------------------------------ listing

  Future<List<BackupInfo>> _folderBackups() async {
    final out = <BackupInfo>[];
    if (folder.value.isEmpty) return out;
    final d = Directory(folder.value);
    if (!await d.exists()) return out;
    await for (final e in d.list()) {
      final n = e.uri.pathSegments.last;
      if (e is! File || !n.endsWith('.solexpro-backup')) continue;
      final m = RegExp(r'^solexpro-(.+)-(\d{4}-\d{2}-\d{2}T\d{2}-\d{2})\.solexpro-backup$').firstMatch(n);
      final stat = await e.stat();
      out.add(BackupInfo(
        id: n,
        label: 'Folder backup',
        device: m?.group(1) ?? '',
        at: stat.modified,
        size: stat.size,
        path: e.path,
      ));
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  Future<void> refresh() async {
    final list = <BackupInfo>[...await _folderBackups()];
    if (serverReady) {
      try {
        final r = await Account.to.api.get('/backups');
        for (final b in (r['backups'] as List? ?? const [])) {
          list.add(BackupInfo(
            id: '${b['id']}',
            label: '${b['label'] ?? 'Backup'}',
            device: '${b['device'] ?? ''}',
            at: DateTime.fromMillisecondsSinceEpoch(((b['at'] as num?)?.toInt() ?? 0) * 1000),
            size: (b['size'] as num?)?.toInt() ?? 0,
            songs: (b['songs'] as num?)?.toInt() ?? 0,
          ));
        }
      } catch (e) {
        status.value = 'Could not list the server\'s backups: $e';
      }
    }
    list.sort((a, b) => b.at.compareTo(a.at));
    backups.assignAll(list);
  }

  bool isThisComputer(BackupInfo b) => b.device == _device() || b.device == _safe(_device());

  // ------------------------------------------------------------------ restoring (merging)

  Future<Map<String, dynamic>> _read(BackupInfo b) async {
    List<int> bytes;
    if (b.local) {
      bytes = await File(b.path).readAsBytes();
    } else {
      final r = await Account.to.api.get('/backups/${b.id}');
      bytes = base64Decode('${r['data']}');
    }
    final j = jsonDecode(utf8.decode(gzip.decode(bytes))) as Map;
    if (j['format'] != 'solexpro-backup') throw Exception('This is not a SoleXpro backup.');
    return Map<String, dynamic>.from(j);
  }

  /// Brings in what [b] has that this laptop does not. [settings] also replaces announcements,
  /// giving, rooms and the team with the backup's.
  Future<RestoreResult?> restore(BackupInfo b, {bool settings = false}) async {
    if (!allowed) {
      status.value = 'Your role does not allow restoring backups.';
      return null;
    }
    busy.value = true;
    status.value = 'Restoring…';
    try {
      final j = await _read(b);
      final res = RestoreResult();
      final p = Presenter.to;

      final songs = [for (final r in (j['songs'] as List? ?? const [])) Song.fromRow(Map<String, Object?>.from(r as Map)..remove('id'))];
      if (songs.isNotEmpty) {
        final (added, kept) = await p.addSongs(songs);
        res
          ..songs = added
          ..songsKept = kept;
      }

      final names = {for (final t in p.themes) t.name.toLowerCase()};
      for (final t in (j['themes'] as List? ?? const [])) {
        final theme = SlideTheme.fromJson(Map<String, dynamic>.from(t as Map)..remove('id')); // a new id here
        if (names.contains(theme.name.toLowerCase())) continue;
        await p.saveTheme(theme);
        res.themes++;
      }

      final have = {for (final s in await p.savedSchedules()) s.name};
      final db = await LibraryDb.open();
      for (final s in (j['schedules'] as List? ?? const [])) {
        final name = '${(s as Map)['name']}';
        if (have.contains(name)) continue;
        final items = [for (final i in (s['items'] as List? ?? const [])) ScheduleItem.fromJson(Map<String, dynamic>.from(i as Map))];
        await db.saveSchedule(name, items);
        res.schedules++;
      }

      if (j['sermons'] is Map) res.sermons = SermonArchive.to.importJson(j['sermons'] as Map);

      if (settings) {
        if (j['announcements'] is Map) Announcements.to.importJson(j['announcements'] as Map);
        if (j['giving'] is Map) Giving.to.importJson(j['giving'] as Map);
        if (j['rooms'] is List && (j['rooms'] as List).isNotEmpty) {
          Rooms.to.rooms.assignAll([for (final r in j['rooms'] as List) Room.fromJson(r as Map)]);
          Rooms.to.update(Rooms.to.rooms.first); // saves
        }
        if (j['team'] is Map) Team.to.importJson(j['team'] as Map);
        res.settings = true;
      }
      ActivityLog.to.add('backup', 'Restored from ${b.device} (${b.at.toIso8601String().substring(0, 16)}): $res');
      status.value = 'Restored: $res';
      return res;
    } catch (e) {
      status.value = 'Could not restore: ${e.toString().replaceFirst('Exception: ', '')}';
      return null;
    } finally {
      busy.value = false;
    }
  }

  /// Pulls the newest backup of every other computer (keeping two laptops' libraries the same).
  Future<String> syncFromOthers() async {
    await refresh();
    final seen = <String>{};
    final parts = <String>[];
    for (final b in backups) {
      if (isThisComputer(b) || seen.contains(b.device)) continue;
      seen.add(b.device);
      final r = await restore(b);
      if (r != null) parts.add('${b.device}: ${r.songs} songs, ${r.themes} themes, ${r.schedules} services');
    }
    final msg = parts.isEmpty ? 'No backups from other computers yet.' : 'Synced · ${parts.join(' · ')}';
    status.value = msg;
    return msg;
  }

  Future<void> deleteServerBackup(BackupInfo b) async {
    if (b.local) {
      await File(b.path).delete();
    } else {
      await Account.to.api.delete('/backups/${b.id}');
    }
    backups.remove(b);
  }

  @override
  void onClose() {
    _daily?.cancel();
    super.onClose();
  }
}
