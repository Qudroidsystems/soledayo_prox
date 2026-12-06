import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'core/cockpit.dart';
import 'core/config.dart';
import 'core/storage.dart';
import 'screens/operator/operator_screen.dart';

class ProxApp extends StatelessWidget {
  const ProxApp({super.key, required this.mode});

  final AppMode mode;

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      // Cockpit or Apple, dark or light (chosen from the palette menu). Output windows are always dark.
      theme: Cockpit.themeNamed(mode == AppMode.output ? 'cockpit-dark' : Store.themeName),
      themeMode: ThemeMode.light,
      defaultTransition: Transition.cupertino,
      transitionDuration: const Duration(milliseconds: 350),
      initialRoute: mode == AppMode.output ? '/output' : '/operator',
      getPages: [
        GetPage(name: '/operator', page: () => const OperatorScreen(), transition: Transition.fadeIn),
        GetPage(name: '/output', page: () => const OutputPlaceholder(), transition: Transition.fadeIn),
      ],
    );
  }
}
