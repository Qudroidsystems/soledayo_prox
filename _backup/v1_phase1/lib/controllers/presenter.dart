import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:get/get.dart';

import '../core/config.dart';
import '../core/storage.dart';
import '../data/bible.dart';
import '../data/models.dart';
import '../services/hub_server.dart';
import '../services/library_db.dart';
import '../services/output_service.dart';

/// The heart of the operator's laptop: the library, the service schedule, and what is live.
///
/// Every change is sent at once to the output windows, the stage display and the phones (through the hub).
class Presenter extends GetxService {
  static Presenter get to => Get.find();

  // ---- library ----
  final RxList<Song> songs = <Song>[].obs;
  final Rxn<Bible> bible = Rxn<Bible>();
  final RxnString bibleError = RxnString();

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
  final RxInt background = 0.obs;
  final RxString font = 'Poppins'.obs;
  final RxBool showFooter = true.obs;
  final RxString stageMessage = ''.obs;

  /// Bumped on every change; widgets that draw the live / preview screens listen to it.
  final RxInt version = 0.obs;

  // ---- connections ----
  final RxList<HubClient> clients = <HubClient>[].obs;
  final RxString pin = ''.obs;
  final RxList<String> addresses = <String>[].obs;
  final RxnString notice = RxnString();
  HubServer? _hub;
  bool _publishQueued = false;
  Timer? _saveTimer;

  LibraryDb? _db;

  Future<Presenter> start() async {
    pin.value = Store.pin;
    background.value = Store.background;
    font.value = Store.font;
    showFooter.value = Store.showFooter;
    _restoreSchedule();

    try {
      _db = await LibraryDb.open();
      songs.assignAll(await _db!.songs());
    } catch (e) {
      _say('Could not open the song library: $e');
    }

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

    OutputService.to.beforeQuit = _saveNow;
    return this;
  }

