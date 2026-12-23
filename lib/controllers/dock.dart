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

/// Where a dragged panel lands on a place: in the middle it joins the place as a tab;
/// on an edge the place splits and the panel gets a new place on that side.
enum DockZone { center, left, right, top, bottom }

/// A part of the console layout: either a place that holds panels as tabs ([DockSlot]),
/// or a split that lays its parts side by side or one above the other ([DockSplit]).
/// Splits can hold splits, so the console can take any shape.
sealed class DockNode {
  DockNode({required this.id, this.flex = 1});

  final String id;

  /// Share of the parent split's length.
  double flex;

  Map<String, dynamic> toJson();

  static DockNode fromJson(Map<String, dynamic> j) => j['type'] == 'split' ? DockSplit.fromJson(j) : DockSlot.fromJson(j);
}

/// One place on the console that holds panels as tabs.
class DockSlot extends DockNode {
  DockSlot({required super.id, super.flex, List<String>? panels, this.active = 0, this.collapsed = false}) : panels = panels ?? <String>[];

  final List<String> panels;
  int active; // index of the tab in front
  bool collapsed; // only the header shows

  String get activePanel => panels[active.clamp(0, panels.length - 1)];

  @override
  Map<String, dynamic> toJson() => {'type': 'slot', 'id': id, 'flex': flex, 'panels': panels, 'active': active, 'collapsed': collapsed};

  static DockSlot fromJson(Map<String, dynamic> j) => DockSlot(
        id: '${j['id']}',
        flex: (j['flex'] as num?)?.toDouble() ?? 1,
        panels: [for (final p in (j['panels'] as List? ?? const [])) '$p'],
        active: (j['active'] as num?)?.toInt() ?? 0,
        collapsed: j['collapsed'] == true,
      );
}

/// Parts laid side by side ([Axis.horizontal]) or one above the other ([Axis.vertical]).
class DockSplit extends DockNode {
  DockSplit({required super.id, super.flex, required this.axis, List<DockNode>? children}) : children = children ?? <DockNode>[];

  Axis axis;
  final List<DockNode> children;

  @override
  Map<String, dynamic> toJson() => {
        'type': 'split',
        'id': id,
        'flex': flex,
        'axis': axis == Axis.horizontal ? 'h' : 'v',
        'children': [for (final c in children) c.toJson()],
      };

  static DockSplit fromJson(Map<String, dynamic> j) => DockSplit(
        id: '${j['id']}',
        flex: (j['flex'] as num?)?.toDouble() ?? 1,
        axis: j['axis'] == 'v' ? Axis.vertical : Axis.horizontal,
        children: [for (final c in (j['children'] as List? ?? const [])) DockNode.fromJson(Map<String, dynamic>.from(c as Map))],
      );
}

/// The dock: which panels are on the console, where they sit, and whether the layout is locked.
///
///  - Drag a panel's tab onto another place to add it there as a tab, or onto a place's edge
///    to split that place and give the panel its own place on that side. Drop it on the rim of the
///    console for a full-height column or a full-width row.
///  - Drag a tab along a header to change the order of the tabs.
///  - Drag the lines between places to resize them.
///  - Double-click a header (or its ⤢ button) to fill the console with that place; again to go back.
///  - The DOCKS menu in the top bar lists every panel with a tick; untick to hide, tick to bring it back.
///  - The lock stops panels being hidden, moved or resized by accident during the service.
/// The layout is kept on this laptop.
class DockController extends GetxController {
  static DockController get to => Get.isRegistered<DockController>() ? Get.find() : Get.put(DockController(), permanent: true);

