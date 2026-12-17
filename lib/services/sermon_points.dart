import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import '../data/models.dart';
import 'connect_hub.dart';
import 'verse_listener.dart';

/// The sermon's points, live (like Loghema): while the preacher preaches, points are suggested from
/// what is said, and the operator puts them on the screens with one click — even when the pastor has
/// no slides.
///
///  - Heard: "number one…", "firstly…", "point two…", "write this down…", "remember this…".
///  - AI help (church server): every couple of minutes the last part of the sermon is summed up, and
///    any new point is suggested.
///  - The operator adds a suggestion to the points (or types one), and shows any point live. The points
///    are one item, "Sermon points", so the operator can step through them.
///  - A sentence from the live transcript can go up as a quote.
class SermonPoints extends GetxService {
  static SermonPoints get to => Get.isRegistered<SermonPoints>() ? Get.find() : Get.put(SermonPoints(), permanent: true);

  /// The titles of the items made here; the service log does not count them as scriptures.
  static const itemTitle = 'Sermon points';
  static const quoteTitle = 'Quote from the sermon';

  static final GetStorage _box = GetStorage();

  /// Points ready to show, in order.
  final RxList<String> points = <String>[].obs;

  /// Points heard or suggested, waiting for the operator (newest first).
  final RxList<String> suggestions = <String>[].obs;

  /// Listen for points while the transcript runs.
  final RxBool auto = (_box.read<bool>('sermon_points_auto') ?? true).obs;
  final RxBool busy = false.obs;

  final List<String> _dismissed = [];
  Timer? _timer;
  int _lastLength = 0;
  Worker? _listenWorker;
  final String _itemId = ScheduleItem.newId();
  final String _quoteId = ScheduleItem.newId();

  SermonPoints watch() {
    if (Get.isRegistered<VerseListener>()) {
      _listenWorker?.dispose();
      _listenWorker = ever<bool>(VerseListener.to.listening, (_) => _schedule());
    }
    _schedule();
    return this;
  }

  void setAuto(bool v) {
    auto.value = v;
    _box.write('sermon_points_auto', v);
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final listening = Get.isRegistered<VerseListener>() && VerseListener.to.listening.value;
    if (!auto.value || !listening) return;
    _timer = Timer.periodic(const Duration(seconds: 150), (_) => _askAi());
  }

  bool get canUseAi => Get.isRegistered<ConnectHub>() && ConnectHub.to.active;

  // ------------------------------------------------------------------ hearing points

  static final _numbered = RegExp(
    r"^(?:(?:and |so |now )?(?:number|point) (?:one|two|three|four|five|six|seven|1|2|3|4|5|6|7)|first(?:ly)?|second(?:ly)?|third(?:ly)?|fourth(?:ly)?|lastly|finally)\b[,:.]?\s+(.{12,180})$",
    caseSensitive: false,
  );
  static final _marked = RegExp(
    r"\b(?:write (?:this|it) down|remember this|the key (?:is|point is)|my point is|here is the point|the lesson (?:is|here is)|take this home)\b[,:.]?\s*(.{12,180})",
    caseSensitive: false,
  );

  /// A finished phrase of the sermon: a point when it sounds like one.
  void heard(String phrase, bool isFinal) {
    if (!isFinal || !auto.value) return;
    final t = phrase.trim();
    if (t.length < 16) return;
    final m = _numbered.firstMatch(t) ?? _marked.firstMatch(t);
    if (m == null) return;
    _suggest(m.group(1)!);
  }

  /// Every couple of minutes: the AI sums up the newest part of the sermon.
  Future<void> _askAi() async {
    if (!canUseAi || busy.value || !Get.isRegistered<VerseListener>()) return;
    final all = VerseListener.to.transcript;
    if (all.length - _lastLength < 600) return;
    _lastLength = all.length;
    final recent = all.length > 3500 ? all.substring(all.length - 3500) : all;
    busy.value = true;
    try {
      final (_, _, found, _) = await ConnectHub.to.summary('Give the main points of this part of a sermon, each one short enough for a slide.\n\n$recent');
      for (final p in found.take(4)) {
        _suggest(p);
      }
    } catch (_) {
      // The next try comes with the next part of the sermon.
    } finally {
      busy.value = false;
    }
  }

