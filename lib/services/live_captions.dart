import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'connect_hub.dart';
import 'hub_server.dart';
import 'feature_pages.dart';
import 'verse_listener.dart';

/// One finished phrase of the sermon, with its translations as they arrive.
class CaptionLine {
  CaptionLine(this.id, this.text, this.at);

  final int id;
  final String text;
  final DateTime at;

  /// Language name → the line in that language ("Yoruba" → "…").
  final Map<String, String> tr = {};

  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'at': at.millisecondsSinceEpoch, if (tr.isNotEmpty) 'tr': tr};
}

/// Live captions: what the preacher says, as subtitles on the main screen, on a livestream page (/captions)
/// and on phones following along (/follow), translated into the languages the church offers.
///
/// The words come from the live transcription (Live detection: the computer's own speech recognition or
/// Deepgram). Translations come from the church server's AI help, a few lines at a time.
class LiveCaptions extends GetxService {
  static LiveCaptions get to => Get.isRegistered<LiveCaptions>() ? Get.find() : Get.put(LiveCaptions(), permanent: true);

  /// Languages a church can offer (the AI help translates into any of them).
  static const choices = [
    'Yoruba', 'Igbo', 'Hausa', 'Nigerian Pidgin', 'French', 'Spanish', 'Portuguese', 'Swahili', 'Twi', 'Ewe',
    'Zulu', 'Amharic', 'Arabic', 'German', 'Chinese', 'Korean', 'Hindi', 'Russian',
  ];

  static final _box = GetStorage();

  /// Captions on the main screen.
  final RxBool onMain = (_box.read<bool>('cap_main') ?? false).obs;

  /// Where they sit on the main screen: 'bottom' or 'top'.
  final RxString position = (_box.read<String>('cap_pos') ?? 'bottom').obs;

  /// Text size on the main screen (1 = normal).
  final RxDouble size = ((_box.read<num>('cap_size') ?? 1).toDouble()).obs;

  /// The look on the main screen: 'band' (dark band), 'outline' (words only, with a shadow) or 'brand' (colour bar).
  final RxString look = (_box.read<String>('cap_look') ?? 'band').obs;

  /// Languages offered on phones and the captions page (at most 4).
  final RxList<String> languages = <String>[for (final x in (_box.read<List>('cap_langs') ?? const [])) '$x'].obs;

  /// The language on the main screen: '' = what is said, or one of [languages].
  final RxString mainLanguage = (_box.read<String>('cap_main_lang') ?? '').obs;

  /// Recent finished lines (the last 60), newest last.
  final RxList<CaptionLine> lines = <CaptionLine>[].obs;
  final RxString partial = ''.obs;

  /// Why translating stopped ('' when it works).
  final RxString translateError = ''.obs;
  final RxBool translating = false.obs;

  int _next = 1;
  int _seen = 0;
  Timer? _push;
  Timer? _tr;
  DateTime _backoff = DateTime(0);
  final List<Worker> _workers = [];

  static const maxLanguages = 4;

  /// Starts following the transcription.
  LiveCaptions watch() {
    if (_workers.isNotEmpty || !Get.isRegistered<VerseListener>()) return this;
    final l = VerseListener.to;
    _workers
      ..add(ever(l.lines, (_) => _onLines()))
      ..add(ever(l.partial, (String p) {
        partial.value = p;
        _schedulePush();
      }))
      ..add(ever(l.listening, (_) => _schedulePush()));
    Presenter.snapshotExtras['cap'] = state;
    HubServer.pages['/captions'] = () => captionsPageHtml;
    HubServer.api.add(_api);
    _tr = Timer.periodic(const Duration(seconds: 5), (_) => _translate());
    return this;
  }

  void _onLines() {
    final all = VerseListener.to.lines;
    if (all.length < _seen) _seen = 0; // the transcript was cleared
    for (var i = _seen; i < all.length; i++) {
      final t = all[i].text.trim();
      if (t.isEmpty) continue;
      lines.add(CaptionLine(_next++, t, all[i].at));
    }
    _seen = all.length;
    if (lines.length > 60) lines.removeRange(0, lines.length - 60);
    _schedulePush();
  }

  void _schedulePush() {
    if (_push?.isActive ?? false) return;
    _push = Timer(const Duration(milliseconds: 120), () => Presenter.to.sendAll({'type': 'cap', ...state()}));
  }

  /// Clears what was said (a new service).
  void clear() {
    lines.clear();
    partial.value = '';
    _schedulePush();
  }

