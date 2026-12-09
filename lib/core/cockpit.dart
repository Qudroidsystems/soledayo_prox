import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'fonts.dart';
import 'theme.dart';

/// Colours and shape of the console: the SoleXpro studio look, dark or light, in black, white and greys.
/// (The Apple looks are kept for reference but no longer offered.) Read them anywhere with `Cockpit.of(context)`.
@immutable
class Cockpit extends ThemeExtension<Cockpit> {
  const Cockpit({
    required this.bg,
    required this.panel,
    required this.bezel,
    required this.line,
    required this.text,
    required this.muted,
    required this.amber,
    required this.green,
    required this.cyan,
    required this.red,
    required this.isDark,
    this.apple = false,
    this.radius = 10,
  });

  final Color bg; // the console background
  final Color panel; // instrument panels / cards
  final Color bezel; // buttons and fields
  final Color line; // borders / separators
  final Color text;
  final Color muted; // labels
  final Color amber; // caution: remote control, running late, pause
  final Color green; // normal: connected, on time, running
  final Color cyan; // information: messages, network (Apple: the system blue)
  final Color red; // warning: time up, failure, blackout
  final bool isDark;

  /// Apple look: system font, sentence-case labels, rounder corners, soft shadows instead of borders.
  final bool apple;
  final double radius;

  static const dark = Cockpit(
    // SoleXpro studio: black, white and greys only. The four status colours are greys of different
    // brightness: "red" (live, danger) is the brightest, then green, amber and cyan.
    bg: Color(0xFF0B0B0B),
    panel: Color(0xFF141414),
    bezel: Color(0xFF1D1D1D),
    line: Color(0xFF2B2B2B),
    text: Color(0xFFF2F2F2),
    muted: Color(0xFF8C8C8C),
    amber: Color(0xFFCFCFCF),
    green: Color(0xFFE6E6E6),
    cyan: Color(0xFFADADAD),
    red: Color(0xFFFFFFFF),
    isDark: true,
    radius: 8,
  );

  static const light = Cockpit(
    bg: Color(0xFFEDEDED),
    panel: Color(0xFFFFFFFF),
    bezel: Color(0xFFF4F4F4),
    line: Color(0xFFD4D4D4),
    text: Color(0xFF0B0B0B),
    muted: Color(0xFF5E5E5E),
    amber: Color(0xFF333333),
    green: Color(0xFF1A1A1A),
    cyan: Color(0xFF525252),
    red: Color(0xFF000000),
    isDark: false,
    radius: 8,
  );

  /// Apple light: grouped background, white cards, system colours (accessible shades for text).
  static const appleLight = Cockpit(
    bg: Color(0xFFF2F2F7),
    panel: Color(0xFFFFFFFF),
    bezel: Color(0xFFEEEEF1),
    line: Color(0xFFD1D1D6),
    text: Color(0xFF1C1C1E),
    muted: Color(0xFF6C6C70),
    amber: Color(0xFFC93400),
    green: Color(0xFF248A3D),
    cyan: Color(0xFF0058D0),
    red: Color(0xFFD70015),
    isDark: false,
    apple: true,
    radius: 14,
  );

  /// Apple dark: true black, elevated grey cards, the bright dark-mode system colours.
  static const appleDark = Cockpit(
    bg: Color(0xFF000000),
    panel: Color(0xFF1C1C1E),
    bezel: Color(0xFF2C2C2E),
    line: Color(0xFF38383A),
    text: Color(0xFFFFFFFF),
    muted: Color(0xFF98989F),
    amber: Color(0xFFFF9F0A),
    green: Color(0xFF30D158),
    cyan: Color(0xFF0A84FF),
    red: Color(0xFFFF453A),
    isDark: true,
    apple: true,
    radius: 14,
  );

  /// The looks offered in the console's theme menu.
  static const themeNames = {
    'cockpit-dark': 'Studio · Dark',
    'cockpit-light': 'Studio · Light',
  };

  /// Older saved looks (the Apple ones) map onto the black-and-white studio looks.
  static Cockpit byName(String name) => switch (name) {
        'cockpit-light' || 'apple-light' => light,
        _ => dark,
      };

  static Cockpit of(BuildContext context) => Theme.of(context).extension<Cockpit>() ?? dark;

  /// Timer colour for the time left: green, then amber, then red.
  Color forRemaining(double secondsLeft, int warnAt, int dangerAt) =>
      secondsLeft <= dangerAt ? red : (secondsLeft <= warnAt ? amber : green);

