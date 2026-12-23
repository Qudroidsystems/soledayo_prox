import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'crash_log.dart';
import 'cue_macros.dart';

/// One cue that runs by itself at a time of day: "Sundays 9:55 · Pre-service loop".
class TimedCue {
  TimedCue({required this.id, required this.cueId, this.hour = 9, this.minute = 55, Set<int>? days, this.on = true, this.lastRun = ''})
      : days = days ?? <int>{};

  final String id;
  String cueId;
  int hour, minute;

  /// Weekdays (1 = Monday … 7 = Sunday). Empty: every day.
  Set<int> days;
  bool on;

  /// The date it last ran ("2026-12-20"), so it runs once a day.
  String lastRun;

  String get time => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  static const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String get daysText {
    if (days.isEmpty || days.length == 7) return 'Every day';
    const full = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];
    if (days.length == 1) return full[days.first - 1];
    return (days.toList()..sort()).map((d) => dayNames[d - 1]).join(' ');
  }

  bool runsOn(DateTime d) => days.isEmpty || days.contains(d.weekday);

  /// When it runs next, from [now].
  DateTime nextAfter(DateTime now) {
    for (var add = 0; add < 8; add++) {
      final d = DateTime(now.year, now.month, now.day + add, hour, minute);
      if (!runsOn(d)) continue;
      if (d.isAfter(now) || (add == 0 && lastRun != _date(now) && now.difference(d) < const Duration(minutes: 2))) return d;
    }
    return DateTime(now.year, now.month, now.day + 7, hour, minute);
  }

  static String _date(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {'id': id, 'cue': cueId, 'h': hour, 'm': minute, 'days': days.toList(), 'on': on, 'last': lastRun};

  factory TimedCue.fromJson(Map<String, dynamic> j) => TimedCue(
        id: '${j['id']}',
        cueId: '${j['cue'] ?? ''}',
        hour: ((j['h'] as num?)?.toInt() ?? 9).clamp(0, 23),
        minute: ((j['m'] as num?)?.toInt() ?? 0).clamp(0, 59),
        days: {for (final d in (j['days'] as List? ?? const [])) if (d is num && d >= 1 && d <= 7) d.toInt()},
        on: j['on'] != false,
        lastRun: '${j['last'] ?? ''}',
      );
}

/// Timed cues: cues that run by themselves at a time of day ("at 9:55 start the pre-service loop, at
/// 9:59 the countdown, at 10:00 the welcome"). A card shows a minute before, with Skip. They run on the
/// main laptop only (a joined laptop never runs them twice), and once a day each; one missed by up to
/// two minutes (SoleXpro just opened) still runs.
class TimedCues extends GetxService {
  static TimedCues get to => Get.isRegistered<TimedCues>() ? Get.find() : Get.put(TimedCues(), permanent: true);

  static const _key = 'timed_cues_v1';
  static final GetStorage _box = GetStorage();

  final RxList<TimedCue> items = <TimedCue>[].obs;

  /// Off for the day (a service that runs differently): nothing runs until tomorrow.
  final RxString pausedOn = ''.obs;

  /// The next one to run within a minute, for the card; and the one after it, for the chip.
  final Rxn<TimedCue> soon = Rxn<TimedCue>();
  final Rxn<DateTime> soonAt = Rxn<DateTime>();
  final Rxn<TimedCue> next = Rxn<TimedCue>();
  final Rxn<DateTime> nextAt = Rxn<DateTime>();

  /// Skipped this time (id → date).
  final Map<String, String> _skipped = {};

  Timer? _tick;

  TimedCues watch() {
    try {
      final raw = _box.read<String>(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        items.assignAll([for (final t in (j['items'] as List? ?? const [])) TimedCue.fromJson(Map<String, dynamic>.from(t as Map))]);
        pausedOn.value = '${j['paused'] ?? ''}';
      }
    } catch (_) {}
    _tick = Timer.periodic(const Duration(seconds: 2), (_) => _check());
    _check();
    return this;
  }

  void save() {
    _box.write(_key, jsonEncode({'items': [for (final t in items) t.toJson()], 'paused': pausedOn.value}));
    items.refresh();
    _check();
  }

  String get _today => TimedCue._date(DateTime.now());

  bool get pausedToday => pausedOn.value == _today;

  void pauseToday(bool pause) {
    pausedOn.value = pause ? _today : '';
    save();
  }

  void add(TimedCue t) {
    items.add(t);
    _sort();
    save();
  }

  void remove(TimedCue t) {
    items.remove(t);
    save();
  }

  void changed() {
    _sort();
    save();
  }

  void _sort() => items.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));

  /// Not this time.
  void skip(TimedCue t) {
    _skipped[t.id] = _today;
    t.lastRun = _today;
    save();
  }

  /// Now, without waiting.
  void runNow(TimedCue t) {
    t.lastRun = _today;
    save();
    _fire(t);
  }

  Cue? cueOf(TimedCue t) => CueMacros.to.cues.firstWhereOrNull((c) => c.id == t.cueId);

  void _check() {
    final now = DateTime.now();
    final active = items.where((t) => t.on && cueOf(t) != null).toList();
    // The next ones, for the chip and the card.
    TimedCue? first;
    DateTime? firstAt;
    for (final t in active) {
      final at = t.nextAfter(now);
      if (firstAt == null || at.isBefore(firstAt)) {
        first = t;
        firstAt = at;
      }
    }
    next.value = first;
    nextAt.value = firstAt;
    final inAMinute = firstAt != null && firstAt.difference(now) <= const Duration(seconds: 60) && !pausedToday && !Presenter.to.joinedToMain;
    soon.value = inAMinute ? first : null;
    soonAt.value = inAMinute ? firstAt : null;

    if (pausedToday || Presenter.to.joinedToMain) return;
    for (final t in active) {
      if (!t.runsOn(now) || t.lastRun == _today || _skipped[t.id] == _today) continue;
      final at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
      final late = now.difference(at);
      if (late.isNegative || late > const Duration(minutes: 2)) continue;
      t.lastRun = _today;
      save();
      _fire(t);
    }
  }

  void _fire(TimedCue t) {
    final cue = cueOf(t);
    if (cue == null) return;
    CrashLog.note('Timed cue ${t.time}: ${cue.name}');
    Presenter.to.say('${t.time} · ${cue.name}');
    CueMacros.to.run(cue);
  }

  @override
  void onClose() {
    _tick?.cancel();
    super.onClose();
  }
}
