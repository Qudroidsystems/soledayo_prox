import 'package:flutter/material.dart';

/// LED wall & display management: big canvases split into zones, each showing its own content.
///
/// A [LedLayout] is a canvas (e.g. 5120 × 1080) with [LedZone]s placed on it in canvas pixels.
/// A [LedOutput] is one output window (LED wall, side screen, TV…) with its own canvas size; it shows
/// one layout live. The operator previews a layout, then takes it live. The [LedEmergency] message
/// can cover any outputs at once.

/// What a zone shows.
enum ZoneKind {
  live('Live slides', Icons.slideshow_rounded, Color(0xFF4FC3F7)),
  media('Picture or video', Icons.image_outlined, Color(0xFF3DDC84)),
  playlist('Media playlist', Icons.collections_outlined, Color(0xFF3DDC84)),
  announcements('Announcements', Icons.campaign_outlined, Color(0xFFFFB020)),
  scripture('Bible verse', Icons.menu_book_outlined, Color(0xFFB98CFF)),
  clock('Clock', Icons.schedule_rounded, Color(0xFF93A1B2)),
  countdown('Countdown', Icons.timer_outlined, Color(0xFF93A1B2)),
  ticker('Ticker (scrolling text)', Icons.text_rotation_none_rounded, Color(0xFFFF9F7A)),
  camera('Camera', Icons.videocam_outlined, Color(0xFFFF6B5E));

  const ZoneKind(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  /// Zones whose items change by themselves every few seconds.
  bool get cycles => this == ZoneKind.playlist || this == ZoneKind.announcements;

  static ZoneKind byName(String? n) => ZoneKind.values.firstWhere((k) => k.name == n, orElse: () => ZoneKind.live);
}

/// One entry of a playlist or one announcement.
class ZoneItem {
  ZoneItem({this.title = '', this.body = '', this.media = '', this.mediaType = ''});

  String title;
  String body;

  /// A file in the media folder ('' = none) and its type ('image' | 'video').
  String media;
  String mediaType;

  bool get isVideo => mediaType == 'video';

  Map<String, dynamic> toJson() => {'title': title, 'body': body, 'media': media, 'mediaType': mediaType};

  factory ZoneItem.fromJson(Map<String, dynamic> j) => ZoneItem(
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        media: j['media'] as String? ?? '',
        mediaType: j['mediaType'] as String? ?? '',
      );
}

int _int(Object? v, int d) => v is num ? v.toInt() : (int.tryParse('$v') ?? d);
double _dbl(Object? v, double d) => v is num ? v.toDouble() : (double.tryParse('$v') ?? d);

/// A region of a layout, in the layout's canvas pixels.
class LedZone {
  LedZone({
    required this.id,
    required this.name,
    required this.kind,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.background = 0xFF000000,
    this.bgMedia = '',
    this.bgMediaType = '',
    this.fit = 'cover',
    this.textColor = 0xFFFFFFFF,
    this.accent = 0xFFFFB020,
    this.textScale = 1.0,
    this.heading = '',
    List<ZoneItem>? items,
    this.seconds = 10,
    this.text = '',
    this.reference = '',
    this.passage = '',
    this.clock24 = false,
    this.themeId,
    this.hidden = false,
    this.sound = false,
    this.camera = '',
    this.cameraName = '',
    this.mirror = false,
  }) : items = items ?? [];

  String id;
  String name;
  ZoneKind kind;
  double x, y, w, h;

  /// Background colour (ARGB) and an optional background picture / video.
  int background;
  String bgMedia;
  String bgMediaType;

  /// How pictures and videos fill the zone: contain | cover | fill.
  String fit;
  int textColor;
  int accent;
  double textScale;

  /// Small line above announcements ("ANNOUNCEMENT", "WELCOME").
  String heading;

  /// Playlist entries, announcements, or (media zones) the one picture / video.
  List<ZoneItem> items;

  /// Seconds per playlist item / announcement.
  int seconds;

  /// Ticker text.
  String text;

  /// Bible verse zones: the reference ("John 3:16") and its words.
  String reference;
  String passage;
  bool clock24;

  /// Live-slide zones: a slide theme of their own (null = the slide's theme).
  int? themeId;

  /// Cleared by the operator: shows only its background.
  bool hidden;

  /// Videos in this zone play with sound.
  bool sound;

  /// Camera zones: the camera or capture card ('' = the Mac's default camera), its name, and flipped left to right.
  String camera;
  String cameraName;
  bool mirror;

