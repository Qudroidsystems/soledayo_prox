import 'quit_guard.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show Size;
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
  stage('Stage display'),

  /// The main output and lower third sent over the network (vMix, OBS, Qudroid), from a small window.
  ndi('NDI output');

  const OutputKind(this.label);
  final String label;
}

/// One output window: a second copy of the app on a chosen screen.
class OutputChannel {
  OutputChannel(this.kind, {String? label}) : label = label ?? kind.label;

  final OutputKind kind;

  /// "Main output", "Stage display", or an LED output's name.
  String label;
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

  /// LED wall outputs, by their id (see LedWall). Not reactive itself: each channel's status is.
  final Map<String, OutputChannel> _led = {};
  final RxnString notice = RxnString();

  /// Called just before the operator window closes (the presenter saves its schedule).
  void Function()? beforeQuit;

  Timer? _poll;
  Set<String> _known = {};

  OutputChannel channel(OutputKind k) => channels[k]!;

  /// The window of LED output [id] (made on first use).
  OutputChannel ledChannel(String id) => _led.putIfAbsent(id, () => OutputChannel(OutputKind.main, label: 'LED output'));

  Future<OutputService> start() async {
    await refreshScreens(initial: true);
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => refreshScreens());
    await windowManager.ensureInitialized();
    // The console needs room: never smaller than 1180×720, and full size on a small first window.
    try {
      await windowManager.setMinimumSize(const Size(1180, 720));
      await windowManager.setTitle('SoleXpro');
      // Linux: the window / taskbar icon (macOS and Windows take theirs from the app bundle).
      if (Platform.isLinux) {
        final icon = '${File(Platform.resolvedExecutable).parent.path}/data/flutter_assets/assets/brand/app_icon.png';
        if (File(icon).existsSync()) await windowManager.setIcon(icon);
      }
      final size = await windowManager.getSize();
      if (size.width < 1300 || size.height < 780) await windowManager.maximize();
    } catch (_) {}
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    QuitGuard.beforeQuit = _shutDown;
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
    if (k == OutputKind.ndi) return null; // its own small window on the laptop's screen
    if (k == OutputKind.stage && sec.length > 1) return sec[1];
    return sec.first;
  }

  /// Opens the [kind] window on [screenId] (default: see [defaultScreen]).
  Future<void> open(OutputKind kind, {String? screenId}) async {
    final ch = channel(kind);
    if (ch.process != null) close(kind);
    final target = kind == OutputKind.ndi ? '' : (screenId ?? ch.screenId.value ?? defaultScreen(kind)?.id ?? '');
    await _launch(ch, target, {'PROX_OUTPUT': kind.name});
  }

  /// Opens the window of LED output [id] on [screenId] (default: the first spare screen).
  Future<void> openLed(String id, {required String label, String? screenId}) async {
    final ch = ledChannel(id)..label = label;
    if (ch.process != null) closeLed(id);
    final target = screenId ?? ch.screenId.value ?? defaultScreen(OutputKind.main)?.id ?? '';
    await _launch(ch, target, {'PROX_OUTPUT': 'led', 'PROX_LED': id});
  }

  /// Starts a second copy of the app as an output window, on screen [target].
  Future<void> _launch(OutputChannel ch, String target, Map<String, String> extra) async {
    ch.log.clear();
    ch.status.value = OutputStatus.starting;
    ch.screenId.value = target.isEmpty ? null : target;
    try {
      final env = Map<String, String>.from(Platform.environment)
        ..removeWhere((k, _) => k.startsWith('FLUTTER_ENGINE_SWITCH') || k == 'PROX_LED')
        ..['PROX_MODE'] = 'output'
        ..addAll(extra)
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
        if (!ch.closing) ch.addLog('${ch.label} window ended with code $code');
      }));
      // "running" once the window connects to the hub (see markConnected); this is a fallback.
      Timer(const Duration(seconds: 8), () {
        if (ch.process != null && ch.status.value == OutputStatus.starting) ch.status.value = OutputStatus.running;
      });
    } catch (e) {
      ch.status.value = OutputStatus.failed;
      ch.addLog('Could not start the ${ch.label} window: $e');
    }
  }

  /// The hub saw the window of [kind] connect.
  void markConnected(OutputKind kind) {
    final ch = channel(kind);
    if (ch.process != null) ch.status.value = OutputStatus.running;
  }

  void close(OutputKind kind) => _stop(channel(kind));

  void closeLed(String id) {
    final ch = _led[id];
    if (ch != null) _stop(ch);
  }

  /// The hub saw the window of LED output [id] connect.
  void markLedConnected(String id) {
    final ch = _led[id];
    if (ch != null && ch.process != null) ch.status.value = OutputStatus.running;
  }

  void _stop(OutputChannel ch) {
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
    // Ask first: closing by accident during a service would black out the screens.
    QuitGuard.beforeQuit = _shutDown;
    if (!await QuitGuard.confirm(why: 'close button')) return;
    await windowManager.destroy();
  }

  void _shutDown() {
    _poll?.cancel();
    try {
      beforeQuit?.call();
    } catch (_) {}
    for (final k in OutputKind.values) {
      close(k);
    }
    for (final id in _led.keys.toList()) {
      closeLed(id);
    }
  }
}