  // =================================================================== library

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
    final db = _db;
    if (db == null) return null;
    final saved = await db.saveSong(song);
    songs.assignAll(await db.songs());
    // Keep the schedule titles and anything live in step with the edit.
    for (var i = 0; i < schedule.length; i++) {
      final it = schedule[i];
      if (it.kind == ScheduleKind.song && it.songId == saved.id) {
        schedule[i] = ScheduleItem(id: it.id, kind: it.kind, title: saved.title, subtitle: saved.credit, songId: saved.id);
      }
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
    if (song.id == null || _db == null) return;
    await _db!.deleteSong(song.id!);
    songs.removeWhere((s) => s.id == song.id);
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

  /// Shows a library song in the slide grid (not yet in the schedule).
  void showSong(Song s) {
    showing.value = ScheduleItem.song(s);
    showingIndex.value = -1;
    _changed();
  }

  /// Shows Bible verses in the slide grid.
  void showScripture(String reference, List<SlideData> slides) {
    showing.value = ScheduleItem.scripture(reference, slides);
    showingIndex.value = -1;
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
    final copy = ScheduleItem(
        id: ScheduleItem.newId(), kind: item.kind, title: item.title, subtitle: item.subtitle, songId: item.songId, slides: item.slides);
    schedule.add(copy);
    if (showingIndex.value == -1 && showing.value?.id == item.id) {
      showing.value = copy;
      showingIndex.value = schedule.length - 1;
    }
    _changed(save: true);
  }

  void removeFromSchedule(int i) {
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
    if (newIndex > oldIndex) newIndex--;
    if (oldIndex == newIndex) return;
    final item = schedule.removeAt(oldIndex);
    schedule.insert(newIndex, item);
    showingIndex.value = schedule.indexWhere((x) => x.id == showing.value?.id);
    liveItemIndex.value = schedule.indexWhere((x) => x.id == liveItem.value?.id);
    _changed(save: true);
  }

  void newSchedule() {
    schedule.clear();
    showing.value = null;
    showingIndex.value = -1;
    liveItemIndex.value = -1;
    serviceName.value = 'New service';
    _changed(save: true);
  }

  void renameService(String name) {
    if (name.trim().isEmpty) return;
    serviceName.value = name.trim();
    _changed(save: true);
  }

  Future<List<SavedSchedule>> savedSchedules() async => await _db?.schedules() ?? const [];

  Future<void> saveScheduleToLibrary() async {
    await _db?.saveSchedule(serviceName.value, schedule);
    _say('Schedule saved: ${serviceName.value}');
  }

  void openSchedule(SavedSchedule s) {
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
    final slides = slidesOf(item);
    if (slides.isEmpty) return;
    liveItem.value = item;
    liveItemIndex.value = scheduleIndex ?? schedule.indexWhere((x) => x.id == item.id);
    liveSlides.assignAll(slides);
    liveSlide.value = slide.clamp(0, slides.length - 1);
    clearText.value = false;
    logo.value = false;
    black.value = false;
    _changed();
  }

  /// Clicking a slide in the grid: that slide goes live.
  void goLiveShowing(int slide) {
    final item = showing.value;
    if (item != null) goLive(item, slide, scheduleIndex: showingIndex.value >= 0 ? showingIndex.value : null);
  }

  /// Next slide; at the end of an item, on to the next item in the schedule.
  void next() {
    if (liveItem.value == null || liveSlides.isEmpty) {
      if (showing.value != null) goLiveShowing(0);
      return;
    }
    if (clearText.value || logo.value || black.value) {
      // First press after a clear brings the text back.
      clearText.value = logo.value = black.value = false;
      _changed();
      return;
    }
    if (liveSlide.value < liveSlides.length - 1) {
      liveSlide.value++;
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
    if (liveItem.value == null) return;
    if (liveSlide.value > 0) {
      liveSlide.value--;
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
    if (i < 0 || i >= liveSlides.length) return;
    liveSlide.value = i;
    clearText.value = logo.value = black.value = false;
    _changed();
  }

  void goLiveScheduleItem(int i) {
    if (i < 0 || i >= schedule.length) return;
    goLive(schedule[i], 0, scheduleIndex: i);
    selectScheduleItem(i);
  }

  void toggleClearText() => _flip(clearText);
  void toggleClearBackground() => _flip(clearBackground);
  void toggleLogo() {
    logo.value = !logo.value;
    if (logo.value) black.value = false;
    _changed();
  }

  void toggleBlack() {
    black.value = !black.value;
    if (black.value) logo.value = false;
    _changed();
  }

  /// Takes everything off the screens (Esc).
  void clearAll() {
    clearText.value = true;
    _changed();
  }

  void _flip(RxBool b) {
    b.value = !b.value;
    _changed();
  }

  void setBackground(int i) {
    background.value = i;
    clearBackground.value = false;
    Store.setBackground(i);
    _changed();
  }

  void setFont(String f) {
    font.value = f;
    Store.setFont(f);
    _changed();
  }

  void setShowFooter(bool v) {
    showFooter.value = v;
    Store.setShowFooter(v);
    _changed();
  }

  void sendStageMessage(String m) {
    stageMessage.value = m.trim();
    _changed();
  }

  void newPin() {
    pin.value = (1000 + Random().nextInt(9000)).toString();
    Store.setPin(pin.value);
  }

  // =================================================================== what the screens get

  SlideData? get currentSlide =>
      liveSlide.value >= 0 && liveSlide.value < liveSlides.length ? liveSlides[liveSlide.value] : null;

  /// The slide after the live one (for the preview pane and the stage display).
  SlideData? get nextSlide {
    final n = liveSlide.value + 1;
    if (liveItem.value != null && n < liveSlides.length) return liveSlides[n];
    final i = liveItemIndex.value;
    if (i >= 0 && i + 1 < schedule.length) {
      final s = slidesOf(schedule[i + 1]);
      if (s.isNotEmpty) return s.first;
    }
    return null;
  }

  /// What the preview pane shows: something picked but not live yet, otherwise what comes next.
  SlideData? get previewSlide {
    final s = showing.value;
    if (s != null && s.id != liveItem.value?.id) {
      final slides = slidesOf(s);
      if (slides.isNotEmpty) return slides.first;
    }
    return nextSlide;
  }

  LiveState get liveState {
    final cur = currentSlide;
    final nxt = nextSlide;
    return LiveState(
      text: cur?.text ?? '',
      footer: cur?.footer ?? '',
      group: cur?.group ?? '',
      clearText: clearText.value,
      clearBackground: clearBackground.value,
      logo: logo.value,
      black: black.value,
      background: background.value,
      font: font.value,
      showFooter: showFooter.value,
      kind: liveItem.value?.kind == ScheduleKind.scripture ? 'scripture' : 'song',
      itemTitle: liveItem.value?.title ?? '',
      nextText: nxt?.text ?? '',
      nextGroup: nxt?.group ?? '',
      stageMessage: stageMessage.value,
    );
  }

  /// Short names for the phone's "jump to" buttons: V1, C, V2… or verse numbers.
  static List<String> slideCodes(List<SlideData> slides, {required bool scripture}) {
    final out = <String>[];
    String? prevGroup;
    var part = 1;
    for (final s in slides) {
      String code;
      if (scripture) {
        final i = s.group.lastIndexOf(':');
        code = i >= 0 ? s.group.substring(i + 1) : s.group;
      } else {
        code = SongSection.codeFor(s.group);
      }
      if (s.group == prevGroup) {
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
      case 'message':
        sendStageMessage(m['text']?.toString() ?? '');
    }
    final name = from.name.isEmpty ? 'A phone' : from.name;
    lastRemote.value = '$name · ${m['cmd']}';
  }

  /// "Bro. Tunde · next" — shown on the laptop when a phone does something.
  final RxnString lastRemote = RxnString();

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
    _hub?.stop();
    super.onClose();
  }
}
