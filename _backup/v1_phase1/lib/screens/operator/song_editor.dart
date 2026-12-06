import 'package:flutter/material.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/models.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/slide_view.dart';

/// Add or edit a song: details, lyrics with [Verse 1] / [Chorus] headings, and the order they are sung.
class SongEditor extends StatefulWidget {
  const SongEditor({super.key, this.song});

  final Song? song;

  static Future<void> open(BuildContext context, {Song? song}) => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SongEditor(song: song),
      );

  @override
  State<SongEditor> createState() => _SongEditorState();
}

class _SongEditorState extends State<SongEditor> {
  late final _title = TextEditingController(text: widget.song?.title ?? '');
  late final _author = TextEditingController(text: widget.song?.author ?? '');
  late final _year = TextEditingController(text: widget.song?.year ?? '');
  late final _copyright = TextEditingController(text: widget.song?.copyright ?? '');
  late final _lyrics = TextEditingController(text: widget.song?.lyricsText ?? '[Verse 1]\n\n\n[Chorus]\n');
  late final _arrangement = TextEditingController(text: widget.song?.arrangementCodes ?? '');
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_title, _author, _year, _copyright, _lyrics, _arrangement]) {
      c.dispose();
    }
    super.dispose();
  }

  Song get _draft {
    final base = Song(
      id: widget.song?.id,
      title: _title.text.trim(),
      author: _author.text.trim(),
      year: _year.text.trim(),
      copyright: _copyright.text.trim(),
      sections: Song.parseLyrics(_lyrics.text),
    );
    return base.copyWith(arrangement: base.parseArrangement(_arrangement.text));
  }

  Future<void> _save() async {
    final d = _draft;
    if (d.title.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Give the song a title')));
      return;
    }
    if (d.sections.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Type or paste the lyrics')));
      return;
    }
    setState(() => _saving = true);
    final saved = await Presenter.to.saveSong(d);
    if (!mounted) return;
    Navigator.of(context).pop();
    if (saved != null) Presenter.to.showSong(saved);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final draft = _draft;
    final slides = draft.slides();
    final p = Presenter.to;

    InputDecoration deco(String label, {String? hint}) => InputDecoration(labelText: label, hintText: hint, isDense: true);

    return Dialog(
      backgroundColor: k.bg,
      insetPadding: const EdgeInsets.all(28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.radius + 4)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180, maxHeight: 860),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.music_note_rounded, color: k.cyan),
              const SizedBox(width: 10),
              Expanded(
                child: Text(widget.song == null ? 'New song' : 'Edit song',
                    style: TextStyle(color: k.text, fontSize: 20, fontWeight: FontWeight.w700)),
              ),
              CButton('Cancel', onPressed: _saving ? null : () => Navigator.of(context).pop()),
              const SizedBox(width: 8),
              CButton('Save', icon: Icons.check_rounded, color: k.green, filled: true, onPressed: _saving ? null : _save),
            ]),
            const SizedBox(height: 14),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // ---- left: the text
                Expanded(
                  flex: 5,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(flex: 3, child: TextField(controller: _title, style: TextStyle(color: k.text), decoration: deco('Title'), onChanged: (_) => setState(() {}))),
                      const SizedBox(width: 10),
                      Expanded(flex: 2, child: TextField(controller: _author, style: TextStyle(color: k.text), decoration: deco('Author'), onChanged: (_) => setState(() {}))),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      SizedBox(width: 110, child: TextField(controller: _year, style: TextStyle(color: k.text), decoration: deco('Year'))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _copyright,
                          style: TextStyle(color: k.text),
                          decoration: deco('Copyright / licence', hint: 'Public domain, or © … CCLI #…'),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Expanded(
                      child: TextField(
                        controller: _lyrics,
                        expands: true,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w400).copyWith(height: 1.5),
                        onChanged: (_) => setState(() {}),
                        decoration: deco('Lyrics', hint: '[Verse 1]\nAmazing grace…\n\n[Chorus]\n…').copyWith(alignLabelWithHint: true),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Start each part with a heading in brackets: [Verse 1], [Chorus], [Bridge], [Pre-Chorus], [Ending]. '
                      'Pasting lyrics with no headings works too: each block becomes a verse. Parts longer than 4 lines are split into two slides.',
                      style: TextStyle(color: k.muted, fontSize: 12),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _arrangement,
                      style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w500),
                      onChanged: (_) => setState(() {}),
                      decoration: deco('Order sung (optional)', hint: 'e.g. V1 C V2 C B C — empty: chorus after every verse'),
                    ),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final s in draft.sections) CTag('${s.code} = ${s.label}', color: _groupColor(k, s.label), outline: true),
                    ]),
                  ]),
                ),
                const SizedBox(width: 16),
                // ---- right: the slides it makes
                Expanded(
                  flex: 4,
                  child: CPanel(
                    title: '${slides.length} slide${slides.length == 1 ? '' : 's'}',
                    child: Expanded(
                      child: slides.isEmpty
                          ? Center(child: Text('The slides appear here as you type.', style: TextStyle(color: k.muted)))
                          : GridView.builder(
                              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 240, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 16 / 11),
                              itemCount: slides.length,
                              itemBuilder: (_, i) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                AspectRatio(
                                  aspectRatio: 16 / 9,
                                  child: SlideView(
                                    animate: false,
                                    rounded: 6,
                                    state: SlideView.stateFor(slides[i], background: p.background.value, font: p.font.value, showFooter: p.showFooter.value),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(children: [
                                  Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: _groupColor(k, slides[i].group))),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text(slides[i].group, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12))),
                                ]),
                              ]),
                            ),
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
}

/// Verse blue, chorus amber, bridge purple, scripture green… used on every slide label.
Color _groupColor(Cockpit k, String group) => groupColor(k, group);

Color groupColor(Cockpit k, String group) {
  final g = group.toLowerCase();
  if (g.startsWith('chorus') || g.startsWith('refrain')) return k.amber;
  if (g.startsWith('bridge')) return const Color(0xFFB98CFF);
  if (g.startsWith('pre')) return const Color(0xFFFF9F7A);
  if (g.startsWith('verse')) return k.cyan;
  if (RegExp(r'\d+:\d+').hasMatch(g)) return k.green;
  return k.muted;
}
