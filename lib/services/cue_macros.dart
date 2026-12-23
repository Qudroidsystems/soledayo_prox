import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/dock.dart';
import '../controllers/presenter.dart';
import 'hardware_control.dart';
import 'osc_control.dart';
import 'walk_in_music.dart';
import 'operator_link.dart';
import 'output_history.dart';

/// What a step needs to know besides its kind.
enum CueField { none, text, nameTitle, countdown, seconds, item, media, panel, workspace, action, osc }

/// One kind of step a cue can take.
class CueStepKind {
  const CueStepKind(this.id, this.label, this.icon, this.group, {this.field = CueField.none});

  final String id;
  final String label;
  final IconData icon;
  final String group;
  final CueField field;
}

/// One step of a cue: its kind and what it needs (a message, a schedule item, a number of seconds…).
class CueStep {
  CueStep(this.kind, [Map<String, dynamic>? args]) : args = args ?? <String, dynamic>{};

  String kind;
  final Map<String, dynamic> args;

  Map<String, dynamic> toJson() => {'k': kind, 'a': args};

  static CueStep fromJson(Map<String, dynamic> j) =>
      CueStep('${j['k'] ?? ''}', j['a'] is Map ? Map<String, dynamic>.from(j['a'] as Map) : null);

  /// A short description for the cue's list ("Message: Welcome", "Wait 3 s").
  String get summary {
    final k = CueMacros.kind(kind);
    final name = k?.label ?? kind;
    String a(String key) => '${args[key] ?? ''}'.trim();
    final extra = switch (k?.field) {
      CueField.text => a('text'),
      CueField.nameTitle => [a('name'), a('title')].where((x) => x.isNotEmpty).join(' · '),
      CueField.countdown => '${a('min').isEmpty ? '5' : a('min')} min${a('text').isEmpty ? '' : ' · ${a('text')}'}',
      CueField.seconds => '${a('s').isEmpty ? '1' : a('s')} s',
      CueField.item => a('t').isNotEmpty ? a('t') : '#${(int.tryParse(a('i')) ?? 0) + 1}',
      CueField.media => a('title').isNotEmpty ? a('title') : a('f'),
      CueField.panel => DockController.info(a('id')).title,
      CueField.workspace => a('name'),
      CueField.action => HardwareControl.action(a('id'))?.label ?? a('id'),
      CueField.osc => [a('addr'), a('args'), if (a('host').isNotEmpty) '→ ${a('host')}:${a('port')}'].where((x) => x.isNotEmpty).join(' '),
      _ => '',
    };
    return extra.isEmpty ? name : '$name: $extra';
  }
}

/// A cue: a named button that runs its steps in order ("Start of service", "Sermon", "Altar call").
class Cue {
  Cue({required this.id, required this.name, this.color = 0, List<CueStep>? steps}) : steps = steps ?? <CueStep>[];

  final String id;
  String name;
  int color;
  final List<CueStep> steps;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color, 'steps': [for (final s in steps) s.toJson()]};

  static Cue fromJson(Map<String, dynamic> j) => Cue(
        id: '${j['id']}',
        name: '${j['name'] ?? 'Cue'}',
        color: (j['color'] as num?)?.toInt() ?? 0,
        steps: [for (final s in (j['steps'] as List? ?? const [])) CueStep.fromJson(Map<String, dynamic>.from(s as Map))],
      );

  Cue copy({String? id}) {
    final c = Cue.fromJson(jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>);
    return id == null ? c : Cue(id: id, name: c.name, color: c.color, steps: c.steps);
  }
}

/// Cue macros: one click (or a key, a Stream Deck button, a MIDI pad) does several things at once —
/// for example "Sermon": clear the words, motion background, show the Bible panel, 40-minute countdown.
///
///  - Steps run in order; a Wait step pauses between them.
///  - The steps between two waits are one undo step, so ⌘Z takes the whole cue back.
///  - Every cue is also a controller action (Tools › Controllers, Stream Deck, MIDI): "cue:<id>".
/// Kept on this laptop, and in backups with the rest of the settings.
class CueMacros extends GetxService {
  static CueMacros get to => Get.isRegistered<CueMacros>() ? Get.find() : Get.put(CueMacros(), permanent: true);

