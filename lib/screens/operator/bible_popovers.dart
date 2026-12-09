import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/bible_style.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/strongs.dart';
import '../../services/file_chooser.dart';
import '../../services/media_store.dart';

/// A small icon button for the Bible toolbar; filled when [on].
class ToolIcon extends StatelessWidget {
  const ToolIcon({super.key, this.live = false, required this.icon, required this.tooltip, this.onTap, this.on = false, this.label});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool on;
  final String? label;

  /// A go-live / output action: filled with the live colour (orange) instead of the brand colour.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final k0 = Cockpit.of(context);
    final brand = live ? k0.accent : k0.brand;
    final onBrand = live ? k0.onAccent : k0.onBrand;
    final k = k0;
    final fg = onTap == null ? k.muted.withValues(alpha: 0.5) : (on ? onBrand : k.text);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: on ? brand : k.bezel,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Container(
            height: 30,
            constraints: const BoxConstraints(minWidth: 32),
            padding: EdgeInsets.symmetric(horizontal: label == null ? 6 : 9),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: on ? brand : k.line)),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 16, color: fg),
              if (label != null) ...[const SizedBox(width: 5), Text(label!, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600))],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Opens [content] in a small floating card under [anchor] (the toolbar button that was pressed).
Future<void> showPopover(BuildContext anchor, {required double width, required Widget Function(BuildContext) content}) {
  final box = anchor.findRenderObject() as RenderBox?;
  final overlay = Overlay.of(anchor).context.findRenderObject() as RenderBox?;
  var at = const Offset(100, 100);
  if (box != null && overlay != null) at = box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay);
  return showGeneralDialog<void>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (ctx, anim, __) {
      final size = MediaQuery.of(ctx).size;
      final left = at.dx.clamp(8.0, size.width - width - 8);
      final k = Cockpit.of(ctx);
      return Stack(children: [
        Positioned(
          left: left,
          top: at.dy.clamp(8.0, size.height - 120),
          child: _PopIn(
            animation: anim,
            origin: Alignment(((at.dx - left + 16) / width) * 2 - 1, -1),
            child: Material(
            color: k.panel,
            elevation: 12,
            shadowColor: Colors.black,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: width,
              constraints: BoxConstraints(maxHeight: size.height - at.dy.clamp(8.0, size.height - 120) - 12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: k.line)),
              child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: content(ctx)),
            ),
          ),
          ),
        ),
      ]);
    },
    transitionBuilder: (_, __, ___, child) => child,
  );
}

/// The popover's entrance: it grows out of its button with a slight overshoot while it fades in,
/// and shrinks back towards the button when it closes.
class _PopIn extends StatelessWidget {
  const _PopIn({required this.animation, required this.origin, required this.child});

  final Animation<double> animation;
  final Alignment origin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
    final grow = CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
    return FadeTransition(
      opacity: fade,
      child: AnimatedBuilder(
        animation: grow,
        builder: (_, c) => Transform(
          alignment: origin,
          transform: Matrix4.identity()
            ..translateByDouble(0.0, -8 * (1 - grow.value), 0.0, 1.0)
            ..scaleByDouble(0.9 + 0.1 * grow.value, 0.9 + 0.1 * grow.value, 1.0, 1.0),
          child: c,
        ),
        child: child,
      ),
    );
  }
}

Widget _head(Cockpit k, String title, {List<Widget> badges = const []}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Text(title, style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w700)),
        for (final b in badges) ...[const SizedBox(width: 6), b],
        const Spacer(),
        Builder(builder: (c) => InkWell(onTap: () => Navigator.pop(c), child: Icon(Icons.close_rounded, size: 16, color: k.muted))),
      ]),
    );

Widget _label(Cockpit k, String t, {String? value}) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Row(children: [
        Text(t.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
        const Spacer(),
        if (value != null) Text(value, style: TextStyle(color: k.text, fontSize: 11, fontWeight: FontWeight.w600)),
      ]),
    );

Widget _badge(Cockpit k, String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: k.line)),
      child: Text(t, style: TextStyle(color: k.muted, fontSize: 10, fontWeight: FontWeight.w600)),
    );

Widget _dropdown<T>(Cockpit k, T value, Map<T, String> items, ValueChanged<T> onChanged) => Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.line)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: items.containsKey(value) ? value : items.keys.first,
          isExpanded: true,
          dropdownColor: k.panel,
          style: TextStyle(color: k.text, fontSize: 12.5),
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );

