import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'controllers/account.dart';
import 'controllers/led_wall.dart';
import 'controllers/output_client.dart';
import 'controllers/presenter.dart';
import 'core/config.dart';
import 'services/display_window.dart';
import 'services/media_store.dart';
import 'services/output_service.dart';
import 'services/verse_listener.dart';
import 'services/song_follower.dart';
import 'services/recorder.dart';
import 'data/models.dart';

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
    final led = AppConfig.ledOutputId;
    Get.put(OutputClient(role: led.isNotEmpty ? 'led' : (stage ? 'stage' : 'output'), name: DisplayWindow.screenLabel, ledId: led), permanent: true);
    runApp(ProxApp(mode: mode, stage: stage, led: led.isNotEmpty));
  } else {
    await Get.putAsync(() => OutputService().start(), permanent: true);
    await Get.putAsync(() => Account().start(), permanent: true); // church account and roles (optional)
    await Get.putAsync(() => Presenter().start(), permanent: true);
    await Get.putAsync(() => LedWall().start(), permanent: true); // LED wall layouts, zones and outputs
    // Verse detection: suggestions from what the preacher says; auto-preview puts them in the slide grid.
    final listener = Get.put(VerseListener(), permanent: true);
    // Matching what the preacher reads aloud works on the English KJV, whichever version is on the screens.
    listener.bible = () => Presenter.to.kjv.value ?? Presenter.to.bible.value;
    // Lyrics follow the singing; scripture follows the sermon (auto-live).
    final follower = Get.put(SongFollower(), permanent: true);
    listener.onWords = follower.heard;
    listener.onSuggestion = (v) {
      final p = Presenter.to;
      final singing = follower.on.value && p.liveItem.value?.kind == ScheduleKind.song;
      if (listener.autoLive.value && v.ref.from != null && !singing) {
        p.showPassage(v.ref, live: true);
      } else if (listener.autoPreview.value) {
        p.showPassage(v.ref);
      }
    };
    await Get.putAsync(() => Recorder().start(), permanent: true); // recording the live output
    runApp(ProxApp(mode: mode));
  }
}
