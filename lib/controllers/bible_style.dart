import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../data/slide_theme.dart';

/// What is behind the scripture words, chosen in the Bible toolbar's background popover.
/// kind: 'theme' (the theme's own) | 'solid' | 'gradient' | 'image' | 'video'.
class BibleBackground {
  const BibleBackground({
    this.kind = 'theme',
    this.opacity = 1,
    this.gradientType = 'linear',
    this.color1 = 0xFF3A0B1E,
    this.color2 = 0xFFA21F4F,
    this.angle = 135,
    this.media = '',
    this.fit = 'cover',
    this.loop = true,
  });

  final String kind;
  final double opacity; // 0–1, over black
  final String gradientType; // linear | radial
  final int color1;
  final int color2;
  final double angle; // degrees, 0 = to the right, 90 = down
  final String media; // file in the media folder (picture or video)
  final String fit; // cover | contain | stretch
  final bool loop;

  bool get isTheme => kind == 'theme';

  BibleBackground copyWith({String? kind, double? opacity, String? gradientType, int? color1, int? color2, double? angle, String? media, String? fit, bool? loop}) =>
      BibleBackground(
        kind: kind ?? this.kind,
        opacity: opacity ?? this.opacity,
        gradientType: gradientType ?? this.gradientType,
        color1: color1 ?? this.color1,
        color2: color2 ?? this.color2,
        angle: angle ?? this.angle,
        media: media ?? this.media,
        fit: fit ?? this.fit,
        loop: loop ?? this.loop,
      );

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'opacity': opacity,
        'gtype': gradientType,
        'c1': color1,
        'c2': color2,
        'angle': angle,
        'media': media,
        'fit': fit,
        'loop': loop,
      };

  static BibleBackground fromJson(Map<String, dynamic>? j) {
    if (j == null) return const BibleBackground();
    return BibleBackground(
      kind: '${j['kind'] ?? 'theme'}',
      opacity: ((j['opacity'] as num?) ?? 1).toDouble().clamp(0.0, 1.0),
      gradientType: '${j['gtype'] ?? 'linear'}',
      color1: (j['c1'] as num?)?.toInt() ?? 0xFF3A0B1E,
      color2: (j['c2'] as num?)?.toInt() ?? 0xFFA21F4F,
      angle: ((j['angle'] as num?) ?? 135).toDouble(),
      media: '${j['media'] ?? ''}',
      fit: '${j['fit'] ?? 'cover'}',
      loop: j['loop'] != false,
    );
  }

  /// The gradient to paint (linear at [angle], or radial from the middle).
  Gradient get gradient {
    final a = angle * math.pi / 180;
    final dx = math.cos(a), dy = math.sin(a);
    return gradientType == 'radial'
        ? RadialGradient(colors: [Color(color2), Color(color1)], radius: 0.9)
        : LinearGradient(begin: Alignment(-dx, -dy), end: Alignment(dx, dy), colors: [Color(color1), Color(color2)]);
  }

  BoxFit get boxFit => switch (fit) { 'contain' => BoxFit.contain, 'stretch' => BoxFit.fill, _ => BoxFit.cover };

  /// Ready-made gradients (the swatches under PRESETS).
  static const presets = <(String, int, int)>[
    ('Midnight', 0xFF0B1A33, 0xFF1E3A66),
    ('Violet', 0xFF1E1240, 0xFF4B2C8A),
    ('Crimson', 0xFF3A0B1E, 0xFFA21F4F),
    ('Emerald', 0xFF0B2A1C, 0xFF2E7D4F),
    ('Ocean', 0xFF0B3A5C, 0xFF2D8FCB),
    ('Graphite', 0xFF1A1A1A, 0xFF4A4A4A),
  ];

  /// Angle presets in the dropdown.
  static const angles = <(double, String)>[
    (0, '0° (Right)'),
    (45, '45° (Bottom right)'),
    (90, '90° (Down)'),
    (135, '135° (Bottom right · default)'),
    (180, '180° (Left)'),
    (225, '225° (Top left)'),
    (270, '270° (Up)'),
    (315, '315° (Top right)'),
  ];
}

/// How verses arrive on the screen (the fx button): all at once, word by word, line by line,
/// typed letter by letter, rising or coming into focus; [speed] is words (or lines) per second.
class TextAnimation {
  const TextAnimation({this.kind = 'none', this.speed = 4});

  final String kind; // none | words | lines | typewriter | rise | focus
  final double speed;

  bool get on => kind != 'none';

  static const kinds = {
    'none': 'All at once',
    'words': 'Word by word',
    'lines': 'Line by line',
    'typewriter': 'Typewriter',
    'rise': 'Words rise in',
    'focus': 'Words come into focus',
  };

  Map<String, dynamic> toJson() => {'kind': kind, 'speed': speed};

  static TextAnimation fromJson(Map<String, dynamic>? j) =>
      j == null ? const TextAnimation() : TextAnimation(kind: '${j['kind'] ?? 'none'}', speed: ((j['speed'] as num?) ?? 4).toDouble().clamp(0.5, 20.0));
}

