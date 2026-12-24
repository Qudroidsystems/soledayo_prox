import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:screen_retriever/screen_retriever.dart';

import '../core/os_open.dart';
import '../core/storage.dart';
import 'output_service.dart';

/// Records the live output (the screen the main output window is on) to a video file in
/// Movies › SoleXpro (Windows: Videos › SoleXpro), with sound from the computer's sound input (the mixer feed).
///
/// Mac: ffmpeg when it is installed (Homebrew: `brew install ffmpeg`), which gives an MP4 with sound;
/// otherwise macOS's own `screencapture`, which gives a MOV. Either way macOS asks once for
/// Screen Recording permission (System Settings › Privacy & Security › Screen Recording).
/// Windows: ffmpeg (`winget install ffmpeg`, or unzipped to C:\ffmpeg), recording that screen with gdigrab
/// and the sound input with DirectShow.
class Recorder extends GetxService {
  static Recorder get to => Get.find();

  final RxBool recording = false.obs;
  final RxInt seconds = 0.obs;

  /// The file being written / last written.
  final RxString file = ''.obs;
  final RxString error = ''.obs;

  /// Sound inputs found by ffmpeg: (index, name).
  final RxList<(int, String)> audioInputs = <(int, String)>[].obs;
  final RxInt audioInput = 0.obs;
  final RxBool withAudio = true.obs;

  Process? _p;
  Timer? _tick;
  bool _ffmpeg = false;
  List<(int, String)> _screens = const [];

  Future<Recorder> start() async {
    withAudio.value = Store.recordAudio;
    unawaited(refreshDevices());
    return this;
  }

  static Future<String?> ffmpegPath() async {
    return OsOpen.findTool('ffmpeg');
  }

  /// Reads ffmpeg's list of capture devices: "[1] Capture screen 0" (video) and "[0] MacBook Microphone" (audio).
  Future<void> refreshDevices() async {
    final ff = await ffmpegPath();
    if (ff == null) return;
    if (Platform.isWindows) {
      try {
        final r = await Process.run(ff, ['-hide_banner', '-list_devices', 'true', '-f', 'dshow', '-i', 'dummy']);
        final names = parseDshowAudio('${r.stderr}');
        audioInputs.assignAll([for (var i = 0; i < names.length; i++) (i, names[i])]);
      } catch (_) {}
      return;
    }
    if (!Platform.isMacOS) return;
    try {
      final r = await Process.run(ff, ['-hide_banner', '-f', 'avfoundation', '-list_devices', 'true', '-i', '']);
      final parsed = parseDevices('${r.stderr}');
      _screens = parsed.$1;
      audioInputs.assignAll(parsed.$2);
    } catch (_) {}
  }

  /// (screens, audio inputs) from ffmpeg's avfoundation device list.
  static (List<(int, String)>, List<(int, String)>) parseDevices(String text) {
    final screens = <(int, String)>[];
    final audio = <(int, String)>[];
    var inAudio = false;
    final line = RegExp(r'\[(\d+)\]\s+(.+)$');
    for (final l in const LineSplitter().convert(text)) {
      if (l.contains('audio devices')) inAudio = true;
      if (l.contains('video devices')) inAudio = false;
      final m = line.firstMatch(l.trim());
      if (m == null) continue;
      final i = int.parse(m.group(1)!), name = m.group(2)!.trim();
      if (inAudio) {
        audio.add((i, name));
      } else if (name.startsWith('Capture screen')) {
        screens.add((i, name));
      }
    }
    return (screens, audio);
  }

  /// Sound inputs from ffmpeg's DirectShow list (Windows). Newer ffmpeg: `"Microphone (USB)" (audio)`;
  /// older: the quoted names under "DirectShow audio devices".
  static List<String> parseDshowAudio(String text) {
    final out = <String>[];
    var inAudio = false;
    for (final l in const LineSplitter().convert(text)) {
      if (l.contains('DirectShow audio devices')) inAudio = true;
      if (l.contains('DirectShow video devices')) inAudio = false;
      if (l.contains('Alternative name')) continue;
      final m = RegExp(r'"([^"]+)"(\s*\((audio|video|none)\))?').firstMatch(l);
      if (m == null) continue;
      final kind = m.group(3);
      if (kind == 'audio' || (kind == null && inAudio)) {
        if (!out.contains(m.group(1)!)) out.add(m.group(1)!);
      }
    }
    return out;
  }

  /// Which screen to record: the one the main output is on (counted the way macOS lists them,
  /// main screen first), or the main screen.
  /// Which screen (0 = the main one) the main output is on.
  int get outputScreenIndex => _screenNumber();

  int _screenNumber() {
    final out = Get.isRegistered<OutputService>() ? OutputService.to : null;
    if (out == null) return 0;
    final id = out.channel(OutputKind.main).screenId.value ?? out.defaultScreen(OutputKind.main)?.id;
    final i = out.screens.indexWhere((s) => s.id == id);
    return i < 0 ? 0 : i;
  }

