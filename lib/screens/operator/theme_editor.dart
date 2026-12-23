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
import 'theme_studio.dart';

/// Create and change slide themes: font, size, colour, position, capitals, shadow, band, background.
class ThemeEditor extends StatefulWidget {
  const ThemeEditor({super.key});

  /// Opens Theme Studio (the full-screen editor). The older dialog stays available as [openClassic].
  static Future<void> open(BuildContext context) => ThemeStudio.open(context);
  static Future<void> openClassic(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ThemeEditor());

  @override
  State<ThemeEditor> createState() => _ThemeEditorState();
}

class _ThemeEditorState extends State<ThemeEditor> {
  late SlideTheme _t;
  final _name = TextEditingController();
  bool _scriptureSample = false;
  bool _dirty = false;
  int _gen = 0; // new number each time another theme is opened (resets the drop-downs)

  Presenter get p => Presenter.to;

  static const _textColors = [0xFFFFFFFF, 0xFFFFF6E0, 0xFFFFD54F, 0xFFBDE7FF, 0xFF1D1D1F];
  static const _bgColors = [0xFF000000, 0xFF0B1B33, 0xFF1F2933, 0xFF3A0D16, 0xFFF5F5F7, 0xFF00B140];
  static const _panelColors = [0xFF000000, 0xFF0B1220, 0xFF101828, 0xFF1E1B4B, 0xFF0E3A7A, 0xFF7A1F12, 0xFF14110F, 0xFFFFFFFF];
  static const _accents = [0xFFFFC14D, 0xFFFFB020, 0xFF7DD3FC, 0xFF4FC3F7, 0xFF3DDC84, 0xFFB98CFF, 0xFFFF6B5E, 0xFFFFFFFF];

  @override
  void initState() {
    super.initState();
    _select(p.themeById(p.songThemeId.value));
  }

