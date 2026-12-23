import 'dart:io';

import 'package:get/get.dart';

import '../controllers/presenter.dart';
import '../data/models.dart';
import 'activity_log.dart';

/// What the screens showed at one moment: the live item and slide, and the screen switches.
class _OutState {
  _OutState({
    required this.item,
    required this.itemIndex,
    required this.slides,
    required this.slide,
    required this.clearText,
    required this.clearBackground,
    required this.logo,
    required this.black,
    required this.bg,
    required this.bgType,
  });

  final ScheduleItem? item;
  final int itemIndex;
  final List<SlideData> slides;
  final int slide;
  final bool clearText;
  final bool clearBackground;
  final bool logo;
  final bool black;
  final String bg;
  final String bgType;

  /// Who changed the screens away from this ('' = this laptop's operator).
  String by = '';

  String get key => '${item?.id}|$slide|$clearText|$clearBackground|$logo|$black|$bg';

  /// A few words for the operator ("Amazing Grace · slide 3", "Logo").
  String get label {
    if (black) return 'black screen';
    if (logo) return 'the logo';
    final it = item;
    if (it == null) return 'nothing live';
    final words = clearText ? ' (words cleared)' : '';
    return slides.length > 1 ? '${it.title} · slide ${slide + 1}$words' : '${it.title}$words';
  }
}

/// Undo and redo for the screens, and the panic button.
///
///  - Every change to what is live (item, slide, clear, logo, black, background) is remembered,
///    the last 50 of them. ⌘Z / Ctrl+Z goes back one step, ⌘⇧Z / Ctrl+Shift+Z forward again.
///  - Panic (Shift+Esc, or PANIC in the top bar) stops the video, takes messages and name tags off
///    and shows the logo, in one step that Undo brings back.
///  - Messages and name tags are not part of undo: they clear themselves on a timer.
/// Only on the laptop driving the screens; a second operator's undo is the main laptop's.
class OutputHistory extends GetxService {
  static OutputHistory get to => Get.isRegistered<OutputHistory>() ? Get.find() : Get.put(OutputHistory(), permanent: true);

  static const _max = 50;

  final List<_OutState> _undo = [];
  final List<_OutState> _redo = [];

  /// How many steps can be undone / redone (for the buttons).
  final RxInt undoCount = 0.obs;
  final RxInt redoCount = 0.obs;

  /// What Undo would go back to, for the tooltip.
  final RxString undoLabel = ''.obs;

  /// Who made the change Undo would take back ('' = this laptop).
  final RxString undoBy = ''.obs;

  /// Who is changing the screens now: a joined operator or a phone (their command arrived just now),
  /// or the person signed in here.
  static String _author() {
    final p = Presenter.to;
    if (DateTime.now().difference(p.actorAt) < const Duration(seconds: 1) && p.actor.isNotEmpty) return p.actor;
    return ActivityLog.whoNow();
  }

  _OutState? _last;
  int _depth = 0; // inside group() or a restore: changes are not recorded one by one
  Worker? _worker;

  static String get mod => Platform.isMacOS ? '⌘' : 'Ctrl+';

  OutputHistory watch() {
    _last = _capture();
    _worker?.dispose();
    _worker = ever<int>(Presenter.to.version, (_) => _onChange());
    return this;
  }

  _OutState _capture() {
    final p = Presenter.to;
    return _OutState(
      item: p.liveItem.value,
      itemIndex: p.liveItemIndex.value,
      slides: List<SlideData>.of(p.liveSlides),
      slide: p.liveSlide.value,
      clearText: p.clearText.value,
      clearBackground: p.clearBackground.value,
      logo: p.logo.value,
      black: p.black.value,
      bg: p.bgMedia.value,
      bgType: p.bgMediaType.value,
    );
  }

  void _push(_OutState s) {
    s.by = _author();
    _undo.add(s);
    if (_undo.length > _max) _undo.removeAt(0);
    _redo.clear();
    _counts();
  }

  void _counts() {
    undoCount.value = _undo.length;
    redoCount.value = _redo.length;
    undoLabel.value = _undo.isEmpty ? '' : _undo.last.label;
    undoBy.value = _undo.isEmpty ? '' : _undo.last.by;
  }

  void _onChange() {
    if (_depth > 0) return;
    final now = _capture();
    final last = _last;
    _last = now;
    if (last == null || last.key == now.key) return;
    _push(last);
  }

  /// Runs [f] as one undo step (a cue, the panic button). Groups can sit inside each other.
  void group(void Function() f) {
    final before = _depth == 0 ? _capture() : null;
    _depth++;
    try {
      f();
    } finally {
      _depth--;
    }
    if (before == null) return;
    final after = _capture();
    _last = after;
    if (before.key != after.key) _push(before);
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  bool undo() {
    final p = Presenter.to;
    if (p.joinedToMain) {
      p.say('Undo works on the main laptop, the one with the screens');
      return false;
    }
    if (_undo.isEmpty) {
      p.say('Nothing to undo');
      return false;
    }
    final now = _capture();
    final s = _undo.removeLast();
    _redo.add(now);
    _restore(s);
    _counts();
    p.say(s.by.isEmpty ? 'Undo: back to ${s.label}' : 'Undo ${s.by}’s change: back to ${s.label}');
    return true;
  }

  bool redo() {
    final p = Presenter.to;
    if (p.joinedToMain || _redo.isEmpty) return false;
    final now = _capture();
    final s = _redo.removeLast();
    _undo.add(now);
    _restore(s);
    _counts();
    p.say('Redo: ${s.label}');
    return true;
  }

  void _restore(_OutState s) {
    final p = Presenter.to;
    _depth++;
    try {
      p.liveItem.value = s.item;
      p.liveItemIndex.value = s.itemIndex;
      p.liveSlides.assignAll(s.slides);
      p.liveSlide.value = s.slide;
      final slide = s.slide >= 0 && s.slide < s.slides.length ? s.slides[s.slide] : null;
      if (slide == null || !slide.isVideo) p.videoPlaying.value = false;
      p.clearText.value = s.clearText;
      p.clearBackground.value = s.clearBackground;
      p.logo.value = s.logo;
      p.black.value = s.black;
      p.bgMedia.value = s.bg;
      p.bgMediaType.value = s.bgType;
      p.publish();
    } finally {
      _depth--;
    }
    _last = _capture();
  }

  /// Everything off the screens at once, to the logo: one step, so Undo brings it all back.
  void panic() {
    final p = Presenter.to;
    if (!p.may('live.control', 'changing the screens')) return;
    group(() {
      if (p.videoPlaying.value) p.toggleVideoPlay();
      p.clearScreenMessage();
      p.hideNameTag();
      if (!p.clearText.value) p.toggleClearText();
      if (!p.logo.value) p.toggleLogo();
    });
    p.say('Cleared to the logo. ${mod}Z brings it back.');
  }

  @override
  void onClose() {
    _worker?.dispose();
    super.onClose();
  }
}
