import 'dart:io';

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

/// Places the display window on the chosen screen (projector / TV) and fills it.
///
/// It does NOT use macOS full-screen mode (which moves the window to its own Space and can leave the
/// projector blank); instead it makes a borderless window exactly the size of that screen.
/// With only one screen it opens as a normal window, so the controller stays visible.
/// Everything it does is printed, and the laptop shows those lines if something goes wrong.
class DisplayWindow {
  DisplayWindow._();

  /// "EPSON Projector 1920×1080", reported to the laptop.
  static String screenLabel = 'Display';
  static bool onOwnScreen = false;

  static Future<void> setup() async {
    stdout.writeln('Display window starting (pid $pid)');
    await windowManager.ensureInitialized();

    // The NDI output: a small monitor window on the laptop's own screen, never on the projector.
    if (Platform.environment['PROX_OUTPUT'] == 'ndi') {
      screenLabel = 'NDI output';
      onOwnScreen = false;
      const ndiOptions = WindowOptions(
        title: 'SoleXpro — NDI output',
        backgroundColor: Color(0xFF101418),
        size: Size(760, 300),
        minimumSize: Size(560, 240),
        titleBarStyle: TitleBarStyle.normal,
      );
      await windowManager.waitUntilReadyToShow(ndiOptions, () async {
        await windowManager.show();
        stdout.writeln('NDI window shown');
      });
      return;
    }

    Display? target;
    var isPrimary = true;
    try {
      final wanted = Platform.environment['CHURCH_TIMER_SCREEN'] ?? '';
      final primary = await screenRetriever.getPrimaryDisplay();
      final all = await screenRetriever.getAllDisplays();
      stdout.writeln('Screens found: ${all.length}');
      for (final d in all) {
        if (d.id == wanted) target = d;
      }
      if (target == null) {
        for (final d in all) {
          if (d.id != primary.id) {
            target = d;
            break;
          }
        }
      }
      target ??= primary;
      isPrimary = target.id == primary.id;
    } catch (e) {
      stdout.writeln('Could not read the screens: $e');
    }

    onOwnScreen = target != null && !isPrimary;
    final size = target?.size;
    final rawName = (target?.name ?? '').trim();
    final name = rawName.isEmpty ? (isPrimary ? 'Main screen' : 'Second screen') : rawName;
    screenLabel = size == null ? name : '$name ${size.width.round()}×${size.height.round()}';
    stdout.writeln('Using: $screenLabel (${onOwnScreen ? 'secondary' : 'primary'})');

    final options = WindowOptions(
      title: 'SoleXpro — Output',
      backgroundColor: Colors.black,
      size: const Size(960, 540),
      center: !onOwnScreen,
      titleBarStyle: onOwnScreen ? TitleBarStyle.hidden : TitleBarStyle.normal,
      windowButtonVisibility: !onOwnScreen,
    );

    final chosen = target;
    await windowManager.waitUntilReadyToShow(options, () async {
      if (onOwnScreen && chosen != null) {
        final pos = chosen.visiblePosition ?? Offset.zero;
        final area = chosen.visibleSize ?? chosen.size;
        stdout.writeln('Placing window at ${pos.dx},${pos.dy} size ${area.width}×${area.height}');
        await windowManager.setBounds(Rect.fromLTWH(pos.dx, pos.dy, area.width, area.height));
      }
      await windowManager.show();
      await windowManager.focus();
      stdout.writeln('Display window shown');
      WidgetsBinding.instance.scheduleForcedFrame();
    });

    // Once more after the window has settled on the projector: same place and size, and draw again.
    if (onOwnScreen && chosen != null) {
      Future<void>.delayed(const Duration(milliseconds: 1200), () async {
        final pos = chosen.visiblePosition ?? Offset.zero;
        final area = chosen.visibleSize ?? chosen.size;
        await windowManager.setBounds(Rect.fromLTWH(pos.dx, pos.dy, area.width, area.height));
        final b = await windowManager.getBounds();
        stdout.writeln('Window now at ${b.left},${b.top} size ${b.width}×${b.height}');
        WidgetsBinding.instance.scheduleForcedFrame();
      });
    }
  }

  /// F key on the display: switch to true full screen and back (some projectors prefer it).
  static Future<void> toggleFullScreen() async {
    final full = await windowManager.isFullScreen();
    await windowManager.setFullScreen(!full);
  }
}
