import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'crash_log.dart';

/// Nothing quits the console without asking: the red close button, ⌘Q, ⌘W and any quit that a
/// plugin or the system asks for all come here first. During a service, closing SoleXpro by
/// accident would black out the screens.
class QuitGuard {
  QuitGuard._();

  static bool _allowed = false;
  static bool _asking = false;
  static AppLifecycleListener? _listener;

  /// Run just before quitting (save the schedule, close the output windows).
  static FutureOr<void> Function()? beforeQuit;

  /// Called by the window's close button handler, which then destroys the window when this returns true.
  static Future<bool> confirm({String why = 'close'}) async {
    if (_allowed) return true;
    if (_asking) return false;
    _asking = true;
    CrashLog.note('Quit requested ($why)');
    try {
      final ctx = Get.overlayContext ?? Get.context;
      if (ctx == null) return _allow();
      final ok = await showDialog<bool>(
        context: ctx,
        barrierDismissible: true,
        builder: (c) => AlertDialog(
          title: const Text('Quit SoleXpro?'),
          content: const Text('The audience and stage screens will close too.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Keep working')),
            FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Quit')),
          ],
        ),
      );
      if (ok == true) return _allow();
      CrashLog.note('Quit cancelled');
      return false;
    } catch (e, s) {
      CrashLog.error(e, s, where: 'quit dialog');
      return false;
    } finally {
      _asking = false;
    }
  }

  static Future<bool> _allow() async {
    _allowed = true;
    try {
      await beforeQuit?.call();
    } catch (e, s) {
      CrashLog.error(e, s, where: 'before quit');
    }
    CrashLog.cleanExit();
    return true;
  }

  static void install() {
    _listener ??= AppLifecycleListener(
      onExitRequested: () async => await confirm(why: 'system') ? AppExitResponse.exit : AppExitResponse.cancel,
    );
  }
}
