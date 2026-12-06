import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'controllers/account.dart';
import 'controllers/output_client.dart';
import 'controllers/presenter.dart';
import 'core/config.dart';
import 'services/display_window.dart';
import 'services/media_store.dart';
import 'services/output_service.dart';
import 'services/verse_listener.dart';

/// SOLEDAYO ProX — church presentation software (songs, Bible, media, multi-screen output).
///
/// One app, two modes:
///  - operator: the console on the laptop (library, schedule, preview, live) and the network hub
///  - output: a second copy of the app, full screen on the projector / TV or the stage monitor
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  await GetStorage.init();
  MediaKit.ensureInitialized(); // video playback
  await MediaStore.init(); // pictures, videos and imported slides

  final mode = AppMode.detect(args);
  if (mode == AppMode.output) {
    await DisplayWindow.setup();
    final stage = AppConfig.isStageOutput || args.contains('--stage');
    Get.put(OutputClient(role: stage ? 'stage' : 'output', name: DisplayWindow.screenLabel), permanent: true);
    runApp(ProxApp(mode: mode, stage: stage));
  } else {
    await Get.putAsync(() => OutputService().start(), permanent: true);
    await Get.putAsync(() => Account().start(), permanent: true); // church account and roles (optional)
    await Get.putAsync(() => Presenter().start(), permanent: true);
    // Verse detection: suggestions from what the preacher says; auto-preview puts them in the slide grid.
    final listener = Get.put(VerseListener(), permanent: true);
    listener.bible = () => Presenter.to.bible.value;
    listener.onSuggestion = (v) {
      if (listener.autoPreview.value) Presenter.to.showPassage(v.ref);
    };
    runApp(ProxApp(mode: mode));
  }
}
