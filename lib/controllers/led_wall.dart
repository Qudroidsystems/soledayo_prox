import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../core/storage.dart';
import '../data/bible.dart';
import '../data/led.dart';
import '../data/led_timing.dart';
import '../services/output_service.dart';
import 'account.dart';
import 'presenter.dart';

/// LED wall & display management on the operator's laptop: the layouts, the LED outputs, what each
/// output shows (preview and live), the cycling zones, and the emergency message.
///
/// Everything goes to the output windows with the presenter's normal updates (snapshot 'led').
class LedWall extends GetxService {
  static LedWall get to => Get.find();

  final RxList<LedLayout> layouts = <LedLayout>[].obs;
  final RxList<LedOutput> outputs = <LedOutput>[].obs;

  /// What the operator has lined up for each output (output id → layout id), before "Take".
  final RxMap<String, String> preview = <String, String>{}.obs;

  /// When each cycling zone started ('layoutId/zoneId' → ms since epoch).
  final RxMap<String, int> zoneStart = <String, int>{}.obs;
  final Rx<LedEmergency> emergency = const LedEmergency().obs;

  /// The output the control screen is working on, and the zone selected on it.
  final RxnString selectedOutput = RxnString();
  final RxnString selectedZone = RxnString();

  /// Bumped on every change (screens that draw layouts listen to it).
  final RxInt version = 0.obs;

  /// The last message used, for starting the emergency with ⌘E.
  LedEmergency _lastMessage = LedEmergency(
    headline: LedEmergency.presets.first.$2,
    line2: LedEmergency.presets.first.$3,
  );

  Timer? _saveTimer;
  Timer? _hold;

  Future<LedWall> start() async {
    _load();
    if (outputs.isNotEmpty) selectedOutput.value = outputs.first.id;
    HardwareKeyboard.instance.addHandler(_keys);
    return this;
  }

  @override
  void onClose() {
    HardwareKeyboard.instance.removeHandler(_keys);
    _hold?.cancel();
    _saveNow();
    super.onClose();
  }

  // =================================================================== storage

