import 'package:get_storage/get_storage.dart';

/// Small settings kept on the device (the big data — songs, Bibles, schedules — will live in SQLite).
class Store {
  Store._();

  static final GetStorage _box = GetStorage();

  static const _theme = 'theme_name';

  /// The console look: cockpit-dark | cockpit-light | apple-light | apple-dark.
  static String get themeName => _box.read<String>(_theme) ?? 'cockpit-dark';
  static Future<void> setThemeName(String v) => _box.write(_theme, v);
}
