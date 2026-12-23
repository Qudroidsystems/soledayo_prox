import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/led_wall.dart';
import '../controllers/presenter.dart';
import 'crash_log.dart';
import 'output_service.dart';

/// What was on the screens when SoleXpro last stopped without being closed (power cut, crash, forced quit).
class LastSession {
  LastSession(this.j);

  final Map<String, dynamic> j;

  DateTime get at => DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0);
  int get item => (j['item'] as num?)?.toInt() ?? -1;
  String get title => '${j['title'] ?? ''}';
  int get slide => (j['slide'] as num?)?.toInt() ?? -1;
  Map<String, dynamic> get outputs => Map<String, dynamic>.from(j['outputs'] as Map? ?? const {});
  Map<String, dynamic> get countdown => Map<String, dynamic>.from(j['countdown'] as Map? ?? const {});

  bool get hadLive => item >= 0 && title.isNotEmpty;
  bool get hadOutputs => outputs.isNotEmpty;

  /// "Amazing Grace, slide 3" or "the screens".
  String get what => hadLive ? '“$title”${slide >= 0 ? ', slide ${slide + 1}' : ''}' : 'the screens';
}

/// Power-cut recovery: keeps a note of what is live and which output windows are open, every time it
/// changes. If SoleXpro then stops without being closed properly (a power cut, a crash, Force Quit), the
/// next start offers to put everything back: the output windows on their screens, the live item and
/// slide, the background, black / logo / clear, the message and the countdown (still counting to the
/// same moment).
class SessionGuard extends GetxService {
  static SessionGuard get to => Get.isRegistered<SessionGuard>() ? Get.find() : Get.put(SessionGuard(), permanent: true);

  static const _key = 'session_v1';
  static final GetStorage _box = GetStorage();

  /// Offered on the console after an unexpected stop (null = nothing to offer).
  final Rxn<LastSession> offer = Rxn<LastSession>();

  final RxBool resuming = false.obs;

  Worker? _w;
  Timer? _debounce;
  Timer? _beat;
  bool _closing = false;

  /// Reads what the last session left, then starts keeping notes of this one.
  SessionGuard watch() {
    try {
      final raw = _box.read<String>(_key);
      if (raw != null) {
        final last = LastSession(Map<String, dynamic>.from(jsonDecode(raw) as Map));
        final age = DateTime.now().difference(last.at);
        if (last.j['clean'] != true && age < const Duration(hours: 6) && (last.hadLive || last.hadOutputs)) {
          offer.value = last;
          CrashLog.note('Last session ended unexpectedly ${age.inMinutes} min ago during ${last.what}');
        }
      }
    } catch (_) {}
    _save();
    _w = ever(Presenter.to.version, (_) => _saveSoon());
    // Output windows open and close without a presenter change: a note every 10 s as well.
    _beat = Timer.periodic(const Duration(seconds: 10), (_) => _save());
    return this;
  }

