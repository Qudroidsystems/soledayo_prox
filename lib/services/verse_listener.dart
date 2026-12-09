import 'dart:async';

import 'package:get/get.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../data/bible.dart';
import '../data/verse_detector.dart';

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
  final RxBool available = false.obs;
  final RxString heard = ''.obs; // the last words, for the operator to see
  final RxnString error = RxnString();
  final RxList<DetectedVerse> suggestions = <DetectedVerse>[].obs;

  /// The live transcript: finished phrases with the time they were said, and the phrase being heard now.
  final RxList<TranscriptLine> lines = <TranscriptLine>[].obs;
  final RxString partial = ''.obs;

  /// Show each new suggestion in the slide grid straight away (never live).
  final RxBool autoPreview = false.obs;

  /// Scripture follows the sermon: each verse heard goes straight to the screen (live).
  final RxBool autoLive = false.obs;

  /// Called with the latest words heard (lyrics follow the singing).
  void Function(String words)? onWords;

  /// Called with each new suggestion (the presenter shows it when auto-preview is on).
  void Function(DetectedVerse v)? onSuggestion;

  /// The Bible to match read-aloud verses against.
  Bible? Function()? bible;

  bool _wanted = false;
  String _finalText = ''; // finished phrases of this session
  final StringBuffer _transcript = StringBuffer();
  BibleRef? _context;
  final Map<String, int> _recent = {}; // label → when suggested (to avoid repeats)
  DateTime _lastQuoteCheck = DateTime.fromMillisecondsSinceEpoch(0);

  Future<bool> _init() async {
    if (available.value) return true;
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

  Future<void> start() async {
    error.value = null;
    if (!await _init()) return;
    _wanted = true;
    await _listen();
  }

  Future<void> stop() async {
    _wanted = false;
    listening.value = false;
    try {
      await _speech.stop();
    } catch (_) {}
  }

  Future<void> toggle() => listening.value ? stop() : start();

  Future<void> _listen() async {
    if (!_wanted) return;
    try {
      await _speech.listen(
        onResult: _onResult,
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
    if (status == 'done' || status == 'notListening') {
      if (_wanted) {
        Future<void>.delayed(const Duration(milliseconds: 300), _listen);
      } else {
        listening.value = false;
      }
    }
  }

  void _onResult(SpeechRecognitionResult r) {
    final words = r.recognizedWords;
    final text = '$_finalText $words';
    if (r.finalResult) {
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
    if (!r.finalResult) partial.value = words;
    heard.value = _tail(text, 30);
    onWords?.call(_tail(text, 16));
    _detect(_tail(text, 30), finished: r.finalResult);
  }

  /// The last [n] words of [s].
  static String _tail(String s, int n) {
    final w = s.trim().split(RegExp(r'\s+'));
    return w.length <= n ? w.join(' ') : w.sublist(w.length - n).join(' ');
  }

  void _detect(String text, {required bool finished}) {
    for (final v in VerseDetector.references(text, context: _context)) {
      // "John three…" may still become "John three sixteen": wait for the end of the phrase.
      if (v.ref.from == null && !finished) continue;
      _context = v.ref;
      _offer(v);
    }
    // Matching against every verse takes a moment, so read-aloud verses are checked every 2 seconds.
    final now = DateTime.now();
    final b = bible?.call();
    if (b != null && now.difference(_lastQuoteCheck).inMilliseconds > 2000) {
      _lastQuoteCheck = now;
      for (final v in VerseDetector.quotes(b, text)) {
        _context = v.ref;
        _offer(v);
      }
    }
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
    suggestions.clear();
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
