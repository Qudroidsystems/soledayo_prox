import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/backgrounds.dart';
import '../../data/models.dart';
import '../../data/slide_theme.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/motion_background.dart';
import '../../widgets/slide_view.dart';
import 'template_gallery.dart';

/// Theme Studio: the full-screen theme editor. Themes library on the left, the slide in the
/// middle (zoom, Fit), the inspector on the right (Full Screen and Lower Third), and the
/// display mode, content mode and linked styles along the bottom.
class ThemeStudio extends StatefulWidget {
  const ThemeStudio({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ThemeStudio());

  @override
  State<ThemeStudio> createState() => _ThemeStudioState();
}

class _ThemeStudioState extends State<ThemeStudio> {
  Presenter get p => Presenter.to;

  late SlideTheme _t;
  final _name = TextEditingController();
  final _search = TextEditingController();
  bool _dirty = false;
  int _gen = 0;

  String _filter = 'all'; // all | presets | custom
  String _tab = 'fs'; // inspector tab and display mode: fs | lt
  String _content = 'bible'; // bible | song
  bool _linked = true; // full screen and lower third share their text settings
  double _zoom = 0; // 0 = fit
  final Set<String> _closed = {};

  static const _swatches = [0xFFFFFFFF, 0xFFF5F5F5, 0xFFBDBDBD, 0xFF757575, 0xFF111111, 0xFFFFF6E0, 0xFFFFD54F, 0xFFFFC14D, 0xFFBDE7FF, 0xFF7DD3FC, 0xFFB98CFF, 0xFFFF6B5E, 0xFF3DDC84];
  static const _bgColors = [0xFF000000, 0xFF0B1B33, 0xFF1F2933, 0xFF3A0D16, 0xFF14110F, 0xFFF5F5F7, 0xFF00B140];
  static const _weights = {300: 'Light', 400: 'Regular', 500: 'Medium', 600: 'Semibold', 700: 'Bold', 800: 'Extra bold', 900: 'Black'};

  static final _presetNames = {for (final t in [...SlideTheme.builtIn, ...SlideTheme.gallery]) t.name};

  @override
  void initState() {
    super.initState();
    _select(p.themeById(p.scriptureThemeId.value));
  }

  @override
  void dispose() {
    _name.dispose();
    _search.dispose();
    super.dispose();
  }

  void _select(SlideTheme t) {
    _t = t;
    _name.text = t.name;
    _dirty = false;
    _gen++;
  }

  void _edit(SlideTheme t) => setState(() {
        _t = t;
        _dirty = true;
      });

  Future<SlideTheme> _save({bool asNew = false}) async {
    final name = _name.text.trim().isEmpty ? 'New theme' : _name.text.trim();
    final draft = asNew ? SlideTheme.fromJson({..._t.copyWith(name: name).toJson(), 'id': null}) : _t.copyWith(name: name);
    final saved = await p.saveTheme(draft);
    setState(() => _select(saved));
    return saved;
  }

  Future<void> _apply() async {
    final saved = _dirty || _t.id == null ? await _save() : _t;
    if (saved.id == null) return;
    p.setDefaultTheme(_content == 'bible' ? ScheduleKind.scripture : ScheduleKind.song, saved.id!);
    p.say('“${saved.name}” is now the ${_content == 'bible' ? 'scripture' : 'song'} theme');
    setState(() {});
  }

