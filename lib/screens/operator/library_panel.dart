import 'dart:io';

import 'package:flutter/material.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:get/get.dart';

import '../../controllers/bible_style.dart';
import '../../controllers/presenter.dart';
import '../../data/song_import.dart';
import '../../data/song_migration.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/models.dart';
import '../../services/easyworship_reader.dart';
import '../../services/file_chooser.dart';
import '../../services/media_store.dart';
import '../../services/presentation_import.dart';
import '../../services/slide_deck.dart';
import '../../services/verse_listener.dart';
import '../../services/song_follower.dart';
import '../../services/connect_hub.dart';
import 'ai_dialog.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'bible_panel.dart';
import 'bible_popovers.dart';
import 'video_trim_dialog.dart';
import 'slide_editor.dart';
import 'song_editor.dart';

/// Left column: the song library and the Bible (media and slides come in phase 2).
class LibraryPanel extends StatefulWidget {
  const LibraryPanel({super.key, this.only});

  /// Shows one part only, without the tab row ('Songs', 'Bible', 'Media' or 'Slides'): for the dock.
  final String? only;

  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  late String _tab = widget.only ?? 'Songs';
  final _songQuery = TextEditingController();


  Presenter get p => Presenter.to;

  @override
  void dispose() {
    _songQuery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const tabs = {'Songs': Icons.music_note_outlined, 'Bible': Icons.menu_book_outlined, 'Media': Icons.perm_media_outlined, 'Slides': Icons.slideshow_outlined};
    return CPanel(
      title: widget.only ?? 'Library',
      trailing: switch (_tab) {
        'Songs' => null,
        'Media' => CButton('Add', icon: Icons.add_photo_alternate_outlined, height: 30, tooltip: 'Add pictures and videos', onPressed: _addMedia),
        'Slides' => Row(mainAxisSize: MainAxisSize.min, children: [
            CButton('New', icon: Icons.add_rounded, height: 30, tooltip: 'Design slides here: words, boxes, pictures, timing', onPressed: () => SlideEditor.open(context)),
            const SizedBox(width: 6),
            CButton('Import', icon: Icons.upload_file_rounded, height: 30, tooltip: 'PowerPoint, Keynote or PDF', onPressed: _importPresentation),
          ]),
        _ => null,
      },
      child: Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (widget.only == null) Row(children: [
            for (final t in tabs.entries) ...[
              Expanded(
                child: CButton(
                  t.key,
                  icon: null,
                  height: 34,
                  color: _tab == t.key ? (k.apple ? k.cyan : k.amber) : null,
                  onPressed: () => setState(() => _tab = t.key),
                ),
              ),
              if (t.key != 'Slides') const SizedBox(width: 6),
            ],
          ]),
          if (widget.only == null) const SizedBox(height: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: switch (_tab) {
                'Songs' => _songs(k),
                'Bible' => widget.only == 'Bible' ? const BiblePanel() : _bible(k),
                'Media' => _media(k),
                _ => _slides(k),
              },
            ),
          ),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------------ songs

  bool _selecting = false;
  final Set<int> _picked = {};
  bool _dropping = false;

  Widget _songs(Cockpit k) {
    final st = BibleStyle.to;
    Widget seg(String v, String label) => Obx(() {
          final on = st.songLines.value == v;
          return InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => st.setSongLines(v),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: on ? k.brand : Colors.transparent, borderRadius: BorderRadius.circular(4)),
              child: Text(label, style: TextStyle(color: on ? k.onBrand : k.muted, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          );
        });
    final list = Obx(() {
      p.version.value; // rebuild when the library changes
      final found = p.searchSongs(_songQuery.text);
      final showingSong = p.showing.value?.songId;
      final liveSong = p.liveItem.value?.songId;
      if (found.isEmpty) {
        return Center(
          child: Text(p.songs.isEmpty ? 'No songs yet. Add one with “New”, import, or drop song files here.' : 'No song matches.',
              textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
        );
      }
      return ListView.separated(
        itemCount: found.length,
        separatorBuilder: (_, _) => const SizedBox(height: 4),
        itemBuilder: (_, i) {
          final s = found[i];
          final selected = s.id == showingSong;
          final picked = _picked.contains(s.id);
          return _Row(
            selected: selected || picked,
            onTap: _selecting
                ? () => setState(() => picked ? _picked.remove(s.id) : _picked.add(s.id!))
                : () => p.showSong(s),
            onDoubleTap: () => p.addToSchedule(ScheduleItem.song(s)),
            leading: _selecting
                ? Icon(picked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 18, color: picked ? k.brand : k.muted)
                : Icon(Icons.music_note_rounded, size: 18, color: selected ? k.brand : k.muted),
            title: s.title,
            subtitle: s.credit,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (s.id != null && s.id == liveSong) Padding(padding: const EdgeInsets.only(right: 4), child: CTag('LIVE', color: k.text)),
              if (!_selecting) ...[
                IconButton(
                  tooltip: 'Add to schedule',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.playlist_add_rounded, color: k.text, size: 20),
                  onPressed: () {
                    p.addToSchedule(ScheduleItem.song(s));
                    _toast('Added “${s.title}” to the schedule');
                  },
                ),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  color: k.panel,
                  icon: Icon(Icons.more_horiz_rounded, color: k.muted, size: 20),
                  onSelected: (v) async {
                    if (v == 'edit') SongEditor.open(context, song: s);
                    if (v == 'delete' && await _confirm('Delete “${s.title}” from the library?')) p.deleteSong(s);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'edit', child: Text('Edit song', style: TextStyle(color: k.text))),
                    PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: k.text))),
                  ],
                ),
              ],
            ]),
          );
        },
      );
    });
    return Column(key: const ValueKey('songs'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Obx(() => Text('${p.songs.length} songs', style: TextStyle(color: k.muted, fontSize: 12))),
        const Spacer(),
        _MiniButton(label: 'Online', icon: Icons.public_rounded, tooltip: 'Find lyrics online (CCLI SongSelect)', onTap: () => _online(context)),
        const SizedBox(width: 4),
        _MiniButton(label: 'New', icon: Icons.add_rounded, tooltip: 'Write a new song', onTap: () => SongEditor.open(context)),
        const SizedBox(width: 4),
        _MiniButton(
          label: _selecting ? 'Done' : 'Select',
          icon: _selecting ? Icons.check_rounded : Icons.checklist_rounded,
          on: _selecting,
          tooltip: 'Choose several songs',
          onTap: () => setState(() {
            _selecting = !_selecting;
            _picked.clear();
          }),
        ),
      ]),
      const SizedBox(height: 6),
      TextField(
        controller: _songQuery,
        style: TextStyle(color: k.text),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          hintText: 'Search titles, authors, lyrics',
          suffixIcon: _songQuery.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(_songQuery.clear)),
        ),
      ),
      const SizedBox(height: 6),
      // How songs go on the screens: lines per slide, language, text animation.
      Row(children: [
        Text('Lines', style: TextStyle(color: k.muted, fontSize: 11)),
        const SizedBox(width: 4),
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [seg('auto', 'Auto'), seg('1', '1'), seg('2', '2'), seg('4', '4'), seg('6', '6')]),
        ),
        const Spacer(),
        Obx(() => PopupMenuButton<String>(
              tooltip: 'Language on the screens',
              color: k.panel,
              onSelected: st.setSongLanguage,
              itemBuilder: (_) => [
                for (final e in const {'primary': 'Primary', 'translation': 'Translation', 'both': 'Primary + translation'}.entries)
                  CheckedPopupMenuItem(value: e.key, checked: st.songLanguage.value == e.key, child: Text(e.value)),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.translate_rounded, size: 15, color: st.songLanguage.value == 'primary' ? k.muted : k.text),
                  const SizedBox(width: 3),
                  Text(switch (st.songLanguage.value) { 'translation' => 'Translation', 'both' => 'Both', _ => 'Primary' },
                      style: TextStyle(color: k.text, fontSize: 11)),
                ]),
              ),
            )),
        Builder(
          builder: (c) => Obx(() => _MiniButton(
                label: 'fx',
                icon: Icons.animation_rounded,
                on: st.songAnimation.value.on,
                tooltip: 'How lyrics appear: word by word and more',
                onTap: () => showTextAnimation(c, songs: true),
              )),
        ),
      ]),
      const SizedBox(height: 6),
      Expanded(
        child: DropTarget(
          onDragEntered: (_) => setState(() => _dropping = true),
          onDragExited: (_) => setState(() => _dropping = false),
          onDragDone: (d) async {
            setState(() => _dropping = false);
            await _importPaths([for (final f in d.files) f.path]);
          },
          child: Stack(children: [
            Positioned.fill(child: list),
            if (_dropping)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(color: k.bg.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(8), border: Border.all(color: k.text, width: 1.5)),
                  alignment: Alignment.center,
                  child: Text('Drop OpenLyrics (.xml), ChordPro (.pro) or text files', textAlign: TextAlign.center, style: TextStyle(color: k.text)),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      if (_selecting)
        Row(children: [
          Expanded(child: Text('${_picked.length} chosen', style: TextStyle(color: k.muted, fontSize: 12))),
          _MiniButton(
            label: 'Add to schedule',
            icon: Icons.playlist_add_rounded,
            onTap: _picked.isEmpty
                ? null
                : () {
                    for (final s in p.songs.where((s) => _picked.contains(s.id))) {
                      p.addToSchedule(ScheduleItem.song(s));
                    }
                    _toast('${_picked.length} songs added to the schedule');
                  },
          ),
          const SizedBox(width: 4),
          _MiniButton(
            label: 'Delete',
            icon: Icons.delete_outline_rounded,
            onTap: _picked.isEmpty
                ? null
                : () async {
                    final n = _picked.length;
                    if (!await _confirm('Delete $n song${n == 1 ? '' : 's'} from the library?')) return;
                    await p.deleteSongs(p.songs.where((s) => _picked.contains(s.id)).toList());
                    setState(_picked.clear);
                  },
          ),
        ])
      else
        Row(children: [
          Expanded(child: Text('Click to view · double-click to add', style: AppFonts.label(k.muted, size: 10))),
          PopupMenuButton<String>(
            tooltip: 'Import songs',
            color: k.panel,
            onSelected: (v) => v == 'ew' ? _importEasyWorship() : _importSongs(),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'files', child: Text('Song files… (SongSelect, OpenLyrics, ChordPro, text)', style: TextStyle(color: k.text))),
              PopupMenuItem(value: 'ew', child: Text('EasyWorship library… (Songs.db + SongWords.db)', style: TextStyle(color: k.text))),
            ],
            child: const IgnorePointer(child: _MiniButton(label: 'Import', icon: Icons.download_rounded, onTap: _noop)),
          ),
        ]),
    ]);
  }

  Future<void> _importPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    final dbs = paths.where((x) => x.toLowerCase().endsWith('.db')).toList();
    if (dbs.isNotEmpty) return _importEasyWorship(dbs);
    final (added, skipped, failed) = await p.importSongs(paths);
    _toast([
      '$added song${added == 1 ? '' : 's'} added',
      if (skipped > 0) '$skipped already in the library',
      if (failed > 0) '$failed could not be read',
    ].join(' · '));
  }

  Future<void> _importEasyWorship([List<String>? chosen]) async {
    try {
      final paths = chosen ?? await FileChooser.pickPaths(extensions: const ['db'], prompt: 'Choose EasyWorship Songs.db and SongWords.db (from Databases › Data)');
      if (paths.isEmpty) return;
      final (songsDb, wordsDb) = EasyWorshipReader.pair(paths);
      if (songsDb == null || wordsDb == null) {
        _toast('Choose both Songs.db and SongWords.db from EasyWorship’s Databases › Data folder.');
        return;
      }
      _toast('Reading the EasyWorship library…');
      final found = await EasyWorshipReader.read(songsDb, wordsDb);
      final (added, skipped) = await p.addSongs(found);
      _toast(['$added song${added == 1 ? '' : 's'} added from EasyWorship', if (skipped > 0) '$skipped already in the library'].join(' · '));
    } catch (e) {
      _toast('Could not read the EasyWorship library: $e');
    }
  }

  /// Opens CCLI SongSelect's search in the browser with what was typed.
  Future<void> _online(BuildContext context) async {
    final q = _songQuery.text.trim();
    final url = 'https://songselect.ccli.com/search/results?search=${Uri.encodeQueryComponent(q)}';
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [url]);
      } else if (Platform.isWindows) {
        await Process.run('cmd', ['/c', 'start', '', url]);
      } else {
        await Process.run('xdg-open', [url]);
      }
      _toast(q.isEmpty ? 'Opened SongSelect. Download the lyrics (.txt), then drop the file here.' : 'Searching SongSelect for “$q”. Download the lyrics, then drop the file here.');
    } catch (e) {
      _toast('Could not open the browser: $e');
    }
  }

  Future<void> _importSongs() async {
    try {
      final paths = await FileChooser.pickPaths(
        extensions: {...SongImport.extensions, ...SongMigration.extensions}.toList(),
        prompt: 'Choose song files: ProPresenter (.pro, .pro6), FreeShow (.show), OpenSong, SongSelect (.txt, .usr), OpenLyrics (.xml), ChordPro',
      );
      if (paths.isEmpty) return;
      final (added, skipped, failed) = await p.importSongs(paths);
      final parts = [
        '$added song${added == 1 ? '' : 's'} added',
        if (skipped > 0) '$skipped already in the library',
        if (failed > 0) '$failed could not be read',
      ];
      _toast(parts.join(' · '));
    } catch (e) {
      _toast('$e');
    }
  }

  // ------------------------------------------------------------------ Bible

  Widget _bible(Cockpit k) => const Column(key: ValueKey('bible'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListenBar(),
        SizedBox(height: 10),
        Expanded(child: BiblePanel()),
      ]);

  // ------------------------------------------------------------------ media

  Future<void> _addMedia() async {
    try {
      final paths = await FileChooser.pickPaths(
        extensions: [...MediaStore.imageExtensions, ...MediaStore.videoExtensions],
        prompt: 'Choose pictures or videos for the media library',
      );
      if (paths.isEmpty) return;
      _toast('Copying ${paths.length} file${paths.length == 1 ? '' : 's'} into the library…');
      final n = await p.importMedia(paths);
      _toast('Added $n file${n == 1 ? '' : 's'} to the media library');
    } catch (e) {
      _toast('$e');
    }
  }

  Widget _media(Cockpit k) => Column(key: const ValueKey('media'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Obx(() {
            p.version.value;
            final list = p.media.toList();
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Add pictures (JPG, PNG) and videos (MP4, MOV) with “Add”. Use them as slides or as moving backgrounds.',
                      textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
                ),
              );
            }
            return GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 140, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 16 / 12),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final m = list[i];
                final background = p.bgMedia.value == m.file;
                final shown = p.showing.value?.slides ?? const <SlideData>[];
                return _Tile(
                  onTap: () => p.showMedia(m),
                  onDoubleTap: () => p.addToSchedule(ScheduleItem.media(name: m.title, file: m.file, type: m.type)),
                  selected: shown.isNotEmpty && shown.first.media == m.file,
                  label: m.title,
                  badge: background ? 'BG' : (m.isVideo ? _videoBadge(m.file) : null),
                  badgeColor: background ? k.green : k.amber,
                  picture: m.isVideo
                      ? Stack(fit: StackFit.expand, children: [
                          if (p.videoThumbs[m.file] != null)
                            Image.file(File(MediaStore.pathOf(p.videoThumbs[m.file]!)),
                                fit: BoxFit.cover, cacheWidth: 280, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF101418)))
                          else
                            const ColoredBox(color: Color(0xFF101418)),
                          const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white70, size: 30)),
                        ])
                      : Image.file(File(MediaStore.pathOf(m.file)), fit: BoxFit.cover, cacheWidth: 280, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black)),
                  menu: [
                    _MenuAction('Add to schedule', Icons.playlist_add_rounded, () => p.addToSchedule(ScheduleItem.media(name: m.title, file: m.file, type: m.type))),
                    if (m.isVideo)
                      _MenuAction('Trim start / end…', Icons.content_cut_rounded, () => VideoTrimDialog.open(context, m)),
                    _MenuAction(background ? 'Stop using as background' : 'Use as background now', Icons.wallpaper_rounded,
                        () => p.setBackgroundMedia(background ? null : m)),
                    _MenuAction('Delete', Icons.delete_outline_rounded, () async {
                      if (await _confirm('Delete “${m.title}” from the media library?')) p.deleteMedia(m);
                    }, danger: true),
                  ],
                );
              },
            );
          }),
        ),
        const SizedBox(height: 6),
        Text('Click to view · double-click to add · ⋯ to use as background', textAlign: TextAlign.center, style: AppFonts.label(k.muted, size: 10)),
      ]);

  /// "VIDEO 3:42" (trimmed videos show their trimmed length, marked ✂).
  String _videoBadge(String file) {
    final meta = p.metaFor(file);
    if (meta.lengthMs <= 0) return 'VIDEO';
    final t = formatCountdown(meta.lengthMs);
    return meta.trimmed ? '✂ $t' : t;
  }

  // ------------------------------------------------------------------ presentations

  Future<void> _importPresentation() async {
    List<String> paths;
    try {
      paths = await FileChooser.pickPaths(
        extensions: [...PresentationImporter.extensions, ...MediaStore.imageExtensions],
        prompt: 'Choose a PowerPoint, Keynote or PDF file (or several pictures to make slides)',
      );
    } catch (e) {
      _toast('$e');
      return;
    }
    if (paths.isEmpty || !mounted) return;

    final progress = ValueNotifier<String>('Starting…');
    final k = Cockpit.of(context);
    showSmoothDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: k.panel,
        content: Row(children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: k.cyan)),
          const SizedBox(width: 16),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: progress,
              builder: (_, v, __) => Text('Importing…\n$v', style: TextStyle(color: k.text)),
            ),
          ),
        ]),
      ),
    );

    final pictures = paths.every((x) => MediaStore.typeOf(x) == 'image');
    Presentation? result;
    if (pictures) {
      final first = paths.first.split(Platform.pathSeparator).last;
      result = await p.importPicturesAsSlides(paths, paths.length == 1 ? first : 'Pictures (${paths.length})');
    } else {
      result = await p.importPresentation(paths.first, progress: (m) => progress.value = m);
    }
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    Future<void>.delayed(const Duration(seconds: 1), progress.dispose);
    if (result != null) _toast('Imported “${result.title}” — ${result.pages.length} slides');
  }

  Widget _slides(Cockpit k) => Column(key: const ValueKey('slides'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Obx(() {
            p.version.value;
            final list = p.presentations.toList();
            if (list.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                      'Design slides with New, or import PowerPoint (.pptx), Keynote or PDF files — announcements, '
                      'sermon slides, notices. Each page becomes a slide that looks exactly like the original.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: k.muted)),
                ),
              );
            }
            return ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final pr = list[i];
                return SizedBox(
                  height: 70,
                  child: _Tile(
                    horizontal: true,
                    onTap: () => p.showPresentation(pr),
                    onDoubleTap: () => p.addToSchedule(ScheduleItem.presentation(name: pr.title, pages: pr.pages)),
                    selected: p.showing.value?.kind == ScheduleKind.presentation && p.showing.value?.title == pr.title,
                    label: pr.title,
                    sublabel: '${pr.pages.length} slides · ${pr.source}',
                    picture: Image.file(File(MediaStore.pathOf(pr.pages.first)),
                        fit: BoxFit.cover, cacheWidth: 240, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black)),
                    menu: [
                      _MenuAction('Add to schedule', Icons.playlist_add_rounded, () => p.addToSchedule(ScheduleItem.presentation(name: pr.title, pages: pr.pages))),
                      if (DeckStore.isDesigned(pr)) ...[
                        _MenuAction('Edit slides', Icons.design_services_outlined, () => SlideEditor.open(context, edit: pr)),
                        _MenuAction('Duplicate', Icons.copy_rounded, () async {
                          await DeckStore.duplicate(pr);
                          await p.refreshMedia();
                        }),
                      ],
                      _MenuAction('Rename', Icons.edit_outlined, () => _renamePresentation(pr)),
                      _MenuAction('Delete', Icons.delete_outline_rounded, () async {
                        if (await _confirm('Delete “${pr.title}”?')) p.deletePresentation(pr);
                      }, danger: true),
                    ],
                  ),
                );
              },
            );
          }),
        ),
        const SizedBox(height: 6),
        Text('Click to view · double-click to add to the schedule', textAlign: TextAlign.center, style: AppFonts.label(k.muted, size: 10)),
      ]);

  Future<void> _renamePresentation(Presentation pr) async {
    final k = Cockpit.of(context);
    final ctl = TextEditingController(text: pr.title);
    final name = await showSmoothDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('Rename', style: TextStyle(color: k.text)),
        content: TextField(controller: ctl, autofocus: true, style: TextStyle(color: k.text), onSubmitted: (v) => Navigator.pop(ctx, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('OK')),
        ],
      ),
    );
    ctl.dispose();
    if (name == null || name.trim().isEmpty) return;
    await PresentationImporter.rename(pr, name.trim());
    await p.refreshMedia();
  }

  // ------------------------------------------------------------------ helpers

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));

  Future<bool> _confirm(String q) async {
    final k = Cockpit.of(context);
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        content: Text(q, style: TextStyle(color: k.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Delete', style: TextStyle(color: k.red))),
        ],
      ),
    );
    return ok == true;
  }
}

