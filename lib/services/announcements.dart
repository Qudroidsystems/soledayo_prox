import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/account.dart';
import '../controllers/presenter.dart';
import '../data/models.dart';
import '../data/motion_templates.dart';
import 'activity_log.dart';
import 'card_painter.dart';

/// One notice in the pre-service loop.
class Announcement {
  Announcement({required this.id, this.kicker = 'Announcement', required this.title, this.body = '', this.picture = '', this.scheme = 0, this.on = true, this.until = '', this.graphic = false});

  /// [picture] is a finished graphic (sent from SoleXpro Social): shown full screen as it is.
  bool graphic;

  final String id;
  String kicker;
  String title;
  String body;

  /// A picture from the media library (file name), or ''.
  String picture;
  int scheme;
  bool on;

  /// Last day to show it (yyyy-mm-dd), or '' for no end.
  String until;

  bool get current {
    if (!on) return false;
    if (until.isEmpty) return true;
    final d = DateTime.tryParse(until);
    if (d == null) return true;
    final now = DateTime.now();
    return !DateTime(now.year, now.month, now.day).isAfter(d);
  }

  Map<String, dynamic> toJson() => {'id': id, 'k': kicker, 't': title, 'b': body, 'p': picture, 's': scheme, 'on': on, 'u': until, if (graphic) 'g': true};

  factory Announcement.fromJson(Map j) => Announcement(
        id: '${j['id']}',
        kicker: '${j['k'] ?? 'Announcement'}',
        title: '${j['t'] ?? ''}',
        body: '${j['b'] ?? ''}',
        picture: '${j['p'] ?? ''}',
        scheme: (j['s'] as num?)?.toInt() ?? 0,
        on: j['on'] != false,
        until: '${j['u'] ?? ''}',
        graphic: j['g'] == true,
      );
}

/// A birthday or anniversary to celebrate on the screen in its week.
class Celebration {
  Celebration({required this.name, required this.month, required this.day, this.kind = 'birthday'});

  String name;
  int month;
  int day;

  /// 'birthday' | 'anniversary'
  String kind;

  Map<String, dynamic> toJson() => {'n': name, 'm': month, 'd': day, 'k': kind};

  factory Celebration.fromJson(Map j) =>
      Celebration(name: '${j['n'] ?? ''}', month: (j['m'] as num?)?.toInt() ?? 1, day: (j['d'] as num?)?.toInt() ?? 1, kind: '${j['k'] ?? 'birthday'}');

  /// Falls within the 7 days starting [from] (this year's date).
  bool inWeekOf(DateTime from) {
    final start = DateTime(from.year, from.month, from.day);
    for (var i = 0; i < 7; i++) {
      final d = start.add(Duration(days: i));
      if (d.month == month && d.day == day) return true;
    }
    return false;
  }
}

/// The pre-service loop: announcements, this week's birthdays and anniversaries, and a countdown to
/// the start of the service, going round on the screens by themselves.
class Announcements extends GetxService {
  static Announcements get to => Get.isRegistered<Announcements>() ? Get.find() : Get.put(Announcements(), permanent: true);

  static final _box = GetStorage();

  final RxList<Announcement> items = <Announcement>[].obs;
  final RxList<Celebration> celebrations = <Celebration>[].obs;

  /// Seconds each slide stays up.
  final RxInt seconds = 8.obs;

  /// When the service starts ("09:00"), for the countdown. Empty = count down [minutes] instead.
  final RxString startAt = '09:00'.obs;
  final RxInt minutes = 10.obs;
  final RxString countdownLabel = 'Service starts in'.obs;
  final RxBool showCountdown = true.obs;

  /// When the countdown ends: 'first' (first schedule item live), 'logo', or 'keep' (keep looping).
  final RxString atEnd = 'logo'.obs;
  final RxBool birthdays = true.obs;
  final RxInt birthdayScheme = 1.obs;

  /// Each announcement as an animated motion template (words coming in, a moving background) instead
  /// of a still card. Announcements with a picture keep their card.
  final RxBool animated = true.obs;

  /// The motion template whose movement the animated slides use.
  final RxString motionId = 'announcements'.obs;

  /// Templates offered for the loop's look.
  static const motionLooks = {
    'announcements': 'Flowing lines',
    'welcome': 'Soft glow',
    'offering': 'Rising gold',
    'worship': 'Light rays',
    'word': 'Halo rings',
    'christmas': 'Night sky',
    'new-month': 'Confetti',
  };

