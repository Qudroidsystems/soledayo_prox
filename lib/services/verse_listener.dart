import 'dart:io';
import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'crash_log.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/storage.dart';
import '../data/bible.dart';
import '../data/scripture_matcher.dart';
import '../data/strongs.dart';
import '../data/verse_detector.dart';
import 'deepgram_transcriber.dart';
import 'whisper_transcriber.dart';
import 'mac_speech.dart';
import 'speech_settings.dart';

/// Listens to the preacher through the laptop's microphone (or the sound desk feed) and suggests
/// the Bible passages it hears: spoken references ("Romans eight twenty-eight") and verses being
/// read aloud. Uses the computer's own speech recognition (on a Mac: Apple's, which can work offline).
///
/// Suggestions appear for the operator; nothing goes on the screen by itself unless "Auto-preview"
/// is on, and even then only into the slide grid — never live.
class VerseListener extends GetxService {
  static VerseListener get to => Get.find();

  final SpeechToText _speech = SpeechToText();

  final RxBool listening = false.obs;

  /// 'local' (the computer's own speech recognition), 'whisper' (offline, on Mac and Windows) or 'deepgram' (cloud).
  final RxString engine = Store.transcribeEngine.obs;

  /// Input level 0–1 while listening (the signal meter).
  final RxDouble level = 0.0.obs;

  DeepgramTranscriber? _cloud;
  WhisperTranscriber? _whisper;

  /// "Starting Whisper…" while the offline engine loads its model ('' otherwise).
  final RxString starting = ''.obs;

  Future<void> setEngine(String v) async {
    final was = listening.value;
    if (was) await stop();
    engine.value = v;
    await Store.setTranscribeEngine(v);
    if (was) await start();
  }
  final RxBool available = false.obs;
  final RxString heard = ''.obs; // the last words, for the operator to see
  final RxnString error = RxnString();
  final RxList<DetectedVerse> suggestions = <DetectedVerse>[].obs;

  /// The live transcript: finished phrases with the time they were said, and the phrase being heard now.
  final RxList<TranscriptLine> lines = <TranscriptLine>[].obs;
  final RxString partial = ''.obs;

  /// Show each new suggestion in the slide grid straight away (never live).
  final RxBool autoPreview = false.obs;

  /// Scripture follows the sermon: a spoken reference ("John three sixteen") goes straight to the
  /// screen (live). Semantic matches never go live by themselves. Kept between services.
  RxBool get autoLive => SpeechSettings.to.autoLive;

  /// Deepgram could not be reached, so the computer's own recognition is listening until it can.
  final RxBool onComputer = false.obs;
  Timer? _retryCloud;

  /// A verse found from what the preacher says (a quote, a paraphrase, a well-known phrase):
  /// 'ask' shows a card to put it up, 'auto' puts it up by itself (live when Auto-live is on),
  /// 'off' only lists it in the matches.
  final RxString phraseMode = Store.phraseMode.obs;
  void setPhraseMode(String v) {
    phraseMode.value = v;
    Store.setPhraseMode(v);
    if (v != 'ask') asks.clear();
  }

  /// Verses found from phrases, waiting for the operator (newest first).
  final RxList<DetectedVerse> asks = <DetectedVerse>[].obs;
  void ask(DetectedVerse v) {
    asks.removeWhere((a) => a.ref.label == v.ref.label);
    asks.insert(0, v);
    if (asks.length > 3) asks.removeRange(3, asks.length);
    Timer(const Duration(seconds: 40), () => asks.remove(v));
  }

  void dismissAsk(DetectedVerse v) => asks.remove(v);

  /// Voice commands that make words on the screens bold or underlined ("underline the word grace",
  /// "make love one another bold", "clear the underlines").
  final RxBool voiceMarks = (GetStorage().read<bool>('voice_marks') ?? true).obs;
  void setVoiceMarks(bool v) {
    voiceMarks.value = v;
    GetStorage().write('voice_marks', v);
  }

  /// While true (the computer is reading aloud), what the microphone hears is written down but
  /// not acted on.
  bool Function()? paused;