  void _saveSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), _save);
  }

  Map<String, dynamic> _snapshot() {
    final p = Presenter.to;
    final outputs = <String, dynamic>{};
    if (Get.isRegistered<OutputService>()) {
      final o = OutputService.to;
      for (final k in [OutputKind.main, OutputKind.stage, OutputKind.ndi]) {
        final ch = o.channel(k);
        if (ch.status.value == OutputStatus.running || ch.status.value == OutputStatus.starting) outputs[k.name] = ch.screenId.value ?? '';
      }
      if (Get.isRegistered<LedWall>()) {
        for (final led in LedWall.to.outputs) {
          final ch = o.ledChannel(led.id);
          if (ch.status.value == OutputStatus.running || ch.status.value == OutputStatus.starting) outputs['led:${led.id}'] = ch.screenId.value ?? '';
        }
      }
    }
    return {
      'at': DateTime.now().millisecondsSinceEpoch,
      'clean': _closing,
      'item': p.liveItemIndex.value,
      'title': p.liveItem.value?.title ?? '',
      'slide': p.liveSlide.value,
      'black': p.black.value,
      'logo': p.logo.value,
      'clear': p.clearText.value,
      'clearBg': p.clearBackground.value,
      'bg': p.bgMedia.value,
      'message': p.screenMessage.value,
      'countdown': {
        'set': p.countdownSet.value,
        'running': p.countdownRunning.value,
        'end': p.countdownEndMs.value,
        'left': p.countdownLeftMs.value,
        'label': p.countdownLabel.value,
      },
      'outputs': outputs,
    };
  }

  void _save() {
    // While an offer is open, keep the old note: a second crash before answering must not lose it.
    if (offer.value != null && !_closing) return;
    // In rehearsal the congregation's screens were held: a rehearsal is not something to put back.
    if (Presenter.to.rehearsal.value && !_closing) return;
    try {
      _box.write(_key, jsonEncode(_snapshot()));
    } catch (_) {}
  }

  /// SoleXpro is closing properly: nothing to offer next time.
  void closedCleanly() {
    _closing = true;
    offer.value = null;
    _debounce?.cancel();
    _save();
  }

  void dismiss() {
    offer.value = null;
    _save();
  }

  /// Puts the last session back.
  Future<void> resume() async {
    final last = offer.value;
    if (last == null || resuming.value) return;
    resuming.value = true;
    CrashLog.note('Resuming the last session (${last.what})');
    try {
      final p = Presenter.to;
      // 1. The output windows, on the same screens.
      if (Get.isRegistered<OutputService>()) {
        final o = OutputService.to;
        String? screen(Object? v) => '$v'.isEmpty ? null : '$v';
        for (final e in last.outputs.entries) {
          if (e.key.startsWith('led:')) {
            final id = e.key.substring(4);
            final led = Get.isRegistered<LedWall>() ? LedWall.to.outputs.firstWhereOrNull((x) => x.id == id) : null;
            if (led != null && o.ledChannel(id).status.value != OutputStatus.running) await o.openLed(id, label: led.name, screenId: screen(e.value));
            continue;
          }
          final kind = OutputKind.values.firstWhereOrNull((k) => k.name == e.key);
          if (kind != null && o.channel(kind).status.value != OutputStatus.running) await o.open(kind, screenId: screen(e.value));
        }
      }
      // 2. What was live: the same item (found by its title if the schedule moved) and slide.
      if (last.hadLive) {
        var i = last.item;
        if (i >= p.schedule.length || p.schedule[i].title != last.title) i = p.schedule.indexWhere((x) => x.title == last.title);
        if (i >= 0) {
          p.goLiveScheduleItem(i);
          if (last.slide > 0) p.gotoLiveSlide(last.slide);
        }
      }
      // 3. Background, message, black / logo / clear.
      final bg = '${last.j['bg'] ?? ''}';
      if (bg.isNotEmpty) {
        final m = p.media.firstWhereOrNull((x) => x.file == bg);
        if (m != null) p.setBackgroundMedia(m);
      }
      final msg = '${last.j['message'] ?? ''}';
      if (msg.isNotEmpty) p.showScreenMessage(msg);
      if (last.j['clear'] == true && !p.clearText.value) p.toggleClearText();
      if (last.j['clearBg'] == true && !p.clearBackground.value) p.toggleClearBackground();
      if (last.j['logo'] == true && !p.logo.value) p.toggleLogo();
      if (last.j['black'] == true && !p.black.value) p.toggleBlack();
      // 4. The countdown, still counting to the same moment.
      final c = last.countdown;
      if (c['set'] == true) {
        final label = '${c['label'] ?? ''}';
        final now = DateTime.now().millisecondsSinceEpoch;
        if (c['running'] == true) {
          final end = (c['end'] as num?)?.toInt() ?? 0;
          if (end > now) p.startCountdown(Duration(milliseconds: end - now), label: label);
        } else {
          final left = (c['left'] as num?)?.toInt() ?? 0;
          if (left > 0) {
            p.startCountdown(Duration(milliseconds: left), label: label);
            p.toggleCountdown(); // paused, as it was
          }
        }
      }
      p.say('Back where you were: ${last.what}');
    } catch (e, s) {
      CrashLog.error(e, s, where: 'session resume');
    } finally {
      resuming.value = false;
      offer.value = null;
      _save();
    }
  }

  @override
  void onClose() {
    _w?.dispose();
    _beat?.cancel();
    _debounce?.cancel();
    super.onClose();
  }
}
