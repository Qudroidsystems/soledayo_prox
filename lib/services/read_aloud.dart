import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import '../controllers/presenter.dart';
import '../core/storage.dart';
import '../data/bible.dart';
import '../data/models.dart';
import 'crash_log.dart';
import 'read_along.dart';

/// A voice the computer can read with.
class ReadVoice {
  const ReadVoice({required this.name, required this.locale, this.gender = '', this.quality = '', this.id = ''});

  final String name;
  final String locale;

  /// 'male', 'female' or '' when the computer does not say.
  final String gender;

  /// 'premium', 'enhanced' or 'default' (Mac).
  final String quality;
  final String id;

  String get key => '$name|$locale';

  String get label {
    final g = gender == 'male' ? 'Male' : gender == 'female' ? 'Female' : '';
    final q = quality == 'premium' ? 'Premium' : quality == 'enhanced' ? 'Enhanced' : '';
    return [name, if (g.isNotEmpty) g, _language(locale), if (q.isNotEmpty) q].join(' · ');
  }

  static String _language(String l) {
    const names = {'en-US': 'US English', 'en-GB': 'British English', 'en-AU': 'Australian English', 'en-IE': 'Irish English',
      'en-ZA': 'South African English', 'en-IN': 'Indian English', 'en-NG': 'Nigerian English', 'en-NZ': 'New Zealand English',
      'en-SC': 'Scottish English', 'fr-FR': 'French', 'es-ES': 'Spanish', 'pt-BR': 'Portuguese', 'de-DE': 'German', 'yo-NG': 'Yoruba'};
    return names[l] ?? l;
  }
}

/// A natural-sounding voice made in the cloud (Deepgram Aura-2, with the church's Deepgram key).
class CloudVoice {
  const CloudVoice(this.name, this.gender, this.accent, this.about);

  final String name;
  final String gender;
  final String accent;
  final String about;

  String get model => 'aura-2-${name.toLowerCase()}-en';
  String get key => 'cloud:$model';
  String get label => '$name · ${gender == 'male' ? 'Male' : 'Female'} · $accent · Natural';
}

/// A saved reader: a name the operator picks ("Male reader", "Pastor's voice") with its voice,
/// speed and pitch.
class Reader {
  const Reader({required this.name, required this.voice, this.rate = 0.47, this.pitch = 1.0, this.gender = ''});

  final String name;

  /// A computer voice's key ('name|locale') or a natural voice's ('cloud:aura-2-…').
  final String voice;
  final double rate;
  final double pitch;
  final String gender;

  bool get cloud => voice.startsWith('cloud:');

  Map<String, dynamic> toJson() => {'name': name, 'voice': voice, 'rate': rate, 'pitch': pitch, 'gender': gender};

  static Reader? fromJson(Object? m) {
    if (m is! Map || m['name'] == null || m['voice'] == null) return null;
    return Reader(
      name: '${m['name']}',
      voice: '${m['voice']}',
      rate: (m['rate'] as num?)?.toDouble() ?? 0.47,
      pitch: (m['pitch'] as num?)?.toDouble() ?? 1.0,
      gender: '${m['gender'] ?? ''}',
    );
  }
}

/// Reads the scripture (or any text) on the screens aloud with the computer's voices, and lights
/// the words up as they are read when "Highlight words" is on.
///
/// Mac: the system voices (Settings › Accessibility › Spoken Content › System voice › Manage voices
/// adds more, including the higher-quality "Enhanced" and "Premium" ones). Windows: its voices.
class ReadAloud extends GetxController {
  static ReadAloud get to => Get.isRegistered<ReadAloud>() ? Get.find() : Get.put(ReadAloud(), permanent: true);

  static final _box = GetStorage();

  /// Text to speech works on the Mac and Windows.
  static bool get supported => Platform.isMacOS || Platform.isWindows;

  final RxBool speaking = false.obs;
  final RxList<ReadVoice> voices = <ReadVoice>[].obs;
  final RxString voice = (_box.read<String>('tts_voice') ?? '').obs;
  final RxDouble rate = ((_box.read<num>('tts_rate') ?? 0.47).toDouble()).obs;
  final RxDouble pitch = ((_box.read<num>('tts_pitch') ?? 1.0).toDouble()).obs;

  /// Read each new scripture slide by itself when it goes live.
  final RxBool autoRead = (_box.read<bool>('tts_auto') ?? false).obs;

