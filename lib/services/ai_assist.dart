import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/bible_style.dart';
import '../controllers/presenter.dart';
import '../data/models.dart';
import '../data/scripture_matcher.dart';
import 'read_aloud.dart';
import 'speech_settings.dart';
import 'verse_listener.dart';

/// A verse about to go live by itself, waiting out the operator's delay.
class PendingLive {
  PendingLive({required this.label, required this.text, required this.until, required this.seconds, required this.go});

  final String label;
  final String text;
  final DateTime until;
  final int seconds;
  final void Function() go;
}

/// The operator's AI helpers, so detection earns trust instead of surprising people:
///
///  - **Auto-live delay**: a sure verse waits 1–5 seconds on a countdown card before it goes live.
///    Cancel (or Esc) stops it; "Now" sends it at once. 0 = straight away, as before.
///  - **Learning**: each verse the operator cancels or turns down makes that verse need a surer match
///    next time; each one taken makes it a little easier. "Forget what it learned" starts again.
///  - **Voice commands**: "next slide", "go back", "clear the screen", "black screen", "show the logo",
///    "switch to NIV", "show song Way Maker", "go live". Either short phrases on their own (so a
///    sentence in the sermon does not trigger them) or only after "Hey Xpro".
///  - **Songs not in the schedule**: in Songs mode, a library song that is clearly being sung and is
///    not live gets a card to load it (or is loaded by itself).
class AiAssist extends GetxService {
  static AiAssist get to => Get.isRegistered<AiAssist>() ? Get.find() : Get.put(AiAssist(), permanent: true);

  static final GetStorage _box = GetStorage();

  // ------------------------------------------------------------------ settings

  /// Seconds a sure verse waits before going live by itself (0 = at once).
  final RxInt liveDelay = (_box.read<int>('ai_live_delay') ?? 2).obs;
  void setLiveDelay(int s) {
    liveDelay.value = s.clamp(0, 10);
    _box.write('ai_live_delay', liveDelay.value);
  }

  /// 'off' | 'short' (a short phrase that is only the command) | 'wake' (after "Hey Xpro").
  final RxString voiceMode = (_box.read<String>('ai_voice_mode') ?? 'off').obs;
  void setVoiceMode(String m) {
    if (m != 'off' && !Presenter.to.may('voice.control', 'voice commands')) return;
    voiceMode.value = m;
    _box.write('ai_voice_mode', m);
  }

  /// Songs mode: a song being sung that is not live → 'off' | 'ask' | 'auto'.
  final RxString songLoad = (_box.read<String>('ai_song_load') ?? 'ask').obs;
  void setSongLoad(String m) {
    songLoad.value = m;
    _box.write('ai_song_load', m);
    if (m == 'off') songAsk.value = null;
  }

  // ------------------------------------------------------------------ auto-live countdown

  final Rxn<PendingLive> pending = Rxn<PendingLive>();
  Timer? _timer;

  /// Puts a verse live after the delay, unless cancelled. [go] does it.
  void gate({required String label, String text = '', required void Function() go}) {
    _timer?.cancel();
    final secs = liveDelay.value;
    if (secs <= 0) {
      pending.value = null;
      go();
      return;
    }
    final p = PendingLive(label: label, text: text, until: DateTime.now().add(Duration(seconds: secs)), seconds: secs, go: go);
    pending.value = p;
    _timer = Timer(Duration(seconds: secs), () {
      if (pending.value != p) return;
      pending.value = null;
      p.go();
    });
  }

  /// "Now": no waiting.
  void sendNow() {
    final p = pending.value;
    if (p == null) return;
    _timer?.cancel();
    pending.value = null;
    learnAccept(p.label);
    p.go();
  }

  /// Cancel (or Esc): it does not go up, and this verse needs a surer match next time.
  bool cancelPending() {
    final p = pending.value;
    if (p == null) return false;
    _timer?.cancel();
    pending.value = null;
    learnReject(p.label);
    Presenter.to.say('Not shown: ${p.label}');
    return true;
  }

  // ------------------------------------------------------------------ learning

  static const _learnKey = 'ai_learning_v1';
  final RxMap<String, List<int>> _learned = <String, List<int>>{}.obs; // label → [turned down, taken]

  int get learnedCount => _learned.length;

