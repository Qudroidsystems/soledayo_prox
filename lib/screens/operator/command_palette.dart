import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../controllers/dock.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/bible.dart';
import '../../services/walk_in_music.dart';
import '../../services/cue_macros.dart';
import '../../services/hardware_control.dart';
import '../../services/output_history.dart';
import '../../services/screen_props.dart';
import 'announcements_dialog.dart';
import 'church_tools.dart';
import 'cues_panel.dart';
import 'message_dialog.dart';
import 'audience_dialog.dart';
import 'quote_cards_dialog.dart';
import 'preflight_dialog.dart';
import 'projector_fit_dialog.dart';
import 'motion_templates_dialog.dart';
import 'sermon_outline_dialog.dart';
import 'timed_cues_dialog.dart';
import 'web_page_dialog.dart';
import 'screens_dialog.dart';
import 'service_tools.dart';

/// One result in the palette.
class _Hit {
  _Hit({required this.title, this.subtitle = '', required this.icon, required this.group, required this.run, this.live, this.rank = 0});

  final String title;
  final String subtitle;
  final IconData icon;
  final String group;

  /// Enter: show it in the slide grid (content) or do it (actions).
  final void Function(BuildContext context) run;

  /// ⌘/Ctrl+Enter: straight onto the screens (content only).
  final VoidCallback? live;

  /// Higher first, within its group.
  final int rank;
}

/// ⌘K / Ctrl+K: type to find anything — a verse ("rom 8 28"), a song, a schedule item, a picture or video,
/// a cue, a panel, a workspace or an action — and Enter to show it, ⌘/Ctrl+Enter to put it live.
class CommandPalette extends StatefulWidget {
  const CommandPalette({super.key, required this.host});

  /// The console's context, for dialogs opened from the palette after it closes.
  final BuildContext host;

  static bool _open = false;