  /// Say the reference ("John chapter 3, verse 16") before the words.
  final RxBool sayReference = (_box.read<bool>('tts_reference') ?? true).obs;

  /// After a slide is read, go on to the next slide of the passage and read it too.
  final RxBool continueThrough = (_box.read<bool>('tts_continue') ?? true).obs;

  /// Loudness, 0–1.
  final RxDouble volume = ((_box.read<num>('tts_volume') ?? 1.0).toDouble()).obs;

  /// Responsive reading: verses take turns between the voice and [altVoice] (a male and a female
  /// voice, leader and congregation).
  final RxBool alternate = (_box.read<bool>('tts_alternate') ?? false).obs;
  final RxString altVoice = (_box.read<String>('tts_alt_voice') ?? '').obs;

  /// The saved readers, for one-click switching.
  final RxList<Reader> readers = <Reader>[
    for (final m in (jsonDecode(_box.read<String>('tts_readers') ?? '[]') as List)) ?Reader.fromJson(m),
  ].obs;

  /// Natural voices (cloud). Names from Deepgram's Aura-2 English catalogue.
  static const cloudVoices = [
    CloudVoice('Orion', 'male', 'American', 'Calm, clear narrator'),
    CloudVoice('Apollo', 'male', 'American', 'Confident, warm'),
    CloudVoice('Arcas', 'male', 'American', 'Natural, smooth'),
    CloudVoice('Aries', 'male', 'American', 'Warm, steady'),
    CloudVoice('Atlas', 'male', 'American', 'Mature, deep'),
    CloudVoice('Hermes', 'male', 'American', 'Expressive'),
    CloudVoice('Jupiter', 'male', 'American', 'Deep, authoritative'),
    CloudVoice('Draco', 'male', 'British', 'Warm British'),
    CloudVoice('Hyperion', 'male', 'Australian', 'Friendly'),
    CloudVoice('Thalia', 'female', 'American', 'Clear, bright'),
    CloudVoice('Andromeda', 'female', 'American', 'Gentle, calm'),
    CloudVoice('Helena', 'female', 'American', 'Caring, natural'),
    CloudVoice('Asteria', 'female', 'American', 'Clear, confident'),
    CloudVoice('Athena', 'female', 'American', 'Calm, mature'),
    CloudVoice('Hera', 'female', 'American', 'Smooth, warm'),
    CloudVoice('Amalthea', 'female', 'Filipino', 'Engaging'),
  ];

  /// Natural voices need the Deepgram key (Settings › Transcription) and the internet.
  static bool get cloudReady => Store.deepgramKey.trim().isNotEmpty;

  static CloudVoice? cloudVoice(String key) => cloudVoices.firstWhereOrNull((v) => v.key == key);

  /// A voice's name for the operator, computer or natural.
  String voiceLabel(String key) => cloudVoice(key)?.label ?? voices.firstWhereOrNull((v) => v.key == key)?.label ?? (key.isEmpty ? 'Default voice' : key.split('|').first);

  /// The voice's gender, when known.
  String genderOf(String key) => cloudVoice(key)?.gender ?? voices.firstWhereOrNull((v) => v.key == key)?.gender ?? '';

  Player? _player;
  Completer<void>? _playing;

  FlutterTts? _tts;
  bool _ready = false;
  int _run = 0; // each reading gets a number; Stop and a new reading end the old one
  List<int> _map = const []; // spoken word → word of the slide
  String _spoken = '';
  String _lastAuto = '';

  /// Starts the voices (and lists them).
  Future<bool> prepare() => _init();

  Future<bool> _init() async {
    if (_ready) return true;
    if (!supported) return false;
    try {
      final t = _tts = FlutterTts();
      await t.awaitSpeakCompletion(true);
      t.setProgressHandler((text, start, end, word) => _progress(start));
      await loadVoices();
      _defaultReaders();
      await _apply();
      _ready = true;
      return true;
    } catch (e) {
      CrashLog.note('Read aloud: $e');
      return false;
    }
  }

  /// Novelty voices that do not belong in church.
  static const _novelty = {
    'albert', 'bad news', 'bahh', 'bells', 'boing', 'bubbles', 'cellos', 'good news', 'jester', 'organ', 'superstar', 'trinoids',
    'whisper', 'wobble', 'zarvox', 'deranged', 'hysterical', 'pipe organ', 'princess', 'junior', 'ralph',
  };