  void _loadLearning() {
    try {
      final raw = _box.read<String>(_learnKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      _learned.assignAll({
        for (final e in j.entries)
          if (e.value is List && (e.value as List).length == 2) e.key: [((e.value as List)[0] as num).toInt(), ((e.value as List)[1] as num).toInt()],
      });
    } catch (_) {}
  }

  void _saveLearning() => _box.write(_learnKey, jsonEncode(Map<String, List<int>>.of(_learned)));

  void learnReject(String label) {
    final v = _learned[label] ?? [0, 0];
    _learned[label] = [(v[0] + 1).clamp(0, 20), v[1]];
    _saveLearning();
  }

  void learnAccept(String label) {
    final v = _learned[label] ?? [0, 0];
    _learned[label] = [v[0], (v[1] + 1).clamp(0, 20)];
    _saveLearning();
  }

  void forget() {
    _learned.clear();
    _saveLearning();
  }

  /// How sure a verse found from a phrase must be to go live by itself (0.85 at first).
  double phraseThreshold(String label) {
    final v = _learned[label] ?? const [0, 0];
    return (0.85 + 0.05 * v[0] - 0.03 * v[1]).clamp(0.75, 0.99);
  }

  /// A spoken reference turned down three times more than taken (often a misheard name: "John said…")
  /// is asked about instead of going live.
  bool referenceTrusted(String label) {
    final v = _learned[label] ?? const [0, 0];
    return v[0] - v[1] < 3;
  }

  // ------------------------------------------------------------------ songs not in the schedule

  /// A song being sung that is not live, waiting for the operator.
  final Rxn<SongCandidate> songAsk = Rxn<SongCandidate>();
  final Map<int, DateTime> _songDismissed = {};
  int _songStreak = 0;
  int _songLast = -1;
  Worker? _songWorker;

  void _onSongs(List<SongCandidate> list) {
    final l = VerseListener.to;
    final p = Presenter.to;
    if (songLoad.value == 'off' || l.mode.value != 'songs' || list.isEmpty) return;
    final top = list.first;
    final live = p.liveItem.value;
    if (live?.kind == ScheduleKind.song && live?.songId == top.songId) {
      songAsk.value = null;
      _songStreak = 0;
      return;
    }
    if (top.confidence < 0.75) return;
    // The same song on top twice in a row, so one line shared by two songs does not load the wrong one.
    _songStreak = top.songId == _songLast ? _songStreak + 1 : 1;
    _songLast = top.songId;
    if (_songStreak < 2) return;
    final dismissed = _songDismissed[top.songId];
    if (dismissed != null && DateTime.now().difference(dismissed) < const Duration(minutes: 10)) return;
    // Only the main laptop loads songs by itself; a joined laptop asks.
    if (songLoad.value == 'auto' && !p.joinedToMain) {
      loadSong(top);
    } else if (songAsk.value?.songId != top.songId) {
      songAsk.value = top;
    }
  }

  /// Puts the song live at the part being sung.
  void loadSong(SongCandidate c) {
    final p = Presenter.to;
    final s = p.songs.firstWhereOrNull((x) => x.id == c.songId);
    songAsk.value = null;
    if (s == null) return;
    p.showSong(s);
    final slides = s.slides(maxLines: BibleStyle.to.songMaxLines, language: BibleStyle.to.songLanguage.value);
    final i = slides.indexWhere((x) => x.group == c.section);
    p.goLiveShowing(i < 0 ? 0 : i);
    p.say('Song loaded: ${s.title}');
  }

  void dismissSong() {
    final c = songAsk.value;
    if (c != null) _songDismissed[c.songId] = DateTime.now();
    songAsk.value = null;
  }

  // ------------------------------------------------------------------ voice commands

  static const _wake = r'(?:hey |ok |okay )?(?:x ?pro|ex ?pro|expo|sole ?x ?pro|soul ?x ?pro|solexpro)';

  /// A finished phrase: acted on when it is a command.
  void voice(String phrase, bool isFinal) {
    if (!isFinal || voiceMode.value == 'off') return;
    // Joined to the main laptop: it hears the same sermon and acts on the command itself.
    if (Presenter.to.joinedToMain) return;
    var t = phrase.toLowerCase().replaceAll(RegExp(r"[^a-z0-9' ]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) return;
    if (voiceMode.value == 'wake') {
      final m = RegExp('\\b$_wake\\b[ ,]*(.+)\$').firstMatch(t);
      if (m == null) return;
      t = m.group(1)!.trim();
    } else {
      // Short phrases only: "next slide" on its own, not "…the next slide of your life…".
      if (t.split(' ').length > 6) return;
    }
    final done = _command(t);
    if (done != null) Presenter.to.say('Voice: $done');
  }

  /// Auto-version switch: the preacher names a version ("John 3:16 in the NIV", "the Amplified
  /// says"): the screens change to it, with the same verse. Works without voice commands.
  DateTime _lastCue = DateTime.fromMillisecondsSinceEpoch(0);
  void versionCue(String phrase, bool isFinal) {
    if (!isFinal || !SpeechSettings.to.autoVersion.value) return;
    final p = Presenter.to;
    if (p.joinedToMain) return;
    final abbr = SpeechSettings.versionCue(phrase, [for (final b in p.bibleVersions) (b.abbr, b.name)]);
    if (abbr == null || p.bible.value?.translation.toUpperCase() == abbr.toUpperCase()) return;
    final now = DateTime.now();
    if (now.difference(_lastCue) < const Duration(seconds: 4)) return;
    _lastCue = now;
    final ref = p.liveVerse;
    p.chooseBible(abbr).then((_) {
      if (ref != null && p.liveItem.value?.kind == ScheduleKind.scripture) p.showVerse(ref, live: true);
    });
    p.say('Bible version $abbr (heard in the sermon)');
  }

  /// Runs [t] when it is a command; returns what was done, or null.
  String? _command(String t) {
    final p = Presenter.to;
    bool is_(String pattern) => RegExp('^(?:$pattern)(?: please)?\$').hasMatch(t);

    if (is_(r'next(?: slide| one)?|go forward|move on')) {
      p.next();
      return 'next slide';
    }
    if (is_(r'(?:previous|last)(?: slide| one)?|go back(?: one)?|back')) {
      p.previous();
      return 'previous slide';
    }
    if (is_(r'clear(?: the)?(?: screen| words| text)?|take (?:it|that) (?:off|down)')) {
      if (!p.clearText.value) p.toggleClearText();
      return 'words cleared';
    }
    if (is_(r'(?:show|bring back)(?: the)? (?:words|text)')) {
      if (p.clearText.value) p.toggleClearText();
      return 'words back';
    }
    if (is_(r'black(?: the)?(?: screen)?|blank(?: the)?(?: screen)?|black out')) {
      if (!p.black.value) p.toggleBlack();
      return 'black screen';
    }
    if (is_(r'(?:show(?: the)? )?logo|show(?: the)? church logo')) {
      if (!p.logo.value) p.toggleLogo();
      return 'logo';
    }
    if (is_(r'(?:read|read out|read aloud|read out loud)(?: it| this| that| the verse| the passage| the scripture)?(?: aloud| out loud)?')) {
      if (!ReadAloud.supported || p.currentSlide == null) return null;
      ReadAloud.to.readLive();
      return 'reading aloud';
    }
    if (is_(r'stop reading|stop(?: the)? reading(?: aloud)?|quiet')) {
      if (!ReadAloud.to.speaking.value) return null;
      ReadAloud.to.stop();
      return 'stopped reading';
    }
    if (is_(r'go live|put it (?:up|live)|show it')) {
      if (p.showing.value == null) return null;
      p.goLiveShowing(0);
      return 'live';
    }
    // "switch to NIV", "read in the New King James", "NIV please".
    final v = RegExp(r'^(?:switch to|change to|read (?:it )?in|in)(?: the)? (.+?)(?: version)?$').firstMatch(t);
    final version = _version(v?.group(1) ?? t);
    if (version != null && (v != null || t.replaceAll(' ', '').length <= 5)) {
      final ref = p.liveVerse;
      p.chooseBible(version).then((_) {
        if (ref != null && p.liveItem.value?.kind == ScheduleKind.scripture) p.showVerse(ref, live: true);
      });
      return 'Bible version $version';
    }
    // "show song Way Maker", "let's sing Way Maker", "put up Great Are You Lord".
    final s = RegExp(r"^(?:show|display|put up|load|sing|let's sing|lets sing)(?: the)?(?: song)? (.+)$").firstMatch(t);
    if (s != null) {
      final title = s.group(1)!.trim();
      final words = title.split(' ').where((w) => w.length > 1).toList();
      if (words.isEmpty) return null;
      final found = p.searchSongs(title).where((x) {
        final lower = x.title.toLowerCase();
        return words.every(lower.contains);
      }).toList();
      if (found.isEmpty) return null;
      p.showSong(found.first);
      if (VerseListener.to.autoLive.value) p.goLiveShowing(0);
      return 'song ${found.first.title}';
    }
    return null;
  }

  /// A Bible version the church has, from how it was said ("n i v", "new king james", "kjv").
  String? _version(String said) {
    final p = Presenter.to;
    final squashed = said.replaceAll(' ', '');
    for (final b in p.bibleVersions) {
      if (b.abbr.toLowerCase() == squashed) return b.abbr;
    }
    for (final b in p.bibleVersions) {
      final name = b.name.toLowerCase();
      if (said.length >= 6 && (name == said || name.startsWith(said) || name.replaceAll(' version', '') == said)) return b.abbr;
    }
    return null;
  }

  // ------------------------------------------------------------------ start

  AiAssist watch() {
    _loadLearning();
    _songWorker?.dispose();
    _songWorker = ever<List<SongCandidate>>(VerseListener.to.songCandidates, _onSongs);
    return this;
  }

  @override
  void onClose() {
    _timer?.cancel();
    _songWorker?.dispose();
    super.onClose();
  }
}

/// Words for the delay setting.
String delayLabel(int s) => s == 0 ? 'At once' : '$s s';
