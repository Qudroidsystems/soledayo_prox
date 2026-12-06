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

/// The two kinds of output window the laptop can open.
enum OutputKind {
  /// What the congregation sees (projector / main TV).
  main('Main output'),

  /// The confidence monitor at the pulpit / for the band.
  stage('Stage display');

  const OutputKind(this.label);
  final String label;
}

/// One output window: a second copy of the app on a chosen screen.
class OutputChannel {
  OutputChannel(this.kind);

  final OutputKind kind;
  final Rx<OutputStatus> status = OutputStatus.off.obs;
  final RxnString screenId = RxnString();
  final RxList<String> log = <String>[].obs;
  Process? process;
  bool closing = false;

  void addLog(String line) {
    log.add(line);
    if (log.length > 80) log.removeRange(0, log.length - 80);
  }
}

/// Finds the screens and opens the output windows (main + stage) on them.
/// Same approach as SOLEDAYO X, including its fixes: a clean environment for the second copy
/// (no debug settings), and its output kept as a log for when something goes wrong.
class OutputService extends GetxService with WindowListener {
  static OutputService get to => Get.find();

  final RxList<ScreenInfo> screens = <ScreenInfo>[].obs;
  final Map<OutputKind, OutputChannel> channels = {for (final k in OutputKind.values) k: OutputChannel(k)};
  final RxnString notice = RxnString();

  /// Called just before the operator window closes (the presenter saves its schedule).
  void Function()? beforeQuit;

  Timer? _poll;
  Set<String> _known = {};

  OutputChannel channel(OutputKind k) => channels[k]!;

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

  List<ScreenInfo> get secondaries => screens.where((s) => !s.isPrimary).toList();

  ScreenInfo? screenById(String? id) {
    for (final s in screens) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// The screen a window will use if none is chosen: main → first secondary, stage → second secondary.
  ScreenInfo? defaultScreen(OutputKind k) {
    final sec = secondaries;
    if (sec.isEmpty) return null;
    if (k == OutputKind.stage && sec.length > 1) return sec[1];
    return sec.first;
  }

  /// Opens the [kind] window on [screenId] (default: see [defaultScreen]).
  Future<void> open(OutputKind kind, {String? screenId}) async {
    final ch = channel(kind);
    if (ch.process != null) close(kind);
    ch.log.clear();
    ch.status.value = OutputStatus.starting;
    final target = screenId ?? ch.screenId.value ?? defaultScreen(kind)?.id ?? '';
    ch.screenId.value = target.isEmpty ? null : target;
    try {
      final env = Map<String, String>.from(Platform.environment)
        ..removeWhere((k, _) => k.startsWith('FLUTTER_ENGINE_SWITCH'))
        ..['PROX_MODE'] = 'output'
        ..['PROX_OUTPUT'] = kind.name
        ..['CHURCH_TIMER_SCREEN'] = target; // read by DisplayWindow.setup()
      final p = await Process.start(Platform.resolvedExecutable, ['--output'], environment: env, includeParentEnvironment: false);
      ch.process = p;
      ch.closing = false;
      p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(ch.addLog, onError: (_) {});
      p.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((l) => ch.addLog('! $l'), onError: (_) {});
      unawaited(p.exitCode.then((code) {
        if (!identical(ch.process, p)) return;
        ch.process = null;
        ch.status.value = ch.closing ? OutputStatus.off : OutputStatus.failed;
        if (!ch.closing) ch.addLog('${kind.label} window ended with code $code');
      }));
      // "running" once the window connects to the hub (see markConnected); this is a fallback.
      Timer(const Duration(seconds: 8), () {
        if (ch.process != null && ch.status.value == OutputStatus.starting) ch.status.value = OutputStatus.running;
      });
    } catch (e) {
      ch.status.value = OutputStatus.failed;
      ch.addLog('Could not start the ${kind.label.toLowerCase()} window: $e');
    }
  }

  /// The hub saw the window of [kind] connect.
  void markConnected(OutputKind kind) {
    final ch = channel(kind);
    if (ch.process != null) ch.status.value = OutputStatus.running;
  }

  void close(OutputKind kind) {
    final ch = channel(kind);
    ch.closing = true;
    ch.process?.kill();
    ch.process = null;
    ch.status.value = OutputStatus.off;
  }

  void _say(String m) {
    notice.value = null;
    notice.value = m;
  }

  @override
  void onWindowClose() async {
    _poll?.cancel();
    try {
      beforeQuit?.call();
    } catch (_) {}
    for (final k in OutputKind.values) {
      close(k);
    }
    await windowManager.destroy();
  }
}