  final RxBool running = false.obs;
  final RxBool building = false.obs;
  final RxInt slideCount = 0.obs;

  Timer? _tick;
  String _itemId = '';
  bool _loaded = false;

  Announcements load() {
    if (_loaded) return this;
    _loaded = true;
    try {
      final raw = _box.read<String>('announcements_v1');
      if (raw != null) _apply(jsonDecode(raw) as Map);
    } catch (_) {}
    if (items.isEmpty) {
      items.addAll([
        Announcement(id: _id(), title: 'Welcome to church!', body: 'We are glad you are here. Please switch your phone to silent, and find a seat near the front.', scheme: 0),
        Announcement(id: _id(), kicker: 'This week', title: 'Midweek service', body: 'Wednesday at 6 pm: Bible study and prayer. Bring a friend.', scheme: 2),
      ]);
    }
    return this;
  }

  void _apply(Map j) {
    items.assignAll([for (final a in (j['items'] as List? ?? const [])) Announcement.fromJson(a as Map)]);
    celebrations.assignAll([for (final c in (j['cel'] as List? ?? const [])) Celebration.fromJson(c as Map)]);
    seconds.value = (j['sec'] as num?)?.toInt() ?? 8;
    startAt.value = '${j['start'] ?? '09:00'}';
    minutes.value = (j['min'] as num?)?.toInt() ?? 10;
    countdownLabel.value = '${j['label'] ?? 'Service starts in'}';
    showCountdown.value = j['cd'] != false;
    atEnd.value = '${j['end'] ?? 'logo'}';
    birthdays.value = j['bd'] != false;
    birthdayScheme.value = (j['bds'] as num?)?.toInt() ?? 1;
    animated.value = j['anim'] != false;
    motionId.value = motionLooks.containsKey('${j['look']}') ? '${j['look']}' : 'announcements';
  }

  Map<String, dynamic> toJson() => {
        'items': [for (final a in items) a.toJson()],
        'cel': [for (final c in celebrations) c.toJson()],
        'sec': seconds.value,
        'start': startAt.value,
        'min': minutes.value,
        'label': countdownLabel.value,
        'cd': showCountdown.value,
        'end': atEnd.value,
        'bd': birthdays.value,
        'bds': birthdayScheme.value,
        'anim': animated.value,
        'look': motionId.value,
      };

  void save() {
    _box.write('announcements_v1', jsonEncode(toJson()));
    items.refresh();
  }

  /// From a backup.
  void importJson(Map j) {
    _apply(j);
    save();
  }

  static String _id() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  Announcement blank() => Announcement(id: _id(), title: '', scheme: items.length % CardScheme.all.length);

  bool get allowed => !Get.isRegistered<Account>() || Account.to.can('announcements.manage');

  /// This week's people to celebrate.
  List<Celebration> get thisWeek => [for (final c in celebrations) if (c.inWeekOf(DateTime.now())) c];

  /// The cards to show, in order.
  List<CardSpec> specs() {
    final out = <CardSpec>[
      for (final a in items)
        if (a.current) CardSpec(kicker: a.kicker, title: a.title, body: a.body, picture: a.picture, scheme: a.scheme, full: a.graphic && a.picture.isNotEmpty),
    ];
    final week = thisWeek;
    if (birthdays.value && week.isNotEmpty) {
      final b = week.where((c) => c.kind == 'birthday').map((c) => c.name).toList();
      final an = week.where((c) => c.kind != 'birthday').map((c) => c.name).toList();
      if (b.isNotEmpty) {
        out.add(CardSpec(
          kicker: 'Happy birthday',
          title: b.length == 1 ? b.first : 'Celebrating ${b.length} birthdays this week',
          body: b.length == 1 ? 'We thank God for you and pray for a year of grace and joy!' : b.join(' · '),
          scheme: birthdayScheme.value,
        ));
      }
      if (an.isNotEmpty) {
        out.add(CardSpec(
          kicker: 'Happy anniversary',
          title: an.length == 1 ? an.first : 'Wedding anniversaries this week',
          body: an.length == 1 ? 'Celebrating God\'s faithfulness in your marriage!' : an.join(' · '),
          scheme: (birthdayScheme.value + 3) % CardScheme.all.length,
        ));
      }
    }
    return out;
  }