  Future<void> _done() async {
    if (_dirty) await _save();
    if (mounted) Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------ the style maps

  Map<String, dynamic> _map(String key) => {...?(_t.extra[key] as Map?)?.cast<String, dynamic>()};

  /// The value shown in the inspector: the lower third's own, else the full screen's.
  dynamic _get(String k) => _tab == 'lt' && !_linked ? (_map('lt')[k] ?? _map('s')[k]) : _map('s')[k];

  void _set(String k, dynamic v) {
    final s = _map('s'), lt = _map('lt');
    if (_tab == 'lt' && !_linked) {
      v == null ? lt.remove(k) : lt[k] = v;
    } else {
      v == null ? s.remove(k) : s[k] = v;
      if (_linked) lt.remove(k);
    }
    _edit(_t.copyWith(extra: {..._t.extra, 's': s, 'lt': lt}));
  }

  void _reset(List<String> keys) {
    final s = _map('s'), lt = _map('lt');
    for (final k in keys) {
      if (_tab == 'lt' && !_linked) {
        lt.remove(k);
      } else {
        s.remove(k);
        if (_linked) lt.remove(k);
      }
    }
    _edit(_t.copyWith(extra: {..._t.extra, 's': s, 'lt': lt}));
  }

  double _num(String k, double def) => (_get(k) as num?)?.toDouble() ?? def;

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Dialog.fullscreen(
      backgroundColor: k.bg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _topBar(k),
        Divider(height: 1, color: k.line),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 270, child: _library(k)),
            VerticalDivider(width: 1, color: k.line),
            Expanded(child: _canvas(k)),
            VerticalDivider(width: 1, color: k.line),
            SizedBox(width: 360, child: _inspector(k)),
          ]),
        ),
        Divider(height: 1, color: k.line),
        _bottomBar(k),
      ]),
    );
  }

  Widget _topBar(Cockpit k) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          Icon(Icons.palette_outlined, color: k.text, size: 20),
          const SizedBox(width: 8),
          Text('Theme Studio', style: TextStyle(color: k.text, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(width: 18),
          SizedBox(
            width: 260,
            child: TextField(
              controller: _name,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: const InputDecoration(isDense: true, hintText: 'Theme name'),
              onChanged: (_) => setState(() => _dirty = true),
            ),
          ),
          const SizedBox(width: 10),
          if (_dirty) Text('Not saved', style: TextStyle(color: k.muted, fontSize: 12)),
          const Spacer(),
          CButton('Templates…', icon: Icons.auto_awesome_mosaic_outlined, height: 34, onPressed: () => TemplateGallery.open(context)),
          const SizedBox(width: 8),
          CButton(_t.id == null ? 'Save new' : 'Save', icon: Icons.save_outlined, height: 34, onPressed: _dirty || _t.id == null ? () => _save() : null),
          const SizedBox(width: 8),
          CButton('Apply Theme', icon: Icons.check_circle_outline_rounded, height: 34, filled: true, color: k.text,
              tooltip: 'Use it for ${_content == 'bible' ? 'scripture' : 'songs'}', onPressed: _apply),
          const SizedBox(width: 8),
          CButton('Done', height: 34, onPressed: _done),
        ]),
      );

  // ------------------------------------------------------------------ library

  Widget _library(Cockpit k) {
    Widget seg(String v, String label) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(5),
            onTap: () => setState(() => _filter = v),
            child: Container(
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: _filter == v ? k.accent : Colors.transparent, borderRadius: BorderRadius.circular(5)),
              child: Text(label, style: TextStyle(color: _filter == v ? k.onAccent : k.muted, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Themes', style: TextStyle(color: k.text, fontWeight: FontWeight.w700))),
          TextButton.icon(
            onPressed: () => setState(() {
              _select(const SlideTheme(name: 'New theme'));
              _dirty = true;
            }),
            icon: Icon(Icons.add_rounded, size: 16, color: k.text),
            label: Text('New', style: TextStyle(color: k.text)),
          ),
        ]),
        TextField(
          controller: _search,
          style: TextStyle(color: k.text, fontSize: 13),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search_rounded, size: 18), hintText: 'Search themes'),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(7), border: Border.all(color: k.line)),
          child: Row(children: [seg('all', 'All'), seg('presets', 'Presets'), seg('custom', 'Custom')]),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Obx(() {
            p.version.value;
            final q = _search.text.trim().toLowerCase();
            final liveId = p.themeFor(p.liveItem.value).id;
            final list = p.themes.where((t) {
              if (q.isNotEmpty && !t.name.toLowerCase().contains(q)) return false;
              final preset = _presetNames.contains(t.name);
              return _filter == 'all' || (_filter == 'presets' ? preset : !preset);
            }).toList();
            return ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final t = list[i];
                final on = t.id == _t.id;
                final uses = [if (t.id == p.scriptureThemeId.value) 'Bible', if (t.id == p.songThemeId.value) 'Songs'];
                return Material(
                  color: on ? k.text.withValues(alpha: 0.08) : k.panel,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _select(t)),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: on ? k.accent : k.line)),
                      child: Row(children: [
                        SizedBox(
                          width: 72,
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: SlideView(state: SlideView.stateFor(_sample, theme: t, kind: _content == 'bible' ? 'scripture' : 'song'), rounded: 4, thumbnail: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Wrap(spacing: 4, runSpacing: 2, children: [
                              if (t.id != null && t.id == liveId && p.liveItem.value != null) CTag('LIVE', color: k.text),
                              for (final u in uses) CTag(u, color: k.muted, outline: true),
                            ]),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Duplicate',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.copy_rounded, size: 15, color: k.muted),
                          onPressed: () async {
                            final saved = await p.saveTheme(SlideTheme.fromJson({...t.toJson(), 'id': null, 'name': '${t.name} copy'}));
                            setState(() => _select(saved));
                          },
                        ),
                      ]),
                    ),
                  ),
                );
              },
            );
          }),
        ),
        if (_t.id != null && p.themes.length > 1)
          TextButton.icon(
            onPressed: () async {
              await p.deleteTheme(_t);
              setState(() => _select(p.themes.first));
            },
            icon: Icon(Icons.delete_outline_rounded, size: 16, color: k.muted),
            label: Text('Delete this theme', style: TextStyle(color: k.muted)),
          ),
      ]),
    );
  }

  // ------------------------------------------------------------------ canvas

  SlideData get _sample => _content == 'bible'
      ? const SlideData(
          group: 'John 3:16',
          text: 'For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.',
          footer: 'John 3:16 · KJV')
      : const SlideData(
          group: 'Verse 1',
          text: 'Blessed assurance, Jesus is mine!\nO what a foretaste of glory divine!',
          footer: 'Blessed Assurance · Fanny Crosby');

  SlideTheme get _previewTheme => _tab == 'lt' ? _t.copyWith(layout: TextLayout.lowerThird) : (_t.layout == TextLayout.lowerThird ? _t.copyWith(layout: TextLayout.full) : _t);

  Widget _canvas(Cockpit k) {
    final state = SlideView.stateFor(_sample, theme: _previewTheme, kind: _content == 'bible' ? 'scripture' : 'song');
    final slide = SlideView(state: state, rounded: 6, playVideo: true, forceMute: true);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Row(children: [
          Text(_tab == 'lt' ? 'Lower third' : 'Full screen', style: TextStyle(color: k.muted, fontSize: 12)),
          const Spacer(),
          IconButton(
            tooltip: 'Zoom out',
            icon: Icon(Icons.remove_rounded, size: 18, color: k.text),
            onPressed: () => setState(() => _zoom = ((_zoom == 0 ? 0.6 : _zoom) - 0.1).clamp(0.2, 2.0)),
          ),
          SizedBox(width: 48, child: Text(_zoom == 0 ? 'Auto' : '${(_zoom * 100).round()}%', textAlign: TextAlign.center, style: TextStyle(color: k.text, fontSize: 12))),
          IconButton(
            tooltip: 'Zoom in',
            icon: Icon(Icons.add_rounded, size: 18, color: k.text),
            onPressed: () => setState(() => _zoom = ((_zoom == 0 ? 0.6 : _zoom) + 0.1).clamp(0.2, 2.0)),
          ),
          TextButton(onPressed: () => setState(() => _zoom = 0), child: Text('Fit', style: TextStyle(color: k.text))),
        ]),
      ),
      Expanded(
        child: Container(
          color: k.bezel,
          margin: const EdgeInsets.all(16),
          child: _zoom == 0
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: AspectRatio(aspectRatio: 16 / 9, child: slide)))
              : InteractiveViewer(
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(200),
                  minScale: 1,
                  maxScale: 1,
                  child: Padding(padding: const EdgeInsets.all(40), child: SizedBox(width: 1920 * _zoom, height: 1080 * _zoom, child: slide)),
                ),
        ),
      ),
    ]);
  }

  // ------------------------------------------------------------------ inspector

  Widget _inspector(Cockpit k) {
    Widget tab(String v, String label) => Expanded(
          child: InkWell(
            onTap: () => setState(() => _tab = v),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _tab == v ? k.accent : k.line, width: _tab == v ? 2 : 1))),
              child: Text(label, style: TextStyle(color: _tab == v ? k.text : k.muted, fontWeight: FontWeight.w600, fontSize: 13)),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [tab('fs', 'Full Screen'), tab('lt', 'Lower Third')]),
      if (_linked)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Text('Linked: text settings apply to full screen and lower third.', style: TextStyle(color: k.muted, fontSize: 11)),
        ),
      Expanded(
        child: ListView(key: ValueKey('insp$_gen$_tab'), padding: const EdgeInsets.all(14), children: [
          _section(k, 'Typography & Text', ['weight', 'lineHeight', 'refSize', 'refColor', 'matchVerse', 'size', 'color'], _typography(k)),
          _section(k, 'Custom Shadow', ['shadowBlur', 'shadowX', 'shadowY', 'shadowColor', 'shadowOpacity'], _shadow(k)),
          _section(k, 'Background', const [], _background(k), onReset: () => _edit(_t.copyWith(bgKind: BackgroundKind.preset, bgPreset: 0, dim: 0.25))),
          _section(k, 'Placement & Geometry', ['marginX', 'marginTop', 'marginBottom', 'width'], _placement(k)),
        ]),
      ),
    ]);
  }

  Widget _section(Cockpit k, String title, List<String> keys, List<Widget> children, {VoidCallback? onReset}) {
    final open = !_closed.contains(title);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => open ? _closed.add(title) : _closed.remove(title)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            child: Row(children: [
              Icon(open ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 18, color: k.muted),
              const SizedBox(width: 4),
              Expanded(child: Text(title, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13))),
              TextButton(
                onPressed: onReset ?? () => _reset(keys),
                child: Text('Reset', style: TextStyle(color: k.muted, fontSize: 12)),
              ),
            ]),
          ),
        ),
        if (open) Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
      ]),
    );
  }

  Widget _label(Cockpit k, String t) => Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text(t, style: TextStyle(color: k.muted, fontSize: 11)));

  Widget _slider(Cockpit k, String label, double value, double min, double max, ValueChanged<double> on, {String Function(double)? show, int? divisions}) =>
      Row(children: [
        SizedBox(width: 92, child: Text(label, style: TextStyle(color: k.text, fontSize: 12))),
        Expanded(child: Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: on)),
        SizedBox(width: 46, child: Text(show?.call(value) ?? value.toStringAsFixed(1), textAlign: TextAlign.right, style: AppFonts.readout(k.muted, size: 11))),
      ]);

  Widget _colors(Cockpit k, int? current, ValueChanged<int> on, {List<int> palette = _swatches}) {
    final hex = TextEditingController(text: current == null ? '' : (current & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase());
    return Wrap(spacing: 5, runSpacing: 5, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final c in palette)
        GestureDetector(
          onTap: () => on(c),
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(color: Color(c), borderRadius: BorderRadius.circular(5), border: Border.all(color: current == c ? k.accent : k.line, width: current == c ? 2 : 1)),
          ),
        ),
      SizedBox(
        width: 84,
        height: 28,
        child: TextField(
          controller: hex,
          style: AppFonts.readout(k.text, size: 11),
          decoration: const InputDecoration(isDense: true, prefixText: '#', contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7)),
          onSubmitted: (v) {
            final n = int.tryParse(v.replaceAll('#', '').trim(), radix: 16);
            if (n != null) on(0xFF000000 | n);
          },
        ),
      ),
    ]);
  }

  List<Widget> _typography(Cockpit k) {
    final t = _t;
    final lt = _tab == 'lt' && !_linked;
    final size = lt ? _num('size', t.size) : t.size;
    final color = lt ? ((_get('color') as num?)?.toInt() ?? t.color) : t.color;
    final weight = (_get('weight') as num?)?.toInt() ?? (t.bold ? 700 : 500);
    return [
      _label(k, 'Font'),
      DropdownButtonFormField<String>(
        key: ValueKey('font$_gen'),
        initialValue: AppFonts.all.contains(t.font) ? t.font : 'Poppins',
        dropdownColor: k.panel,
        isExpanded: true,
        decoration: const InputDecoration(isDense: true),
        items: [for (final f in AppFonts.all) DropdownMenuItem(value: f, child: Text(f, style: AppFonts.style(f, TextStyle(color: k.text, fontSize: 14))))],
        onChanged: (f) => _edit(t.copyWith(font: f)),
      ),
      _slider(k, 'Size', size, 0.4, 1.8, (v) => lt ? _set('size', v) : _edit(t.copyWith(size: v)), show: (v) => '${(v * 100).round()}%', divisions: 28),
      Row(children: [
        SizedBox(width: 92, child: Text('Weight', style: TextStyle(color: k.text, fontSize: 12))),
        Expanded(
          child: DropdownButton<int>(
            value: _weights.containsKey(weight) ? weight : 700,
            isExpanded: true,
            dropdownColor: k.panel,
            underline: const SizedBox.shrink(),
            style: TextStyle(color: k.text, fontSize: 12),
            items: [for (final e in _weights.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => _set('weight', v),
          ),
        ),
      ]),
      _label(k, 'Alignment'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final a in const [ThemeAlign.left, ThemeAlign.center, ThemeAlign.top, ThemeAlign.bottom])
          ChoiceChip(label: Text(a.label), selected: t.align == a, onSelected: (_) => _edit(t.copyWith(align: a))),
      ]),
      _label(k, 'Verse colour'),
      _colors(k, color, (c) => lt ? _set('color', c) : _edit(t.copyWith(color: c))),
      _slider(k, 'Line height', _num('lineHeight', 1.38), 0.9, 2.2, (v) => _set('lineHeight', double.parse(v.toStringAsFixed(2))), divisions: 26),
      Row(children: [
        Expanded(child: Text('Capitals', style: TextStyle(color: k.text, fontSize: 12))),
        Switch(value: t.uppercase, onChanged: (v) => _edit(t.copyWith(uppercase: v))),
      ]),
      Divider(color: k.line),
      Row(children: [
        Expanded(child: Text('Reference', style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600))),
        Text('Show', style: TextStyle(color: k.muted, fontSize: 11)),
        Switch(value: t.footer, onChanged: (v) => _edit(t.copyWith(footer: v))),
      ]),
      _slider(k, 'Size', _num('refSize', 1.0), 0.4, 2.0, (v) => _set('refSize', double.parse(v.toStringAsFixed(2))), show: (v) => '${(v * 100).round()}%', divisions: 32),
      Row(children: [
        Expanded(child: Text('Match verse colour', style: TextStyle(color: k.text, fontSize: 12))),
        Switch(value: _get('matchVerse') == true, onChanged: (v) => _set('matchVerse', v ? true : null)),
      ]),
      if (_get('matchVerse') != true) ...[
        _label(k, 'Reference colour'),
        _colors(k, (_get('refColor') as num?)?.toInt() ?? t.accent, (c) {
          _set('refColor', c);
          if (!lt) _edit(_t.copyWith(accent: c));
        }),
      ],
    ];
  }

  List<Widget> _shadow(Cockpit k) => [
        Row(children: [
          Expanded(child: Text('Shadow', style: TextStyle(color: k.text, fontSize: 12))),
          Switch(value: _t.shadow, onChanged: (v) => _edit(_t.copyWith(shadow: v))),
        ]),
        if (_t.shadow) ...[
          _slider(k, 'Blur', _num('shadowBlur', 18), 0, 60, (v) => _set('shadowBlur', v.roundToDouble()), show: (v) => '${v.round()}'),
          _slider(k, 'Offset X', _num('shadowX', 0), -30, 30, (v) => _set('shadowX', v.roundToDouble()), show: (v) => '${v.round()}'),
          _slider(k, 'Offset Y', _num('shadowY', 4), -30, 30, (v) => _set('shadowY', v.roundToDouble()), show: (v) => '${v.round()}'),
          _slider(k, 'Opacity', _num('shadowOpacity', 0.55), 0, 1, (v) => _set('shadowOpacity', double.parse(v.toStringAsFixed(2))),
              show: (v) => '${(v * 100).round()}%'),
          _label(k, 'Shadow colour'),
          _colors(k, (_get('shadowColor') as num?)?.toInt() ?? 0xFF000000, (c) => _set('shadowColor', c)),
        ],
      ];

  List<Widget> _background(Cockpit k) {
    final t = _t;
    final images = p.media.where((m) => !m.isVideo).toList();
    final videos = p.media.where((m) => m.isVideo).toList();
    final choices = t.bgKind == BackgroundKind.video ? videos : images;
    return [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final b in BackgroundKind.values) ChoiceChip(label: Text(b.label), selected: t.bgKind == b, onSelected: (_) => _edit(t.copyWith(bgKind: b))),
      ]),
      const SizedBox(height: 8),
      if (t.bgKind == BackgroundKind.preset)
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < SlideBackgrounds.presets.length; i++)
            Tooltip(
              message: SlideBackgrounds.presets[i].name,
              child: GestureDetector(
                onTap: () => _edit(t.copyWith(bgPreset: i)),
                child: Container(
                  width: 40,
                  height: 26,
                  decoration: BoxDecoration(
                    gradient: SlideBackgrounds.presets[i].gradient,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: t.bgPreset == i ? k.accent : k.line, width: t.bgPreset == i ? 2 : 1),
                  ),
                ),
              ),
            ),
        ]),
      if (t.bgKind == BackgroundKind.motion)
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < MotionBackgrounds.names.length; i++)
            Tooltip(
              message: MotionBackgrounds.names[i],
              child: GestureDetector(
                onTap: () => _edit(t.copyWith(bgPreset: i)),
                child: Container(
                  width: 56,
                  height: 32,
                  decoration: BoxDecoration(border: Border.all(color: t.bgPreset == i ? k.accent : Colors.transparent, width: 2), borderRadius: BorderRadius.circular(5)),
                  child: ClipRRect(borderRadius: BorderRadius.circular(3), child: MotionBackground(index: i, still: true)),
                ),
              ),
            ),
        ]),
      if (t.bgKind == BackgroundKind.color) _colors(k, t.bgColor, (c) => _edit(t.copyWith(bgColor: c)), palette: _bgColors),
      if (t.bgKind == BackgroundKind.image || t.bgKind == BackgroundKind.video)
        choices.isEmpty
            ? Text('Add ${t.bgKind == BackgroundKind.video ? 'videos' : 'pictures'} in Media first.', style: TextStyle(color: k.muted, fontSize: 12))
            : DropdownButtonFormField<String>(
                key: ValueKey('bg$_gen${t.bgKind.name}'),
                initialValue: choices.any((m) => m.file == t.bgMedia) ? t.bgMedia : null,
                dropdownColor: k.panel,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true),
                items: [for (final m in choices) DropdownMenuItem(value: m.file, child: Text(m.title, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text)))],
                onChanged: (f) => _edit(t.copyWith(bgMedia: f ?? '')),
              ),
      if (t.bgKind == BackgroundKind.image || t.bgKind == BackgroundKind.video)
        _slider(k, 'Darken', t.dim, 0, 0.8, (v) => _edit(t.copyWith(dim: v)), show: (v) => '${(v * 100).round()}%'),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('The Bible background button can lay its own colour, gradient, picture or video over this.', style: TextStyle(color: k.muted, fontSize: 11)),
      ),
    ];
  }

  List<Widget> _placement(Cockpit k) {
    final t = _t;
    final lower = _tab == 'lt';
    return [
      _label(k, 'Layout'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final l in TextLayout.values.where((l) => l != TextLayout.lowerThird))
          ChoiceChip(label: Text(l.label), selected: t.layout == l, onSelected: (_) => _edit(t.copyWith(layout: l))),
      ]),
      _slider(k, 'Side margin', _num('marginX', lower ? 80 : 130), 0, 500, (v) => _set('marginX', v.roundToDouble()), show: (v) => '${v.round()}'),
      if (!lower) _slider(k, 'Top margin', _num('marginTop', 90), 0, 500, (v) => _set('marginTop', v.roundToDouble()), show: (v) => '${v.round()}'),
      _slider(k, 'Bottom margin', _num('marginBottom', lower ? 70 : 130), 0, 500, (v) => _set('marginBottom', v.roundToDouble()), show: (v) => '${v.round()}'),
      _slider(k, 'Text width', _num('width', 1.0), 0.3, 1.0, (v) => _set('width', double.parse(v.toStringAsFixed(2))), show: (v) => '${(v * 100).round()}%'),
      Row(children: [
        Expanded(child: Text('Dark band behind the words', style: TextStyle(color: k.text, fontSize: 12))),
        Switch(value: t.band, onChanged: (v) => _edit(t.copyWith(band: v))),
      ]),
      if (t.layout != TextLayout.full || lower) ...[
        _label(k, 'Box colour'),
        _colors(k, t.panelColor, (c) => _edit(t.copyWith(panelColor: c)), palette: const [0xFF000000, 0xFF0B1220, 0xFF101828, 0xFF1E1B4B, 0xFF0E3A7A, 0xFF7A1F12, 0xFF14110F, 0xFFFFFFFF]),
        _slider(k, 'Box strength', t.panelOpacity, 0, 1, (v) => _edit(t.copyWith(panelOpacity: v)), show: (v) => '${(v * 100).round()}%'),
        Row(children: [
          Expanded(child: Text('Frosted glass', style: TextStyle(color: k.text, fontSize: 12))),
          Switch(value: t.glass, onChanged: (v) => _edit(t.copyWith(glass: v))),
        ]),
      ],
      _label(k, 'How the words arrive'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final e in Entrances.all.entries) ChoiceChip(label: Text(e.value), selected: t.entrance == e.key, onSelected: (_) => _edit(t.copyWith(entrance: e.key))),
      ]),
    ];
  }

  // ------------------------------------------------------------------ bottom bar

  Widget _bottomBar(Cockpit k) {
    Widget seg(String label, Map<String, String> items, String value, ValueChanged<String> on) => Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: TextStyle(color: k.muted, fontSize: 12)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(7), border: Border.all(color: k.line)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final e in items.entries)
                InkWell(
                  borderRadius: BorderRadius.circular(5),
                  onTap: () => on(e.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: value == e.key ? k.accent : Colors.transparent, borderRadius: BorderRadius.circular(5)),
                    child: Text(e.value, style: TextStyle(color: value == e.key ? k.onAccent : k.muted, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                ),
            ]),
          ),
        ]);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        seg('Display mode', const {'fs': 'Full Screen', 'lt': 'Lower Third'}, _tab, (v) => setState(() => _tab = v)),
        const SizedBox(width: 24),
        seg('Content mode', const {'bible': 'Bible', 'song': 'Song Lyrics'}, _content, (v) => setState(() => _content = v)),
        const SizedBox(width: 24),
        Text('Linked Styles', style: TextStyle(color: k.muted, fontSize: 12)),
        Switch(value: _linked, onChanged: (v) => setState(() => _linked = v)),
        const Spacer(),
        Text(
          'Apply Theme uses it for ${_content == 'bible' ? 'scripture' : 'songs'}',
          style: TextStyle(color: k.muted, fontSize: 12),
        ),
      ]),
    );
  }
}
