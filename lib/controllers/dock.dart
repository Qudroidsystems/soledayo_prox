import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

/// One panel the operator can show, hide or move (Bible, Songs, Output, Queue…).
class DockPanelInfo {
  const DockPanelInfo(this.id, this.title, this.icon, {this.description = ''});

  final String id;
  final String title;
  final IconData icon;
  final String description;
}

/// One place on the console that holds panels as tabs. The console has two rows of slots.
class DockSlot {
  DockSlot({required this.id, required this.row, required this.flex, List<String>? panels, this.active = 0, this.collapsed = false})
      : panels = panels ?? <String>[];

  final String id;
  final int row; // 0 = top row, 1 = bottom row
  double flex; // share of the row's width
  final List<String> panels;
  int active; // index of the tab in front
  bool collapsed; // only the header shows

  Map<String, dynamic> toJson() => {'id': id, 'row': row, 'flex': flex, 'panels': panels, 'active': active, 'collapsed': collapsed};

  static DockSlot fromJson(Map<String, dynamic> j) => DockSlot(
        id: '${j['id']}',
        row: (j['row'] as num?)?.toInt() ?? 0,
        flex: (j['flex'] as num?)?.toDouble() ?? 1,
        panels: [for (final p in (j['panels'] as List? ?? const [])) '$p'],
        active: (j['active'] as num?)?.toInt() ?? 0,
        collapsed: j['collapsed'] == true,
      );
}

/// The dock: which panels are on the console, where they sit, and whether the layout is locked.
///
///  - The DOCKS menu in the top bar lists every panel with a tick; untick to hide, tick to bring it back.
///  - Each panel's ☰ menu hides it or moves it to another place; tabs in a header switch between panels.
///  - The lock stops panels being hidden, moved or resized by accident during the service.
/// The layout is kept on this laptop.
class DockController extends GetxController {
  static DockController get to => Get.isRegistered<DockController>() ? Get.find() : Get.put(DockController(), permanent: true);

  static const _key = 'dock_layout_v1';
  static final GetStorage _box = GetStorage();

  /// Every panel, in the order the DOCKS menu lists them.
  static const panels = <DockPanelInfo>[
    DockPanelInfo('transcript', 'Live transcript', Icons.subtitles_outlined, description: 'What the preacher says, as text'),
    DockPanelInfo('bible', 'Bible', Icons.menu_book_outlined, description: 'Scripture search, versions and Strong\'s'),
    DockPanelInfo('songs', 'Songs', Icons.music_note_outlined, description: 'The song library'),
    DockPanelInfo('presentations', 'Presentations', Icons.slideshow_outlined, description: 'PowerPoint, Keynote and PDF'),
    DockPanelInfo('output', 'Output', Icons.connected_tv_rounded, description: 'What is on the screens now, and the screen controls'),
    DockPanelInfo('controls', 'Screen controls', Icons.tune_rounded, description: 'Clear text, background, logo, black, themes, timer and messages'),
    DockPanelInfo('preview', 'Preview', Icons.preview_outlined, description: 'The next slide'),
    DockPanelInfo('slides', 'Slides', Icons.view_module_outlined, description: 'The slides of the selected item'),
    DockPanelInfo('announce', 'Announce', Icons.campaign_outlined, description: 'Ticker, banner and alert messages'),
    DockPanelInfo('detect', 'Live detection', Icons.hearing_outlined, description: 'Verses, songs and Greek or Hebrew words heard live'),
    DockPanelInfo('media', 'Media', Icons.perm_media_outlined, description: 'Pictures and videos'),
    DockPanelInfo('queue', 'Queue', Icons.queue_music_rounded, description: 'The service order and setlists'),
  ];

  static DockPanelInfo info(String id) => panels.firstWhere((p) => p.id == id, orElse: () => DockPanelInfo(id, id, Icons.crop_square));

