import 'dart:math' as math;
import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../data/bible.dart';

/// Settings for listening to the sermon (Live scripture setup): input gain, offline speech, falling
/// back to the computer when the internet drops, the church's own words, sound-alike fixes, and
/// how verses found in speech are handled.
class SpeechSettings extends GetxController {
  static SpeechSettings get to => Get.isRegistered<SpeechSettings>() ? Get.find() : Get.put(SpeechSettings(), permanent: true);

  static final _box = GetStorage();

  /// Input gain in dB (-12 … +24): a quiet sound-desk feed or a distant microphone made louder.
  final RxDouble gainDb = ((_box.read<num>('speech_gain_db') ?? 0).toDouble()).obs;

  /// The computer's own recognition stays on the computer (Mac: Apple's on-device model, offline).
  final RxBool onDevice = (_box.read<bool>('speech_on_device') ?? true).obs;

  /// Deepgram cannot be reached: listen with the computer's own recognition until it can.
  final RxBool fallback = (_box.read<bool>('speech_fallback') ?? true).obs;

  /// "John 3:16 in the NIV", "the Amplified says": the screens switch to that version.
  final RxBool autoVersion = (_box.read<bool>('speech_auto_version') ?? true).obs;

  /// Verses found by meaning (paraphrases, half-remembered lines), not only word for word.
  final RxBool paraphrase = (_box.read<bool>('speech_paraphrase') ?? true).obs;

  /// Spoken references go straight to the screens (Auto-live), kept between services.
  final RxBool autoLive = (_box.read<bool>('speech_auto_live') ?? true).obs;

  /// The Bible panel follows the screens: each verse that goes live (found by listening, or put up
  /// any other way) is opened, scrolled to and highlighted there.
  final RxBool bibleFollow = (_box.read<bool>('speech_bible_follow') ?? true).obs;

  /// The church's own words (pastor's name, church name, local words) the recogniser should expect.
  final RxList<String> words = <String>[...(_box.read<List>('speech_words') ?? const []).map((e) => '$e')].obs;

  /// What the recogniser hears → what was meant ("jon" → "John", "filipians" → "Philippians").
  final RxMap<String, String> fixes = <String, String>{
    for (final e in ((_box.read<Map>('speech_fixes') ?? const {}).entries)) '${e.key}': '${e.value}',
  }.obs;

  @override
  void onInit() {
    super.onInit();
    // Auto-live is also toggled straight on the Rx (Live detection chip): keep it.
    ever<bool>(autoLive, (v) => _box.write('speech_auto_live', v));
  }

  void setGain(double v) {
    gainDb.value = v.clamp(-12.0, 24.0);
    _box.write('speech_gain_db', gainDb.value);
  }

  void setOnDevice(bool v) {
    onDevice.value = v;
    _box.write('speech_on_device', v);
  }

  void setFallback(bool v) {
    fallback.value = v;
    _box.write('speech_fallback', v);
  }

  void setAutoVersion(bool v) {
    autoVersion.value = v;
    _box.write('speech_auto_version', v);
  }

  void setParaphrase(bool v) {
    paraphrase.value = v;
    _box.write('speech_paraphrase', v);
  }

  void setBibleFollow(bool v) {
    bibleFollow.value = v;
    _box.write('speech_bible_follow', v);
  }

  void setAutoLive(bool v) {
    autoLive.value = v;
    _box.write('speech_auto_live', v);
  }

  /// "Pastor Adeyemi, Expression Church, Ebenezer" → the words, one each.
  void setWords(String text) {
    words.assignAll(parseWords(text));
    _box.write('speech_words', words.toList());
  }

  /// "jon = John" lines (or "jon → John", "jon: John").
  void setFixes(String text) {
    fixes.assignAll(parseFixes(text));
    _box.write('speech_fixes', Map<String, String>.of(fixes));
  }

  String get wordsText => words.join(', ');
  String get fixesText => fixes.entries.map((e) => '${e.key} = ${e.value}').join('\n');