  /// Called with (style, words) for "underline …" / "bold …": style is 'b', 'u' or 'bu'.
  void Function(String style, String words)? onMark;
  void Function()? onClearMarks;

  /// A mark command in [phrase]: (style, words), ('clear', '') or null.
  static (String, String)? markCommand(String phrase) {
    final p = phrase.toLowerCase().replaceAll(RegExp(r"[^a-z0-9' ]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (RegExp(r'\b(clear|remove|take off|take away|undo|delete)( all)?( the| those| these)? (underlines?|underlining|bold|bolding|marks|emphasis|highlighting)\b').hasMatch(p)) {
      return ('clear', '');
    }
    String style(String a, [String? b]) {
      final both = '$a ${b ?? ''}';
      final bold = RegExp(r'bold|embolden|emphasi').hasMatch(both), under = both.contains('underline') || both.contains('line under');
      return '${bold ? 'b' : ''}${under ? 'u' : ''}';
    }

    var m = RegExp(r'\bmake (.+?) (bold|underlined|underline|bold and underlined)\b').firstMatch(p);
    if (m != null) return (style(m[2]!), m[1]!);
    m = RegExp(r'\b(underline|bold|bolden|embolden|emphasise|emphasize)(?: and (underline|bold))? (.+)').firstMatch(p);
    if (m != null) return (style(m[1]!, m[2]), m[3]!);
    m = RegExp(r'\b(?:put|draw) (?:a )?line under (.+)').firstMatch(p);
    if (m != null) return ('u', m[1]!);
    return null;
  }

  /// The passage on the screens, so "verse 17" and "the next verse" follow it.
  BibleRef? Function()? onScreen;
  String _screenLabel = '';

  /// What to listen for: 'bible' (verses, Greek and Hebrew words) or 'songs' (what is being sung).
  final RxString mode = 'bible'.obs;

  /// The best verse for what was just said, and how sure: TRACKING while the phrase is still
  /// being heard, FINAL once it is finished (or a reference was spoken).
  final Rxn<VerseCandidate> best = Rxn<VerseCandidate>();
  final RxBool bestFinal = false.obs;
  final RxInt searchMs = 0.obs;
  final RxList<VerseCandidate> candidates = <VerseCandidate>[].obs;

  /// Songs mode: the library songs closest to what is being sung.
  final RxList<SongCandidate> songCandidates = <SongCandidate>[].obs;

  /// The library songs to match in songs mode: (id, title, artist, [(section, text)]).
  List<(int, String, String, List<(String, String)>)> Function()? songs;

  /// Greek and Hebrew words heard ("agape", "shalom"), newest first.
  final RxList<SpokenWord> spoken = <SpokenWord>[].obs;

  /// Called when a Greek or Hebrew word is heard.
  void Function(SpokenWord w)? onSpokenWord;
  final Map<String, int> _recentWords = {};
  DateTime _lastRank = DateTime.fromMillisecondsSinceEpoch(0);

  /// Called with the latest words heard (lyrics follow the singing).
  void Function(String words)? onWords;

  /// Each phrase as it is heard (the whole phrase so far) and whether it is finished.
  void Function(String phrase, bool isFinal)? onPhrase;

  /// Called with each new suggestion (the presenter shows it when auto-preview is on).
  void Function(DetectedVerse v)? onSuggestion;

  /// The Bible to match read-aloud verses against.
  Bible? Function()? bible;

  bool _wanted = false;
  String _finalText = ''; // finished phrases of this session
  final StringBuffer _transcript = StringBuffer();
  BibleRef? _context;
  int _stepsDone = 0; // "next verse" steps already acted on in the phrase being heard
  String _stepPhrase = '';
  final Map<String, int> _recent = {}; // label → when suggested (to avoid repeats)
  DateTime _lastQuoteCheck = DateTime.fromMillisecondsSinceEpoch(0);

  /// On a Mac, macOS closes an app at once when it asks for speech recognition while it was started
  /// from Android Studio, VS Code or Terminal (they, not SoleXpro, are asked for permission, and they
  /// have no speech-recognition permission text). Opened from Finder or the Dock it is fine.
  static String? get launchedFromTool {
    if (!Platform.isMacOS) return null;
    final by = Platform.environment['__CFBundleIdentifier'] ?? '';
    if (by.isEmpty || by.toLowerCase().contains('soledayo') || by.toLowerCase().contains('solexpro')) return null;
    if (by.contains('android.studio') || by.contains('jetbrains')) return 'Android Studio';
    if (by.contains('VSCode') || by.contains('vscode')) return 'VS Code';
    if (by.contains('Terminal') || by.contains('iterm') || by.contains('iTerm')) return 'Terminal';
    if (by.contains('dt.Xcode')) return null; // Xcode passes the app's own permission texts
    return by;
  }

  Future<bool> _init() async {
    if (available.value) return true;
    final tool = launchedFromTool;
    if (tool != null) {
      CrashLog.note('Local speech blocked: launched from $tool');
      error.value = 'Local speech recognition cannot start while SoleXpro runs from $tool: macOS would close the app. '
          'Open SoleXpro from Finder or the Dock, or switch to Whisper or Deepgram in Settings › Transcription.';
      return false;
    }
    if (Platform.isMacOS) return _initMac();
    CrashLog.note('Local speech: initialise');
    try {
      final ok = await _speech.initialize(
        onStatus: _onStatus,
        onError: (e) {
          if (e.permanent) error.value = 'Speech recognition: ${e.errorMsg}';
        },
      );
      available.value = ok;
      if (!ok) error.value = 'Speech recognition is not available. Allow the microphone and speech recognition for SoleXpro in System Settings › Privacy & Security.';
      return ok;
    } catch (e) {
      error.value = 'Speech recognition could not start: $e';
      return false;
    }
  }

  // ---- On a Mac: SoleXpro's own recogniser (MacSpeech), not the plugin.
  MacSpeech? _mac;
  DateTime _startedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _quickStops = 0;

  Future<bool> _initMac() async {
    final m = _mac ??= MacSpeech()
      ..onResult = ((t, fin) => handleWords(t, isFinal: fin))
      ..onLevel = ((v) => level.value = v)
      ..onStatus = _onStatus
      ..onError = (msg, code) {
        CrashLog.note('Mac speech error $code: $msg');
        // 1110 "no speech detected", 216 / 301 cancelled: normal during pauses; it restarts by itself.
        if (code != 1110 && code != 216 && code != 301 && code != 203) error.value = 'Speech recognition: $msg';
      };
    try {
      final st = await m.status();
      CrashLog.note('Mac speech: permissions $st');
      final ok = await m.authorize();
      CrashLog.note('Mac speech: authorised $ok');
      available.value = ok;
      if (!ok) {
        error.value = 'SoleXpro needs Speech Recognition and the Microphone. Allow both in System Settings › Privacy & Security, '
            'or use Deepgram in Settings › Transcription.';
      }
      return ok;
    } catch (e, s) {
      CrashLog.error(e, s, where: 'mac speech init');
      error.value = 'Speech recognition could not start: $e';
      return false;
    }
  }

  static String get _macLocale {
    final l = Store.transcribeLanguage;
    if (l.contains('-')) return l;
    return switch (l) { 'en' => 'en-US', 'fr' => 'fr-FR', 'es' => 'es-ES', 'pt' => 'pt-BR', 'de' => 'de-DE', 'yo' => 'yo-NG', _ => l };
  }

  Future<void> start() async {
    error.value = null;
    // Get the matchers ready while the microphone starts.
    final b = bible?.call();
    if (b != null) Future<void>.delayed(const Duration(milliseconds: 50), () => ScriptureMatcher.warm(b));
    if (Strongs.loaded == null) Strongs.load().ignore();
    CrashLog.note('Listen start (${engine.value})');
    if (engine.value == 'whisper') {
      _wanted = true;
      final w = _whisper = WhisperTranscriber(
        onWords: (t, fin) => handleWords(t, isFinal: fin),
        onError: (m) => error.value = m,
        onLevel: (v) => level.value = v,
        onStatus: (s) => starting.value = s,
        onClosed: () {
          if (_wanted && engine.value == 'whisper') Future<void>.delayed(const Duration(seconds: 2), () => _wanted ? _restartWhisper() : null);
        },
      );
      final ok = await w.start(language: Store.transcribeLanguage, deviceId: Store.micDevice);
      listening.value = ok && _wanted;
      if (!ok) {
        _wanted = false;
        _whisper = null;
        w.dispose();
      }
      return;
    }
    final ss = SpeechSettings.to;
    if (engine.value == 'deepgram' && !onComputer.value) {
      _wanted = true;
      final c = _cloud = DeepgramTranscriber(
        onWords: (w, fin) => handleWords(w, isFinal: fin),
        onError: (m) => error.value = m,
        onLevel: (v) => level.value = v,
        gainDb: () => ss.gainDb.value,
        onClosed: () {
          // Network dropped: try again in a moment while still wanted.
          if (_wanted && engine.value == 'deepgram') Future<void>.delayed(const Duration(seconds: 2), () => _wanted ? _restartCloud() : null);
        },
      );
      await c.start(
        apiKey: Store.deepgramKey,
        model: Store.deepgramModel,
        language: Store.transcribeLanguage,
        deviceId: Store.micDevice,
        boost: ss.boostWords(versions: versions?.call() ?? const []),
      );
      if (error.value != null && c.unreachable && ss.fallback.value && _cloud == c) {
        await _fallBack(error.value!);
        return;
      }
      listening.value = error.value == null;
      if (!listening.value) _wanted = false;
      return;
    }
    if (!await _init()) return;
    _wanted = true;
    await _listen();
  }

  Future<void> _restartWhisper() async {
    _whisper?.dispose();
    _whisper = null;
    listening.value = false;
    await start();
  }

  /// The Bible versions the church has (abbreviations), for the recogniser to expect.
  List<String> Function()? versions;

  /// No internet: listen with the computer's own recognition, and go back to Deepgram once it answers again.
  Future<void> _fallBack(String why) async {
    CrashLog.note('Deepgram unreachable ($why): listening on this computer');
    final c = _cloud;
    _cloud = null;
    c?.dispose();
    onComputer.value = true;
    error.value = null;
    if (!await _init()) {
      onComputer.value = false;
      error.value = why;
      listening.value = false;
      _wanted = false;
      return;
    }
    _wanted = true;
    await _listen();
    _retryCloud?.cancel();
    _retryCloud = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (!_wanted || !onComputer.value) {
        _retryCloud?.cancel();
        return;
      }
      try {
        final found = await InternetAddress.lookup('api.deepgram.com').timeout(const Duration(seconds: 5));
        if (found.isEmpty || !_wanted || !onComputer.value) return;
      } catch (_) {
        return; // still offline
      }
      _retryCloud?.cancel();
      CrashLog.note('Deepgram reachable again');
      await _stopLocal();
      onComputer.value = false;
      if (_wanted) await start();
    });
  }

  Future<void> _stopLocal() async {
    if (_mac != null) {
      await _mac!.stop();
      return;
    }
    try {
      await _speech.stop();
    } catch (_) {}
  }

  /// Applies the input gain while listening (Deepgram reads it with each piece of audio).
  void gainChanged() => _mac?.setGain(SpeechSettings.to.gainDb.value);

  Future<void> _restartCloud() async {
    await _cloud?.stop();
    _cloud = null;
    listening.value = false;
    await start();
  }

  Future<void> stop() async {
    _wanted = false;
    _retryCloud?.cancel();
    onComputer.value = false;
    listening.value = false;
    level.value = 0;
    starting.value = '';
    final w = _whisper;
    _whisper = null;
    if (w != null) {
      w.dispose();
      return;
    }
    final c = _cloud;
    _cloud = null;
    if (c != null) {
      c.dispose();
      return;
    }
    if (_mac != null) {
      await _mac!.stop();
      return;
    }
    try {
      await _speech.stop();
    } catch (_) {}
  }

  Future<void> toggle() => listening.value ? stop() : start();

  Future<void> _listen() async {
    if (!_wanted) return;
    final mac = _mac;
    if (mac != null) {
      CrashLog.note('Mac speech: start');
      try {
        final ss = SpeechSettings.to;
        final r = await mac.start(
          locale: _macLocale,
          onDevice: ss.onDevice.value,
          device: Store.micDevice,
          gainDb: ss.gainDb.value,
          words: ss.boostWords(versions: versions?.call() ?? const []),
        );
        CrashLog.note('Mac speech: $r');
        if (r == 'ok') {
          listening.value = true;
        } else {
          error.value = r;
          listening.value = false;
          _wanted = false;
        }
      } catch (e, s) {
        CrashLog.error(e, s, where: 'mac speech start');
        error.value = 'Could not listen: $e';
        listening.value = false;
      }
      return;
    }
    try {
      await _speech.listen(
        onResult: _onResult,
        // Apple's levels run about -50 (quiet) to 10 (loud).
        onSoundLevelChange: (db) => level.value = ((db + 50) / 60).clamp(0.0, 1.0),
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(minutes: 10),
          pauseFor: const Duration(seconds: 20),
          partialResults: true,
          listenMode: ListenMode.dictation,
          cancelOnError: false,
        ),
      );
      listening.value = true;
    } catch (e) {
      error.value = 'Could not listen: $e';
      listening.value = false;
    }
  }

  /// The recogniser stops by itself after a pause or a time limit: start again while wanted.
  void _onStatus(String status) {
    if (status == 'listening') _startedAt = DateTime.now();
    if (status == 'done' || status == 'notListening') {
      // Stops again and again right after starting: something is wrong; stop instead of looping.
      final quick = DateTime.now().difference(_startedAt) < const Duration(milliseconds: 1500);
      _quickStops = quick ? _quickStops + 1 : 0;
      if (_wanted && _quickStops >= 6) {
        CrashLog.note('Speech keeps stopping straight away: giving up');
        error.value ??= 'Speech recognition keeps stopping. Check the microphone in System Settings › Sound › Input, or use Deepgram.';
        stop();
        return;
      }
      if (_wanted && (engine.value != 'deepgram' || onComputer.value)) {
        Future<void>.delayed(const Duration(milliseconds: 300), _listen);
      } else {
        listening.value = false;
      }
    }
  }

  void _onResult(SpeechRecognitionResult r) => handleWords(r.recognizedWords, isFinal: r.finalResult);

  /// Words from a speech engine (the computer's own, or Deepgram): the phrase so far, and whether
  /// it is finished.
  void handleWords(String words, {required bool isFinal}) {
    // Sound-alike fixes for this church's voices ("jon" → "John").
    words = SpeechSettings.to.fix(words);
    final text = '$_finalText $words';
    if (isFinal) {
      _finalText = _tail(text, 60);
      _transcript.write('$words ');
      if (words.trim().isNotEmpty) {
        lines.add(TranscriptLine(DateTime.now(), words.trim()));
        if (lines.length > 2000) lines.removeRange(0, lines.length - 1500);
      }
      partial.value = '';
      // Keep the last part of a long service (about 60,000 letters, more than an hour of preaching).
      if (_transcript.length > 70000) {
        final keep = _transcript.toString().substring(_transcript.length - 60000);
        _transcript
          ..clear()
          ..write(keep);
      }
    }
    if (!isFinal) partial.value = words;
    if (paused?.call() ?? false) return;
    heard.value = _tail(text, 30);
    onWords?.call(_tail(text, 16));
    onPhrase?.call(words, isFinal);
    if (isFinal && voiceMarks.value) {
      final c = markCommand(words);
      if (c != null) {
        c.$1 == 'clear' ? onClearMarks?.call() : onMark?.call(c.$1, c.$2);
      }
    }
    if (mode.value == 'songs') {
      _rankSongs(_tail(text, 20), finished: isFinal);
    } else {
      _detect(_tail(text, 30), finished: isFinal, phrase: words);
      if (isFinal) _greekHebrew(words, _tail(text, 24));
    }
  }

  void _rankSongs(String text, {required bool finished}) {
    final now = DateTime.now();
    if (!finished && now.difference(_lastRank).inMilliseconds < 900) return;
    _lastRank = now;
    final list = songs?.call();
    if (list == null || list.isEmpty) return;
    final sw = Stopwatch()..start();
    final r = SongMatcher.rank(list, text);
    searchMs.value = sw.elapsedMilliseconds;
    if (r.isNotEmpty) songCandidates.assignAll(r);
  }

  /// Greek and Hebrew words in what was said: "the Greek word agape" → G26.
  /// Also "the Greek word for love" / "what's the Hebrew for peace": the English word is looked up.
  void _greekHebrew(String words, String recent) {
    final s = Strongs.loaded;
    if (s == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _recentWords.removeWhere((_, t) => now - t > 60000);
    for (final w in [...s.wordForPhrases(recent), ...s.spokenWords(words)]) {
      if (w.score < 0.75 || _recentWords.containsKey(w.entry.id)) continue;
      _recentWords[w.entry.id] = now;
      spoken.insert(0, w);
      if (spoken.length > 6) spoken.removeRange(6, spoken.length);
      onSpokenWord?.call(w);
    }
  }

  /// Puts [c] first among the candidates (replacing the same verse) and makes it the best match
  /// when it is surer than the one shown.
  void _consider(List<VerseCandidate> found, {required bool finished, required int ms}) {
    if (found.isEmpty) return;
    searchMs.value = ms;
    final merged = <String, VerseCandidate>{};
    for (final c in [...found, ...candidates]) {
      final k = c.ref.label;
      final had = merged[k];
      if (had == null || c.confidence > had.confidence) merged[k] = c;
    }
    final list = merged.values.toList()..sort((a, b) => b.confidence.compareTo(a.confidence));
    candidates.assignAll(list.take(10));
    final top = found.first;
    final cur = best.value;
    if (cur == null || top.tier == MatchTier.direct || top.confidence >= cur.confidence || bestFinal.value) {
      best.value = top;
      bestFinal.value = finished || top.tier == MatchTier.direct;
    }
  }

  /// The last [n] words of [s].
  static String _tail(String s, int n) {
    final w = s.trim().split(RegExp(r'\s+'));
    return w.length <= n ? w.join(' ') : w.sublist(w.length - n).join(' ');
  }

  /// [text]: the last 30 or so words. [phrase]: the phrase being heard now (the whole of it).
  void _detect(String text, {required bool finished, String phrase = ''}) {
    final b = bible?.call();
    // The operator put another passage on the screens: "verse 17" now means a verse of that one.
    final screen = onScreen?.call();
    if (screen != null && screen.label != _screenLabel) {
      _screenLabel = screen.label;
      _context = screen;
    }
    var spokeReference = false;
    void found(DetectedVerse v) {
      // "John 3…" may still become "John 3:16": wait for the end of the phrase.
      if (v.ref.from == null && !finished) return;
      // Still in the last words heard, already offered: it must not pull the place back
      // (after "John 3:16 … the next verse", John 3:16 is still in the last 30 words).
      if (!v.relative && _recent.containsKey(v.ref.label)) return;
      final verses = b?.verses(v.ref) ?? const [];
      if (b != null && (verses.isEmpty || (v.ref.from != null && v.ref.from! > b.verseCount(v.ref.book, v.ref.chapter)))) return; // no such verse: misheard
      spokeReference = true;
      _context = v.ref;
      _offer(v);
      _consider([
        VerseCandidate(
          ref: v.ref,
          text: verses.isEmpty ? v.heard : verses.map((e) => e.$2).join(' '),
          confidence: v.ref.from == null ? 0.9 : 0.99,
          tier: MatchTier.direct,
          wordsMatched: v.heard.split(' ').length,
          wordsHeard: v.heard.split(' ').length,
        ),
      ], finished: true, ms: 0);
    }

    // References with a book anywhere in the last words ("John 3:16", "Romans 8 and verse 28")…
    for (final v in VerseDetector.references(text)) {
      found(v);
    }
    // …and, in the phrase being said now, ones that lean on the passage being read: "verse 17",
    // "chapter 4", and once the phrase is finished "the next verse".
    if (phrase.trim().isNotEmpty) {
      // A new phrase (the engine may start one without finishing the last): count its steps afresh.
      final said = phrase.toLowerCase().trim();
      final head = _stepPhrase.length < 12 ? _stepPhrase : _stepPhrase.substring(0, 12);
      if (_stepPhrase.isEmpty || !said.startsWith(head)) _stepsDone = 0;
      _stepPhrase = said;
      var step = 0;
      for (final v in VerseDetector.references(phrase, context: _context, relative: true)) {
        if (!v.relative) {
          found(v);
          continue;
        }
        // "the next verse": acted on as soon as it is heard, once (the phrase is read again as it grows).
        if (step++ < _stepsDone) continue;
        _stepsDone++;
        // Each step goes on from where the last one left the screens, over chapter ends both ways.
        final from = _context;
        final to = from == null ? null : (b == null ? v.ref : stepFrom(b, from, v.steps, v.chapterSteps));
        if (to == null) continue;
        _recent.remove(to.label); // going back and forth over the same verses is fine
        found(DetectedVerse(to, how: v.how, heard: v.heard, relative: true, steps: v.steps, chapterSteps: v.chapterSteps));
      }
    }
    if (finished) {
      _stepsDone = 0;
      _stepPhrase = '';
    }
    // Paraphrases and verses read from any version: ranked against every verse, about once a second.
    final now0 = DateTime.now();
    if (b != null && (finished || now0.difference(_lastRank).inMilliseconds > 1200)) {
      _lastRank = now0;
      final sw = Stopwatch()..start();
      final r = ScriptureMatcher.of(b).rank(text, limit: 8);
      _consider(r, finished: finished, ms: sw.elapsedMilliseconds);
    }
    // A finished phrase that is (close to) a verse: "all things work together for good",
    // "no weapon formed against you shall prosper".
    if (b != null && finished && !spokeReference && phraseMode.value != 'off') {
      final v = phraseVerse(b, phrase, meaning: SpeechSettings.to.paraphrase.value);
      if (v != null && !_onScreen(v.ref)) {
        _offer(v);
        _consider([
          VerseCandidate(
            ref: v.ref,
            text: v.text,
            confidence: v.confidence,
            tier: v.how == 'quote' ? MatchTier.quote : MatchTier.semantic,
            wordsMatched: v.heard.split(' ').length,
            wordsHeard: v.heard.split(' ').length,
          ),
        ], finished: true, ms: 0);
      }
    }
    // Matching against every verse takes a moment, so read-aloud verses are checked every 2 seconds.
    final now = DateTime.now();
    if (b != null && now.difference(_lastQuoteCheck).inMilliseconds > 2000) {
      _lastQuoteCheck = now;
      for (final v in VerseDetector.quotes(b, text)) {
        // The preacher reading the passage that is already up is not a new verse.
        if (_onScreen(v.ref)) continue;
        _context = v.ref;
        final verses = b.verses(v.ref);
        _offer(DetectedVerse(v.ref, how: 'quote', heard: v.heard, confidence: 0.95, text: verses.isEmpty ? '' : verses.first.$2));
        _consider([
          VerseCandidate(
            ref: v.ref,
            text: verses.isEmpty ? v.heard : verses.first.$2,
            confidence: 0.95,
            tier: MatchTier.quote,
            wordsMatched: v.heard.split(' ').length,
            wordsHeard: v.heard.split(' ').length,
          ),
        ], finished: finished, ms: 0);
      }
    }
  }

  /// [steps] verses on (or back) from [c], or [chapters] chapters (to the first verse), across
  /// chapter ends; null past the start or end of the book.
  static BibleRef? stepFrom(Bible b, BibleRef c, int steps, int chapters) {
    final last = b.chapterCount(c.book);
    if (chapters != 0) {
      final ch = c.chapter + chapters;
      return ch >= 1 && ch <= last ? BibleRef(book: c.book, chapter: ch, from: 1) : null;
    }
    var ch = c.chapter;
    var v = (steps > 0 ? (c.to ?? c.from ?? 0) : (c.from ?? 1)) + steps;
    while (v > b.verseCount(c.book, ch)) {
      v -= b.verseCount(c.book, ch);
      if (++ch > last) return null;
    }
    while (v < 1) {
      if (--ch < 1) return null;
      v += b.verseCount(c.book, ch);
    }
    return BibleRef(book: c.book, chapter: ch, from: v);
  }

  /// Whether [r] is within the passage on the screens.
  bool _onScreen(BibleRef r) {
    final s = onScreen?.call();
    if (s == null || s.book != r.book || s.chapter != r.chapter) return false;
    if (s.from == null) return true;
    final from = r.from ?? 0;
    return from >= s.from! && from <= (s.to ?? s.from!);
  }

  /// The verse a finished [phrase] quotes or paraphrases, when one stands out; null when unsure.
  /// [meaning]: also verses close in meaning (paraphrases), not only the verse's own words.
  static DetectedVerse? phraseVerse(Bible b, String phrase, {bool meaning = true}) {
    final said = phrase.trim();
    if (said.isEmpty) return null;
    // Close in meaning, weighed by what was said (a short line from a long verse still counts).
    final r = meaning ? ScriptureMatcher.of(b).rank(said, limit: 3, focus: 0.7, floor: 0.5) : const <VerseCandidate>[];
    if (r.isNotEmpty) {
      final top = r.first;
      final clear = r.length < 2 || top.confidence - r[1].confidence >= 0.1;
      if (top.confidence >= 0.78 && clear) {
        return DetectedVerse(top.ref, how: top.tier == MatchTier.quote ? 'quote' : 'phrase', heard: said, confidence: top.confidence, text: top.text);
      }
    }
    // The exact words of one verse, too common to weigh ("the Lord is my shepherd").
    var plain = Bible.plain(said).split(' ').where((w) => w.isNotEmpty).toList();
    if (plain.length > 14) plain = plain.sublist(plain.length - 14);
    if (plain.length < 5) return null;
    // Every 5-word stretch that has two words that carry meaning ("and he said the lord is" has one).
    final grams = <String>[
      for (var at = 0; at + 5 <= plain.length; at++)
        if (ScriptureMatcher.words(plain.sublist(at, at + 5).join(' ')).length >= 2) plain.sublist(at, at + 5).join(' '),
    ];
    if (grams.isEmpty) return null;
    // The verse with the most of them holds the longest stretch of what was said.
    final count = <String, (BibleRef, int)>{};
    for (final e in b.phraseHits(grams).entries) {
      if (e.value.length > 5) continue; // too common to say which verse
      for (final r in e.value) {
        final had = count[r.label];
        count[r.label] = (r, (had?.$2 ?? 0) + 1);
      }
    }
    if (count.isEmpty) return null;
    final ranked = count.values.toList()..sort((x, y) => y.$2.compareTo(x.$2));
    if (ranked.length > 1 && ranked[1].$2 == ranked.first.$2) return null; // two verses say it: unsure
    final ref = ranked.first.$1;
    final v = b.verses(ref);
    return DetectedVerse(ref, how: 'quote', heard: said, confidence: 0.9, text: v.isEmpty ? '' : v.first.$2);
  }

  void _offer(DetectedVerse v) {
    final key = v.ref.label;
    final now = DateTime.now().millisecondsSinceEpoch;
    _recent.removeWhere((_, t) => now - t > 90000);
    if (_recent.containsKey(key)) return;
    _recent[key] = now;
    suggestions.insert(0, v);
    if (suggestions.length > 8) suggestions.removeRange(8, suggestions.length);
    onSuggestion?.call(v);
  }

  /// Everything heard since listening started (for the AI sermon summary and passage help).
  String get transcript => _transcript.toString().trim();
  void clearTranscript() {
    _transcript.clear();
    lines.clear();
    partial.value = '';
  }

  void clear() {
    asks.clear();
    suggestions.clear();
    candidates.clear();
    songCandidates.clear();
    spoken.clear();
    _recentWords.clear();
    best.value = null;
    bestFinal.value = false;
    _recent.clear();
    _finalText = '';
    heard.value = '';
  }

  @override
  void onClose() {
    stop();
    super.onClose();
  }
}

/// One finished phrase of the live transcript.
class TranscriptLine {
  const TranscriptLine(this.at, this.text);

  final DateTime at;
  final String text;
}