  static Future<void> open(BuildContext context) async {
    if (_open) return;
    _open = true;
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black.withValues(alpha: 0.35),
        transitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, __, ___) => CommandPalette(host: context),
        transitionBuilder: (c, a, _, child) {
          final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: t,
            child: SlideTransition(position: Tween(begin: const Offset(0, -0.02), end: Offset.zero).animate(t), child: child),
          );
        },
      );
    } finally {
      _open = false;
    }
  }

  @override
  State<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<CommandPalette> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  List<_Hit> _hits = const [];
  int _sel = 0;

  static const _rowH = 46.0;
  static const _headH = 28.0;

  @override
  void initState() {
    super.initState();
    _hits = _search('');
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ searching

  static bool _matches(String hay, List<String> words) {
    final h = hay.toLowerCase();
    return words.every(h.contains);
  }

  static int _score(String title, String q) {
    final t = title.toLowerCase();
    if (t == q) return 100;
    if (t.startsWith(q)) return 50;
    return 0;
  }

  List<_Hit> _search(String raw) {
    final p = Presenter.to;
    final d = DockController.to;
    final q = raw.trim().toLowerCase();
    final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool hit(String s) => words.isEmpty || _matches(s, words);
    final out = <_Hit>[];

    // A Bible reference typed ("john 3 16", "rom 8:28-30", "ps 23").
    if (q.isNotEmpty) {
      final ref = BibleRef.parse(raw.trim().replaceAll(RegExp(r'[:.\-–\s]+$'), ''));
      if (ref != null) {
        out.add(_Hit(
          title: ref.label,
          subtitle: 'Enter shows it · ${OutputHistory.mod}Enter puts it live',
          icon: Icons.menu_book_outlined,
          group: 'Bible',
          rank: 100,
          run: (_) => p.showPassage(ref),
          live: () => p.showPassage(ref, live: true),
        ));
      }
    }

    // The schedule.
    for (var i = 0; i < p.schedule.length; i++) {
      final it = p.schedule[i];
      if (!hit('${it.title} ${it.kind.tag} ${it.subtitle}')) continue;
      final index = i;
      out.add(_Hit(
        title: it.title,
        subtitle: '${it.kind.tag} · item ${i + 1} of the schedule',
        icon: Icons.queue_music_rounded,
        group: 'Schedule',
        rank: _score(it.title, q) + (words.isEmpty ? 0 : 5),
        run: (_) => p.selectScheduleItem(index),
        live: () => p.goLiveScheduleItem(index),
      ));
    }

    if (words.isNotEmpty) {
      // Songs.
      for (final s in p.searchSongs(raw.trim()).take(8)) {
        out.add(_Hit(
          title: s.title,
          subtitle: s.credit,
          icon: Icons.music_note_outlined,
          group: 'Songs',
          rank: _score(s.title, q),
          run: (_) => p.showSong(s),
          live: () {
            p.showSong(s);
            p.goLiveShowing(0);
          },
        ));
      }
      // Pictures and videos, and the same as a background.
      for (final m in p.media.where((m) => hit(m.title)).take(6)) {
        out.add(_Hit(
          title: m.title,
          subtitle: m.isVideo ? 'Video' : 'Picture',
          icon: m.isVideo ? Icons.movie_outlined : Icons.image_outlined,
          group: 'Media',
          rank: _score(m.title, q),
          run: (_) => p.showMedia(m),
          live: () {
            p.showMedia(m);
            p.goLiveShowing(0);
          },
        ));
        out.add(_Hit(
          title: 'Background: ${m.title}',
          subtitle: 'Behind the words',
          icon: Icons.wallpaper_rounded,
          group: 'Media',
          run: (_) => p.setBackgroundMedia(m),
        ));
      }
      // Presentations.
      for (final pr in p.presentations.where((x) => hit(x.title)).take(6)) {
        out.add(_Hit(
          title: pr.title,
          subtitle: '${pr.pages.length} slides',
          icon: Icons.slideshow_outlined,
          group: 'Presentations',
          rank: _score(pr.title, q),
          run: (_) => p.showPresentation(pr),
          live: () {
            p.showPresentation(pr);
            p.goLiveShowing(0);
          },
        ));
      }
    }

    // Cues.
    for (final c in CueMacros.to.cues) {
      if (!hit('cue ${c.name}')) continue;
      out.add(_Hit(
        title: c.name,
        subtitle: '${c.steps.length} steps',
        icon: Icons.bolt_rounded,
        group: 'Cues',
        rank: _score(c.name, q),
        run: (_) => CueMacros.to.run(c),
      ));
    }

    // Actions: the screen, the console, the tools.
    final actions = <_Hit>[
      _Hit(title: 'Undo', subtitle: '${OutputHistory.mod}Z', icon: Icons.undo_rounded, group: 'Actions', run: (_) => OutputHistory.to.undo()),
      _Hit(title: 'Redo', subtitle: '${OutputHistory.mod}Shift+Z', icon: Icons.redo_rounded, group: 'Actions', run: (_) => OutputHistory.to.redo()),
      _Hit(title: 'Panic: everything to the logo', subtitle: 'Shift+Esc', icon: Icons.warning_amber_rounded, group: 'Actions', run: (_) => OutputHistory.to.panic()),
      for (final a in HardwareControl.actions)
        if (!a.id.startsWith('cue:') && a.id != 'undo' && a.id != 'panic')
          _Hit(title: a.label, icon: Icons.play_circle_outline_rounded, group: 'Actions', run: (_) => HardwareControl.to.run(a.id, by: 'Search')),
      _Hit(title: 'New cue…', icon: Icons.add_circle_outline_rounded, group: 'Actions', run: (c) => CueEditor.open(c, null)),
      _Hit(title: 'Messages on the screen…', icon: Icons.campaign_outlined, group: 'Actions', run: (c) => MessageDialog.open(c)),
      _Hit(title: 'Announcements and pre-service loop…', icon: Icons.slideshow_rounded, group: 'Actions', run: (c) => AnnouncementsDialog.open(c)),
      _Hit(title: 'Ready for service?', subtitle: 'Check the screens, media, microphone, internet, licence and power', icon: Icons.verified_outlined, group: 'Actions', run: (c) => PreflightDialog.open(c)),
      _Hit(title: 'Audience…', subtitle: 'Questions, prayer requests and live polls from phones', icon: Icons.groups_rounded, group: 'Actions', run: (c) => AudienceDialog.open(c)),
      _Hit(title: 'Sermon notes…', subtitle: 'Turn the pastor\'s notes (Word, PDF, WhatsApp) into slides with the scriptures', icon: Icons.article_outlined, group: 'Actions', run: (c) => SermonOutlineDialog.open(c)),
      _Hit(title: 'Motion templates…', subtitle: 'Animated welcome, offering, prayer, countdown, birthday and season screens', icon: Icons.movie_filter_outlined, group: 'Actions', run: (c) => MotionTemplatesDialog.open(c)),
      _Hit(title: 'Web page…', subtitle: 'A website, giving page or form on the screens', icon: Icons.public_rounded, group: 'Actions', run: (c) => WebPageDialog.open(c)),
      _Hit(title: 'Quote cards…', subtitle: 'A line from the sermon as a picture to share', icon: Icons.format_quote_rounded, group: 'Actions', run: (c) => QuoteCardsDialog.open(c)),
      _Hit(title: 'Rehearsal mode', subtitle: 'Hold the congregation’s screens while you practise', icon: Icons.pause_circle_outline_rounded, group: 'Actions', run: (c) => Presenter.to.rehearsal.value ? Presenter.to.endRehearsal() : Presenter.to.startRehearsal()),
      _Hit(title: 'Timed cues…', subtitle: 'Cues that run by themselves at a time of day', icon: Icons.schedule_rounded, group: 'Actions', run: (c) => TimedCuesDialog.open(c)),
      _Hit(title: 'Play walk-in music', subtitle: 'Fades in', icon: Icons.music_note_rounded, group: 'Actions', run: (c) => WalkInMusic.to.play()),
      _Hit(title: 'Fade out the music', subtitle: 'Walk-in music', icon: Icons.music_off_rounded, group: 'Actions', run: (c) => WalkInMusic.to.fadeOut(reason: 'the operator')),
      _Hit(title: 'Projector fit…', subtitle: 'Corner pin, soft edges and flip for each screen', icon: Icons.crop_free_rounded, group: 'Actions', run: (c) => ProjectorFitDialog.open(c)),
      _Hit(title: 'Screens & overlays…', subtitle: 'Logo in the corner, social line, timer, test patterns', icon: Icons.picture_in_picture_alt_outlined, group: 'Actions', run: (c) => ScreensDialog.open(c)),
      _Hit(
        title: ScreenProps.to.testOn.value.isEmpty ? 'Test pattern on the screens' : 'Test pattern off',
        icon: Icons.grid_on_rounded,
        group: 'Actions',
        run: (_) => ScreenProps.to.setTest(ScreenProps.to.testOn.value.isEmpty ? 'both' : ''),
      ),
      _Hit(title: 'Tools…', subtitle: 'Captions, livestream, band view, controllers', icon: Icons.grid_view_rounded, group: 'Actions', run: (c) => ServiceToolsDialog.open(c)),
      _Hit(title: 'Church…', subtitle: 'Rooms, Bible packs, team, backup, giving', icon: Icons.church_outlined, group: 'Actions', run: (c) => ChurchToolsDialog.open(c)),
      _Hit(title: d.locked.value ? 'Unlock the layout' : 'Lock the layout', icon: Icons.lock_outline_rounded, group: 'Console', run: (_) => d.toggleLock()),
      _Hit(title: 'Reset the layout', icon: Icons.restart_alt_rounded, group: 'Console', run: (_) => d.reset()),
      for (final w in d.workspaceNames) _Hit(title: 'Workspace: $w', icon: Icons.dashboard_customize_outlined, group: 'Console', run: (_) => _workspace(w)),
      for (final x in DockController.panels) _Hit(title: 'Panel: ${x.title}', subtitle: x.description, icon: x.icon, group: 'Console', run: (_) => d.reveal(x.id)),
    ];
    out.addAll([
      for (final a in actions)
        if (hit('${a.title} ${a.subtitle}')) _Hit(title: a.title, subtitle: a.subtitle, icon: a.icon, group: a.group, run: a.run, rank: _score(a.title, q)),
    ]);

    // Groups in a fixed order; inside a group, the best match first.
    const order = ['Bible', 'Schedule', 'Songs', 'Cues', 'Media', 'Presentations', 'Actions', 'Console'];
    final sorted = <_Hit>[];
    for (final g in order) {
      final inGroup = out.where((h) => h.group == g).toList();
      if (words.isNotEmpty) inGroup.sort((a, b) => b.rank.compareTo(a.rank));
      sorted.addAll(inGroup.take(words.isEmpty && (g == 'Actions' || g == 'Console') ? 6 : 12));
    }
    return sorted;
  }

  void _workspace(String name) {
    if (!DockController.to.applyWorkspace(name)) Presenter.to.say('Unlock the layout to switch workspace');
  }

  // ------------------------------------------------------------------ keys and running

  void _onChanged(String v) {
    setState(() {
      _hits = _search(v);
      _sel = 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  double _offsetOf(int index) {
    var y = 0.0;
    String? group;
    for (var i = 0; i <= index && i < _hits.length; i++) {
      if (_hits[i].group != group) {
        group = _hits[i].group;
        y += _headH;
      }
      if (i < index) y += _rowH;
    }
    return y;
  }

  void _move(int by) {
    if (_hits.isEmpty) return;
    setState(() => _sel = (_sel + by) % _hits.length);
    if (!_scroll.hasClients) return;
    final top = _offsetOf(_sel) - _headH;
    final bottom = _offsetOf(_sel) + _rowH;
    final view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.animateTo(top.clamp(0.0, _scroll.position.maxScrollExtent).toDouble(), duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
    } else if (bottom > _scroll.offset + view) {
      _scroll.animateTo((bottom - view).clamp(0.0, _scroll.position.maxScrollExtent).toDouble(), duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
    }
  }

  void _go({bool live = false}) {
    if (_hits.isEmpty) return;
    final h = _hits[_sel.clamp(0, _hits.length - 1)];
    final host = widget.host;
    Navigator.of(context).pop();
    if (live && h.live != null) {
      h.live!();
    } else {
      h.run(host);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final mod = OutputHistory.mod;
    final rows = <Widget>[];
    String? group;
    for (var i = 0; i < _hits.length; i++) {
      final h = _hits[i];
      if (h.group != group) {
        group = h.group;
        rows.add(SizedBox(
          height: _headH,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(h.group.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
          ),
        ));
      }
      rows.add(_Row(hit: h, selected: i == _sel, height: _rowH, onHover: () => setState(() => _sel = i), onTap: () {
        _sel = i;
        _go();
      }));
    }

    return Align(
      alignment: const Alignment(0, -0.55),
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 640,
          constraints: const BoxConstraints(maxHeight: 520),
          decoration: BoxDecoration(
            color: k.panel,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: k.edge),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 40, offset: const Offset(0, 16))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
                const SingleActivator(LogicalKeyboardKey.enter): () => _go(),
                const SingleActivator(LogicalKeyboardKey.numpadEnter): () => _go(),
                const SingleActivator(LogicalKeyboardKey.enter, meta: true): () => _go(live: true),
                const SingleActivator(LogicalKeyboardKey.enter, control: true): () => _go(live: true),
                const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).pop(),
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  onChanged: _onChanged,
                  style: TextStyle(color: k.text, fontSize: 16),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    prefixIcon: Icon(Icons.search_rounded, color: k.muted),
                    hintText: 'Search verses, songs, schedule, media, cues, actions…',
                    hintStyle: TextStyle(color: k.muted),
                  ),
                ),
              ),
            ),
            Divider(height: 1, color: k.edge),
            Flexible(
              child: _hits.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('Nothing found. Try a song title, "john 3 16", or an action like "black".', textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
                    )
                  : ListView(controller: _scroll, padding: const EdgeInsets.only(bottom: 8), shrinkWrap: true, children: rows),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: k.text.withValues(alpha: 0.03),
              child: Text('↑↓ choose · Enter show or do · ${mod}Enter put live · Esc close', style: TextStyle(color: k.muted, fontSize: 11)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.hit, required this.selected, required this.height, required this.onHover, required this.onTap});

  final _Hit hit;
  final bool selected;
  final double height;
  final VoidCallback onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return MouseRegion(
      onEnter: (_) => onHover(),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          height: height,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: selected ? k.brand.withValues(alpha: 0.16) : Colors.transparent, borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Icon(hit.icon, size: 18, color: selected ? k.brand : k.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hit.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 13.5, fontWeight: FontWeight.w600)),
                if (hit.subtitle.isNotEmpty) Text(hit.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11)),
              ]),
            ),
            if (selected && hit.live != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(border: Border.all(color: k.edge), borderRadius: BorderRadius.circular(4)),
                child: Text('${OutputHistory.mod}↵ live', style: TextStyle(color: k.muted, fontSize: 10.5)),
              ),
          ]),
        ),
      ),
    );
  }
}
