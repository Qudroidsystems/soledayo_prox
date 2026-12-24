import 'dart:async';

import 'widgets/word_study.dart';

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
import 'core/storage.dart';
import 'services/license_service.dart';
import 'services/display_window.dart';
import 'services/media_store.dart';
import 'services/output_service.dart';
import 'services/verse_listener.dart';
import 'services/live_captions.dart';
import 'services/social_link.dart';
import 'services/live_stream.dart';
import 'services/band_view.dart';
import 'services/hardware_control.dart';
import 'services/ai_assist.dart';
import 'services/collab_sync.dart';
import 'services/cue_macros.dart';
import 'services/output_history.dart';
import 'services/osc_control.dart';
import 'services/screen_geometry.dart';
import 'services/audience.dart';
import 'services/session_guard.dart';
import 'services/timed_cues.dart';
import 'services/walk_in_music.dart';
import 'services/whisper_transcriber.dart';
import 'services/screen_props.dart';
import 'services/sermon_points.dart';
import 'services/slide_deck.dart';
import 'services/sermon_summary.dart';
import 'services/song_reports.dart';
import 'services/follow_along.dart';
import 'services/service_log.dart';
import 'services/emphasis.dart';
import 'services/read_aloud.dart';
import 'services/crash_log.dart';
import 'services/quit_guard.dart';
import 'services/read_along.dart';
import 'screens/operator/appearance_settings.dart';
import 'services/song_follower.dart';
import 'services/recorder.dart';
import 'services/operator_link.dart';
import 'services/connect_hub.dart';
import 'services/presenter_cloud.dart';
import 'data/models.dart';
import 'services/activity_log.dart';
import 'services/team.dart';
import 'services/rooms.dart';
import 'services/bible_packs.dart';
import 'services/announcements.dart';
import 'services/giving.dart';
import 'services/sermon_archive.dart';
import 'services/cloud_backup.dart';

