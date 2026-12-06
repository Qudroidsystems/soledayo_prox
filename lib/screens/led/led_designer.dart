import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/led.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/led_canvas.dart';
import '../../widgets/motion.dart';
import 'led_common.dart';
import 'zone_editor.dart';

/// The Screen Designer: a layout's canvas size and its zones, moved and resized by dragging
/// (edges snap to a 16 px grid and to each other) or typed in exact pixels.
class LedDesigner extends StatefulWidget {
  const LedDesigner({super.key});

  @override
  State<LedDesigner> createState() => _LedDesignerState();
}

class _LedDesignerState extends State<LedDesigner> {
  final led = LedWall.to;
  LedLayout? _draft;
  String? _zoneId;
  bool _dirty = false;
  bool _snap = true;
  bool _content = false;

  // Dragging: the zone's rectangle when the drag began, and how far the pointer has moved (canvas px).
  Rect _dragStart = Rect.zero;
  Offset _dragBy = Offset.zero;

  @override
  void initState() {
    super.initState();
    final live = led.liveOf(led.currentOutput);
    final first = live ?? (led.layouts.isEmpty ? null : led.layouts.first);
    if (first != null) _draft = first.copy();
  }

  LedZone? get _zone => _draft?.zone(_zoneId);

  void _edit(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Future<bool> _okToLeave() async {
    if (!_dirty) return true;
    final k = Cockpit.of(context);
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        content: Text('Leave without saving the changes to “${_draft?.name}”?', style: TextStyle(color: k.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Discard changes', style: TextStyle(color: k.red))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _open(LedLayout l) async {
    if (l.id == _draft?.id) return;
    if (!await _okToLeave()) return;
    setState(() {
      _draft = l.copy();
      _zoneId = null;
      _dirty = false;
    });
  }

  void _save() {
    final d = _draft;
    if (d == null) return;
    led.saveLayout(d.copy());
    setState(() => _dirty = false);
  }

  void _revert() {
    final saved = led.layout(_draft?.id);
    if (saved == null) return;
    setState(() {
      _draft = saved.copy();
      _dirty = false;
      if (_draft!.zone(_zoneId) == null) _zoneId = null;
    });
  }

  void _addZone(ZoneKind kind) {
    final d = _draft;
    if (d == null) return;
    // A third of the canvas wide, full height, in the middle — then the operator drags it into place.
    final w = (d.width / 3).roundToDouble(), h = d.height.toDouble();
    final z = LedZone.create(kind, Rect.fromLTWH(((d.width - w) / 2).roundToDouble(), 0, w, h));
    _edit(() {
      d.zones.add(z);
      _zoneId = z.id;
    });
  }

  Future<void> _applyTemplate(String name, List<(ZoneKind, double, double, double, double)> t) async {
    final d = _draft;
    if (d == null) return;
    if (d.zones.isNotEmpty) {
      final k = Cockpit.of(context);
      final ok = await showSmoothDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: k.panel,
          content: Text('Replace the zones of “${d.name}” with “$name”?', style: TextStyle(color: k.text)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace')),
          ],
        ),
      );
      if (ok != true) return;
    }
    final built = LedTemplates.build(name, d.width, d.height, t);
    _edit(() {
      d.zones = built.zones;
      _zoneId = null;
    });
  }

  Future<void> _newLayout() async {
    if (!await _okToLeave()) return;
    if (!mounted) return;
    final made = await showSmoothDialog<LedLayout>(context: context, builder: (_) => const _NewLayoutDialog());
    if (made == null) return;
    led.saveLayout(made);
    setState(() {
      _draft = made.copy();
      _zoneId = null;
      _dirty = false;
    });
  }

  Future<void> _delete() async {
    final d = _draft;
    if (d == null) return;
    final saved = led.layout(d.id);
    if (saved == null) return;
    final k = Cockpit.of(context);
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        content: Text('Delete the layout “${d.name}”?', style: TextStyle(color: k.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Delete', style: TextStyle(color: k.red))),
        ],
      ),
    );
    if (ok != true) return;
    if (led.deleteLayout(saved)) {
      setState(() {
        _draft = led.layouts.isEmpty ? null : led.layouts.first.copy();
        _zoneId = null;
        _dirty = false;
      });
    }
  }

