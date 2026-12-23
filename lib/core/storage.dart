import 'dart:math';

import 'package:get_storage/get_storage.dart';

/// Small settings kept on the device (the big data — songs, saved schedules — lives in SQLite).
class Store {
  Store._();

  static final GetStorage _box = GetStorage();

  static const _theme = 'theme_name';
  static const _pin = 'remote_pin';
  static const _background = 'slide_background';
  static const _font = 'slide_font';
  static const _footer = 'slide_footer';
  static const _schedule = 'current_schedule';
  static const _timerMode = 'timer_mode';
  static const _timerHost = 'timer_host';
  static const _transition = 'slide_transition';
  static const _versesPerSlide = 'verses_per_slide';
  static const _videoVolume = 'video_volume';
  static const _timerPin = 'timer_pin';
  static const _timerFollow = 'timer_follow';
  static const _timerMirror = 'timer_mirror_messages';
  static const _videoEnd = 'video_end_action';
  static const _videoMeta = 'video_meta';
  static const _recentRefs = 'recent_refs';
  static const _transitionMs = 'slide_transition_ms';
  static const _bibleVersion = 'bible_version';
  static const _led = 'led_wall';
  static const _stageLayout = 'stage_layout';
  static const _nameTags = 'name_tags';
  static const _nameTagSeconds = 'name_tag_seconds';
  static const _recordAudio = 'record_audio';
  static const _joinHost = 'join_host';
  static const _joinName = 'join_name';
  static const _joinLane = 'join_lane';
  static const _operatorApprove = 'operator_approve';
  static const _bibleSecond = 'bible_second_version';
  static const _bibleParallel = 'bible_parallel_versions';
  static const _bibleLayout = 'bible_parallel_layout';

  /// Bundled Bible versions (ASV, DBY, YLT) the operator removed: not installed again.
  static Set<String> get removedBundledBibles => {for (final x in (_box.read<List>('removed_bundled_bibles') ?? const [])) '$x'};
  static Future<void> setRemovedBundledBibles(List<String> v) => _box.write('removed_bundled_bibles', v);

  /// NDI output on: opened again when SoleXpro starts.
  static bool get ndiOn => _box.read<bool>('ndi_on') ?? false;
  static Future<void> setNdiOn(bool v) => _box.write('ndi_on', v);

  /// Transcription: 'local' (the computer's own speech recognition), 'whisper' (offline, whisper.cpp) or 'deepgram' (cloud).
  static String get transcribeEngine => _box.read<String>('transcribe_engine') ?? 'local';
  static Future<void> setTranscribeEngine(String v) => _box.write('transcribe_engine', v);
  /// Whisper (offline): whisper-server's path and the model file ('' = found by themselves).
  static String get whisperServer => _box.read<String>('whisper_server') ?? '';
  static Future<void> setWhisperServer(String v) => _box.write('whisper_server', v.trim());
  static String get whisperModel => _box.read<String>('whisper_model') ?? '';
  static Future<void> setWhisperModel(String v) => _box.write('whisper_model', v.trim());
  static String get deepgramKey => _box.read<String>('deepgram_key') ?? '';
  static Future<void> setDeepgramKey(String v) => _box.write('deepgram_key', v.trim());
  static String get deepgramModel => _box.read<String>('deepgram_model') ?? 'nova-3';
  static Future<void> setDeepgramModel(String v) => _box.write('deepgram_model', v);
  /// A verse found from a phrase the preacher says: 'ask' (default), 'auto' or 'off'.
  static String get phraseMode => _box.read<String>('phrase_mode') ?? 'ask';
  static Future<void> setPhraseMode(String v) => _box.write('phrase_mode', v);
  static String get transcribeLanguage => _box.read<String>('transcribe_language') ?? 'en';
  static Future<void> setTranscribeLanguage(String v) => _box.write('transcribe_language', v);

  /// The microphone or sound-desk input to listen to (its id; empty = the computer's default).
  static String get micDevice => _box.read<String>('mic_device') ?? '';
  static Future<void> setMicDevice(String v) => _box.write('mic_device', v);