/// SoleXpro — church presentation software (songs, Bible, media, multi-screen output).
///
/// One app, two modes:
///  - operator: the console on the laptop (library, schedule, preview, live) and the network hub
///  - output: a second copy of the app, full screen on the projector / TV or the stage monitor
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final mode0 = AppMode.detect(args);
  await CrashLog.init(role: mode0 == AppMode.output ? 'output' : 'operator');
  CrashLog.install();
  await GetStorage.init();
  MediaKit.ensureInitialized(); // video playback
  await MediaStore.init(); // pictures, videos and imported slides

  final mode = AppMode.detect(args);
  if (mode == AppMode.output) {
    await DisplayWindow.setup();
    final stage = AppConfig.isStageOutput || args.contains('--stage');
    final led = AppConfig.ledOutputId;
    final ndi = AppConfig.isNdiOutput;
    Get.put(OutputClient(role: ndi ? 'ndi' : (led.isNotEmpty ? 'led' : (stage ? 'stage' : 'output')), name: DisplayWindow.screenLabel, ledId: led), permanent: true);
    runApp(ProxApp(mode: mode, stage: stage, led: led.isNotEmpty, ndi: ndi));
  } else {
    await Get.putAsync(() => LicenseService().start(), permanent: true); // free trial and licence (SoleXpro website)
    await Get.putAsync(() => OutputService().start(), permanent: true);
    await Get.putAsync(() => Account().start(), permanent: true); // church account and roles (optional)
    await Get.putAsync(() => ActivityLog().start(), permanent: true); // who did what (Church › Team & activity)
    Get.put(Team(), permanent: true).start(); // team logins with PINs when there is no church server
    await Get.putAsync(() => OperatorLink().start(), permanent: true); // joining another SoleXpro as a second operator
    await Get.putAsync(() => Presenter().start(), permanent: true);
    await Get.putAsync(() => LedWall().start(), permanent: true); // LED wall layouts, zones and outputs
    // Verse detection: suggestions from what the preacher says; auto-preview puts them in the slide grid.
    final listener = Get.put(VerseListener(), permanent: true);
    // Matching what the preacher reads aloud works on the English KJV, whichever version is on the screens.
    listener.bible = () => Presenter.to.kjv.value ?? Presenter.to.bible.value;
    // Lyrics follow the singing; scripture follows the sermon (auto-live).
    final follower = Get.put(SongFollower(), permanent: true);
    AiAssist.to.watch(); // auto-live delay, learning, voice commands, songs not in the schedule
    listener.onWords = follower.heard;
    // The words on the screens light up as they are read or sung.
    listener.onPhrase = (words, isFinal) {
      ReadAlong.to.heard(words, isFinal);
      AiAssist.to.voice(words, isFinal); // "next slide", "switch to NIV", "show song Way Maker"
      AiAssist.to.versionCue(words, isFinal); // "John 3:16 in the NIV": the screens switch version
      SermonPoints.to.heard(words, isFinal); // "number one…", "write this down…"
    };
    Presenter.to.followReading();
    listener.onScreen = () => Presenter.to.liveVerse;
    listener.versions = () => [for (final b in Presenter.to.bibleVersions) b.abbr];
    // "Underline the word grace", "make love one another bold", "clear the underlines".
    listener.onMark = (style, words) => Emphasis.to.mark(words, style, Presenter.to.currentSlide?.text ?? '');
    listener.onClearMarks = () => Emphasis.to.clear();
    // Reading aloud: new scripture slides are read by themselves when chosen, and the microphone
    // does not take the computer's own voice for the preacher.
    ReadAloud.to.watch();
    listener.paused = () => ReadAloud.to.speaking.value;
    listener.onSuggestion = (v) {
      final p = Presenter.to;
      final singing = follower.on.value && p.liveItem.value?.kind == ScheduleKind.song;
      // Several laptops can listen; only the one driving the screens puts verses up by itself.
      // A joined laptop shows them in its slides, or asks (its operator decides).
      final joined = p.joinedToMain;
      if (v.isReference && v.relative) {
        // "Next verse", "go back a verse": a command, so it always does something visible.
        if (singing) return;
        if (joined) {
          p.showPassage(v.ref);
          return;
        }
        listener.autoLive.value ? p.showVerse(v.ref, live: true) : p.showPassage(v.ref);
        return;
      }
      if (v.isReference) {
        final ai = AiAssist.to;
        if (joined) {
          if (v.ref.from != null && !singing) listener.ask(v);
        } else if (listener.autoLive.value && v.ref.from != null && !singing) {
          // Turned down often (a misheard "John said…"): ask instead of going live.
          if (ai.referenceTrusted(v.ref.label)) {
            ai.gate(label: v.ref.label, text: v.text, go: () => p.showVerse(v.ref, live: true));
          } else {
            listener.ask(v);
          }
        } else if (listener.autoPreview.value) {
          p.showPassage(v.ref);
        }
        return;
      }
      // A verse found from a phrase: ask first, or put it up by itself, as chosen in Live detection.
      if (singing) return;
      switch (listener.phraseMode.value) {
        case 'auto':
          // How sure it must be is learned from what the operator took and turned down.
          if (joined) {
            listener.ask(v);
          } else if (listener.autoLive.value && v.confidence >= AiAssist.to.phraseThreshold(v.ref.label)) {
            AiAssist.to.gate(label: v.ref.label, text: v.text, go: () => p.showPassage(v.ref, live: true));
          } else if (listener.autoLive.value) {
            listener.ask(v); // not sure enough to go live by itself
          } else {
            p.showPassage(v.ref);
          }
        case 'ask':
          listener.ask(v);
        default:
          if (listener.autoPreview.value) p.showPassage(v.ref);
      }
    };
    // Songs mode: what is being sung is matched against the library.
    listener.songs = () => [
          for (final s in Presenter.to.songs)
            if (s.id != null) (s.id!, s.title, s.author, [for (final x in s.sections) (x.label, x.text)]),
        ];
    // A Greek or Hebrew word heard: its word study goes on the screens when auto-live is on.
    listener.onSpokenWord = (w) {
      final p = Presenter.to;
      final singing = p.liveItem.value?.kind == ScheduleKind.song;
      if (listener.autoLive.value && !singing && !p.joinedToMain) p.showWordStudy(w.entry, live: true);
    };
    ServiceLog.to.watch(); // what went live this service (follow-along, sermon summary, song reports)
    FollowAlong.to.watch(); // phones following along at /follow
    SongReports.to.watch(); // CCLI song usage
    SermonSummary.to.watch(); // after-service summary
    HardwareControl.to.watch(); // clickers, Stream Deck, MIDI pads
    OscControl.to.watch(); // lighting and sound desks over OSC
    CueMacros.to.load(); // one-click cues (Cues panel, keys, Stream Deck)
    OutputHistory.to.watch(); // undo / redo / panic for the screens
    SlideAutoAdvance.to.watch(); // designed slides that move on by themselves
    ScreenProps.to.watch(); // logo in the corner, social line, test patterns
    ScreenGeometry.to.watch(); // projector fit: corner pin, soft edges, flip
    SermonPoints.to.watch(); // the sermon's points, suggested live
    CollabSync.to.watch(); // several laptops: shared schedule, who previews what, cues and decks on the main laptop
    BandView.to.watch(); // musicians' view at /band
    LiveStream.to.watch(); // livestream lower-third settings
    LiveCaptions.to.watch(); // live captions and translation (screens, /captions, phones)
    SocialLink.to.watch(); // SoleXpro Social: moments, speaker, screen pictures, graphics into the loop
    await Get.putAsync(() => Recorder().start(), permanent: true); // recording the live output
    if (Store.ndiOn) unawaited(OutputService.to.open(OutputKind.ndi)); // NDI was on last time

    // SOLEDAYO Connect: songs and announcements from phones, team chat, phones following the service, AI help.
    final connect = await Get.putAsync(() => ConnectHub().start(), permanent: true);
    // Working with other laptops and phones: found on the Wi-Fi, listed and controlled through the church server.
    // Phones only offer what the licence unlocks.
    PresenterCloud.features = () => LicenseService.to.status.value.features;
    await Get.putAsync(() => PresenterCloud().start(), permanent: true);
    final saveOnQuit = OutputService.to.beforeQuit;
    OutputService.to.beforeQuit = () {
      SessionGuard.to.closedCleanly(); // a proper quit: nothing to offer back next time
      saveOnQuit?.call();
      unawaited(PresenterCloud.to.leave());
      unawaited(WhisperEngine.shutdown());
    };
    SessionGuard.to.watch(); // power-cut recovery: offers to put the screens back after an unexpected stop
    WalkInMusic.to.watch(); // walk-in music with fades
    TimedCues.to.watch(); // cues that run by themselves at a time of day
    Audience.to.watch(); // questions, prayer requests and polls from phones
    final presenter = Presenter.to;
    connect.onNotice = (text, urgent) => presenter.say(urgent ? 'URGENT · $text' : text);
    void shareSongs() => connect.shareSongs([
          for (final s in presenter.songs)
            (s.title, s.author, {for (final x in s.sections) x.label.replaceAll(RegExp(r'\s*\d+$'), '')}.join(', ')),
        ]);
    ever(presenter.songs, (_) => shareSongs());
    ever(Account.to.signedIn, (_) => shareSongs());
    shareSongs();
    ever(presenter.version, (_) {
      if (presenter.joinedToMain) return; // the main laptop shares what is live
      if (Rooms.to.following.value) return; // a branch following the main campus does not send it back
      if (presenter.rehearsal.value) return; // a rehearsal stays on this laptop
      final l = presenter.liveState;
      connect.sendLive(
        text: WordStudy.plain(l.text), // phones get the word study as plain text
        group: l.group,
        title: l.itemTitle,
        kind: l.kind,
        service: presenter.serviceName.value,
        clear: l.clearText || l.black || l.logo,
      );
    });
    // Church tools: rooms and campuses, Bible packs, announcements loop, giving slide, sermon archive, backup.
    await Get.putAsync(() => Rooms().start(), permanent: true);
    Get.put(BiblePacks(), permanent: true);
    Get.put(Announcements(), permanent: true).load();
    Get.put(Giving(), permanent: true).load();
    await Get.putAsync(() => SermonArchive().start(), permanent: true);
    await Get.putAsync(() => CloudBackup().start(), permanent: true);
    AppearanceSettings.applyMotion();
    runApp(ProxApp(mode: mode));
    QuitGuard.install();
  }
}