  @override
  void dispose() {
    _name.dispose();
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

  Future<void> _save({bool asNew = false}) async {
    final name = _name.text.trim().isEmpty ? 'New theme' : _name.text.trim();
    final draft = asNew ? SlideTheme.fromJson({..._t.copyWith(name: name).toJson(), 'id': null}) : _t.copyWith(name: name);
    final saved = await p.saveTheme(draft);
    setState(() => _select(saved));
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final sample = _scriptureSample
        ? const SlideData(
            group: 'John 3:16',
            text: 'For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.',
            footer: 'John 3:16 · KJV')
        : const SlideData(
            group: 'Verse 1',
            text: 'Blessed assurance, Jesus is mine!\nO what a foretaste of glory divine!\nHeir of salvation, purchase of God,\nBorn of His Spirit, washed in His blood.',
            footer: 'Blessed Assurance · Fanny Crosby · Public domain');
    final state = SlideView.stateFor(sample, theme: _t, kind: _scriptureSample ? 'scripture' : 'song');

    return Dialog(
      backgroundColor: k.bg,
      insetPadding: const EdgeInsets.all(28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.radius + 4)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240, maxHeight: 880),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.style_outlined, color: k.cyan),
              const SizedBox(width: 10),
              Expanded(child: Text('Slide themes', style: TextStyle(color: k.text, fontSize: 20, fontWeight: FontWeight.w700))),
              CButton('Template gallery…', icon: Icons.auto_awesome_mosaic_outlined, color: k.cyan, onPressed: () => TemplateGallery.open(context)),
              const SizedBox(width: 8),
              CButton('Close', onPressed: () => Navigator.of(context).pop()),
            ]),
            const SizedBox(height: 14),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // ---- the list
                SizedBox(
                  width: 230,
                  child: CPanel(
                    title: 'Themes',
                    trailing: IconButton(
                      tooltip: 'New theme',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.add_rounded, color: k.green),
                      onPressed: () => setState(() {
                        _select(const SlideTheme(name: 'New theme'));
                        _dirty = true;
                      }),
                    ),
                    child: Expanded(
                      child: Obx(() {
                        p.version.value;
                        return ListView(children: [
                          for (final t in p.themes)
                            ListTile(
                              dense: true,
                              selected: t.id == _t.id,
                              selectedTileColor: k.cyan.withValues(alpha: 0.12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              title: Text(t.name, style: TextStyle(color: k.text, fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                [
                                  if (t.id == p.songThemeId.value) 'Songs',
                                  if (t.id == p.scriptureThemeId.value) 'Scripture',
                                ].join(' · '),
                                style: TextStyle(color: k.green, fontSize: 11),
                              ),
                              onTap: () => setState(() => _select(t)),
                            ),
                        ]);
                      }),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                // ---- the settings
                Expanded(
                  flex: 5,
                  child: SingleChildScrollView(child: _settings(k)),
                ),
                const SizedBox(width: 14),
                // ---- the preview
                Expanded(
                  flex: 6,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    CPanel(
                      title: 'Preview',
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('Song', style: TextStyle(color: k.muted, fontSize: 12)),
                        Switch(value: _scriptureSample, onChanged: (v) => setState(() => _scriptureSample = v)),
                        Text('Scripture', style: TextStyle(color: k.muted, fontSize: 12)),
                      ]),
                      child: AspectRatio(aspectRatio: 16 / 9, child: SlideView(state: state, rounded: 6, playVideo: true, forceMute: true)),
                    ),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      CButton(_t.id == null ? 'Save new theme' : 'Save', icon: Icons.check_rounded, color: k.green, filled: true, onPressed: _dirty || _t.id == null ? _save : null),
                      if (_t.id != null) CButton('Save as new', icon: Icons.copy_rounded, onPressed: () => _save(asNew: true)),
                      if (_t.id != null)
                        CButton('Use for songs', color: _t.id == p.songThemeId.value ? k.green : null, onPressed: () {
                          p.setDefaultTheme(ScheduleKind.song, _t.id!);
                          setState(() {});
                        }),
                      if (_t.id != null)
                        CButton('Use for scripture', color: _t.id == p.scriptureThemeId.value ? k.green : null, onPressed: () {
                          p.setDefaultTheme(ScheduleKind.scripture, _t.id!);
                          setState(() {});
                        }),
                      if (_t.id != null && p.themes.length > 1)
                        CButton('Delete', color: k.red, onPressed: () async {
                          await p.deleteTheme(_t);
                          setState(() => _select(p.themes.first));
                        }),
                    ]),
                    if (_dirty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Not saved yet', style: TextStyle(color: k.amber, fontSize: 12))),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _settings(Cockpit k) {
    final t = _t;
    Widget section(String title, List<Widget> children) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [CLabel(title), const SizedBox(height: 6), ...children]),
        );
    Widget swatch(Color c, bool on, VoidCallback tap, {Gradient? gradient}) => GestureDetector(
          onTap: tap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 34,
            height: 24,
            decoration: BoxDecoration(
              color: gradient == null ? c : null,
              gradient: gradient,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: on ? k.green : k.line, width: on ? 3 : 1),
            ),
          ),
        );
    Widget toggle(String label, bool v, ValueChanged<bool> on) => Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: k.text, fontSize: 13))),
          Switch(value: v, onChanged: on),
        ]);
    Widget chips<T>(List<T> values, T current, String Function(T) label, ValueChanged<T> on) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final v in values)
            ChoiceChip(
              label: Text(label(v)),
              selected: v == current,
              onSelected: (_) => on(v),
            ),
        ]);

    final images = p.media.where((m) => !m.isVideo).toList();
    final videos = p.media.where((m) => m.isVideo).toList();
    final mediaChoices = t.bgKind == BackgroundKind.video ? videos : images;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      section('Name', [
        TextField(controller: _name, style: TextStyle(color: k.text), decoration: const InputDecoration(isDense: true), onChanged: (_) => setState(() => _dirty = true)),
      ]),
      section('Words', [
        DropdownButtonFormField<String>(
          key: ValueKey('font$_gen'),
          initialValue: AppFonts.all.contains(t.font) ? t.font : 'Poppins',
          dropdownColor: k.panel,
          decoration: const InputDecoration(isDense: true, labelText: 'Font'),
          items: [
            for (final f in AppFonts.all) DropdownMenuItem(value: f, child: Text(f, style: AppFonts.style(f, TextStyle(color: k.text, fontSize: 15)))),
          ],
          onChanged: (f) => _edit(t.copyWith(font: f)),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Text('Size', style: TextStyle(color: k.text, fontSize: 13)),
          Expanded(child: Slider(value: t.size.clamp(0.5, 1.6), min: 0.5, max: 1.6, divisions: 22, label: '${(t.size * 100).round()}%', onChanged: (v) => _edit(t.copyWith(size: v)))),
          SizedBox(width: 44, child: Text('${(t.size * 100).round()}%', style: AppFonts.readout(k.muted, size: 12))),
        ]),
        Row(children: [
          Text('Colour  ', style: TextStyle(color: k.text, fontSize: 13)),
          for (final c in _textColors) Padding(padding: const EdgeInsets.only(right: 6), child: swatch(Color(c), t.color == c, () => _edit(t.copyWith(color: c)))),
        ]),
        const SizedBox(height: 8),
        chips<ThemeAlign>(ThemeAlign.values, t.align, (a) => a.label, (a) => _edit(t.copyWith(align: a))),
        toggle('Capitals', t.uppercase, (v) => _edit(t.copyWith(uppercase: v))),
        toggle('Bold', t.bold, (v) => _edit(t.copyWith(bold: v))),
        toggle('Shadow', t.shadow, (v) => _edit(t.copyWith(shadow: v))),
        toggle('Dark band behind the words', t.band, (v) => _edit(t.copyWith(band: v))),
        toggle('Credit line (song title / Bible reference)', t.footer, (v) => _edit(t.copyWith(footer: v))),
      ]),
      section('Layout and entrance', [
        chips<TextLayout>(TextLayout.values, t.layout, (l) => l.label, (l) => _edit(t.copyWith(layout: l))),
        const SizedBox(height: 6),
        Text(
          t.layout == TextLayout.full
              ? 'Words across the whole screen (placed as chosen above).'
              : 'Words in a box, so the picture or the preacher\'s video behind stays in view. Set it as the Background in the bottom bar.',
          style: TextStyle(color: k.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Text('How the words arrive', style: TextStyle(color: k.text, fontSize: 13)),
        const SizedBox(height: 6),
        chips<String>(Entrances.all.keys.toList(), t.entrance, (e) => Entrances.all[e]!, (e) => _edit(t.copyWith(entrance: e))),
        if (t.layout != TextLayout.full) ...[
          const SizedBox(height: 10),
          Row(children: [
            Text('Box  ', style: TextStyle(color: k.text, fontSize: 13)),
            for (final c in _panelColors) Padding(padding: const EdgeInsets.only(right: 6), child: swatch(Color(c), t.panelColor == c, () => _edit(t.copyWith(panelColor: c)))),
          ]),
          Row(children: [
            Text('Box strength', style: TextStyle(color: k.text, fontSize: 13)),
            Expanded(child: Slider(value: t.panelOpacity.clamp(0.0, 1.0), divisions: 20, onChanged: (v) => _edit(t.copyWith(panelOpacity: v)))),
            SizedBox(width: 44, child: Text('${(t.panelOpacity * 100).round()}%', style: AppFonts.readout(k.muted, size: 12))),
          ]),
          toggle('Frosted glass (the picture shows through, blurred)', t.glass, (v) => _edit(t.copyWith(glass: v))),
        ],
        const SizedBox(height: 6),
        Row(children: [
          Text('Accent  ', style: TextStyle(color: k.text, fontSize: 13)),
          for (final c in _accents) Padding(padding: const EdgeInsets.only(right: 6), child: swatch(Color(c), t.accent == c, () => _edit(t.copyWith(accent: c)))),
        ]),
        Text('The colour of the Bible reference / song title tag.', style: TextStyle(color: k.muted, fontSize: 12)),
      ]),
      section('Background', [
        chips<BackgroundKind>(BackgroundKind.values, t.bgKind, (b) => b.label, (b) => _edit(t.copyWith(bgKind: b))),
        const SizedBox(height: 8),
        if (t.bgKind == BackgroundKind.preset)
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < SlideBackgrounds.presets.length; i++)
              Tooltip(
                message: SlideBackgrounds.presets[i].name,
                child: swatch(Colors.black, t.bgPreset == i, () => _edit(t.copyWith(bgPreset: i)), gradient: SlideBackgrounds.presets[i].gradient),
              ),
          ]),
        if (t.bgKind == BackgroundKind.motion)
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < MotionBackgrounds.names.length; i++)
              Tooltip(
                message: MotionBackgrounds.names[i],
                child: InkWell(
                  onTap: () => _edit(t.copyWith(bgPreset: i)),
                  child: Container(
                    width: 64,
                    height: 36,
                    decoration: BoxDecoration(border: Border.all(color: t.bgPreset == i ? k.cyan : Colors.transparent, width: 2), borderRadius: BorderRadius.circular(6)),
                    child: ClipRRect(borderRadius: BorderRadius.circular(4), child: MotionBackground(index: i, still: true)),
                  ),
                ),
              ),
          ]),
        if (t.bgKind == BackgroundKind.color)
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in _bgColors) swatch(Color(c), t.bgColor == c, () => _edit(t.copyWith(bgColor: c))),
          ]),
        if (t.bgKind == BackgroundKind.image || t.bgKind == BackgroundKind.video)
          mediaChoices.isEmpty
              ? Text('Add ${t.bgKind == BackgroundKind.video ? 'videos' : 'pictures'} in Library › Media first.', style: TextStyle(color: k.muted, fontSize: 12))
              : DropdownButtonFormField<String>(
                  key: ValueKey('bg$_gen${t.bgKind.name}'),
                  initialValue: mediaChoices.any((m) => m.file == t.bgMedia) ? t.bgMedia : null,
                  dropdownColor: k.panel,
                  isExpanded: true,
                  decoration: InputDecoration(isDense: true, labelText: t.bgKind == BackgroundKind.video ? 'Video (loops silently)' : 'Picture'),
                  items: [
                    for (final m in mediaChoices) DropdownMenuItem(value: m.file, child: Text(m.title, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
                  ],
                  onChanged: (f) => _edit(t.copyWith(bgMedia: f ?? '')),
                ),
        if (t.bgKind == BackgroundKind.image || t.bgKind == BackgroundKind.video)
          Row(children: [
            Text('Darken', style: TextStyle(color: k.text, fontSize: 13)),
            Expanded(child: Slider(value: t.dim.clamp(0.0, 0.8), max: 0.8, divisions: 16, onChanged: (v) => _edit(t.copyWith(dim: v)))),
            SizedBox(width: 44, child: Text('${(t.dim * 100).round()}%', style: AppFonts.readout(k.muted, size: 12))),
          ]),
        Text(
          'The operator can still swap the background live from the bottom bar; that choice wins over the theme’s.',
          style: TextStyle(color: k.muted, fontSize: 12),
        ),
      ]),
    ]);
  }
}