  static const _key = 'dock_layout_v2';
  static const _oldKey = 'dock_layout_v1';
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
    DockPanelInfo('cues', 'Cues', Icons.bolt_rounded, description: 'One-click cues that do several things at once'),
    DockPanelInfo('points', 'Sermon points', Icons.format_list_numbered_rounded, description: 'Points heard in the sermon, ready to show'),
    DockPanelInfo('music', 'Walk-in music', Icons.library_music_outlined, description: 'Music before and after the service, with fades'),
  ];

  static DockPanelInfo info(String id) => panels.firstWhere((p) => p.id == id, orElse: () => DockPanelInfo(id, id, Icons.crop_square));

  /// Panels that start out together; a panel shown again goes back beside its group.
  static const _groups = <List<String>>[
    ['transcript', 'points'],
    ['bible', 'songs', 'presentations'],
    ['output', 'preview'],
    ['announce'],
    ['slides', 'detect'],
    ['controls', 'cues'],
    ['media'],
    ['queue'],
  ];

  /// The first layout: transcript · Bible/Songs · Output on top;
  /// Announce · Slides/Live · Screen controls · Media · Queue below.
  static DockNode defaultLayout() => DockSplit(id: 'root', axis: Axis.vertical, children: [
        DockSplit(id: 'top', flex: 58, axis: Axis.horizontal, children: [
          DockSlot(id: 'a', flex: 22, panels: ['transcript', 'points']),
          DockSlot(id: 'b', flex: 40, panels: ['bible', 'songs', 'presentations']),
          DockSlot(id: 'c', flex: 38, panels: ['output', 'preview']),
        ]),
        DockSplit(id: 'bottom', flex: 42, axis: Axis.horizontal, children: [
          DockSlot(id: 'd', flex: 19, panels: ['announce']),
          DockSlot(id: 'e', flex: 26, panels: ['slides', 'detect']),
          DockSlot(id: 'h', flex: 21, panels: ['controls', 'cues']),
          DockSlot(id: 'f', flex: 17, panels: ['media']),
          DockSlot(id: 'g', flex: 17, panels: ['queue']),
        ]),
      ]);

  static int _seq = 0;
  static String _newId(String prefix) => '$prefix${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_seq++}';

  /// The whole layout.
  final Rx<DockNode> root = Rx<DockNode>(DockSlot(id: 'empty'));
  final RxBool locked = false.obs;

  /// The place filling the whole console for now (double-click on a header), or null.
  final RxnString maximized = RxnString();

  /// The panel being dragged right now; the drop zones on the rim of the console show while it is set.
  final RxnString dragging = RxnString();

  /// Bumped on every change, for widgets that draw the layout.
  final RxInt version = 0.obs;

  static const _wsBase = 'dock_workspaces_v1';

  /// Whose workspaces these are: each person signed in on this laptop (team login or church account)
  /// has their own; '' when nobody is signed in.
  String _person = '';
  String get _wsKey => _person.isEmpty ? _wsBase : '${_wsBase}_$_person';

  /// Someone else signed in: their workspaces, and the layout they used last.
  void personChanged(String person) {
    if (person == _person) return;
    _person = person;
    workspaceNames.clear();
    _workspaces.clear();
    workspace.value = '';
    _loadWorkspaces();
    final last = workspace.value;
    if (last.isNotEmpty && !locked.value) applyWorkspace(last);
    version.value++;
  }

  /// Saved layouts by name ("Sunday Service", "Rehearsal"), in the order they were made.
  final RxList<String> workspaceNames = <String>[].obs;
  final Map<String, Map<String, dynamic>> _workspaces = {};

  /// The workspace last switched to or saved ('' = none).
  final RxString workspace = ''.obs;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  // ------------------------------------------------------------------ reading and saving

  void load() {
    DockNode? read;
    final raw = _box.read<String>(_key);
    if (raw != null) {
      try {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        read = DockNode.fromJson(Map<String, dynamic>.from(j['root'] as Map));
        locked.value = j['locked'] == true;
      } catch (_) {
        read = null;
      }
    }
    read ??= _fromV1();
    root.value = _tidy(read ?? defaultLayout());
    _loadWorkspaces();
    // Once: the Sermon points panel joins the live transcript as a tab.
    if (_box.read<bool>('dock_points_v1') != true) {
      _box.write('dock_points_v1', true);
      if (!isShown('points')) {
        _place('points');
        root.value = _tidy(root.value);
      }
    }
    // Once: the new Cues panel joins the screen controls as a tab.
    if (_box.read<bool>('dock_cues_v1') != true) {
      _box.write('dock_cues_v1', true);
      if (!isShown('cues')) {
        _place('cues');
        root.value = _tidy(root.value);
      }
    }
    // Once: the Walk-in music panel joins the cues as a tab.
    if (_box.read<bool>('dock_music_v1') != true) {
      _box.write('dock_music_v1', true);
      if (!isShown('music')) {
        _place('music');
        root.value = _tidy(root.value);
      }
    }
    // Once: the screen controls get their own place (they used to sit inside Output).
    if (_box.read<bool>('dock_controls_v1') != true) {
      _box.write('dock_controls_v1', true);
      if (!isShown('controls')) {
        _place('controls');
        root.value = _tidy(root.value);
      }
    }
    version.value++;
  }

  /// The old layout (two fixed rows of places) turned into the new one, so nobody loses their console.
  DockNode? _fromV1() {
    final raw = _box.read<String>(_oldKey);
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final top = <DockNode>[], bottom = <DockNode>[];
      for (final s in (j['slots'] as List)) {
        final m = Map<String, dynamic>.from(s as Map);
        final slot = DockSlot(
          id: '${m['id']}',
          flex: (m['flex'] as num?)?.toDouble() ?? 1,
          panels: [for (final p in (m['panels'] as List? ?? const [])) '$p'],
          active: (m['active'] as num?)?.toInt() ?? 0,
          collapsed: m['collapsed'] == true,
        );
        ((m['row'] as num?)?.toInt() == 1 ? bottom : top).add(slot);
      }
      final double share = ((j['top'] as num?)?.toDouble() ?? 0.58).clamp(0.25, 0.8).toDouble();
      locked.value = j['locked'] == true;
      return DockSplit(id: 'root', axis: Axis.vertical, children: [
        DockSplit(id: 'top', flex: share * 100, axis: Axis.horizontal, children: top),
        DockSplit(id: 'bottom', flex: (1 - share) * 100, axis: Axis.horizontal, children: bottom),
      ]);
    } catch (_) {
      return null;
    }
  }

  /// Keeps a layout sane: known panels only, each panel once, no empty places,
  /// no split with a single part, and no split inside a split going the same way.
  static DockNode _tidy(DockNode node) {
    final known = {for (final p in panels) p.id};
    final seen = <String>{};

    DockNode? clean(DockNode n) {
      if (n.flex.isNaN || n.flex <= 0) n.flex = 1;
      if (n is DockSlot) {
        n.panels.removeWhere((p) => !known.contains(p) || !seen.add(p));
        if (n.panels.isEmpty) return null;
        n.active = n.active.clamp(0, n.panels.length - 1);
        return n;
      }
      final s = n as DockSplit;
      final kids = <DockNode>[];
      for (final c in s.children) {
        final k = clean(c);
        if (k == null) continue;
        if (k is DockSplit && k.axis == s.axis) {
          // Same direction as this split: its parts join this split, keeping their sizes.
          final sum = k.children.fold<double>(0, (t, x) => t + x.flex);
          for (final g in k.children) {
            g.flex = sum <= 0 ? 1 : g.flex / sum * k.flex;
            kids.add(g);
          }
        } else {
          kids.add(k);
        }
      }
      if (kids.isEmpty) return null;
      if (kids.length == 1) {
        kids.first.flex = s.flex;
        return kids.first;
      }
      s.children
        ..clear()
        ..addAll(kids);
      return s;
    }

    return clean(node) ?? DockSlot(id: 'empty');
  }

  void _save() {
    root.value = _tidy(root.value);
    if (maximized.value != null && !slots.any((s) => s.id == maximized.value)) maximized.value = null;
    version.value++;
    root.refresh();
    _box.write(_key, jsonEncode({'root': root.value.toJson(), 'locked': locked.value}));
  }

  /// Saves after a drag ends (not on every pixel).
  void commit() => _save();

  // ------------------------------------------------------------------ finding things

  /// Every place, from top-left to bottom-right.
  List<DockSlot> get slots {
    final out = <DockSlot>[];
    void walk(DockNode n) {
      if (n is DockSlot) {
        out.add(n);
      } else if (n is DockSplit) {
        for (final c in n.children) {
          walk(c);
        }
      }
    }

    walk(root.value);
    return out;
  }

  DockNode? _find(String id) {
    DockNode? found;
    void walk(DockNode n) {
      if (found != null) return;
      if (n.id == id) {
        found = n;
      } else if (n is DockSplit) {
        for (final c in n.children) {
          walk(c);
        }
      }
    }

    walk(root.value);
    return found;
  }

  DockSplit? _parentOf(DockNode target) {
    DockSplit? found;
    void walk(DockNode n) {
      if (found != null || n is! DockSplit) return;
      for (final c in n.children) {
        if (identical(c, target)) {
          found = n;
          return;
        }
        walk(c);
      }
    }

    walk(root.value);
    return found;
  }

  DockSlot? slotOf(String panel) {
    for (final s in slots) {
      if (s.panels.contains(panel)) return s;
    }
    return null;
  }

  bool isShown(String panel) => slotOf(panel) != null;

  // ------------------------------------------------------------------ showing and hiding

  /// Ticks / unticks a panel in the DOCKS menu.
  void setShown(String panel, bool show) {
    if (locked.value) return;
    if (show == isShown(panel)) return;
    if (show) {
      _place(panel);
    } else {
      final s = slotOf(panel)!;
      _takeOut(s, panel);
    }
    _save();
  }

  void toggle(String panel) => setShown(panel, !isShown(panel));

  /// Puts a hidden panel back: beside the panels it started with, or in a new place at the right.
  void _place(String panel) {
    final group = _groups.firstWhere((g) => g.contains(panel), orElse: () => [panel]);
    final all = slots.where((s) => s.panels.isNotEmpty).toList();
    if (all.isEmpty) {
      root.value = DockSlot(id: _newId('s'), panels: [panel]);
      return;
    }
    final home = all.firstWhereOrNull((s) => s.panels.any(group.contains));
    if (home != null) {
      home.panels.add(panel);
      home.active = home.panels.length - 1;
      home.collapsed = false;
      return;
    }
    _insertBeside(all.last, DockSlot(id: _newId('s'), panels: [panel]), DockZone.right);
  }

  void _takeOut(DockSlot s, String panel) {
    final i = s.panels.indexOf(panel);
    if (i < 0) return;
    s.panels.removeAt(i);
    if (i < s.active) s.active--;
    if (s.active >= s.panels.length) s.active = s.panels.isEmpty ? 0 : s.panels.length - 1;
  }

  /// Brings a panel to the front of its place (showing it first if it was hidden).
  void reveal(String panel) {
    if (!isShown(panel)) {
      if (locked.value) return;
      setShown(panel, true);
    }
    final s = slotOf(panel)!;
    s.active = s.panels.indexOf(panel);
    s.collapsed = false;
    if (maximized.value != null && maximized.value != s.id) maximized.value = null;
    _save();
  }

  void activate(String slotId, int index) {
    final s = _find(slotId);
    if (s is! DockSlot || index < 0 || index >= s.panels.length) return;
    s.active = index;
    s.collapsed = false;
    _save();
  }

  void toggleCollapsed(String slotId) {
    final s = _find(slotId);
    if (s is! DockSlot) return;
    s.collapsed = !s.collapsed;
    _save();
  }

  /// Fills the console with one place for now, or goes back to the whole layout.
  void toggleMaximized(String slotId) {
    maximized.value = maximized.value == slotId ? null : slotId;
    final s = _find(slotId);
    if (s is DockSlot) s.collapsed = false;
    version.value++;
  }

  // ------------------------------------------------------------------ moving

  /// Drops a dragged panel on a place. In the middle (or on the header) it joins the place as a tab,
  /// at [index] when it was dropped on a tab; on an edge the place splits and the panel gets a
  /// new place on that side.
  void drop(String panel, String toSlot, DockZone zone, {int? index}) {
    dragging.value = null;
    if (locked.value) return;
    final from = slotOf(panel);
    final to = _find(toSlot);
    if (from == null || to is! DockSlot) return;
    if (zone == DockZone.center) {
      if (identical(from, to) && index == null) {
        to.active = to.panels.indexOf(panel);
        _save();
        return;
      }
      final old = from.panels.indexOf(panel);
      _takeOut(from, panel);
      var at = index ?? to.panels.length;
      if (identical(from, to) && old < at) at--;
      at = at.clamp(0, to.panels.length);
      to.panels.insert(at, panel);
      to.active = at;
      to.collapsed = false;
    } else {
      if (identical(from, to) && to.panels.length == 1) return; // it is alone there already
      _takeOut(from, panel);
      _insertBeside(to, DockSlot(id: _newId('s'), panels: [panel]), zone);
    }
    _save();
  }

  /// Drops a dragged panel on the rim of the console: a full-height column or a full-width row.
  void dropAtEdge(String panel, DockZone zone) {
    dragging.value = null;
    if (locked.value || zone == DockZone.center) return;
    final from = slotOf(panel);
    if (from == null) return;
    if (identical(from, root.value) && from.panels.length == 1) return;
    _takeOut(from, panel);
    _insertBeside(root.value, DockSlot(id: _newId('s'), panels: [panel]), zone, share: 0.25);
    maximized.value = null;
    _save();
  }

  /// The ☰ menu's "Move to": the panel joins that place as a tab.
  void move(String panel, String toSlot) => drop(panel, toSlot, DockZone.center);

  /// Puts [fresh] beside [target] on the [zone] side. [share] is how much of the target's room it takes.
  void _insertBeside(DockNode target, DockNode fresh, DockZone zone, {double share = 0.5}) {
    final axis = (zone == DockZone.left || zone == DockZone.right) ? Axis.horizontal : Axis.vertical;
    final after = zone == DockZone.right || zone == DockZone.bottom;
    final parent = _parentOf(target);
    if (parent != null && parent.axis == axis) {
      // The parent already goes this way: the new place sits next to the target in it.
      final room = target.flex;
      fresh.flex = room * share;
      target.flex = room - fresh.flex;
      final i = parent.children.indexOf(target);
      parent.children.insert(after ? i + 1 : i, fresh);
      return;
    }
    // Otherwise the target is wrapped in a new split going the other way.
    final split = DockSplit(id: _newId('x'), flex: target.flex, axis: axis);
    target.flex = (1 - share) * 100;
    fresh.flex = share * 100;
    split.children.addAll(after ? [target, fresh] : [fresh, target]);
    if (parent == null) {
      root.value = split;
    } else {
      parent.children[parent.children.indexOf(target)] = split;
    }
  }

  /// Drag of the line before part [index] of a split: [delta] is in pixels, [extent] the split's length.
  void resize(String splitId, int index, double delta, double extent) {
    if (locked.value || extent <= 0) return;
    final s = _find(splitId);
    if (s is! DockSplit || index <= 0 || index >= s.children.length) return;
    final a = s.children[index - 1], b = s.children[index];
    final total = s.children.fold<double>(0, (t, c) => t + c.flex);
    final d = delta / extent * total;
    final min = total * 0.06;
    if (a.flex + d < min || b.flex - d < min) return;
    a.flex += d;
    b.flex -= d;
    version.value++;
  }

  void toggleLock() {
    locked.value = !locked.value;
    _save();
  }

  void reset() {
    root.value = defaultLayout();
    maximized.value = null;
    workspace.value = '';
    _save();
  }

  // ------------------------------------------------------------------ workspaces

  void _loadWorkspaces() {
    try {
      final raw = _box.read<String>(_wsKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _workspaces.clear();
      final names = <String>[];
      for (final w in (j['list'] as List? ?? const [])) {
        final m = Map<String, dynamic>.from(w as Map);
        final name = '${m['name'] ?? ''}'.trim();
        if (name.isEmpty || m['root'] is! Map) continue;
        _workspaces[name] = Map<String, dynamic>.from(m['root'] as Map);
        names.add(name);
      }
      workspaceNames.assignAll(names);
      workspace.value = '${j['current'] ?? ''}';
      if (!_workspaces.containsKey(workspace.value)) workspace.value = '';
    } catch (_) {}
  }

  void _saveWorkspaces() {
    _box.write(_wsKey, jsonEncode({
      'current': workspace.value,
      'list': [for (final n in workspaceNames) {'name': n, 'root': _workspaces[n]}],
    }));
    version.value++;
  }

  /// Keeps the console as it is now under [name] (replacing a workspace of that name).
  void saveWorkspace(String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    _workspaces[n] = jsonDecode(jsonEncode(root.value.toJson())) as Map<String, dynamic>;
    if (!workspaceNames.contains(n)) workspaceNames.add(n);
    workspace.value = n;
    _saveWorkspaces();
  }

  /// Switches the console to a saved workspace. Not while the layout is locked.
  bool applyWorkspace(String name) {
    final j = _workspaces[name];
    if (j == null) return false;
    if (locked.value) return false;
    try {
      root.value = _tidy(DockNode.fromJson(jsonDecode(jsonEncode(j)) as Map<String, dynamic>));
    } catch (_) {
      return false;
    }
    maximized.value = null;
    workspace.value = name;
    _save();
    _saveWorkspaces();
    return true;
  }

  /// The [i]th workspace (⌘⌥1…9 / Ctrl+Alt+1…9).
  bool applyWorkspaceAt(int i) => i >= 0 && i < workspaceNames.length && applyWorkspace(workspaceNames[i]);

  void deleteWorkspace(String name) {
    _workspaces.remove(name);
    workspaceNames.remove(name);
    if (workspace.value == name) workspace.value = '';
    _saveWorkspaces();
  }

  /// Places other than [except], for the ☰ menu's "Move to".
  List<(String id, String label)> places({String? except}) {
    final all = slots;
    return [
      for (var i = 0; i < all.length; i++)
        if (all[i].id != except) (all[i].id, 'Place ${i + 1} · ${all[i].panels.map((p) => info(p).title).join(', ')}'),
    ];
  }
}