Widget _segments(Cockpit k, String value, Map<String, String> items, ValueChanged<String> onChanged) => Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.line)),
      child: Row(children: [
        for (final e in items.entries)
          Expanded(
            child: InkWell(
              onTap: () => onChanged(e.key),
              child: Container(
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: value == e.key ? k.brand : Colors.transparent, borderRadius: BorderRadius.circular(4)),
                child: Text(e.value, style: TextStyle(color: value == e.key ? k.onBrand : k.muted, fontSize: 11.5, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
      ]),
    );

// ==================================================================== background

/// The picture button: what is behind the scripture (theme's own, solid colour, gradient, picture or video),
/// for full screen or lower third (or both when linked). The screens change as you edit.
void showBibleBackground(BuildContext anchor) {
  showPopover(anchor, width: 300, content: (_) => const _BackgroundEditor());
}

class _BackgroundEditor extends StatelessWidget {
  const _BackgroundEditor();

  static const _colors = [
    0xFF000000, 0xFF1A1A1A, 0xFF0B1A33, 0xFF1E3A66, 0xFF1E1240, 0xFF4B2C8A, 0xFF3A0B1E, 0xFFA21F4F, //
    0xFF0B2A1C, 0xFF2E7D4F, 0xFF0B3A5C, 0xFF2D8FCB, 0xFF5A3A0B, 0xFFC98A2B, 0xFFFFFFFF, 0xFF7A7A7A,
  ];

  Future<void> _pick(BibleStyle st, BibleBackground b, String kind) async {
    final video = kind == 'video';
    try {
      final paths = await FileChooser.pickPaths(
        extensions: video ? MediaStore.videoExtensions : MediaStore.imageExtensions,
        prompt: video ? 'Choose a video for the Bible background' : 'Choose a picture for the Bible background',
        multiple: false,
      );
      if (paths.isEmpty) return;
      final items = await Presenter.to.importMediaFiles(paths);
      if (items.isEmpty) return;
      st.setBackground(b.copyWith(kind: kind, media: items.first.file));
    } catch (e) {
      Presenter.to.say('$e'.replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final st = BibleStyle.to;
    return Obx(() {
      st.fsBackground.value;
      st.ltBackground.value;
      final b = st.background;
      final p = Presenter.to;
      final mediaOfKind = [for (final m in p.media) if ((b.kind == 'video') == m.isVideo) m];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        _head(k, 'Bible background', badges: [_badge(k, st.layout.value == 'lt' ? 'LT' : 'FS'), if (st.linked.value) _badge(k, 'Linked')]),
        _label(k, 'Fill type'),
        _dropdown<String>(k, b.kind, const {'theme': 'Theme background', 'solid': 'Solid colour', 'gradient': 'Gradient', 'image': 'Picture', 'video': 'Video'},
            (v) => st.setBackground(b.copyWith(kind: v))),
        if (!b.isTheme) ...[
          _label(k, 'Opacity', value: '${(b.opacity * 100).round()}%'),
          Slider(value: b.opacity, onChanged: (v) => st.setBackground(b.copyWith(opacity: v))),
        ],
        if (b.kind == 'solid') ...[
          _label(k, 'Colour'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in _colors) _Swatch(color: c, selected: b.color1 == c, onTap: () => st.setBackground(b.copyWith(color1: c))),
          ]),
        ],
        if (b.kind == 'gradient') ...[
          _label(k, 'Gradient type'),
          _dropdown<String>(k, b.gradientType, const {'linear': 'Linear gradient', 'radial': 'Radial gradient'}, (v) => st.setBackground(b.copyWith(gradientType: v))),
          _label(k, 'Colour stops'),
          Row(children: [
            _ColorStop(color: b.color1, onPick: (c) => st.setBackground(b.copyWith(color1: c))),
            const SizedBox(width: 6),
            Expanded(
              child: Container(
                height: 30,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: LinearGradient(colors: [Color(b.color1), Color(b.color2)])),
                alignment: Alignment.center,
                child: InkWell(
                  onTap: () => st.setBackground(b.copyWith(color1: b.color2, color2: b.color1)),
                  child: const Tooltip(message: 'Swap the colours', child: Icon(Icons.swap_horiz_rounded, size: 18, color: Colors.white)),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _ColorStop(color: b.color2, onPick: (c) => st.setBackground(b.copyWith(color2: c))),
          ]),
          if (b.gradientType == 'linear') ...[
            _label(k, 'Gradient angle', value: '${b.angle.round()}°'),
            Row(children: [
              Transform.rotate(angle: b.angle * 3.14159 / 180, child: Icon(Icons.arrow_right_alt_rounded, color: k.text)),
              Expanded(child: Slider(value: b.angle.clamp(0, 359), min: 0, max: 359, onChanged: (v) => st.setBackground(b.copyWith(angle: v.roundToDouble())))),
            ]),
            _dropdown<double>(k, BibleBackground.angles.any((a) => a.$1 == b.angle) ? b.angle : -1, {
              if (!BibleBackground.angles.any((a) => a.$1 == b.angle)) -1: '${b.angle.round()}° (custom)',
              for (final a in BibleBackground.angles) a.$1: a.$2,
            }, (v) {
              if (v >= 0) st.setBackground(b.copyWith(angle: v));
            }),
          ],
          _label(k, 'Presets'),
          Row(children: [
            for (final pr in BibleBackground.presets)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Tooltip(
                    message: pr.$1,
                    child: InkWell(
                      onTap: () => st.setBackground(b.copyWith(color1: pr.$2, color2: pr.$3)),
                      child: Container(
                        height: 22,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: b.color1 == pr.$2 && b.color2 == pr.$3 ? k.brand : k.line, width: b.color1 == pr.$2 && b.color2 == pr.$3 ? 2 : 1),
                          gradient: LinearGradient(colors: [Color(pr.$2), Color(pr.$3)]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ],
        if (b.kind == 'image' || b.kind == 'video') ...[
          _label(k, 'Media'),
          Row(children: [
            OutlinedButton(onPressed: () => _pick(st, b, b.kind), child: Text(b.kind == 'video' ? 'Import video…' : 'Import picture…')),
            const SizedBox(width: 8),
            Flexible(child: Text('or pick from the media library', style: TextStyle(color: k.muted, fontSize: 11))),
          ]),
          if (mediaOfKind.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in mediaOfKind.take(12))
                InkWell(
                  onTap: () => st.setBackground(b.copyWith(media: m.file)),
                  child: Container(
                    width: 84,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: b.media == m.file ? k.brand : k.line, width: b.media == m.file ? 2 : 1)),
                    child: Column(children: [
                      Icon(m.isVideo ? Icons.movie_outlined : Icons.image_outlined, size: 20, color: k.muted),
                      Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 10)),
                    ]),
                  ),
                ),
            ]),
          ],
          _label(k, 'Fit mode'),
          _segments(k, b.fit, const {'cover': 'Cover', 'contain': 'Contain', 'stretch': 'Stretch'}, (v) => st.setBackground(b.copyWith(fit: v))),
          if (b.kind == 'video')
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: b.loop,
              onChanged: (v) => st.setBackground(b.copyWith(loop: v ?? true)),
              title: Text('Loop video background', style: TextStyle(color: k.text, fontSize: 12.5)),
            ),
        ],
        const SizedBox(height: 10),
        Text(
          st.linked.value ? 'Linked: full screen and lower third share this background.' : 'Editing the ${st.layout.value == 'lt' ? 'lower third' : 'full screen'} background.',
          style: TextStyle(color: k.muted, fontSize: 11),
        ),
      ]);
    });
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.selected, required this.onTap});

  final int color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(color: Color(color), borderRadius: BorderRadius.circular(5), border: Border.all(color: selected ? k.brand : k.line, width: selected ? 2 : 1)),
      ),
    );
  }
}

