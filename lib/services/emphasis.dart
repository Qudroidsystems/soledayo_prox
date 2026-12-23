import 'package:get/get.dart';

import 'read_along.dart';

/// Words made bold or underlined on the screens, chosen by the operator or by voice
/// ("underline the word grace", "make 'love one another' bold").
///
/// Each mark is 'style|phrase': style is 'b' (bold), 'u' (underline) or 'bu' (both). A mark shows
/// wherever its words are on the live slide, and the marks go when another item goes live.
class Emphasis extends GetxController {
  static Emphasis get to => Get.isRegistered<Emphasis>() ? Get.find() : Get.put(Emphasis(), permanent: true);

  final RxList<String> marks = <String>[].obs;

  static const styles = {'b': 'Bold', 'u': 'Underline', 'bu': 'Bold and underline'};

  /// Marks [phrase] in [style] on [text] (the live slide). The phrase is matched word by word,
  /// forgiving punctuation and old spellings; words heard after it ("for me", "please") are
  /// dropped until what is left is on the slide. Returns the words marked, or null.
  String? mark(String phrase, String style, String text) {
    final slide = ReadAlong.tokens(text);
    final norm = [for (final w in slide) ReadAlong.norm(w)];
    final heard = [for (final w in phrase.split(RegExp(r'\s+'))) ReadAlong.norm(w)]..removeWhere((w) => w.isEmpty);
    // "the word grace", "the phrase love one another": the words that name it may not be part of it.
    final tries = <List<String>>[heard];
    var rest = heard;
    while (rest.length > 1 && const {'the', 'word', 'words', 'phrase', 'line', 'text', 'a'}.contains(rest.first)) {
      rest = rest.sublist(1);
      tries.add(rest);
    }
    // The whole of one of them, else the most stripped one losing words from the end ("… for me").
    List<String>? found;
    for (final t in tries) {
      if (_has(norm, t)) {
        found = t;
        break;
      }
    }
    if (found == null) {
      var t = tries.last;
      while (t.length > 1 && !_has(norm, t)) {
        t = t.sublist(0, t.length - 1);
      }
      if (_has(norm, t)) found = t;
    }
    if (found == null) return null;
    if (found.length == 1 && _small.contains(found.first)) return null; // "the", "and": too small to mean anything
    final at = _find(norm, found);
    final words = slide.sublist(at, at + found.length).join(' ').replaceAll(RegExp(r'^[^\w]+|[^\w]+$'), '');
    marks.removeWhere((m) => _phraseOf(m).toLowerCase() == words.toLowerCase());
    marks.add('$style|$words');
    return words;
  }

  static const _small = {'the', 'a', 'an', 'and', 'of', 'to', 'in', 'is', 'it', 'that', 'for', 'on', 'be', 'i'};

  static bool _has(List<String> slide, List<String> want) => _find(slide, want) >= 0;

  static int _find(List<String> slide, List<String> want) {
    if (want.isEmpty) return -1;
    for (var i = 0; i + want.length <= slide.length; i++) {
      var ok = true;
      for (var j = 0; j < want.length && ok; j++) {
        ok = ReadAlong.same(slide[i + j], want[j]);
      }
      if (ok) return i;
    }
    return -1;
  }

  /// Marks the words from [from] to [to] (word positions on the slide [text]).
  void markWords(String text, int from, int to, String style) {
    final slide = ReadAlong.tokens(text);
    if (from < 0 || to >= slide.length || to < from) return;
    final words = slide.sublist(from, to + 1).join(' ').replaceAll(RegExp(r'^[^\w]+|[^\w]+$'), '');
    marks.removeWhere((m) => _phraseOf(m).toLowerCase() == words.toLowerCase());
    marks.add('$style|$words');
  }

  void remove(String mark) => marks.remove(mark);
  void clear() => marks.clear();

  static String _phraseOf(String mark) => mark.substring(mark.indexOf('|') + 1);
  static String styleOf(String mark) => mark.substring(0, mark.indexOf('|'));
  static String phraseOf(String mark) => _phraseOf(mark);

  /// The style of each marked word of [text]: word position → 'b', 'u' or 'bu'.
  static Map<int, String> wordStyles(String text, List<String> marks) {
    if (marks.isEmpty) return const {};
    final norm = [for (final w in ReadAlong.tokens(text)) ReadAlong.norm(w)];
    final out = <int, String>{};
    for (final m in marks) {
      if (!m.contains('|')) continue;
      final style = styleOf(m);
      final want = [for (final w in _phraseOf(m).split(RegExp(r'\s+'))) ReadAlong.norm(w)]..removeWhere((w) => w.isEmpty);
      if (want.isEmpty) continue;
      for (var i = 0; i + want.length <= norm.length; i++) {
        var ok = true;
        for (var j = 0; j < want.length && ok; j++) {
          ok = norm[i + j] == want[j];
        }
        if (!ok) continue;
        for (var j = 0; j < want.length; j++) {
          final both = '${out[i + j] ?? ''}$style';
          out[i + j] = '${both.contains('b') ? 'b' : ''}${both.contains('u') ? 'u' : ''}';
        }
      }
    }
    return out;
  }
}
