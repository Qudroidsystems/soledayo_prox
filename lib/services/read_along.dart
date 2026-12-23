import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

/// Follows the reader (or the singers) along the words on the screen, from the live transcription.
///
/// [readTo] is how many words of the live slide have been read; the audience screen colours those
/// words. Matching is forgiving: KJV forms (thee, loveth, saith) match modern speech, a few words can
/// be skipped or misheard, and a jump further down the slide is followed once two words in a row agree.
class ReadAlong extends GetxController {
  static ReadAlong get to => Get.isRegistered<ReadAlong>() ? Get.find() : Get.put(ReadAlong(), permanent: true);

  static final _box = GetStorage();

  /// Highlight the words being read on the screens.
  final RxBool enabled = (_box.read<bool>('read_along') ?? true).obs;

  /// Colour of the words already read (ARGB); 0 = the theme's accent.
  final RxInt color = (_box.read<int>('read_along_color') ?? 0xFFFFC14D).obs;

  /// Words of the live slide read so far (0 = none yet).
  final RxInt readTo = 0.obs;

  void setEnabled(bool v) {
    enabled.value = v;
    _box.write('read_along', v);
  }

  void setColor(int v) {
    color.value = v;
    _box.write('read_along_color', v);
  }

  String _text = '';
  List<String> _slide = const [];
  List<String> _phrase = const []; // words of the phrase being heard (as handled so far)
  int _pos = 0;
  String? _pendingJump; // a word found far ahead, waiting for the next word to confirm

  /// The slide's words, split the same way the screen splits them.
  static final _space = RegExp(r'\S+');
  static List<String> tokens(String text) => [for (final m in _space.allMatches(text)) m.group(0)!];

  /// Whether the counts are for this slide text.
  bool isFor(String text) => text == _text;

  /// The computer reading the slide aloud: [n] words read (lights them up like a reader would).
  void followVoice(int n) {
    if (!enabled.value || _slide.isEmpty) return;
    final v = n.clamp(0, _slide.length);
    if (v > readTo.value) {
      readTo.value = v;
      _pos = v;
    }
  }

  /// The live slide changed: start again from its first word.
  void setLiveText(String text) {
    if (text == _text) return;
    _text = text;
    _slide = [for (final t in tokens(text)) norm(t)];
    _pos = 0;
    _pendingJump = null;
    readTo.value = 0;
  }

  /// A phrase from the transcription: [words] is the whole phrase so far (it grows while it is spoken).
  void heard(String words, bool isFinal) {
    if (!enabled.value || _slide.isEmpty) {
      if (isFinal) _phrase = const [];
      return;
    }
    final now = [for (final t in tokens(words)) norm(t)].where((w) => w.isNotEmpty).toList();
    // Only the words that are new since last time (a revised partial re-checks its last few words).
    var common = 0;
    while (common < now.length && common < _phrase.length && now[common] == _phrase[common]) {
      common++;
    }
    final start = common < _phrase.length ? (common - 2).clamp(0, now.length) : common;
    for (var i = start; i < now.length; i++) {
      _step(now[i]);
    }
    _phrase = isFinal ? const [] : now;
    if (readTo.value != _pos) readTo.value = _pos;
  }

  void _step(String w) {
    if (_pos >= _slide.length) return;
    // Near: the next few words (a misheard or skipped word or two).
    for (var j = _pos; j < _slide.length && j < _pos + 4; j++) {
      if (same(_slide[j], w)) {
        _pos = j + 1;
        _pendingJump = null;
        return;
      }
    }
    // Far: the reader jumped ahead (or the recogniser lost a whole line); follow only when the
    // next word heard agrees too.
    if (_pendingJump != null) {
      final from = _slide.indexWhere((x) => same(x, _pendingJump!), _pos);
      if (from >= 0 && from + 1 < _slide.length) {
        for (var j = from + 1; j < _slide.length && j <= from + 2; j++) {
          if (same(_slide[j], w)) {
            _pos = j + 1;
            _pendingJump = null;
            return;
          }
        }
      }
    }
    _pendingJump = _stop.contains(w) ? null : w;
  }

  static const _stop = {'the', 'and', 'of', 'a', 'to', 'in', 'is', 'it', 'that', 'for', 'be', 'he', 'i', 'you', 'we', 'his', 'not', 'unto'};

  static const _same = {
    'thee': 'you', 'thou': 'you', 'ye': 'you', 'thy': 'your', 'thine': 'your', 'hath': 'have', 'has': 'have',
    'doth': 'do', 'does': 'do', 'saith': 'say', 'said': 'say', 'says': 'say', 'art': 'are', 'shalt': 'shall',
    'wilt': 'will', 'whosoever': 'whoever', 'unto': 'to', 'hast': 'have', 'canst': 'can', 'didst': 'did',
  };

  /// A word in a form that ignores case, punctuation, KJV endings and old pronouns.
  static String norm(String raw) {
    var w = raw.toLowerCase().replaceAll(RegExp(r"[^a-z0-9]"), '');
    if (w.isEmpty) return w;
    w = _same[w] ?? w;
    for (final end in const ['eth', 'est', 'ing', 'ed', 'es', 's']) {
      if (w.length > end.length + 2 && w.endsWith(end)) {
        w = w.substring(0, w.length - end.length);
        break;
      }
    }
    return w;
  }

  /// Two normalised words are the same, or close enough (a letter wrong in a long word).
  static bool same(String a, String b) {
    if (a.isEmpty || b.isEmpty) return false;
    if (a == b) return true;
    if (a.length >= 5 && b.length >= 5 && a.substring(0, 4) == b.substring(0, 4)) return true;
    return false;
  }
}
