import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';

import 'media_store.dart';

/// What SoleXpro knows about one video: its length and the part to play (trimmed start / end).
class VideoMeta {
  const VideoMeta({this.durationMs = 0, this.inMs = 0, this.outMs = 0});

  final int durationMs;

  /// Start playing here (skip an intro).
  final int inMs;

  /// Stop here; 0 = play to the end.
  final int outMs;

  int get endMs => outMs > 0 && (durationMs == 0 || outMs <= durationMs) ? outMs : durationMs;

  /// How long the trimmed video plays.
  int get lengthMs => endMs > inMs ? endMs - inMs : 0;

  bool get trimmed => inMs > 0 || (outMs > 0 && outMs < durationMs);

  VideoMeta copyWith({int? durationMs, int? inMs, int? outMs}) =>
      VideoMeta(durationMs: durationMs ?? this.durationMs, inMs: inMs ?? this.inMs, outMs: outMs ?? this.outMs);

  Map<String, dynamic> toJson() => {'d': durationMs, 'in': inMs, 'out': outMs};

  factory VideoMeta.fromJson(Map<String, dynamic> j) => VideoMeta(
        durationMs: (j['d'] as num?)?.toInt() ?? 0,
        inMs: (j['in'] as num?)?.toInt() ?? 0,
        outMs: (j['out'] as num?)?.toInt() ?? 0,
      );
}

/// Thumbnails and lengths of videos in the media library.
class VideoTools {
  VideoTools._();

  /// Where a video's thumbnail picture is kept, as a media name ("thumbs/1764_welcome.mp4.png").
  static String thumbnailOf(String file) => 'thumbs/$file.png';

  /// The thumbnail's media name if it exists.
  static Future<String?> existingThumbnail(String file) async {
    final rel = thumbnailOf(file);
    return await MediaStore.fileOf(rel).exists() ? rel : null;
  }

  /// Makes a thumbnail for [file] if it has none (macOS Quick Look, or ffmpeg if installed).
  /// Returns its media name, or null if no tool could make one.
  static Future<String?> ensureThumbnail(String file) async {
    final have = await existingThumbnail(file);
    if (have != null) return have;
    final src = MediaStore.pathOf(file);
    if (src.isEmpty) return null;
    final dir = Directory(MediaStore.pathOf('thumbs'));
    await dir.create(recursive: true);
    final out = MediaStore.pathOf(thumbnailOf(file));
    try {
      if (Platform.isMacOS) {
        // Quick Look writes "<file name>.png" into the folder.
        final r = await Process.run('/usr/bin/qlmanage', ['-t', '-s', '480', '-o', dir.path, src]).timeout(const Duration(seconds: 25));
        if (r.exitCode == 0 && await File(out).exists()) return thumbnailOf(file);
      }
      final ffmpeg = await _ffmpeg();
      if (ffmpeg != null) {
        final r = await Process.run(ffmpeg, ['-y', '-ss', '1', '-i', src, '-frames:v', '1', '-vf', 'scale=480:-2', out])
            .timeout(const Duration(seconds: 25));
        if (r.exitCode == 0 && await File(out).exists()) return thumbnailOf(file);
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> _ffmpeg() async {
    for (final p in ['/opt/homebrew/bin/ffmpeg', '/usr/local/bin/ffmpeg', '/usr/bin/ffmpeg', r'C:\ffmpeg\bin\ffmpeg.exe']) {
      if (await File(p).exists()) return p;
    }
    return null;
  }

  /// The length of a video file in milliseconds (0 if it cannot be read).
  static Future<int> probeDuration(String path) async {
    final player = Player();
    try {
      await player.setVolume(0);
      await player.open(Media(Uri.file(path).toString()), play: false);
      if (player.state.duration > Duration.zero) return player.state.duration.inMilliseconds;
      final d = await player.stream.duration.firstWhere((d) => d > Duration.zero).timeout(const Duration(seconds: 8));
      return d.inMilliseconds;
    } catch (_) {
      return 0;
    } finally {
      await player.dispose();
    }
  }

  static Future<void> deleteThumbnail(String file) async {
    final f = MediaStore.fileOf(thumbnailOf(file));
    if (await f.exists()) await f.delete();
  }
}