  /// The first layout, like the reference: transcript · Bible/Songs · Output on top;
  /// Announce · Slides/Live · Media · Queue below.
  static List<DockSlot> defaultLayout() => [
        DockSlot(id: 'a', row: 0, flex: 22, panels: ['transcript']),
        DockSlot(id: 'b', row: 0, flex: 40, panels: ['bible', 'songs', 'presentations']),
        DockSlot(id: 'c', row: 0, flex: 38, panels: ['output', 'preview']),
        DockSlot(id: 'd', row: 1, flex: 19, panels: ['announce']),
        DockSlot(id: 'e', row: 1, flex: 26, panels: ['slides', 'detect']),
        DockSlot(id: 'h', row: 1, flex: 21, panels: ['controls']),
        DockSlot(id: 'f', row: 1, flex: 17, panels: ['media']),
        DockSlot(id: 'g', row: 1, flex: 17, panels: ['queue']),
      ];

  /// Where a panel goes back to when it is shown again.
  static String homeSlot(String panel) {
    for (final s in defaultLayout()) {
      if (s.panels.contains(panel)) return s.id;
    }
    return 'b';
  }

  final RxList<DockSlot> slots = <DockSlot>[].obs;
  final RxBool locked = false.obs;

  /// Share of the height the top row takes (0.25 – 0.8).
  final RxDouble topShare = 0.58.obs;

