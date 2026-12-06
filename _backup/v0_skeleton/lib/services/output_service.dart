import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

/// A screen connected to the computer.
class ScreenInfo {
  const ScreenInfo({required this.id, required this.name, required this.width, required this.height, required this.isPrimary});

  final String id;
  final String name;
  final int width;
  final int height;
  final bool isPrimary;

  String get size => '$width×$height';
  String get tag => isPrimary ? 'PRI' : 'SEC';
}

enum OutputStatus { off, starting, running, failed }

/// Finds the screens and opens the output window (a second copy of the app) on the projector.
/// Same approach as SOLEDAYO X, including its fixes: a clean environment for the second copy
/// (no debug settings), and its output kept as a log for when something goes wrong.
class OutputService extends GetxService with WindowListener {
  static OutputService get to => Get.find();

  final RxList<ScreenInfo> screens = <ScreenInfo>[].obs;
  final Rx<OutputStatus> status = OutputStatus.off.obs;
  final RxList<String> log = <String>[].obs;
  final RxnString notice = RxnString();

  Process? _process;
  bool _closing = false;
  Timer? _poll;
  Set<String> _known = {};

  Future<OutputService> start() async {
    await refreshScreens(initial: true);
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => refreshScreens());
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    return this;
  }

  Future<void> refreshScreens({bool initial = false}) async {
    try {
      final primary = await screenRetriever.getPrimaryDisplay();
      final all = await screenRetriever.getAllDisplays();
      var n = 0;
      final list = all.map((d) {
        n++;
        final name = (d.name ?? '').trim().isEmpty ? 'Screen $n' : d.name!.trim();
        return ScreenInfo(id: d.id, name: name, width: d.size.width.round(), height: d.size.height.round(), isPrimary: d.id == primary.id);
      }).toList()
        ..sort((a, b) => a.isPrimary == b.isPrimary ? 0 : (a.isPrimary ? -1 : 1));
      final ids = list.map((s) => s.id).toSet();
      if (!initial) {
        for (final s in list) {
          if (!_known.contains(s.id)) _say('Screen connected: ${s.name} (${s.size})');
        }
        if (_known.difference(ids).isNotEmpty) _say('A screen was disconnected');
      }
      _known = ids;
      screens.assignAll(list);
    } catch (_) {}
  }

  ScreenInfo? get secondary {
    for (final s in screens) {
      if (!s.isPrimary) return s;
    }
    return null;
  }

  /// Opens the output window on [screenId] (default: the first secondary screen).
  Future<void> openOutput({String? screenId}) async {
    if (_process != null) closeOutput();
    log.clear();
    status.value = OutputStatus.starting;
    final target = screenId ?? secondary?.id ?? '';
    try {
      final env = Map<String, String>.from(Platform.environment)
        ..removeWhere((k, _) => k.startsWith('FLUTTER_ENGINE_SWITCH'))
        ..['PROX_MODE'] = 'output'
        ..['CHURCH_TIMER_SCREEN'] = target; // read by DisplayWindow.setup()
      final p = await Process.start(Platform.resolvedExecutable, ['--output'], environment: env, includeParentEnvironment: false);
      _process = p;
      _closing = false;
      p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(_log, onError: (_) {});
      p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((l) => _log('! $l'), onError: (_) {});
      unawaited(p.exitCode.then((code) {
        if (!identical(_process, p)) return;
        _process = null;
        status.value = _closing ? OutputStatus.off : OutputStatus.failed;
        if (!_closing) _log('Output window ended with code $code');
      }));
      // Until the live connection arrives (next phase), "running" = the window has drawn its first frame.
      Timer(const Duration(seconds: 3), () {
        if (_process != null && status.value == OutputStatus.starting) status.value = OutputStatus.running;
      });
    } catch (e) {
      status.value = OutputStatus.failed;
      _log('Could not start the output window: $e');
    }
  }

  void closeOutput() {
    _closing = true;
    _process?.kill();
    _process = null;
    status.value = OutputStatus.off;
  }

  void _say(String m) {
    notice.value = null;
    notice.value = m;
  }

  void _log(String line) {
    log.add(line);
    if (log.length > 80) log.removeRange(0, log.length - 80);
  }

  @override
  void onWindowClose() async {
    _poll?.cancel();
    closeOutput();
    await windowManager.destroy();
  }
}