/// A list row that lights up under the mouse.
class _Row extends StatefulWidget {
  const _Row({required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.onDoubleTap, this.selected = false});

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final bool selected;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final w = widget;
    final bg = w.selected ? k.brand.withValues(alpha: 0.14) : (_hover ? k.chip : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: w.onTap,
        onDoubleTap: w.onDoubleTap,
        child: Pressable(
          child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(k.apple ? 9 : 7),
            border: k.apple ? null : Border.all(color: w.selected ? k.brand : k.edge),
          ),
          child: Row(children: [
            if (w.leading != null) ...[w.leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(w.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 14, fontWeight: FontWeight.w500)),
                if (w.subtitle != null && w.subtitle!.isNotEmpty)
                  Text(w.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
              ]),
            ),
            if (w.trailing != null) w.trailing!,
          ]),
        ),
      ),
      ),
    );
  }
}

class _MenuAction {
  const _MenuAction(this.label, this.icon, this.run, {this.danger = false});

  final String label;
  final IconData icon;
  final VoidCallback run;
  final bool danger;
}

/// A picture tile (media grid) or row (presentations) with a ⋯ menu.
class _Tile extends StatefulWidget {
  const _Tile({
    required this.label,
    required this.picture,
    required this.menu,
    this.sublabel,
    this.badge,
    this.badgeColor,
    this.onTap,
    this.onDoubleTap,
    this.selected = false,
    this.horizontal = false,
  });