  /// Windows and older Macs do not say male or female: the usual voices by name.
  static const _known = {
    'david': 'male', 'mark': 'male', 'george': 'male', 'james': 'male', 'richard': 'male', 'ravi': 'male', 'sean': 'male',
    'zira': 'female', 'hazel': 'female', 'susan': 'female', 'catherine': 'female', 'heera': 'female', 'linda': 'female', 'eva': 'female',
    'alex': 'male', 'daniel': 'male', 'fred': 'male', 'tom': 'male', 'oliver': 'male', 'arthur': 'male', 'aaron': 'male', 'evan': 'male',
    'nathan': 'male', 'reed': 'male', 'rocko': 'male', 'eddy': 'male', 'grandpa': 'male', 'rishi': 'male', 'lee': 'male',
    'samantha': 'female', 'victoria': 'female', 'karen': 'female', 'moira': 'female', 'tessa': 'female', 'fiona': 'female',
    'veena': 'female', 'allison': 'female', 'ava': 'female', 'kathy': 'female', 'kate': 'female', 'serena': 'female', 'nicky': 'female',
    'zoe': 'female', 'joelle': 'female', 'flo': 'female', 'grandma': 'female', 'sandy': 'female', 'shelley': 'female', 'martha': 'female',
  };

  Future<void> loadVoices() async {
    final t = _tts;
    if (t == null) return;
    final raw = await t.getVoices;
    final out = <ReadVoice>[];
    for (final v in (raw as List? ?? const [])) {
      if (v is! Map) continue;
      final name = '${v['name'] ?? ''}';
      final locale = '${v['locale'] ?? ''}'.replaceAll('_', '-');
      if (name.isEmpty || _novelty.contains(name.toLowerCase())) continue;
      var gender = '${v['gender'] ?? ''}';
      if (gender != 'male' && gender != 'female') gender = _known[name.toLowerCase().split(' ').first.replaceAll(RegExp(r'[^a-z]'), '')] ?? '';
      out.add(ReadVoice(name: name, locale: locale, gender: gender, quality: '${v['quality'] ?? ''}', id: '${v['identifier'] ?? ''}'));
    }
    // English first, then the better voices, then by name.
    int rank(ReadVoice v) => (v.locale.startsWith('en') ? 0 : 10) + (v.quality == 'premium' ? 0 : v.quality == 'enhanced' ? 1 : 2);
    out.sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : a.name.compareTo(b.name));
    voices.assignAll(out);
  }

  Future<void> _apply() async {
    final t = _tts;
    if (t == null) return;
    await _useVoice(voice.value);
    await t.setSpeechRate(rate.value);
    await t.setPitch(pitch.value);
    await t.setVolume(volume.value);
  }

  /// Sets the computer's voice to [key] (a natural voice key leaves the computer's voice as it is).
  Future<void> _useVoice(String key) async {
    final t = _tts;
    if (t == null || key.startsWith('cloud:')) return;
    final v = voices.firstWhereOrNull((x) => x.key == key) ?? voices.firstWhereOrNull((x) => x.locale.startsWith('en'));
    if (v != null) {
      await t.setVoice({'name': v.name, 'locale': v.locale, if (v.id.isNotEmpty) 'identifier': v.id});
    }
  }

  Future<void> setVoice(String key) async {
    voice.value = key;
    _box.write('tts_voice', key);
    await _apply();
  }

  Future<void> setRate(double v) async {
    rate.value = v;
    _box.write('tts_rate', v);
    await _apply();
  }

  Future<void> setPitch(double v) async {
    pitch.value = v;
    _box.write('tts_pitch', v);
    await _apply();
  }

  Future<void> setVolume(double v) async {
    volume.value = v.clamp(0.0, 1.0);
    _box.write('tts_volume', volume.value);
    await _tts?.setVolume(volume.value);
    await _player?.setVolume(volume.value * 100);
  }

  void setAlternate(bool v) {
    alternate.value = v;
    _box.write('tts_alternate', v);
    if (v && altVoice.value.isEmpty) {
      // A voice of the other gender, to take turns with.
      final other = genderOf(voice.value) == 'female' ? 'male' : 'female';
      final pick = voices.firstWhereOrNull((x) => x.locale.startsWith('en') && x.gender == other)?.key ??
          (cloudReady ? cloudVoices.firstWhere((c) => c.gender == other).key : '');
      if (pick.isNotEmpty) setAltVoice(pick);
    }
  }

  void setAltVoice(String key) {
    altVoice.value = key;
    _box.write('tts_alt_voice', key);
  }

  // ---- readers

  void _saveReaders() => _box.write('tts_readers', jsonEncode([for (final r in readers) r.toJson()]));

  /// Uses [r]'s voice, speed and pitch.
  Future<void> useReader(Reader r) async {
    rate.value = r.rate;
    pitch.value = r.pitch;
    _box.write('tts_rate', r.rate);
    _box.write('tts_pitch', r.pitch);
    await setVoice(r.voice);
  }

  /// Saves the voice, speed and pitch in use as a reader called [name] (replacing one of that name).
  void saveReader(String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    final r = Reader(name: n, voice: voice.value, rate: rate.value, pitch: pitch.value, gender: genderOf(voice.value));
    final i = readers.indexWhere((x) => x.name.toLowerCase() == n.toLowerCase());
    i < 0 ? readers.add(r) : readers[i] = r;
    _saveReaders();
  }

  void removeReader(Reader r) {
    readers.remove(r);
    _saveReaders();
  }

  /// The reader whose voice, speed and pitch are in use, if any.
  Reader? get currentReader =>
      readers.firstWhereOrNull((r) => r.voice == voice.value && (r.rate - rate.value).abs() < 0.01 && (r.pitch - pitch.value).abs() < 0.01);

  /// First time: readers for the best male and female voices this computer has (and natural ones
  /// when there is a Deepgram key), so the operator can switch with one click.
  void _defaultReaders() {
    if (readers.isNotEmpty || _box.read<bool>('tts_readers_made') == true) return;
    ReadVoice? best(String g) {
      final l = voices.where((v) => v.locale.startsWith('en') && v.gender == g).toList();
      return l.firstWhereOrNull((v) => v.quality == 'premium') ?? l.firstWhereOrNull((v) => v.quality == 'enhanced') ?? l.firstOrNull;
    }

    final m = best('male'), f = best('female');
    if (m != null) readers.add(Reader(name: 'Male reader', voice: m.key, gender: 'male'));
    if (f != null) readers.add(Reader(name: 'Female reader', voice: f.key, gender: 'female'));
    if (m != null) readers.add(Reader(name: 'Deep male', voice: m.key, rate: 0.42, pitch: 0.85, gender: 'male'));
    if (f != null) readers.add(Reader(name: 'Soft female', voice: f.key, rate: 0.43, pitch: 1.05, gender: 'female'));
    readers.add(const Reader(name: 'Natural male', voice: 'cloud:aura-2-orion-en', gender: 'male'));
    readers.add(const Reader(name: 'Natural female', voice: 'cloud:aura-2-thalia-en', gender: 'female'));
    _box.write('tts_readers_made', true);
    _saveReaders();
  }

  void setAutoRead(bool v) {
    autoRead.value = v;
    _box.write('tts_auto', v);
  }

  void setSayReference(bool v) {
    sayReference.value = v;
    _box.write('tts_reference', v);
  }

  void setContinue(bool v) {
    continueThrough.value = v;
    _box.write('tts_continue', v);
  }

  /// Says a few words with [key]'s voice, to hear it.
  Future<void> sample(String key) async {
    if (!await _init()) return;
    await stop();
    await setVoice(key);
    final run = ++_run;
    speaking.value = true;
    await _say(key, 'The Lord is my shepherd; I shall not want.', run);
    if (run == _run) speaking.value = false;
  }

  /// Speaks [text] with [key]'s voice (computer or natural); returns when it has been said or stopped.
  Future<void> _say(String key, String text, int run) async {
    if (text.trim().isEmpty || run != _run) return;
    if (key.startsWith('cloud:')) {
      if (await _sayCloud(key.substring(6), text, run)) return;
      if (run != _run) return;
      // No internet or no key: the computer's voice of the same gender instead.
      final g = genderOf(key);
      final fallback = voices.firstWhereOrNull((v) => v.locale.startsWith('en') && v.gender == g)?.key ?? '';
      await _useVoice(fallback);
    } else {
      await _useVoice(key);
    }
    if (run != _run) return;
    await _tts!.speak(text);
  }

  /// Natural voice: the words made into speech by Deepgram (kept on disk, so a verse read twice is
  /// made once), played here. False when it could not be made.
  Future<bool> _sayCloud(String model, String text, int run) async {
    final file = await cloudAudio(model, text);
    if (file == null || run != _run) return file != null;
    try {
      final pl = _player ??= Player();
      await pl.setVolume(volume.value * 100);
      await pl.setRate((rate.value / 0.47).clamp(0.6, 1.6));
      final done = _playing = Completer<void>();
      final subs = <StreamSubscription<dynamic>>[
        pl.stream.completed.listen((c) {
          if (c && !done.isCompleted) done.complete();
        }),
        // Words light up in step with the voice: how far through the audio, how far through the words.
        pl.stream.position.listen((pos) {
          final d = pl.state.duration.inMilliseconds;
          if (d > 0 && _spoken.isNotEmpty) _progress((pos.inMilliseconds / d * _spoken.length).round());
        }),
        pl.stream.error.listen((e) {
          CrashLog.note('Read aloud (natural voice): $e');
          if (!done.isCompleted) done.complete();
        }),
      ];
      await pl.open(Media(Uri.file(file).toString()));
      await done.future.timeout(Duration(seconds: 20 + text.length ~/ 8), onTimeout: () {});
      for (final s in subs) {
        await s.cancel();
      }
      return true;
    } catch (e) {
      CrashLog.note('Read aloud (natural voice): $e');
      return false;
    }
  }

  /// The speech for [text] in [model]'s voice, as an MP3 file; null without a key or internet.
  static Future<String?> cloudAudio(String model, String text) async {
    final key = Store.deepgramKey.trim();
    if (key.isEmpty) return null;
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/solexpro_voices');
      if (!await dir.exists()) await dir.create(recursive: true);
      final name = sha1.convert(utf8.encode('$model|$text')).toString();
      final f = File('${dir.path}/$name.mp3');
      if (await f.exists() && await f.length() > 0) return f.path;
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.postUrl(Uri.parse('https://api.deepgram.com/v1/speak?model=${Uri.encodeQueryComponent(model)}&encoding=mp3'));
        req.headers.set('Authorization', 'Token $key');
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({'text': text.length > 1900 ? text.substring(0, 1900) : text}));
        final res = await req.close().timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) {
          CrashLog.note('Read aloud: Deepgram answered ${res.statusCode}');
          await res.drain<void>();
          return null;
        }
        final sink = f.openWrite();
        await res.pipe(sink);
        return f.path;
      } finally {
        client.close();
      }
    } catch (e) {
      CrashLog.note('Read aloud: natural voice unavailable ($e)');
      return null;
    }
  }

  /// A slide's words in verses: a new verse starts at a line that begins with its number. Each part
  /// with how many of the slide's words come before it.
  static List<(String, int)> verseParts(String text) {
    final parts = <(String, int)>[];
    final cur = <String>[];
    var start = 0, n = 0;
    for (final line in text.split('\n')) {
      final words = ReadAlong.tokens(line);
      if (cur.isNotEmpty && words.isNotEmpty && RegExp(r'^\d{1,3}$').hasMatch(words.first)) {
        parts.add((cur.join('\n'), start));
        cur.clear();
        start = n;
      }
      cur.add(line);
      n += words.length;
    }
    if (cur.any((l) => l.trim().isNotEmpty)) parts.add((cur.join('\n'), start));
    return parts;
  }

  /// "John 3:16–18" → "John chapter 3, verses 16 to 18"; "1 Corinthians" → "First Corinthians".
  static String spokenReference(String label) {
    final r = BibleRef.parse(label.replaceAll(RegExp(r'\s*\(.*\)$'), ''));
    if (r == null) return label;
    final book = r.bookName.replaceFirst(RegExp(r'^1 '), 'First ').replaceFirst(RegExp(r'^2 '), 'Second ').replaceFirst(RegExp(r'^3 '), 'Third ');
    final name = book == 'Psalms' ? 'Psalm' : book;
    if (r.from == null) return '$name chapter ${r.chapter}';
    if (r.to == null || r.to == r.from) return '$name chapter ${r.chapter}, verse ${r.from}';
    return '$name chapter ${r.chapter}, verses ${r.from} to ${r.to}';
  }

  /// The words to say for a slide (verse numbers at the start of lines are left out), and for each
  /// spoken word, its place among the slide's words.
  static (String, List<int>) speakable(String text) {
    final slide = ReadAlong.tokens(text);
    final lineStart = <int>{};
    var n = 0;
    for (final line in text.split('\n')) {
      if (ReadAlong.tokens(line).isNotEmpty) lineStart.add(n);
      n += ReadAlong.tokens(line).length;
    }
    final words = <String>[];
    final map = <int>[];
    for (var i = 0; i < slide.length; i++) {
      if (lineStart.contains(i) && RegExp(r'^\d{1,3}$').hasMatch(slide[i])) continue; // a verse number
      words.add(slide[i]);
      map.add(i);
    }
    return (words.join(' '), map);
  }

  void _progress(int start) {
    if (_map.isEmpty || start < 0) return;
    // Which spoken word starts at [start]: count the spaces before it.
    final upto = start.clamp(0, _spoken.length);
    final i = ' '.allMatches(_spoken.substring(0, upto)).length;
    if (i >= _map.length) return;
    ReadAlong.to.followVoice(_map[i] + 1);
  }

  /// Reads the live slide (and, with [continueThrough], the rest of the passage).
  Future<void> readLive() async {
    if (!await _init()) return;
    final run = ++_run;
    await _tts!.stop();
    await _player?.stop();
    _turn = 0;
    final p = Presenter.to;
    speaking.value = true;
    var first = true;
    while (run == _run) {
      final slide = p.currentSlide;
      final item = p.liveItem.value;
      if (slide == null || slide.text.trim().isEmpty) break;
      if (sayReference.value && item?.kind == ScheduleKind.scripture) {
        // The reference once for the passage, then each slide's verse numbers as it goes on.
        final say = first ? spokenReference(slide.group) : (RegExp(r':(\d+)').firstMatch(slide.group) == null ? '' : 'Verse ${RegExp(r':(\d+)').firstMatch(slide.group)![1]}');
        if (say.isNotEmpty) {
          _map = const [];
          _spoken = '';
          await _say(voice.value, say, run);
          if (run != _run) break;
        }
      }
      first = false;
      _lastAuto = slide.text;
      // Responsive reading: verses take turns between the two voices; otherwise the slide at once.
      final parts = alternate.value && altVoice.value.isNotEmpty ? verseParts(slide.text) : [(slide.text, 0)];
      for (final (text, offset) in parts) {
        final (spoken, map) = speakable(text);
        _spoken = spoken;
        _map = [for (final i in map) i + offset];
        final key = alternate.value && altVoice.value.isNotEmpty && _turn.isOdd ? altVoice.value : voice.value;
        if (parts.length > 1 || alternate.value) _turn++;
        await _say(key, spoken, run);
        if (run != _run) break;
      }
      _map = const [];
      if (run != _run) break;
      // On through the passage: the next slide of the same item.
      if (!continueThrough.value || p.liveItem.value != item || item == null) break;
      final at = p.liveSlide.value;
      if (at < 0 || at + 1 >= p.liveSlides.length) break;
      p.goLive(item, at + 1, scheduleIndex: p.liveItemIndex.value >= 0 ? p.liveItemIndex.value : null);
      _lastAuto = p.currentSlide?.text ?? '';
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    if (run == _run) speaking.value = false;
  }

  Future<void> stop() async {
    _run++;
    _map = const [];
    speaking.value = false;
    final pl = _playing;
    if (pl != null && !pl.isCompleted) pl.complete();
    await _tts?.stop();
    await _player?.stop();
  }

  int _turn = 0; // responsive reading: whose turn

  /// Auto-read: a new scripture slide on the screens is read by itself.
  void watch() {
    final p = Presenter.to;
    ever(p.version, (_) {
      if (!autoRead.value || !supported) return;
      final s = p.currentSlide;
      if (s == null || p.liveItem.value?.kind != ScheduleKind.scripture) return;
      if (s.text == _lastAuto || s.text.trim().isEmpty) return;
      _lastAuto = s.text;
      // A moment for the slide to appear; a reading already going on through the passage is left alone.
      Timer(const Duration(milliseconds: 400), () {
        if (p.currentSlide?.text == s.text && !speaking.value) readLive();
      });
    });
  }
}
