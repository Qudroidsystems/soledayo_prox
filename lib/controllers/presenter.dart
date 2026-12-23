import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import 'bible_style.dart';
import '../core/config.dart';
import '../core/storage.dart';
import '../data/bible.dart';
import '../data/bible_import.dart';
import '../data/models.dart';
import '../data/slide_theme.dart';
import '../data/stage_layout.dart';
import '../data/song_import.dart';
import '../data/song_migration.dart';
import '../services/activity_log.dart';
import '../services/read_along.dart';
import '../services/emphasis.dart';
import '../services/license_service.dart';
import '../services/bible_store.dart';
import '../services/hub_server.dart';
import '../services/presenter_cloud.dart';
import '../services/library_db.dart';
import '../services/media_store.dart';
import '../services/operator_link.dart';
import '../services/output_service.dart';
import '../services/collab_sync.dart';
import '../services/presentation_import.dart';
import '../services/screen_props.dart';
import '../services/timer_link.dart';
import '../services/video_tools.dart';
import '../widgets/motion_background.dart';
import '../widgets/word_study.dart';
import '../data/strongs.dart';
import 'account.dart';
import 'led_wall.dart';

/// The heart of the operator's laptop: the library, the service schedule, and what is live.
///
/// Every change is sent at once to the output windows, the stage display and the phones (through the hub).
class Presenter extends GetxService {
  static Presenter get to => Get.find();

  // ---- library ----
  final RxList<Song> songs = <Song>[].obs;
  /// The Bible version on the screens (the KJV until another is chosen).
  final Rxn<Bible> bible = Rxn<Bible>();
  final RxnString bibleError = RxnString();

  /// The English KJV, always loaded (verse detection matches what the preacher reads against it).
  final Rxn<Bible> kjv = Rxn<Bible>();

  /// Versions shown together with the main one on each slide (e.g. KJV with Yoruba and WEB), at most 3.
  final RxList<Bible> parallelBibles = <Bible>[].obs;

  /// How parallel versions sit on the slide: 'stacked' (one under another) or 'columns' (side by side).
  final RxString parallelLayout = 'stacked'.obs;

  static const maxParallel = 3;

  /// Every version that can be chosen: the built-in KJV, then the ones added from files.
  final RxList<BibleVersion> bibleVersions = <BibleVersion>[BibleVersion.kjv].obs;
  final RxBool bibleLoading = false.obs;
  final Map<String, Bible> _bibles = {};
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

  /// How the stage display is arranged (Stage Display designer).
  final Rx<StageLayout> stageLayout = const StageLayout().obs;

  /// The name tag showing (empty = none), its title and colour style, and the saved ones.
  final RxString nameTag = ''.obs;
  final RxString nameTitle = ''.obs;
  final RxString nameStyle = 'gold'.obs;
  final RxList<(String, String)> savedNameTags = <(String, String)>[].obs;
  final RxInt nameTagSeconds = 10.obs;
  Timer? _nameTimer;

  /// A message on the main screen for the congregation (empty = none), and how it looks.
  final RxString screenMessage = ''.obs;
  final RxString messageStyle = 'ticker'.obs; // ticker | banner | alert
  final RxString messageColor = 'gold'.obs;
  final RxString messageLabel = 'Announcement'.obs;
  final RxInt messageSpeed = 2.obs;

  /// Seconds the message stays (0 = until cleared).
  final RxInt messageSeconds = 0.obs;

  /// Where the message box sends: 'screen', 'stage' or 'both'.
  final RxString messageTarget = 'screen'.obs;
  final RxList<String> recentMessages = <String>[].obs;
  int _messageId = 0;
  Timer? _messageTimer;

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

  // ---- timer: followed from SOLEDAYO X, or SoleXpro's own countdown ----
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
  final RxInt transitionMs = 500.obs;

  /// Bumped on every change; widgets that draw the live / preview screens listen to it.
  final RxInt version = 0.obs;

  // ---- connections ----
  final RxList<HubClient> clients = <HubClient>[].obs;
  final RxString pin = ''.obs;
  final RxList<String> addresses = <String>[].obs;
  final RxnString notice = RxnString();

  /// "Bro. Tunde · next" — shown on the laptop when a phone does something.
  final RxnString lastRemote = RxnString();

  // ---- several operators ----
  /// The look of what a joined operator put live (their theme); null = this laptop's themes.
  final Rxn<SlideTheme> liveTheme = Rxn<SlideTheme>();

  /// Who put the live item up ("Tolu · Scripture"); empty = this laptop.
  final RxString liveBy = ''.obs;

  /// Joined operators must wait for this laptop to take their items live.
  final RxBool operatorApprove = false.obs;

  /// Items joined operators asked to put live (approval on).
  final RxList<PendingLive> pendingLive = <PendingLive>[].obs;

  HubServer? _hub;
  bool _publishQueued = false;
  Timer? _saveTimer;
  LibraryDb? _db;

  Future<Presenter> start() async {
    BibleStyle.to.onChanged = _styleChanged; // FS / LT, background and text animation reach the screens at once
    pin.value = Store.pin;
    transition.value = Store.transition;
    videoVolume.value = Store.videoVolume;
    videoEndAction.value = Store.videoEndAction;
    _loadVideoMeta();
    versesPerSlide.value = Store.versesPerSlide;
    recentRefs.assignAll(Store.recentRefs);
    transitionMs.value = Store.transitionMs;
    _loadStageAndNames();
    _restoreSchedule();
    // The screens show the trial / unlicensed mark: send it again when the licence changes.
    if (Get.isRegistered<LicenseService>()) ever(LicenseService.to.status, (_) => _changed());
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
      operatorExtra: operatorExtra,
      info: () => {
        'name': Get.isRegistered<PresenterCloud>() ? PresenterCloud.to.name.value : PresenterCloud.computerName(),
        'version': AppConfig.version,
        'features': PresenterCloud.features(),
        if (Get.isRegistered<PresenterCloud>()) 'id': PresenterCloud.to.device,
      },
    );
    operatorApprove.value = Store.operatorApprove;
    if (Get.isRegistered<OperatorLink>()) {
      OperatorLink.to
        ..onState = mirror
        ..onNotice = _say;
    }
    if (!await _hub!.start()) _say(_hub!.error ?? 'Could not start the network hub');
    addresses.assignAll(await HubServer.localAddresses());