  Rect get rect => Rect.fromLTWH(x, y, w, h);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        'background': background,
        'bgMedia': bgMedia,
        'bgMediaType': bgMediaType,
        'fit': fit,
        'textColor': textColor,
        'accent': accent,
        'textScale': textScale,
        'heading': heading,
        'items': items.map((i) => i.toJson()).toList(),
        'seconds': seconds,
        'text': text,
        'reference': reference,
        'passage': passage,
        'clock24': clock24,
        'themeId': themeId,
        'hidden': hidden,
        'sound': sound,
        'camera': camera,
        'cameraName': cameraName,
        'mirror': mirror,
      };

  factory LedZone.fromJson(Map<String, dynamic> j) => LedZone(
        id: j['id'] as String? ?? LedIds.next('z'),
        name: j['name'] as String? ?? 'Zone',
        kind: ZoneKind.byName(j['kind'] as String?),
        x: _dbl(j['x'], 0),
        y: _dbl(j['y'], 0),
        w: _dbl(j['w'], 640),
        h: _dbl(j['h'], 360),
        background: _int(j['background'], 0xFF000000),
        bgMedia: j['bgMedia'] as String? ?? '',
        bgMediaType: j['bgMediaType'] as String? ?? '',
        fit: j['fit'] as String? ?? 'cover',
        textColor: _int(j['textColor'], 0xFFFFFFFF),
        accent: _int(j['accent'], 0xFFFFB020),
        textScale: _dbl(j['textScale'], 1.0),
        heading: j['heading'] as String? ?? '',
        items: ((j['items'] as List?) ?? const []).map((e) => ZoneItem.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        seconds: _int(j['seconds'], 10).clamp(2, 3600),
        text: j['text'] as String? ?? '',
        reference: j['reference'] as String? ?? '',
        passage: j['passage'] as String? ?? '',
        clock24: j['clock24'] == true,
        themeId: j['themeId'] is num ? (j['themeId'] as num).toInt() : null,
        hidden: j['hidden'] == true,
        sound: j['sound'] == true,
        camera: j['camera'] as String? ?? '',
        cameraName: j['cameraName'] as String? ?? '',
        mirror: j['mirror'] == true,
      );

  LedZone copy() => LedZone.fromJson(toJson());

  /// A new zone of [kind] with sensible starting content.
  factory LedZone.create(ZoneKind kind, Rect r) {
    final z = LedZone(id: LedIds.next('z'), name: kind.label, kind: kind, x: r.left, y: r.top, w: r.width, h: r.height);
    switch (kind) {
      case ZoneKind.announcements:
        z
          ..name = 'Announcements'
          ..heading = 'ANNOUNCEMENT'
          ..background = 0xFF0F2342
          ..items = [ZoneItem(title: 'Welcome', body: 'We are glad you are here')];
      case ZoneKind.scripture:
        z
          ..name = 'Bible verse'
          ..background = 0xFF1A1033
          ..accent = 0xFFB98CFF;
      case ZoneKind.clock:
        z.background = 0xFF0B0F14;
      case ZoneKind.countdown:
        z.background = 0xFF0B0F14;
      case ZoneKind.ticker:
        z
          ..background = 0xFF7A1F12
          ..text = 'Welcome to church today';
      case ZoneKind.live:
        z.name = 'Lyrics';
      case ZoneKind.playlist:
        z.seconds = 8;
      default:
        break;
    }
    return z;
  }
}

/// A screen design: a canvas and its zones (drawn first to last, so the last is on top).
class LedLayout {
  LedLayout({required this.id, required this.name, required this.width, required this.height, List<LedZone>? zones}) : zones = zones ?? [];

  String id;
  String name;
  int width;
  int height;
  List<LedZone> zones;

  Size get size => Size(width.toDouble(), height.toDouble());

