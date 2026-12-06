import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:get/get.dart';

import '../core/config.dart';
import '../core/storage.dart';
import '../data/bible.dart';
import '../data/models.dart';
import '../data/slide_theme.dart';
import '../data/song_import.dart';
import '../services/hub_server.dart';
import '../services/library_db.dart';
import '../services/media_store.dart';
import '../services/output_service.dart';
import '../services/presentation_import.dart';
import '../services/timer_link.dart';
import '../services/video_tools.dart';
import 'account.dart';

/// The heart of the operator's laptop: the library, the service schedule, and what is live.
///
/// Every change is sent at once to the output windows, the stage display and the phones (through the hub).
class Presenter extends GetxService {
  static Presenter get to => Get.find();

  // ---- library ----
  final RxList<Song> songs = <Song>[].obs;
  final Rxn<Bible> bible = Rxn<Bible>();
  final RxnString bibleError = RxnString();
  final RxList<MediaItem> media = <MediaItem>[].obs;
  final RxList<Presentation> presentations = <Presentation>[].obs;

  // ---- Bible ----
  final RxInt versesPerSlide = 1.obs;
  final RxList<String> recentRefs = <String>[].obs;

  // ---- themes ----
  final RxList<SlideTheme> themes = <SlideTheme>[].obs;
  final RxInt songThemeId = 1.obs;
  final RxInt scriptureThemeId = 2.obs;

  // ---- schedule ----
  final RxString serviceName = 'Sunday Service'.obs;
  final RxList<ScheduleItem> schedule = <ScheduleItem>[].obs;

  /// What the slide grid shows: a schedule item, or something picked in the library.
  final Rxn<ScheduleItem> showing = Rxn<ScheduleItem>();

  /// Index of [showing] in the schedule, or -1 when it came straight from the library.
  final RxInt showingIndex = (-1).obs;

  // ---- live ----
  final Rxn<ScheduleItem> liveItem = Rxn<ScheduleItem>();
  final RxInt liveItemIndex = (-1).obs; // in the schedule, -1 = from the library
  final RxList<SlideData> liveSlides = <SlideData>[].obs;
  final RxInt liveSlide = (-1).obs;

  final RxBool clearText = false.obs;
  final RxBool clearBackground = false.obs;
  final RxBool logo = false.obs;
  final RxBool black = false.obs;
  final RxString stageMessage = ''.obs;

  /// Background chosen live (a picture or looping video from the media library); empty = the theme's.
  final RxString bgMedia = ''.obs;
  final RxString bgMediaType = ''.obs;

  // ---- video on the live slide ----
  final RxBool videoPlaying = false.obs;
  final RxInt videoAnchorMs = 0.obs; // wall-clock time of 0:00 while playing
  final RxInt videoPosMs = 0.obs; // position while paused
  final RxBool videoLoop = false.obs;
  final RxInt videoVolume = 100.obs;

  /// When a video ends: hold (last picture) | next (next item) | black | logo.
  final RxString videoEndAction = 'hold'.obs;

  /// Length and trim points of each video, and its thumbnail picture (by file name).
  final Map<String, VideoMeta> videoMeta = {};
  final RxMap<String, String> videoThumbs = <String, String>{}.obs;
  Timer? _videoEnd;
  Timer? _fade;
  bool _preparing = false;

  // ---- timer: followed from SOLEDAYO X, or ProX's own countdown ----
  late final TimerLink timerLink = TimerLink(onChange: _changed);

  /// auto (SOLEDAYO X when it is running, else the countdown) | x | prox | off
  final RxString timerMode = 'auto'.obs;
  final RxString countdownLabel = 'Service starts in'.obs;
  final RxBool countdownSet = false.obs;
  final RxBool countdownRunning = false.obs;
  final RxInt countdownEndMs = 0.obs;
  final RxInt countdownLeftMs = 0.obs; // while paused
  final RxBool timerOnMain = false.obs;

  /// SOLEDAYO X follows the schedule: when an item goes live, its segment starts.
  final RxBool timerFollow = false.obs;

  /// Stage messages also appear on the SOLEDAYO X screen.
  final RxBool timerMirror = false.obs;
  int _followedIndex = -1;

  // ---- how slides change on the screens ----
  final RxString transition = 'fade'.obs; // cut | fade | slide | zoom
  final RxInt transitionMs = 300.obs;

  /// Bumped on every change; widgets that draw the live / preview screens listen to it.
  final RxInt version = 0.obs;

  // ---- connections ----
  final RxList<HubClient> clients = <HubClient>[].obs;
  final RxString pin = ''.obs;
  final RxList<String> addresses = <String>[].obs;
  final RxnString notice = RxnString();

  /// "Bro. Tunde · next" — shown on the laptop when a phone does something.
  final RxnString lastRemote = RxnString();

  HubServer? _hub;
  bool _publishQueued = false;
  Timer? _saveTimer;
  LibraryDb? _db;

