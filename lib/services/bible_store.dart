import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/bible_import.dart';

/// A Bible version the operator can choose: the built-in KJV, or one added from a file.
class BibleVersion {
  const BibleVersion({required this.abbr, required this.name, this.copyright = '', this.builtIn = false});

  final String abbr;
  final String name;
  final String copyright;
  final bool builtIn;

  static const kjv = BibleVersion(abbr: 'KJV', name: 'King James Version', copyright: 'Public domain', builtIn: true);

  Map<String, dynamic> toJson() => {'abbr': abbr, 'name': name, 'copyright': copyright};

  static BibleVersion fromJson(Map m) =>
      BibleVersion(abbr: '${m['abbr']}', name: '${m['name'] ?? m['abbr']}', copyright: '${m['copyright'] ?? ''}');
}

/// Added Bible versions, kept in the app's support folder (bibles/<ABBR>.json plus a small index).
class BibleStore {
  BibleStore._();

  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}bibles');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> _index() async => File('${(await _dir()).path}${Platform.pathSeparator}index.json');

  static Future<File> _file(String abbr) async => File('${(await _dir()).path}${Platform.pathSeparator}${_safe(abbr)}.json');

  static String _safe(String abbr) => abbr.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '_');

  /// The added versions (not including the built-in KJV).
  static Future<List<BibleVersion>> list() async {
    try {
      final f = await _index();
      if (!await f.exists()) return const [];
      final list = jsonDecode(await f.readAsString()) as List;
      return [for (final m in list) BibleVersion.fromJson(m as Map)];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _writeIndex(List<BibleVersion> versions) async =>
      (await _index()).writeAsString(jsonEncode([for (final v in versions) v.toJson()]), flush: true);

  /// Saves [data] (replacing a version with the same abbreviation) and returns its entry.
  static Future<BibleVersion> save(BibleData data) async {
    final raw = await compute(_encode, data);
    await (await _file(data.abbr)).writeAsString(raw, flush: true);
    final v = BibleVersion(abbr: data.abbr, name: data.name, copyright: data.copyright);
    final all = [...await list()]..removeWhere((e) => e.abbr.toUpperCase() == data.abbr.toUpperCase());
    all.add(v);
    await _writeIndex(all);
    return v;
  }

  static String _encode(BibleData d) => jsonEncode(d.toJson());

  /// Reads an added version (on a background thread; a whole Bible is a few MB).
  static Future<BibleData> load(String abbr) async {
    final raw = await (await _file(abbr)).readAsString();
    return compute(_decode, raw);
  }

  static BibleData _decode(String raw) => BibleData.fromJson(jsonDecode(raw) as Map);

  static Future<void> remove(String abbr) async {
    final f = await _file(abbr);
    if (await f.exists()) await f.delete();
    await _writeIndex([...await list()]..removeWhere((e) => e.abbr.toUpperCase() == abbr.toUpperCase()));
  }

  // ------------------------------------------------------------------ reading the chosen files

  /// Reads the files the operator chose (Bible files, folders' worth of USFM books, or .zip downloads)
  /// into one Bible. Throws an Exception with a plain message when nothing could be read.
  static Future<BibleData> readFiles(List<String> paths) async {
    final files = <String, String>{};
    final temps = <Directory>[];
    try {
      for (final path in paths) {
        if (path.toLowerCase().endsWith('.zip')) {
          final dir = await Directory.systemTemp.createTemp('prox_bible_');
          temps.add(dir);
          await _unzip(path, dir.path);
          await for (final e in dir.list(recursive: true, followLinks: false)) {
            if (e is File && BibleImport.isBibleFile(e.path)) files[e.path] = BibleImport.decode(await e.readAsBytes());
          }
        } else {
          files[path] = BibleImport.decode(await File(path).readAsBytes());
        }
      }
      if (files.isEmpty) throw Exception('No Bible files were found in what you chose.');
      // Sort so USFM books arrive in order and the first file names the Bible.
      final sorted = Map.fromEntries(files.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
      final data = await compute(BibleImport.parse, sorted);
      if (data == null) {
        throw Exception('No verses found. SoleXpro reads USFM, USFX, OSIS, Zefania, OpenSong and VPL Bible files.');
      }
      return data;
    } finally {
      for (final d in temps) {
        try {
          await d.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Unpacks a .zip with the tools every computer already has (unzip on Mac / Linux, tar on Windows 10+).
  static Future<void> _unzip(String zip, String to) async {
    final r = Platform.isWindows
        ? await Process.run('tar', ['-xf', zip, '-C', to])
        : await Process.run('/usr/bin/unzip', ['-o', '-q', zip, '-d', to]);
    if (r.exitCode != 0) throw Exception('Could not open the .zip file: ${'${r.stderr}'.trim()}');
  }
}
