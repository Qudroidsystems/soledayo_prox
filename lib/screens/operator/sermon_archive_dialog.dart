import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/bible.dart';
import '../../services/file_chooser.dart';
import '../../services/sermon_archive.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'church_kit.dart';

/// The sermon archive: every sermon with its date, preacher, series, the verses shown, songs, notes,
/// transcript and recording, searchable.
class SermonArchiveDialog extends StatefulWidget {
  const SermonArchiveDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const SermonArchiveDialog());

  @override
  State<SermonArchiveDialog> createState() => _SermonArchiveDialogState();
}

class _SermonArchiveDialogState extends State<SermonArchiveDialog> {
  final arc = SermonArchive.to;
  String _q = '';
  String _preacher = '';
  String _series = '';
  String? _sel;

  final _title = TextEditingController();
  final _preacherC = TextEditingController();
  final _seriesC = TextEditingController();
  final _notes = TextEditingController();
  final _verse = TextEditingController();

  @override
  void initState() {
    super.initState();
    final first = arc.sermons.isEmpty ? null : arc.sermons.first;
    if (first != null) _pick(first);
  }

  @override
  void dispose() {
    for (final c in [_title, _preacherC, _seriesC, _notes, _verse]) {
      c.dispose();
    }
    super.dispose();
  }

  Sermon? get _cur => arc.sermons.firstWhereOrNull((s) => s.id == _sel);

  void _pick(Sermon s) {
    _sel = s.id;
    _title.text = s.title;
    _preacherC.text = s.preacher;
    _seriesC.text = s.series;
    _notes.text = s.notes;
  }

