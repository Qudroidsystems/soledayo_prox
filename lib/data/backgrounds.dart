import 'package:flutter/material.dart';

/// Built-in slide backgrounds (phase 2 adds pictures and moving video backgrounds).
class SlideBackground {
  const SlideBackground(this.name, this.colors, {this.begin = Alignment.topLeft, this.end = Alignment.bottomRight});

  final String name;
  final List<Color> colors;
  final Alignment begin;
  final Alignment end;

  Gradient get gradient => LinearGradient(colors: colors, begin: begin, end: end);

  /// The middle colour, for the small swatches in the menu.
  Color get swatch => colors[colors.length ~/ 2];
}

class SlideBackgrounds {
  SlideBackgrounds._();

  static const presets = [
    SlideBackground('Royal night', [Color(0xFF1B2A4A), Color(0xFF2B2550), Color(0xFF3A2350)]),
    SlideBackground('Deep teal', [Color(0xFF0F1A24), Color(0xFF16303A), Color(0xFF0F1A24)], begin: Alignment.topCenter, end: Alignment.bottomCenter),
    SlideBackground('Sunrise', [Color(0xFF3B1F2B), Color(0xFF7A3B2E), Color(0xFFB8692E)], begin: Alignment.bottomLeft, end: Alignment.topRight),
    SlideBackground('Forest', [Color(0xFF0E1F17), Color(0xFF1C3A2A), Color(0xFF0E1F17)]),
    SlideBackground('Crimson', [Color(0xFF2A0B12), Color(0xFF5A1426), Color(0xFF2A0B12)]),
    SlideBackground('Slate', [Color(0xFF1C2128), Color(0xFF2C333D), Color(0xFF1C2128)]),
    SlideBackground('Black', [Color(0xFF000000), Color(0xFF000000)]),
  ];

  static SlideBackground at(int i) => presets[i.clamp(0, presets.length - 1)];
}
