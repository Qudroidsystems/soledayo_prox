import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:record/record.dart';

import '../controllers/account.dart';
import '../controllers/presenter.dart';
import '../core/storage.dart';
import '../data/models.dart';
import 'license_service.dart';
import 'media_store.dart';
import 'output_service.dart';
import 'whisper_transcriber.dart';

enum CheckState { checking, ok, info, warn, fail }

/// One line of the pre-service check.
class CheckResult {
  const CheckResult(this.id, this.title, this.state, this.detail, {this.fixLabel = '', this.fix});

  final String id;
  final String title;
  final CheckState state;
  final String detail;

  /// A button that fixes it ("Open it", "Turn off black"), or none.
  final String fixLabel;
  final Future<void> Function()? fix;
}

/// Ready for service? Checks everything a volunteer would otherwise find out at 10:05: the screens and
/// output windows, the schedule and its media, the microphone, transcription, the internet and church
/// server, the licence, phones and remotes, the laptop's battery and the free space for recording.
class Preflight extends GetxService {
  static Preflight get to => Get.isRegistered<Preflight>() ? Get.find() : Get.put(Preflight(), permanent: true);

  static const order = [
    'screens', 'main', 'stage', 'onscreen', 'schedule', 'media', 'songs', 'mic', 'transcribe', 'internet', 'server', 'licence', 'phones', 'power', 'disk',
  ];

  final RxMap<String, CheckResult> results = <String, CheckResult>{}.obs;
  final RxBool running = false.obs;
  final Rxn<DateTime> checkedAt = Rxn<DateTime>();

  /// The worst result: fail, warn or ok.
  CheckState get overall {
    if (results.values.any((r) => r.state == CheckState.fail)) return CheckState.fail;
    if (results.values.any((r) => r.state == CheckState.warn)) return CheckState.warn;
    return CheckState.ok;
  }

  void _put(CheckResult r) => results[r.id] = r;

  Future<void> runAll() async {
    if (running.value) return;
    running.value = true;
    results.clear();
    for (final id in order) {
      _put(CheckResult(id, _titles[id] ?? id, CheckState.checking, 'Checking…'));
    }
    try {
      _screens();
      _schedule();
      _onScreen();
      _licence();
      _phones();
      await Future.wait([
        _mic(),
        _transcribe(),
        _internet(),
        _power(),
        _disk(),
      ].map((f) => f.catchError((_) {})));
    } finally {
      running.value = false;
      checkedAt.value = DateTime.now();
    }
  }

  static const _titles = {
    'screens': 'Screens',
    'main': 'Audience screen',
    'stage': 'Stage display',
    'onscreen': 'On the screens now',
    'schedule': 'Schedule',
    'media': 'Pictures and videos',
    'songs': 'Songs',
    'mic': 'Microphone',
    'transcribe': 'Transcription',
    'internet': 'Internet',
    'server': 'Church server',
    'licence': 'Licence',
    'phones': 'Phones and other laptops',
    'power': 'Power',
    'disk': 'Space for recording',
  };

  String _t(String id) => _titles[id] ?? id;

  // ------------------------------------------------------------------ screens and outputs

  void _screens() {
    if (!Get.isRegistered<OutputService>()) return;
    final o = OutputService.to;
    final n = o.screens.length;
    _put(n >= 2
        ? CheckResult('screens', _t('screens'), CheckState.ok, '$n screens: ${o.screens.map((s) => '${s.name} ${s.size}').join(' · ')}')
        : CheckResult('screens', _t('screens'), CheckState.warn, 'Only this laptop\'s screen. Connect the projector or TV (and set it to extend, not mirror).'));

    final main = o.channel(OutputKind.main);
    String on(OutputChannel c) {
      final s = o.screens.firstWhereOrNull((x) => x.id == c.screenId.value);
      return s == null ? '' : ' on ${s.name}';
    }

    _put(switch (main.status.value) {
      OutputStatus.running => CheckResult('main', _t('main'), CheckState.ok, 'Open${on(main)}'),
      OutputStatus.starting => CheckResult('main', _t('main'), CheckState.info, 'Opening…'),
      OutputStatus.failed => CheckResult('main', _t('main'), CheckState.fail, 'Did not open. ${main.log.isEmpty ? '' : main.log.last}',
          fixLabel: 'Try again', fix: () => o.open(OutputKind.main)),
      OutputStatus.off => CheckResult('main', _t('main'), CheckState.fail, 'Not open: the congregation sees nothing.', fixLabel: 'Open it', fix: () => o.open(OutputKind.main)),
    });

    final stage = o.channel(OutputKind.stage);
    _put(switch (stage.status.value) {
      OutputStatus.running => CheckResult('stage', _t('stage'), CheckState.ok, 'Open${on(stage)}'),
      OutputStatus.starting => CheckResult('stage', _t('stage'), CheckState.info, 'Opening…'),
      _ => n >= 3
          ? CheckResult('stage', _t('stage'), CheckState.warn, 'Not open, and there is a screen free for it.', fixLabel: 'Open it', fix: () => o.open(OutputKind.stage))
          : CheckResult('stage', _t('stage'), CheckState.info, 'Not open (fine if the pulpit has no monitor).', fixLabel: 'Open it', fix: () => o.open(OutputKind.stage)),
    });
  }

