import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'core/cockpit.dart';
import 'core/config.dart';
import 'core/storage.dart';
import 'screens/operator/operator_screen.dart';
import 'screens/output/output_screens.dart';

class ProxApp extends StatelessWidget {
  const ProxApp({super.key, required this.mode, this.stage = false});

  final AppMode mode;

  /// Output windows only: the stage display instead of the main screen.
  final bool stage;

  @override
  Widget build(BuildContext context) {
    final output = mode == AppMode.output;
    return GetMaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      // Cockpit or Apple, dark or light (chosen from the palette menu). Output windows are always dark.
      theme: Cockpit.themeNamed(output ? 'cockpit-dark' : Store.themeName),
      themeMode: ThemeMode.light,
      defaultTransition: Transition.cupertino,
      transitionDuration: const Duration(milliseconds: 350),
      initialRoute: output ? (stage ? '/stage' : '/output') : '/operator',
      getPages: [
        GetPage(name: '/operator', page: () => const OperatorScreen(), transition: Transition.fadeIn),
        GetPage(name: '/output', page: () => const MainOutputScreen(), transition: Transition.fadeIn),
        GetPage(name: '/stage', page: () => const StageOutputScreen(), transition: Transition.fadeIn),
      ],
    );
  }
}
