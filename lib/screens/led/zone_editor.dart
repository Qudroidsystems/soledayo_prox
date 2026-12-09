import 'package:flutter/material.dart';

import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/led.dart';
import '../../services/media_store.dart';
import '../../widgets/motion.dart';
import 'led_common.dart';
import '../../widgets/camera_feed.dart';
import '../../widgets/motion_background.dart';

/// Edits what one zone shows: announcements, playlist pictures and videos, a Bible verse, ticker text,
/// clock style, slide theme, background picture. Returns the changed zone, or null if cancelled.
class ZoneEditor extends StatefulWidget {
  const ZoneEditor({super.key, required this.zone});

  final LedZone zone;

  static Future<LedZone?> open(BuildContext context, LedZone zone) =>
      showSmoothDialog<LedZone>(context: context, builder: (_) => ZoneEditor(zone: zone.copy()));

  @override
  State<ZoneEditor> createState() => _ZoneEditorState();
}

class _ZoneEditorState extends State<ZoneEditor> {
  late final LedZone z = widget.zone;
  late final TextEditingController _name = TextEditingController(text: z.name);
  late final TextEditingController _heading = TextEditingController(text: z.heading);
  late final TextEditingController _ticker = TextEditingController(text: z.text);
  late final TextEditingController _ref = TextEditingController(text: z.reference.split(' · ').first);
  final List<(TextEditingController, TextEditingController)> _cards = [];
  List<CameraSource> _cams = const [];

