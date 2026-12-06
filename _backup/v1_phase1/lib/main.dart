import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import 'app.dart';
import 'controllers/output_client.dart';
import 'controllers/presenter.dart';
import 'core/config.dart';
import 'services/display_window.dart';
import 'services/output_service.dart';

/// SOLEDAYO ProX — church presentation software (songs, Bible, media, multi-screen output).
///
/// One app, two modes:
///  - operator: the console on the laptop (library, schedule, preview, live) and the network hub
///  - output: a second copy of the app, full screen on the projector / TV or the stage monitor
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await GetStorage.init();

  final mode = AppMode.detect(args);
  if (mode == AppMode.output) {
    await DisplayWindow.setup();
    final stage = AppConfig.isStageOutput || args.contains('--stage');
    Get.put(OutputClient(role: stage ? 'stage' : 'output', name: DisplayWindow.screenLabel), permanent: true);
    runApp(ProxApp(mode: mode, stage: stage));
  } else {
    await Get.putAsync(() => OutputService().start(), permanent: true);
    await Get.putAsync(() => Presenter().start(), permanent: true);
    runApp(ProxApp(mode: mode));
  }
}
