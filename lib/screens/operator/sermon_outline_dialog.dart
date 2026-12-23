import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/bible.dart';
import '../../data/models.dart';
import '../../services/file_chooser.dart';
import '../../services/sermon_outline.dart';
import '../../widgets/cockpit_widgets.dart';
import 'feature_kit.dart';

/// One step of the sermon slides: a slide of the pastor's words, or a passage's verses.
class _Step {
  _Step.words(this.slide)
      : ref = null,
        verses = const [];
  _Step.verses(this.ref, this.verses) : slide = null;

  final SlideData? slide;
  final BibleRef? ref;
  final List<SlideData> verses;
}

/// Tools › Sermon notes: the pastor's notes (Word, PDF, text, a WhatsApp message) become the sermon's
/// slides — each point on its own slide, each scripture's verses right after the slide that names it.
/// Works with no internet and no church server.
class SermonOutlineDialog extends StatefulWidget {
  const SermonOutlineDialog({super.key});

  static const color = Color(0xFF0FA3B1);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const SermonOutlineDialog());

  @override
  State<SermonOutlineDialog> createState() => _SermonOutlineDialogState();
}

class _SermonOutlineDialogState extends State<SermonOutlineDialog> {
  static final GetStorage _box = GetStorage();
  final p = Presenter.to;
  final _notes = TextEditingController();
  final _title = TextEditingController();
  bool _titleTyped = false;
  int _perSlide = _box.read<int>('outline_lines') ?? 3;
  bool _withVerses = _box.read<bool>('outline_verses') ?? true;
  bool _dropping = false;
  bool _reading = false;
  String _note = '';
  SermonOutline _outline = SermonOutline('', const []);
  List<_Step> _steps = const [];

  /// A whole chapter longer than this many slides stays a reference, not slides.
  static const _maxVerseSlides = 14;

  @override
  void dispose() {
    _notes.dispose();
    _title.dispose();
    super.dispose();
  }

  bool _valid(BibleRef r) {
    final b = p.bible.value;
    if (b == null) return true;
    if (r.chapter > b.chapterCount(r.book)) return false;
    return r.from == null || r.from! <= b.verseCount(r.book, r.chapter);
  }

  void _read() {
    _outline = SermonOutline.parse(_notes.text, valid: _valid);
    if (!_titleTyped) _title.text = _outline.title;
    _steps = _build(_outline);
  }

  List<_Step> _build(SermonOutline o) {
    final out = <_Step>[];
    void verses(Iterable<BibleRef> refs) {
      for (final r in refs) {
        if (!_withVerses) continue;
        if (out.any((s) => s.ref?.label == r.label)) continue;
        final v = p.scriptureSlides(r);
        if (v.isEmpty || v.length > _maxVerseSlides) continue;
        out.add(_Step.verses(r, v));
      }
    }

    String refs(Iterable<BibleRef> r) => r.map((x) => x.label).toSet().join(' · ');

    for (final s in o.sections) {
      final group = s.heading.isNotEmpty ? s.heading : (out.isEmpty ? 'Introduction' : 'Notes');
      var first = true;
      final pending = <OutlineLine>[];

      void headingOnly() {
        out.add(_Step.words(SlideData(group: group, text: s.heading, footer: refs(s.headingRefs))));
        first = false;
        verses(s.headingRefs);
      }

      void flush() {
        if (pending.isEmpty) return;
        final lineRefs = [if (first) ...s.headingRefs, for (final l in pending) ...l.refs];
        out.add(_Step.words(SlideData(
          group: group,
          text: [if (s.heading.isNotEmpty) s.heading, for (final l in pending) l.text].join('\n'),
          footer: refs(lineRefs),
        )));
        first = false;
        pending.clear();
        verses(lineRefs);
      }

      for (final l in s.lines) {
        if (l.refOnly) {
          flush();
          if (first && s.heading.isNotEmpty) headingOnly();
          verses(l.refs);
          continue;
        }
        pending.add(l);
        final chars = pending.fold<int>(0, (n, x) => n + x.text.length);
        if (pending.length >= _perSlide || chars > 280) flush();
      }
      flush();
      if (first && s.heading.isNotEmpty) headingOnly();
    }
    return out;
  }