  // =================================================================== snapping

  /// Where a zone starting at [start] with [size] lands: on the canvas edges, another zone's edges, or the grid.
  double _snapStart(double start, double size, double canvas, List<double> edges, double reach) {
    if (!_snap) return start.roundToDouble();
    for (final e in [0.0, ...edges]) {
      if ((start - e).abs() <= reach) return e;
    }
    for (final e in [canvas, ...edges]) {
      if ((start + size - e).abs() <= reach) return e - size;
    }
    return LedTemplates.snap(start);
  }

  double _snapEdge(double v, double canvas, List<double> edges, double reach) {
    if (!_snap) return v.roundToDouble();
    return LedTemplates.snap(v, edges: [0.0, canvas, ...edges], reach: reach);
  }

  List<double> _edgesX(LedZone except) => [for (final z in _draft!.zones) if (z.id != except.id) ...[z.x, z.x + z.w]];

  List<double> _edgesY(LedZone except) => [for (final z in _draft!.zones) if (z.id != except.id) ...[z.y, z.y + z.h]];

  // =================================================================== build

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = _draft;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: 250, child: _left(k)),
      const SizedBox(width: 12),
      Expanded(
        child: d == null
            ? Center(child: CButton('New layout', icon: Icons.add_rounded, color: k.cyan, filled: true, onPressed: _newLayout))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _toolbar(k, d),
                const SizedBox(height: 10),
                Expanded(child: _canvas(k, d)),
                const SizedBox(height: 10),
                SizedBox(height: 168, child: _zoneList(k, d)),
              ]),
      ),
      const SizedBox(width: 12),
      SizedBox(width: 300, child: d == null ? const SizedBox.shrink() : _properties(k, d)),
    ]);
  }

  Widget _left(Cockpit k) => CPanel(
        padding: const EdgeInsets.all(12),
        child: ListView(children: [
          SectionTitle('Layouts', trailing: IconButton(tooltip: 'New layout', icon: Icon(Icons.add_rounded, color: k.cyan), onPressed: _newLayout)),
          Obx(() {
            led.version.value;
            return Column(children: [
              for (final l in led.layouts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: l.id == _draft?.id ? k.cyan.withValues(alpha: 0.12) : k.bezel,
                    borderRadius: BorderRadius.circular(9),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(9),
                      onTap: () => _open(l),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(children: [
                          LayoutThumb(layout: l.id == _draft?.id ? _draft! : l, width: 52),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(l.name + (l.id == _draft?.id && _dirty ? ' •' : ''),
                                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12.5)),
                          ),
                          if (led.outputs.any((o) => o.layoutId == l.id)) CTag('LIVE', color: k.red),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]);
          }),
          const SectionTitle('Add a zone'),
          for (final kind in ZoneKind.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: k.bezel,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _draft == null ? null : () => _addZone(kind),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(children: [
                      Icon(kind.icon, size: 16, color: kind.color),
                      const SizedBox(width: 10),
                      Expanded(child: Text(kind.label, style: TextStyle(color: k.text, fontSize: 12.5))),
                      if (kind == ZoneKind.camera) Text('part 2', style: TextStyle(color: k.muted, fontSize: 10)),
                    ]),
                  ),
                ),
              ),
            ),
          const SectionTitle('Start from'),
          for (final (name, t) in LedTemplates.all)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _draft == null ? null : () => _applyTemplate(name, t),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                  child: Row(children: [
                    LayoutThumb(layout: LedTemplates.build(name, 160, 90, t), width: 40),
                    const SizedBox(width: 10),
                    Expanded(child: Text(name, style: TextStyle(color: k.muted, fontSize: 12))),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: 10),
          Text('Drag a zone to move it; pull its corner to resize. Edges snap to the grid and to each other.', style: TextStyle(color: k.muted, fontSize: 11)),
        ]),
      );

  Widget _toolbar(Cockpit k, LedLayout d) => CPanel(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 240,
            child: TextCommitField(key: ValueKey('name-${d.id}'), label: 'Layout name', value: d.name, onCommit: (v) => _edit(() => d.name = v.trim().isEmpty ? d.name : v.trim())),
          ),
          PopupMenuButton<(int, int)>(
            tooltip: 'Canvas size',
            color: k.panel,
            onSelected: (s) => _edit(() => d.resizeCanvas(s.$1, s.$2)),
            itemBuilder: (_) => [
              for (final (name, w, h) in LedTemplates.canvasPresets)
                PopupMenuItem(value: (w, h), child: Text('$name · $w × $h', style: TextStyle(color: k.text))),
              for (final o in led.outputs)
                PopupMenuItem(value: (o.width, o.height), child: Text('Same as ${o.name} · ${o.sizeLabel}', style: TextStyle(color: k.cyan))),
            ],
            child: Chip(avatar: Icon(Icons.aspect_ratio_rounded, size: 16, color: k.muted), label: Text(canvasLabel(d.width, d.height))),
          ),
          IntField(key: ValueKey('w-${d.id}'), label: 'Width', value: d.width, min: 64, onCommit: (v) => _edit(() => d.resizeCanvas(v, d.height))),
          IntField(key: ValueKey('h-${d.id}'), label: 'Height', value: d.height, min: 64, onCommit: (v) => _edit(() => d.resizeCanvas(d.width, v))),
          FilterChip(label: const Text('Snap'), selected: _snap, onSelected: (v) => setState(() => _snap = v)),
          FilterChip(label: const Text('Show content'), selected: _content, onSelected: (v) => setState(() => _content = v)),
          CButton('Duplicate', icon: Icons.copy_rounded, height: 34, onPressed: () async {
            if (!await _okToLeave()) return;
            final saved = led.layout(d.id);
            if (saved == null) return;
            final copy = led.duplicateLayout(saved);
            setState(() {
              _draft = copy.copy();
              _zoneId = null;
              _dirty = false;
            });
          }),
          CButton('Delete', icon: Icons.delete_outline_rounded, height: 34, color: k.red, onPressed: _delete),
          CButton('Revert', height: 34, onPressed: _dirty ? _revert : null),
          CButton(_dirty ? 'Save layout' : 'Saved', icon: Icons.save_outlined, height: 34, color: k.cyan, filled: _dirty, onPressed: _dirty ? _save : null),
        ]),
      );

  Widget _canvas(Cockpit k, LedLayout d) => LayoutBuilder(builder: (_, box) {
        final scale = math.min(box.maxWidth / d.width, box.maxHeight / d.height);
        final w = d.width * scale, h = d.height * scale;
        final reach = 10 / scale; // 10 screen pixels, in canvas pixels
        return Center(
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => setState(() => _zoneId = null),
                  child: CustomPaint(painter: _GridPainter(scale: scale, step: 16, line: k.line)),
                ),
              ),
              if (_content)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Obx(() {
                      Presenter.to.version.value;
                      return LedCanvas(
                        layout: d,
                        canvas: d.size,
                        live: Presenter.to.liveState,
                        zoneStart: Map<String, int>.from(led.zoneStart),
                        thumbnail: true,
                      );
                    }),
                  ),
                ),
              for (final z in d.zones) _zoneBox(k, d, z, scale, reach),
            ]),
          ),
        );
      });

  Widget _zoneBox(Cockpit k, LedLayout d, LedZone z, double scale, double reach) {
    final selected = z.id == _zoneId;
    final c = z.kind.color;
    return Positioned(
      key: ValueKey(z.id),
      left: z.x * scale,
      top: z.y * scale,
      width: math.max(8.0, z.w * scale),
      height: math.max(8.0, z.h * scale),
      child: MouseRegion(
        cursor: SystemMouseCursors.move,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _zoneId = z.id),
          onPanStart: (_) {
            _dragStart = z.rect;
            _dragBy = Offset.zero;
            setState(() => _zoneId = z.id);
          },
          onPanUpdate: (e) => _edit(() {
            _dragBy += e.delta / scale;
            z
              ..x = (_dragStart.left + _dragBy.dx).clamp(-z.w + 16, d.width - 16.0)
              ..y = (_dragStart.top + _dragBy.dy).clamp(-z.h + 16, d.height - 16.0);
          }),
          onPanEnd: (_) => _edit(() {
            z
              ..x = _snapStart(z.x, z.w, d.width.toDouble(), _edgesX(z), reach)
              ..y = _snapStart(z.y, z.h, d.height.toDouble(), _edgesY(z), reach);
          }),
          child: Container(
            decoration: BoxDecoration(
              color: c.withValues(alpha: _content ? 0.06 : (selected ? 0.28 : 0.16)),
              border: Border.all(color: c, width: selected ? 2.5 : 1),
            ),
            child: Stack(children: [
              Positioned(
                left: 6,
                top: 4,
                right: 18,
                child: Text('${z.name}${z.hidden ? ' (cleared)' : ''}\n${z.w.round()} × ${z.h.round()}',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700, height: 1.25)),
              ),
              if (selected)
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeDownRight,
                    child: GestureDetector(
                      onPanStart: (_) {
                        _dragStart = z.rect;
                        _dragBy = Offset.zero;
                      },
                      onPanUpdate: (e) => _edit(() {
                        _dragBy += e.delta / scale;
                        z
                          ..w = math.max(32.0, _dragStart.width + _dragBy.dx)
                          ..h = math.max(32.0, _dragStart.height + _dragBy.dy);
                      }),
                      onPanEnd: (_) => _edit(() {
                        final right = _snapEdge(z.x + z.w, d.width.toDouble(), _edgesX(z), reach);
                        final bottom = _snapEdge(z.y + z.h, d.height.toDouble(), _edgesY(z), reach);
                        z
                          ..w = math.max(32.0, right - z.x)
                          ..h = math.max(32.0, bottom - z.y);
                      }),
                      child: Container(width: 16, height: 16, color: c),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _zoneList(Cockpit k, LedLayout d) {
    final zones = d.zones.reversed.toList(); // top first
    return CPanel(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: zones.isEmpty
          ? Center(child: Text('No zones yet: add one from the left.', style: TextStyle(color: k.muted)))
          : ListView(children: [
              const SectionTitle('Zones · top to bottom'),
              for (final z in zones)
                InkWell(
                  onTap: () => setState(() => _zoneId = z.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: z.id == _zoneId ? z.kind.color.withValues(alpha: 0.12) : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(children: [
                      Dot(z.kind.color),
                      const SizedBox(width: 10),
                      SizedBox(width: 170, child: Text(z.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12.5, fontWeight: FontWeight.w600))),
                      SizedBox(width: 150, child: Text(z.kind.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12))),
                      Expanded(
                        child: Text('${z.x.round()}, ${z.y.round()} · ${z.w.round()} × ${z.h.round()}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()])),
                      ),
                      IconButton(
                        tooltip: 'Bring forward',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.arrow_upward_rounded, size: 16, color: k.muted),
                        onPressed: z == d.zones.last
                            ? null
                            : () => _edit(() {
                                  final i = d.zones.indexOf(z);
                                  d.zones.insert(i + 1, d.zones.removeAt(i));
                                }),
                      ),
                      IconButton(
                        tooltip: 'Send back',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.arrow_downward_rounded, size: 16, color: k.muted),
                        onPressed: z == d.zones.first
                            ? null
                            : () => _edit(() {
                                  final i = d.zones.indexOf(z);
                                  d.zones.insert(i - 1, d.zones.removeAt(i));
                                }),
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }

  Widget _properties(Cockpit k, LedLayout d) {
    final z = _zone;
    if (z == null) {
      return CPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(d.name, style: TextStyle(color: k.text, fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text('${canvasLabel(d.width, d.height)} · ${d.zones.length} zone${d.zones.length == 1 ? '' : 's'}', style: TextStyle(color: k.muted, fontSize: 12)),
          const SizedBox(height: 12),
          Text('Click a zone to change it. The canvas should be the size of the LED processor\'s input; '
              'a layout made for another size is stretched to fit the output.', style: TextStyle(color: k.muted, fontSize: 12)),
        ]),
      );
    }
    return CPanel(
      padding: const EdgeInsets.all(12),
      child: ListView(children: [
        Row(children: [
          Icon(z.kind.icon, color: z.kind.color, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(z.kind.label, style: TextStyle(color: k.text, fontSize: 15, fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 8),
        TextCommitField(key: ValueKey('zn-${z.id}'), label: 'Name', value: z.name, onCommit: (v) => _edit(() => z.name = v.trim().isEmpty ? z.name : v.trim())),
        const SizedBox(height: 8),
        DropdownButtonFormField<ZoneKind>(
          key: ValueKey('zk-${z.id}-${z.kind.name}'),
          initialValue: z.kind,
          dropdownColor: k.panel,
          decoration: const InputDecoration(isDense: true, labelText: 'Shows'),
          items: [for (final kind in ZoneKind.values) DropdownMenuItem(value: kind, child: Text(kind.label, style: TextStyle(color: k.text, fontSize: 13)))],
          onChanged: (v) {
            if (v == null || v == z.kind) return;
            final fresh = LedZone.create(v, z.rect)..id = z.id;
            _edit(() {
              final i = d.zones.indexWhere((x) => x.id == z.id);
              if (i >= 0) d.zones[i] = fresh;
            });
          },
        ),
        const SectionTitle('Position and size (pixels)'),
        Wrap(spacing: 10, runSpacing: 10, children: [
          IntField(key: ValueKey('zx-${z.id}'), label: 'X', value: z.x.round(), max: d.width, onCommit: (v) => _edit(() => z.x = v.toDouble())),
          IntField(key: ValueKey('zy-${z.id}'), label: 'Y', value: z.y.round(), max: d.height, onCommit: (v) => _edit(() => z.y = v.toDouble())),
          IntField(key: ValueKey('zw-${z.id}'), label: 'Width', value: z.w.round(), min: 16, max: d.width * 2, onCommit: (v) => _edit(() => z.w = v.toDouble())),
          IntField(key: ValueKey('zh-${z.id}'), label: 'Height', value: z.h.round(), min: 16, max: d.height * 2, onCommit: (v) => _edit(() => z.h = v.toDouble())),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ActionChip(label: const Text('Full canvas'), onPressed: () => _edit(() {
                z
                  ..x = 0
                  ..y = 0
                  ..w = d.width.toDouble()
                  ..h = d.height.toDouble();
              })),
          ActionChip(label: const Text('Full height'), onPressed: () => _edit(() {
                z
                  ..y = 0
                  ..h = d.height.toDouble();
              })),
          ActionChip(label: const Text('Full width'), onPressed: () => _edit(() {
                z
                  ..x = 0
                  ..w = d.width.toDouble();
              })),
        ]),
        const SectionTitle('Content'),
        CButton('Edit content…', icon: Icons.edit_outlined, height: 36, expand: true, onPressed: () async {
          final changed = await ZoneEditor.open(context, z);
          if (changed == null) return;
          _edit(() {
            final i = d.zones.indexWhere((x) => x.id == z.id);
            if (i >= 0) d.zones[i] = changed;
          });
        }),
        const SectionTitle('Background'),
        ColorDots(colors: ColorDots.backgrounds, value: z.background, onPick: (c) => _edit(() => z.background = c)),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(
            child: CButton('Duplicate', icon: Icons.copy_rounded, height: 34, onPressed: () {
              final copy = z.copy()
                ..id = LedIds.next('z')
                ..name = '${z.name} 2'
                ..x = math.min(z.x + 48, d.width - z.w)
                ..y = math.min(z.y + 48, d.height - z.h);
              _edit(() {
                d.zones.add(copy);
                _zoneId = copy.id;
              });
            }),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: CButton('Delete', icon: Icons.delete_outline_rounded, height: 34, color: k.red, onPressed: () => _edit(() {
                  d.zones.removeWhere((x) => x.id == z.id);
                  _zoneId = null;
                })),
          ),
        ]),
      ]),
    );
  }
}

/// The designer's grid: a faint line every [step] canvas pixels (every 4th a little stronger).
class _GridPainter extends CustomPainter {
  _GridPainter({required this.scale, required this.step, required this.line});

  final double scale;
  final double step;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    var every = step * scale;
    var n = 1;
    while (every < 8) {
      every *= 2;
      n *= 2;
    }
    final faint = Paint()..color = line.withValues(alpha: 0.35);
    final strong = Paint()..color = line.withValues(alpha: 0.8);
    var i = 0;
    for (var x = 0.0; x <= size.width; x += every, i++) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), (i * n) % 4 == 0 ? strong : faint);
    }
    i = 0;
    for (var y = 0.0; y <= size.height; y += every, i++) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), (i * n) % 4 == 0 ? strong : faint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.scale != scale || old.line != line;
}

/// A new layout: its name, canvas size, and what to start from.
class _NewLayoutDialog extends StatefulWidget {
  const _NewLayoutDialog();

  @override
  State<_NewLayoutDialog> createState() => _NewLayoutDialogState();
}

class _NewLayoutDialogState extends State<_NewLayoutDialog> {
  final _name = TextEditingController(text: 'New layout');
  late (int, int) _size = LedWall.to.currentOutput == null ? (1920, 1080) : (LedWall.to.currentOutput!.width, LedWall.to.currentOutput!.height);
  int _template = -1; // -1 = empty

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final sizes = <(int, int), String>{
      for (final o in LedWall.to.outputs) (o.width, o.height): '${o.name} · ${o.sizeLabel}',
      for (final (name, w, h) in LedTemplates.canvasPresets) (w, h): '$name · $w × $h',
    };
    if (!sizes.containsKey(_size)) sizes[_size] = 'Custom · ${_size.$1} × ${_size.$2}';
    return AlertDialog(
      backgroundColor: k.panel,
      title: Text('New layout', style: TextStyle(color: k.text)),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _name, autofocus: true, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Name')),
          const SizedBox(height: 10),
          DropdownButtonFormField<(int, int)>(
            initialValue: _size,
            dropdownColor: k.panel,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Canvas'),
            items: [for (final e in sizes.entries) DropdownMenuItem(value: e.key, child: Text(e.value, style: TextStyle(color: k.text)))],
            onChanged: (v) => setState(() => _size = v ?? _size),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            initialValue: _template,
            dropdownColor: k.panel,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Start from'),
            items: [
              DropdownMenuItem(value: -1, child: Text('Empty canvas', style: TextStyle(color: k.text))),
              for (var i = 0; i < LedTemplates.all.length; i++) DropdownMenuItem(value: i, child: Text(LedTemplates.all[i].$1, style: TextStyle(color: k.text))),
            ],
            onChanged: (v) => setState(() => _template = v ?? -1),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim().isEmpty ? 'New layout' : _name.text.trim();
            final made = _template < 0
                ? LedLayout(id: LedIds.next('l'), name: name, width: _size.$1, height: _size.$2)
                : LedTemplates.build(name, _size.$1, _size.$2, LedTemplates.all[_template].$2);
            Navigator.pop(context, made);
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}
