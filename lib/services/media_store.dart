import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A picture or video in the media library.
class MediaItem {
  const MediaItem({required this.file, required this.type, required this.bytes, required this.added});

  /// File name inside the media folder.
  final String file;

  /// 'image' or 'video'.
  final String type;
  final int bytes;
  final DateTime added;

  bool get isVideo => type == 'video';

  /// The name without the number added on import: "welcome.mp4".
  String get name {
    final m = RegExp(r'^\d{10,}_(.+)$').firstMatch(file);
    return m == null ? file : m.group(1)!;
  }

  /// "welcome" (no extension), for titles.
  String get title {
    final n = name;
    final i = n.lastIndexOf('.');
    return i > 0 ? n.substring(0, i) : n;
  }
}

/// The media folder on the laptop (Application Support/…/media): pictures, videos, and the pages
/// of imported presentations (in pres_<id>/ sub-folders). Output windows find files here by name,
/// and the hub serves them to browsers at /media/<name>.
class MediaStore {
  MediaStore._();

  static const imageExtensions = ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic'];
  static const videoExtensions = ['mp4', 'mov', 'm4v'];

  static String? _dir;

  /// The folder's full path (call [init] first).
  static String get dir => _dir ?? '';

  /// Uses [path] as the media folder (tests).
  static void useFolder(String path) => _dir = path;

  static Future<String> init() async {
    if (_dir != null) return _dir!;
    final support = await getApplicationSupportDirectory();
    final d = Directory('${support.path}${Platform.pathSeparator}media');
    await d.create(recursive: true);
    return _dir = d.path;
  }

  static String extensionOf(String name) => name.contains('.') ? name.split('.').last.toLowerCase() : '';

  /// 'image', 'video' or '' for anything else.
  static String typeOf(String name) {
    final e = extensionOf(name);
    if (imageExtensions.contains(e)) return 'image';
    if (videoExtensions.contains(e)) return 'video';
    return '';
  }

  /// A file name or "pres_x/page-001.png" is safe if it stays inside the media folder.
  static bool isSafe(String rel) =>
      rel.isNotEmpty && !rel.contains('..') && !rel.startsWith('/') && !rel.contains('\\') && RegExp(r'^[\w .\-()/]+$').hasMatch(rel);

  /// Full path of a media file, or '' if the name is not allowed.
  static String pathOf(String rel) {
    if (!isSafe(rel) || _dir == null) return '';
    return '$_dir${Platform.pathSeparator}${rel.split('/').join(Platform.pathSeparator)}';
  }

  static File fileOf(String rel) => File(pathOf(rel));

  /// Copies a file from anywhere on the computer into the library. Returns its library name.
  static Future<MediaItem> importFile(String sourcePath) async {
    await init();
    final original = sourcePath.split(Platform.pathSeparator).last;
    final type = typeOf(original);
    if (type.isEmpty) throw Exception('$original is not a picture or a video this app can show (use JPG, PNG, MP4 or MOV).');
    final clean = original.replaceAll(RegExp(r'[^\w .\-()]'), '_');
    final name = '${DateTime.now().millisecondsSinceEpoch}_$clean';
    final copy = await File(sourcePath).copy(pathOf(name));
    return MediaItem(file: name, type: type, bytes: await copy.length(), added: DateTime.now());
  }

  /// Saves bytes (e.g. a picture chosen on Windows) into the library.
  static Future<MediaItem> importBytes(String originalName, List<int> bytes) async {
    await init();
    final type = typeOf(originalName);
    if (type.isEmpty) throw Exception('$originalName is not a picture or a video this app can show.');
    final clean = originalName.replaceAll(RegExp(r'[^\w .\-()]'), '_');
    final name = '${DateTime.now().millisecondsSinceEpoch}_$clean';
    await File(pathOf(name)).writeAsBytes(bytes, flush: true);
    return MediaItem(file: name, type: type, bytes: bytes.length, added: DateTime.now());
  }

  /// Pictures and videos in the library, newest first (presentation pages are not listed).
  static Future<List<MediaItem>> list() async {
    await init();
    final out = <MediaItem>[];
    await for (final e in Directory(dir).list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      final type = typeOf(name);
      if (type.isEmpty) continue;
      final stat = await e.stat();
      out.add(MediaItem(file: name, type: type, bytes: stat.size, added: stat.modified));
    }
    out.sort((a, b) => b.added.compareTo(a.added));
    return out;
  }

  static Future<void> delete(String rel) async {
    final f = fileOf(rel);
    if (f.path.isNotEmpty && await f.exists()) await f.delete();
  }

  /// A new empty folder for a presentation's pages; returns its name ("pres_1764…").
  static Future<String> newPresentationFolder() async {
    await init();
    final name = 'pres_${DateTime.now().millisecondsSinceEpoch}';
    await Directory(pathOf(name)).create(recursive: true);
    return name;
  }

  static Future<void> deleteFolder(String rel) async {
    if (!isSafe(rel) || rel.contains('/')) return;
    final d = Directory(pathOf(rel));
    if (await d.exists()) await d.delete(recursive: true);
  }
}
