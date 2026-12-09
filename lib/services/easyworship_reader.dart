import 'dart:io';

import 'package:sqflite/sqflite.dart' as native;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/easyworship_import.dart';
import '../data/models.dart';

/// Reads an EasyWorship 6 / 7 song library: Songs.db (titles, authors, copyright) and
/// SongWords.db (the lyrics). Found in EasyWorship's profile folder, e.g.
/// Documents\Softouch\Easyworship\Default\v6.1\Databases\Data.
class EasyWorshipReader {
  EasyWorshipReader._();

  static DatabaseFactory get _factory {
    if (Platform.isMacOS || Platform.isIOS || Platform.isAndroid) return native.databaseFactory;
    sqfliteFfiInit();
    return databaseFactoryFfi;
  }

  /// Works out which chosen file is which; finds SongWords.db next to Songs.db when only one was chosen.
  static (String?, String?) pair(List<String> paths) {
    String? songs, words;
    for (final p in paths) {
      final n = p.split(RegExp(r'[/\\]')).last.toLowerCase();
      if (n.contains('word')) {
        words = p;
      } else if (n.contains('song')) {
        songs = p;
      }
    }
    final sep = Platform.pathSeparator;
    String sibling(String p, String name) => '${p.substring(0, p.lastIndexOf(RegExp(r'[/\\]')))}$sep$name';
    if (songs != null && words == null && File(sibling(songs, 'SongWords.db')).existsSync()) words = sibling(songs, 'SongWords.db');
    if (words != null && songs == null && File(sibling(words, 'Songs.db')).existsSync()) songs = sibling(words, 'Songs.db');
    return (songs, words);
  }

  static Future<List<Song>> read(String songsDb, String wordsDb) async {
    final f = _factory;
    // Copies, so EasyWorship's own files are never changed or locked.
    final tmp = await Directory.systemTemp.createTemp('ew_import_');
    final s = await File(songsDb).copy('${tmp.path}/Songs.db');
    final w = await File(wordsDb).copy('${tmp.path}/SongWords.db');
    final sdb = await f.openDatabase(s.path, options: OpenDatabaseOptions(readOnly: true));
    final wdb = await f.openDatabase(w.path, options: OpenDatabaseOptions(readOnly: true));
    try {
      final songRows = await sdb.rawQuery('SELECT rowid AS _id, * FROM song');
      final wordRows = await wdb.rawQuery('SELECT song_id, words FROM word');
      final words = <int, String>{};
      for (final r in wordRows) {
        final id = (r['song_id'] as num?)?.toInt();
        if (id != null) words[id] = '${r['words'] ?? ''}';
      }
      String str(Map<String, Object?> r, String k) => '${r[k] ?? ''}'.trim();
      final out = <Song>[];
      for (final r in songRows) {
        final id = (r['_id'] as num?)?.toInt() ?? (r['rowid'] as num?)?.toInt();
        final text = id == null ? null : words[id];
        if (text == null) continue;
        final song = EasyWorshipImport.song(title: str(r, 'title'), author: str(r, 'author'), copyright: str(r, 'copyright'), words: text);
        if (song != null) out.add(song);
      }
      return out;
    } finally {
      await sdb.close();
      await wdb.close();
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    }
  }
}