  /// Now, on request: the points of the whole sermon so far.
  Future<void> askNow() async {
    _lastLength = 0;
    await _askAi();
    if (!canUseAi) Presenter.to.say('Points from the AI need the church server with AI help. Points the preacher numbers are still heard.');
  }

  static Set<String> _words(String s) => {
        for (final w in s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9' ]"), ' ').split(RegExp(r'\s+')))
          if (w.length > 3) w,
      };

  /// Close enough to say the same thing.
  static bool _same(String a, String b) {
    final x = _words(a), y = _words(b);
    if (x.isEmpty || y.isEmpty) return false;
    final common = x.intersection(y).length;
    return common / (x.length < y.length ? x.length : y.length) >= 0.6;
  }

  void _suggest(String raw) {
    var p = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (p.isEmpty) return;
    p = p[0].toUpperCase() + p.substring(1);
    if (p.length > 160) p = '${p.substring(0, 157).trimRight()}…';
    for (final x in [...points, ...suggestions, ..._dismissed]) {
      if (_same(x, p)) return;
    }
    suggestions.insert(0, p);
    if (suggestions.length > 8) suggestions.removeRange(8, suggestions.length);
  }

  // ------------------------------------------------------------------ the operator's points

  void accept(String s, {bool live = false}) {
    suggestions.remove(s);
    points.add(s);
    if (live) show(points.length - 1, live: true);
  }

  void dismiss(String s) {
    suggestions.remove(s);
    _dismissed.add(s);
  }

  void add(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    points.add(t);
  }

  void edit(int i, String text) {
    if (i < 0 || i >= points.length || text.trim().isEmpty) return;
    points[i] = text.trim();
  }

  void remove(int i) {
    if (i >= 0 && i < points.length) points.removeAt(i);
  }

  void move(int from, int to) {
    if (from < 0 || from >= points.length) return;
    final p = points.removeAt(from);
    points.insert(to.clamp(0, points.length), p);
  }

  /// A new sermon: the points start again.
  void clear() {
    points.clear();
    suggestions.clear();
    _dismissed.clear();
    _lastLength = 0;
  }

  /// All the points as one item, so the operator can step through them.
  ScheduleItem get item => ScheduleItem(
        id: _itemId,
        kind: ScheduleKind.scripture,
        title: itemTitle,
        subtitle: '${points.length} point${points.length == 1 ? '' : 's'}',
        slides: [
          for (var i = 0; i < points.length; i++)
            SlideData(group: 'Point ${i + 1}', text: points[i], footer: Presenter.to.serviceName.value),
        ],
      );

  /// Point [i] in the slides, or on the screens.
  void show(int i, {bool live = false}) {
    if (i < 0 || i >= points.length) return;
    final p = Presenter.to;
    final it = item;
    p.showing.value = it;
    p.showingIndex.value = -1;
    p.publish();
    if (live) p.goLiveShowing(i);
  }

  /// A sentence from the sermon, on its own slide.
  void quote(String text, {bool live = true}) {
    final t = text.trim();
    if (t.isEmpty) return;
    final p = Presenter.to;
    p.showing.value = ScheduleItem(
      id: _quoteId,
      kind: ScheduleKind.scripture,
      title: quoteTitle,
      subtitle: 'From the live transcript',
      slides: [SlideData(group: 'Quote', text: '“$t”', footer: p.serviceName.value)],
    );
    p.showingIndex.value = -1;
    p.publish();
    if (live) p.goLiveShowing(0);
  }

  @override
  void onClose() {
    _timer?.cancel();
    _listenWorker?.dispose();
    super.onClose();
  }
}