  /// The console look: cockpit-dark | cockpit-light | apple-light | apple-dark.
  /// Before the six looks, 'cockpit-…' meant the black-and-white studio look: those saved names
  /// become 'studio-…' once.
  static String get themeName {
    final v = _box.read<String>(_theme);
    if (v == null) return 'studio-dark';
    if (_box.read<bool>('theme_names_v2') != true) {
      final moved = switch (v) { 'cockpit-light' || 'apple-light' => 'studio-light', _ => 'studio-dark' };
      _box.write(_theme, moved);
      _box.write('theme_names_v2', true);
      return moved;
    }
    return v;
  }
  static Future<void> setThemeName(String v) async {
    await _box.write('theme_names_v2', true);
    await _box.write(_theme, v);
  }

  /// PIN phones must type to control the presentation (made up the first time).
  static String get pin {
    final p = _box.read<String>(_pin);
    if (p != null && p.length == 4) return p;
    final made = (1000 + Random().nextInt(9000)).toString();
    _box.write(_pin, made);
    return made;
  }

  static Future<void> setPin(String v) => _box.write(_pin, v);

  static int get background => _box.read<int>(_background) ?? 0;
  static Future<void> setBackground(int v) => _box.write(_background, v);

  static String get font => _box.read<String>(_font) ?? 'Poppins';
  static Future<void> setFont(String v) => _box.write(_font, v);

  // ---- Appearance (Settings › Appearance)
  /// 'solid' or 'glass' (frosted, see-through panels and buttons).
  static String get uiStyle => _box.read<String>('ui_style') ?? 'solid';
  static Future<void> setUiStyle(String v) => _box.write('ui_style', v);
  /// How strongly glass blurs what is behind it (4–40).
  static double get glassBlur => (_box.read<num>('glass_blur') ?? 20).toDouble();
  static Future<void> setGlassBlur(double v) => _box.write('glass_blur', v);
  /// Brand colour chosen by the user (ARGB), or 0 for the theme's own.
  static int get brandColor => _box.read<int>('brand_color') ?? 0;
  static Future<void> setBrandColor(int v) => _box.write('brand_color', v);
  /// 'compact' | 'standard' | 'round'.
  static String get corners => _box.read<String>('ui_corners') ?? 'standard';
  static Future<void> setCorners(String v) => _box.write('ui_corners', v);
  /// 'full' | 'fast' | 'off'.
  static String get motion => _box.read<String>('ui_motion') ?? 'full';
  static Future<void> setMotion(String v) => _box.write('ui_motion', v);

  /// Show the small credit line (song title · author, or the Bible reference) under the text.
  static bool get showFooter => _box.read<bool>(_footer) ?? true;
  static Future<void> setShowFooter(bool v) => _box.write(_footer, v);

  /// Which timer the stage display shows: auto | x | prox | off.
  static String get timerMode => _box.read<String>(_timerMode) ?? 'auto';
  static Future<void> setTimerMode(String v) => _box.write(_timerMode, v);

  /// Where SOLEDAYO X runs (empty = this laptop).
  static String get timerHost => _box.read<String>(_timerHost) ?? '';
  static Future<void> setTimerHost(String v) => _box.write(_timerHost, v);

  /// cut | fade | slide | zoom, and its length in milliseconds.
  static String get transition => _box.read<String>(_transition) ?? 'fade';
  static Future<void> setTransition(String v) => _box.write(_transition, v);
  static int get transitionMs => _box.read<int>(_transitionMs) ?? 500;
  static Future<void> setTransitionMs(int v) => _box.write(_transitionMs, v);

  /// Bible verses on each slide (1–3).
  static int get versesPerSlide => _box.read<int>(_versesPerSlide) ?? 1;
  static Future<void> setVersesPerSlide(int v) => _box.write(_versesPerSlide, v);

  /// The last passages shown ("John 3:16–18"), newest first.
  /// How the stage display is arranged (JSON, see StageLayout).
  static String? get stageLayout => _box.read<String>(_stageLayout);
  static Future<void> setStageLayout(String v) => _box.write(_stageLayout, v);

  /// Saved name tags: [{"name": "...", "title": "..."}] (JSON).
  static String? get nameTags => _box.read<String>(_nameTags);
  static Future<void> setNameTags(String v) => _box.write(_nameTags, v);

  /// Seconds a name tag stays on the screen (0 = until hidden).
  static int get nameTagSeconds => _box.read<int>(_nameTagSeconds) ?? 10;

  /// Screen messages: look, colour, label, speed, where they go, how long they stay, and recent ones (JSON).
  static Map<String, dynamic> get messageLook {
    final v = _box.read<Map>('message_look');
    return v == null ? const {} : Map<String, dynamic>.from(v);
  }

