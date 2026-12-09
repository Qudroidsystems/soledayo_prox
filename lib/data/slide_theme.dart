import 'dart:convert';

import 'package:flutter/material.dart';

/// How words are placed on the screen.
enum ThemeAlign {
  center('Centre'),
  top('Top'),
  bottom('Bottom'),
  lowerThird('Lower third'),
  left('Left');

  const ThemeAlign(this.label);
  final String label;

  static ThemeAlign byName(String? n) => ThemeAlign.values.firstWhere((a) => a.name == n, orElse: () => ThemeAlign.center);
}

/// Where the words sit: the whole screen, or a designed box over the background / preacher video.
enum TextLayout {
  full('Full screen'),
  lowerThird('Lower third'),
  sidePanel('Side panel'),
  card('Centre card'),
  split('Split screen'),
  banner('Top banner');

  const TextLayout(this.label);
  final String label;

  /// Layouts that leave the background (a video of the preacher, the camera) showing around the words.
  bool get overVideo => this != TextLayout.full;

  static TextLayout byName(String? n) => TextLayout.values.firstWhere((a) => a.name == n, orElse: () => TextLayout.full);
}

/// How the words arrive on the screen ('' = the operator's transition).
class Entrances {
  Entrances._();

  static const all = {
    '': "Operator's transition",
    'fade': 'Fade',
    'rise': 'Rise',
    'blur': 'Blur in',
    'wipe': 'Wipe',
    'reveal': 'Reveal',
    'slideLeft': 'Slide in',
    'zoom': 'Zoom',
  };
}

/// What is behind the words.
enum BackgroundKind {
  preset('Gradient'),
  color('Colour'),
  image('Picture'),
  video('Moving video'),
  motion('Moving light');

  const BackgroundKind(this.label);
  final String label;

  static BackgroundKind byName(String? n) => BackgroundKind.values.firstWhere((a) => a.name == n, orElse: () => BackgroundKind.preset);
}

/// A slide look (like ProPresenter / EasyWorship themes): font, size, colour, position, background.
class SlideTheme {
  const SlideTheme({
    this.id,
    required this.name,
    this.font = 'Poppins',
    this.size = 1.0,
    this.color = 0xFFFFFFFF,
    this.align = ThemeAlign.center,
    this.uppercase = false,
    this.bold = true,
    this.shadow = true,
    this.band = false,
    this.dim = 0.25,
    this.bgKind = BackgroundKind.preset,
    this.bgPreset = 0,
    this.bgColor = 0xFF000000,
    this.bgMedia = '',
    this.footer = true,
    this.layout = TextLayout.full,
    this.panelColor = 0xFF0B1220,
    this.panelOpacity = 0.78,
    this.accent = 0xFFFFC14D,
    this.glass = false,
    this.entrance = '',
    this.group = '',
    this.extra = const {},
  });

  /// Operator settings laid over the theme for scripture: 'bg' (the Bible background: solid,
  /// gradient, picture or video) and 'anim' (how the words arrive: word by word, line by line…).
  final Map<String, dynamic> extra;

  final int? id;
  final String name;
  final String font;

  /// Text size: 1.0 = normal; 0.6 – 1.6.
  final double size;
  final int color;
  final ThemeAlign align;
  final bool uppercase;
  final bool bold;
  final bool shadow;

  /// A dark band behind the words (good for lower thirds and busy pictures).
  final bool band;

  /// Darkens a picture / video background so the words stay readable (0 – 0.8).
  final double dim;

  final BackgroundKind bgKind;
  final int bgPreset; // SlideBackgrounds.presets index
  final int bgColor;
  final String bgMedia; // file name in the media folder

  /// Show the credit line (song title / Bible reference).
  final bool footer;

  /// Where the words sit, and the box they sit in (layouts other than full screen).
  final TextLayout layout;
  final int panelColor;
  final double panelOpacity;

  /// The colour of the reference tag and lines (scripture references, song titles).
  final int accent;

  /// Frosted glass: the background shows through the box, blurred.
  final bool glass;

  /// How the words arrive ('' = the operator's transition); see [Entrances].
  final String entrance;

  /// Which kind of programme the template is for, in the gallery ("Sermon & scripture", "Worship"…).
  final String group;

  Color get textColor => Color(color);

