import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';
import 'crash_log.dart';
import 'speech_settings.dart';

/// Streams the microphone (or a sound-desk input) to Deepgram and gets the words back as they
/// are spoken: interim words first, then the finished phrase.
///
/// Needs a Deepgram API key (Settings › Transcription). Audio goes to Deepgram's servers only
/// while listening.
class DeepgramTranscriber {
  DeepgramTranscriber({required this.onWords, required this.onError, this.onLevel, this.onClosed, this.gainDb});

  /// Input gain in dB, read for every piece of audio (so the slider works while listening).
  final double Function()? gainDb;

  /// The phrase so far, and whether Deepgram has finished it.
  final void Function(String words, bool isFinal) onWords;
  final void Function(String message) onError;

  /// Input level, 0–1, about ten times a second.
  final void Function(double level)? onLevel;

  /// The connection ended without [stop] (network lost, key refused).
  final void Function()? onClosed;

  final AudioRecorder _rec = AudioRecorder();
  WebSocket? _ws;
  StreamSubscription<Uint8List>? _audio;
  StreamSubscription<Amplitude>? _amp;
  Timer? _keepAlive;
  bool _stopping = false;
  String _finished = ''; // finished pieces of the current utterance

  /// The inputs this computer offers (built-in microphone, USB interface, "Mic 2"…).
  static Future<List<InputDevice>> inputs() async {
    final r = AudioRecorder();
    try {
      return await r.listInputDevices();
    } catch (_) {
      return const [];
    } finally {
      r.dispose();
    }
  }

  /// [boost]: words to listen out for (Bible books, the church's own words): Nova-3 takes them as
  /// key terms, Nova-2 as keywords.
  static Uri url({required String model, required String language, List<String> boost = const []}) {
    final extra = StringBuffer();
    var tokens = 0;
    for (final w in boost) {
      final t = w.trim();
      if (t.isEmpty) continue;
      tokens += t.split(RegExp(r'\s+')).length * 2; // about two tokens a word; Deepgram allows 500
      if (tokens > 420) break;
      if (model.startsWith('nova-3')) {
        extra.write('&keyterm=${Uri.encodeQueryComponent(t)}');
      } else if (!t.contains(' ')) {
        extra.write('&keywords=${Uri.encodeQueryComponent(t)}:2');
      }
    }
    return Uri.parse(
      'wss://api.deepgram.com/v1/listen?model=${Uri.encodeComponent(model)}&language=${Uri.encodeComponent(language)}'
      '&encoding=linear16&sample_rate=16000&channels=1&interim_results=true&smart_format=true&punctuate=true&endpointing=300$extra',
    );
  }

  /// Whether the last [start] failed to reach Deepgram at all (no internet), rather than the key being refused.
  bool unreachable = false;

  Future<void> start({required String apiKey, String model = 'nova-3', String language = 'en', String deviceId = '', List<String> boost = const []}) async {
    unreachable = false;
    _stopping = false;
    if (apiKey.trim().isEmpty) {
      onError('Add your Deepgram API key in Settings › Transcription.');
      return;
    }
    if (!await _rec.hasPermission()) {
      onError('SoleXpro may not use the microphone. Allow it in System Settings › Privacy & Security › Microphone.');
      return;
    }
    try {
      _ws = await WebSocket.connect(url(model: model, language: language, boost: boost).toString(), headers: {'Authorization': 'Token ${apiKey.trim()}'})
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      final s = '$e';
      unreachable = !(s.contains('401') || s.contains('403'));
      onError(s.contains('401') || s.contains('403')
          ? 'Deepgram refused the API key. Check it in Settings › Transcription.'
          : 'Could not reach Deepgram: check the internet connection ($s).');
      return;
    }
    _ws!.listen(_onMessage, onDone: _onDone, onError: (Object e) => onError('Deepgram: $e'), cancelOnError: false);
    InputDevice? device;
    if (deviceId.isNotEmpty) {
      final all = await _rec.listInputDevices();
      for (final d in all) {
        if (d.id == deviceId) device = d;
      }
    }
    CrashLog.note('Microphone start (Deepgram), device ${device?.id ?? 'default'}');
    final stream = await _rec.startStream(RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1, device: device));
    _audio = stream.listen((chunk) {
      final ws = _ws;
      final g = gainDb?.call() ?? 0;
      if (ws != null && ws.readyState == WebSocket.open) ws.add(g.abs() < 0.05 ? chunk : SpeechSettings.applyGain(chunk, g));
    });
    if (onLevel != null) {
      _amp = _rec.onAmplitudeChanged(const Duration(milliseconds: 100)).listen((a) {
        // dBFS (-60 quiet … 0 loud) → 0–1.
        onLevel!(((a.current + (gainDb?.call() ?? 0) + 60) / 60).clamp(0.0, 1.0));
      });
    }
    // Deepgram closes a quiet connection after about 10 seconds without audio.
    _keepAlive = Timer.periodic(const Duration(seconds: 5), (_) {
      final ws = _ws;
      if (ws != null && ws.readyState == WebSocket.open) ws.add(jsonEncode({'type': 'KeepAlive'}));
    });
  }

  void _onMessage(dynamic data) {
    if (data is! String) return;
    final Map<String, dynamic> m;
    try {
      m = jsonDecode(data) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (m['type'] != 'Results') return;
    final alts = (m['channel'] as Map?)?['alternatives'] as List?;
    final text = alts == null || alts.isEmpty ? '' : '${(alts.first as Map)['transcript'] ?? ''}'.trim();
    final isFinal = m['is_final'] == true;
    final speechFinal = m['speech_final'] == true;
    if (isFinal) {
      if (text.isNotEmpty) _finished = '$_finished $text'.trim();
      if (speechFinal && _finished.isNotEmpty) {
        onWords(_finished, true);
        _finished = '';
      } else if (_finished.isNotEmpty) {
        onWords(_finished, false);
      }
    } else if (text.isNotEmpty) {
      onWords('$_finished $text'.trim(), false);
    }
  }

  void _onDone() {
    final code = _ws?.closeCode;
    _ws = null;
    if (_finished.isNotEmpty) {
      onWords(_finished, true);
      _finished = '';
    }
    if (!_stopping) {
      if (code == 1008 || code == 4001) onError('Deepgram refused the API key. Check it in Settings › Transcription.');
      onClosed?.call();
    }
  }

  Future<void> stop() async {
    _stopping = true;
    _keepAlive?.cancel();
    await _amp?.cancel();
    await _audio?.cancel();
    try {
      await _rec.stop();
    } catch (_) {}
    final ws = _ws;
    if (ws != null && ws.readyState == WebSocket.open) {
      ws.add(jsonEncode({'type': 'CloseStream'}));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await ws.close();
    }
    _ws = null;
  }

  void dispose() {
    stop();
    _rec.dispose();
  }

  /// A level from 16-bit samples (used in tests).
  static double levelOf(Uint8List pcm) {
    final d = ByteData.sublistView(pcm);
    var sum = 0.0;
    final n = pcm.length ~/ 2;
    for (var i = 0; i < n; i++) {
      final s = d.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    return n == 0 ? 0 : math.sqrt(sum / n);
  }
}