  static const _key = 'cues_v1';
  static final GetStorage _box = GetStorage();

  /// Button colours.
  static const colors = <Color>[
    Color(0xFF5B6CFF),
    Color(0xFFFF7A1A),
    Color(0xFF1DB37A),
    Color(0xFFE0457B),
    Color(0xFF8E5CF7),
    Color(0xFF16A3C9),
    Color(0xFFD9A400),
    Color(0xFF6B7280),
  ];

  static const kinds = <CueStepKind>[
    CueStepKind('item', 'Go live with a schedule item', Icons.playlist_play_rounded, 'Slides', field: CueField.item),
    CueStepKind('next', 'Next slide', Icons.skip_next_rounded, 'Slides'),
    CueStepKind('prev', 'Previous slide', Icons.skip_previous_rounded, 'Slides'),
    CueStepKind('clear_on', 'Clear the words', Icons.text_fields_rounded, 'Screen'),
    CueStepKind('clear_off', 'Show the words again', Icons.text_fields_rounded, 'Screen'),
    CueStepKind('logo_on', 'Logo on', Icons.church_outlined, 'Screen'),
    CueStepKind('logo_off', 'Logo off', Icons.church_outlined, 'Screen'),
    CueStepKind('black_on', 'Black screen on', Icons.dark_mode_outlined, 'Screen'),
    CueStepKind('black_off', 'Black screen off', Icons.dark_mode_outlined, 'Screen'),
    CueStepKind('panic', 'Panic: everything to the logo', Icons.warning_amber_rounded, 'Screen'),
    CueStepKind('bg', 'Background picture or video', Icons.wallpaper_rounded, 'Background', field: CueField.media),
    CueStepKind('bg_none', 'Theme background', Icons.format_color_reset_outlined, 'Background'),
    CueStepKind('clearbg_on', 'Hide the background', Icons.hide_image_outlined, 'Background'),
    CueStepKind('clearbg_off', 'Show the background', Icons.image_outlined, 'Background'),
    CueStepKind('video_fade', 'Fade out the video', Icons.volume_down_rounded, 'Background'),
    CueStepKind('message', 'Message on the screen', Icons.campaign_outlined, 'Messages', field: CueField.text),
    CueStepKind('message_clear', 'Take the message off', Icons.speaker_notes_off_outlined, 'Messages'),
    CueStepKind('stage', 'Message to the stage display', Icons.tv_rounded, 'Messages', field: CueField.text),
    CueStepKind('nametag', 'Name tag', Icons.badge_outlined, 'Messages', field: CueField.nameTitle),
    CueStepKind('nametag_hide', 'Hide the name tag', Icons.badge_outlined, 'Messages'),
    CueStepKind('countdown', 'Start a countdown', Icons.timer_outlined, 'Timer', field: CueField.countdown),
    CueStepKind('countdown_clear', 'Stop the countdown', Icons.timer_off_outlined, 'Timer'),
    CueStepKind('panel', 'Bring a panel to the front', Icons.view_quilt_outlined, 'Console', field: CueField.panel),
    CueStepKind('workspace', 'Switch workspace', Icons.dashboard_customize_outlined, 'Console', field: CueField.workspace),
    CueStepKind('action', 'Controller action', Icons.gamepad_outlined, 'Console', field: CueField.action),
    CueStepKind('osc', 'Send OSC (lights, sound)', Icons.settings_input_antenna_rounded, 'Console', field: CueField.osc),
    CueStepKind('music.play', 'Play walk-in music', Icons.music_note_rounded, 'Music'),
    CueStepKind('music.fade', 'Fade out the music', Icons.music_off_rounded, 'Music'),
    CueStepKind('wait', 'Wait', Icons.hourglass_bottom_rounded, 'Timing', field: CueField.seconds),
  ];