  static Future<void> setMessageLook(Map<String, dynamic> v) => _box.write('message_look', v);
  static List<String> get recentMessages => [for (final x in (_box.read<List>('recent_messages') ?? const [])) '$x'];
  static Future<void> setRecentMessages(List<String> v) => _box.write('recent_messages', v);
  static Future<void> setNameTagSeconds(int v) => _box.write(_nameTagSeconds, v);

  /// Recordings include sound from the computer's sound input.
  static bool get recordAudio => _box.read<bool>(_recordAudio) ?? true;
  static Future<void> setRecordAudio(bool v) => _box.write(_recordAudio, v);

  /// Several operators: the main laptop this one last joined, the name and part used.
  static String get joinHost => _box.read<String>(_joinHost) ?? '';
  static Future<void> setJoinHost(String v) => _box.write(_joinHost, v);
  static String get joinName => _box.read<String>(_joinName) ?? '';
  static Future<void> setJoinName(String v) => _box.write(_joinName, v);
  static String get joinLane => _box.read<String>(_joinLane) ?? 'all';
  static Future<void> setJoinLane(String v) => _box.write(_joinLane, v);

  /// On the main laptop: joined operators wait for approval before their items go live.
  static bool get operatorApprove => _box.read<bool>(_operatorApprove) ?? false;
  static Future<void> setOperatorApprove(bool v) => _box.write(_operatorApprove, v);

  /// LED wall layouts and outputs (JSON, see LedWall).
  static String? get ledData => _box.read<String>(_led);
  static Future<void> setLedData(String v) => _box.write(_led, v);

  /// The Bible version shown ("KJV", or one added from a file), and an optional second one shown under it.
  static String get bibleVersion => _box.read<String>(_bibleVersion) ?? 'KJV';
  static Future<void> setBibleVersion(String v) => _box.write(_bibleVersion, v);
  static String get bibleSecond => _box.read<String>(_bibleSecond) ?? '';
  static Future<void> setBibleSecond(String v) => _box.write(_bibleSecond, v);

  /// Versions shown in parallel with the main one, and how: 'stacked' or 'columns'.
  static List<String> get bibleParallel {
    final l = _box.read<List>(_bibleParallel);
    if (l != null) return l.map((e) => '$e').toList();
    return bibleSecond.isEmpty ? <String>[] : [bibleSecond];
  }

  static Future<void> setBibleParallel(List<String> v) => _box.write(_bibleParallel, v);
  static String get bibleLayout => _box.read<String>(_bibleLayout) ?? 'stacked';
  static Future<void> setBibleLayout(String v) => _box.write(_bibleLayout, v);

  static List<String> get recentRefs => ((_box.read<List>(_recentRefs)) ?? const []).map((e) => e.toString()).toList();
  static Future<void> setRecentRefs(List<String> v) => _box.write(_recentRefs, v);

  /// Video sound on the main output, 0–100.
  static int get videoVolume => _box.read<int>(_videoVolume) ?? 100;
  static Future<void> setVideoVolume(int v) => _box.write(_videoVolume, v);

  /// What happens when a video ends: hold | next | black | logo.
  static String get videoEndAction => _box.read<String>(_videoEnd) ?? 'hold';
  static Future<void> setVideoEndAction(String v) => _box.write(_videoEnd, v);

  /// Lengths and trim points of the videos (JSON: file → {d, in, out}).
  static String? get videoMeta => _box.read<String>(_videoMeta);
  static Future<void> setVideoMeta(String v) => _box.write(_videoMeta, v);

  /// SOLEDAYO X's PIN, to control it from another computer.
  static String get timerPin => _box.read<String>(_timerPin) ?? '';
  static Future<void> setTimerPin(String v) => _box.write(_timerPin, v);

  /// Move SOLEDAYO X to the matching segment when a schedule item goes live.
  static bool get timerFollow => _box.read<bool>(_timerFollow) ?? false;
  static Future<void> setTimerFollow(bool v) => _box.write(_timerFollow, v);

  /// Send stage messages to the SOLEDAYO X screen too.
  static bool get timerMirror => _box.read<bool>(_timerMirror) ?? false;
  static Future<void> setTimerMirror(bool v) => _box.write(_timerMirror, v);

  /// The schedule being worked on (JSON), restored when the app opens again.
  static String? get currentSchedule => _box.read<String>(_schedule);
  static Future<void> setCurrentSchedule(String v) => _box.write(_schedule, v);
}
