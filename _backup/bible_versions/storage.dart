import 'dart:math';

import 'package:get_storage/get_storage.dart';

/// Small settings kept on the device (the big data — songs, saved schedules — lives in SQLite).
class Store {
  Store._();

  static final GetStorage _box = GetStorage();

  static const _theme = 'theme_name';
  static const _pin = 'remote_pin';
  static const _background = 'slide_background';
  static const _font = 'slide_font';
  static const _footer = 'slide_footer';
  static const _schedule = 'current_schedule';
  static const _timerMode = 'timer_mode';
  static const _timerHost = 'timer_host';
  static const _transition = 'slide_transition';
  static const _versesPerSlide = 'verses_per_slide';
  static const _videoVolume = 'video_volume';
  static const _timerPin = 'timer_pin';
  static const _timerFollow = 'timer_follow';
  static const _timerMirror = 'timer_mirror_messages';
  static const _videoEnd = 'video_end_action';
  static const _videoMeta = 'video_meta';
  static const _recentRefs = 'recent_refs';
  static const _transitionMs = 'slide_transition_ms';

  /// The console look: cockpit-dark | cockpit-light | apple-light | apple-dark.
  static String get themeName => _box.read<String>(_theme) ?? 'cockpit-dark';
  static Future<void> setThemeName(String v) => _box.write(_theme, v);

  /// PIN phones must type to control the presentation (made up the first time).
  static String get pin {
    final p = _box.read<String>(_pin);
    if (p != null && p.length == 4) return p;
    final made = (1000 + Random().nextInt(9000)).toString();
    _box.write(_pin, made);
    return made;
  }

  static Future<void> setPin(String v) => _box.write(_pin, v);

  static int get background => _box.read<int>(_background) ?? 0;
  static Future<void> setBackground(int v) => _box.write(_background, v);

  static String get font => _box.read<String>(_font) ?? 'Poppins';
  static Future<void> setFont(String v) => _box.write(_font, v);

  /// Show the small credit line (song title · author, or the Bible reference) under the text.
  static bool get showFooter => _box.read<bool>(_footer) ?? true;
  static Future<void> setShowFooter(bool v) => _box.write(_footer, v);

  /// Which timer the stage display shows: auto | x | prox | off.
  static String get timerMode => _box.read<String>(_timerMode) ?? 'auto';
  static Future<void> setTimerMode(String v) => _box.write(_timerMode, v);

  /// Where SOLEDAYO X runs (empty = this laptop).
  static String get timerHost => _box.read<String>(_timerHost) ?? '';
  static Future<void> setTimerHost(String v) => _box.write(_timerHost, v);

  /// cut | fade | slide | zoom, and its length in milliseconds.
  static String get transition => _box.read<String>(_transition) ?? 'fade';
  static Future<void> setTransition(String v) => _box.write(_transition, v);
  static int get transitionMs => _box.read<int>(_transitionMs) ?? 300;
  static Future<void> setTransitionMs(int v) => _box.write(_transitionMs, v);

  /// Bible verses on each slide (1–3).
  static int get versesPerSlide => _box.read<int>(_versesPerSlide) ?? 1;
  static Future<void> setVersesPerSlide(int v) => _box.write(_versesPerSlide, v);

  /// The last passages shown ("John 3:16–18"), newest first.
  static List<String> get recentRefs => ((_box.read<List>(_recentRefs)) ?? const []).map((e) => e.toString()).toList();
  static Future<void> setRecentRefs(List<String> v) => _box.write(_recentRefs, v);

  /// Video sound on the main output, 0–100.
  static int get videoVolume => _box.read<int>(_videoVolume) ?? 100;
  static Future<void> setVideoVolume(int v) => _box.write(_videoVolume, v);

  /// What happens when a video ends: hold | next | black | logo.
  static String get videoEndAction => _box.read<String>(_videoEnd) ?? 'hold';
  static Future<void> setVideoEndAction(String v) => _box.write(_videoEnd, v);

  /// Lengths and trim points of the videos (JSON: file → {d, in, out}).
  static String? get videoMeta => _box.read<String>(_videoMeta);
  static Future<void> setVideoMeta(String v) => _box.write(_videoMeta, v);

  /// SOLEDAYO X's PIN, to control it from another computer.
  static String get timerPin => _box.read<String>(_timerPin) ?? '';
  static Future<void> setTimerPin(String v) => _box.write(_timerPin, v);

  /// Move SOLEDAYO X to the matching segment when a schedule item goes live.
  static bool get timerFollow => _box.read<bool>(_timerFollow) ?? false;
  static Future<void> setTimerFollow(bool v) => _box.write(_timerFollow, v);

  /// Send stage messages to the SOLEDAYO X screen too.
  static bool get timerMirror => _box.read<bool>(_timerMirror) ?? false;
  static Future<void> setTimerMirror(bool v) => _box.write(_timerMirror, v);

  /// The schedule being worked on (JSON), restored when the app opens again.
  static String? get currentSchedule => _box.read<String>(_schedule);
  static Future<void> setCurrentSchedule(String v) => _box.write(_schedule, v);
}