  static CueStepKind? kind(String id) => kinds.firstWhereOrNull((k) => k.id == id);

  final RxList<Cue> cues = <Cue>[].obs;

  /// Cues running now (a cue with Wait steps takes a while).
  final RxSet<String> running = <String>{}.obs;

  CueMacros load() {
    final raw = _box.read<String>(_key);
    if (raw == null) {
      cues.assignAll(_starters());
      _save();
      return this;
    }
    try {
      cues.assignAll([for (final c in (jsonDecode(raw) as List)) Cue.fromJson(Map<String, dynamic>.from(c as Map))]);
    } catch (_) {
      cues.assignAll(_starters());
    }
    return this;
  }

  /// A few cues to start from; the church changes or deletes them.
  static List<Cue> _starters() => [
        Cue(id: newId(), name: 'Start of service', color: 2, steps: [
          CueStep('countdown_clear'),
          CueStep('black_off'),
          CueStep('logo_off'),
          CueStep('message_clear'),
          CueStep('item', {'i': 0, 't': ''}),
        ]),
        Cue(id: newId(), name: 'Sermon', color: 0, steps: [
          CueStep('clear_on'),
          CueStep('panel', {'id': 'bible'}),
          CueStep('panel', {'id': 'detect'}),
        ]),
        Cue(id: newId(), name: 'End · logo', color: 7, steps: [
          CueStep('video_fade'),
          CueStep('wait', {'s': 2}),
          CueStep('clear_on'),
          CueStep('logo_on'),
        ]),
      ];

  static int _n = 0;
  static String newId() => '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${_n++}';

  void _save() {
    _box.write(_key, jsonEncode([for (final c in cues) c.toJson()]));
    cues.refresh();
  }