  Future<Presenter> start() async {
    pin.value = Store.pin;
    transition.value = Store.transition;
    videoVolume.value = Store.videoVolume;
    videoEndAction.value = Store.videoEndAction;
    _loadVideoMeta();
    versesPerSlide.value = Store.versesPerSlide;
    recentRefs.assignAll(Store.recentRefs);
    transitionMs.value = Store.transitionMs;
    _restoreSchedule();
    await MediaStore.init();

    try {
      _db = await LibraryDb.open();
      songs.assignAll(await _db!.songs());
      themes.assignAll(await _db!.themes());
      songThemeId.value = int.tryParse(await _db!.setting('theme_song') ?? '') ?? themes.first.id ?? 1;
      scriptureThemeId.value = int.tryParse(await _db!.setting('theme_scripture') ?? '') ?? (themes.length > 1 ? themes[1].id ?? 2 : 1);
    } catch (e) {
      _say('Could not open the library: $e');
      if (themes.isEmpty) themes.assignAll([SlideTheme.builtIn.first.copyWith(id: 1)]);
    }
    await refreshMedia();

    _hub = HubServer(
      port: AppConfig.port,
      pin: () => pin.value,
      snapshot: snapshot,
      onCommand: _onRemote,
      onClientsChanged: _onClients,
    );
    if (!await _hub!.start()) _say(_hub!.error ?? 'Could not start the network hub');
    addresses.assignAll(await HubServer.localAddresses());

    // The Bible loads in the background (about a second).
    unawaited(Bible.kjv().then<void>((b) {
      bible.value = b;
    }, onError: (Object e) {
      bibleError.value = 'Could not load the KJV Bible: $e';
    }));

    timerMode.value = Store.timerMode;
    timerFollow.value = Store.timerFollow;
    timerMirror.value = Store.timerMirror;
    if (timerMode.value != 'off') timerLink.start(host: Store.timerHost, pin: Store.timerPin);

    OutputService.to.beforeQuit = _saveNow;
    return this;
  }

  /// Checks the signed-in person's role (always yes without a church server). Says why when not.
  bool _may(String permission, String what) {
    if (!Get.isRegistered<Account>() || Account.to.can(permission)) return true;
    _say('Your role does not allow $what.');
    return false;
  }

  // =================================================================== songs