  void _edit(void Function(Sermon) f) {
    final s = _cur;
    if (s == null || !arc.mayEdit) return;
    f(s);
    arc.update(s);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return ChurchDialog(
      icon: CupertinoIcons.archivebox_fill,
      color: ChurchColors.sermons,
      title: 'Sermon archive',
      subtitle: 'Past sermons with the verses shown, songs, notes, transcripts and recordings',
      width: 1000,
      scroll: false,
      actions: [
        Obx(() => Row(mainAxisSize: MainAxisSize.min, children: [
              Switch(value: arc.autoCapture.value, activeThumbColor: ChurchColors.sermons, onChanged: arc.setAuto),
              Text('Fill in today\'s sermon by itself', style: TextStyle(color: k.text, fontSize: 13)),
            ])),
        CButton('Export all (CSV)', icon: CupertinoIcons.square_arrow_up, onPressed: () => FileChooser.save(
              name: 'solexpro-sermons.csv',
              bytes: Uint8List.fromList(utf8.encode(arc.toCsv())),
              prompt: 'Save the sermon archive',
              mime: 'text/csv',
            )),
        CButton('New sermon', icon: CupertinoIcons.add, filled: true, color: ChurchColors.sermons, onPressed: () => setState(() => _pick(arc.add()))),
      ],
      child: Obx(() {
        arc.sermons.length;
        final list = arc.search(_q, preacher: _preacher, series: _series);
        final s = _cur;
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 340,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                decoration: const InputDecoration(isDense: true, prefixIcon: Icon(CupertinoIcons.search, size: 17), hintText: 'Search: grace, John 3, faith series…'),
                onChanged: (v) => setState(() => _q = v),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _preacher,
                    items: [const DropdownMenuItem(value: '', child: Text('All preachers')), for (final p in arc.preachers) DropdownMenuItem(value: p, child: Text(p))],
                    onChanged: (v) => setState(() => _preacher = v ?? ''),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _series,
                    items: [const DropdownMenuItem(value: '', child: Text('All series')), for (final p in arc.seriesNames) DropdownMenuItem(value: p, child: Text(p))],
                    onChanged: (v) => setState(() => _series = v ?? ''),
                  ),
                ),
              ]),
              const SizedBox(height: 6),
              Expanded(
                child: list.isEmpty
                    ? Center(
                        child: Text(arc.sermons.isEmpty ? 'Sermons appear here by themselves as scriptures go live.' : 'Nothing matches.',
                            textAlign: TextAlign.center, style: TextStyle(color: k.muted)))
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final x = list[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: ChurchCard(
                              color: ChurchColors.sermons,
                              selected: x.id == _sel,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              onTap: () => setState(() => _pick(x)),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text(x.heading, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontWeight: FontWeight.w700))),
                                  if (x.recording.isNotEmpty) const Icon(CupertinoIcons.video_camera_solid, size: 14, color: ChurchColors.sermons),
                                  if (x.transcript.isNotEmpty) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(CupertinoIcons.text_quote, size: 14, color: ChurchColors.sermons)),
                                ]),
                                Text(
                                  [_date(x.date), if (x.preacher.isNotEmpty) x.preacher, if (x.series.isNotEmpty) x.series].join(' · '),
                                  style: TextStyle(color: k.muted, fontSize: 12),
                                ),
                                if (x.verses.isNotEmpty)
                                  Text(x.verses.take(4).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ChurchColors.sermons, fontSize: 12)),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: s == null
                ? Center(child: Text('Choose a sermon, or make a new one.', style: TextStyle(color: k.muted)))
                : SingleChildScrollView(child: _detail(k, s)),
          ),
        ]);
      }),
    );
  }

  Widget _detail(Cockpit k, Sermon s) {
    final edit = arc.mayEdit;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(_date(s.date, long: true), style: TextStyle(color: k.muted))),
        IconButton(
          tooltip: 'Copy as text',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: arc.asText(s)));
            Presenter.to.say('Sermon copied');
          },
          icon: Icon(CupertinoIcons.doc_on_doc, size: 17, color: k.muted),
        ),
        IconButton(
          tooltip: 'Save as a text file',
          onPressed: () => FileChooser.save(name: '${s.heading}.txt', bytes: Uint8List.fromList(utf8.encode(arc.asText(s))), prompt: 'Save the sermon', mime: 'text/plain'),
          icon: Icon(CupertinoIcons.square_arrow_down, size: 17, color: k.muted),
        ),
        if (edit)
          IconButton(
            tooltip: 'Delete',
            onPressed: () {
              arc.delete(s);
              setState(() => _sel = arc.sermons.isEmpty ? null : arc.sermons.first.id);
              if (_sel != null) _pick(arc.sermons.first);
            },
            icon: Icon(CupertinoIcons.trash, size: 17, color: k.red),
          ),
      ]),
      ChurchField(controller: _title, label: 'Title', hint: 'Walking in grace', onChanged: (v) => _edit((x) => x.title = v)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: ChurchField(controller: _preacherC, label: 'Preacher', hint: 'Pastor Soledayo', onChanged: (v) => _edit((x) => x.preacher = v))),
        const SizedBox(width: 10),
        Expanded(child: ChurchField(controller: _seriesC, label: 'Series', hint: 'The Book of Romans', onChanged: (v) => _edit((x) => x.series = v))),
      ]),
      ChurchHead('Scriptures shown (${s.verses.length})'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final v in s.verses)
          InputChip(
            label: Text(v, style: const TextStyle(fontSize: 12.5)),
            backgroundColor: ChurchColors.sermons.withValues(alpha: 0.12),
            side: BorderSide(color: ChurchColors.sermons.withValues(alpha: 0.5)),
            tooltip: 'Open in preview',
            onPressed: () => _open(v),
            onDeleted: edit ? () => _edit((x) => x.verses.remove(v)) : null,
          ),
        if (edit)
          SizedBox(
            width: 170,
            child: TextField(
              controller: _verse,
              decoration: const InputDecoration(isDense: true, hintText: '+ Romans 8:28'),
              onSubmitted: (v) {
                if (v.trim().isEmpty) return;
                _edit((x) => x.verses.add(v.trim()));
                _verse.clear();
              },
            ),
          ),
      ]),
      if (s.songs.isNotEmpty) ...[
        ChurchHead('Songs (${s.songs.length})'),
        Text(s.songs.join(' · '), style: TextStyle(color: k.text, fontSize: 13)),
      ],
      const ChurchHead('Notes'),
      ChurchField(controller: _notes, label: 'Points, outline, altar call…', lines: 4, onChanged: (v) => _edit((x) => x.notes = v)),
      ChurchHead('Recording', trailing: s.recording.isEmpty ? null : null),
      if (s.recording.isEmpty)
        Text('None yet. Recordings made with Settings › Recording during the service are added by themselves.', style: TextStyle(color: k.muted, fontSize: 12.5))
      else
        Row(children: [
          const Icon(CupertinoIcons.video_camera_solid, color: ChurchColors.sermons, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(s.recording.split(Platform.pathSeparator).last, style: TextStyle(color: k.text))),
          CButton(Platform.isWindows ? 'Show in File Explorer' : 'Show in Finder', icon: CupertinoIcons.folder, height: 34, onPressed: () => _reveal(s.recording)),
        ]),
      ChurchHead('Transcript', trailing: edit
          ? TextButton.icon(
              onPressed: () {
                final n = arc.keepTranscript(s);
                Presenter.to.say(n == 0 ? 'No live transcript to keep (turn on Live detection during the sermon)' : 'Kept $n lines of the transcript');
                setState(() {});
              },
              icon: const Icon(CupertinoIcons.text_quote, size: 15, color: ChurchColors.sermons),
              label: const Text('Keep the live transcript', style: TextStyle(color: ChurchColors.sermons)),
            )
          : null),
      if (s.transcript.isEmpty)
        Text('No transcript.', style: TextStyle(color: k.muted, fontSize: 12.5))
      else
        Container(
          constraints: const BoxConstraints(maxHeight: 220),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.edge)),
          child: SingleChildScrollView(child: SelectableText(s.transcript, style: TextStyle(color: k.text, fontSize: 12.5, height: 1.4))),
        ),
    ]);
  }

  void _open(String ref) {
    final r = BibleRef.parse(ref);
    if (r == null) return;
    Presenter.to.showPassage(r);
    Presenter.to.say('$ref is in preview');
  }

  static Future<void> _reveal(String path) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', ['-R', path]);
      } else if (Platform.isWindows) {
        await Process.run('explorer', ['/select,', path]);
      }
    } catch (_) {}
  }

  static String _date(DateTime d, {bool long = false}) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const w = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    return long ? '${w[d.weekday - 1]} ${d.day} ${m[d.month - 1]} ${d.year}' : '${d.day} ${m[d.month - 1]} ${d.year}';
  }
}