  /// How long until the service starts (at least a minute).
  Duration untilStart() {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(startAt.value.trim());
    if (m == null) return Duration(minutes: minutes.value.clamp(1, 600));
    final now = DateTime.now();
    final at = DateTime(now.year, now.month, now.day, int.parse(m.group(1)!), int.parse(m.group(2)!));
    final d = at.difference(now);
    return d.inSeconds < 60 ? Duration(minutes: minutes.value.clamp(1, 600)) : d;
  }

  /// Draws the cards and starts the loop on the screens. Returns an error message or null.
  Future<String?> start() async {
    if (!allowed) return 'Your role does not allow running announcements.';
    final list = specs();
    if (list.isEmpty) return 'Add an announcement first (or switch one on).';
    building.value = true;
    try {
      final pages = <String>[];
      final slides = <SlideData>[];
      for (var i = 0; i < list.length; i++) {
        final spec = list[i];
        if (animated.value && spec.picture.isEmpty) {
          // Animated: the announcement as a motion template; birthdays get confetti, anniversaries a glow.
          final id = spec.kicker.startsWith('Happy birthday')
              ? 'birthday'
              : spec.kicker.startsWith('Happy anniversary')
                  ? 'wedding'
                  : motionId.value;
          final m = MotionSpec(
            id: id,
            kicker: spec.kicker,
            title: spec.title,
            subtitle: spec.body,
            line: '',
            church: _box.read<String>('motion_church') ?? '',
            palette: spec.scheme % MotionPalette.all.length,
          );
          slides.add(SlideData(group: spec.title, text: '', media: m.media, mediaType: 'mtpl'));
          pages.add('');
        } else {
          final rel = await CardPainter.save(spec, 'loop$i');
          pages.add(rel);
          slides.add(SlideData(group: 'Slide ${i + 1}', text: '', media: rel, mediaType: 'image'));
        }
      }
      for (var i = 0; i < list.length; i++) {
        if (pages[i].isNotEmpty) unawaited(CardPainter.tidy('loop$i', keep: pages[i]));
      }
      final item = ScheduleItem(
        id: ScheduleItem.newId(),
        kind: ScheduleKind.presentation,
        title: 'Announcements',
        subtitle: '${slides.length} slide${slides.length == 1 ? '' : 's'}${animated.value ? ' · animated' : ''}',
        slides: slides,
      );
      _itemId = item.id;
      final p = Presenter.to;
      p.goLive(item, 0);
      if (p.liveItem.value?.id != item.id) return 'Could not put the announcements on the screens.';
      slideCount.value = pages.length;
      if (showCountdown.value) {
        p.startCountdown(untilStart(), label: countdownLabel.value);
        p.setTimerOnMain(true);
      }
      running.value = true;
      _tick?.cancel();
      _tick = Timer.periodic(Duration(seconds: seconds.value.clamp(3, 120)), (_) => _step());
      ActivityLog.to.add('announcements', 'Started the loop (${pages.length} slides)');
      return null;
    } catch (e) {
      return 'Could not make the slides: $e';
    } finally {
      building.value = false;
    }
  }

  void _step() {
    final p = Presenter.to;
    // Someone put something else on the screens: the loop stops by itself.
    if (p.liveItem.value?.id != _itemId) {
      stop();
      return;
    }
    if (showCountdown.value && p.countdownSet.value && p.countdownRunning.value && atEnd.value != 'keep') {
      final left = p.countdownEndMs.value - DateTime.now().millisecondsSinceEpoch;
      if (left <= 0) {
        _finish();
        return;
      }
    }
    final n = p.liveSlides.length;
    if (n > 0) p.gotoLiveSlide((p.liveSlide.value + 1) % n);
  }

  void _finish() {
    final p = Presenter.to;
    stop();
    if (atEnd.value == 'first' && p.schedule.isNotEmpty) {
      p.goLiveScheduleItem(0);
    } else {
      if (!p.logo.value) p.toggleLogo();
    }
  }

  void stop({bool clearTimer = true}) {
    _tick?.cancel();
    _tick = null;
    if (!running.value) return;
    running.value = false;
    final p = Presenter.to;
    if (clearTimer && showCountdown.value) {
      p.setTimerOnMain(false);
      p.clearCountdown();
    }
    ActivityLog.to.add('announcements', 'Stopped the loop');
  }

  @override
  void onClose() {
    _tick?.cancel();
    super.onClose();
  }
}