/// The Bible toolbar's settings for scripture on the screens: full screen or lower third,
/// the background (separately for each, or linked), the text animation, Strong's numbers in
/// the verse list. Laid over the scripture theme by [apply]. Kept on this laptop.
class BibleStyle extends GetxController {
  static BibleStyle get to => Get.isRegistered<BibleStyle>() ? Get.find() : Get.put(BibleStyle(), permanent: true);

  static final GetStorage _box = GetStorage();
  static const _key = 'bible_style_v1';

  final RxString layout = 'fs'.obs; // fs | lt
  final RxBool linked = true.obs; // one background for full screen and lower third
  final Rx<BibleBackground> fsBackground = const BibleBackground().obs;
  final Rx<BibleBackground> ltBackground = const BibleBackground().obs;
  final Rx<TextAnimation> animation = const TextAnimation().obs;
  final RxBool strongs = false.obs; // show Strong's numbers in the verse list

  /// Songs: how lyrics appear (word by word…), lines per slide ('auto', '1', '2', '4', '6') and
  /// which language ('primary', 'translation' or 'both').
  final Rx<TextAnimation> songAnimation = const TextAnimation().obs;
  final RxString songLines = 'auto'.obs;
  final RxString songLanguage = 'primary'.obs;

  /// Lines per slide as a number (Auto: four, split evenly).
  int get songMaxLines => int.tryParse(songLines.value) ?? 4;

  /// Called after every change so the screens update (set by the Presenter).
  VoidCallback? onChanged;

  @override
  void onInit() {
    super.onInit();
    try {
      final raw = _box.read<String>(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        layout.value = j['layout'] == 'lt' ? 'lt' : 'fs';
        linked.value = j['linked'] != false;
        fsBackground.value = BibleBackground.fromJson((j['fs'] as Map?)?.cast<String, dynamic>());
        ltBackground.value = BibleBackground.fromJson((j['lt'] as Map?)?.cast<String, dynamic>());
        animation.value = TextAnimation.fromJson((j['anim'] as Map?)?.cast<String, dynamic>());
        strongs.value = j['strongs'] == true;
        songAnimation.value = TextAnimation.fromJson((j['songAnim'] as Map?)?.cast<String, dynamic>());
        songLines.value = const ['auto', '1', '2', '4', '6'].contains(j['songLines']) ? j['songLines'] as String : 'auto';
        songLanguage.value = const ['primary', 'translation', 'both'].contains(j['songLang']) ? j['songLang'] as String : 'primary';
      }
    } catch (_) {}
  }

  void _save() {
    _box.write(_key, jsonEncode({
      'layout': layout.value,
      'linked': linked.value,
      'fs': fsBackground.value.toJson(),
      'lt': ltBackground.value.toJson(),
      'anim': animation.value.toJson(),
      'strongs': strongs.value,
      'songAnim': songAnimation.value.toJson(),
      'songLines': songLines.value,
      'songLang': songLanguage.value,
    }));
    onChanged?.call();
  }

  /// The background being edited: full screen's, or lower third's when not linked.
  BibleBackground get background => layout.value == 'lt' && !linked.value ? ltBackground.value : fsBackground.value;

  void setBackground(BibleBackground b) {
    if (layout.value == 'lt' && !linked.value) {
      ltBackground.value = b;
    } else {
      fsBackground.value = b;
      if (linked.value) ltBackground.value = b;
    }
    _save();
  }

  void setLayout(String v) {
    layout.value = v == 'lt' ? 'lt' : 'fs';
    _save();
  }

  void toggleLinked() {
    linked.value = !linked.value;
    if (linked.value) ltBackground.value = fsBackground.value;
    _save();
  }

  void setAnimation(TextAnimation a) {
    animation.value = a;
    _save();
  }

  void setSongAnimation(TextAnimation a) {
    songAnimation.value = a;
    _save();
  }

  void setSongLines(String v) {
    songLines.value = v;
    _save();
  }

  void setSongLanguage(String v) {
    songLanguage.value = v;
    _save();
  }

  /// The song theme with the song text animation laid over it.
  SlideTheme applySong(SlideTheme t) =>
      songAnimation.value.on ? t.copyWith(extra: {...t.extra, 'anim': songAnimation.value.toJson()}) : t;

  void toggleStrongs() {
    strongs.value = !strongs.value;
    _save();
  }

  /// The scripture theme with these settings laid over it.
  SlideTheme apply(SlideTheme t) {
    final lt = layout.value == 'lt';
    final bg = lt ? (linked.value ? fsBackground.value : ltBackground.value) : fsBackground.value;
    return t.copyWith(
      layout: lt ? TextLayout.lowerThird : (t.layout == TextLayout.lowerThird ? TextLayout.full : t.layout),
      extra: {
        ...t.extra,
        if (!bg.isTheme) 'bg': bg.toJson(),
        if (animation.value.on) 'anim': animation.value.toJson(),
      },
    );
  }
}