  static List<String> parseWords(String text) {
    final out = <String>[];
    for (final w in text.split(RegExp(r'[,;\n]'))) {
      final t = w.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (t.isNotEmpty && !out.any((o) => o.toLowerCase() == t.toLowerCase())) out.add(t);
    }
    return out.take(60).toList();
  }

  static Map<String, String> parseFixes(String text) {
    final out = <String, String>{};
    for (final line in text.split('\n')) {
      final m = RegExp(r'^\s*(.+?)\s*(?:=>|->|→|=|:)\s*(.+?)\s*$').firstMatch(line);
      if (m == null) continue;
      final from = m[1]!.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (from.isNotEmpty && m[2]!.isNotEmpty) out[from] = m[2]!;
    }
    return out;
  }

  /// [text] with the sound-alike fixes made, whole words only, any case.
  static String applyFixes(String text, Map<String, String> fixes) {
    if (fixes.isEmpty || text.isEmpty) return text;
    var out = text;
    // Longer phrases first, so "first john" wins over "john".
    final keys = fixes.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final k in keys) {
      out = out.replaceAll(RegExp('(?<![A-Za-z0-9\'])${RegExp.escape(k)}(?![A-Za-z0-9\'])', caseSensitive: false), fixes[k]!);
    }
    return out;
  }

  String fix(String text) => applyFixes(text, fixes);

  /// Words to boost in the recogniser: the books of the Bible, "chapter" and "verse", the Bible
  /// versions, then the church's own words. Deepgram allows about 500 tokens of these.
  List<String> boostWords({List<String> versions = const []}) {
    final books = [for (final b in BibleBooks.names) b.replaceFirst(RegExp(r'^\d '), ''), 'Psalm'];
    final out = <String>[...books, 'chapter', 'verse', ...versions, ...words];
    final seen = <String>{};
    return [for (final w in out) if (w.trim().isNotEmpty && seen.add(w.toLowerCase())) w].take(140).toList();
  }

  /// 16-bit little-endian samples made [db] louder (or quieter), clipped at full scale.
  static Uint8List applyGain(Uint8List pcm, double db) {
    if (db.abs() < 0.05) return pcm;
    final g = math.pow(10, db / 20).toDouble();
    final out = Uint8List.fromList(pcm);
    final d = ByteData.sublistView(out);
    for (var i = 0; i + 1 < out.length; i += 2) {
      final s = (d.getInt16(i, Endian.little) * g).round().clamp(-32768, 32767);
      d.setInt16(i, s, Endian.little);
    }
    return out;
  }

  /// A Bible version named in [phrase] the way a preacher does ("in the NIV", "the Amplified says",
  /// "from the New King James", "NLT puts it this way"): its abbreviation from [versions]
  /// (abbreviation, full name), or null.
  static String? versionCue(String phrase, List<(String, String)> versions) {
    final t = ' ${phrase.toLowerCase().replaceAll(RegExp(r"[^a-z0-9 ]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim()} ';
    if (t.trim().isEmpty) return null;
    for (final (abbr, name) in versions) {
      final a = abbr.toLowerCase();
      // "n i v" said letter by letter, or "niv".
      final spelled = a.split('').join(' ');
      final full = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final short = full.replaceAll(RegExp(r' (version|translation|bible)$'), '');
      final names = <String>{
        if (a.length >= 2) a,
        if (a.length >= 2 && a.length <= 5) spelled,
        if (full.length >= 6) full,
        if (short.length >= 6) short,
        // "the amplified" for "Amplified Bible".
        if (short.split(' ').length > 1 && short.split(' ').first.length >= 7) short.split(' ').first,
      };
      for (final n in names) {
        final x = RegExp.escape(n);
        final cue = RegExp(
          '(?: (?:in|from|reading from|read from|according to|switch to|change to)(?: the)? $x(?: version| translation| bible)? )'
          '|(?: (?:the )?$x(?: version| translation| bible)? (?:says|said|puts it|renders|reads|translates|has it|rendering) )',
        );
        if (cue.hasMatch(t)) return abbr;
      }
    }
    return null;
  }
}
