import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as native;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/hymns.dart';
import '../data/models.dart';
import '../data/slide_theme.dart';

/// A saved service schedule ("Sunday Celebration Service · 6 Dec").
class SavedSchedule {
  const SavedSchedule({required this.id, required this.name, required this.items, required this.updatedAt});

  final int id;
  final String name;
  final List<ScheduleItem> items;
  final DateTime updatedAt;
}

/// The library on the laptop (SQLite): songs and saved schedules.
/// macOS uses the built-in SQLite; Windows and Linux use the FFI version.
class LibraryDb {
  LibraryDb._(this._db, this.path);

  final Database _db;
  final String path;

  static LibraryDb? _instance;
  static LibraryDb get instance => _instance!;

  static Future<LibraryDb> open() async {
    if (_instance != null) return _instance!;
    final DatabaseFactory factory;
    if (Platform.isMacOS || Platform.isIOS || Platform.isAndroid) {
      factory = native.databaseFactory;
    } else {
      sqfliteFfiInit();
      factory = databaseFactoryFfi;
    }
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final path = '${dir.path}${Platform.pathSeparator}soledayo_prox.db';
    final db = await factory.openDatabase(path, options: OpenDatabaseOptions(version: 2, onCreate: _create, onUpgrade: _upgrade));
    return _instance = LibraryDb._(db, path);
  }

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE songs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        author TEXT NOT NULL DEFAULT '',
        year TEXT NOT NULL DEFAULT '',
        copyright TEXT NOT NULL DEFAULT '',
        lyrics TEXT NOT NULL DEFAULT '[]',
        arrangement TEXT NOT NULL DEFAULT '[]',
        meta TEXT NOT NULL DEFAULT '{}',
        updated_at INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('''
      CREATE TABLE schedules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        items TEXT NOT NULL DEFAULT '[]',
        updated_at INTEGER NOT NULL DEFAULT 0
      )''');
    await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    await _createUsage(db);
    // A new library starts with the public-domain hymns.
    for (final s in BuiltInHymns.all) {
      await db.insert('songs', s.toRow());
    }
  }

  /// Version 2: songs keep a key, tempo, CCLI number and chord charts (meta).
  static Future<void> _upgrade(Database db, int from, int to) async {
    if (from < 2) {
      try {
        await db.execute("ALTER TABLE songs ADD COLUMN meta TEXT NOT NULL DEFAULT '{}'");
      } catch (_) {} // already there
      await _createUsage(db);
    }
  }

  /// Song reports: each time a song was put up in a service.
  static Future<void> _createUsage(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS song_usage (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        song_id INTEGER,
        title TEXT NOT NULL,
        author TEXT NOT NULL DEFAULT '',
        ccli TEXT NOT NULL DEFAULT '',
        copyright TEXT NOT NULL DEFAULT '',
        service TEXT NOT NULL DEFAULT '',
        streamed INTEGER NOT NULL DEFAULT 0,
        at INTEGER NOT NULL
      )''');
    await db.execute('CREATE INDEX IF NOT EXISTS song_usage_at ON song_usage (at)');
  }

  // ---- song reports ----

  Future<void> addUsage(Map<String, Object?> row) => _db.insert('song_usage', row);

  Future<List<Map<String, Object?>>> usage(DateTime from, DateTime to) =>
      _db.query('song_usage', where: 'at >= ? AND at < ?', whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch], orderBy: 'at');

  /// The last time [title] was recorded (to count a song once per service).
  Future<int?> lastUsage(String title) async {
    final r = await _db.query('song_usage', columns: ['at'], where: 'title = ?', whereArgs: [title], orderBy: 'at DESC', limit: 1);
    return r.isEmpty ? null : r.first['at'] as int?;
  }

  // ---- songs ----

  Future<List<Song>> songs() async {
    final rows = await _db.query('songs', orderBy: 'title COLLATE NOCASE');
    return rows.map(Song.fromRow).toList();
  }

  /// Saves [song] (new if it has no id) and returns it with its id.
  Future<Song> saveSong(Song song) async {
    if (song.id == null) {
      final id = await _db.insert('songs', song.toRow());
      return song.copyWith(id: id);
    }
    await _db.update('songs', song.toRow(), where: 'id = ?', whereArgs: [song.id]);
    return song;
  }

  Future<void> deleteSong(int id) => _db.delete('songs', where: 'id = ?', whereArgs: [id]);

  // ---- schedules ----

  Future<List<SavedSchedule>> schedules() async {
    final rows = await _db.query('schedules', orderBy: 'updated_at DESC');
    return rows.map((r) {
      List<ScheduleItem> items;
      try {
        items = ((jsonDecode(r['items'] as String? ?? '[]') as List?) ?? const [])
            .map((e) => ScheduleItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {
        items = [];
      }
      return SavedSchedule(
        id: r['id'] as int,
        name: r['name'] as String? ?? '',
        items: items,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int? ?? 0),
      );
    }).toList();
  }

  /// Saves under [name]; a schedule with the same name is replaced. Returns its id.
  Future<int> saveSchedule(String name, List<ScheduleItem> items) async {
    final row = {
      'name': name,
      'items': jsonEncode(items.map((i) => i.toJson()).toList()),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    };
    final existing = await _db.query('schedules', columns: ['id'], where: 'name = ?', whereArgs: [name], limit: 1);
    if (existing.isNotEmpty) {
      final id = existing.first['id'] as int;
      await _db.update('schedules', row, where: 'id = ?', whereArgs: [id]);
      return id;
    }
    return _db.insert('schedules', row);
  }

  Future<void> deleteSchedule(int id) => _db.delete('schedules', where: 'id = ?', whereArgs: [id]);

  // ---- themes (kept as one JSON list in settings) ----

  /// The slide themes; a new library starts with the built-in ones (ids 1, 2, 3…).
  Future<List<SlideTheme>> themes() async {
    final raw = await setting('themes');
    if (raw != null) {
      try {
        final list = (jsonDecode(raw) as List).map((e) => SlideTheme.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        if (list.isNotEmpty) return list;
      } catch (_) {}
    }
    final seeded = [for (var i = 0; i < SlideTheme.builtIn.length; i++) SlideTheme.builtIn[i].copyWith(id: i + 1)];
    await saveThemes(seeded);
    return seeded;
  }

  Future<void> saveThemes(List<SlideTheme> list) => setSetting('themes', jsonEncode(list.map((t) => t.toJson()).toList()));

  // ---- settings ----

  Future<String?> setting(String key) async {
    final rows = await _db.query('settings', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) =>
      _db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
}
