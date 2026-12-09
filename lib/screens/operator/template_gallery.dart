import 'dart:async';

import 'package:flutter/material.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/models.dart';
import '../../data/slide_theme.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/slide_view.dart';

/// Ready-made display templates for different programmes: scripture beside or under the preacher,
/// worship lyrics, announcements, seasons. Preview one (with its entrance), then add it to the
/// church's themes and use it for scripture, songs, or the item showing.
class TemplateGallery extends StatefulWidget {
  const TemplateGallery({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const TemplateGallery());

  @override
  State<TemplateGallery> createState() => _TemplateGalleryState();
}

class _TemplateGalleryState extends State<TemplateGallery> {
  final p = Presenter.to;
  SlideTheme _picked = SlideTheme.gallery.first;
  bool _scripture = true;

  /// A picture or video to show behind (as the preacher's video would be); '' = the template's own.
  String _behind = '';
  bool _showWords = true;
  Timer? _replay;

  @override
  void dispose() {
    _replay?.cancel();
    super.dispose();
  }

  static const _verse = SlideData(
    group: 'Psalm 46:1',
    text: 'God is our refuge and strength, a very present help in trouble.',
    footer: 'Psalm 46:1 · KJV',
  );
  static const _song = SlideData(
    group: 'Chorus',
    text: 'Great is Thy faithfulness!\nGreat is Thy faithfulness!\nMorning by morning new mercies I see',
    footer: 'Great Is Thy Faithfulness · Thomas Chisholm',
  );

  LiveState _state(SlideTheme t, {bool words = true}) {
    var s = SlideView.stateFor(words ? (_scripture ? _verse : _song) : null, theme: t, kind: _scripture ? 'scripture' : 'song');
    if (_behind.isNotEmpty) {
      final m = p.media.firstWhere((x) => x.file == _behind, orElse: () => p.media.first);
      s = s.copyWith(bgMedia: m.file, bgMediaType: m.type);
    }
    return s.copyWith(transition: 'fade', transitionMs: 700);
  }

  /// Plays the entrance again: the words leave, then come back.
  void _playEntrance() {
    _replay?.cancel();
    setState(() => _showWords = false);
    _replay = Timer(const Duration(milliseconds: 450), () {
      if (mounted) setState(() => _showWords = true);
    });
  }

  void _pick(SlideTheme t) {
    setState(() => _picked = t);
    _playEntrance();
  }

  /// Copies the template into the church's themes (once: the same name is reused).
  Future<SlideTheme> _add(SlideTheme t) async {
    for (final mine in p.themes) {
      if (mine.name == t.name) return mine;
    }
    return p.saveTheme(SlideTheme.fromJson({...t.toJson(), 'id': null}));
  }

