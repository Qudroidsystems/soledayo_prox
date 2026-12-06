import 'package:get/get.dart';

import '../controllers/presenter.dart';
import '../data/models.dart';

/// Lyrics follow the singing: while the microphone listens and a song is live, the words heard
/// are matched against the song's slides, and the live slide moves to the one being sung.
/// It only moves when it is sure (several words in order match), and waits a moment between
/// moves, so a repeated line does not make it jump around. The operator can always take over.
class SongFollower extends GetxService {
  static SongFollower get to => Get.find();

  final RxBool on = false.obs;

  /// The last slide it moved to, for the operator to see ("Following · Chorus").
  final RxString following = ''.obs;

  DateTime _lastMove = DateTime.fromMillisecondsSinceEpoch(0);

  /// Called with the latest words heard (see VerseListener.onWords).
  void heard(String words) {
    if (!on.value || !Get.isRegistered<Presenter>()) return;
    final p = Presenter.to;
    if (p.liveItem.value?.kind != ScheduleKind.song || p.liveSlides.isEmpty) return;
    if (DateTime.now().difference(_lastMove).inMilliseconds < 2500) return;
    final i = bestSlide([for (final s in p.liveSlides) s.text], words, p.liveSlide.value);
    if (i == null || i == p.liveSlide.value) return;
    _lastMove = DateTime.now();
    p.gotoLiveSlide(i);
    following.value = p.liveSlides[i].group;
  }

  static final _clean = RegExp(r"[^a-z0-9' ]");

  static List<String> words(String s) =>
      s.toLowerCase().replaceAll('\n', ' ').replaceAll(_clean, ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// The slide whose words best match the end of [heard], or null when nothing matches well enough.
  /// Slides next to [current] get a small head start (songs mostly move forward one slide at a time).
  static int? bestSlide(List<String> slides, String heard, int current) {
    final h = words(heard);
    if (h.length < 3) return null;
    final tail = h.length > 12 ? h.sublist(h.length - 12) : h;
    // Pairs of words heard in a row ("amazing grace", "grace how"): order matters, single words are too common.
    final pairs = {for (var i = 0; i + 1 < tail.length; i++) '${tail[i]} ${tail[i + 1]}'};
    int? best;
    var bestScore = 0.0;
    for (var s = 0; s < slides.length; s++) {
      final w = words(slides[s]);
      if (w.length < 2) continue;
      final slidePairs = {for (var i = 0; i + 1 < w.length; i++) '${w[i]} ${w[i + 1]}'};
      final hits = pairs.where(slidePairs.contains).length;
      if (hits < 2) continue;
      var score = hits / pairs.length;
      // The same chorus can be on several slides: prefer the next one after the current slide.
      final ahead = s > current ? s - current : slides.length + s - current;
      score -= ahead * 0.002;
      if (s == current + 1) score += 0.08;
      if (s == current) score += 0.04;
      if (score > bestScore) {
        bestScore = score;
        best = s;
      }
    }
    // At least three pairs in a row heard, or most of what was heard.
    return bestScore >= 0.3 ? best : null;
  }
}