  final String label;
  final String? sublabel;
  final Widget picture;
  final List<_MenuAction> menu;
  final String? badge;
  final Color? badgeColor;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final bool selected;
  final bool horizontal;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final w = widget;
    final menu = PopupMenuButton<int>(
      tooltip: 'More',
      color: k.panel,
      padding: EdgeInsets.zero,
      icon: Icon(Icons.more_horiz_rounded, size: 18, color: w.horizontal ? k.muted : Colors.white),
      onSelected: (i) => w.menu[i].run(),
      itemBuilder: (_) => [
        for (var i = 0; i < w.menu.length; i++)
          PopupMenuItem(
            value: i,
            child: Row(children: [
              Icon(w.menu[i].icon, size: 18, color: w.menu[i].danger ? k.red : k.muted),
              const SizedBox(width: 10),
              Text(w.menu[i].label, style: TextStyle(color: w.menu[i].danger ? k.red : k.text)),
            ]),
          ),
      ],
    );
    final border = w.selected ? k.brand : (_hover ? k.muted : (k.apple ? Colors.transparent : k.edge));

    final Widget content;
    if (w.horizontal) {
      content = Row(children: [
        AspectRatio(aspectRatio: 16 / 9, child: ClipRRect(borderRadius: BorderRadius.circular(6), child: w.picture)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(w.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 14, fontWeight: FontWeight.w600)),
            if (w.sublabel != null) Text(w.sublabel!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
          ]),
        ),
        menu,
      ]);
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            ClipRRect(borderRadius: BorderRadius.circular(6), child: w.picture),
            if (w.badge != null)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(color: w.badgeColor ?? k.cyan, borderRadius: BorderRadius.circular(4)),
                  child: Text(w.badge!, style: const TextStyle(color: Color(0xFF0A0E13), fontSize: 9, fontWeight: FontWeight.w800)),
                ),
              ),
            Positioned(right: 0, top: 0, child: AnimatedOpacity(opacity: _hover ? 1 : 0, duration: const Duration(milliseconds: 150), child: menu)),
          ]),
        ),
        const SizedBox(height: 4),
        Text(w.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12)),
      ]);
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: w.onTap,
        onDoubleTap: w.onDoubleTap,
        child: Pressable(
          child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: w.selected ? k.brand.withValues(alpha: 0.12) : (_hover ? k.chip : Colors.transparent),
            borderRadius: BorderRadius.circular(k.apple ? 10 : 8),
            border: Border.all(color: border),
          ),
          child: content,
        ),
      ),
      ),
    );
  }
}

