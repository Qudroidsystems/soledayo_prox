import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/screen_geometry.dart';
import '../../services/screen_props.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/output_geometry.dart';
import '../../widgets/screen_props_layer.dart';
import 'feature_kit.dart';

/// Tools › Screens & overlays › Projector fit: corner pin (keystone), soft edges (edge blending) and flip
/// for each output window. Changes show on the screen while you drag, so it is best done with the grid on.
class ProjectorFitDialog extends StatefulWidget {
  const ProjectorFitDialog({super.key});

  static const color = Color(0xFF16A3C9);

  static Future<void> open(BuildContext context) async {
    if (!Presenter.to.may('screens.setup', 'fitting the screens')) return;
    await FeatureDialog.open(context, const ProjectorFitDialog());
  }

  @override
  State<ProjectorFitDialog> createState() => _ProjectorFitDialogState();
}

class _ProjectorFitDialogState extends State<ProjectorFitDialog> {
  final g = ScreenGeometry.to;
  String window = 'main';
  String corner = 'tl';

  Map<String, String> get windows => {
        'main': 'Audience screen',
        'stage': 'Stage display',
        if (Get.isRegistered<LedWall>())
          for (final o in LedWall.to.outputs) 'led:${o.id}': o.name,
      };

  ScreenFit get fit => g.of(window);

  void _set(ScreenFit f, {bool keep = true}) => g.set(window, f, keep: keep);

  /// The grid on the screen being fitted (audience screen and stage display; LED outputs have their own).
  bool get _gridOn {
    final t = ScreenProps.to.testOn.value;
    return t == 'both' || t == window;
  }

  void _toggleGrid() {
    final s = ScreenProps.to;
    if (_gridOn) {
      s.setTest('');
    } else {
      s.setTest(window, kind: 'grid');
    }
  }

  void _nudge(double dx, double dy) {
    final o = fit.corner(corner);
    _set(fit.withCorner(corner, o + Offset(dx, dy)));
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: CLabel(t));

    return FeatureDialog(
      icon: CupertinoIcons.perspective,
      title: 'Projector fit',
      subtitle: 'Corner pin, soft edges and flip for each screen',
      color: ProjectorFitDialog.color,
      width: 820,
      child: Obx(() {
        g.fits.length;
        ScreenProps.to.testOn.value;
        final f = fit;
        final ws = windows;
        if (!ws.containsKey(window)) window = 'main';
        final ledWindow = window.startsWith('led:');
        return SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in ws.entries)
                ChoiceChip(
                  label: Text(e.value + (g.of(e.key).isNone ? '' : ' •')),
                  selected: window == e.key,
                  onSelected: (_) => setState(() => window = e.key),
                ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              if (!ledWindow)
                OutlinedButton.icon(
                  onPressed: _toggleGrid,
                  icon: Icon(_gridOn ? Icons.grid_off_rounded : Icons.grid_on_rounded, size: 18),
                  label: Text(_gridOn ? 'Hide the grid' : 'Show the grid on this screen'),
                )
              else
                Expanded(child: Text('Turn on this LED output\'s test pattern in LED & displays to see its edges.', style: TextStyle(color: k.muted, fontSize: 12))),
              if (!ledWindow) const Spacer(),
              TextButton.icon(
                onPressed: f.isNone ? null : () => g.reset(window),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Reset this screen'),
              ),
            ]),
            head('Corner pin'),
            Text('Drag a corner until the picture lines up with the edges of the screen. Arrow buttons move the chosen corner a little.',
                style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(height: 8),
            AspectRatio(aspectRatio: 16 / 9, child: _PinEditor(fit: f, selected: corner, onSelect: (c) => setState(() => corner = c), onChanged: _set)),
            const SizedBox(height: 8),
            Row(children: [
              for (final c in const {'tl': 'Top left', 'tr': 'Top right', 'bl': 'Bottom left', 'br': 'Bottom right'}.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(label: Text(c.value), selected: corner == c.key, onSelected: (_) => setState(() => corner = c.key)),
                ),
              const Spacer(),
              for (final n in [(Icons.arrow_back_rounded, -1.0, 0.0), (Icons.arrow_upward_rounded, 0.0, -1.0), (Icons.arrow_downward_rounded, 0.0, 1.0), (Icons.arrow_forward_rounded, 1.0, 0.0)])
                IconButton(icon: Icon(n.$1, size: 18), onPressed: () => _nudge(n.$2 * 0.002, n.$3 * 0.002)),
            ]),
            head('Soft edges'),
            Text('For two or more projectors whose pictures overlap: fade each picture where it meets the next one. '
                'Give each projector its own output showing its part with a little overlap (LED & displays › Outputs), '
                'then set the fade to the width of the overlap.',
                style: TextStyle(color: k.muted, fontSize: 12)),
            for (final e in const {'left': 'Left', 'right': 'Right', 'top': 'Top', 'bottom': 'Bottom'}.entries)
              _slider(k, e.value, switch (e.key) { 'left' => f.left, 'right' => f.right, 'top' => f.top, _ => f.bottom }, 0, 0.35,
                  (v) => switch (e.key) {
                        'left' => f.copyWith(left: v),
                        'right' => f.copyWith(right: v),
                        'top' => f.copyWith(top: v),
                        _ => f.copyWith(bottom: v),
                      },
                  label: (v) => v == 0 ? 'Off' : '${(v * 100).toStringAsFixed(1)}%  ·  ${(v * (e.key == 'left' || e.key == 'right' ? 1920 : 1080)).round()} px at HD'),
            _slider(k, 'Projector gamma', f.gamma, 1.0, 3.0, (v) => f.copyWith(gamma: v),
                label: (v) => '${v.toStringAsFixed(2)}  ·  raise it if the overlap looks too bright, lower it if it looks dark'),
            head('Flip'),
            Row(children: [
              Switch(value: f.flipH, onChanged: (v) => _set(f.copyWith(flipH: v))),
              Text('Mirror left to right (rear projection)', style: TextStyle(color: k.text, fontSize: 13)),
              const SizedBox(width: 20),
              Switch(value: f.flipV, onChanged: (v) => _set(f.copyWith(flipV: v))),
              Text('Upside down (ceiling mount)', style: TextStyle(color: k.text, fontSize: 13)),
            ]),
            const SizedBox(height: 8),
          ]),
        );
      }),
    );
  }

  Widget _slider(Cockpit k, String name, double value, double min, double max, ScreenFit Function(double) make, {required String Function(double) label}) =>
      Row(children: [
        SizedBox(width: 130, child: Text(name, style: TextStyle(color: k.text, fontSize: 12))),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: (v) => _set(make(v), keep: false),
            onChangeEnd: (_) => g.save(),
          ),
        ),
        SizedBox(width: 290, child: Text(label(value), style: TextStyle(color: k.muted, fontSize: 11))),
      ]);
}