  LedZone? zone(String? id) {
    for (final z in zones) {
      if (z.id == id) return z;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'width': width, 'height': height, 'zones': zones.map((z) => z.toJson()).toList()};

  factory LedLayout.fromJson(Map<String, dynamic> j) => LedLayout(
        id: j['id'] as String? ?? LedIds.next('l'),
        name: j['name'] as String? ?? 'Layout',
        width: _int(j['width'], 1920).clamp(64, 16384),
        height: _int(j['height'], 1080).clamp(64, 16384),
        zones: ((j['zones'] as List?) ?? const []).map((e) => LedZone.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      );

  LedLayout copy() => LedLayout.fromJson(toJson());

  /// Moves and resizes every zone to fit a new canvas size (keeps their proportions on the canvas).
  void resizeCanvas(int newW, int newH) {
    final sx = newW / width, sy = newH / height;
    for (final z in zones) {
      z
        ..x = (z.x * sx).roundToDouble()
        ..y = (z.y * sy).roundToDouble()
        ..w = (z.w * sx).roundToDouble()
        ..h = (z.h * sy).roundToDouble();
    }
    width = newW;
    height = newH;
  }
}

/// One output window for the LED wall or another screen.
class LedOutput {
  LedOutput({
    required this.id,
    required this.name,
    this.screenId,
    this.width = 1920,
    this.height = 1080,
    this.fit = 'contain',
    this.brightness = 1.0,
    this.processor = '',
    this.layoutId = '',
    this.sound = false,
    this.testPattern = false,
    this.cabinetW = 0,
    this.cabinetH = 0,
    this.rx = 0.0,
    this.ry = 0.0,
    this.rw = 1.0,
    this.rh = 1.0,
  });

  String id;
  String name;

  /// The part of the layout this output shows, as fractions of the layout canvas (0–1).
  /// The whole canvas by default; a wide wall fed by two cables shows the left half on one
  /// output (0, 0, 0.5, 1) and the right half on the other (0.5, 0, 0.5, 1).
  double rx, ry, rw, rh;

  Rect get region => Rect.fromLTWH(rx, ry, rw, rh);

  bool get isPart => rx > 0.0001 || ry > 0.0001 || rw < 0.9999 || rh < 0.9999;

  /// "Left half", "Part 2 of 3"… for the operator.
  String get regionLabel {
    if (!isPart) return 'Whole canvas';
    if (rh > 0.999 && (rw - 0.5).abs() < 0.001) return rx < 0.25 ? 'Left half' : 'Right half';
    if (rw > 0.999 && (rh - 0.5).abs() < 0.001) return ry < 0.25 ? 'Top half' : 'Bottom half';
    final cols = (1 / rw).round(), rows = (1 / rh).round();
    final n = (ry / rh).round() * cols + (rx / rw).round() + 1;
    return 'Part $n of ${cols * rows}';
  }

  /// The computer screen (cable) it opens on; null = the first spare screen.
  String? screenId;

  /// The canvas sent to the LED processor, in pixels (match the processor's input).
  int width;
  int height;

  /// contain = pixel for pixel when the screen mode matches (black bars otherwise); stretch = fill the screen.
  String fit;

  /// 0.1–1.0: dims everything (LED walls are very bright in a dark hall).
  double brightness;

  /// Notes about the LED processor ("NovaStar VX600, input 5120 × 1080").
  String processor;

  /// The layout it shows live.
  String layoutId;

  /// Videos play with sound on this output.
  bool sound;

  /// A grid with the canvas size, to line up the processor and the cabinets.
  bool testPattern;
  int cabinetW;
  int cabinetH;

  Size get size => Size(width.toDouble(), height.toDouble());

  String get sizeLabel => '$width × $height';

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'screenId': screenId,
        'width': width,
        'height': height,
        'fit': fit,
        'brightness': brightness,
        'processor': processor,
        'layoutId': layoutId,
        'sound': sound,
        'testPattern': testPattern,
        'cabinetW': cabinetW,
        'cabinetH': cabinetH,
        'rx': rx,
        'ry': ry,
        'rw': rw,
        'rh': rh,
      };

  factory LedOutput.fromJson(Map<String, dynamic> j) => LedOutput(
        id: j['id'] as String? ?? LedIds.next('o'),
        name: j['name'] as String? ?? 'LED output',
        screenId: j['screenId'] as String?,
        width: _int(j['width'], 1920).clamp(64, 16384),
        height: _int(j['height'], 1080).clamp(64, 16384),
        fit: j['fit'] as String? ?? 'contain',
        brightness: _dbl(j['brightness'], 1.0).clamp(0.1, 1.0),
        processor: j['processor'] as String? ?? '',
        layoutId: j['layoutId'] as String? ?? '',
        sound: j['sound'] == true,
        testPattern: j['testPattern'] == true,
        cabinetW: _int(j['cabinetW'], 0),
        cabinetH: _int(j['cabinetH'], 0),
        rx: _dbl(j['rx'], 0).clamp(0.0, 0.99),
        ry: _dbl(j['ry'], 0).clamp(0.0, 0.99),
        rw: _dbl(j['rw'], 1).clamp(0.01, 1.0),
        rh: _dbl(j['rh'], 1).clamp(0.01, 1.0),
      );

  /// Splits one layout across [cols] × [rows] outputs (one per cable or processor input), each
  /// [width] × [height] pixels, named "[name] 1", "[name] 2"… left to right, top to bottom.
  static List<LedOutput> split({required String name, required String layoutId, required int cols, required int rows, required int width, required int height}) => [
        for (var r = 0; r < rows; r++)
          for (var c = 0; c < cols; c++)
            LedOutput(
              id: LedIds.next('o'),
              name: '$name ${r * cols + c + 1}',
              layoutId: layoutId,
              width: width,
              height: height,
              rx: c / cols,
              ry: r / rows,
              rw: 1 / cols,
              rh: 1 / rows,
            ),
      ];

  LedOutput copy() => LedOutput.fromJson(toJson());
}

/// One message over everything, on the outputs chosen.
class LedEmergency {
  const LedEmergency({
    this.on = false,
    this.headline = '',
    this.line2 = '',
    this.color = 'red',
    this.outputs = const [],
    this.by = '',
    this.since = 0,
  });