  /// The words for a screen: the last finished line and what is being said now, about two lines' worth.
  static String tail(String text, {int max = 140}) {
    final t = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length <= max) return t;
    final cut = t.substring(t.length - max);
    final sp = cut.indexOf(' ');
    return sp < 0 || sp > 30 ? cut : cut.substring(sp + 1);
  }

  /// What the main screen shows now.
  String get mainText {
    final lang = mainLanguage.value;
    if (lang.isNotEmpty) {
      // Translations arrive a few seconds late: show the newest translated lines.
      final done = lines.where((l) => l.tr[lang]?.isNotEmpty ?? false).toList();
      if (done.isEmpty) return '';
      return tail(done.skip(done.length > 2 ? done.length - 2 : 0).map((l) => l.tr[lang]).join(' '));
    }
    final last = lines.isEmpty ? '' : lines.last.text;
    final p = partial.value.trim();
    // A finished line older than 8 seconds is not repeated under new words.
    final fresh = lines.isNotEmpty && DateTime.now().difference(lines.last.at).inSeconds < 8;
    return tail([if (fresh || p.isEmpty) last, p].where((s) => s.isNotEmpty).join(' '));
  }

  /// Sent to screens and pages: the short version (the last few lines).
  Map<String, dynamic> state() => {
        'on': onMain.value,
        'listening': Get.isRegistered<VerseListener>() && VerseListener.to.listening.value,
        'text': mainText,
        'partial': partial.value,
        'pos': position.value,
        'size': size.value,
        'look': look.value,
        'langs': languages.toList(),
        'lines': [for (final l in lines.skip(lines.length > 4 ? lines.length - 4 : 0)) l.toJson()],
      };

  // ---- settings ----

  void setOnMain(bool v) {
    onMain.value = v;
    _box.write('cap_main', v);
    _schedulePush();
  }

  void setPosition(String v) {
    position.value = v;
    _box.write('cap_pos', v);
    _schedulePush();
  }

  void setSize(double v) {
    size.value = v;
    _box.write('cap_size', v);
    _schedulePush();
  }

  void setLook(String v) {
    look.value = v;
    _box.write('cap_look', v);
    _schedulePush();
  }

  void toggleLanguage(String lang) {
    if (languages.contains(lang)) {
      languages.remove(lang);
      if (mainLanguage.value == lang) setMainLanguage('');
    } else if (languages.length < maxLanguages) {
      languages.add(lang);
    }
    _box.write('cap_langs', languages.toList());
    _schedulePush();
    Presenter.to.resend();
  }

  void setMainLanguage(String v) {
    mainLanguage.value = v;
    _box.write('cap_main_lang', v);
    _schedulePush();
  }

  /// Whether translations can be made (signed in to the church server with AI help on).
  bool get canTranslate => Get.isRegistered<ConnectHub>() && ConnectHub.to.active;

  // ---- translating ----

  Future<void> _translate() async {
    if (translating.value || languages.isEmpty || lines.isEmpty || !canTranslate) return;
    if (DateTime.now().isBefore(_backoff)) return;
    final recent = DateTime.now().subtract(const Duration(minutes: 3));
    translating.value = true;
    try {
      for (final lang in languages.toList()) {
        final todo = lines.where((l) => !l.tr.containsKey(lang) && l.at.isAfter(recent)).take(12).toList();
        if (todo.isEmpty) continue;
        final got = await ConnectHub.to.translate([for (final l in todo) l.text], lang);
        for (var i = 0; i < todo.length; i++) {
          todo[i].tr[lang] = i < got.length ? got[i].trim() : '';
        }
        translateError.value = '';
        lines.refresh();
        _schedulePush();
      }
    } catch (e) {
      translateError.value = 'Translating paused: ${e.toString().replaceFirst('Exception: ', '')}';
      _backoff = DateTime.now().add(const Duration(seconds: 30));
    } finally {
      translating.value = false;
    }
  }

  // ---- web: GET /api/captions (everything said so far, for a phone that just joined) ----

  Future<bool> _api(HttpRequest req, bool trusted) async {
    if (req.uri.path != '/api/captions') return false;
    await HubServer.json(req, {'langs': languages.toList(), 'lines': [for (final l in lines) l.toJson()]});
    return true;
  }

  /// For tests: the caption history as JSON.
  String debugJson() => jsonEncode([for (final l in lines) l.toJson()]);

  @override
  void onClose() {
    for (final w in _workers) {
      w.dispose();
    }
    _push?.cancel();
    _tr?.cancel();
    super.onClose();
  }
}