  SlideTheme copyWith({
    int? id,
    String? name,
    String? font,
    double? size,
    int? color,
    ThemeAlign? align,
    bool? uppercase,
    bool? bold,
    bool? shadow,
    bool? band,
    double? dim,
    BackgroundKind? bgKind,
    int? bgPreset,
    int? bgColor,
    String? bgMedia,
    bool? footer,
    TextLayout? layout,
    int? panelColor,
    double? panelOpacity,
    int? accent,
    bool? glass,
    String? entrance,
    String? group,
    Map<String, dynamic>? extra,
  }) =>
      SlideTheme(
        id: id ?? this.id,
        name: name ?? this.name,
        font: font ?? this.font,
        size: size ?? this.size,
        color: color ?? this.color,
        align: align ?? this.align,
        uppercase: uppercase ?? this.uppercase,
        bold: bold ?? this.bold,
        shadow: shadow ?? this.shadow,
        band: band ?? this.band,
        dim: dim ?? this.dim,
        bgKind: bgKind ?? this.bgKind,
        bgPreset: bgPreset ?? this.bgPreset,
        bgColor: bgColor ?? this.bgColor,
        bgMedia: bgMedia ?? this.bgMedia,
        footer: footer ?? this.footer,
        layout: layout ?? this.layout,
        panelColor: panelColor ?? this.panelColor,
        panelOpacity: panelOpacity ?? this.panelOpacity,
        accent: accent ?? this.accent,
        glass: glass ?? this.glass,
        entrance: entrance ?? this.entrance,
        group: group ?? this.group,
        extra: extra ?? this.extra,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'font': font,
        'size': size,
        'color': color,
        'align': align.name,
        'uppercase': uppercase,
        'bold': bold,
        'shadow': shadow,
        'band': band,
        'dim': dim,
        'bgKind': bgKind.name,
        'bgPreset': bgPreset,
        'bgColor': bgColor,
        'bgMedia': bgMedia,
        'footer': footer,
        'layout': layout.name,
        'panelColor': panelColor,
        'panelOpacity': panelOpacity,
        'accent': accent,
        'glass': glass,
        'entrance': entrance,
        'group': group,
        if (extra.isNotEmpty) 'x': extra,
      };

  factory SlideTheme.fromJson(Map<String, dynamic> j) => SlideTheme(
        id: (j['id'] as num?)?.toInt(),
        name: j['name'] as String? ?? 'Theme',
        font: j['font'] as String? ?? 'Poppins',
        size: ((j['size'] as num?) ?? 1.0).toDouble().clamp(0.5, 2.0),
        color: (j['color'] as num?)?.toInt() ?? 0xFFFFFFFF,
        align: ThemeAlign.byName(j['align'] as String?),
        uppercase: j['uppercase'] == true,
        bold: j['bold'] != false,
        shadow: j['shadow'] != false,
        band: j['band'] == true,
        dim: ((j['dim'] as num?) ?? 0.25).toDouble().clamp(0.0, 0.9),
        bgKind: BackgroundKind.byName(j['bgKind'] as String?),
        bgPreset: (j['bgPreset'] as num?)?.toInt() ?? 0,
        bgColor: (j['bgColor'] as num?)?.toInt() ?? 0xFF000000,
        bgMedia: j['bgMedia'] as String? ?? '',
        footer: j['footer'] != false,
        layout: TextLayout.byName(j['layout'] as String?),
        panelColor: (j['panelColor'] as num?)?.toInt() ?? 0xFF0B1220,
        panelOpacity: ((j['panelOpacity'] as num?) ?? 0.78).toDouble().clamp(0.0, 1.0),
        accent: (j['accent'] as num?)?.toInt() ?? 0xFFFFC14D,
        glass: j['glass'] == true,
        entrance: Entrances.all.containsKey(j['entrance']) ? j['entrance'] as String : '',
        group: j['group'] as String? ?? '',
        extra: j['x'] is Map ? Map<String, dynamic>.from(j['x'] as Map) : const {},
      );

  String encode() => jsonEncode(toJson());

  static SlideTheme decode(String s) {
    try {
      return SlideTheme.fromJson(Map<String, dynamic>.from(jsonDecode(s) as Map));
    } catch (_) {
      return const SlideTheme(name: 'Classic');
    }
  }