  final bool on;
  final String headline;
  final String line2;

  /// red | amber | blue
  final String color;

  /// Output ids it covers: LED output ids, 'main' (main output) and 'stage' (stage display). Empty = all.
  final List<String> outputs;
  final String by;
  final int since;

  bool covers(String outputId) => on && (outputs.isEmpty || outputs.contains(outputId));

  Color get background => switch (color) {
        'amber' => const Color(0xFF8A5300),
        'blue' => const Color(0xFF0E3A7A),
        _ => const Color(0xFF7A0E0E),
      };

  static const presets = <(String, String, String)>[
    ('Evacuate', 'Please remain calm and follow the ushers to the nearest exit.', 'Exits: main doors, side doors, back of the hall'),
    ('Medical', 'Is there a doctor or nurse in the hall?', 'Please come to the front, the ushers will guide you'),
    ('Parents', "Parents of the Children's Church, please come to the children's area.", ''),
    ('Vehicle', 'The owner of the car blocking the gate, please move it.', ''),
    ('Technical', 'Please bear with us, we will continue shortly.', ''),
  ];

  LedEmergency copyWith({bool? on, String? headline, String? line2, String? color, List<String>? outputs, String? by, int? since}) => LedEmergency(
        on: on ?? this.on,
        headline: headline ?? this.headline,
        line2: line2 ?? this.line2,
        color: color ?? this.color,
        outputs: outputs ?? this.outputs,
        by: by ?? this.by,
        since: since ?? this.since,
      );

  Map<String, dynamic> toJson() => {'on': on, 'headline': headline, 'line2': line2, 'color': color, 'outputs': outputs, 'by': by, 'since': since};

  factory LedEmergency.fromJson(Map<String, dynamic> j) => LedEmergency(
        on: j['on'] == true,
        headline: j['headline'] as String? ?? '',
        line2: j['line2'] as String? ?? '',
        color: j['color'] as String? ?? 'red',
        outputs: ((j['outputs'] as List?) ?? const []).map((e) => '$e').toList(),
        by: j['by'] as String? ?? '',
        since: _int(j['since'], 0),
      );
}

/// What the output windows need, sent with every update from the laptop.
class LedSnapshot {
  const LedSnapshot({this.layouts = const {}, this.outputs = const [], this.zoneStart = const {}, this.emergency = const LedEmergency(), this.themes = const {}});

  /// Layouts that are live on some output, by id.
  final Map<String, LedLayout> layouts;
  final List<LedOutput> outputs;

  /// When each cycling zone started ('layoutId/zoneId' → ms since epoch); see [LedTiming].
  final Map<String, int> zoneStart;
  final LedEmergency emergency;

  /// Slide themes used by live-slide zones, by theme id.
  final Map<int, Map<String, dynamic>> themes;

  static const empty = LedSnapshot();