/// A colour square that opens a small palette.
class _ColorStop extends StatelessWidget {
  const _ColorStop({required this.color, required this.onPick});

  final int color;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return PopupMenuButton<int>(
      tooltip: 'Choose a colour',
      color: k.panel,
      onSelected: onPick,
      itemBuilder: (_) => [
        PopupMenuItem<int>(
          enabled: false,
          child: SizedBox(
            width: 230,
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in _BackgroundEditor._colors)
                Builder(builder: (ctx) => _Swatch(color: c, selected: c == color, onTap: () => Navigator.pop(ctx, c))),
            ]),
          ),
        ),
      ],
      child: Container(width: 30, height: 30, decoration: BoxDecoration(color: Color(color), borderRadius: BorderRadius.circular(6), border: Border.all(color: k.line))),
    );
  }
}

// ==================================================================== text animation

/// The fx button: how verses arrive on the screen, and how fast.
/// With [songs], the same for song lyrics.
void showTextAnimation(BuildContext anchor, {bool songs = false}) {
  showPopover(anchor, width: 280, content: (_) => _AnimationEditor(songs: songs));
}

class _AnimationEditor extends StatelessWidget {
  const _AnimationEditor({this.songs = false});

  final bool songs;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final st = BibleStyle.to;
    return Obx(() {
      final a = songs ? st.songAnimation.value : st.animation.value;
      void set(TextAnimation v) => songs ? st.setSongAnimation(v) : st.setAnimation(v);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        _head(k, 'Text animation'),
        for (final e in TextAnimation.kinds.entries)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(a.kind == e.key ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 18, color: a.kind == e.key ? k.brand : k.muted),
            onTap: () => set(TextAnimation(kind: e.key, speed: a.speed)),
            title: Text(e.value, style: TextStyle(color: k.text, fontSize: 12.5)),
          ),
        if (a.on) ...[
          _label(k, a.kind == 'lines' ? 'Speed (lines a second)' : 'Speed (words a second)', value: a.speed.toStringAsFixed(1)),
          Slider(value: a.speed, min: 0.5, max: 12, divisions: 23, onChanged: (v) => set(TextAnimation(kind: a.kind, speed: v))),
        ],
        const SizedBox(height: 6),
        Text('Applies to scripture on the screens. The next verse you show uses it.', style: TextStyle(color: k.muted, fontSize: 11)),
      ]);
    });
  }
}