  /// Adds or replaces a cue (matched by id).
  void save(Cue c) {
    if (!Presenter.to.may('cues.edit', 'making or changing cues')) return;
    final i = cues.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      cues[i] = c;
    } else {
      cues.add(c);
    }
    _save();
  }

  void delete(Cue c) {
    if (!Presenter.to.may('cues.edit', 'deleting cues')) return;
    cues.removeWhere((x) => x.id == c.id);
    _save();
  }

  void duplicate(Cue c) {
    final d = c.copy(id: newId())..name = '${c.name} (copy)';
    final i = cues.indexWhere((x) => x.id == c.id);
    cues.insert(i < 0 ? cues.length : i + 1, d);
    _save();
  }

  void reorder(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= cues.length) return;
    final c = cues.removeAt(oldIndex);
    cues.insert(newIndex.clamp(0, cues.length), c);
    _save();
  }

  Cue? byId(String id) => cues.firstWhereOrNull((c) => c.id == id);

  /// On a joined laptop: runs a cue on the main laptop, which drives the screens. Panels and workspaces
  /// are this laptop's own, so those steps happen here. [mainId]: one of the main laptop's cues.
  void runOnMain(Cue? c, {String? mainId}) {
    final link = OperatorLink.to;
    if (mainId != null) {
      link.command('cue.run', {'id': mainId});
      return;
    }
    if (c == null) return;
    for (final s in c.steps) {
      if (s.kind == 'panel' || s.kind == 'workspace') _step(s);
    }
    link.command('cue.run', {'name': c.name, 'steps': [for (final s in c.steps) s.toJson()]});
    HardwareControl.to.last.value = 'Cue · ${c.name} (on the main laptop)';
  }

  /// Runs a cue's steps in order. The steps between two waits are one undo step.
  Future<void> run(Cue c) async {
    if (!Presenter.to.may('cues.run', 'running cues')) return;
    if (Presenter.to.joinedToMain) {
      runOnMain(c);
      return;
    }
    if (running.contains(c.id)) return;
    running.add(c.id);
    try {
      final batch = <CueStep>[];
      void flush() {
        if (batch.isEmpty) return;
        final steps = List<CueStep>.of(batch);
        batch.clear();
        OutputHistory.to.group(() {
          for (final s in steps) {
            try {
              _step(s);
            } catch (_) {
              // One step that fails (a deleted video, a missing panel) does not stop the rest.
            }
          }
        });
      }

      for (final s in c.steps) {
        if (s.kind == 'wait') {
          flush();
          final secs = (num.tryParse('${s.args['s'] ?? 1}') ?? 1).clamp(0, 600);
          await Future<void>.delayed(Duration(milliseconds: (secs * 1000).round()));
        } else {
          batch.add(s);
        }
      }
      flush();
      HardwareControl.to.last.value = 'Cue · ${c.name}';
    } finally {
      running.remove(c.id);
    }
  }

  void _step(CueStep s) {
    final p = Presenter.to;
    final a = s.args;
    String text(String k) => '${a[k] ?? ''}'.trim();
    switch (s.kind) {
      case 'item':
        final t = text('t');
        var i = t.isEmpty ? -1 : p.schedule.indexWhere((x) => x.title == t);
        if (i < 0) i = int.tryParse(text('i')) ?? -1;
        if (i >= 0 && i < p.schedule.length) p.goLiveScheduleItem(i);
      case 'next':
        p.next();
      case 'prev':
        p.previous();
      case 'clear_on':
        if (!p.clearText.value) p.toggleClearText();
      case 'clear_off':
        if (p.clearText.value) p.toggleClearText();
      case 'logo_on':
        if (!p.logo.value) p.toggleLogo();
      case 'logo_off':
        if (p.logo.value) p.toggleLogo();
      case 'black_on':
        if (!p.black.value) p.toggleBlack();
      case 'black_off':
        if (p.black.value) p.toggleBlack();
      case 'panic':
        OutputHistory.to.panic();
      case 'bg':
        final m = p.media.firstWhereOrNull((m) => m.file == text('f'));
        if (m != null) p.setBackgroundMedia(m);
      case 'bg_none':
        p.setBackgroundMedia(null);
      case 'clearbg_on':
        if (!p.clearBackground.value) p.toggleClearBackground();
      case 'clearbg_off':
        if (p.clearBackground.value) p.toggleClearBackground();
      case 'video_fade':
        if (p.videoPlaying.value) p.fadeOutVideo();
      case 'message':
        if (text('text').isNotEmpty) p.showScreenMessage(text('text'));
      case 'message_clear':
        p.clearScreenMessage();
      case 'stage':
        if (text('text').isNotEmpty) p.sendStageMessage(text('text'));
      case 'nametag':
        if (text('name').isNotEmpty) p.showNameTag(text('name'), text('title'));
      case 'nametag_hide':
        p.hideNameTag();
      case 'countdown':
        final min = (num.tryParse(text('min')) ?? 5).clamp(0, 600);
        p.startCountdown(Duration(seconds: (min * 60).round()), label: text('text').isEmpty ? null : text('text'));
      case 'countdown_clear':
        p.clearCountdown();
      case 'panel':
        if (text('id').isNotEmpty) DockController.to.reveal(text('id'));
      case 'workspace':
        if (text('name').isNotEmpty) DockController.to.applyWorkspace(text('name'));
      case 'action':
        final id = text('id');
        if (id.isNotEmpty && !id.startsWith('cue:')) HardwareControl.to.run(id, by: 'Cue');
      case 'music.play':
        WalkInMusic.to.play();
      case 'music.fade':
        WalkInMusic.to.fadeOut(reason: 'a cue');
      case 'osc':
        // To the address in the step, or the OSC feedback address (Tools › Controllers › OSC).
        final o = OscControl.to;
        final host = text('host').isEmpty ? o.feedbackHost.value : text('host');
        final port = int.tryParse(text('port')) ?? o.feedbackPort.value;
        if (text('addr').isNotEmpty) o.send(host, port, text('addr'), OscControl.parseArgs(text('args')));
    }
  }
}