  List<SlideData> get _slides => [for (final s in _steps) ...(s.slide == null ? s.verses : [s.slide!])];

  Future<void> _open([String? path]) async {
    path ??= (await FileChooser.pickPaths(extensions: SermonOutline.extensions, prompt: 'Choose the sermon notes', multiple: false)).firstOrNull;
    if (path == null) return;
    setState(() {
      _reading = true;
      _note = '';
    });
    try {
      final text = await SermonOutline.readFile(path);
      _notes.text = text;
      _titleTyped = false;
      _read();
      if (_outline.isEmpty) _note = 'No words were found in that file.';
    } catch (e) {
      _note = '$e';
    }
    if (mounted) setState(() => _reading = false);
  }

  ScheduleItem? _item() {
    final slides = _slides;
    if (slides.isEmpty) {
      setState(() => _note = 'Paste the notes or open a file first.');
      return null;
    }
    final title = _title.text.trim().isEmpty ? 'Sermon' : _title.text.trim();
    final verses = _steps.where((s) => s.ref != null).length;
    return ScheduleItem(
      id: ScheduleItem.newId(),
      kind: ScheduleKind.presentation,
      title: title,
      subtitle: 'Sermon · ${slides.length} slides${verses > 0 ? ' · $verses scriptures' : ''}',
      slides: slides,
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const color = SermonOutlineDialog.color;
    final words = _steps.where((s) => s.slide != null).length;
    final scriptures = _steps.where((s) => s.ref != null).length;
    final found = _outline.refs.map((r) => r.label).toSet();
    final skipped = found.where((l) => !_steps.any((s) => s.ref?.label == l)).toList();

    final left = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        CButton(_reading ? 'Reading…' : 'Open notes…', icon: Icons.file_open_outlined, height: 34, color: color, filled: true, onPressed: _reading ? null : () => _open()),
        const SizedBox(width: 10),
        Expanded(child: Text('Word, PDF, Pages, RTF or text — or paste below', style: TextStyle(color: k.muted, fontSize: 12))),
      ]),
      const SizedBox(height: 8),
      Expanded(
        child: DropTarget(
          onDragEntered: (_) => setState(() => _dropping = true),
          onDragExited: (_) => setState(() => _dropping = false),
          onDragDone: (d) {
            setState(() => _dropping = false);
            if (d.files.isNotEmpty) _open(d.files.first.path);
          },
          child: Stack(children: [
            Positioned.fill(
              child: TextField(
                controller: _notes,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                style: TextStyle(color: k.text, fontSize: 13, height: 1.35),
                decoration: const InputDecoration(
                  alignLabelWithHint: true,
                  labelText: 'Sermon notes',
                  hintText: 'Title: Walking by faith\n\n1. Faith comes by hearing\n• Romans 10:17\n• We hear, then we believe\n\n2. Faith works\n• James 2:17\n…',
                ),
                onChanged: (_) => setState(() {
                  _note = '';
                  _read();
                }),
              ),
            ),
            if (_dropping)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(color: k.bg.withValues(alpha: 0.88), borderRadius: BorderRadius.circular(8), border: Border.all(color: color, width: 1.5)),
                  alignment: Alignment.center,
                  child: Text('Drop the notes file', style: TextStyle(color: k.text, fontSize: 15)),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _title,
        style: TextStyle(color: k.text, fontSize: 13),
        decoration: const InputDecoration(isDense: true, labelText: 'Sermon title (the name in the schedule)'),
        onChanged: (_) => _titleTyped = true,
      ),
      const SizedBox(height: 6),
      Row(children: [
        Text('Lines per slide', style: TextStyle(color: k.text, fontSize: 13)),
        Expanded(
          child: Slider(
            value: _perSlide.toDouble(),
            min: 1,
            max: 6,
            divisions: 5,
            activeColor: color,
            label: '$_perSlide',
            onChanged: (v) => setState(() {
              _perSlide = v.round();
              _box.write('outline_lines', _perSlide);
              _read();
            }),
          ),
        ),
        SizedBox(width: 20, child: Text('$_perSlide', style: TextStyle(color: k.muted))),
      ]),
      Row(children: [
        Switch(
          value: _withVerses,
          activeThumbColor: color,
          onChanged: (v) => setState(() {
            _withVerses = v;
            _box.write('outline_verses', v);
            _read();
          }),
        ),
        Expanded(child: Text('Each scripture\'s verses (${p.versionLabel}) right after the slide that names it', style: TextStyle(color: k.text, fontSize: 13))),
      ]),
    ]);

    final preview = _steps.isEmpty
        ? Center(
            child: Text('The slides appear here as you paste.\nPoints: numbered lines, headings, lines in CAPITALS or ending with ":".',
                textAlign: TextAlign.center, style: TextStyle(color: k.muted, fontSize: 13, height: 1.5)),
          )
        : ListView.builder(
            itemCount: _steps.length,
            itemBuilder: (_, i) {
              final s = _steps[i];
              if (s.slide == null) {
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                  decoration: BoxDecoration(color: k.amber.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(8), border: Border.all(color: k.amber.withValues(alpha: 0.35))),
                  child: Row(children: [
                    Icon(CupertinoIcons.book_fill, size: 16, color: k.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${s.ref!.label}  ·  ${s.verses.length} slide${s.verses.length == 1 ? '' : 's'} of verses',
                          style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    Tooltip(
                      message: 'Show in the slide grid',
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.visibility_outlined, size: 18, color: k.muted),
                        onPressed: () => p.showPassage(s.ref!),
                      ),
                    ),
                  ]),
                );
              }
              final lines = s.slide!.text.split('\n');
              final hasHeading = s.slide!.group == lines.first;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.edge)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(hasHeading ? lines.first : s.slide!.group,
                      style: TextStyle(color: hasHeading ? color : k.muted, fontSize: hasHeading ? 14 : 11.5, fontWeight: FontWeight.w700)),
                  for (final l in hasHeading ? lines.skip(1) : lines)
                    Padding(padding: const EdgeInsets.only(top: 3), child: Text(l, style: TextStyle(color: k.text, fontSize: 13))),
                  if (s.slide!.footer.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 5), child: Text(s.slide!.footer, style: TextStyle(color: k.amber, fontSize: 11.5))),
                ]),
              );
            },
          );

    return FeatureDialog(
      icon: CupertinoIcons.doc_richtext,
      title: 'Sermon notes',
      subtitle: 'The pastor\'s notes become slides, with every scripture in place',
      color: color,
      width: 1080,
      child: SizedBox(
        height: 560,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(width: 430, child: left),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    CLabel(_steps.isEmpty ? 'Slides' : '$words slide${words == 1 ? '' : 's'} of notes · $scriptures scripture${scriptures == 1 ? '' : 's'} · ${_slides.length} in all',
                        size: 11),
                  ]),
                  const SizedBox(height: 8),
                  Expanded(child: preview),
                ]),
              ),
            ]),
          ),
          if (skipped.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  _withVerses
                      ? 'Named but not put in as verses (a long chapter, or not in ${p.versionLabel}): ${skipped.join(', ')}. They stay on the slides as references.'
                      : 'Scriptures found: ${found.join(', ')}.',
                  style: TextStyle(color: k.muted, fontSize: 12)),
            ),
          if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_note, style: TextStyle(color: k.amber, fontSize: 12.5))),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            CButton('Add to the schedule', icon: Icons.playlist_add_rounded, height: 34, color: k.green, onPressed: () {
              final item = _item();
              if (item == null) return;
              p.addToSchedule(item);
              p.say('Added "${item.title}" to the schedule');
              Navigator.of(context).maybePop();
            }),
            const SizedBox(width: 8),
            CButton('Show in the slide grid', icon: Icons.grid_view_rounded, height: 34, color: color, filled: true, onPressed: () {
              final item = _item();
              if (item == null) return;
              p.addToSchedule(item);
              final i = p.schedule.lastIndexWhere((x) => x.title == item.title);
              if (i >= 0) p.selectScheduleItem(i);
              Navigator.of(context).maybePop();
            }),
          ]),
        ]),
      ),
    );
  }
}