  @override
  Cockpit copyWith({Color? bg, Color? panel, Color? text}) => Cockpit(
        bg: bg ?? this.bg,
        panel: panel ?? this.panel,
        bezel: bezel,
        line: line,
        text: text ?? this.text,
        muted: muted,
        amber: amber,
        green: green,
        cyan: cyan,
        red: red,
        isDark: isDark,
        apple: apple,
        radius: radius,
      );

  /// Colours blend smoothly when the user switches theme.
  @override
  Cockpit lerp(covariant ThemeExtension<Cockpit>? other, double t) {
    if (other is! Cockpit) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return Cockpit(
      bg: c(bg, other.bg),
      panel: c(panel, other.panel),
      bezel: c(bezel, other.bezel),
      line: c(line, other.line),
      text: c(text, other.text),
      muted: c(muted, other.muted),
      amber: c(amber, other.amber),
      green: c(green, other.green),
      cyan: c(cyan, other.cyan),
      red: c(red, other.red),
      isDark: t < 0.5 ? isDark : other.isDark,
      apple: t < 0.5 ? apple : other.apple,
      radius: radius + (other.radius - radius) * t,
    );
  }

  /// Theme for the projector / second screens (always dark cockpit).
  static ThemeData theme(Brightness brightness) => themeNamed(brightness == Brightness.dark ? 'cockpit-dark' : 'cockpit-light');

  /// The whole app theme for one of [themeNames]. Also switches the console's label / number fonts.
  static ThemeData themeNamed(String name) {
    final c = byName(name);
    AppFonts.apple = c.apple;
    return c.apple ? _apple(c) : _cockpit(c);
  }

  // Cockpit: UniVite's AppTheme (Poppins), recoloured as an instrument panel.
  static ThemeData _cockpit(Cockpit c) {
    final base = c.isDark ? AppTheme.dark(AppTheme.fallback) : AppTheme.light(AppTheme.fallback);
    // Monochrome scheme, so no Material colour (secondary, containers, tints) brings blue back.
    final mono = ColorScheme.fromSeed(
      seedColor: const Color(0xFF808080),
      brightness: c.isDark ? Brightness.dark : Brightness.light,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    );
    final scheme = mono.copyWith(
      primary: c.amber,
      onPrimary: c.isDark ? const Color(0xFF111111) : Colors.white,
      surface: c.panel,
      onSurface: c.text,
      outline: c.muted,
      outlineVariant: c.line,
      surfaceContainerLowest: c.bezel,
      error: c.red,
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.panel,
      dividerColor: c.line,
      appBarTheme: base.appBarTheme.copyWith(backgroundColor: c.bg, foregroundColor: c.text),
      dialogTheme: DialogThemeData(backgroundColor: c.panel),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.amber, selectionColor: c.amber.withValues(alpha: 0.3)),
      snackBarTheme: _snack(c),
      pageTransitionsTheme: _transitions,
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        fillColor: c.bezel,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c.cyan, width: 1.8)),
      ),
      extensions: [c],
    );
  }

  // Apple: the system font (San Francisco on a Mac / iPhone), system colours, rounded grouped cards.
  static ThemeData _apple(Cockpit c) {
    final brightness = c.isDark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme.fromSeed(seedColor: c.cyan, brightness: brightness).copyWith(
      primary: c.cyan,
      onPrimary: Colors.white,
      surface: c.panel,
      onSurface: c.text,
      outline: c.muted,
      outlineVariant: c.line,
      surfaceContainerLowest: c.bezel,
      error: c.red,
    );
    final base = ThemeData(useMaterial3: true, brightness: brightness, colorScheme: scheme);
    final r = BorderRadius.circular(10);
    return base.copyWith(
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.panel,
      dividerColor: c.line,
      cupertinoOverrideTheme: CupertinoThemeData(brightness: brightness, primaryColor: c.cyan),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
        titleTextStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.text),
      ),
      textTheme: base.textTheme.apply(bodyColor: c.text, displayColor: c.text),
      dialogTheme: DialogThemeData(backgroundColor: c.panel, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.cyan, selectionColor: c.cyan.withValues(alpha: 0.3)),
      snackBarTheme: _snack(c),
      pageTransitionsTheme: _transitions,
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.green : c.line),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.bezel,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(borderRadius: r, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: c.cyan, width: 2)),
      ),
      extensions: [c],
    );
  }

  static SnackBarThemeData _snack(Cockpit c) => SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.isDark ? const Color(0xFF262626) : const Color(0xFF1A1A1A),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(c.apple ? 14 : 10)),
      );

  /// Screens slide in the way they do on a Mac / iPhone, everywhere.
  static const _transitions = PageTransitionsTheme(builders: {
    TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.android: CupertinoPageTransitionsBuilder(),
    TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
    TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
  });
}