  static String fileName(DateTime t, String ext) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Service ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}.${two(t.minute)}.$ext';
  }

  Future<Directory> _folder() async {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
    final sep = Platform.pathSeparator;
    final d = Directory(Platform.isWindows ? '$home${sep}Videos${sep}SoleXpro' : '$home/Movies/SoleXpro');
    await d.create(recursive: true);
    return d;
  }

  Future<void> toggle() => recording.value ? stop() : record();

  Future<void> record() async {
    if (recording.value) return;
    error.value = '';
    if (Platform.isWindows) return _recordWindows();
    if (!Platform.isMacOS) {
      error.value = 'Recording works on Mac and Windows.';
      return;
    }
    final ff = await ffmpegPath();
    _ffmpeg = ff != null;
    final dir = await _folder();
    final n = _screenNumber();
    try {
      if (ff != null) {
        if (_screens.isEmpty) await refreshDevices();
        final screen = n < _screens.length ? _screens[n].$1 : (_screens.isEmpty ? 1 : _screens.first.$1);
        final audio = withAudio.value && audioInputs.isNotEmpty ? ':${audioInput.value}' : ':none';
        file.value = '${dir.path}/${fileName(DateTime.now(), 'mp4')}';
        _p = await Process.start(ff, [
          '-hide_banner', '-loglevel', 'error',
          '-f', 'avfoundation', '-capture_cursor', '0', '-framerate', '30', '-i', '$screen$audio',
          '-vf', 'scale=1920:-2',
          '-c:v', 'h264_videotoolbox', '-b:v', '8M',
          if (audio != ':none') ...['-c:a', 'aac', '-b:a', '192k'],
          '-movflags', '+faststart',
          file.value,
        ]);
      } else {
        // macOS's own recorder: -v video, -D screen (1 = main), -g sound from the default input.
        file.value = '${dir.path}/${fileName(DateTime.now(), 'mov')}';
        _p = await Process.start('/usr/sbin/screencapture', ['-v', '-C', '-D', '${n + 1}', if (withAudio.value) '-g', file.value]);
      }
      final p = _p!;
      p.stderr.transform(utf8.decoder).listen((e) {
        if (e.trim().isNotEmpty) error.value = e.trim();
      }, onError: (_) {});
      p.stdout.drain<void>().ignore();
      unawaited(p.exitCode.then((_) {
        if (identical(_p, p)) _ended();
      }));
      recording.value = true;
      seconds.value = 0;
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
    } catch (e) {
      error.value = 'Could not start recording: $e';
      _ended();
    }
  }

  /// Windows: ffmpeg records the output's screen (gdigrab) and the chosen sound input (DirectShow).
  Future<void> _recordWindows() async {
    final ff = await ffmpegPath();
    if (ff == null) {
      error.value = 'Recording on Windows needs ffmpeg: run "winget install ffmpeg" in a terminal, or unzip it to C:\\ffmpeg.';
      return;
    }
    _ffmpeg = true;
    if (audioInputs.isEmpty) await refreshDevices();
    final dir = await _folder();
    // Where the output's screen is on the desktop (in pixels).
    var grab = <String>['-i', 'desktop'];
    try {
      final out = Get.isRegistered<OutputService>() ? OutputService.to : null;
      final id = out?.channel(OutputKind.main).screenId.value ?? out?.defaultScreen(OutputKind.main)?.id;
      final all = await screenRetriever.getAllDisplays();
      final d = all.firstWhereOrNull((x) => x.id == id);
      final pos = d?.visiblePosition;
      if (d != null && pos != null) {
        final scale = (d.scaleFactor ?? 1).toDouble();
        int px(double v) => (v * scale).round() ~/ 2 * 2;
        grab = ['-offset_x', '${px(pos.dx)}', '-offset_y', '${px(pos.dy)}', '-video_size', '${px(d.size.width)}x${px(d.size.height)}', '-i', 'desktop'];
      }
    } catch (_) {}
    final audio = withAudio.value && audioInputs.isNotEmpty
        ? audioInputs.firstWhere((a) => a.$1 == audioInput.value, orElse: () => audioInputs.first).$2
        : '';
    file.value = '${dir.path}${Platform.pathSeparator}${fileName(DateTime.now(), 'mp4')}';
    try {
      _p = await Process.start(ff, [
        '-hide_banner', '-loglevel', 'error',
        '-f', 'gdigrab', '-framerate', '30', '-draw_mouse', '0', ...grab,
        if (audio.isNotEmpty) ...['-f', 'dshow', '-i', 'audio=$audio'],
        '-vf', 'scale=1920:-2',
        '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '22', '-pix_fmt', 'yuv420p',
        if (audio.isNotEmpty) ...['-c:a', 'aac', '-b:a', '192k'],
        '-movflags', '+faststart',
        file.value,
      ]);
      final p = _p!;
      p.stderr.transform(utf8.decoder).listen((e) {
        if (e.trim().isNotEmpty) error.value = e.trim();
      }, onError: (_) {});
      p.stdout.drain<void>().ignore();
      unawaited(p.exitCode.then((_) {
        if (identical(_p, p)) _ended();
      }));
      recording.value = true;
      seconds.value = 0;
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => seconds.value++);
    } catch (e) {
      error.value = 'Could not start recording: $e';
      _ended();
    }
  }

  Future<void> stop() async {
    final p = _p;
    if (p == null) return _ended();
    try {
      if (_ffmpeg) {
        p.stdin.write('q'); // ffmpeg finishes the file cleanly
        await p.stdin.flush();
      } else {
        p.kill(ProcessSignal.sigint); // screencapture stops on Ctrl-C
      }
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () {
        p.kill();
        return -1;
      });
    } catch (_) {
      p.kill();
    }
    _ended();
  }

  void _ended() {
    _p = null;
    _tick?.cancel();
    recording.value = false;
  }

  /// Shows the recordings folder in Finder.
  Future<void> reveal() async {
    final dir = await _folder();
    if (file.value.isNotEmpty && await File(file.value).exists()) {
      await OsOpen.revealFile(file.value);
    } else {
      await OsOpen.open(dir.path);
    }
  }

  void setWithAudio(bool v) {
    withAudio.value = v;
    Store.setRecordAudio(v);
  }

  static String clock(int s) {
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    final mm = m.toString().padLeft(2, '0'), ss = sec.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  @override
  void onClose() {
    if (_p != null) stop();
    super.onClose();
  }
}