  /// Themes put into a new library.
  static const builtIn = [
    SlideTheme(name: 'Classic', bgPreset: 0),
    SlideTheme(name: 'Scripture', align: ThemeAlign.left, bold: false, size: 0.85, bgPreset: 1, color: 0xFFFFFFFF),
    SlideTheme(name: 'Sunrise', bgPreset: 2, font: 'Montserrat'),
    SlideTheme(name: 'Bold caps', font: 'Anton', uppercase: true, bold: false, size: 1.1, bgPreset: 4),
    SlideTheme(name: 'Lower third', align: ThemeAlign.lowerThird, band: true, size: 0.6, bgKind: BackgroundKind.color, bgColor: 0xFF000000, footer: false),
  ];

  /// The template gallery: ready-made looks for different programmes. Adding one copies it into
  /// the church's own themes, where it can be changed.
  static const gallery = [
    // ---- sermon & scripture (over the preacher's video or a picture)
    SlideTheme(name: 'Scripture · Side panel', group: 'Sermon & scripture', layout: TextLayout.sidePanel, align: ThemeAlign.left, bold: false, size: 0.9,
        panelColor: 0xFF0B1220, panelOpacity: 0.82, accent: 0xFFFFC14D, glass: true, entrance: 'slideLeft', font: 'Inter', bgPreset: 0, shadow: false),
    SlideTheme(name: 'Scripture · Lower third', group: 'Sermon & scripture', layout: TextLayout.lowerThird, bold: false, size: 0.85,
        panelColor: 0xFF000000, panelOpacity: 0.7, accent: 0xFFFFC14D, entrance: 'rise', font: 'Inter', bgPreset: 5, shadow: false),
    SlideTheme(name: 'Scripture · Glass card', group: 'Sermon & scripture', layout: TextLayout.card, bold: false, size: 0.9,
        panelColor: 0xFF101828, panelOpacity: 0.55, accent: 0xFF7DD3FC, glass: true, entrance: 'blur', font: 'Montserrat', bgPreset: 1, shadow: false),
    SlideTheme(name: 'Scripture · Split screen', group: 'Sermon & scripture', layout: TextLayout.split, bold: false, size: 0.9,
        panelColor: 0xFF14110F, panelOpacity: 0.96, accent: 0xFFE8B04B, entrance: 'wipe', font: 'Playfair Display', bgPreset: 2, shadow: false),
    SlideTheme(name: 'Scripture · Full screen', group: 'Sermon & scripture', align: ThemeAlign.left, bold: false, size: 0.85, accent: 0xFFFFC14D,
        entrance: 'reveal', font: 'Roboto Slab', bgPreset: 0),
    SlideTheme(name: 'Sermon point · Banner', group: 'Sermon & scripture', layout: TextLayout.banner, uppercase: true, size: 0.9, font: 'Oswald',
        panelColor: 0xFF7A1F12, panelOpacity: 0.92, accent: 0xFFFFFFFF, entrance: 'wipe', bgPreset: 5, shadow: false, footer: false),
    // ---- worship
    SlideTheme(name: 'Worship · Classic', group: 'Worship', bgPreset: 0, entrance: 'fade'),
    SlideTheme(name: 'Worship · Lower third (camera)', group: 'Worship', layout: TextLayout.lowerThird, size: 0.8, panelColor: 0xFF000000, panelOpacity: 0.55,
        accent: 0xFF4FC3F7, entrance: 'rise', footer: false, bgPreset: 6),
    SlideTheme(name: 'Worship · Bold caps', group: 'Worship', font: 'Anton', uppercase: true, bold: false, size: 1.1, bgPreset: 4, entrance: 'zoom'),
    SlideTheme(name: 'Worship · Soft glow', group: 'Worship', font: 'Montserrat', size: 0.95, bgPreset: 1, entrance: 'blur'),
    SlideTheme(name: 'Worship · Clean white', group: 'Worship', font: 'Inter', color: 0xFF111827, shadow: false, bgKind: BackgroundKind.color, bgColor: 0xFFF5F5F7, entrance: 'fade'),
    // ---- announcements & special programmes
    SlideTheme(name: 'Announcement · Card', group: 'Announcements & events', layout: TextLayout.card, size: 0.9, font: 'Montserrat', panelColor: 0xFF1E1B4B,
        panelOpacity: 0.88, accent: 0xFFFFB020, entrance: 'reveal', bgPreset: 0, shadow: false),
    SlideTheme(name: 'Youth · Neon', group: 'Announcements & events', font: 'Bebas Neue', uppercase: true, bold: false, size: 1.15, color: 0xFF7DF9FF,
        bgKind: BackgroundKind.color, bgColor: 0xFF0A0014, entrance: 'zoom'),
    SlideTheme(name: 'Conference · Lower third', group: 'Announcements & events', layout: TextLayout.lowerThird, font: 'Montserrat', size: 0.8,
        panelColor: 0xFF0E3A7A, panelOpacity: 0.9, accent: 0xFFFFFFFF, entrance: 'slideLeft', bgPreset: 5, shadow: false),
    SlideTheme(name: 'Christmas', group: 'Seasons', font: 'Playfair Display', size: 1.0, color: 0xFFFFF6E0, bgPreset: 4, accent: 0xFFFFD54F, entrance: 'blur'),
    SlideTheme(name: 'Easter · Sunrise', group: 'Seasons', font: 'Playfair Display', size: 1.0, bgPreset: 2, entrance: 'reveal'),
    SlideTheme(name: 'Memorial · Quiet', group: 'Seasons', font: 'Roboto Slab', bold: false, size: 0.85, color: 0xFFE5E7EB, bgPreset: 5, entrance: 'fade'),
  ];
}