  /// Bumped on every change, for widgets that draw the layout.
  final RxInt version = 0.obs;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  void load() {
    final raw = _box.read<String>(_key);
    List<DockSlot>? read;
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        read = [for (final s in (j['slots'] as List)) DockSlot.fromJson(Map<String, dynamic>.from(s as Map))];
        locked.value = j['locked'] == true;
        topShare.value = ((j['top'] as num?)?.toDouble() ?? 0.58).clamp(0.25, 0.8);
      } catch (_) {
        read = null;
      }
    }
    final fixed = _repair(read ?? defaultLayout());
    // Once: the screen controls get their own place (they used to sit inside Output).
    if (_box.read<bool>('dock_controls_v1') != true) {
      _box.write('dock_controls_v1', true);
      if (!fixed.any((d) => d.panels.contains('controls'))) {
        final h = fixed.firstWhereOrNull((d) => d.id == 'h');
        if (h != null) {
          h.panels.add('controls');
          // Sit next to the slides, not at the far end.
          final at = fixed.indexWhere((d) => d.row == h.row && (d.panels.contains('slides') || d.panels.contains('detect')));
          if (at >= 0) {
            fixed.remove(h);
            fixed.insert(fixed.indexWhere((d) => d.row == h.row && (d.panels.contains('slides') || d.panels.contains('detect'))) + 1, h);
          }
          final row = fixed.where((d) => d.row == h.row && d.panels.isNotEmpty && d != h);
          if (row.isNotEmpty) h.flex = row.map((d) => d.flex).reduce((a, b) => a + b) / row.length;
        }
      }
    }
    slots.assignAll(fixed);
    version.value++;
  }

  /// Keeps a saved layout sane: known panels only, each panel once, every default place present.
  static List<DockSlot> _repair(List<DockSlot> s) {
    final known = {for (final p in panels) p.id};
    final seen = <String>{};
    final ids = {for (final d in s) d.id};
    final out = <DockSlot>[
      ...s,
      for (final d in defaultLayout())
        if (!ids.contains(d.id)) DockSlot(id: d.id, row: d.row, flex: d.flex),
    ];
    for (final d in out) {
      d.panels.removeWhere((p) => !known.contains(p) || !seen.add(p));
      if (d.flex <= 0) d.flex = 1;
      d.active = d.panels.isEmpty ? 0 : d.active.clamp(0, d.panels.length - 1);
    }
    return out;
  }

  void _save() {
    version.value++;
    slots.refresh();
    _box.write(_key, jsonEncode({'slots': [for (final s in slots) s.toJson()], 'locked': locked.value, 'top': topShare.value}));
  }

  DockSlot? slotOf(String panel) {
    for (final s in slots) {
      if (s.panels.contains(panel)) return s;
    }
    return null;
  }

  bool isShown(String panel) => slotOf(panel) != null;

  /// Ticks / unticks a panel in the DOCKS menu.
  void setShown(String panel, bool show) {
    if (locked.value) return;
    if (show == isShown(panel)) return;
    if (show) {
      final home = slots.firstWhereOrNull((s) => s.id == homeSlot(panel)) ?? slots.first;
      home.panels.add(panel);
      home.active = home.panels.length - 1;
      home.collapsed = false;
    } else {
      final s = slotOf(panel)!;
      final i = s.panels.indexOf(panel);
      s.panels.removeAt(i);
      if (s.active >= s.panels.length) s.active = s.panels.isEmpty ? 0 : s.panels.length - 1;
    }
    _save();
  }

  void toggle(String panel) => setShown(panel, !isShown(panel));

  /// Brings a panel to the front of its place (showing it first if it was hidden).
  void reveal(String panel) {
    if (!isShown(panel)) {
      if (locked.value) return;
      setShown(panel, true);
    }
    final s = slotOf(panel)!;
    s.active = s.panels.indexOf(panel);
    s.collapsed = false;
    _save();
  }

  void activate(String slotId, int index) {
    final s = slots.firstWhereOrNull((x) => x.id == slotId);
    if (s == null || index < 0 || index >= s.panels.length) return;
    s.active = index;
    s.collapsed = false;
    _save();
  }

  void toggleCollapsed(String slotId) {
    final s = slots.firstWhereOrNull((x) => x.id == slotId);
    if (s == null) return;
    s.collapsed = !s.collapsed;
    _save();
  }

  /// Moves a panel to another place (its ☰ menu › Move to).
  void move(String panel, String toSlot) {
    if (locked.value) return;
    final from = slotOf(panel);
    final to = slots.firstWhereOrNull((x) => x.id == toSlot);
    if (from == null || to == null || from == to) return;
    from.panels.remove(panel);
    if (from.active >= from.panels.length) from.active = from.panels.isEmpty ? 0 : from.panels.length - 1;
    to.panels.add(panel);
    to.active = to.panels.length - 1;
    to.collapsed = false;
    _save();
  }

  /// Drag of the line between two places in a row: [delta] is a share of the row width.
  void resize(String leftSlot, String rightSlot, double delta, double rowWidth) {
    if (locked.value || rowWidth <= 0) return;
    final a = slots.firstWhereOrNull((x) => x.id == leftSlot);
    final b = slots.firstWhereOrNull((x) => x.id == rightSlot);
    if (a == null || b == null) return;
    final row = slots.where((s) => s.row == a.row && s.panels.isNotEmpty);
    final total = row.fold<double>(0, (t, s) => t + s.flex);
    final d = delta / rowWidth * total;
    final min = total * 0.1;
    if (a.flex + d < min || b.flex - d < min) return;
    a.flex += d;
    b.flex -= d;
    version.value++;
  }

  void setTopShare(double v) {
    if (locked.value) return;
    topShare.value = v.clamp(0.25, 0.8);
    version.value++;
  }

  /// Saves after a drag ends (not on every pixel).
  void commit() => _save();

  void toggleLock() {
    locked.value = !locked.value;
    _save();
  }

  void reset() {
    slots.assignAll(defaultLayout());
    topShare.value = 0.58;
    _save();
  }

  /// Places other than [except], for the ☰ menu's "Move to".
  List<(String id, String label)> places({String? except}) {
    String name(DockSlot s) {
      final row = s.row == 0 ? 'Top' : 'Bottom';
      final inRow = slots.where((x) => x.row == s.row).toList();
      final pos = inRow.indexOf(s) + 1;
      final what = s.panels.isEmpty ? 'empty' : s.panels.map((p) => info(p).title).join(', ');
      return '$row $pos · $what';
    }

    return [
      for (final s in slots)
        if (s.id != except) (s.id, name(s)),
    ];
  }
}