  void _onScreen() {
    final p = Presenter.to;
    final on = <String>[
      if (p.black.value) 'black',
      if (p.logo.value) 'the logo',
      if (p.clearText.value) 'words cleared',
      if (p.screenMessage.value.isNotEmpty) 'a message',
    ];
    if (on.isEmpty) {
      final live = p.liveItem.value?.title ?? '';
      _put(CheckResult('onscreen', _t('onscreen'), CheckState.ok, live.isEmpty ? 'Nothing live yet' : 'Live: $live'));
      return;
    }
    _put(CheckResult('onscreen', _t('onscreen'), CheckState.info, 'The screens show ${on.join(', ')} (left from before?).', fixLabel: 'Clear them', fix: () async {
      if (p.black.value) p.toggleBlack();
      if (p.logo.value) p.toggleLogo();
      if (p.clearText.value) p.toggleClearText();
      if (p.screenMessage.value.isNotEmpty) p.clearScreenMessage();
      _onScreen();
    }));
  }

  // ------------------------------------------------------------------ the schedule

  void _schedule() {
    final p = Presenter.to;
    final s = p.schedule;
    _put(s.isEmpty
        ? CheckResult('schedule', _t('schedule'), CheckState.fail, 'The schedule is empty: add today\'s songs, readings and slides.')
        : CheckResult('schedule', _t('schedule'), CheckState.ok, '${s.length} item${s.length == 1 ? '' : 's'} · ${p.serviceName.value}'));

    // Every picture and video the schedule uses, and the live background.
    final missing = <String>{};
    var count = 0;
    for (final item in s) {
      for (final sl in p.slidesOf(item)) {
        if (!sl.hasMedia || sl.mediaType == 'web' || sl.mediaType == 'mtpl') continue;
        count++;
        if (!_mediaExists(sl.media)) missing.add(item.title);
      }
    }
    if (p.bgMedia.value.isNotEmpty) {
      count++;
      if (!_mediaExists(p.bgMedia.value)) missing.add('the live background');
    }
    _put(missing.isEmpty
        ? CheckResult('media', _t('media'), CheckState.ok, count == 0 ? 'None used' : 'All $count found on this laptop')
        : CheckResult('media', _t('media'), CheckState.fail, 'Missing: ${missing.take(5).join(', ')}${missing.length > 5 ? ' and ${missing.length - 5} more' : ''}. They show black.'));

    final lost = [
      for (final item in s)
        if (item.kind == ScheduleKind.song && item.songId != null && !p.songs.any((x) => x.id == item.songId)) item.title,
    ];
    final songCount = s.where((x) => x.kind == ScheduleKind.song).length;
    _put(lost.isEmpty
        ? CheckResult('songs', _t('songs'), CheckState.ok, songCount == 0 ? 'No songs in the schedule' : '$songCount song${songCount == 1 ? '' : 's'}, all in the library')
        : CheckResult('songs', _t('songs'), CheckState.warn, 'Not in the library any more: ${lost.join(', ')}'));
  }

