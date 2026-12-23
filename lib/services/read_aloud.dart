import 'dart:async';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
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
    final v = voices.firstWhereOrNull((x) => x.key == voice.value) ?? voices.firstWhereOrNull((x) => x.locale.startsWith('en'));
    if (v != null) {
      await t.setVoice({'name': v.name, 'locale': v.locale, if (v.id.isNotEmpty) 'identifier': v.id});
    }
    await t.setSpeechRate(rate.value);
    await t.setPitch(pitch.value);
    await t.setVolume(1.0);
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
    await _tts!.speak('The Lord is my shepherd; I shall not want.');
    if (run == _run) speaking.value = false;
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
          await _tts!.speak(say);
          if (run != _run) break;
        }
      }
      first = false;
      final (spoken, map) = speakable(slide.text);
      _spoken = spoken;
      _map = map;
      _lastAuto = slide.text;
      await _tts!.speak(spoken);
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
    await _tts?.stop();
  }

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
