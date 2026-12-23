import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../core/storage.dart';
import 'crash_log.dart';

/// A Whisper model that can be downloaded (whisper.cpp's ggml files on Hugging Face).
class WhisperModel {
  const WhisperModel(this.id, this.label, this.mb);

  final String id; // 'base.en' → ggml-base.en.bin
  final String label;
  final int mb;

  String get file => 'ggml-$id.bin';
  Uri get url => Uri.parse('https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$file');
}

/// Offline transcription with Whisper (whisper.cpp), on Mac and Windows: no internet and no account.
///
/// SoleXpro starts whisper.cpp's small local server (whisper-server) with the chosen model, records the
/// microphone, and sends it the sentence being spoken about once a second: the words come back as the
/// phrase so far, then as a finished phrase when the speaker pauses.
///
/// Where things are:
///  - The Whisper folder: SoleXpro's support folder › whisper. Models are downloaded there.
///  - whisper-server: on a Mac from Homebrew (`brew install whisper-cpp`), on Windows unzipped into the
///    Whisper folder from the whisper.cpp releases (whisper-bin-x64.zip). Or any path in Settings.
class WhisperEngine {
  WhisperEngine._();

  static const models = [
    WhisperModel('base.en', 'English, fast (recommended)', 142),
    WhisperModel('small.en', 'English, more accurate (needs a recent computer)', 466),
    WhisperModel('tiny.en', 'English, smallest (older computers)', 75),
    WhisperModel('base', 'Several languages, fast', 142),
    WhisperModel('small', 'Several languages, more accurate', 466),
  ];

  static String? _folder;

