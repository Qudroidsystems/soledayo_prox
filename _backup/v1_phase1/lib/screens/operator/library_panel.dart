import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/bible.dart';
import '../../data/models.dart';
import '../../widgets/cockpit_widgets.dart';
import 'song_editor.dart';

/// Left column: the song library and the Bible (media and slides come in phase 2).
class LibraryPanel extends StatefulWidget {
  const LibraryPanel({super.key});

  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  String _tab = 'Songs';
  final _songQuery = TextEditingController();
  final _bibleQuery = TextEditingController();

  // Bible results: either a reference (its verses) or a word search (its hits).
  BibleRef? _ref;
  List<VerseHit> _hits = const [];
  String? _bibleMessage;

  Presenter get p => Presenter.to;

  @override
  void dispose() {
    _songQuery.dispose();
    _bibleQuery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const tabs = {'Songs': Icons.music_note_outlined, 'Bible': Icons.menu_book_outlined, 'Media': Icons.perm_media_outlined, 'Slides': Icons.slideshow_outlined};
    return CPanel(
      title: 'Library',
      trailing: _tab == 'Songs'
          ? CButton('New song', icon: Icons.add_rounded, height: 30, onPressed: () => SongEditor.open(context))
          : null,
      child: Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            for (final t in tabs.entries) ...[
              Expanded(
                child: CButton(
                  t.key,
                  icon: null,
                  height: 34,
                  color: _tab == t.key ? (k.apple ? k.cyan : k.amber) : null,
                  tooltip: t.key == 'Media' || t.key == 'Slides' ? 'Coming in phase 2' : null,
                  onPressed: t.key == 'Media' || t.key == 'Slides' ? null : () => setState(() => _tab = t.key),
                ),
              ),
              if (t.key != 'Slides') const SizedBox(width: 6),
            ],
          ]),
          const SizedBox(height: 10),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: _tab == 'Songs' ? _songs(k) : _bible(k),
            ),
          ),
        ]),
      ),
    );
  }

  // ------------------------------------------------------------------ songs

  Widget _songs(Cockpit k) => Column(key: const ValueKey('songs'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _songQuery,
          style: TextStyle(color: k.text),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            hintText: 'Search titles, authors, lyrics',
            suffixIcon: _songQuery.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(_songQuery.clear),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Obx(() {
            p.version.value; // rebuild when the library changes
            final list = p.searchSongs(_songQuery.text);
            final showingSong = p.showing.value?.songId;
            if (list.isEmpty) {
              return Center(child: Text(p.songs.isEmpty ? 'No songs yet — add one with “New song”.' : 'No song matches.', style: TextStyle(color: k.muted)));
            }
            return ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (_, i) {
                final s = list[i];
                final selected = s.id == showingSong;
                return _Row(
                  selected: selected,
                  onTap: () => p.showSong(s),
                  onDoubleTap: () => p.addToSchedule(ScheduleItem.song(s)),
                  leading: Icon(Icons.music_note_rounded, size: 18, color: selected ? k.cyan : k.muted),
                  title: s.title,
                  subtitle: s.credit,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: 'Add to schedule',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.playlist_add_rounded, color: k.green, size: 20),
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
                        PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: k.red))),
                      ],
                    ),
                  ]),
                );
              },
            );
          }),
        ),
        const SizedBox(height: 6),
        Text('Click to view · double-click to add to the schedule', textAlign: TextAlign.center, style: AppFonts.label(k.muted, size: 10)),
      ]);

  // ------------------------------------------------------------------ Bible

  void _lookUp() {
    final b = p.bible.value;
    final q = _bibleQuery.text.trim();
    if (b == null || q.isEmpty) return;
    final ref = BibleRef.parse(q);
    if (ref != null) {
      final slides = b.slides(ref);
      setState(() {
        _hits = const [];
        _ref = slides.isEmpty ? null : ref;
        _bibleMessage = slides.isEmpty ? '${ref.label} is not in the KJV (check the chapter and verse).' : null;
      });
      if (slides.isNotEmpty) {
        p.showScripture('${ref.label} (KJV)', slides);
        // Hand the arrow keys back to the slides (→ / space = next verse).
        FocusScope.of(context).unfocus();
      }
      return;
    }
    final hits = b.search(q);
    setState(() {
      _ref = null;
      _hits = hits;
      _bibleMessage = hits.isEmpty ? 'No verse found for “$q”.' : '${hits.length}${hits.length >= 60 ? '+' : ''} verses contain “$q”';
    });
  }

  void _showVerse(VerseHit h) {
    final b = p.bible.value;
    if (b == null) return;
    p.showScripture('${h.ref.label} (KJV)', b.slides(h.ref));
  }

  Widget _bible(Cockpit k) => Column(key: const ValueKey('bible'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _bibleQuery,
              style: AppFonts.readout(k.text, size: 15, weight: FontWeight.w500),
              onSubmitted: (_) => _lookUp(),
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.menu_book_outlined, size: 20), hintText: 'John 3:16-17  ·  Ps 23  ·  or words'),
            ),
          ),
          const SizedBox(width: 6),
          CButton('Go', color: k.cyan, height: 40, onPressed: _lookUp),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          CTag('KJV', color: k.cyan),
          const SizedBox(width: 8),
          Expanded(child: Text('King James Version · public domain', style: TextStyle(color: k.muted, fontSize: 12))),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: Obx(() {
            if (p.bibleError.value != null) return Center(child: Text(p.bibleError.value!, style: TextStyle(color: k.red)));
            final b = p.bible.value;
            if (b == null) {
              return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: k.cyan)),
                  const SizedBox(height: 10),
                  Text('Opening the Bible…', style: TextStyle(color: k.muted)),
                ]),
              );
            }
            final ref = _ref;
            final verses = ref == null ? const <(int, String)>[] : b.verses(ref);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_bibleMessage != null)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_bibleMessage!, style: TextStyle(color: k.muted, fontSize: 12))),
              if (ref != null) ...[
                Row(children: [
                  Expanded(child: Text(ref.label, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 15))),
                  CButton('Add', icon: Icons.playlist_add_rounded, color: k.green, height: 32, onPressed: () {
                    p.addToSchedule(ScheduleItem.scripture('${ref.label} (KJV)', b.slides(ref)));
                    _toast('Added ${ref.label} to the schedule');
                  }),
                ]),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView.builder(
                    itemCount: verses.length,
                    itemBuilder: (_, i) {
                      final (v, text) = verses[i];
                      return _Row(
                        onTap: () => p.goLiveShowing(i),
                        leading: SizedBox(width: 26, child: Text('$v', style: AppFonts.readout(k.cyan, size: 13))),
                        title: text,
                        maxLines: 3,
                      );
                    },
                  ),
                ),
                Text('Click a verse to put it live', textAlign: TextAlign.center, style: AppFonts.label(k.muted, size: 10)),
              ] else
                Expanded(
                  child: _hits.isEmpty
                      ? Center(
                          child: Text('Type a reference like John 3:16, 1 Cor 13:4-7 or Ps 23 — or some words to search.',
                              textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
                        )
                      : ListView.builder(
                          itemCount: _hits.length,
                          itemBuilder: (_, i) {
                            final h = _hits[i];
                            return _Row(
                              onTap: () => _showVerse(h),
                              title: h.text,
                              subtitle: h.ref.label,
                              maxLines: 2,
                              trailing: IconButton(
                                tooltip: 'Add to schedule',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(Icons.playlist_add_rounded, color: k.green, size: 20),
                                onPressed: () {
                                  p.addToSchedule(ScheduleItem.scripture('${h.ref.label} (KJV)', b.slides(h.ref)));
                                  _toast('Added ${h.ref.label} to the schedule');
                                },
                              ),
                            );
                          },
                        ),
                ),
            ]);
          }),
        ),
      ]);

  // ------------------------------------------------------------------ helpers

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));

  Future<bool> _confirm(String q) async {
    final k = Cockpit.of(context);
    final ok = await showDialog<bool>(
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
  const _Row({required this.title, this.subtitle, this.leading, this.trailing, this.onTap, this.onDoubleTap, this.selected = false, this.maxLines = 1});

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final bool selected;
  final int maxLines;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final w = widget;
    final bg = w.selected ? k.cyan.withValues(alpha: 0.14) : (_hover ? k.bezel : Colors.transparent);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: w.onTap,
        onDoubleTap: w.onDoubleTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(k.apple ? 9 : 7),
            border: k.apple ? null : Border.all(color: w.selected ? k.cyan : k.line),
          ),
          child: Row(children: [
            if (w.leading != null) ...[w.leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(w.title, maxLines: w.maxLines, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 14, fontWeight: FontWeight.w500)),
                if (w.subtitle != null && w.subtitle!.isNotEmpty)
                  Text(w.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
              ]),
            ),
            if (w.trailing != null) w.trailing!,
          ]),
        ),
      ),
    );
  }
}