  @override
  void initState() {
    super.initState();
    if (z.kind == ZoneKind.camera) {
      CameraHub.list().then((c) {
        if (mounted) setState(() => _cams = c);
      });
    }
    if (z.kind == ZoneKind.announcements) {
      for (final it in z.items) {
        _cards.add((TextEditingController(text: it.title), TextEditingController(text: it.body)));
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _heading, _ticker, _ref]) {
      c.dispose();
    }
    for (final (a, b) in _cards) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  List<MediaItem> get _media => Presenter.to.media;

  void _done() {
    z
      ..name = _name.text.trim().isEmpty ? z.kind.label : _name.text.trim()
      ..heading = _heading.text.trim()
      ..text = _ticker.text.trim();
    if (z.kind == ZoneKind.announcements) {
      for (var i = 0; i < z.items.length && i < _cards.length; i++) {
        z.items[i]
          ..title = _cards[i].$1.text.trim()
          ..body = _cards[i].$2.text.trim();
      }
    }
    Navigator.pop(context, z);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(z.kind.icon, color: z.kind.color),
        const SizedBox(width: 10),
        Expanded(child: Text('${z.kind.label} zone', style: TextStyle(color: k.text))),
      ]),
      content: SizedBox(
        width: 620,
        height: 520,
        child: ListView(children: [
          TextField(controller: _name, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Zone name (for the operator)')),
          ..._content(k),
          const SectionTitle('Background'),
          ColorDots(colors: ColorDots.backgrounds, value: z.background, onPick: (c) => setState(() => z.background = c)),
          const SizedBox(height: 8),
          _mediaPicker(
            k,
            label: 'Background picture or video',
            value: z.bgMedia,
            onPick: (m) => setState(() {
              z
                ..bgMedia = m?.file ?? ''
                ..bgMediaType = m?.type ?? '';
            }),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < MotionBackgrounds.names.length; i++)
              ChoiceChip(
                label: Text(MotionBackgrounds.names[i]),
                selected: z.bgMedia == 'motion:$i',
                onSelected: (on) => setState(() {
                  z
                    ..bgMedia = on ? 'motion:$i' : ''
                    ..bgMediaType = on ? 'motion' : '';
                }),
              ),
          ]),
          if (z.kind != ZoneKind.live && z.kind != ZoneKind.media && z.kind != ZoneKind.playlist && z.kind != ZoneKind.camera) ...[
            const SectionTitle('Text'),
            ColorDots(colors: ColorDots.texts, value: z.textColor, onPick: (c) => setState(() => z.textColor = c)),
            Row(children: [
              Text('Size', style: TextStyle(color: k.muted, fontSize: 12)),
              Expanded(
                child: Slider(value: z.textScale.clamp(0.5, 2.0), min: 0.5, max: 2.0, divisions: 15, label: '${(z.textScale * 100).round()}%', onChanged: (v) => setState(() => z.textScale = v)),
              ),
            ]),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _done, child: const Text('Done')),
      ],
    );
  }

  List<Widget> _content(Cockpit k) {
    switch (z.kind) {
      case ZoneKind.live:
        final themes = Presenter.to.themes;
        return [
          const SectionTitle('Live slides'),
          Text('Shows whatever is live in Presenter, laid out for this zone\'s shape.', style: TextStyle(color: k.muted, fontSize: 12)),
          const SizedBox(height: 8),
          DropdownButtonFormField<int?>(
            initialValue: z.themeId,
            dropdownColor: k.panel,
            decoration: const InputDecoration(labelText: 'Slide theme in this zone'),
            items: [
              DropdownMenuItem<int?>(value: null, child: Text("The slide's own theme", style: TextStyle(color: k.text))),
              for (final t in themes)
                if (t.id != null) DropdownMenuItem<int?>(value: t.id, child: Text(t.name, style: TextStyle(color: k.text))),
            ],
            onChanged: (v) => setState(() => z.themeId = v),
          ),
        ];
      case ZoneKind.media:
        return [
          const SectionTitle('Picture or video'),
          _mediaPicker(
            k,
            label: 'Shows',
            value: z.items.isEmpty ? '' : z.items.first.media,
            allowNone: false,
            onPick: (m) => setState(() => z.items = m == null ? [] : [ZoneItem(title: m.title, media: m.file, mediaType: m.type)]),
          ),
          _fitPicker(k),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: z.sound, onChanged: (v) => setState(() => z.sound = v),
              title: Text('Video sound (when the output plays sound)', style: TextStyle(color: k.text, fontSize: 13))),
        ];
      case ZoneKind.playlist:
        final chosen = z.items.map((i) => i.media).toList();
        return [
          SectionTitle('Playlist · ${z.items.length} items', trailing: _secondsPicker(k)),
          if (_media.isEmpty) Text('Add pictures or videos in Presenter › Media first.', style: TextStyle(color: k.muted, fontSize: 12)),
          for (final m in _media)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: chosen.contains(m.file),
              onChanged: (v) => setState(() {
                if (v == true) {
                  z.items.add(ZoneItem(title: m.title, media: m.file, mediaType: m.type));
                } else {
                  z.items.removeWhere((i) => i.media == m.file);
                }
              }),
              secondary: Icon(m.isVideo ? Icons.movie_outlined : Icons.image_outlined, color: k.muted),
              title: Text(m.title, style: TextStyle(color: k.text, fontSize: 13)),
              subtitle: chosen.contains(m.file) ? Text('#${chosen.indexOf(m.file) + 1}', style: TextStyle(color: k.cyan, fontSize: 11)) : null,
            ),
          _fitPicker(k),
        ];
      case ZoneKind.announcements:
        return [
          TextField(controller: _heading, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Small heading (ANNOUNCEMENT, WELCOME…)')),
          SectionTitle('Announcements · ${z.items.length}', trailing: _secondsPicker(k)),
          for (var i = 0; i < z.items.length; i++) _card(k, i),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                z.items.add(ZoneItem());
                _cards.add((TextEditingController(), TextEditingController()));
              }),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add an announcement'),
            ),
          ),
          const SectionTitle('Accent colour'),
          ColorDots(colors: ColorDots.accents, value: z.accent, onPick: (c) => setState(() => z.accent = c)),
        ];
      case ZoneKind.scripture:
        return [
          const SectionTitle('Bible verse'),
          Row(children: [
            Expanded(
              child: TextField(controller: _ref, style: TextStyle(color: k.text), onSubmitted: (_) => _lookUp(),
                  decoration: const InputDecoration(labelText: 'Reference', hintText: 'Lamentations 3:22-23')),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _lookUp, child: const Text('Look up')),
          ]),
          const SizedBox(height: 8),
          if (z.passage.isNotEmpty) Text('${z.reference}\n${z.passage}', style: TextStyle(color: k.muted, fontSize: 12)),
          const SectionTitle('Accent colour'),
          ColorDots(colors: ColorDots.accents, value: z.accent, onPick: (c) => setState(() => z.accent = c)),
        ];
      case ZoneKind.clock:
        return [
          SwitchListTile(contentPadding: EdgeInsets.zero, value: z.clock24, onChanged: (v) => setState(() => z.clock24 = v),
              title: Text('24-hour clock', style: TextStyle(color: k.text, fontSize: 13))),
        ];
      case ZoneKind.countdown:
        return [
          const SectionTitle('Countdown'),
          Text('Shows the countdown or SOLEDAYO X timer set with the Timer button in Presenter.', style: TextStyle(color: k.muted, fontSize: 12)),
        ];
      case ZoneKind.ticker:
        return [
          const SectionTitle('Scrolling text'),
          TextField(controller: _ticker, maxLines: 3, style: TextStyle(color: k.text), decoration: const InputDecoration(hintText: 'Welcome to church today · Youth Retreat on Saturday…')),
        ];
      case ZoneKind.camera:
        return [
          const SectionTitle('Camera'),
          DropdownButtonFormField<String>(
            key: ValueKey('cam-${_cams.length}'),
            initialValue: _cams.any((c) => c.id == z.camera) ? z.camera : '',
            dropdownColor: k.panel,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true, labelText: 'Camera or capture card'),
            items: [
              DropdownMenuItem(value: '', child: Text('The Mac\'s default camera', style: TextStyle(color: k.text))),
              for (final c in _cams) DropdownMenuItem(value: c.id, child: Text(c.name, style: TextStyle(color: k.text))),
            ],
            onChanged: (v) => setState(() {
              z.camera = v ?? '';
              z.cameraName = '';
              for (final c in _cams) {
                if (c.id == z.camera) z.cameraName = c.name;
              }
            }),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, children: [
            for (final (f, label) in const [('cover', 'Fill the zone'), ('contain', 'Whole picture'), ('fill', 'Stretch')])
              ChoiceChip(label: Text(label), selected: z.fit == f, onSelected: (_) => setState(() => z.fit = f)),
            FilterChip(label: const Text('Mirror'), selected: z.mirror, onSelected: (v) => setState(() => z.mirror = v)),
          ]),
          const SizedBox(height: 8),
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: CameraFeed(
                device: z.camera,
                name: z.cameraName.isEmpty ? 'Default camera' : z.cameraName,
                fit: z.fit == 'contain' ? BoxFit.contain : (z.fit == 'fill' ? BoxFit.fill : BoxFit.cover),
                mirror: z.mirror,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('Cameras, USB cameras and capture cards (Blackmagic, Elgato, HDMI to USB) appear here. '
              'One camera per output window: other camera zones in the same window show the same camera. '
              'The first time, macOS asks to allow the camera (System Settings › Privacy & Security › Camera).',
              style: TextStyle(color: k.muted, fontSize: 11)),
        ];
    }
  }

  void _lookUp() {
    final found = LedWall.to.lookUp(_ref.text);
    if (found == null) return;
    setState(() {
      z
        ..reference = found.$1
        ..passage = found.$2;
    });
  }

  Widget _card(Cockpit k, int i) {
    final it = z.items[i];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(border: Border.all(color: k.line), borderRadius: BorderRadius.circular(10)),
      child: Column(children: [
        Row(children: [
          Text('${i + 1}', style: TextStyle(color: k.muted, fontWeight: FontWeight.w700)),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _cards[i].$1, style: TextStyle(color: k.text), decoration: const InputDecoration(isDense: true, labelText: 'Title'))),
          IconButton(
            tooltip: 'Move up',
            icon: Icon(Icons.arrow_upward_rounded, color: k.muted, size: 18),
            onPressed: i == 0
                ? null
                : () => setState(() {
                      z.items.insert(i - 1, z.items.removeAt(i));
                      _cards.insert(i - 1, _cards.removeAt(i));
                    }),
          ),
          IconButton(
            tooltip: 'Remove',
            icon: Icon(Icons.close_rounded, color: k.red, size: 18),
            onPressed: () => setState(() {
              z.items.removeAt(i);
              final (a, b) = _cards.removeAt(i);
              a.dispose();
              b.dispose();
            }),
          ),
        ]),
        TextField(controller: _cards[i].$2, maxLines: 2, style: TextStyle(color: k.text), decoration: const InputDecoration(isDense: true, labelText: 'Words')),
        _mediaPicker(
          k,
          label: 'Picture (optional)',
          value: it.media,
          imagesOnly: true,
          onPick: (m) => setState(() {
            it
              ..media = m?.file ?? ''
              ..mediaType = m?.type ?? '';
          }),
        ),
      ]),
    );
  }

  Widget _secondsPicker(Cockpit k) => DropdownButton<int>(
        value: const [4, 5, 8, 10, 15, 20, 30, 60].contains(z.seconds) ? z.seconds : 10,
        dropdownColor: k.panel,
        underline: const SizedBox.shrink(),
        items: [for (final s in const [4, 5, 8, 10, 15, 20, 30, 60]) DropdownMenuItem(value: s, child: Text('$s s each', style: TextStyle(color: k.text, fontSize: 12)))],
        onChanged: (v) => setState(() => z.seconds = v ?? 10),
      );

  Widget _fitPicker(Cockpit k) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: DropdownButtonFormField<String>(
          initialValue: const ['cover', 'contain', 'fill'].contains(z.fit) ? z.fit : 'cover',
          dropdownColor: k.panel,
          decoration: const InputDecoration(labelText: 'Fit'),
          items: [
            DropdownMenuItem(value: 'cover', child: Text('Fill the zone (crop the edges)', style: TextStyle(color: k.text))),
            DropdownMenuItem(value: 'contain', child: Text('Fit inside (no cropping)', style: TextStyle(color: k.text))),
            DropdownMenuItem(value: 'fill', child: Text('Stretch', style: TextStyle(color: k.text))),
          ],
          onChanged: (v) => setState(() => z.fit = v ?? 'cover'),
        ),
      );

  Widget _mediaPicker(Cockpit k,
      {required String label, required String value, required void Function(MediaItem? m) onPick, bool allowNone = true, bool imagesOnly = false}) {
    final list = imagesOnly ? _media.where((m) => !m.isVideo).toList() : _media.toList();
    final known = list.any((m) => m.file == value);
    return DropdownButtonFormField<String>(
      initialValue: known ? value : (allowNone ? '' : null),
      dropdownColor: k.panel,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        if (allowNone) DropdownMenuItem(value: '', child: Text('None', style: TextStyle(color: k.muted))),
        for (final m in list)
          DropdownMenuItem(
            value: m.file,
            child: Row(children: [
              Icon(m.isVideo ? Icons.movie_outlined : Icons.image_outlined, size: 16, color: k.muted),
              const SizedBox(width: 8),
              Flexible(child: Text(m.title, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
            ]),
          ),
      ],
      onChanged: (v) {
        MediaItem? found;
        for (final m in list) {
          if (m.file == v) found = m;
        }
        onPick(v == null || v.isEmpty ? null : found);
      },
    );
  }
}
