import 'dart:convert';
import 'dart:io';

import '../controllers/presenter.dart';
import '../data/models.dart';
import 'band_view.dart';
import 'crash_log.dart';
import 'library_db.dart';
import 'media_store.dart';

/// What opening a package did.
class PackageResult {
  const PackageResult({this.items = 0, this.songsAdded = 0, this.songsKept = 0, this.media = 0, this.missing = const [], this.error = ''});

  final int items, songsAdded, songsKept, media;

  /// Media the package did not carry (they show black).
  final List<String> missing;
  final String error;

  bool get ok => error.isEmpty;
}

/// A service package (.xproservice): the whole service in one file, for a guest operator, another
/// campus or the backup laptop. It holds the schedule, every song in it (with chords, translations and
/// keys), today's keys, and every picture, video and slide deck it uses. Opening one on another laptop
/// adds the songs it lacks, copies the media into its library and opens the schedule.
///
/// The file is a zip (made and opened with the system's own `tar`, on Mac and on Windows 10 and later).
class ServicePackage {
  ServicePackage._();

  static const extension = 'xproservice';
  static const _format = 1;

  static Map<String, dynamic> _songJson(Song s) => {
        'id': s.id,
        'title': s.title,
        'author': s.author,
        'year': s.year,
        'copyright': s.copyright,
        'sections': [for (final x in s.sections) x.toJson()],
        'arrangement': s.arrangement,
        'meta': s.meta,
      };

  static Song _songFrom(Map<String, dynamic> j) => Song(
        title: '${j['title'] ?? ''}',
        author: '${j['author'] ?? ''}',
        year: '${j['year'] ?? ''}',
        copyright: '${j['copyright'] ?? ''}',
        sections: [for (final x in (j['sections'] as List? ?? const [])) SongSection.fromJson(Map<String, dynamic>.from(x as Map))],
        arrangement: [for (final a in (j['arrangement'] as List? ?? const [])) '$a'],
        meta: Map<String, dynamic>.from(j['meta'] as Map? ?? const {}),
      );

  static String _songKey(String title, String author) => '${title.trim().toLowerCase()}|${author.trim().toLowerCase()}';

  /// The media files the schedule uses: pictures and videos by name, and whole deck folders (pres_…/).
  static Set<String> mediaOf(List<ScheduleItem> items, List<SlideData> Function(ScheduleItem) slidesOf, {String background = ''}) {
    final out = <String>{};
    void add(String rel) {
      if (rel.isEmpty || !MediaStore.isSafe(rel)) return;
      out.add(rel.contains('/') ? '${rel.split('/').first}/' : rel); // a deck: its whole folder
    }

    for (final item in items) {
      for (final s in [...item.slides, ...slidesOf(item)]) {
        if (s.hasMedia) add(s.media);
      }
    }
    add(background);
    return out;
  }

  static Future<void> _copyDir(Directory from, Directory to) async {
    await to.create(recursive: true);
    await for (final e in from.list(recursive: true, followLinks: false)) {
      final rel = e.path.substring(from.path.length + 1);
      final dest = '${to.path}${Platform.pathSeparator}$rel';
      if (e is Directory) {
        await Directory(dest).create(recursive: true);
      } else if (e is File) {
        await File(dest).parent.create(recursive: true);
        await e.copy(dest);
      }
    }
  }

  static Future<ProcessResult> _tar(List<String> args) =>
      Process.run(Platform.isWindows ? 'tar.exe' : (File('/usr/bin/tar').existsSync() ? '/usr/bin/tar' : 'tar'), args);