  /// The Whisper folder (created when first asked for).
  static Future<String> folder() async {
    if (_folder != null) return _folder!;
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}whisper');
    await d.create(recursive: true);
    return _folder = d.path;
  }

  /// whisper-server on this computer, or null.
  static Future<String?> findServer() async {
    final set = Store.whisperServer;
    if (set.isNotEmpty && File(set).existsSync()) return set;
    final dir = await folder();
    final exe = Platform.isWindows ? 'whisper-server.exe' : 'whisper-server';
    final candidates = <String>[
      if (Platform.isMacOS) ...['/opt/homebrew/bin/whisper-server', '/usr/local/bin/whisper-server'],
      if (Platform.isLinux) ...['/usr/local/bin/whisper-server', '/usr/bin/whisper-server'],
      '$dir${Platform.pathSeparator}$exe',
      // Next to SoleXpro itself (an installer can put it there).
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}whisper${Platform.pathSeparator}$exe',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    // Unzipped with its own folder inside the Whisper folder (Release\, bin\, whisper-bin-x64\…).
    try {
      await for (final e in Directory(dir).list(recursive: true, followLinks: false)) {
        if (e is File && e.path.split(Platform.pathSeparator).last.toLowerCase() == exe) return e.path;
      }
    } catch (_) {}
    return null;
  }

  /// The model file to use, or null when none is downloaded.
  static Future<String?> findModel() async {
    final set = Store.whisperModel;
    if (set.isNotEmpty && File(set).existsSync()) return set;
    final dir = await folder();
    for (final m in models) {
      final f = File('$dir${Platform.pathSeparator}${m.file}');
      if (f.existsSync()) return f.path;
    }
    try {
      await for (final e in Directory(dir).list()) {
        if (e is File && e.path.endsWith('.bin') && e.lengthSync() > 10 * 1024 * 1024) return e.path;
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> hasModel(WhisperModel m) async => File('${await folder()}${Platform.pathSeparator}${m.file}').existsSync();

  /// Downloads [m] into the Whisper folder; [progress] 0–1. Returns the file's path.
  static Future<String> download(WhisperModel m, {void Function(double p)? progress, bool Function()? cancelled}) async {
    final dir = await folder();
    final dest = File('$dir${Platform.pathSeparator}${m.file}');
    final part = File('${dest.path}.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(m.url);
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('The download answered ${res.statusCode}');
      final total = res.contentLength > 0 ? res.contentLength : m.mb * 1024 * 1024;
      final sink = part.openWrite();
      var got = 0;
      try {
        await for (final chunk in res) {
          if (cancelled?.call() == true) throw const HttpException('Cancelled');
          sink.add(chunk);
          got += chunk.length;
          progress?.call((got / total).clamp(0.0, 1.0));
        }
      } finally {
        await sink.close();
      }
      if (got < 1024 * 1024) throw const HttpException('The download was cut short');
      if (dest.existsSync()) dest.deleteSync();
      await part.rename(dest.path);
      return dest.path;
    } catch (_) {
      try {
        if (part.existsSync()) part.deleteSync();
      } catch (_) {}
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  // ---- The local server: started once, kept running while SoleXpro is open (loading a model takes a while).
  static Process? _server;
  static int _port = 0;
  static String _serverKey = '';

  static Future<int> _freePort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final p = s.port;
    await s.close();
    return p;
  }

  /// Starts whisper-server (or keeps the one running) and returns its port.
  static Future<int> ensureServer({required String server, required String model, required String language}) async {
    final key = '$server|$model|$language';
    if (_server != null && _serverKey == key) return _port;
    await shutdown();
    _port = await _freePort();
    final threads = math.max(2, math.min(8, Platform.numberOfProcessors - 1));
    final args = ['-m', model, '--host', '127.0.0.1', '--port', '$_port', '-t', '$threads', '-l', language.split('-').first];
    CrashLog.note('Whisper: starting ${server.split(Platform.pathSeparator).last} with ${model.split(Platform.pathSeparator).last}');
    final p = await Process.start(server, args, workingDirectory: File(server).parent.path);
    _server = p;
    _serverKey = key;
    final log = StringBuffer();
    p.stderr.transform(utf8.decoder).listen((s) {
      if (log.length < 4000) log.write(s);
    });
    p.stdout.drain<void>();
    var exited = false;
    p.exitCode.then((code) {
      exited = true;
      if (identical(_server, p)) _server = null;
      CrashLog.note('Whisper server stopped ($code)');
    });
    // Wait until it answers (the model loads first).
    final until = DateTime.now().add(const Duration(seconds: 60));
    while (DateTime.now().isBefore(until)) {
      if (exited) {
        final why = log.toString().trim().split('\n').where((l) => l.trim().isNotEmpty).toList();
        throw Exception('Whisper stopped while starting${why.isEmpty ? '' : ': ${why.last.trim()}'}');
      }
      try {
        // /health answers 503 while the model loads, 200 when ready (older versions: no /health, 404).
        final c = HttpClient()..connectionTimeout = const Duration(milliseconds: 500);
        final r = await (await c.getUrl(Uri.parse('http://127.0.0.1:$_port/health'))).close();
        await r.drain<void>();
        c.close(force: true);
        if (r.statusCode != 503) return _port;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    await shutdown();
    throw Exception('Whisper took too long to start. Try a smaller model.');
  }

  static Future<void> shutdown() async {
    final p = _server;
    _server = null;
    _serverKey = '';
    if (p == null) return;
    p.kill();
    try {
      await p.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      p.kill(ProcessSignal.sigkill);
    }
  }

  /// Sends 16 kHz mono 16-bit [pcm] and returns the words.
  static Future<String> transcribe(int port, Uint8List pcm) async {
    final wav = wavOf(pcm);
    const boundary = '----solexpro-whisper';
    final body = BytesBuilder()
      ..add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="file"; filename="speech.wav"\r\nContent-Type: audio/wav\r\n\r\n'))
      ..add(wav)
      ..add(utf8.encode('\r\n'));
    for (final f in const {'temperature': '0.0', 'temperature_inc': '0.0', 'response_format': 'json'}.entries) {
      body.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="${f.key}"\r\n\r\n${f.value}\r\n'));
    }
    body.add(utf8.encode('--$boundary--\r\n'));
    final bytes = body.takeBytes();
    final c = HttpClient();
    try {
      final req = await c.postUrl(Uri.parse('http://127.0.0.1:$port/inference'));
      req.headers.contentType = ContentType('multipart', 'form-data', parameters: {'boundary': boundary});
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw HttpException('Whisper answered ${res.statusCode}');
      final j = jsonDecode(text);
      return clean(j is Map ? '${j['text'] ?? ''}' : '');
    } finally {
      c.close(force: true);
    }
  }

  /// Whisper's notes ("[BLANK_AUDIO]", "(music)", "♪") and the lines it invents for silence go.
  static String clean(String s) {
    var t = s.replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)|♪+|\*[^*]*\*'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    const invented = {'thank you.', 'thanks for watching!', 'thank you for watching.', 'you', '.', 'bye.'};
    if (invented.contains(t.toLowerCase())) t = '';
    return t;
  }

  /// A WAV file around 16 kHz mono 16-bit samples.
  static Uint8List wavOf(Uint8List pcm) {
    final h = ByteData(44);
    void str(int at, String s) {
      for (var i = 0; i < s.length; i++) {
        h.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little); // PCM
    h.setUint16(22, 1, Endian.little); // mono
    h.setUint32(24, 16000, Endian.little);
    h.setUint32(28, 32000, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    return (BytesBuilder()
          ..add(h.buffer.asUint8List())
          ..add(pcm))
        .takeBytes();
  }

  /// Loudness of 16-bit samples, 0–1 (root mean square).
  static double rms(Uint8List pcm) {
    final d = ByteData.sublistView(pcm);
    final n = pcm.length ~/ 2;
    if (n == 0) return 0;
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final s = d.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    return math.sqrt(sum / n);
  }
}

/// Listens with Whisper: the same shape as DeepgramTranscriber, so VerseListener uses either.
class WhisperTranscriber {
  WhisperTranscriber({required this.onWords, required this.onError, this.onLevel, this.onClosed, this.onStatus});

  final void Function(String words, bool isFinal) onWords;
  final void Function(String message) onError;
  final void Function(double level)? onLevel;
  final void Function()? onClosed;

  /// "Starting Whisper…", "" when listening.
  final void Function(String status)? onStatus;

  static const _bytesPerSecond = 32000;

  final AudioRecorder _rec = AudioRecorder();
  StreamSubscription<Uint8List>? _audio;
  Timer? _tick;
  int _port = 0;
  bool _stopping = false;
  bool _busy = false;

  /// The phrase being spoken (from just before the first loud moment).
  final BytesBuilder _phrase = BytesBuilder(copy: false);
  /// The last half second, so a phrase starts a little before the voice does.
  final List<Uint8List> _lead = [];
  int _leadBytes = 0;
  bool _speaking = false;
  int _quietMs = 0;
  double _floor = 0.01;
  int _sentBytes = 0;

  Future<bool> start({String language = 'en', String deviceId = ''}) async {
    _stopping = false;
    final server = await WhisperEngine.findServer();
    if (server == null) {
      onError(Platform.isMacOS
          ? 'Whisper is not installed. In Terminal run: brew install whisper-cpp — or choose whisper-server in Settings › Transcription.'
          : 'Whisper is not installed. Unzip whisper-bin-x64.zip from the whisper.cpp releases into the Whisper folder (Settings › Transcription).');
      return false;
    }
    final model = await WhisperEngine.findModel();
    if (model == null) {
      onError('Download a Whisper model first (Settings › Transcription).');
      return false;
    }
    if (!await _rec.hasPermission()) {
      onError(Platform.isWindows
          ? 'SoleXpro may not use the microphone. Allow it in Windows Settings › Privacy & security › Microphone.'
          : 'SoleXpro may not use the microphone. Allow it in System Settings › Privacy & Security › Microphone.');
      return false;
    }
    try {
      onStatus?.call('Starting Whisper…');
      _port = await WhisperEngine.ensureServer(server: server, model: model, language: language == 'multi' ? 'auto' : language);
    } catch (e) {
      onStatus?.call('');
      onError('$e'.replaceFirst('Exception: ', ''));
      return false;
    }
    if (_stopping) return false;
    InputDevice? device;
    if (deviceId.isNotEmpty) {
      try {
        for (final d in await _rec.listInputDevices()) {
          if (d.id == deviceId) device = d;
        }
      } catch (_) {}
    }
    CrashLog.note('Microphone start (Whisper), device ${device?.id ?? 'default'}');
    final stream = await _rec.startStream(RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1, device: device));
    _audio = stream.listen(_onAudio);
    _tick = Timer.periodic(const Duration(milliseconds: 900), (_) => _step());
    onStatus?.call('');
    return true;
  }

  void _onAudio(Uint8List chunk) {
    final level = WhisperEngine.rms(chunk);
    onLevel?.call((level * 6).clamp(0.0, 1.0));
    // The quiet level of the room rises slowly and falls quickly; speech is well above it.
    _floor = level < _floor ? level : _floor + (level - _floor) * 0.002;
    final loud = level > math.max(0.012, _floor * 3);
    final ms = chunk.length * 1000 ~/ _bytesPerSecond;
    if (!_speaking) {
      _lead.add(chunk);
      _leadBytes += chunk.length;
      while (_leadBytes > _bytesPerSecond ~/ 2 && _lead.isNotEmpty) {
        _leadBytes -= _lead.removeAt(0).length;
      }
      if (loud) {
        _speaking = true;
        _quietMs = 0;
        for (final c in _lead) {
          _phrase.add(c);
        }
        _lead.clear();
        _leadBytes = 0;
      }
      return;
    }
    _phrase.add(chunk);
    _quietMs = loud ? 0 : _quietMs + ms;
  }

  /// About once a second: the phrase so far, or the finished phrase after a pause (or after 14 seconds).
  Future<void> _step() async {
    if (_busy || _stopping || !_speaking) return;
    final len = _phrase.length;
    final finished = _quietMs >= 700 || len >= 14 * _bytesPerSecond;
    if (!finished && (len < _bytesPerSecond || len - _sentBytes < _bytesPerSecond ~/ 2)) return;
    final pcm = finished ? _phrase.takeBytes() : _phrase.toBytes();
    if (finished) {
      _speaking = false;
      _quietMs = 0;
      _sentBytes = 0;
    } else {
      _sentBytes = len;
    }
    _busy = true;
    try {
      final words = await WhisperEngine.transcribe(_port, pcm);
      if (_stopping) return;
      if (words.isNotEmpty || finished) onWords(words, finished);
    } catch (e) {
      CrashLog.note('Whisper: $e');
      if (!_stopping && WhisperEngine._server == null) {
        onError('Whisper stopped. Listening again…');
        onClosed?.call();
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> stop() async {
    _stopping = true;
    _tick?.cancel();
    await _audio?.cancel();
    try {
      await _rec.stop();
    } catch (_) {}
    _phrase.clear();
    _speaking = false;
  }

  void dispose() {
    stop();
    _rec.dispose();
  }
}