  LedOutput? output(String id) {
    for (final o in outputs) {
      if (o.id == id) return o;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'layouts': {for (final e in layouts.entries) e.key: e.value.toJson()},
        'outputs': outputs.map((o) => o.toJson()).toList(),
        'zoneStart': zoneStart,
        'emergency': emergency.toJson(),
        'themes': {for (final e in themes.entries) '${e.key}': e.value},
      };

  factory LedSnapshot.fromJson(Map<String, dynamic> j) {
    final layouts = <String, LedLayout>{};
    final lj = j['layouts'];
    if (lj is Map) {
      for (final e in lj.entries) {
        layouts['${e.key}'] = LedLayout.fromJson(Map<String, dynamic>.from(e.value as Map));
      }
    }
    final themes = <int, Map<String, dynamic>>{};
    final tj = j['themes'];
    if (tj is Map) {
      for (final e in tj.entries) {
        final id = int.tryParse('${e.key}');
        if (id != null && e.value is Map) themes[id] = Map<String, dynamic>.from(e.value as Map);
      }
    }
    final starts = <String, int>{};
    final sj = j['zoneStart'];
    if (sj is Map) {
      for (final e in sj.entries) {
        starts['${e.key}'] = _int(e.value, 0);
      }
    }
    return LedSnapshot(
      layouts: layouts,
      outputs: ((j['outputs'] as List?) ?? const []).map((e) => LedOutput.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      zoneStart: starts,
      emergency: j['emergency'] is Map ? LedEmergency.fromJson(Map<String, dynamic>.from(j['emergency'] as Map)) : const LedEmergency(),
      themes: themes,
    );
  }
}

/// Which item a cycling zone shows: every window works it out from the same start time,
/// so all screens change together without being told each time.


/// Short unique ids for layouts, zones and outputs.
class LedIds {
  LedIds._();

  static int _n = 0;

  static String next(String prefix) {
    _n++;
    return '$prefix${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}$_n';
  }
}

/// Ready-made layouts, in fractions of the canvas, to start a design from.
class LedTemplates {
  LedTemplates._();

  static const canvasPresets = <(String, int, int)>[
    ('Full HD', 1920, 1080),
    ('2K', 2560, 1440),
    ('4K UHD', 3840, 2160),
    ('Custom LED', 5120, 1080),
    ('Ultra-wide LED', 7680, 2160),
  ];

  /// (name, [(kind, left, top, width, height) as fractions]).
  static const all = <(String, List<(ZoneKind, double, double, double, double)>)>[
    ('Full screen · live slides', [(ZoneKind.live, 0.0, 0.0, 1.0, 1.0)]),
    ('Camera · Lyrics · Announcements', [
      (ZoneKind.camera, 0.0, 0.0, 0.25, 1.0),
      (ZoneKind.live, 0.25, 0.0, 0.5, 1.0),
      (ZoneKind.announcements, 0.75, 0.0, 0.25, 1.0),
    ]),
    ('Lyrics · Announcements', [(ZoneKind.live, 0.0, 0.0, 0.66, 1.0), (ZoneKind.announcements, 0.66, 0.0, 0.34, 1.0)]),
    ('Sermon · Camera + Bible verse', [(ZoneKind.camera, 0.0, 0.0, 0.6, 1.0), (ZoneKind.scripture, 0.6, 0.0, 0.4, 1.0)]),
    ('Lyrics with ticker', [(ZoneKind.live, 0.0, 0.0, 1.0, 0.86), (ZoneKind.ticker, 0.0, 0.86, 1.0, 0.14)]),
    ('Countdown · Welcome', [(ZoneKind.countdown, 0.0, 0.0, 0.35, 1.0), (ZoneKind.announcements, 0.35, 0.0, 0.65, 1.0)]),
  ];

  /// A new layout from template [t] on a [w] × [h] canvas.
  static LedLayout build(String name, int w, int h, List<(ZoneKind, double, double, double, double)> t) {
    final layout = LedLayout(id: LedIds.next('l'), name: name, width: w, height: h);
    for (final (kind, l, top, fw, fh) in t) {
      layout.zones.add(LedZone.create(kind, Rect.fromLTWH((l * w).roundToDouble(), (top * h).roundToDouble(), (fw * w).roundToDouble(), (fh * h).roundToDouble())));
    }
    return layout;
  }

  /// Snaps [v] to the grid, and to any of [edges] within [reach] pixels.
  static double snap(double v, {double grid = 16, List<double> edges = const [], double reach = 12}) {
    for (final e in edges) {
      if ((v - e).abs() <= reach) return e;
    }
    return grid <= 1 ? v.roundToDouble() : (v / grid).round() * grid;
  }
}
