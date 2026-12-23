import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../core/os_open.dart';
import '../data/motion_templates.dart';
import '../widgets/motion_template_view.dart';

/// Saves a motion template as an MP4 video (1920×1080, 30 frames a second) for WhatsApp, Instagram,
/// YouTube or other software. The frames are drawn here, one by one, and ffmpeg makes the video.
class MotionExport {
  MotionExport._();

  static const fps = 30;
  static const width = 1920, height = 1080;

  /// The Movies (Mac) / Videos (Windows) › SoleXpro › Templates folder.
  static Future<Directory> folder() async {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
    final sep = Platform.pathSeparator;
    final d = Directory('$home$sep${Platform.isWindows ? 'Videos' : 'Movies'}${sep}SoleXpro${sep}Templates');
    await d.create(recursive: true);
    return d;
  }

  /// Writes [seconds] of [spec] to a new file and returns its path. [progress] 0–1; [cancelled] stops it.
  /// Throws with a message to show when ffmpeg is missing or the video cannot be made.
  static Future<String> export(
    BuildContext context, {
    required MotionSpec spec,
    int seconds = 15,
    void Function(double)? progress,
    bool Function()? cancelled,
  }) async {
    final ff = await OsOpen.findTool('ffmpeg');
    if (ff == null) {
      throw Exception(Platform.isWindows
          ? 'Saving videos needs ffmpeg: run "winget install ffmpeg" in a terminal, or unzip it to C:\\ffmpeg.'
          : 'Saving videos needs ffmpeg: in Terminal run "brew install ffmpeg".');
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final dir = await folder();
    final name = spec.title.replaceAll(RegExp(r'[^\w \-]'), '').trim();
    final stamp = DateTime.now().millisecondsSinceEpoch.toString().substring(7);
    final out = '${dir.path}${Platform.pathSeparator}${name.isEmpty ? 'Template' : name} $stamp.mp4';

    // The frame being drawn, off the edge of the window where nobody sees it.
    final t = ValueNotifier<double>(0);
    final key = GlobalKey();
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: -(width * 3.0),
        top: 0,
        width: width.toDouble(),
        height: height.toDouble(),
        child: IgnorePointer(
          child: MediaQuery(
            data: const MediaQueryData(size: Size(1920, 1080), devicePixelRatio: 1),
            child: RepaintBoundary(
              key: key,
              child: ValueListenableBuilder<double>(
                valueListenable: t,
                builder: (_, v, _) => MotionTemplateCanvas(spec: spec, t: v, demoClock: true),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(entry);

    Process? p;
    try {
      p = await Process.start(ff, [
        '-y', '-hide_banner', '-loglevel', 'error',
        '-f', 'rawvideo', '-pix_fmt', 'rgba', '-s', '${width}x$height', '-r', '$fps', '-i', '-',
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '20', '-pix_fmt', 'yuv420p', '-movflags', '+faststart',
        out,
      ]);
      final errors = StringBuffer();
      p.stderr.transform(const SystemEncoding().decoder).listen(errors.write);
      p.stdout.drain<void>().ignore();
      final frames = fps * seconds;
      for (var i = 0; i < frames; i++) {
        if (cancelled?.call() == true) throw Exception('Stopped');
        t.value = i / fps;
        WidgetsBinding.instance.scheduleFrame();
        await WidgetsBinding.instance.endOfFrame.timeout(const Duration(seconds: 6),
            onTimeout: () => throw Exception('Keep the SoleXpro window open (not minimised) while the video is saved.'));
        final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary == null) throw Exception('Could not draw the frames');
        final image = await boundary.toImage(pixelRatio: width / boundary.size.width);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        if (data == null) throw Exception('Could not read a frame');
        p.stdin.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        await p.stdin.flush();
        progress?.call((i + 1) / frames);
      }
      await p.stdin.close();
      final code = await p.exitCode;
      if (code != 0 || !File(out).existsSync()) {
        throw Exception('ffmpeg could not make the video${errors.isEmpty ? '' : ': ${errors.toString().trim().split('\n').last}'}');
      }
      return out;
    } catch (e) {
      p?.kill();
      try {
        if (File(out).existsSync()) File(out).deleteSync();
      } catch (_) {}
      rethrow;
    } finally {
      entry.remove();
      t.dispose();
    }
  }
}