/// The corner-pin editor: the screen as a box, the picture's corners as handles to drag.
class _PinEditor extends StatelessWidget {
  const _PinEditor({required this.fit, required this.selected, required this.onSelect, required this.onChanged});

  final ScreenFit fit;
  final String selected;
  final ValueChanged<String> onSelect;
  final void Function(ScreenFit f, {bool keep}) onChanged;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return LayoutBuilder(builder: (context, box) {
      final size = box.biggest;
      // The screen sits inside with room around it, so corners can be pulled outside too.
      const pad = 0.12;
      final inner = Rect.fromLTWH(size.width * pad, size.height * pad, size.width * (1 - 2 * pad), size.height * (1 - 2 * pad));
      Offset toPx(Offset frac) => Offset(inner.left + frac.dx * inner.width, inner.top + frac.dy * inner.height);
      final quad = fit.quad;
      const names = ['tl', 'tr', 'br', 'bl'];
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: ColoredBox(
          color: Colors.black,
          child: Stack(children: [
            // The screen's edges.
            Positioned.fromRect(rect: inner, child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: k.muted.withValues(alpha: 0.6))))),
            // The picture as it will land: the grid, warped.
            Positioned.fromRect(
              rect: inner,
              child: OutputGeometry(fit: fit.copyWith(left: 0, right: 0, top: 0, bottom: 0).toJson(), child: const ScreenTestPattern(kind: 'grid')),
            ),
            for (var i = 0; i < 4; i++)
              Positioned(
                left: toPx(quad[i]).dx - 14,
                top: toPx(quad[i]).dy - 14,
                child: GestureDetector(
                  onTapDown: (_) => onSelect(names[i]),
                  onPanStart: (_) => onSelect(names[i]),
                  onPanUpdate: (d) {
                    final base = names[i] == 'tl'
                        ? Offset.zero
                        : names[i] == 'tr'
                            ? const Offset(1, 0)
                            : names[i] == 'br'
                                ? const Offset(1, 1)
                                : const Offset(0, 1);
                    final now = quad[i] + Offset(d.delta.dx / inner.width, d.delta.dy / inner.height);
                    onChanged(fit.withCorner(names[i], now - base), keep: false);
                  },
                  onPanEnd: (_) => ScreenGeometry.to.save(),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (selected == names[i] ? ProjectorFitDialog.color : Colors.white).withValues(alpha: 0.85),
                        border: Border.all(color: Colors.black54, width: 2),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
    });
  }
}