/// Theme Studio's finer settings, kept in [SlideTheme.extra]: 's' for full screen and 'lt' for
/// lower third (laid over 's' when the words sit in a lower third).
///
/// Keys: weight (100–900), lineHeight, size, color, refSize (×), refColor, matchVerse,
/// shadowBlur, shadowX, shadowY, shadowColor, shadowOpacity, marginX, marginTop, marginBottom, width (0.4–1).
class ThemeStyle {
  const ThemeStyle(this.m);

  final Map<String, dynamic> m;

  static ThemeStyle of(SlideTheme t) {
    final base = <String, dynamic>{...?(t.extra['s'] as Map?)?.cast<String, dynamic>()};
    if (t.layout == TextLayout.lowerThird || t.align == ThemeAlign.lowerThird) base.addAll({...?(t.extra['lt'] as Map?)?.cast<String, dynamic>()});
    return ThemeStyle(base);
  }

  double _d(String k, double def) => (m[k] as num?)?.toDouble() ?? def;
  int? _i(String k) => (m[k] as num?)?.toInt();

  bool get isEmpty => m.isEmpty;

  FontWeight weight(SlideTheme t) {
    final w = _i('weight');
    if (w == null) return t.bold ? FontWeight.w700 : FontWeight.w500;
    return FontWeight.values[((w.clamp(100, 900) ~/ 100) - 1).clamp(0, 8)];
  }

  double lineHeight(double def) => _d('lineHeight', def).clamp(0.8, 2.4);

  /// Text size multiplier for this placement (else the theme's).
  double size(SlideTheme t) => _d('size', t.size);
  Color color(SlideTheme t) => Color(_i('color') ?? t.color);

  double get refSize => _d('refSize', 1.0).clamp(0.4, 2.0);

  /// The reference / song title colour: the verse colour with "Match verse", else its own, else [def].
  Color refColor(SlideTheme t, Color def) {
    if (m['matchVerse'] == true) return color(t);
    final c = _i('refColor');
    return c == null ? def : Color(c);
  }

  List<Shadow>? shadows(SlideTheme t, {double blur = 18, double dy = 4}) {
    if (!t.shadow) return null;
    final c = Color(_i('shadowColor') ?? 0xFF000000).withValues(alpha: _d('shadowOpacity', 0.55).clamp(0.0, 1.0));
    return [Shadow(color: c, blurRadius: _d('shadowBlur', blur), offset: Offset(_d('shadowX', 0), _d('shadowY', dy)))];
  }

  double marginX(double def) => _d('marginX', def);
  double marginTop(double def) => _d('marginTop', def);
  double marginBottom(double def) => _d('marginBottom', def);

  /// Share of the screen width the words may use.
  double get width => _d('width', 1.0).clamp(0.3, 1.0);
}