  Future<void> _use(String how) async {
    final saved = await _add(_picked);
    if (saved.id == null) return;
    switch (how) {
      case 'scripture':
        p.setDefaultTheme(ScheduleKind.scripture, saved.id!);
      case 'songs':
        p.setDefaultTheme(ScheduleKind.song, saved.id!);
      case 'item':
        p.setShowingTheme(saved.id);
    }
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(switch (how) {
          'scripture' => '“${saved.name}” is now the look for scripture.',
          'songs' => '“${saved.name}” is now the look for songs.',
          'item' => '“${saved.name}” is used for the item showing.',
          _ => '“${saved.name}” added to your themes.',
        }),
        duration: const Duration(seconds: 3),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final groups = <String, List<SlideTheme>>{};
    for (final t in SlideTheme.gallery) {
      groups.putIfAbsent(t.group, () => []).add(t);
    }
    final media = p.media.toList();
    return Dialog(
      backgroundColor: k.bg,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.radius + 4)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1400, maxHeight: 900),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.auto_awesome_mosaic_outlined, color: k.cyan),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Display templates', style: TextStyle(color: k.text, fontSize: 20, fontWeight: FontWeight.w700)),
                  Text('Ready-made looks for each kind of programme. Each brings its own entrance animation.', style: TextStyle(color: k.muted, fontSize: 12)),
                ]),
              ),
              CButton('Close', onPressed: () => Navigator.of(context).pop()),
            ]),
            const SizedBox(height: 14),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // ---- the templates
                Expanded(
                  flex: 6,
                  child: ListView(children: [
                    for (final e in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(2, 6, 0, 8),
                        child: Text(e.key.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
                      ),
                      Wrap(spacing: 12, runSpacing: 12, children: [for (final t in e.value) _card(k, t)]),
                      const SizedBox(height: 14),
                    ],
                  ]),
                ),
                const SizedBox(width: 16),
                // ---- the chosen one, large, with its entrance
                SizedBox(
                  width: 520,
                  child: CPanel(
                    title: _picked.name,
                    // Expanded: the panel's column then has a height, so the Spacer below can push the buttons down.
                    child: Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      AspectRatio(
                        aspectRatio: 16 / 9,
                        child: SlideView(state: _state(_picked, words: _showWords), rounded: 8, playVideo: true, forceMute: true),
                      ),
                      const SizedBox(height: 10),
                      Row(children: [
                        CButton('Play the entrance', icon: Icons.replay_rounded, height: 34, onPressed: _playEntrance),
                        const Spacer(),
                        ChoiceChip(label: const Text('Scripture'), selected: _scripture, onSelected: (_) => setState(() => _scripture = true)),
                        const SizedBox(width: 6),
                        ChoiceChip(label: const Text('Song'), selected: !_scripture, onSelected: (_) => setState(() => _scripture = false)),
                      ]),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: _behind,
                        dropdownColor: k.panel,
                        isExpanded: true,
                        decoration: const InputDecoration(isDense: true, labelText: 'Show it over'),
                        items: [
                          DropdownMenuItem(value: '', child: Text("The template's own background", style: TextStyle(color: k.text))),
                          for (final m in media)
                            DropdownMenuItem(
                              value: m.file,
                              child: Row(children: [
                                Icon(m.isVideo ? Icons.movie_outlined : Icons.image_outlined, size: 16, color: k.muted),
                                const SizedBox(width: 8),
                                Flexible(child: Text(m.title, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
                              ]),
                            ),
                        ],
                        onChanged: (v) => setState(() => _behind = v ?? ''),
                      ),
                      const SizedBox(height: 10),
                      Text(_describe(_picked), style: TextStyle(color: k.muted, fontSize: 12)),
                      const Spacer(),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        CButton('Use for scripture', icon: Icons.menu_book_outlined, color: k.green, filled: true, onPressed: () => _use('scripture')),
                        CButton('Use for songs', icon: Icons.music_note_outlined, color: k.green, onPressed: () => _use('songs')),
                        if (p.showing.value != null) CButton('Use for this item', icon: Icons.check_rounded, onPressed: () => _use('item')),
                        CButton('Just add it', icon: Icons.add_rounded, onPressed: () => _use('add')),
                      ]),
                      const SizedBox(height: 6),
                      Text('Added templates appear in Themes, where you can change the font, colours and box.', style: TextStyle(color: k.muted, fontSize: 11)),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  static String _describe(SlideTheme t) {
    final where = switch (t.layout) {
      TextLayout.full => 'Words across the whole screen.',
      TextLayout.lowerThird => 'Words in a bar along the bottom, so the preacher or the band stays in view.',
      TextLayout.sidePanel => 'Words in a panel on the right; the preacher\'s video shows on the left.',
      TextLayout.card => 'Words in a card in the middle of the screen.',
      TextLayout.split => 'Screen split in two: the picture on the left, the words on the right.',
      TextLayout.banner => 'Words in a band across the top.',
    };
    final enter = Entrances.all[t.entrance] ?? 'Fade';
    return '$where  Entrance: ${t.entrance.isEmpty ? "the operator's transition" : enter.toLowerCase()}.${t.glass ? ' Frosted glass box.' : ''}';
  }

  Widget _card(Cockpit k, SlideTheme t) {
    final on = t.name == _picked.name;
    final mine = p.themes.any((x) => x.name == t.name);
    return SizedBox(
      width: 236,
      child: Material(
        color: on ? k.cyan.withValues(alpha: 0.12) : k.panel,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _pick(t),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? k.cyan : k.line, width: on ? 2 : 1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AspectRatio(aspectRatio: 16 / 9, child: SlideView(state: _state(t), rounded: 6, thumbnail: true, animate: false)),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(child: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12.5, fontWeight: FontWeight.w600))),
                if (mine) Icon(Icons.check_circle_rounded, size: 15, color: k.green),
              ]),
              Text('${t.layout.label} · ${t.entrance.isEmpty ? 'transition' : (Entrances.all[t.entrance] ?? '')}', style: TextStyle(color: k.muted, fontSize: 11)),
            ]),
          ),
        ),
      ),
    );
  }
}
