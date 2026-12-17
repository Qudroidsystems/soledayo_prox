import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/lyrics_tidy.dart';
import '../../data/models.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/slide_view.dart';

/// Add or edit a song: details, lyrics with [Verse 1] / [Chorus] headings, and the order they are sung.
class SongEditor extends StatefulWidget {
  const SongEditor({super.key, this.song});

  final Song? song;

  static Future<void> open(BuildContext context, {Song? song}) => showSmoothDialog<void>(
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
  late final _key = TextEditingController(text: widget.song?.key ?? '');
  late final _bpm = TextEditingController(text: widget.song?.bpm ?? '');
  late final _ccli = TextEditingController(text: '${widget.song?.meta['ccli'] ?? ''}');
  late final _chords = TextEditingController(text: widget.song?.chordsText ?? '');

  /// The second language, in the same [Verse 1] layout; matched to the primary parts by heading.
  late final _translation = TextEditingController(
    text: (widget.song?.sections ?? const <SongSection>[])
        .where((x) => x.translation.trim().isNotEmpty)
        .map((x) => '[${x.label}]\n${x.translation.trim()}')
        .join('\n\n'),
  );
  String _lyricsTab = 'primary';

  /// The lyrics and order before "Tidy pasted lyrics", for "Undo tidy".
  (String, String)? _beforeTidy;

  void _tidy() {
    final (lyrics, order) = LyricsTidy.tidy(_lyrics.text);
    if (lyrics.trim().isEmpty) return;
    setState(() {
      _beforeTidy = (_lyrics.text, _arrangement.text);
      _lyrics.text = lyrics;
      if (order.isNotEmpty) _arrangement.text = order;
    });
  }
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_title, _author, _year, _copyright, _lyrics, _arrangement, _translation, _key, _bpm, _ccli, _chords]) {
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
      sections: _withTranslation(Song.parseLyrics(_lyrics.text), Song.parseLyrics(_translation.text)),
    );
    return base.copyWith(arrangement: base.parseArrangement(_arrangement.text), meta: widget.song?.meta ?? const {}).withMeta({
      'key': _key.text,
      'bpm': _bpm.text,
      'ccli': _ccli.text,
      'chords': Song.parseChords(_chords.text),
    });
  }

  /// Puts each translated part with the primary part of the same heading (or, without
  /// headings, in the same position).
  static List<SongSection> _withTranslation(List<SongSection> primary, List<SongSection> tr) {
    if (tr.isEmpty) return primary;
    return [
      for (var i = 0; i < primary.length; i++)
        SongSection(
          label: primary[i].label,
          text: primary[i].text,
          translation: (tr.firstWhereOrNull((t) => t.label.toLowerCase() == primary[i].label.toLowerCase()) ?? (i < tr.length ? tr[i] : null))?.text ?? '',
        ),
    ];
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
                    Row(children: [
                      SizedBox(width: 90, child: TextField(controller: _key, style: TextStyle(color: k.text), decoration: deco('Key', hint: 'G'))),
                      const SizedBox(width: 10),
                      SizedBox(width: 90, child: TextField(controller: _bpm, style: TextStyle(color: k.text), decoration: deco('Tempo', hint: '72'))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _ccli,
                          style: TextStyle(color: k.text),
                          decoration: deco('CCLI song number', hint: widget.song?.ccli.isNotEmpty ?? false ? widget.song!.ccli : 'For song reports'),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      for (final e in const {'primary': 'Primary', 'translation': 'Translation', 'chords': 'Chords (band)'}.entries)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(e.value),
                            selected: _lyricsTab == e.key,
                            onSelected: (_) => setState(() {
                              _lyricsTab = e.key;
                              // Starting a chord chart: begin from the lyrics, ready for chords.
                              if (e.key == 'chords' && _chords.text.trim().isEmpty) _chords.text = _lyrics.text;
                            }),
                          ),
                        ),
                      const Spacer(),
                      if (_lyricsTab == 'translation')
                        Text('Same headings as the primary lyrics, line for line', style: TextStyle(color: k.muted, fontSize: 11)),
                      if (_lyricsTab == 'chords')
                        Text('Chords in brackets before the word: [G]Amazing [C]grace. Only the band sees them.', style: TextStyle(color: k.muted, fontSize: 11)),
                      if (_lyricsTab == 'primary') ...[
                        if (_beforeTidy != null)
                          TextButton.icon(
                            onPressed: () => setState(() {
                              _lyrics.text = _beforeTidy!.$1;
                              _arrangement.text = _beforeTidy!.$2;
                              _beforeTidy = null;
                            }),
                            icon: const Icon(Icons.undo_rounded, size: 16),
                            label: const Text('Undo tidy'),
                          ),
                        Tooltip(
                          message: 'For lyrics pasted from a website or a message: takes out chords and numbers, '
                              'finds the chorus, verses, pre-chorus and bridge, and the order they are sung',
                          child: TextButton.icon(onPressed: _tidy, icon: const Icon(Icons.auto_fix_high_rounded, size: 16), label: const Text('Tidy pasted lyrics')),
                        ),
                      ],
                    ]),
                    const SizedBox(height: 8),
                    if (_lyricsTab == 'chords')
                      Expanded(
                        child: TextField(
                          controller: _chords,
                          expands: true,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w400).copyWith(height: 1.5),
                          decoration: deco('Chord charts', hint: '[Verse 1]\n[G]Amazing [G7]grace, how [C]sweet the [G]sound\n\n[Chorus]\n…').copyWith(alignLabelWithHint: true),
                        ),
                      )
                    else if (_lyricsTab == 'translation')
                      Expanded(
                        child: TextField(
                          controller: _translation,
                          expands: true,
                          maxLines: null,
                          textAlignVertical: TextAlignVertical.top,
                          style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w400).copyWith(height: 1.5),
                          decoration: deco('Translation', hint: '[Verse 1]\nGrâce infinie…\n\n[Chorus]\n…').copyWith(alignLabelWithHint: true),
                        ),
                      )
                    else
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
                                    state: SlideView.stateFor(slides[i], theme: p.themeById(p.songThemeId.value)),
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

/// A grey for each part (verse, chorus, bridge, scripture…), used on every slide label.
Color _groupColor(Cockpit k, String group) => groupColor(k, group);

Color groupColor(Cockpit k, String group) {
  final g = group.toLowerCase();
  if (g.startsWith('chorus') || g.startsWith('refrain')) return k.amber;
  if (g.startsWith('bridge')) return k.text;
  if (g.startsWith('pre')) return k.amber;
  if (g.startsWith('verse')) return k.cyan;
  if (RegExp(r'\d+:\d+').hasMatch(g)) return k.green;
  return k.muted;
}