  static bool _mediaExists(String rel) {
    try {
      if (File(rel).isAbsolute && File(rel).existsSync()) return true;
      return MediaStore.fileOf(rel).existsSync();
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------ sound

  /// Listens for three seconds and reports how loud the input is.
  Future<void> _mic() async {
    final rec = AudioRecorder();
    StreamSubscription<Uint8List>? sub;
    try {
      if (!await rec.hasPermission()) {
        _put(CheckResult('mic', _t('mic'), CheckState.fail,
            Platform.isWindows ? 'SoleXpro may not use the microphone (Windows Settings › Privacy & security › Microphone).' : 'SoleXpro may not use the microphone (System Settings › Privacy & Security › Microphone).'));
        return;
      }
      InputDevice? device;
      String name = 'the default input';
      final want = Store.micDevice;
      try {
        for (final d in await rec.listInputDevices()) {
          if (d.id == want) {
            device = d;
            name = d.label;
          }
        }
      } catch (_) {}
      final stream = await rec.startStream(RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1, device: device));
      var peak = 0.0;
      sub = stream.listen((c) => peak = math.max(peak, WhisperEngine.rms(c)));
      await Future<void>.delayed(const Duration(seconds: 3));
      final level = (peak * 6).clamp(0.0, 1.0);
      final bars = '▮' * (level * 10).round() + '▯' * (10 - (level * 10).round());
      _put(peak < 0.004
          ? CheckResult('mic', _t('mic'), CheckState.warn, 'Silent on $name. Is the mixer feed plugged in and turned up? $bars')
          : peak < 0.015
              ? CheckResult('mic', _t('mic'), CheckState.info, 'Quiet on $name (fine if nobody is speaking yet). $bars')
              : CheckResult('mic', _t('mic'), CheckState.ok, 'Hearing sound on $name. $bars'));
    } catch (e) {
      _put(CheckResult('mic', _t('mic'), CheckState.warn, 'Could not listen: $e'));
    } finally {
      await sub?.cancel();
      try {
        await rec.stop();
      } catch (_) {}
      rec.dispose();
    }
  }

  Future<void> _transcribe() async {
    final engine = Store.transcribeEngine;
    switch (engine) {
      case 'deepgram':
        _put(Store.deepgramKey.isEmpty
            ? CheckResult('transcribe', _t('transcribe'), CheckState.warn, 'Deepgram is chosen but has no API key (Settings › Transcription).')
            : CheckResult('transcribe', _t('transcribe'), CheckState.ok, 'Deepgram (needs the internet)'));
      case 'whisper':
        final server = await WhisperEngine.findServer();
        final model = await WhisperEngine.findModel();
        _put(server == null || model == null
            ? CheckResult('transcribe', _t('transcribe'), CheckState.warn,
                'Whisper is chosen but ${server == null ? 'not installed' : 'has no model'} (Settings › Transcription).')
            : CheckResult('transcribe', _t('transcribe'), CheckState.ok, 'Whisper, offline (${model.split(Platform.pathSeparator).last})'));
      default:
        _put(CheckResult('transcribe', _t('transcribe'), CheckState.ok, 'This computer\'s own speech recognition'));
    }
  }

  // ------------------------------------------------------------------ network

  Future<void> _internet() async {
    var online = false;
    try {
      final s = await Socket.connect('1.1.1.1', 443, timeout: const Duration(seconds: 3));
      s.destroy();
      online = true;
    } catch (_) {
      try {
        final r = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 3));
        online = r.isNotEmpty;
      } catch (_) {}
    }
    _put(online
        ? CheckResult('internet', _t('internet'), CheckState.ok, 'Connected')
        : CheckResult('internet', _t('internet'), CheckState.warn,
            'Offline. Slides, songs and Bibles still work; Deepgram, translation, phones off the Wi-Fi and AI help do not.'));

