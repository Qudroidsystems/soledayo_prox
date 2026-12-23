import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'core/cockpit.dart';
import 'core/config.dart';
import 'core/storage.dart';
import 'screens/intro_screen.dart';
import 'screens/led/led_wall_screen.dart';
import 'screens/operator/operator_screen.dart';
import 'screens/output/output_screens.dart';
import 'screens/output/ndi_output_screen.dart';

class ProxApp extends StatelessWidget {
  const ProxApp({super.key, required this.mode, this.stage = false, this.led = false, this.ndi = false});

  final AppMode mode;

  /// Output windows only: the stage display instead of the main screen.
  final bool stage;

  /// Output windows only: an LED wall output.
  final bool led;

  /// Output windows only: the NDI output.
  final bool ndi;

  @override
  Widget build(BuildContext context) {
    final output = mode == AppMode.output;
    return GetMaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      // Cockpit or Apple, dark or light (chosen from the palette menu). Output windows are always dark.
      theme: Cockpit.themeNamed(output ? 'studio-dark' : Store.themeName, prefs: !output),
      themeMode: ThemeMode.light,
      defaultTransition: Transition.cupertino,
      transitionDuration: const Duration(milliseconds: 350),
      initialRoute: output ? (ndi ? '/ndi' : (led ? '/led' : (stage ? '/stage' : '/output'))) : '/intro',
      getPages: [
        GetPage(name: '/intro', page: () => const IntroScreen(), transition: Transition.fadeIn),
        GetPage(name: '/operator', page: () => const OperatorScreen(), transition: Transition.fadeIn, transitionDuration: const Duration(milliseconds: 900)),
        GetPage(name: '/output', page: () => const MainOutputScreen(), transition: Transition.fadeIn),
        GetPage(name: '/stage', page: () => const StageOutputScreen(), transition: Transition.fadeIn),
        GetPage(name: '/ndi', page: () => const NdiOutputScreen(), transition: Transition.fadeIn),
        GetPage(name: '/led', page: () => const LedOutputScreen(), transition: Transition.fadeIn),
        GetPage(name: '/led-wall', page: () => const LedWallScreen(), transition: Transition.fadeIn),
      ],
    );
  }
}