    // The Bibles load in the background (about a second each).
    unawaited(_loadBibles());

    timerMode.value = Store.timerMode;
    timerFollow.value = Store.timerFollow;
    timerMirror.value = Store.timerMirror;
    if (timerMode.value != 'off') timerLink.start(host: Store.timerHost, pin: Store.timerPin);

    OutputService.to.beforeQuit = _saveNow;
    return this;
  }

  /// Checks the signed-in person's role (always yes without a church server). Says why when not.
  /// [permission] for whoever is using this laptop; says so when not allowed.
  bool may(String permission, String what) => _may(permission, what);

  /// Who sent the last command from another laptop or a phone, and when (for undo's "who").
  String actor = '';
  DateTime actorAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool _may(String permission, String what) {
    if (!Get.isRegistered<Account>() || Account.to.can(permission)) return true;
    _say('Your role does not allow $what.');
    ActivityLog.to.add('denied', what);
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
    ActivityLog.to.add('song', '${song.id == null ? 'Added' : 'Changed'} ${saved.title}');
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
    ActivityLog.to.add('song', 'Deleted ${song.title}');
    songs.removeWhere((s) => s.id == song.id);
    _changed();
  }

  /// Reads song files (SongSelect .txt / .usr, OpenLyrics .xml, plain text) into the library.
  /// Songs already in the library (same title and author) are skipped.
  /// Returns (added, already there, could not read).
  /// Songs read from another program (EasyWorship): added unless the library already has them.
  /// Returns (added, already there).
  Future<(int, int)> addSongs(List<Song> list) async {
    if (!_may('songs.edit', 'adding songs')) return (0, list.length);
    final db = _db;
    if (db == null) return (0, list.length);
    String key(Song s) => '${s.title.trim().toLowerCase()}|${s.author.trim().toLowerCase()}';
    final have = songs.map(key).toSet();
    var added = 0, skipped = 0;
    for (final song in list) {
      if (!have.add(key(song))) {
        skipped++;
        continue;
      }
      await db.saveSong(song);
      added++;
    }
    songs.assignAll(await db.songs());
    _changed();
    return (added, skipped);
  }

  Future<void> deleteSongs(List<Song> list) async {
    for (final s in list) {
      await deleteSong(s);
    }
  }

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
        final name = path.split(Platform.pathSeparator).last;
        Song? song;
        if (SongMigration.handles(name, bytes)) {
          // ProPresenter 6 / 7, FreeShow, OpenSong.
          song = SongMigration.parse(name, bytes);
        } else {
          String text;
          try {
            text = utf8.decode(bytes);
          } catch (_) {
            text = latin1.decode(bytes); // older Windows files
          }
          song = SongImport.parse(name, text);
        }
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

  /// Copies pictures / videos into the library and returns them (for backgrounds chosen from a file).
  Future<List<MediaItem>> importMediaFiles(List<String> paths) async {
    if (!_may('media.manage', 'adding media')) return const [];
    final out = <MediaItem>[];
    for (final p in paths) {
      try {
        out.add(await MediaStore.importFile(p));
      } catch (e) {
        _say('$e');
      }
    }
    await refreshMedia();
    return out;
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
    if (joinedToMain) {
      final file = m?.file ?? '';
      if (file.isNotEmpty) {
        OperatorLink.to.sendMedia([file]).then((_) => _relay('bg', {'media': file, 'type': m?.type ?? ''}));
      } else {
        _relay('bg', {'media': '', 'type': ''});
      }
      return;
    }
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
    final t = item?.themeId != null ? themeById(item!.themeId) : themeById(item?.kind == ScheduleKind.scripture ? scriptureThemeId.value : songThemeId.value);
    // Scripture follows the Bible toolbar: full screen or lower third, background, text animation.
    if (item?.kind == ScheduleKind.scripture) return BibleStyle.to.apply(t);
    // Songs: the lyrics animation (word by word…).
    if (item?.kind == ScheduleKind.song) return BibleStyle.to.applySong(t);
    return t;
  }

  /// Sends the live state to the screens again (after a Bible toolbar setting changed).
  void refreshScreens() => _changed();

  /// A Bible or song setting changed: a live song is laid out again (lines per slide, language),
  /// staying on the same part of the song.
  void _styleChanged() {
    final live = liveItem.value;
    if (live != null && live.kind == ScheduleKind.song) {
      final was = liveSlide.value >= 0 && liveSlide.value < liveSlides.length ? liveSlides[liveSlide.value].group : null;
      final fresh = slidesOf(live);
      liveSlides.assignAll(fresh);
      final i = was == null ? -1 : fresh.indexWhere((x) => x.group == was);
      liveSlide.value = fresh.isEmpty ? -1 : (i >= 0 ? i : liveSlide.value.clamp(0, fresh.length - 1));
    }
    _changed();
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
    ActivityLog.to.add('theme', 'Saved ${saved.name}');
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
      if (s != null) return s.slides(maxLines: BibleStyle.to.songMaxLines, language: BibleStyle.to.songLanguage.value);
    }
    return item.slides;
  }

  void showSong(Song s) {
    showing.value = ScheduleItem.song(s);
    showingIndex.value = -1;
    _changed();
  }

  void showScripture(String reference, List<SlideData> slides) {
    showing.value = ScheduleItem.scripture(reference, slides, version: versionLabel);
    showingIndex.value = -1;
    _changed();
  }

  /// Long verses go over two to four slides, so the words stay big (one version on the screens).
  final RxBool splitLongVerses = (GetStorage().read<bool>('split_long_verses') ?? true).obs;

  void toggleSplitLongVerses() {
    splitLongVerses.value = !splitLongVerses.value;
    GetStorage().write('split_long_verses', splitLongVerses.value);
    _say(splitLongVerses.value ? 'Long verses go over two or more slides' : 'Each verse on one slide, however long');
    _changed();
  }

  /// Each slide whose words are long becomes two to four, split at a comma, colon or full stop.
  static List<SlideData> _splitLong(List<SlideData> slides) {
    final out = <SlideData>[];
    for (final s in slides) {
      final parts = splitLongText(s.text);
      if (parts.length < 2) {
        out.add(s);
        continue;
      }
      for (var i = 0; i < parts.length; i++) {
        out.add(SlideData(group: s.group, text: parts[i], footer: '${s.footer} (${i + 1}/${parts.length})', media: s.media, mediaType: s.mediaType));
      }
    }
    return out;
  }

  /// [text] in two to four parts of about the same length when it is longer than [max] letters,
  /// broken after punctuation where it can, otherwise between words.
  static List<String> splitLongText(String text, {int max = 240}) {
    final t = text.trim();
    if (t.length <= max) return [t];
    final n = (t.length / max).ceil().clamp(2, 4);
    final out = <String>[];
    var rest = t;
    for (var k = n; k > 1; k--) {
      final target = rest.length / k;
      int? best;
      var bestScore = double.infinity;
      for (final m in RegExp(r'[;:,.!?]\s').allMatches(rest)) {
        final pos = m.start + 1;
        final d = (pos - target).abs();
        if (d < bestScore && pos > target * 0.5 && pos < rest.length - 20) {
          best = pos;
          bestScore = d;
        }
      }
      if (best == null || bestScore > target * 0.4) {
        final sp = rest.lastIndexOf(' ', target.round());
        best = sp > 0 ? sp : target.round();
      }
      out.add(rest.substring(0, best).trim());
      rest = rest.substring(best).trim();
    }
    out.add(rest);
    return out.where((x) => x.isNotEmpty).toList();
  }

  /// The slides for a Bible passage, with the chosen number of verses per slide.
  /// With parallel versions chosen, their text shares each slide (stacked or in columns).
  List<SlideData> scriptureSlides(BibleRef ref) {
    final b = bible.value;
    if (b == null) return const [];
    final n = versesPerSlide.value;
    final main = b.slides(ref, perSlide: n);
    final others = [
      for (final o in parallelBibles)
        if (o.hasBook(ref.book)) (o.translation, o.slides(ref, perSlide: n)),
    ];
    if (others.isEmpty) return splitLongVerses.value ? _splitLong(main) : main;
    final columns = parallelLayout.value == 'columns';
    return [
      for (var i = 0; i < main.length; i++)
        () {
          final parts = [main[i].text];
          final names = [b.translation];
          for (final (abbr, slides) in others) {
            if (i < slides.length && slides[i].text.trim().isNotEmpty) {
              parts.add(slides[i].text);
              names.add(abbr);
            }
          }
          if (parts.length == 1) return main[i];
          return SlideData(
            group: main[i].group,
            text: ParallelText.join(parts, columns: columns),
            footer: '${main[i].group} · ${names.join(' · ')}',
            media: main[i].media,
            mediaType: main[i].mediaType,
          );
        }(),
    ];
  }

  // ------------------------------------------------------------------ Bible versions

  /// "KJV", or "KJV + YCB + WEB" with parallel versions: shown with references in the schedule.
  String get versionLabel => [bible.value?.translation ?? 'KJV', for (final o in parallelBibles) o.translation].join(' + ');

  Future<void> _loadBibles() async {
    try {
      final k = await Bible.kjv();
      kjv.value = k;
      _bibles['KJV'] = k;
    } catch (e) {
      bibleError.value = 'Could not load the KJV Bible: $e';
      return;
    }
    await _installBundledVersions();
    bibleVersions.assignAll([BibleVersion.kjv, ...await BibleStore.list()]);
    parallelLayout.value = Store.bibleLayout == 'columns' ? 'columns' : 'stacked';
    await chooseBible(Store.bibleVersion, save: false);
    final keep = <Bible>[];
    for (final abbr in Store.bibleParallel) {
      final o = await _bibleFor(abbr);
      if (o != null && !_same(o.translation, bible.value?.translation ?? '') && keep.length < maxParallel) keep.add(o);
    }
    parallelBibles.assignAll(keep);
    bible.value ??= kjv.value;
  }

  static bool _same(String a, String b) => a.toUpperCase() == b.toUpperCase();

  /// Public-domain versions that come with SoleXpro (ASV, Darby, YLT): saved like added versions
  /// the first time, so they can be chosen, shown in parallel and removed like any other.
  static const bundledVersions = ['ASV', 'DBY', 'YLT'];

  Future<void> _installBundledVersions() async {
    try {
      final have = {for (final v in await BibleStore.list()) v.abbr.toUpperCase()};
      final removed = Store.removedBundledBibles;
      for (final abbr in bundledVersions) {
        if (have.contains(abbr) || removed.contains(abbr)) continue;
        final bytes = (await rootBundle.load('assets/bible/versions/$abbr.json.gz')).buffer.asUint8List();
        final data = await compute(_decodeBundled, bytes);
        await BibleStore.save(data);
      }
    } catch (e) {
      debugPrint('Bundled Bible versions: $e');
    }
  }

  static BibleData _decodeBundled(Uint8List gz) => BibleData.fromJson(jsonDecode(utf8.decode(GZipCodec().decode(gz))) as Map);

  BibleVersion? _version(String abbr) {
    for (final v in bibleVersions) {
      if (_same(v.abbr, abbr)) return v;
    }
    return null;
  }

  /// The Bible for [abbr], read from its file the first time it is chosen.
  Future<Bible?> _bibleFor(String abbr) async {
    final key = abbr.toUpperCase();
    final have = _bibles[key];
    if (have != null) return have;
    final v = _version(abbr);
    if (v == null || v.builtIn) return null;
    bibleLoading.value = true;
    try {
      return _bibles[key] = Bible.fromData(await BibleStore.load(v.abbr));
    } catch (e) {
      _say('Could not open ${v.abbr}: $e');
      return null;
    } finally {
      bibleLoading.value = false;
    }
  }

  void _saveParallel() {
    Store.setBibleParallel([for (final o in parallelBibles) o.translation]);
    _changed();
  }

  /// Puts version [abbr] on the screens from the next passage shown.
  Future<void> chooseBible(String abbr, {bool save = true}) async {
    if (save && !_may('bible.show', 'changing the Bible version')) return;
    final b = await _bibleFor(abbr) ?? kjv.value;
    if (b == null) return;
    bible.value = b;
    final before = parallelBibles.length;
    parallelBibles.removeWhere((o) => _same(o.translation, b.translation));
    if (save) {
      Store.setBibleVersion(b.translation);
      if (parallelBibles.length != before) {
        _saveParallel();
      } else {
        _changed();
      }
    }
  }

  /// Is [abbr] shown in parallel with the main version?
  bool isParallel(String abbr) => parallelBibles.any((o) => _same(o.translation, abbr));

  /// Adds version [abbr] beside the main one, or takes it away again.
  Future<void> toggleParallel(String abbr) async {
    if (!_may('bible.show', 'changing the Bible version')) return;
    if (isParallel(abbr)) {
      parallelBibles.removeWhere((o) => _same(o.translation, abbr));
    } else {
      if (_same(abbr, bible.value?.translation ?? '')) return;
      if (parallelBibles.length >= maxParallel) {
        _say('Up to ${maxParallel + 1} versions fit on a slide. Take one away first.');
        return;
      }
      final o = await _bibleFor(abbr);
      if (o == null) return;
      parallelBibles.add(o);
    }
    _saveParallel();
  }

  void clearParallel() {
    if (parallelBibles.isEmpty) return;
    parallelBibles.clear();
    _saveParallel();
  }

  void setParallelLayout(String layout) {
    parallelLayout.value = layout == 'columns' ? 'columns' : 'stacked';
    Store.setBibleLayout(parallelLayout.value);
    _changed();
  }

  /// May this person add and remove Bible versions? (Says why not.)
  bool mayManageBibles() => _may('bible.versions', 'adding or removing Bible versions');

  /// Reads Bible files, folders of USFM books or .zip downloads. Throws with a plain message on failure.
  Future<BibleData> readBibleFiles(List<String> paths) => BibleStore.readFiles(paths);

  /// Keeps [data] as a version (replacing one with the same abbreviation).
  Future<void> addBibleVersion(BibleData data) async {
    if (!mayManageBibles()) return;
    try {
      final v = await BibleStore.save(data);
      final key = v.abbr.toUpperCase();
      final b = Bible.fromData(data);
      _bibles[key] = b;
      bibleVersions.removeWhere((e) => !e.builtIn && e.abbr.toUpperCase() == key);
      bibleVersions.add(v);
      if (bible.value?.translation.toUpperCase() == key) bible.value = b;
      final i = parallelBibles.indexWhere((o) => o.translation.toUpperCase() == key);
      if (i >= 0) parallelBibles[i] = b;
      _say('${v.abbr} added · ${data.coverage} · ${data.verseCount} verses');
      ActivityLog.to.add('bible', 'Added ${v.abbr} (${data.name})');
    } catch (e) {
      _say('Could not save ${data.abbr}: $e');
    }
  }

  Future<void> removeBibleVersion(String abbr) async {
    final v = _version(abbr);
    if (v == null || v.builtIn || !mayManageBibles()) return;
    final key = abbr.toUpperCase();
    await BibleStore.remove(v.abbr);
    _bibles.remove(key);
    if (bundledVersions.contains(key)) Store.setRemovedBundledBibles({...Store.removedBundledBibles, key}.toList());
    bibleVersions.removeWhere((e) => !e.builtIn && e.abbr.toUpperCase() == key);
    if (bible.value?.translation.toUpperCase() == key) await chooseBible('KJV');
    if (isParallel(v.abbr)) {
      parallelBibles.removeWhere((o) => o.translation.toUpperCase() == key);
      _saveParallel();
    }
    _say('${v.abbr} removed');
    ActivityLog.to.add('bible', 'Removed ${v.abbr}');
  }

  /// The Bible passage on the screens now (the live slide's verses), or null.
  BibleRef? get liveVerse {
    final i = liveSlide.value;
    if (i < 0 || i >= liveSlides.length) return null;
    final g = liveSlides[i].group;
    if (g.isEmpty || !RegExp(r'\d+:\d+').hasMatch(g)) return null;
    return BibleRef.parse(g);
  }

  /// Puts [ref] up: when the passage on the screens already has that verse, its slide goes live
  /// (so "the next verse" moves along the passage); otherwise like [showPassage].
  void showVerse(BibleRef ref, {bool live = false}) {
    final item = liveItem.value;
    final v = ref.from;
    if (live && item != null && v != null && (ref.to == null || ref.to == v)) {
      for (var i = 0; i < liveSlides.length; i++) {
        final g = BibleRef.parse(liveSlides[i].group);
        if (g == null || g.book != ref.book || g.chapter != ref.chapter || g.from == null) continue;
        if (v >= g.from! && v <= (g.to ?? g.from!)) {
          if (i != liveSlide.value) goLive(item, i, scheduleIndex: liveItemIndex.value >= 0 ? liveItemIndex.value : null);
          return;
        }
      }
    }
    showPassage(ref, live: live);
  }

  /// Shows a Bible passage in the slide grid (and remembers it in "Recent"). [live]: put its first slide on the screens.
  void showPassage(BibleRef ref, {bool live = false}) {
    if (!_may('bible.show', 'showing Bible passages')) return;
    final slides = scriptureSlides(ref);
    if (slides.isEmpty) return;
    showScripture('${ref.label} ($versionLabel)', slides);
    recentRefs.remove(ref.label);
    recentRefs.insert(0, ref.label);
    if (recentRefs.length > 10) recentRefs.removeRange(10, recentRefs.length);
    Store.setRecentRefs(recentRefs.toList());
    if (live) goLiveShowing(0);
  }

  /// A Greek or Hebrew word study as a slide (from a Strong's tag or a word heard in the sermon).
  void showWordStudy(StrongsEntry e, {bool live = false}) {
    if (!_may('bible.show', 'showing Bible passages')) return;
    showScripture(WordStudy.title(e), [SlideData(group: WordStudy.title(e), text: WordStudy.encode(e))]);
    if (live) goLiveShowing(0);
  }

  /// Takes a word study off the screen (back to the text being shown before, or clear).
  void clearWordStudy() {
    final live = liveItem.value;
    if (live != null && live.slides.isNotEmpty && WordStudy.isWordStudy(live.slides.first.text) && !clearText.value) toggleClearText();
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
    if (CollabSync.to.following) {
      CollabSync.to.addItem(item);
      return;
    }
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
    if (CollabSync.to.following) {
      CollabSync.to.removeItem(i);
      return;
    }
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
    if (CollabSync.to.following) {
      CollabSync.to.moveItem(oldIndex, newIndex);
      return;
    }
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
    if (CollabSync.to.following) {
      CollabSync.to.replace('New service', const []);
      return;
    }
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
    if (CollabSync.to.following) {
      CollabSync.to.rename(name.trim());
      return;
    }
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
    if (CollabSync.to.following) {
      CollabSync.to.replace(s.name, s.items);
      return;
    }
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
    if (joinedToMain) {
      final link = OperatorLink.to;
      if (!OperatorLanes.allows(link.lane.value, item.kind)) {
        _say('Your part is ${OperatorLanes.label(link.lane.value)}: ask the main operator to put this up');
        return;
      }
      link.goLive(item, slides, slide.clamp(0, slides.length - 1), themeFor(item));
      return;
    }
    if (liveItem.value?.id != item.id) ActivityLog.to.add('live', '${item.kind.tag} · ${item.title}');
    liveTheme.value = null;
    liveBy.value = '';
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
    if (joinedToMain) {
      if (liveSlides.isEmpty && showing.value != null) {
        goLiveShowing(0);
      } else {
        _relay('next');
      }
      return;
    }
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
    if (_relay('prev')) return;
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
    if (_relay('goto', {'index': i})) return;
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
    if (_relay('play')) return;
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
    if (_relay('restart')) return;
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
    if (_relay('fade')) return;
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
    if (_relay('clear')) return;
    _flip(clearText);
  }
  void toggleClearBackground() {
    if (!_may('live.control', 'changing the screens')) return;
    if (_relay('clearbg')) return;
    _flip(clearBackground);
  }

  void toggleLogo() {
    if (!_may('live.control', 'changing the screens')) return;
    if (_relay('logo')) return;
    logo.value = !logo.value;
    if (logo.value) black.value = false;
    _changed();
  }

  void toggleBlack() {
    if (!_may('live.control', 'changing the screens')) return;
    if (_relay('black')) return;
    black.value = !black.value;
    if (black.value) logo.value = false;
    _changed();
  }

  void _flip(RxBool b) {
    b.value = !b.value;
    _changed();
  }

  // =================================================================== stage display, name tags

  void _loadMessageLook() {
    final m = Store.messageLook;
    messageStyle.value = '${m['style'] ?? 'ticker'}';
    messageColor.value = '${m['color'] ?? 'gold'}';
    messageLabel.value = '${m['label'] ?? 'Announcement'}';
    messageSpeed.value = (m['speed'] as num?)?.toInt() ?? 2;
    messageSeconds.value = (m['seconds'] as num?)?.toInt() ?? 0;
    messageTarget.value = '${m['target'] ?? 'screen'}';
    recentMessages.assignAll(Store.recentMessages);
  }

  /// Changes how screen messages look (the one showing changes at once).
  void setMessageLook({String? style, String? color, String? label, int? speed, int? seconds, String? target}) {
    if (style != null) messageStyle.value = style;
    if (color != null) messageColor.value = color;
    if (label != null) messageLabel.value = label;
    if (speed != null) messageSpeed.value = speed;
    if (seconds != null) messageSeconds.value = seconds;
    if (target != null) messageTarget.value = target;
    Store.setMessageLook({
      'style': messageStyle.value,
      'color': messageColor.value,
      'label': messageLabel.value,
      'speed': messageSpeed.value,
      'seconds': messageSeconds.value,
      'target': messageTarget.value,
    });
    if (screenMessage.value.isNotEmpty) _changed();
  }

  /// Sends the message box to where [messageTarget] says: the main screen, the stage display or both.
  void sendMessage(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    final target = messageTarget.value;
    if (target == 'stage' || target == 'both') sendStageMessage(t);
    if (target == 'screen' || target == 'both') showScreenMessage(t);
  }

  /// A message on the main screen for the congregation (parking, a child's parent, a notice).
  void showScreenMessage(String text, {String? style}) {
    if (!_may('live.control', 'showing messages on the screen')) return;
    final t = text.trim();
    if (t.isEmpty) return clearScreenMessage();
    if (_relay('screenmsg', {
      'text': t,
      'style': style ?? messageStyle.value,
      'color': messageColor.value,
      'label': messageLabel.value,
      'speed': messageSpeed.value,
      'seconds': messageSeconds.value,
    })) {
      return;
    }
    if (style != null) messageStyle.value = style;
    screenMessage.value = t;
    _messageId++;
    recentMessages.remove(t);
    recentMessages.insert(0, t);
    if (recentMessages.length > 12) recentMessages.removeRange(12, recentMessages.length);
    Store.setRecentMessages(recentMessages.toList());
    _messageTimer?.cancel();
    if (messageSeconds.value > 0) _messageTimer = Timer(Duration(seconds: messageSeconds.value), clearScreenMessage);
    _changed();
  }

  void clearScreenMessage() {
    if (_relay('screenmsg', {'text': ''})) return;
    _messageTimer?.cancel();
    if (screenMessage.value.isEmpty) return;
    screenMessage.value = '';
    _changed();
  }

  void _loadStageAndNames() {
    _loadMessageLook();
    try {
      final raw = Store.stageLayout;
      if (raw != null) stageLayout.value = StageLayout.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {}
    try {
      final raw = Store.nameTags;
      if (raw != null) {
        savedNameTags.assignAll([
          for (final e in (jsonDecode(raw) as List)) ('${(e as Map)['name'] ?? ''}', '${e['title'] ?? ''}'),
        ]);
      }
    } catch (_) {}
    nameTagSeconds.value = Store.nameTagSeconds;
  }

  void setStageLayout(StageLayout l) {
    stageLayout.value = l;
    Store.setStageLayout(jsonEncode(l.toJson()));
    _changed();
  }

  /// Shows a name tag ("Pastor Soledayo Ilemobayo · Senior Pastor"); it slides away after
  /// [nameTagSeconds] (0 = until hidden).
  void showNameTag(String name, String title, {String? style}) {
    if (!_may('live.control', 'showing name tags')) return;
    if (name.trim().isEmpty) return;
    if (_relay('nametag', {'name': name.trim(), 'title': title.trim(), 'style': style ?? nameStyle.value})) return;
    nameTag.value = name.trim();
    nameTitle.value = title.trim();
    if (style != null) nameStyle.value = style;
    _nameTimer?.cancel();
    if (nameTagSeconds.value > 0) _nameTimer = Timer(Duration(seconds: nameTagSeconds.value), hideNameTag);
    _changed();
  }

  void hideNameTag() {
    if (_relay('nametag', {'name': ''})) return;
    _nameTimer?.cancel();
    if (nameTag.value.isEmpty) return;
    nameTag.value = '';
    _changed();
  }

  void saveNameTag(String name, String title) {
    if (name.trim().isEmpty) return;
    savedNameTags.removeWhere((t) => t.$1 == name.trim());
    savedNameTags.insert(0, (name.trim(), title.trim()));
    _saveNameTags();
  }

  void deleteNameTag(String name) {
    savedNameTags.removeWhere((t) => t.$1 == name);
    _saveNameTags();
  }

  void _saveNameTags() => Store.setNameTags(jsonEncode([for (final t in savedNameTags) {'name': t.$1, 'title': t.$2}]));

  void setNameTagSeconds(int s) {
    nameTagSeconds.value = s;
    Store.setNameTagSeconds(s);
  }

  /// One of the built-in moving backgrounds behind the words (see MotionBackgrounds).
  void setBackgroundMotion(int i) {
    if (!_may('live.control', 'changing the background')) return;
    if (_relay('bg', {'media': 'motion:$i', 'type': 'motion'})) return;
    bgMedia.value = 'motion:$i';
    bgMediaType.value = 'motion';
    clearBackground.value = false;
    _changed();
  }

  /// A live camera behind the words: the preacher with the scripture over them ('' = the Mac's default camera).
  void setBackgroundCamera(String id) {
    if (!_may('live.control', 'changing the background')) return;
    if (_relay('bg', {'media': 'camera:$id', 'type': 'camera'})) return;
    bgMedia.value = 'camera:$id';
    bgMediaType.value = 'camera';
    clearBackground.value = false;
    _changed();
  }

  void sendStageMessage(String m) {
    if (!_may('stage.message', 'sending stage messages')) return;
    if (_relay('message', {'text': m.trim()})) return;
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

  /// Starts SoleXpro's own countdown ("Service starts in 5:00").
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
      _say('SOLEDAYO X lets SoleXpro watch only: enter its PIN in Timer › SOLEDAYO X to control it from here');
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
      _say('SOLEDAYO X lets SoleXpro watch only: enter its PIN to send the rundown');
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
      theme: (liveTheme.value ?? themeFor(item)).toJson(),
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
      // The timer gives way to the words when Tools › Screens & overlays says so.
      timerOnMain: timer.isNotEmpty && timerOnMain.value && !(Get.isRegistered<ScreenProps>() && ScreenProps.to.timerHidesForWords),
      transition: transition.value,
      transitionMs: transitionMs.value,
      itemTitle: item?.title ?? '',
      nextText: nxt == null ? '' : (nxt.text.isNotEmpty ? nxt.text : (nxt.hasMedia ? '[${nxt.group}]' : '')),
      nextGroup: nxt?.group ?? '',
      stageMessage: stageMessage.value,
      nameTag: nameTag.value,
      nameTitle: nameTitle.value,
      nameStyle: nameStyle.value,
      screenMessage: screenMessage.value,
      messageStyle: messageStyle.value,
      messageColor: messageColor.value,
      messageLabel: messageLabel.value,
      messageSpeed: messageSpeed.value,
      messageId: _messageId,
      stageLayout: stageLayout.value.toJson(),
      watermark: Get.isRegistered<LicenseService>() ? LicenseService.to.status.value.watermark : '',
      readTo: _readTo(item, cur),
      readColor: ReadAlong.to.color.value,
      marks: Emphasis.to.marks.toList(),
    );
  }

  /// How far the reader has got on the live slide (scripture and songs only), or -1.
  int _readTo(ScheduleItem? item, SlideData? cur) {
    final r = ReadAlong.to;
    if (!r.enabled.value || cur == null || cur.text.trim().isEmpty) return -1;
    if (item?.kind != ScheduleKind.scripture && item?.kind != ScheduleKind.song) return -1;
    return r.isFor(cur.text) ? r.readTo.value : 0;
  }

  /// The screens follow the reader: push the live state again whenever another word is read.
  void followReading() {
    final r = ReadAlong.to;
    // A new live slide: start following from its first word.
    ever(version, (_) {
      final cur = currentSlide;
      r.setLiveText(cur?.text ?? '');
    });
    ever(r.readTo, (_) => _changed());
    ever(r.enabled, (_) => _changed());
    ever(r.color, (_) => _changed());
    // Bold and underlined words: shown at once, and gone when another item goes live.
    final e = Emphasis.to;
    ever(e.marks, (_) => _changed());
    String? liveId;
    ever(liveItem, (item) {
      final id = item == null ? null : '${item.id}·${item.title}';
      if (id != liveId) {
        liveId = id;
        if (e.marks.isNotEmpty) e.clear();
      }
    });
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

  /// More parts of the state from features (captions, band view, follow-along): key → value.
  static final Map<String, Object? Function()> snapshotExtras = {};

  /// A quick message for every window, stage display and browser page (not the full state).
  void sendAll(Map<String, dynamic> msg, {Set<String>? roles}) => _hub?.sendAll(msg, roles: roles);

  /// A command from a controller that is not connected live (Stream Deck, Companion, a key or MIDI pad):
  /// the same commands as the phone remote ({cmd: next | prev | goto | item | clear | logo | black | …}).
  void command(Map<String, dynamic> m, {String by = 'Controller'}) => _onRemote(m, HubClient('ctl', null, local: true)
    ..name = by
    ..role = 'remote'
    ..canControl = true);

  /// The port the hub opened (4646 unless taken).
  int get hubPort => _hub?.boundPort ?? AppConfig.port;

  /// Sends the full state again (after a feature changed what it adds to it).
  void resend() => _hub?.broadcast();

  // =================================================================== rehearsal mode

  /// Rehearsal mode: the congregation's screens (output windows, LED, NDI, rooms, the livestream and
  /// follow-along pages) keep what they showed when it was turned on, while the console, the stage
  /// display, the band view and phone remotes go on as usual. For training an operator, or rehearsing
  /// with the band, without anything reaching the congregation.
  final RxBool rehearsal = false.obs;
  Map<String, dynamic>? _frozen;

  /// What the congregation's screens get: the frozen state in rehearsal, else the live one.
  Map<String, dynamic> audienceSnapshot() => _frozen ?? snapshot();

  void startRehearsal() {
    if (rehearsal.value) return;
    if (!_may('live.control', 'rehearsal mode')) return;
    _frozen = Map<String, dynamic>.from(jsonDecode(jsonEncode(snapshot())) as Map);
    _hub?.audienceSnapshot = () => _frozen;
    rehearsal.value = true;
    _say('Rehearsal: the congregation’s screens are held');
    _changed();
  }

  /// Leaves rehearsal. The screens then show what is live now, or, with [clearWords], only the background.
  void endRehearsal({bool clearWords = false}) {
    if (!rehearsal.value) return;
    if (clearWords && !clearText.value) toggleClearText();
    rehearsal.value = false;
    _frozen = null;
    _hub?.audienceSnapshot = null;
    _say('Rehearsal over: the screens show the console again');
    _changed();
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
      if (Get.isRegistered<LedWall>()) 'led': LedWall.to.snapshot(),
      for (final e in snapshotExtras.entries) e.key: e.value(),
    };
  }

  // =================================================================== phones and windows

  /// A command from a phone whose words come through the church server (see PresenterCloud).
  void remoteCommand(Map<String, dynamic> m, HubClient from) => _onRemote(m, from);

  void _onRemote(Map<String, dynamic> m, HubClient from) {
    int idx() => (m['index'] as num?)?.toInt() ?? -1;
    final op = from.role == 'operator';
    actor = from.name.isEmpty ? (op ? 'An operator' : 'A phone') : from.name;
    actorAt = DateTime.now();
    final cmd = '${m['cmd']}';
    if (op && !operatorMay(from.lane, cmd)) {
      _hub?.sendTo(from.id, {'type': 'notice', 'text': 'Your part is ${OperatorLanes.label(from.lane)}: ask the main operator'});
      return;
    }
    if (op && CollabSync.to.onCommand(m, from)) return;
    switch (cmd) {
      case 'op.live' when op:
        _operatorLive(m, from);
        return;
      case 'op.chat' when op:
        operatorChat(from.name, '${m['text'] ?? ''}');
        return;
      case 'clearbg':
        toggleClearBackground();
      case 'bg':
        final media = '${m['media'] ?? ''}';
        if (MotionBackgrounds.indexOf(media) != null) {
          setBackgroundMotion(MotionBackgrounds.indexOf(media)!);
        } else if (media.startsWith('camera:')) {
          setBackgroundCamera(media.substring(7));
        } else if (media.isEmpty || !MediaStore.isSafe(media)) {
          setBackgroundMedia(null);
        } else {
          bgMedia.value = media;
          bgMediaType.value = '${m['type'] ?? MediaStore.typeOf(media)}';
          clearBackground.value = false;
          _changed();
        }
      case 'screenmsg':
        final t = '${m['text'] ?? ''}';
        if (t.isEmpty) {
          clearScreenMessage();
        } else {
          setMessageLook(
            color: m['color'] as String?,
            label: m['label'] as String?,
            speed: (m['speed'] as num?)?.toInt(),
            seconds: (m['seconds'] as num?)?.toInt(),
          );
          showScreenMessage(t, style: m['style'] as String?);
        }
      case 'nametag':
        final n = '${m['name'] ?? ''}';
        if (n.isEmpty) {
          hideNameTag();
        } else {
          showNameTag(n, '${m['title'] ?? ''}', style: m['style'] as String?);
        }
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
    final name = from.name.isEmpty ? (op ? 'An operator' : 'A phone') : from.name;
    lastRemote.value = '$name · $cmd';
  }

  // =================================================================== several operators

  /// This laptop is joined to the main laptop as a second operator.
  bool get joinedToMain => Get.isRegistered<OperatorLink>() && OperatorLink.to.joined.value;

  /// Sends [cmd] to the main laptop when joined; false when this laptop drives the screens itself.
  bool _relay(String cmd, [Map<String, dynamic> extra = const {}]) => joinedToMain && OperatorLink.to.command(cmd, extra);

  /// What an operator in [lane] may do besides putting items live (checked again by kind for op.live).
  static bool operatorMay(String lane, String cmd) {
    if (lane != 'support') return true;
    return const {'message', 'nametag', 'screenmsg', 'op.chat', 'op.presence'}.contains(cmd);
  }

  /// Joined operators on this laptop's hub.
  List<HubClient> get operators => clients.where((c) => c.role == 'operator' && c.canControl).toList();

  void _operatorLive(Map<String, dynamic> m, HubClient from) {
    try {
      final item = ScheduleItem.fromJson(Map<String, dynamic>.from(m['item'] as Map));
      final theme = SlideTheme.fromJson(Map<String, dynamic>.from(m['theme'] as Map));
      final req = PendingLive(clientId: from.id, by: from.name, lane: from.lane, item: item, slide: (m['slide'] as num?)?.toInt() ?? 0, theme: theme);
      if (!OperatorLanes.allows(from.lane, item.kind)) {
        _hub?.sendTo(from.id, {'type': 'notice', 'text': 'Your part is ${OperatorLanes.label(from.lane)}: ask the main operator to put this up'});
        return;
      }
      if (operatorApprove.value) {
        pendingLive.removeWhere((x) => x.clientId == from.id);
        pendingLive.add(req);
        _say('${from.name} wants to put up ${item.title}');
        _hub?.sendTo(from.id, {'type': 'notice', 'text': 'Waiting for the main operator to put up ${item.title}'});
        return;
      }
      takeOperatorLive(req);
    } catch (e) {
      _hub?.sendTo(from.id, {'type': 'notice', 'text': 'The main laptop could not read that item: $e'});
    }
  }

  /// Puts a joined operator's item live, in their theme.
  void takeOperatorLive(PendingLive r) {
    if (!_may('live.control', 'putting slides on the screens')) return;
    pendingLive.remove(r);
    if (r.item.slides.isEmpty) return;
    liveItem.value = r.item;
    liveItemIndex.value = -1;
    liveSlides.assignAll(r.item.slides);
    _setLiveSlide(r.slide.clamp(0, r.item.slides.length - 1));
    liveTheme.value = r.theme;
    liveBy.value = '${r.by} · ${OperatorLanes.label(r.lane)}';
    clearText.value = logo.value = black.value = false;
    _changed();
  }

  void declineOperatorLive(PendingLive r) {
    pendingLive.remove(r);
    _hub?.sendTo(r.clientId, {'type': 'notice', 'text': 'The main operator did not put up ${r.item.title}'});
  }

  void setOperatorApprove(bool v) {
    operatorApprove.value = v;
    Store.setOperatorApprove(v);
    if (!v) pendingLive.clear();
  }

  void setOperatorLane(HubClient c, String lane) {
    c.lane = lane;
    _hub?.sendTo(c.id, {'type': 'lane', 'lane': lane});
    clients.refresh();
  }

  void removeOperator(HubClient c) => _hub?.remove(c.id);

  /// A message to every operator. [mine]: typed on this laptop.
  void operatorChat(String from, String text, {bool mine = false}) {
    if (text.trim().isEmpty) return;
    if (joinedToMain) {
      OperatorLink.to.say(text);
      return;
    }
    final msg = {'type': 'chat', 'from': from, 'text': text.trim()};
    _hub?.sendToOperators(msg);
    if (Get.isRegistered<OperatorLink>()) {
      final chat = OperatorLink.to.chat;
      chat.insert(0, OperatorChat(from, text.trim(), DateTime.now()));
      if (chat.length > 50) chat.removeRange(50, chat.length);
    }
    if (!mine) _say('$from: ${text.trim()}');
  }

  /// Leaves the main laptop: this laptop drives its own screens again.
  Future<void> leaveMain() async {
    if (Get.isRegistered<OperatorLink>()) await OperatorLink.to.leave();
    liveTheme.value = null;
    liveBy.value = '';
    _changed();
  }

  /// Sent to joined operators with every update: the live item's slides, so their Live panel matches.
  /// A notice for one joined operator ("Some steps were skipped").
  void notifyOperator(HubClient c, String text) => _hub?.sendTo(c.id, {'type': 'notice', 'text': text});

  Map<String, dynamic> operatorExtra() {
    final item = liveItem.value;
    return {
      ...CollabSync.to.operatorExtra(),
      'item': item == null ? null : OperatorLink.payload(item, liveSlides),
      'slide': liveSlide.value,
      'by': liveBy.value,
    };
  }

  /// On a joined laptop: shows what the main laptop shows.
  void mirror(Map<String, dynamic> m) {
    try {
      final live = LiveState.fromJson(Map<String, dynamic>.from(m['live'] as Map));
      final op = m['op'] is Map ? Map<String, dynamic>.from(m['op'] as Map) : const <String, dynamic>{};
      CollabSync.to.onMainState(op);
      final itemJson = op['item'];
      if (itemJson is Map) {
        final item = ScheduleItem.fromJson(Map<String, dynamic>.from(itemJson));
        if (liveItem.value?.id != item.id || liveSlides.length != item.slides.length) {
          liveItem.value = item;
          liveSlides.assignAll(item.slides);
        }
      } else {
        liveItem.value = null;
        liveSlides.clear();
      }
      liveItemIndex.value = liveItem.value == null ? -1 : schedule.indexWhere((x) => x.id == liveItem.value!.id);
      liveSlide.value = liveSlides.isEmpty ? -1 : ((op['slide'] as num?)?.toInt() ?? 0).clamp(0, liveSlides.length - 1);
      final by = '${op['by'] ?? ''}';
      liveBy.value = by.isEmpty ? 'Main laptop' : by;
      liveTheme.value = live.theme.isEmpty ? null : SlideTheme.fromJson(live.theme);
      clearText.value = live.clearText;
      clearBackground.value = live.clearBackground;
      logo.value = live.logo;
      black.value = live.black;
      bgMedia.value = live.bgMedia;
      bgMediaType.value = live.bgMediaType;
      stageMessage.value = live.stageMessage;
      nameTag.value = live.nameTag;
      nameTitle.value = live.nameTitle;
      nameStyle.value = live.nameStyle;
      screenMessage.value = live.screenMessage;
      messageStyle.value = live.messageStyle;
      messageColor.value = live.messageColor;
      messageLabel.value = live.messageLabel;
      messageSpeed.value = live.messageSpeed;
      _messageId = live.messageId;
      videoPlaying.value = live.videoPlaying;
      videoAnchorMs.value = live.videoAnchorMs;
      videoPosMs.value = live.videoPosMs;
      _changed();
    } catch (_) {}
  }

  void _onClients(List<HubClient> list) {
    final before = clients.where((c) => c.role == 'remote' || c.role == 'operator').map((c) => c.id).toSet();
    pendingLive.removeWhere((r) => !list.any((c) => c.id == r.clientId));
    clients.assignAll(list);
    CollabSync.to.clientsChanged(list);
    for (final c in list) {
      if (c.role == 'output' && c.local) OutputService.to.markConnected(OutputKind.main);
      if (c.role == 'stage' && c.local) OutputService.to.markConnected(OutputKind.stage);
      if (c.role == 'ndi' && c.local) OutputService.to.markConnected(OutputKind.ndi);
      if (c.role == 'led' && c.local && c.ledId.isNotEmpty) OutputService.to.markLedConnected(c.ledId);
      if (c.role == 'remote' && c.canControl && !before.contains(c.id)) _say('${c.name} connected as a remote');
      if (c.role == 'operator' && c.canControl && !before.contains(c.id)) _say('${c.name} joined as an operator (${OperatorLanes.label(c.lane)})');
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

  /// A message at the bottom of the operator's screen (used by the LED wall too).
  void say(String m) => _say(m);

  /// Sends the current state to every window and phone (the LED wall calls this when it changes).
  void publish() => _changed();

  /// The schedule was changed from outside (an edited deck's new pictures): send it and keep it.
  void scheduleChanged() => _changed(save: true);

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

/// An item a joined operator asked to put live, waiting for the main operator.
class PendingLive {
  PendingLive({required this.clientId, required this.by, required this.lane, required this.item, required this.slide, required this.theme});

  final String clientId;
  final String by;
  final String lane;
  final ScheduleItem item;
  final int slide;
  final SlideTheme theme;
}