    final a = Get.isRegistered<Account>() ? Account.to : null;
    if (a == null || !a.signedIn.value) {
      _put(CheckResult('server', _t('server'), CheckState.info, 'Not signed in (needed for team chat, phones off the Wi-Fi, translation and AI help).'));
      return;
    }
    if (!online) {
      _put(CheckResult('server', _t('server'), CheckState.warn, 'Signed in, but the internet is down.'));
      return;
    }
    try {
      await a.api.get('/health').timeout(const Duration(seconds: 6));
      _put(CheckResult('server', _t('server'), CheckState.ok, 'Signed in and answering · ${a.server.value}'));
    } catch (e) {
      _put(CheckResult('server', _t('server'), CheckState.warn, 'Signed in, but ${a.server.value} is not answering.'));
    }
  }

  void _licence() {
    if (!Get.isRegistered<LicenseService>()) {
      results.remove('licence');
      return;
    }
    final s = LicenseService.to.status.value;
    _put(switch (s.kind) {
      LicenseKind.licensed => CheckResult('licence', _t('licence'), s.needsCheck ? CheckState.warn : CheckState.ok,
          s.needsCheck ? '${s.badge} — connect to the internet soon so it can check in' : s.badge),
      LicenseKind.trial => CheckResult('licence', _t('licence'), s.daysLeft <= 3 ? CheckState.warn : CheckState.info, '${s.badge} (the screens show a small trial mark)'),
      LicenseKind.developer => CheckResult('licence', _t('licence'), CheckState.ok, s.badge),
      LicenseKind.checking => CheckResult('licence', _t('licence'), CheckState.info, s.badge),
      _ => CheckResult('licence', _t('licence'), CheckState.fail, '${s.badge}: the screens show a large mark.'),
    });
  }

  void _phones() {
    final p = Presenter.to;
    final remotes = p.clients.where((c) => c.role == 'remote').length;
    final ops = p.operators.length;
    final screens = p.clients.where((c) => c.role == 'output' || c.role == 'stage' || c.role == 'led').length;
    final parts = [
      '${p.clients.length} connected',
      if (screens > 0) '$screens screen window${screens == 1 ? '' : 's'}',
      if (remotes > 0) '$remotes phone remote${remotes == 1 ? '' : 's'}',
      if (ops > 0) '$ops other operator${ops == 1 ? '' : 's'}',
      'PIN ${p.pin.value}',
    ];
    _put(CheckResult('phones', _t('phones'), CheckState.info, parts.join(' · ')));
  }

  // ------------------------------------------------------------------ the laptop

  Future<void> _power() async {
    int? percent;
    bool? onBattery;
    try {
      if (Platform.isMacOS) {
        final r = await Process.run('pmset', ['-g', 'batt']);
        final out = '${r.stdout}';
        if (!out.contains('InternalBattery')) {
          _put(CheckResult('power', _t('power'), CheckState.ok, 'Mains power'));
          return;
        }
        onBattery = out.contains("'Battery Power'");
        percent = int.tryParse(RegExp(r'(\d+)%').firstMatch(out)?.group(1) ?? '');
      } else if (Platform.isWindows) {
        final r = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          r'$b = Get-CimInstance Win32_Battery; if ($b) { "$($b.BatteryStatus) $($b.EstimatedChargeRemaining)" } else { "none" }',
        ]);
        final out = '${r.stdout}'.trim();
        if (out.isEmpty || out == 'none') {
          _put(CheckResult('power', _t('power'), CheckState.ok, 'Mains power'));
          return;
        }
        final parts = out.split(RegExp(r'\s+'));
        onBattery = parts.first == '1'; // 1 = discharging, 2 = on AC
        percent = int.tryParse(parts.length > 1 ? parts[1] : '');
      } else {
        _put(CheckResult('power', _t('power'), CheckState.info, 'Not checked on this system'));
        return;
      }
    } catch (_) {
      _put(CheckResult('power', _t('power'), CheckState.info, 'Could not read the battery'));
      return;
    }
    final pc = percent == null ? '' : ' ($percent%)';
    _put(onBattery == true
        ? CheckResult('power', _t('power'), (percent ?? 0) < 50 ? CheckState.fail : CheckState.warn, 'On battery$pc. Plug the laptop in before the service.')
        : CheckResult('power', _t('power'), CheckState.ok, 'Plugged in$pc'));
  }

  Future<void> _disk() async {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
    int? freeBytes;
    try {
      if (Platform.isWindows) {
        final drive = home.isNotEmpty ? home.substring(0, 1) : 'C';
        final r = await Process.run('powershell', ['-NoProfile', '-Command', '(Get-PSDrive -Name $drive).Free']);
        freeBytes = int.tryParse('${r.stdout}'.trim());
      } else {
        final r = await Process.run('df', ['-k', home.isEmpty ? '/' : home]);
        final lines = '${r.stdout}'.trim().split('\n');
        if (lines.length >= 2) {
          final cols = lines.last.trim().split(RegExp(r'\s+'));
          if (cols.length >= 4) freeBytes = (int.tryParse(cols[3]) ?? 0) * 1024;
        }
      }
    } catch (_) {}
    if (freeBytes == null) {
      _put(CheckResult('disk', _t('disk'), CheckState.info, 'Could not read the free space'));
      return;
    }
    final gb = freeBytes / (1024 * 1024 * 1024);
    final hours = gb / 3.6; // about 3.6 GB an hour at 8 Mbit/s
    final text = '${gb.toStringAsFixed(gb < 10 ? 1 : 0)} GB free · about ${hours < 1 ? '${(hours * 60).round()} minutes' : '${hours.toStringAsFixed(hours < 10 ? 1 : 0)} hours'} of recording';
    _put(gb < 2
        ? CheckResult('disk', _t('disk'), CheckState.fail, '$text. Free some space before recording.')
        : gb < 8
            ? CheckResult('disk', _t('disk'), CheckState.warn, text)
            : CheckResult('disk', _t('disk'), CheckState.ok, text));
  }
}