// ==================================================================== Strong's word card

/// A Strong's number's card: the original word, how to say it, its meaning, derivation (with links
/// to the words it comes from), KJV usage, and Project Word Study (puts it on the screens).
void showStrongsCard(BuildContext anchor, String id) {
  showPopover(anchor, width: 340, content: (_) => _StrongsCard(id: id));
}

class _StrongsCard extends StatefulWidget {
  const _StrongsCard({required this.id});

  final String id;

  @override
  State<_StrongsCard> createState() => _StrongsCardState();
}

class _StrongsCardState extends State<_StrongsCard> {
  late String _id = widget.id;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final s = Strongs.loaded;
    final e = s?.entry(_id);
    if (e == null) return Text('No dictionary entry for $_id.', style: TextStyle(color: k.muted));
    Widget box(String t, {bool italic = false}) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.line)),
          child: Text(t, style: TextStyle(color: k.text, fontSize: 12.5, height: 1.35, fontStyle: italic ? FontStyle.italic : FontStyle.normal)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.lemma, style: TextStyle(color: k.text, fontSize: 30, fontWeight: FontWeight.w700)),
            Text('/ ${e.translit} /${e.pron.isNotEmpty ? '  ·  ${e.pron}' : ''}', style: TextStyle(color: k.muted, fontSize: 12.5, fontStyle: FontStyle.italic)),
          ]),
        ),
        _badge(k, '${e.id} (${e.language})'),
        const SizedBox(width: 6),
        InkWell(onTap: () => Navigator.pop(context), child: Icon(Icons.close_rounded, size: 16, color: k.muted)),
      ]),
      const SizedBox(height: 8),
      Text(e.gloss[0].toUpperCase() + e.gloss.substring(1), style: TextStyle(color: k.text, fontSize: 16, fontWeight: FontWeight.w700)),
      if (e.derivation.isNotEmpty) ...[
        _label(k, 'Derivation & etymology'),
        box(e.derivation, italic: true),
        if (e.related.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 6, children: [
              for (final r in e.related) ActionChip(label: Text(r), onPressed: () => setState(() => _id = r)),
            ]),
          ),
      ],
      _label(k, 'Strong\'s definition'),
      box(e.definition),
      if (e.kjvUsage.isNotEmpty) ...[
        _label(k, 'KJV translation usage'),
        box(e.kjvUsage),
      ],
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () {
              Presenter.to.showWordStudy(e, live: true);
              Navigator.pop(context);
            },
            icon: const Icon(Icons.cast_rounded, size: 16),
            label: const Text('Project word study'),
          ),
        ),
        const SizedBox(width: 6),
        OutlinedButton(
          onPressed: () {
            Presenter.to.showWordStudy(e);
            Navigator.pop(context);
          },
          child: const Text('Preview'),
        ),
      ]),
    ]);
  }
}
