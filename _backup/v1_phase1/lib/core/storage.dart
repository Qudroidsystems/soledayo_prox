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

  /// The schedule being worked on (JSON), restored when the app opens again.
  static String? get currentSchedule => _box.read<String>(_schedule);
  static Future<void> setCurrentSchedule(String v) => _box.write(_schedule, v);
}
