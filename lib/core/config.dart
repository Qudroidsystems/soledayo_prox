import 'dart:io';

/// App-wide settings for SOLEDAYO ProX.
class AppConfig {
  AppConfig._();

  static const String appName = 'SOLEDAYO ProX';

  /// The wordmark: "SOLEDAYO PRO" in light capitals, then the gold X.
  static const String nameMain = 'SOLEDAYO PRO';

  static const String vendor = 'Qudroid Systems'; // developed by
  static const String owner = 'THE EXPRESSION CHURCH'; // owned by
  static const String honoree = 'Pastor Soledayo Ilemobayo';
  static const String portrait = 'assets/images/soledayo_portrait.png';
  static const String portraitOnDark = 'assets/images/soledayo_portrait_on_dark.png';
  static const String version = '0.1.0';

  /// Port for phones / stage displays / browsers on the church Wi-Fi (SOLEDAYO X uses 4545).
  static const int port = int.fromEnvironment('PROX_PORT', defaultValue: 4646);

  static bool get isDesktop => Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// In an output window: true when it is the stage display (else the main screen).
  static bool get isStageOutput => Platform.environment['PROX_OUTPUT'] == 'stage' || Platform.executableArguments.contains('--stage');

  /// In an output window: the LED output it draws ('' = not an LED output).
  static String get ledOutputId => Platform.environment['PROX_OUTPUT'] == 'led' ? (Platform.environment['PROX_LED'] ?? '') : '';
}

/// How this copy of the app is running.
enum AppMode {
  /// The operator's laptop: library, schedule, preview and live control.
  operator,

  /// An output window (main screen, stage display…), started by the operator as a second copy of the app.
  output;

  static AppMode detect(List<String> args) {
    final output = args.contains('--output') || Platform.environment['PROX_MODE'] == 'output';
    return output && AppConfig.isDesktop ? AppMode.output : AppMode.operator;
  }
}