class ListenBar extends StatelessWidget {
  const ListenBar({super.key});

  /// A label and a small switch on one line; the label shortens with … if the panel is narrow.
  static Widget _toggle(Cockpit k, {required String label, required String tip, required bool value, required ValueChanged<bool> onChanged, Color? color}) => Tooltip(
        message: tip,
        child: SizedBox(
          height: 30,
          child: Row(children: [
            Expanded(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: value ? (color ?? k.cyan) : k.muted, fontSize: 12)),
            ),
            SizedBox(
              width: 44,
              child: FittedBox(fit: BoxFit.contain, child: Switch(value: value, activeThumbColor: color, onChanged: onChanged)),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final l = VerseListener.to;
    final f = SongFollower.to;
    final p = Presenter.to;
    return Obx(() {
      final on = l.listening.value;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: on ? k.red.withValues(alpha: 0.08) : k.chip,
          borderRadius: BorderRadius.circular(k.apple ? 10 : 8),
          border: Border.all(color: on ? k.red : (k.apple ? Colors.transparent : k.edge)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CButton(
              on ? 'Listening' : 'Listen',
              icon: on ? Icons.mic_rounded : Icons.mic_none_rounded,
              color: on ? k.red : null,
              height: 32,
              tooltip: 'Suggest the verses the preacher mentions or reads',
              onPressed: l.toggle,
            ),
            const SizedBox(width: 8),
            if (ConnectHub.to.aiEnabled.value)
              CButton('AI', icon: Icons.auto_awesome_rounded, height: 32, color: k.cyan, tooltip: 'Find a passage, sermon notes to slides, sermon summary', onPressed: () => AiDialog.open(context)),
            const Spacer(),
          ]),
          const SizedBox(height: 4),
          // One line per switch, so the labels never run into each other in a narrow panel.
          _toggle(k,
              label: 'Auto-preview',
              tip: 'Show each suggestion in the slides straight away (never live)',
              value: l.autoPreview.value,
              onChanged: (v) => l.autoPreview.value = v),
          _toggle(k,
              label: 'Verses go live',
              tip: 'Scripture follows the sermon: each verse the preacher gives goes straight to the screen',
              value: l.autoLive.value,
              color: k.red,
              onChanged: (v) => l.autoLive.value = v),
          _toggle(k,
              label: f.on.value && f.following.value.isNotEmpty ? 'Following · ${f.following.value}' : 'Follow singing',
              tip: 'Lyrics follow the singing: the live song moves to the slide being sung',
              value: f.on.value,
              color: k.green,
              onChanged: (v) => f.on.value = v),
          if (l.error.value != null)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(l.error.value!, style: TextStyle(color: k.red, fontSize: 12))),
          if (on && l.heard.value.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('… ${l.heard.value}',
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12, fontStyle: FontStyle.italic)),
            ),
          if (l.suggestions.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final v in l.suggestions)
                Tooltip(
                  message: v.how == 'quote' ? 'Read aloud: “${v.heard}”' : 'Heard: “${v.heard}”',
                  child: ActionChip(
                    avatar: Icon(v.how == 'quote' ? Icons.format_quote_rounded : Icons.record_voice_over_outlined, size: 16, color: k.green),
                    label: Text(v.ref.label),
                    onPressed: () {
                      p.showPassage(v.ref);
                    },
                  ),
                ),
              ActionChip(label: const Text('Clear'), onPressed: l.clear),
            ]),
          ],
        ]),
      );
    });
  }
}


void _noop() {}

/// A small labelled button for panel headers.
class _MiniButton extends StatelessWidget {
  const _MiniButton({required this.label, required this.icon, this.onTap, this.on = false, this.tooltip});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool on;
  final String? tooltip;

  @override
  Widget build(BuildContext context) =>
      SoftChip(icon: icon, label: label, selected: on, onTap: onTap, tooltip: tooltip, height: 26, iconSize: 14, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 8));
}