  /// Writes the current service to [path]. Returns an error message, or '' when done.
  static Future<String> export(String path, {void Function(String)? progress}) async {
    final p = Presenter.to;
    await MediaStore.init();
    final tmp = await Directory.systemTemp.createTemp('xpro_pkg_');
    try {
      progress?.call('Collecting the songs…');
      final items = p.schedule.toList();
      final songIds = {for (final i in items) if (i.kind == ScheduleKind.song && i.songId != null) i.songId!};
      final songs = [for (final s in p.songs) if (songIds.contains(s.id)) s];
      final keys = <String, String>{
        for (final i in items)
          if (BandView.to.todayKeys[i.id] case final k?) i.id: k,
      };
      final media = mediaOf(items, p.slidesOf);
      final mediaDir = Directory('${tmp.path}${Platform.pathSeparator}media');
      await mediaDir.create();
      var copied = 0;
      final missing = <String>[];
      for (final rel in media) {
        progress?.call('Copying media… ${++copied} of ${media.length}');
        if (rel.endsWith('/')) {
          final d = Directory(MediaStore.pathOf(rel.substring(0, rel.length - 1)));
          if (await d.exists()) {
            await _copyDir(d, Directory('${mediaDir.path}${Platform.pathSeparator}${rel.substring(0, rel.length - 1)}'));
          } else {
            missing.add(rel);
          }
        } else {
          final f = MediaStore.fileOf(rel);
          if (await f.exists()) {
            await f.copy('${mediaDir.path}${Platform.pathSeparator}$rel');
          } else {
            missing.add(rel);
          }
        }
      }
      final manifest = {
        'format': _format,
        'app': 'SoleXpro',
        'made': DateTime.now().toIso8601String(),
        'name': p.serviceName.value,
        'items': [for (final i in items) i.toJson()],
        'songs': [for (final s in songs) _songJson(s)],
        'todayKeys': keys,
        'missing': missing,
      };
      await File('${tmp.path}${Platform.pathSeparator}service.json').writeAsString(const JsonEncoder.withIndent(' ').convert(manifest));
      progress?.call('Packing…');
      final out = File(path);
      if (await out.exists()) await out.delete();
      final r = await _tar(['--format', 'zip', '-cf', path, '-C', tmp.path, 'service.json', 'media']);
      if (r.exitCode != 0 || !await out.exists()) return 'Could not pack the file: ${'${r.stderr}'.trim()}';
      final mb = (await out.length()) / (1024 * 1024);
      CrashLog.note('Service package saved: ${items.length} items, ${songs.length} songs, ${media.length} media, ${mb.toStringAsFixed(1)} MB');
      return '';
    } catch (e) {
      return 'Could not save the package: $e';
    } finally {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Opens a package: adds the songs this laptop lacks, copies the media, opens the schedule.
  static Future<PackageResult> open(String path, {void Function(String)? progress}) async {
    final p = Presenter.to;
    if (!p.may('schedule.edit', 'opening a service package')) return const PackageResult(error: 'Not allowed');
    await MediaStore.init();
    final tmp = await Directory.systemTemp.createTemp('xpro_pkg_');
    try {
      progress?.call('Unpacking…');
      final r = await _tar(['-xf', path, '-C', tmp.path]);
      final manifestFile = File('${tmp.path}${Platform.pathSeparator}service.json');
      if (r.exitCode != 0 || !await manifestFile.exists()) {
        return PackageResult(error: 'This is not a SoleXpro service package (${'${r.stderr}'.trim().split('\n').first})');
      }
      final m = jsonDecode(await manifestFile.readAsString()) as Map<String, dynamic>;
      if ((m['format'] as num? ?? 0) > _format) return const PackageResult(error: 'This package was made by a newer SoleXpro: update this laptop first.');

      // 1. Media: copied in where the library does not already have the same file.
      progress?.call('Copying media…');
      var media = 0;
      final from = Directory('${tmp.path}${Platform.pathSeparator}media');
      if (await from.exists()) {
        await for (final e in from.list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final rel = e.path.substring(from.path.length + 1).split(Platform.pathSeparator).join('/');
          if (!MediaStore.isSafe(rel)) continue;
          final dest = MediaStore.fileOf(rel);
          if (await dest.exists() && await dest.length() == await e.length()) continue;
          await dest.parent.create(recursive: true);
          await e.copy(dest.path);
          media++;
        }
      }
      await p.refreshMedia();

      // 2. Songs: the library's own copy when it has the song (same title and author), else added.
      progress?.call('Adding songs…');
      final packed = [for (final s in (m['songs'] as List? ?? const [])) Map<String, dynamic>.from(s as Map)];
      final newSongs = <Song>[];
      for (final j in packed) {
        final key = _songKey('${j['title']}', '${j['author']}');
        if (!p.songs.any((s) => _songKey(s.title, s.author) == key)) newSongs.add(_songFrom(j));
      }
      final (added, _) = newSongs.isEmpty ? (0, 0) : await p.addSongs(newSongs);
      // The package's song ids → this library's ids.
      final idMap = <int, int>{};
      for (final j in packed) {
        final old = (j['id'] as num?)?.toInt();
        final key = _songKey('${j['title']}', '${j['author']}');
        final here = p.songs.firstWhereOrNull((s) => _songKey(s.title, s.author) == key);
        if (old != null && here?.id != null) idMap[old] = here!.id!;
      }

      // 3. The schedule, with today's keys.
      final items = <ScheduleItem>[];
      for (final raw in (m['items'] as List? ?? const [])) {
        final j = Map<String, dynamic>.from(raw as Map);
        final old = (j['songId'] as num?)?.toInt();
        if (old != null) j['songId'] = idMap[old] ?? old;
        j['themeId'] = null; // themes belong to each laptop
        items.add(ScheduleItem.fromJson(j));
      }
      final name = '${m['name'] ?? 'Service'}';
      p.openSchedule(SavedSchedule(id: 0, name: name, items: items, updatedAt: DateTime.now()));
      final keys = Map<String, dynamic>.from(m['todayKeys'] as Map? ?? const {});
      for (final e in keys.entries) {
        final item = items.firstWhereOrNull((i) => i.id == e.key);
        if (item != null) BandView.to.setTodayKey(item, '${e.value}');
      }
      final missing = [for (final x in (m['missing'] as List? ?? const [])) '$x'];
      CrashLog.note('Service package opened: ${items.length} items, $added songs added, $media media');
      return PackageResult(items: items.length, songsAdded: added, songsKept: packed.length - added, media: media, missing: missing);
    } catch (e) {
      return PackageResult(error: 'Could not open the package: $e');
    } finally {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    }
  }
}

extension<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final x in this) {
      if (test(x)) return x;
    }
    return null;
  }
}
