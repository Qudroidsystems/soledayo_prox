import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/bible.dart';
import '../../data/models.dart';
import '../../services/file_chooser.dart';
import '../../services/media_store.dart';
import '../../services/planning_center.dart';
import '../../services/presentation_import.dart';
import '../../widgets/cockpit_widgets.dart';
import 'feature_kit.dart';

/// What happens to one Planning Center item when imported.
enum PcoFate { songInLibrary, songNew, scripture, skipped }

/// Imports: a Planning Center service plan into the schedule (songs, scriptures, keys and chords), and
/// PowerPoint, Keynote and PDF slides.
class ImportsDialog extends StatefulWidget {
  const ImportsDialog({super.key});

  static const color = Color(0xFF3B82F6);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const ImportsDialog());

  /// The library song for a Planning Center song: same CCLI number, or same title.
  static Song? match(Song s) {
    String norm(String t) => t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    final songs = Presenter.to.songs;
    if (s.ccli.isNotEmpty) {
      final byCcli = songs.firstWhereOrNull((x) => x.ccli == s.ccli);
      if (byCcli != null) return byCcli;
    }
    final t = norm(s.title);
    return songs.firstWhereOrNull((x) => norm(x.title) == t);
  }

  /// The Bible passage an item names ("Romans 8:28-39", or in its description).
  static BibleRef? reference(PcoItem it) {
    for (final t in [it.title, it.description.split('\n').first]) {
      final cleaned = t.replaceAll(RegExp(r'^(scripture|reading|bible reading|text)\s*[:\-–]\s*', caseSensitive: false), '').trim();
      final r = BibleRef.parse(cleaned);
      if (r != null) return r;
    }
    return null;
  }

  static PcoFate fate(PcoItem it) {
    if (it.kind == 'song' && it.song != null) return match(it.song!) != null ? PcoFate.songInLibrary : PcoFate.songNew;
    if (it.kind != 'header' && reference(it) != null) return PcoFate.scripture;
    return PcoFate.skipped;
  }

  @override
  State<ImportsDialog> createState() => _ImportsDialogState();
}

extension<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) f) {
    for (final x in this) {
      if (f(x)) return x;
    }
    return null;
  }
}

class _ImportsDialogState extends State<ImportsDialog> {
  String _tab = 'pco';
  final _id = TextEditingController(text: PlanningCenter.appId);
  final _secret = TextEditingController(text: PlanningCenter.secret);
  bool _busy = false;
  String _error = '';
  List<PcoServiceType> _types = [];
  PcoServiceType? _type;
  List<PcoPlan> _plans = [];
  PcoPlan? _plan;
  List<PcoItem>? _items;
  bool _replace = true;
  bool _addSongs = true;
  String _done = '';

  @override
  void initState() {
    super.initState();
    if (PlanningCenter.connected) _loadTypes();
  }

