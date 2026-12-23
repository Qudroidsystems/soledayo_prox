import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show timeDilation;
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../core/storage.dart';
import '../../widgets/cockpit_widgets.dart';

/// Settings › Appearance: the look of the console, separate from the slide themes.
class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  /// Rebuilds the console theme from the saved choices (look, glass, brand colour, corners).
  static void apply() {
    applyMotion();
    Get.changeTheme(Cockpit.themeNamed(Store.themeName));
  }

  /// Animation speed for the whole console.
  static void applyMotion() {
    timeDilation = switch (Store.motion) { 'relaxed' => 1.3, 'snappy' => 0.6, _ => 1.0 };
  }

  static const brands = <(String, int)>[
    ('Theme', 0),
    ('Indigo', 0xFF6E7BFF),
    ('Violet', 0xFF9B6BFF),
    ('Blue', 0xFF3D8BFF),
    ('Teal', 0xFF14B8A6),
    ('Emerald', 0xFF22C55E),
    ('Rose', 0xFFF43F5E),
    ('Gold', 0xFFE0A526),
  ];

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  void _set(Future<void> Function() save) async {
    await save();
    AppearanceSettings.apply();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final glass = Store.uiStyle == 'glass';
    Widget row(String label, Widget child, {String? hint}) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            SizedBox(
              width: 130,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: TextStyle(color: k.text, fontSize: 12.5, fontWeight: FontWeight.w600)),
                if (hint != null) Text(hint, style: TextStyle(color: k.muted, fontSize: 10.5)),
              ]),
            ),
            Expanded(child: Align(alignment: Alignment.centerLeft, child: child)),
          ]),
        );
    Widget choices(String value, List<(String, String, IconData)> items, Future<void> Function(String) save) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final it in items) SoftChip(label: it.$2, icon: it.$3, selected: value == it.$1, onTap: () => _set(() => save(it.$1))),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Appearance', style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14)),
      const SizedBox(height: 2),
      Text('How the console looks. The slides on the screens are not affected.', style: TextStyle(color: k.muted, fontSize: 12)),
      row(
        'Style',
        choices(Store.uiStyle, const [
          ('solid', 'Solid', Icons.crop_square_rounded),
          ('glass', 'Glass', Icons.blur_on_rounded),
        ], Store.setUiStyle),
        hint: 'Glass: frosted, see-through',
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: glass
            ? row(
                'Frost',
                SizedBox(
                  width: 280,
                  child: Slider(
                    value: Store.glassBlur.clamp(4, 40),
                    min: 4,
                    max: 40,
                    divisions: 9,
                    label: Store.glassBlur.round().toString(),
                    onChanged: (v) => _set(() => Store.setGlassBlur(v)),
                  ),
                ),
                hint: 'How much the glass blurs',
              )
            : const SizedBox(width: double.infinity),
      ),
      row(
        'Brand colour',
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final b in AppearanceSettings.brands)
            _Swatch(
              name: b.$1,
              color: b.$2 == 0 ? Cockpit.byName(Store.themeName).brand : Color(b.$2),
              selected: Store.brandColor == b.$2,
              onTap: () => _set(() => Store.setBrandColor(b.$2)),
            ),
        ]),
        hint: 'Selection, tabs, toggles',
      ),
      row(
        'Corners',
        choices(Store.corners, const [
          ('compact', 'Compact', Icons.crop_din_rounded),
          ('standard', 'Standard', Icons.rounded_corner_rounded),
          ('round', 'Round', Icons.circle_outlined),
        ], Store.setCorners),
      ),
      row(
        'Animations',
        choices(Store.motion == 'full' ? 'normal' : Store.motion, const [
          ('relaxed', 'Relaxed', Icons.slow_motion_video_rounded),
          ('normal', 'Normal', Icons.play_circle_outline_rounded),
          ('snappy', 'Snappy', Icons.bolt_rounded),
        ], (v) => Store.setMotion(v == 'normal' ? 'full' : v)),
      ),
    ]);
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.name, required this.color, required this.selected, required this.onTap});

  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Tooltip(
      message: name,
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutBack,
            width: selected ? 30 : 26,
            height: selected ? 30 : 26,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: [Color.lerp(color, Colors.white, 0.2)!, color], begin: Alignment.topLeft, end: Alignment.bottomRight),
              border: Border.all(color: selected ? k.text : Colors.white.withValues(alpha: 0.15), width: selected ? 2 : 1),
              boxShadow: [if (selected) BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 10)],
            ),
            child: name == 'Theme' ? Icon(Icons.auto_awesome_rounded, size: 13, color: Colors.white.withValues(alpha: 0.9)) : null,
          ),
        ),
      ),
    );
  }
}