  Song? songById(int? id) {
    if (id == null) return null;
    for (final s in songs) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<Song> searchSongs(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return songs;
    return songs.where((s) {
      if (s.title.toLowerCase().contains(t) || s.author.toLowerCase().contains(t)) return true;
      return s.sections.any((x) => x.text.toLowerCase().contains(t));
    }).toList();
  }

  Future<Song?> saveSong(Song song) async {
    if (!_may('songs.edit', 'changing songs')) return null;
    final db = _db;
    if (db == null) return null;
    final saved = await db.saveSong(song);
    songs.assignAll(await db.songs());
    for (var i = 0; i < schedule.length; i++) {
      final it = schedule[i];
      if (it.kind == ScheduleKind.song && it.songId == saved.id) schedule[i] = it.copyWith(title: saved.title, subtitle: saved.credit);
    }
    final live = liveItem.value;
    if (live != null && live.songId == saved.id) {
      liveSlides.assignAll(slidesOf(live));
      if (liveSlide.value >= liveSlides.length) liveSlide.value = liveSlides.length - 1;
    }
    _changed(save: true);
    return saved;
  }

  Future<void> deleteSong(Song song) async {
    if (!_may('songs.edit', 'deleting songs')) return;
    if (song.id == null || _db == null) return;
    await _db!.deleteSong(song.id!);
    songs.removeWhere((s) => s.id == song.id);
    _changed();
  }

  /// Reads song files (SongSelect .txt / .usr, OpenLyrics .xml, plain text) into the library.
  /// Songs already in the library (same title and author) are skipped.
  /// Returns (added, already there, could not read).
  Future<(int, int, int)> importSongs(List<String> paths) async {
    if (!_may('songs.edit', 'adding songs')) return (0, 0, paths.length);
    final db = _db;
    if (db == null) return (0, 0, paths.length);
    var added = 0, skipped = 0, failed = 0;
    String key(Song s) => '${s.title.trim().toLowerCase()}|${s.author.trim().toLowerCase()}';
    final have = songs.map(key).toSet();
    for (final path in paths) {
      try {
        final bytes = await File(path).readAsBytes();
        String text;
        try {
          text = utf8.decode(bytes);
        } catch (_) {
          text = latin1.decode(bytes); // older Windows files
        }
        final song = SongImport.parse(path.split(Platform.pathSeparator).last, text);
        if (song == null || song.title.trim().isEmpty) {
          failed++;
          continue;
        }
        if (have.contains(key(song))) {
          skipped++;
          continue;
        }
        await db.saveSong(song);
        have.add(key(song));
        added++;
      } catch (_) {
        failed++;
      }
    }
    songs.assignAll(await db.songs());
    _changed();
    return (added, skipped, failed);
  }

  // =================================================================== media & presentations

  Future<void> refreshMedia() async {
    try {
      media.assignAll(await MediaStore.list());
      presentations.assignAll(await PresentationImporter.list());
    } catch (_) {}
    _changed();
    unawaited(_prepareVideos());
  }

  /// Makes missing thumbnails and reads missing lengths, one video at a time, in the background.
  Future<void> _prepareVideos() async {
    if (_preparing) return;
    _preparing = true;
    try {
      for (final m in media.where((m) => m.isVideo).toList()) {
        final thumb = await VideoTools.ensureThumbnail(m.file);
        if (thumb != null && videoThumbs[m.file] != thumb) {
          videoThumbs[m.file] = thumb;
          _changed(); // show each thumbnail as soon as it is ready
        }
        if (metaFor(m.file).durationMs == 0) {
          final d = await VideoTools.probeDuration(MediaStore.pathOf(m.file));
          if (d > 0) _setMeta(m.file, metaFor(m.file).copyWith(durationMs: d));
        }
      }
    } finally {
      _preparing = false;
      _changed();
    }
  }

  VideoMeta metaFor(String file) => videoMeta[file] ?? const VideoMeta();

  void _setMeta(String file, VideoMeta m) {
    videoMeta[file] = m;
    Store.setVideoMeta(jsonEncode({for (final e in videoMeta.entries) e.key: e.value.toJson()}));
  }

  void _loadVideoMeta() {
    final raw = Store.videoMeta;
    if (raw == null) return;
    try {
      final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      for (final e in j.entries) {
        videoMeta[e.key] = VideoMeta.fromJson(Map<String, dynamic>.from(e.value as Map));
      }
    } catch (_) {}
  }

  /// The Live pane tells us a video's real length once it has opened it.
  void reportVideoDuration(String file, int ms) {
    if (ms <= 0 || metaFor(file).durationMs == ms) return;
    _setMeta(file, metaFor(file).copyWith(durationMs: ms));
    _armVideoEnd();
    _changed();
  }

  /// Plays only part of a video (skip an intro / stop early). [outMs] 0 = to the end.
  void setVideoTrim(String file, int inMs, int outMs) {
    if (!_may('media.manage', 'trimming videos')) return;
    _setMeta(file, metaFor(file).copyWith(inMs: inMs, outMs: outMs));
    if (currentSlide?.media == file) restartVideo();
    _changed();
  }

  /// Copies pictures / videos into the library. Returns how many were added.
  Future<int> importMedia(List<String> paths) async {
    if (!_may('media.manage', 'adding media')) return 0;
    var n = 0;
    for (final p in paths) {
      try {
        await MediaStore.importFile(p);
        n++;
      } catch (e) {
        _say('$e');
      }
    }
    await refreshMedia();
    return n;
  }

  Future<void> deleteMedia(MediaItem m) async {
    if (!_may('media.manage', 'deleting media')) return;
    await MediaStore.delete(m.file);
    await VideoTools.deleteThumbnail(m.file);
    videoThumbs.remove(m.file);
    videoMeta.remove(m.file);
    if (bgMedia.value == m.file) setBackgroundMedia(null);
    await refreshMedia();
  }

  Future<Presentation?> importPresentation(String path, {void Function(String)? progress}) async {
    if (!_may('media.manage', 'importing presentations')) return null;
    try {
      final p = await PresentationImporter.import(path, progress: progress);
      await refreshMedia();
      showPresentation(p);
      return p;
    } catch (e) {
      _say('$e'.replaceFirst('Exception: ', ''));
      return null;
    }
  }

  Future<Presentation?> importPicturesAsSlides(List<String> paths, String title) async {
    if (!_may('media.manage', 'importing slides')) return null;
    try {
      final p = await PresentationImporter.fromImages(paths, title: title);
      await refreshMedia();
      showPresentation(p);
      return p;
    } catch (e) {
      _say('$e'.replaceFirst('Exception: ', ''));
      return null;
    }
  }

  Future<void> deletePresentation(Presentation p) async {
    if (!_may('media.manage', 'deleting presentations')) return;
    await PresentationImporter.delete(p);
    await refreshMedia();
  }

  void showMedia(MediaItem m) {
    showing.value = ScheduleItem.media(name: m.title, file: m.file, type: m.type);
    showingIndex.value = -1;
    _changed();
  }

  void showPresentation(Presentation p) {
    showing.value = ScheduleItem.presentation(name: p.title, pages: p.pages);
    showingIndex.value = -1;
    _changed();
  }

  /// The live background layer: a picture or looping video, or null for the theme's own background.
  void setBackgroundMedia(MediaItem? m) {
    if (!_may('live.control', 'changing the background')) return;
    bgMedia.value = m?.file ?? '';
    bgMediaType.value = m?.type ?? '';
    clearBackground.value = false;
    _changed();
  }

  // =================================================================== themes

  SlideTheme themeById(int? id) {
    for (final t in themes) {
      if (t.id == id) return t;
    }
    return themes.isNotEmpty ? themes.first : SlideTheme.builtIn.first;
  }

  /// The look of an item: its own theme, else the default for songs or scriptures.
  SlideTheme themeFor(ScheduleItem? item) {
    if (item?.themeId != null) return themeById(item!.themeId);
    return themeById(item?.kind == ScheduleKind.scripture ? scriptureThemeId.value : songThemeId.value);
  }

  /// Gives the item in the slide grid its own theme (null = back to the default).
  void setShowingTheme(int? themeId) {
    if (!_may('themes.edit', 'changing themes')) return;
    final item = showing.value;
    if (item == null) return;
    final updated = themeId == null ? item.copyWith(clearTheme: true) : item.copyWith(themeId: themeId);
    showing.value = updated;
    final i = schedule.indexWhere((x) => x.id == item.id);
    if (i >= 0) schedule[i] = updated;
    if (liveItem.value?.id == item.id) liveItem.value = updated;
    _changed(save: true);
  }

  void setDefaultTheme(ScheduleKind kind, int id) {
    if (!_may('themes.edit', 'changing themes')) return;
    if (kind == ScheduleKind.scripture) {
      scriptureThemeId.value = id;
      _db?.setSetting('theme_scripture', '$id');
    } else {
      songThemeId.value = id;
      _db?.setSetting('theme_song', '$id');
    }
    _changed();
  }

  /// Saves a new or edited theme and returns it with its id.
  Future<SlideTheme> saveTheme(SlideTheme t) async {
    if (!_may('themes.edit', 'changing themes')) return t;
    SlideTheme saved;
    if (t.id == null) {
      final next = themes.fold<int>(0, (m, x) => max(m, x.id ?? 0)) + 1;
      saved = t.copyWith(id: next);
      themes.add(saved);
    } else {
      saved = t;
      final i = themes.indexWhere((x) => x.id == t.id);
      if (i >= 0) {
        themes[i] = saved;
      } else {
        themes.add(saved);
      }
    }
    await _db?.saveThemes(themes);
    _changed();
    return saved;
  }

  Future<void> deleteTheme(SlideTheme t) async {
    if (!_may('themes.edit', 'deleting themes')) return;
    if (themes.length <= 1) return;
    themes.removeWhere((x) => x.id == t.id);
    if (songThemeId.value == t.id) setDefaultTheme(ScheduleKind.song, themes.first.id ?? 1);
    if (scriptureThemeId.value == t.id) setDefaultTheme(ScheduleKind.scripture, themes.first.id ?? 1);
    await _db?.saveThemes(themes);
    _changed();
  }

  // =================================================================== what is shown

  /// The slides of an item (songs come from the library, so edits show at once).
  List<SlideData> slidesOf(ScheduleItem? item) {
    if (item == null) return const [];
    if (item.kind == ScheduleKind.song) {
      final s = songById(item.songId);
      if (s != null) return s.slides();
    }
    return item.slides;
  }

  void showSong(Song s) {
    showing.value = ScheduleItem.song(s);
    showingIndex.value = -1;
    _changed();
  }

  void showScripture(String reference, List<SlideData> slides) {
    showing.value = ScheduleItem.scripture(reference, slides);
    showingIndex.value = -1;
    _changed();
  }

  /// The slides for a Bible passage, with the chosen number of verses per slide.
  List<SlideData> scriptureSlides(BibleRef ref) => bible.value?.slides(ref, perSlide: versesPerSlide.value) ?? const [];

  /// Shows a Bible passage in the slide grid (and remembers it in "Recent"). [live]: put its first slide on the screens.
  void showPassage(BibleRef ref, {bool live = false}) {
    if (!_may('bible.show', 'showing Bible passages')) return;
    final slides = scriptureSlides(ref);
    if (slides.isEmpty) return;
    showScripture('${ref.label} (KJV)', slides);
    recentRefs.remove(ref.label);
    recentRefs.insert(0, ref.label);
    if (recentRefs.length > 10) recentRefs.removeRange(10, recentRefs.length);
    Store.setRecentRefs(recentRefs.toList());
    if (live) goLiveShowing(0);
  }

  void setVersesPerSlide(int n) {
    versesPerSlide.value = n.clamp(1, 3);
    Store.setVersesPerSlide(versesPerSlide.value);
    _changed();
  }

  void selectScheduleItem(int i) {
    if (i < 0 || i >= schedule.length) return;
    showing.value = schedule[i];
    showingIndex.value = i;
    _changed();
  }

  // =================================================================== schedule

  void addToSchedule(ScheduleItem item) {
    if (!_may('schedule.edit', 'changing the schedule')) return;
    final copy = item.copyWith(id: ScheduleItem.newId());
    schedule.add(copy);
    if (showingIndex.value == -1 && showing.value?.id == item.id) {
      showing.value = copy;
      showingIndex.value = schedule.length - 1;
    }
    _changed(save: true);
  }

  void removeFromSchedule(int i) {
    if (!_may('schedule.edit', 'changing the schedule')) return;
    if (i < 0 || i >= schedule.length) return;
    final removed = schedule.removeAt(i);
    if (showing.value?.id == removed.id) {
      showingIndex.value = -1;
    } else if (showingIndex.value > i) {
      showingIndex.value--;
    }
    if (liveItem.value?.id == removed.id) {
      liveItemIndex.value = -1;
    } else if (liveItemIndex.value > i) {
      liveItemIndex.value--;
    }
    _changed(save: true);
  }

  /// Drag and drop (ReorderableListView numbering: [newIndex] counts the moved item).
  void moveScheduleItem(int oldIndex, int newIndex) {
    if (!_may('schedule.edit', 'changing the schedule')) return;
    if (newIndex > oldIndex) newIndex--;
    if (oldIndex == newIndex) return;
    final item = schedule.removeAt(oldIndex);
    schedule.insert(newIndex, item);
    showingIndex.value = schedule.indexWhere((x) => x.id == showing.value?.id);
    liveItemIndex.value = schedule.indexWhere((x) => x.id == liveItem.value?.id);
    _changed(save: true);
  }

  void newSchedule() {
    if (!_may('schedule.edit', 'changing the schedule')) return;
    schedule.clear();
    showing.value = null;
    showingIndex.value = -1;
    liveItemIndex.value = -1;
    serviceName.value = 'New service';
    _changed(save: true);
  }

  void renameService(String name) {
    if (!_may('schedule.edit', 'changing the schedule')) return;
    if (name.trim().isEmpty) return;
    serviceName.value = name.trim();
    _changed(save: true);
  }

  Future<List<SavedSchedule>> savedSchedules() async => await _db?.schedules() ?? const [];

  Future<void> saveScheduleToLibrary() async {
    if (!_may('schedule.edit', 'saving schedules')) return;
    await _db?.saveSchedule(serviceName.value, schedule);
    _say('Schedule saved: ${serviceName.value}');
  }

  void openSchedule(SavedSchedule s) {
    if (!_may('schedule.edit', 'opening schedules')) return;
    serviceName.value = s.name;
    schedule.assignAll(s.items);
    showing.value = null;
    showingIndex.value = -1;
    liveItemIndex.value = schedule.indexWhere((x) => x.id == liveItem.value?.id);
    _changed(save: true);
  }

  Future<void> deleteSavedSchedule(SavedSchedule s) async {
    await _db?.deleteSchedule(s.id);
  }

  // =================================================================== live

  /// Puts slide [slide] of [item] on the screens.
  void goLive(ScheduleItem item, int slide, {int? scheduleIndex}) {
    if (!_may('live.control', 'putting slides on the screens')) return;
    final slides = slidesOf(item);
    if (slides.isEmpty) return;
    liveItem.value = item;
    liveItemIndex.value = scheduleIndex ?? schedule.indexWhere((x) => x.id == item.id);
    _followSchedule();
    liveSlides.assignAll(slides);
    _setLiveSlide(slide.clamp(0, slides.length - 1));
    clearText.value = false;
    logo.value = false;
    black.value = false;
    _changed();
  }

  /// Changes the live slide; a video slide starts playing from the beginning.
  void _setLiveSlide(int i) {
    liveSlide.value = i;
    final s = currentSlide;
    _fade?.cancel();
    videoVolume.value = Store.videoVolume; // back to normal after a fade-out
    if (s != null && s.isVideo) {
      videoPlaying.value = true;
      videoAnchorMs.value = DateTime.now().millisecondsSinceEpoch;
      videoPosMs.value = 0;
    } else {
      videoPlaying.value = false;
      videoPosMs.value = 0;
    }
    _armVideoEnd();
  }

  void goLiveShowing(int slide) {
    final item = showing.value;
    if (item != null) goLive(item, slide, scheduleIndex: showingIndex.value >= 0 ? showingIndex.value : null);
  }

  /// Next slide; at the end of an item, on to the next item in the schedule.
  void next() {
    if (!_may('live.control', 'changing the live slide')) return;
    if (liveItem.value == null || liveSlides.isEmpty) {
      if (showing.value != null) goLiveShowing(0);
      return;
    }
    if (clearText.value || logo.value || black.value) {
      clearText.value = logo.value = black.value = false;
      _changed();
      return;
    }
    if (liveSlide.value < liveSlides.length - 1) {
      _setLiveSlide(liveSlide.value + 1);
      _changed();
      return;
    }
    final i = liveItemIndex.value;
    if (i >= 0 && i + 1 < schedule.length) {
      goLive(schedule[i + 1], 0, scheduleIndex: i + 1);
      selectScheduleItem(i + 1);
    }
  }

  void previous() {
    if (!_may('live.control', 'changing the live slide')) return;
    if (liveItem.value == null) return;
    if (liveSlide.value > 0) {
      _setLiveSlide(liveSlide.value - 1);
      _changed();
      return;
    }
    final i = liveItemIndex.value;
    if (i > 0) {
      final prev = schedule[i - 1];
      goLive(prev, slidesOf(prev).length - 1, scheduleIndex: i - 1);
      selectScheduleItem(i - 1);
    }
  }

  void gotoLiveSlide(int i) {
    if (!_may('live.control', 'changing the live slide')) return;
    if (i < 0 || i >= liveSlides.length) return;
    _setLiveSlide(i);
    clearText.value = logo.value = black.value = false;
    _changed();
  }

  void goLiveScheduleItem(int i) {
    if (i < 0 || i >= schedule.length) return;
    goLive(schedule[i], 0, scheduleIndex: i);
    selectScheduleItem(i);
  }

  // ---- video controls

  bool get liveIsVideo => currentSlide?.isVideo ?? false;

  /// The trimmed length of the live video (0 until known).
  int get liveVideoLengthMs => liveIsVideo ? metaFor(currentSlide!.media).lengthMs : 0;

  /// Where the live video is now, within its trimmed part.
  int get videoPositionMs {
    final len = liveVideoLengthMs;
    var e = videoPlaying.value ? DateTime.now().millisecondsSinceEpoch - videoAnchorMs.value : videoPosMs.value;
    if (videoLoop.value && len > 0) e %= len;
    if (len > 0 && e > len) e = len;
    return e < 0 ? 0 : e;
  }

  void toggleVideoPlay() {
    if (!_may('live.control', 'controlling the video')) return;
    if (!liveIsVideo) return;
    if (videoPlaying.value) {
      videoPosMs.value = videoPositionMs;
      videoPlaying.value = false;
    } else {
      // At the end: start again.
      final len = liveVideoLengthMs;
      if (len > 0 && videoPosMs.value >= len - 100) videoPosMs.value = 0;
      videoAnchorMs.value = DateTime.now().millisecondsSinceEpoch - videoPosMs.value;
      videoPlaying.value = true;
    }
    _armVideoEnd();
    _changed();
  }

  void restartVideo() {
    if (!_may('live.control', 'controlling the video')) return;
    if (!liveIsVideo) return;
    _fade?.cancel();
    videoVolume.value = Store.videoVolume;
    clearText.value = false;
    videoAnchorMs.value = DateTime.now().millisecondsSinceEpoch;
    videoPosMs.value = 0;
    videoPlaying.value = true;
    _armVideoEnd();
    _changed();
  }

  /// Jumps to [ms] in the live video (the progress bar).
  void seekVideo(int ms) {
    if (!_may('live.control', 'controlling the video')) return;
    if (!liveIsVideo) return;
    final len = liveVideoLengthMs;
    final t = len > 0 ? ms.clamp(0, len) : (ms < 0 ? 0 : ms);
    if (videoPlaying.value) {
      videoAnchorMs.value = DateTime.now().millisecondsSinceEpoch - t;
    } else {
      videoPosMs.value = t;
    }
    _armVideoEnd();
    _changed();
  }

  void toggleVideoLoop() {
    videoLoop.value = !videoLoop.value;
    _armVideoEnd();
    _changed();
  }

  void setVideoVolume(int v) {
    _fade?.cancel();
    videoVolume.value = v.clamp(0, 100);
    Store.setVideoVolume(videoVolume.value);
    _changed();
  }

  void setVideoEndAction(String a) {
    videoEndAction.value = a;
    Store.setVideoEndAction(a);
    _armVideoEnd();
    _changed();
  }

  /// Fades the sound down over [seconds] while the picture fades away, then stops the video.
  void fadeOutVideo({double seconds = 2.5}) {
    if (!_may('live.control', 'controlling the video')) return;
    if (!liveIsVideo) return;
    _fade?.cancel();
    final start = videoVolume.value;
    const step = Duration(milliseconds: 100);
    final steps = (seconds * 10).round();
    var n = 0;
    clearText.value = true; // the picture fades out with the chosen transition
    _changed();
    _fade = Timer.periodic(step, (t) {
      n++;
      videoVolume.value = (start * (1 - n / steps)).round().clamp(0, 100);
      if (n >= steps) {
        t.cancel();
        videoPosMs.value = videoPositionMs;
        videoPlaying.value = false;
        _videoEnd?.cancel();
        videoVolume.value = Store.videoVolume;
      }
      _changed();
    });
  }

  /// Sets a timer for the end of the live video, to do what the operator chose (not when looping).
  void _armVideoEnd() {
    _videoEnd?.cancel();
    if (!liveIsVideo || !videoPlaying.value || videoLoop.value) return;
    final len = liveVideoLengthMs;
    if (len <= 0) return;
    final left = len - videoPositionMs;
    _videoEnd = Timer(Duration(milliseconds: left < 0 ? 0 : left), _onVideoEnded);
  }

  void _onVideoEnded() {
    if (!liveIsVideo || !videoPlaying.value) return;
    videoPosMs.value = liveVideoLengthMs;
    videoPlaying.value = false;
    switch (videoEndAction.value) {
      case 'next':
        next();
        return;
      case 'black':
        black.value = true;
        logo.value = false;
      case 'logo':
        logo.value = true;
        black.value = false;
    }
    _changed();
  }

  // ---- screen controls

  void toggleClearText() {
    if (!_may('live.control', 'changing the screens')) return;
    _flip(clearText);
  }
  void toggleClearBackground() {
    if (!_may('live.control', 'changing the screens')) return;
    _flip(clearBackground);
  }

  void toggleLogo() {
    if (!_may('live.control', 'changing the screens')) return;
    logo.value = !logo.value;
    if (logo.value) black.value = false;
    _changed();
  }

  void toggleBlack() {
    if (!_may('live.control', 'changing the screens')) return;
    black.value = !black.value;
    if (black.value) logo.value = false;
    _changed();
  }

  void _flip(RxBool b) {
    b.value = !b.value;
    _changed();
  }

  void sendStageMessage(String m) {
    if (!_may('stage.message', 'sending stage messages')) return;
    stageMessage.value = m.trim();
    if (timerMirror.value && stageMessage.value.isNotEmpty) timerLink.send('addMessage', {'text': stageMessage.value, 'fadeAfterSec': 0});
    _changed();
  }

  void newPin() {
    pin.value = (1000 + Random().nextInt(9000)).toString();
    Store.setPin(pin.value);
  }

  // =================================================================== timer

  void setTransition({String? kind, int? ms}) {
    if (kind != null) {
      transition.value = kind;
      Store.setTransition(kind);
    }
    if (ms != null) {
      transitionMs.value = ms;
      Store.setTransitionMs(ms);
    }
    _changed();
  }

  /// Starts ProX's own countdown ("Service starts in 5:00").
  void startCountdown(Duration d, {String? label}) {
    if (label != null && label.trim().isNotEmpty) countdownLabel.value = label.trim();
    countdownSet.value = true;
    countdownRunning.value = true;
    countdownEndMs.value = DateTime.now().millisecondsSinceEpoch + d.inMilliseconds;
    countdownLeftMs.value = d.inMilliseconds;
    _changed();
  }

  void toggleCountdown() {
    if (!countdownSet.value) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (countdownRunning.value) {
      countdownLeftMs.value = countdownEndMs.value - now;
      countdownRunning.value = false;
    } else {
      countdownEndMs.value = now + countdownLeftMs.value;
      countdownRunning.value = true;
    }
    _changed();
  }

  void addCountdown(Duration d) {
    if (!countdownSet.value) return;
    countdownEndMs.value += d.inMilliseconds;
    countdownLeftMs.value += d.inMilliseconds;
    _changed();
  }

  void clearCountdown() {
    countdownSet.value = false;
    countdownRunning.value = false;
    _changed();
  }

  void setTimerOnMain(bool v) {
    timerOnMain.value = v;
    _changed();
  }

  void setTimerMode(String mode) {
    timerMode.value = mode;
    Store.setTimerMode(mode);
    if (mode == 'off') {
      timerLink.stop();
    } else if (!timerLink.connected) {
      timerLink.start(host: Store.timerHost, pin: Store.timerPin);
    }
    _changed();
  }

  /// SOLEDAYO X on another computer: its IP address (empty = find it by itself) and its PIN.
  void setTimerHost(String host, {String? pin}) {
    Store.setTimerHost(host.trim());
    if (pin != null) Store.setTimerPin(pin.trim());
    if (timerMode.value != 'off') timerLink.start(host: host.trim(), pin: Store.timerPin);
    _changed();
  }

  /// Controls SOLEDAYO X: start, pause, toggle, reset, next, prev, select {index}, adjust {seconds}.
  void timerCommand(String action, [Map<String, dynamic> extra = const {}]) {
    if (!_may('timer.control', 'controlling the timer')) return;
    if (!timerLink.connected) {
      _say('SOLEDAYO X is not connected');
    } else if (!timerLink.send(action, extra)) {
      _say('SOLEDAYO X lets ProX watch only: enter its PIN in Timer › SOLEDAYO X to control it from here');
    }
  }

  void setTimerFollow(bool v) {
    if (!_may('timer.control', 'linking the timer')) return;
    timerFollow.value = v;
    Store.setTimerFollow(v);
    _followedIndex = -1;
    _changed();
  }

  void setTimerMirror(bool v) {
    timerMirror.value = v;
    Store.setTimerMirror(v);
    _changed();
  }

  /// A rough length for each schedule item, for SOLEDAYO X's rundown (the operator can change them).
  int estimateMinutes(ScheduleItem it) {
    final slides = slidesOf(it).length;
    switch (it.kind) {
      case ScheduleKind.song:
        return (slides * 0.6).ceil().clamp(3, 15);
      case ScheduleKind.scripture:
        return (slides * 0.5).ceil().clamp(2, 10);
      case ScheduleKind.presentation:
        return (slides * 0.5).ceil().clamp(1, 20);
      case ScheduleKind.media:
        final s = slidesOf(it);
        if (s.isNotEmpty && s.first.isVideo) {
          final ms = metaFor(s.first.media).lengthMs;
          return ms > 0 ? (ms / 60000).ceil() : 3;
        }
        return 1;
    }
  }

  /// Loads the schedule into SOLEDAYO X as its rundown: one segment per (title, minutes).
  bool sendRundownToTimer(List<(String, int)> items) {
    if (!_may('timer.control', 'changing the timer rundown')) return false;
    if (!timerLink.connected) {
      _say('SOLEDAYO X is not connected');
      return false;
    }
    if (!timerLink.loadRundown(serviceName.value, items)) {
      _say('SOLEDAYO X lets ProX watch only: enter its PIN to send the rundown');
      return false;
    }
    _followedIndex = -1;
    _say('Rundown sent to SOLEDAYO X (${items.length} segments)');
    return true;
  }

  /// "Follow the schedule": the live item's segment becomes the running one in SOLEDAYO X.
  void _followSchedule() {
    if (!timerFollow.value || !timerLink.canControl) return;
    final i = liveItemIndex.value;
    final t = timerLink.timer;
    if (i < 0 || i == _followedIndex || t == null || i >= t.segments.length) return;
    _followedIndex = i;
    if (t.index != i) timerLink.send('select', {'index': i});
    timerLink.send('start');
  }

  /// Which timer the screens show now: 'x', 'prox' or ''.
  String get activeTimer {
    final x = timerLink.timer != null;
    final own = countdownSet.value;
    return switch (timerMode.value) {
      'x' => x ? 'x' : '',
      'prox' => own ? 'prox' : '',
      'off' => '',
      _ => x ? 'x' : (own ? 'prox' : ''),
    };
  }

  // =================================================================== what the screens get

  SlideData? get currentSlide =>
      liveSlide.value >= 0 && liveSlide.value < liveSlides.length ? liveSlides[liveSlide.value] : null;

  /// The slide after the live one, and the item it belongs to.
  (SlideData, ScheduleItem)? get _next {
    final n = liveSlide.value + 1;
    final live = liveItem.value;
    if (live != null && n < liveSlides.length) return (liveSlides[n], live);
    final i = liveItemIndex.value;
    if (i >= 0 && i + 1 < schedule.length) {
      final s = slidesOf(schedule[i + 1]);
      if (s.isNotEmpty) return (s.first, schedule[i + 1]);
    }
    return null;
  }

  SlideData? get nextSlide => _next?.$1;

  /// What the preview pane shows: something picked but not live yet, otherwise what comes next.
  LiveState get previewState => _previewState.copyWith(transition: transition.value, transitionMs: transitionMs.value);

  LiveState get _previewState {
    final s = showing.value;
    if (s != null && s.id != liveItem.value?.id) {
      final slides = slidesOf(s);
      if (slides.isNotEmpty) return LiveStateFor.slide(slides.first, themeFor(s), s.kind);
    }
    final n = _next;
    if (n == null) return LiveStateFor.slide(null, themeFor(liveItem.value), ScheduleKind.song);
    return LiveStateFor.slide(n.$1, themeFor(n.$2), n.$2.kind);
  }

  LiveState get liveState {
    final cur = currentSlide;
    final nxt = nextSlide;
    final item = liveItem.value;
    final timer = activeTimer;
    final x = timerLink.timer;
    var tLabel = '', tNext = '';
    var tRunning = false;
    var tEnd = 0, tLeft = 0, tWarn = 60000, tDanger = 15000;
    if (timer == 'x' && x != null) {
      tLabel = x.anchor.isEmpty ? x.title : '${x.title} · ${x.anchor}';
      tNext = x.next;
      tRunning = x.running;
      tEnd = x.endLocalMs;
      tLeft = x.remainingMs;
      tWarn = x.warnMs;
      tDanger = x.dangerMs;
    } else if (timer == 'prox') {
      tLabel = countdownLabel.value;
      tRunning = countdownRunning.value;
      tEnd = countdownEndMs.value;
      tLeft = countdownLeftMs.value;
    }
    return LiveState(
      text: cur?.text ?? '',
      footer: cur?.footer ?? '',
      group: cur?.group ?? '',
      clearText: clearText.value,
      clearBackground: clearBackground.value,
      logo: logo.value,
      black: black.value,
      theme: themeFor(item).toJson(),
      kind: item?.kind.name ?? 'song',
      media: cur?.media ?? '',
      mediaType: cur?.mediaType ?? '',
      bgMedia: bgMedia.value,
      bgMediaType: bgMediaType.value,
      videoPlaying: videoPlaying.value,
      videoAnchorMs: videoAnchorMs.value,
      videoPosMs: videoPosMs.value,
      videoLoop: videoLoop.value,
      videoVolume: videoVolume.value,
      videoStartMs: liveIsVideo ? metaFor(cur!.media).inMs : 0,
      videoEndMs: liveIsVideo ? metaFor(cur!.media).outMs : 0,
      videoLengthMs: liveVideoLengthMs,
      timerSource: timer,
      timerLabel: tLabel,
      timerNext: tNext,
      timerRunning: tRunning,
      timerEndMs: tEnd,
      timerRemainingMs: tLeft,
      timerWarnMs: tWarn,
      timerDangerMs: tDanger,
      timerOnMain: timer.isNotEmpty && timerOnMain.value,
      transition: transition.value,
      transitionMs: transitionMs.value,
      itemTitle: item?.title ?? '',
      nextText: nxt == null ? '' : (nxt.text.isNotEmpty ? nxt.text : (nxt.hasMedia ? '[${nxt.group}]' : '')),
      nextGroup: nxt?.group ?? '',
      stageMessage: stageMessage.value,
    );
  }

  /// Short names for the phone's "jump to" buttons: V1, C, V2… verse numbers, or slide numbers.
  static List<String> slideCodes(List<SlideData> slides, {required bool scripture}) {
    final out = <String>[];
    String? prevGroup;
    var part = 1;
    for (var n = 0; n < slides.length; n++) {
      final s = slides[n];
      String code;
      if (scripture) {
        final i = s.group.lastIndexOf(':');
        code = i >= 0 ? s.group.substring(i + 1) : s.group;
      } else if (s.hasMedia) {
        code = '${n + 1}';
      } else {
        code = SongSection.codeFor(s.group);
      }
      if (s.group == prevGroup && !s.hasMedia) {
        part++;
        code = '$code·$part';
      } else {
        part = 1;
      }
      prevGroup = s.group;
      out.add(code);
    }
    return out;
  }

  /// Sent to every output window, stage display and phone.
  Map<String, dynamic> snapshot() {
    final scripture = liveItem.value?.kind == ScheduleKind.scripture;
    final codes = slideCodes(liveSlides, scripture: scripture);
    return {
      'live': liveState.toJson(),
      'service': serviceName.value,
      'items': [for (final it in schedule) {'title': it.title, 'kind': it.kind.name}],
      'liveItem': liveItemIndex.value,
      'slides': [
        for (var i = 0; i < liveSlides.length; i++) {'group': liveSlides[i].group, 'code': codes[i]},
      ],
      'liveSlide': liveSlide.value,
      'isVideo': liveIsVideo,
    };
  }

  // =================================================================== phones and windows

  void _onRemote(Map<String, dynamic> m, HubClient from) {
    int idx() => (m['index'] as num?)?.toInt() ?? -1;
    switch (m['cmd']) {
      case 'next':
        next();
      case 'prev':
        previous();
      case 'goto':
        gotoLiveSlide(idx());
      case 'item':
        goLiveScheduleItem(idx());
      case 'clear':
        toggleClearText();
      case 'logo':
        toggleLogo();
      case 'black':
        toggleBlack();
      case 'play':
        toggleVideoPlay();
      case 'restart':
        restartVideo();
      case 'fade':
        fadeOutVideo();
      case 'message':
        sendStageMessage(m['text']?.toString() ?? '');
    }
    final name = from.name.isEmpty ? 'A phone' : from.name;
    lastRemote.value = '$name · ${m['cmd']}';
  }

  void _onClients(List<HubClient> list) {
    final before = clients.where((c) => c.role == 'remote').map((c) => c.id).toSet();
    clients.assignAll(list);
    for (final c in list) {
      if (c.role == 'output' && c.local) OutputService.to.markConnected(OutputKind.main);
      if (c.role == 'stage' && c.local) OutputService.to.markConnected(OutputKind.stage);
      if (c.role == 'remote' && c.canControl && !before.contains(c.id)) _say('${c.name} connected as a remote');
    }
  }

  List<HubClient> get remotes => clients.where((c) => c.role == 'remote' && c.canControl).toList();

  // =================================================================== plumbing

  void _changed({bool save = false}) {
    version.value++;
    if (!_publishQueued) {
      _publishQueued = true;
      scheduleMicrotask(() {
        _publishQueued = false;
        _hub?.broadcast();
      });
    }
    if (save) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 600), _saveNow);
    }
  }

  /// The schedule being worked on is kept on the laptop, so it is still there after a restart.
  void _saveNow() {
    Store.setCurrentSchedule(jsonEncode({
      'name': serviceName.value,
      'items': schedule.map((i) => i.toJson()).toList(),
    }));
  }

  void _restoreSchedule() {
    final raw = Store.currentSchedule;
    if (raw == null) return;
    try {
      final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      serviceName.value = j['name'] as String? ?? serviceName.value;
      schedule.assignAll(((j['items'] as List?) ?? const []).map((e) => ScheduleItem.fromJson(Map<String, dynamic>.from(e as Map))));
    } catch (_) {}
  }

  void _say(String m) {
    notice.value = null;
    notice.value = m;
  }

  @override
  void onClose() {
    _saveNow();
    timerLink.stop();
    _hub?.stop();
    super.onClose();
  }
}

/// LiveState for drawing one slide on its own (preview pane, thumbnails).
class LiveStateFor {
  LiveStateFor._();

  static LiveState slide(SlideData? s, SlideTheme theme, ScheduleKind kind) => LiveState(
        text: s?.text ?? '',
        footer: s?.footer ?? '',
        group: s?.group ?? '',
        theme: theme.toJson(),
        kind: kind.name,
        media: s?.media ?? '',
        mediaType: s?.mediaType ?? '',
      );
}