  @override
  void dispose() {
    _id.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await f();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _loadTypes() => _run(() async {
        _types = await PlanningCenter.serviceTypes();
        if (_types.isNotEmpty) {
          _type = _types.first;
          _plans = await PlanningCenter.plans(_type!.id);
        }
      });

  Future<void> _pickType(PcoServiceType t) => _run(() async {
        _type = t;
        _plan = null;
        _items = null;
        _plans = await PlanningCenter.plans(t.id);
      });

  Future<void> _pickPlan(PcoPlan pl) => _run(() async {
        _plan = pl;
        _done = '';
        _items = await PlanningCenter.items(_type!.id, pl.id);
      });

  Future<void> _import() => _run(() async {
        final p = Presenter.to;
        final items = _items ?? const <PcoItem>[];
        if (_replace) {
          p.newSchedule();
          p.renameService(_plan!.title.isNotEmpty ? '${_plan!.title} · ${_plan!.dates}' : _plan!.dates);
        }
        var songs = 0, newSongs = 0, verses = 0, skipped = 0;
        for (final it in items) {
          switch (ImportsDialog.fate(it)) {
            case PcoFate.songInLibrary:
              var lib = ImportsDialog.match(it.song!)!;
              // Fill in what the library song lacks (key, tempo, CCLI number, chords) from Planning Center.
              final fill = <String, dynamic>{
                for (final e in it.song!.meta.entries)
                  if (lib.meta[e.key] == null || '${lib.meta[e.key]}'.isEmpty) e.key: e.value,
              };
              if (fill.isNotEmpty) lib = await p.saveSong(lib.withMeta(fill)) ?? lib;
              p.addToSchedule(ScheduleItem.song(lib));
              songs++;
            case PcoFate.songNew:
              if (!_addSongs || it.song!.sections.isEmpty) {
                skipped++;
                continue;
              }
              final saved = await p.saveSong(it.song!);
              if (saved != null) {
                p.addToSchedule(ScheduleItem.song(saved));
                songs++;
                newSongs++;
              }
            case PcoFate.scripture:
              final ref = ImportsDialog.reference(it)!;
              final slides = p.scriptureSlides(ref);
              if (slides.isEmpty) {
                skipped++;
                continue;
              }
              p.addToSchedule(ScheduleItem.scripture(ref.label, slides, version: p.versionLabel));
              verses++;
            case PcoFate.skipped:
              if (it.kind != 'header') skipped++;
          }
        }
        _done = '$songs song${songs == 1 ? '' : 's'}${newSongs > 0 ? ' ($newSongs new in the library)' : ''}, '
            '$verses scripture${verses == 1 ? '' : 's'} added${skipped > 0 ? '; $skipped other item${skipped == 1 ? '' : 's'} left out' : ''}.';
      });

  Future<void> _slides() async {
    List<String> paths;
    try {
      paths = await FileChooser.pickPaths(
        extensions: [...PresentationImporter.extensions, ...MediaStore.imageExtensions],
        prompt: 'Choose a PowerPoint, Keynote or PDF file (or several pictures to make slides)',
      );
    } catch (e) {
      setState(() => _error = '$e');
      return;
    }
    if (paths.isEmpty) return;
    String progress = 'Starting…';
    await _run(() async {
      final p = Presenter.to;
      final pictures = paths.every((x) => MediaStore.typeOf(x) == 'image');
      final first = paths.first.split(Platform.pathSeparator).last;
      final r = pictures
          ? await p.importPicturesAsSlides(paths, paths.length == 1 ? first : 'Pictures (${paths.length})')
          : await p.importPresentation(paths.first, progress: (m) {
              progress = m;
              if (mounted) setState(() => _done = progress);
            });
      if (r == null) throw Exception('Could not import $first');
      p.addToSchedule(ScheduleItem.presentation(name: r.title, pages: r.pages));
      _done = 'Imported “${r.title}”: ${r.pages.length} slides, added to the schedule.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const color = ImportsDialog.color;
    return FeatureDialog(
      icon: CupertinoIcons.tray_arrow_down_fill,
      title: 'Imports',
      subtitle: 'Planning Center service plans, PowerPoint, Keynote and PDF slides',
      color: color,
      width: 720,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          SoftChip(icon: CupertinoIcons.calendar, label: 'Planning Center', selected: _tab == 'pco', color: color, height: 32, onTap: () => setState(() => _tab = 'pco')),
          const SizedBox(width: 6),
          SoftChip(icon: CupertinoIcons.rectangle_stack, label: 'PowerPoint · Keynote · PDF', selected: _tab == 'slides', color: color, height: 32, onTap: () => setState(() => _tab = 'slides')),
          const Spacer(),
          if (_busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 10),
        SizedBox(height: 440, child: _tab == 'pco' ? _pco(k) : _slidesTab(k)),
        if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error, style: TextStyle(color: k.red, fontSize: 12.5))),
        if (_done.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Icon(CupertinoIcons.checkmark_circle_fill, size: 16, color: k.green),
              const SizedBox(width: 6),
              Expanded(child: Text(_done, style: TextStyle(color: k.green, fontSize: 12.5, fontWeight: FontWeight.w600))),
            ]),
          ),
      ]),
    );
  }

  Widget _slidesTab(Cockpit k) => ListView(children: [
        Text('Each page becomes a slide that looks exactly like the original: fonts, colours and pictures. '
            'PDF works everywhere. PowerPoint and Keynote files are first saved as PDF by Keynote or PowerPoint on a Mac, PowerPoint on Windows, '
            'or the free LibreOffice.',
            style: TextStyle(color: k.muted, fontSize: 12.5)),
        const SizedBox(height: 12),
        Row(children: [
          for (final (ext, c) in const [('PPTX', Color(0xFFD24726)), ('KEY', Color(0xFF1D8CF8)), ('PDF', Color(0xFFE53935)), ('ODP', Color(0xFF18A303)), ('PNG / JPG', Color(0xFF8A5CF6))])
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8), border: Border.all(color: c.withValues(alpha: 0.6))),
              child: Text(ext, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
        ]),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: CButton('Choose a file…', icon: CupertinoIcons.folder_open, color: ImportsDialog.color, filled: true, height: 40, onPressed: _busy ? null : _slides),
        ),
        const SizedBox(height: 10),
        Text('The slides are added to the schedule and kept under Library › Slides.', style: TextStyle(color: k.muted, fontSize: 12)),
      ]);

  Widget _pco(Cockpit k) {
    if (!PlanningCenter.connected) {
      return ListView(children: [
        Text('Bring a service plan from Planning Center Services: its songs (with key, tempo, chords and CCLI number) and scripture readings go straight into the schedule.',
            style: TextStyle(color: k.text, fontSize: 13)),
        const SizedBox(height: 8),
        Text('In Planning Center, open api.planningcenteronline.com › Personal Access Tokens › New, and copy the Application ID and the Secret here. '
            'They stay on this computer.',
            style: TextStyle(color: k.muted, fontSize: 12.5)),
        const SizedBox(height: 10),
        TextField(controller: _id, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Application ID', isDense: true)),
        const SizedBox(height: 8),
        TextField(controller: _secret, obscureText: true, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Secret', isDense: true)),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: CButton('Connect', icon: CupertinoIcons.link, color: ImportsDialog.color, filled: true, height: 38, onPressed: _busy
              ? null
              : () async {
                  await PlanningCenter.saveToken(_id.text, _secret.text);
                  await _loadTypes();
                  if (_error.isNotEmpty) await PlanningCenter.forget();
                  if (mounted) setState(() {});
                }),
        ),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 250,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_types.length > 1)
            DropdownButton<PcoServiceType>(
              value: _type,
              isExpanded: true,
              dropdownColor: k.panel,
              items: [for (final t in _types) DropdownMenuItem(value: t, child: Text(t.name, style: TextStyle(color: k.text, fontSize: 13)))],
              onChanged: _busy ? null : (t) => t == null ? null : _pickType(t),
            )
          else if (_type != null)
            Text(_type!.name, style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(children: [
              for (final pl in _plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: _plan?.id == pl.id ? ImportsDialog.color.withValues(alpha: 0.18) : k.chip,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _busy ? null : () => _pickPlan(pl),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(pl.dates, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13)),
                          if (pl.title.isNotEmpty || pl.series.isNotEmpty)
                            Text([pl.title, pl.series].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(color: k.muted, fontSize: 12)),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          TextButton(
            onPressed: () async {
              await PlanningCenter.forget();
              setState(() {
                _types = [];
                _plans = [];
                _items = null;
              });
            },
            child: Text('Disconnect Planning Center', style: TextStyle(color: k.muted, fontSize: 12)),
          ),
        ]),
      ),
      const SizedBox(width: 12),
      Expanded(child: _planItems(k)),
    ]);
  }

  Widget _planItems(Cockpit k) {
    final items = _items;
    if (items == null) return Center(child: Text('Choose a plan', style: TextStyle(color: k.muted)));
    final (icon, colour, note) = (
      {
        PcoFate.songInLibrary: CupertinoIcons.music_note_2,
        PcoFate.songNew: CupertinoIcons.plus_circle_fill,
        PcoFate.scripture: CupertinoIcons.book_fill,
        PcoFate.skipped: CupertinoIcons.minus_circle,
      },
      {PcoFate.songInLibrary: k.green, PcoFate.songNew: k.accent, PcoFate.scripture: k.brand, PcoFate.skipped: k.muted},
      {PcoFate.songInLibrary: 'In your library', PcoFate.songNew: 'New song', PcoFate.scripture: 'Scripture', PcoFate.skipped: 'Not imported'},
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(children: [
          for (var i = 0; i < items.length; i++)
            if (items[i].kind == 'header')
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 2),
                child: Text(items[i].title.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
              )
            else
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 250 + 30 * i),
                builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(12 * (1 - v), 0), child: child)),
                child: () {
                  final f = ImportsDialog.fate(items[i]);
                  final s = items[i].song;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Icon(icon[f], size: 16, color: colour[f]),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(items[i].title,
                            style: TextStyle(color: f == PcoFate.skipped ? k.muted : k.text, fontSize: 13, fontWeight: f == PcoFate.skipped ? FontWeight.w400 : FontWeight.w600)),
                      ),
                      if (s != null && s.key.isNotEmpty) Text('Key ${s.key}  ', style: TextStyle(color: k.accent, fontSize: 11.5, fontWeight: FontWeight.w700)),
                      Text(note[f]!, style: TextStyle(color: colour[f], fontSize: 11.5)),
                    ]),
                  );
                }(),
              ),
        ]),
      ),
      FSwitch('Replace the schedule', 'Start a new schedule named after the plan; off adds to the end', _replace, (v) => setState(() => _replace = v), color: ImportsDialog.color),
      FSwitch('Add new songs to the library', 'With their lyrics, key, tempo and chords from Planning Center', _addSongs, (v) => setState(() => _addSongs = v),
          color: ImportsDialog.color),
      const SizedBox(height: 6),
      CButton('Import this plan', icon: CupertinoIcons.tray_arrow_down_fill, color: ImportsDialog.color, filled: true, height: 40, onPressed: _busy ? null : _import),
    ]);
  }
}