  void _load() {
    try {
      final raw = Store.ledData;
      if (raw != null) {
        final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        layouts.assignAll(((j['layouts'] as List?) ?? const []).map((e) => LedLayout.fromJson(Map<String, dynamic>.from(e as Map))));
        outputs.assignAll(((j['outputs'] as List?) ?? const []).map((e) => LedOutput.fromJson(Map<String, dynamic>.from(e as Map))));
        final last = j['lastMessage'];
        if (last is Map) _lastMessage = LedEmergency.fromJson(Map<String, dynamic>.from(last)).copyWith(on: false);
      }
    } catch (_) {}
    if (layouts.isEmpty) {
      for (final (name, t) in LedTemplates.all) {
        layouts.add(LedTemplates.build(name, 1920, 1080, t));
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final l in layouts) {
      for (final z in l.zones) {
        zoneStart[LedTiming.key(l.id, z.id)] = now;
      }
    }
  }

  void _changed({bool save = true}) {
    version.value++;
    if (Get.isRegistered<Presenter>()) Presenter.to.publish();
    if (save) {
      _saveTimer?.cancel();
      _saveTimer = Timer(const Duration(milliseconds: 500), _saveNow);
    }
  }

  void _saveNow() {
    _saveTimer?.cancel();
    Store.setLedData(jsonEncode({
      'layouts': layouts.map((l) => l.toJson()).toList(),
      'outputs': outputs.map((o) => o.toJson()).toList(),
      'lastMessage': _lastMessage.toJson(),
    }));
  }

  // =================================================================== permissions

  bool _may(String permission, String what) {
    if (!Get.isRegistered<Account>() || Account.to.can(permission)) return true;
    _say('Your role does not allow $what.');
    return false;
  }

  void _say(String m) {
    if (Get.isRegistered<Presenter>()) Presenter.to.say(m);
  }

  bool get canControl => !Get.isRegistered<Account>() || Account.to.can('led.control');

  bool get canManageOutputs => !Get.isRegistered<Account>() || Account.to.can('outputs.manage');

  // =================================================================== look-ups

  LedLayout? layout(String? id) {
    for (final l in layouts) {
      if (l.id == id) return l;
    }
    return null;
  }

  LedOutput? output(String? id) {
    for (final o in outputs) {
      if (o.id == id) return o;
    }
    return null;
  }

  LedOutput? get currentOutput => output(selectedOutput.value) ?? (outputs.isEmpty ? null : outputs.first);

  /// What [o] shows live, and what is lined up for it.
  LedLayout? liveOf(LedOutput? o) => o == null ? null : layout(o.layoutId);

  LedLayout? previewOf(LedOutput? o) => o == null ? null : layout(preview[o.id] ?? o.layoutId);

  /// Which item of a cycling zone shows now.
  int itemIndex(LedLayout l, LedZone z) => LedTiming.index(
        startMs: zoneStart[LedTiming.key(l.id, z.id)] ?? 0,
        nowMs: DateTime.now().millisecondsSinceEpoch,
        seconds: z.seconds,
        count: z.items.length,
      );

  // =================================================================== outputs (definitions)

  LedOutput? addOutput() {
    if (!_may('outputs.manage', 'adding outputs')) return null;
    final n = outputs.length + 1;
    final o = LedOutput(id: LedIds.next('o'), name: n == 1 ? 'LED wall' : 'LED output $n', layoutId: layouts.isEmpty ? '' : layouts.first.id);
    outputs.add(o);
    selectedOutput.value = o.id;
    _changed();
    return o;
  }

  /// Adds one output per cable for a wall wider (or taller) than one cable can carry.
  List<LedOutput> addSplitOutputs({required String name, required String layoutId, required int cols, required int rows, required int width, required int height}) {
    if (!_may('outputs.manage', 'adding outputs')) return const [];
    final list = LedOutput.split(name: name, layoutId: layoutId, cols: cols, rows: rows, width: width, height: height);
    outputs.addAll(list);
    if (list.isNotEmpty) selectedOutput.value = list.first.id;
    _changed();
    return list;
  }

  void saveOutput(LedOutput o) {
    if (!_may('outputs.manage', 'changing outputs')) return;
    final i = outputs.indexWhere((x) => x.id == o.id);
    if (i < 0) {
      outputs.add(o);
    } else {
      outputs[i] = o;
    }
    _changed();
  }

  void deleteOutput(String id) {
    if (!_may('outputs.manage', 'removing outputs')) return;
    OutputService.to.closeLed(id);
    outputs.removeWhere((o) => o.id == id);
    preview.remove(id);
    if (selectedOutput.value == id) selectedOutput.value = outputs.isEmpty ? null : outputs.first.id;
    _changed();
  }

  Future<void> openOutput(LedOutput o) async {
    if (!_may('outputs.manage', 'opening outputs')) return;
    await OutputService.to.openLed(o.id, label: o.name, screenId: o.screenId);
  }

  void closeOutput(LedOutput o) {
    if (!_may('outputs.manage', 'closing outputs')) return;
    OutputService.to.closeLed(o.id);
  }

  // =================================================================== preview and live

  void cue(String outputId, String layoutId) {
    preview[outputId] = layoutId;
    version.value++;
  }

  /// Puts what is lined up live on [o] (all its zones at once, with a fade on the output).
  void take(LedOutput o) {
    if (!_may('led.control', 'changing the LED wall')) return;
    final next = preview[o.id];
    if (next == null || next == o.layoutId) return;
    o.layoutId = next;
    outputs.refresh();
    _restartZones(layout(next));
    selectedZone.value = null;
    _changed();
  }

  /// Takes [layoutId] live on [o] straight away.
  void goLive(LedOutput o, String layoutId) {
    preview[o.id] = layoutId;
    take(o);
  }

  void _restartZones(LedLayout? l) {
    if (l == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final z in l.zones) {
      zoneStart[LedTiming.key(l.id, z.id)] = now;
    }
  }

  // =================================================================== zones while live

  /// Next / previous playlist item or announcement in one zone (the others carry on).
  void step(LedLayout l, LedZone z, int by) {
    if (!_may('led.control', 'changing the LED wall')) return;
    if (z.items.isEmpty) return;
    final n = z.items.length;
    jump(l, z, ((itemIndex(l, z) + by) % n + n) % n);
  }

  void jump(LedLayout l, LedZone z, int i) {
    if (!_may('led.control', 'changing the LED wall')) return;
    zoneStart[LedTiming.key(l.id, z.id)] = LedTiming.startFor(i: i, nowMs: DateTime.now().millisecondsSinceEpoch, seconds: z.seconds);
    _changed(save: false);
  }

  /// Adds an announcement to every announcements zone of every layout; returns how many zones got it.
  int addAnnouncement(String title, String body, {String media = '', String mediaType = ''}) {
    if (!_may('led.control', 'changing the LED wall')) return 0;
    var n = 0;
    for (final l in layouts) {
      for (final z in l.zones) {
        if (z.kind != ZoneKind.announcements) continue;
        z.items.removeWhere((it) => it.title == title);
        z.items.add(ZoneItem(title: title, body: body, media: media, mediaType: mediaType));
        n++;
      }
    }
    if (n > 0) {
      layouts.refresh();
      _changed();
    }
    return n;
  }

  /// Changes one zone of a layout (live outputs show the change at once).
  void updateZone(LedLayout l, LedZone z) {
    if (!_may('led.control', 'changing the LED wall')) return;
    final i = l.zones.indexWhere((x) => x.id == z.id);
    if (i < 0) return;
    l.zones[i] = z;
    layouts.refresh();
    _changed();
  }

  void toggleHidden(LedLayout l, LedZone z) => updateZone(l, z.copy()..hidden = !z.hidden);

  /// Finds [reference] in the Bible on the screens: (label with version, words), or null (and says why).
  (String, String)? lookUp(String reference) {
    final ref = BibleRef.parse(reference);
    final bible = Presenter.to.bible.value;
    if (ref == null || bible == null) {
      _say(ref == null ? 'Could not read "$reference" as a Bible reference.' : 'The Bible is still loading.');
      return null;
    }
    final verses = bible.verses(ref);
    if (verses.isEmpty) {
      _say('${ref.label} was not found.');
      return null;
    }
    final text = verses.length == 1 ? verses.first.$2 : verses.map((v) => '${v.$1} ${v.$2}').join(' ');
    return ('${ref.label} · ${bible.translation}', text);
  }

  /// Looks up [reference] and puts it in a Bible-verse zone that may be live.
  bool setScripture(LedLayout l, LedZone z, String reference) {
    final found = lookUp(reference);
    if (found == null) return false;
    updateZone(
      l,
      z.copy()
        ..reference = found.$1
        ..passage = found.$2,
    );
    return true;
  }

  // =================================================================== layouts (designer)

  void saveLayout(LedLayout layout) {
    if (!_may('led.control', 'designing layouts')) return;
    final i = layouts.indexWhere((l) => l.id == layout.id);
    if (i < 0) {
      layouts.add(layout);
    } else {
      layouts[i] = layout;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final z in layout.zones) {
      zoneStart.putIfAbsent(LedTiming.key(layout.id, z.id), () => now);
    }
    _changed();
  }

  LedLayout duplicateLayout(LedLayout l) {
    final copy = l.copy()
      ..id = LedIds.next('l')
      ..name = '${l.name} (copy)';
    for (final z in copy.zones) {
      z.id = LedIds.next('z');
    }
    saveLayout(copy);
    return copy;
  }

  /// Deletes a layout unless an output is showing it.
  bool deleteLayout(LedLayout l) {
    if (!_may('led.control', 'designing layouts')) return false;
    final using = outputs.where((o) => o.layoutId == l.id).map((o) => o.name).toList();
    if (using.isNotEmpty) {
      _say('“${l.name}” is live on ${using.join(', ')}. Put another layout live there first.');
      return false;
    }
    layouts.removeWhere((x) => x.id == l.id);
    preview.removeWhere((_, v) => v == l.id);
    _changed();
    return true;
  }

  // =================================================================== emergency

  LedEmergency get lastMessage => _lastMessage;

  void startEmergency(LedEmergency e) {
    if (!_may('led.control', 'the emergency message')) return;
    final by = Get.isRegistered<Account>() && Account.to.name.value.isNotEmpty ? Account.to.name.value : 'the operator';
    emergency.value = e.copyWith(on: true, by: by, since: emergency.value.on ? emergency.value.since : DateTime.now().millisecondsSinceEpoch);
    _lastMessage = e.copyWith(on: false);
    _changed();
  }

  void endEmergency() {
    if (!emergency.value.on) return;
    if (!_may('led.control', 'the emergency message')) return;
    emergency.value = emergency.value.copyWith(on: false);
    _changed();
  }

  void toggleEmergency() => emergency.value.on ? endEmergency() : startEmergency(_lastMessage);

  /// Hold ⌘E (Ctrl+E on Windows) for one second to start or end the emergency message.
  bool _keys(KeyEvent e) {
    if (e.logicalKey != LogicalKeyboardKey.keyE) return false;
    final mod = HardwareKeyboard.instance.isMetaPressed || HardwareKeyboard.instance.isControlPressed;
    if (e is KeyDownEvent && mod) {
      _hold?.cancel();
      _hold = Timer(const Duration(seconds: 1), toggleEmergency);
      return true;
    }
    if (e is KeyRepeatEvent && mod) return true;
    if (e is KeyUpEvent) {
      final wasHolding = _hold?.isActive ?? false;
      _hold?.cancel();
      _hold = null;
      return wasHolding;
    }
    return false;
  }

  // =================================================================== to the output windows

  Map<String, dynamic> snapshot() {
    final live = <String, LedLayout>{};
    final themeIds = <int>{};
    for (final o in outputs) {
      final l = layout(o.layoutId);
      if (l == null) continue;
      live[l.id] = l;
      for (final z in l.zones) {
        if (z.themeId != null) themeIds.add(z.themeId!);
      }
    }
    final themes = <int, Map<String, dynamic>>{};
    if (Get.isRegistered<Presenter>()) {
      for (final t in Presenter.to.themes) {
        if (t.id != null && themeIds.contains(t.id)) themes[t.id!] = t.toJson();
      }
    }
    return LedSnapshot(layouts: live, outputs: outputs.toList(), zoneStart: Map<String, int>.from(zoneStart), emergency: emergency.value, themes: themes).toJson();
  }
}
