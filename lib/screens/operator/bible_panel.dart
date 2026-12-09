import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/bible.dart';
import '../../data/bible_import.dart';
import '../../data/models.dart';
import '../../services/bible_store.dart';
import '../../services/file_chooser.dart';
import '../../widgets/cockpit_widgets.dart';

/// The Bible lookup, built from what works in ProPresenter, EasyWorship and FreeShow:
///  - type freely: "jn 3 16", "1 cor 13:4-7", "ps 23" — results appear as you type, no Go button
///  - book names complete themselves: "1 th" + Space or Tab → "1 Thessalonians "
///  - or click: book → chapter → verse
///  - the whole chapter is shown with the passage highlighted; Shift-click to extend, double-click for live
///  - Enter shows it in the slides, ⌘/Ctrl+Enter puts it live; anything that is not a reference searches the words
class BiblePanel extends StatefulWidget {
  const BiblePanel({super.key});

  @override
  State<BiblePanel> createState() => _BiblePanelState();
}

enum _Mode { books, chapters, chapter, words }

class _BiblePanelState extends State<BiblePanel> {
  final _ctl = TextEditingController();
  late final FocusNode _focus = FocusNode(onKeyEvent: _onKey);
  final _scroll = ScrollController();
  final _firstSelected = GlobalKey();
  Timer? _searchDebounce;

  _Mode _mode = _Mode.books;
  List<int> _candidates = const []; // books matching what is typed
  int _highlight = 0; // in _candidates or _hits
  int _book = -1;
  int _chapter = 0;
  int? _from, _to; // selected verses in the chapter view
  List<VerseHit> _hits = const [];
  String? _message;

  Presenter get p => Presenter.to;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _ctl.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ reading what is typed

  static String _clean(String s) => s.trim().replaceAll(RegExp(r'[:.\-–\s]+$'), '');

  void _onChanged(String text) {
    _searchDebounce?.cancel();
    final t = text.trim();
    _message = null;
    if (t.isEmpty) {
      setState(() {
        _mode = _Mode.books;
        _candidates = const [];
        _book = -1;
      });
      return;
    }
    final hasDigitAfterBook = RegExp(r'[A-Za-z].*\d').hasMatch(t);
    if (!hasDigitAfterBook) {
      // Only a book (perhaps "1 Cor", or a full name followed by a space): suggest books / show its chapters.
      final c = BibleBooks.complete(t);
      final exact = c.isNotEmpty && BibleBooks.find(t) == c.first && _sameName(text, c.first);
      setState(() {
        _candidates = c;
        _highlight = 0;
        if (exact) {
          _mode = _Mode.chapters;
          _book = c.first;
        } else if (c.isNotEmpty || RegExp(r'^\d\s*$').hasMatch(t)) {
          _mode = _Mode.books;
        } else {
          _mode = _Mode.words;
        }
      });
      if (c.isEmpty && t.length >= 3) _searchWords(t);
      return;
    }
    final ref = BibleRef.parse(_clean(t));
    final b = p.bible.value;
    if (ref != null && b != null && b.chapterCount(ref.book) >= ref.chapter) {
      setState(() {
        _candidates = const [];
        _mode = _Mode.chapter;
        _book = ref.book;
        _chapter = ref.chapter;
        _from = ref.from;
        _to = ref.to ?? ref.from;
        final n = b.verseCount(ref.book, ref.chapter);
        if (_from != null && _from! > n) _message = '${ref.bookName} ${ref.chapter} has $n verses.';
      });
      _scrollToSelection();
      return;
    }
    if (ref != null && b != null) {
      final n = b.chapterCount(ref.book);
      setState(() => _message = n == 0 ? '${ref.bookName} is not in the ${b.translation}.' : '${ref.bookName} has $n chapters.');
      return;
    }
    _searchWords(t);
  }

  /// Is [typed] the whole name of book [i] ("1 thessalonians", "psalm")?
  static bool _sameName(String typed, int i) {
    String n(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final t = n(typed);
    return t == n(BibleBooks.names[i]) || t == n(BibleBooks.short[i]) || (t.length >= 2 && BibleBooks.find(typed) == i && typed.endsWith(' '));
  }

  void _searchWords(String t) {
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      final b = p.bible.value;
      if (b == null || !mounted) return;
      final hits = b.search(t);
      setState(() {
        _mode = _Mode.words;
        _hits = hits;
        _highlight = 0;
        _message = hits.isEmpty ? 'No verse contains “$t”.' : '${hits.length}${hits.length >= 60 ? '+' : ''} verses contain “$t”';
      });
    });
  }

  // ------------------------------------------------------------------ keys

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final key = e.logicalKey;
    final cmd = HardwareKeyboard.instance.isMetaPressed || HardwareKeyboard.instance.isControlPressed;

    // Space after the chapter adds the colon: "john 3" + Space → "John 3:", then type the verse.
    if (key == LogicalKeyboardKey.space && _caretAtEnd) {
      final withColon = BibleRef.withColon(_ctl.text);
      final ref = withColon == null ? null : BibleRef.parse(withColon.substring(0, withColon.length - 1));
      final b = p.bible.value;
      if (withColon != null && ref != null && (b == null || b.chapterCount(ref.book) >= ref.chapter)) {
        _setText(withColon);
        return KeyEventResult.handled;
      }
    }

    // Space / Tab finish the book name, like EasyWorship: "1 th" → "1 Thessalonians ".
    // A book with one chapter goes straight to its verses: "jude" + Space → "Jude 1:".
    if ((key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.tab) && _mode == _Mode.books && _candidates.isNotEmpty) {
      final t = _ctl.text.trim();
      if (RegExp(r'[A-Za-z]').hasMatch(t)) {
        final book = _candidates[_highlight.clamp(0, _candidates.length - 1)];
        _setText(_oneChapter(book) ? '${BibleBooks.names[book]} 1:' : '${BibleBooks.names[book]} ');
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.space && _mode == _Mode.chapters && _book >= 0 && _oneChapter(_book) && _caretAtEnd &&
        !RegExp(r'\d\s*$').hasMatch(_ctl.text)) {
      _setText('${BibleBooks.names[_book]} 1:');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) {
      final count = _mode == _Mode.words ? _hits.length : (_mode == _Mode.books ? _candidates.length : 0);
      if (count > 0) {
        setState(() => _highlight = (_highlight + (key == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(0, count - 1));
        return KeyEventResult.handled;
      }
      if (_mode == _Mode.chapter) {
        _step(key == LogicalKeyboardKey.arrowDown ? 1 : -1);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      _submit(live: cmd);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _setText('');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool get _caretAtEnd {
    final s = _ctl.selection;
    return !s.isValid || (s.isCollapsed && s.baseOffset == _ctl.text.length);
  }

  bool _oneChapter(int book) => p.bible.value?.chapterCount(book) == 1;

  void _setText(String t) {
    _ctl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    _onChanged(t);
  }

  /// Moves the selection one verse down / up (keeps typing in the box).
  void _step(int d) {
    final b = p.bible.value;
    if (b == null || _book < 0) return;
    final n = b.verseCount(_book, _chapter);
    final v = ((_from ?? 0) + d).clamp(1, n);
    _select(v, extend: false, updateText: true);
  }

  /// Enter: show the passage in the slides; with ⌘/Ctrl, straight to the screens.
  void _submit({required bool live}) {
    final b = p.bible.value;
    if (b == null) return;
    switch (_mode) {
      case _Mode.chapter:
        if (_book < 0) return;
        final ref = BibleRef(book: _book, chapter: _chapter, from: _from, to: _to);
        p.showPassage(ref, live: live);
        _focus.unfocus(); // arrows / space now move through the verses on the screens
      case _Mode.words:
        if (_hits.isEmpty) return;
        p.showPassage(_hits[_highlight.clamp(0, _hits.length - 1)].ref, live: live);
        _focus.unfocus();
      case _Mode.books:
        if (_candidates.isNotEmpty) _setText('${BibleBooks.names[_candidates[_highlight.clamp(0, _candidates.length - 1)]]} ');
      case _Mode.chapters:
        break;
    }
  }

  // ------------------------------------------------------------------ clicking

  void _pickBook(int b) {
    _setText('${BibleBooks.names[b]} ');
    _focus.requestFocus();
  }

  void _pickChapter(int c) {
    _setText('${BibleBooks.names[_book]} $c');
    _focus.requestFocus();
  }

  void _changeChapter(int d) {
    final b = p.bible.value;
    if (b == null || _book < 0) return;
    final c = (_chapter + d).clamp(1, b.chapterCount(_book));
    _setText('${BibleBooks.names[_book]} $c');
  }

  /// Click a verse (Shift: extend the selection), and keep the typed reference in step.
  void _select(int v, {required bool extend, bool updateText = true}) {
    setState(() {
      if (extend && _from != null) {
        final a = _from!, z = _to ?? a;
        if (v < a) {
          _from = v;
          _to = z;
        } else {
          _to = v;
        }
      } else {
        _from = v;
        _to = v;
      }
    });
    if (updateText) {
      final ref = BibleRef(book: _book, chapter: _chapter, from: _from, to: _to);
      final t = ref.label.replaceAll('–', '-');
      _ctl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    }
    _scrollToSelection();
  }

  void _scrollToSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _firstSelected.currentContext;
      if (c != null) {
        Scrollable.ensureVisible(c, alignment: 0.25, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
      } else if (_scroll.hasClients && _from == null) {
        _scroll.jumpTo(0);
      }
    });
  }

  // ------------------------------------------------------------------ drawing

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _ctl,
        focusNode: _focus,
        onChanged: _onChanged,
        style: AppFonts.readout(k.text, size: 15, weight: FontWeight.w500),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.menu_book_outlined, size: 20),
          hintText: 'jn 3 16 · 1 cor 13:4-7 · ps 23 · words',
          suffixIcon: _ctl.text.isEmpty
              ? null
              : IconButton(tooltip: 'Clear (Esc)', icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => _setText('')),
        ),
      ),
      // ---- book suggestions while typing
      AnimatedSize(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: _mode == _Mode.books && _candidates.isNotEmpty && _ctl.text.trim().isNotEmpty
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 4, runSpacing: 4, children: [
                  for (var i = 0; i < _candidates.length && i < 8; i++)
                    _Chip(
                      label: BibleBooks.names[_candidates[i]],
                      hot: i == _highlight,
                      trailing: i == _highlight ? 'Space' : null,
                      onTap: () => _pickBook(_candidates[i]),
                    ),
                ]),
              )
            : const SizedBox(width: double.infinity),
      ),
      const SizedBox(height: 6),
      Row(children: [
        const Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: _VersionBar()),
          ),
        ),
        const SizedBox(width: 8),
        Text('Verses / slide ', style: TextStyle(color: k.muted, fontSize: 12)),
        Obx(() => SegmentedButton<int>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              segments: const [ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2')), ButtonSegment(value: 3, label: Text('3'))],
              selected: {p.versesPerSlide.value},
              onSelectionChanged: (s) => p.setVersesPerSlide(s.first),
            )),
      ]),
      if (_message != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_message!, style: TextStyle(color: k.muted, fontSize: 12))),
      const SizedBox(height: 8),
      Expanded(
        child: Obx(() {
          if (p.bibleError.value != null) return Center(child: Text(p.bibleError.value!, style: TextStyle(color: k.red)));
          final b = p.bible.value;
          if (b == null) {
            return Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: k.cyan)));
          }
          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a), child: c),
            ),
            child: KeyedSubtree(
              key: ValueKey('${_mode.name}$_book-$_chapter'),
              child: switch (_mode) {
                _Mode.books => _booksView(k),
                _Mode.chapters => _chaptersView(k, b),
                _Mode.chapter => _chapterView(k, b),
                _Mode.words => _wordsView(k),
              },
            ),
          );
        }),
      ),
      const SizedBox(height: 4),
      Text('Enter: show · ⌘/Ctrl+Enter: live · Shift-click: more verses · double-click: live',
          textAlign: TextAlign.center, style: AppFonts.label(k.muted, size: 9.5)),
    ]);
  }

  /// Recent passages, then every book (Old and New Testament).
  Widget _booksView(Cockpit k) => SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Obx(() => p.recentRefs.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const CLabel('Recent', size: 10),
                    const SizedBox(height: 4),
                    Wrap(spacing: 4, runSpacing: 4, children: [
                      for (final r in p.recentRefs) _Chip(label: r, onTap: () => _setText(r.replaceAll('–', '-'))),
                    ]),
                  ]),
                )),
          const CLabel('Old Testament', size: 10),
          const SizedBox(height: 4),
          _bookGrid(k, 0, 39),
          const SizedBox(height: 10),
          const CLabel('New Testament', size: 10),
          const SizedBox(height: 4),
          _bookGrid(k, 39, 66),
        ]),
      );

  Widget _bookGrid(Cockpit k, int from, int to) => Wrap(spacing: 4, runSpacing: 4, children: [
        for (var i = from; i < to; i++)
          Tooltip(
            message: BibleBooks.names[i],
            waitDuration: const Duration(milliseconds: 600),
            child: _Chip(label: BibleBooks.short[i], width: 52, hot: _candidates.isNotEmpty && _candidates.first == i, onTap: () => _pickBook(i)),
          ),
      ]);

  Widget _chaptersView(Cockpit k, Bible b) {
    final n = b.chapterCount(_book);
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(BibleBooks.names[_book], style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 16)),
        Text(n == 0 ? 'Not in the ${b.translation} — choose another version above' : '$n chapters — type or click one', style: TextStyle(color: k.muted, fontSize: 12)),
        const SizedBox(height: 8),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (var c = 1; c <= n; c++) _Chip(label: '$c', width: 40, onTap: () => _pickChapter(c)),
        ]),
      ]),
    );
  }

  Widget _chapterView(Cockpit k, Bible b) {
    final verses = b.verses(BibleRef(book: _book, chapter: _chapter));
    final chapters = b.chapterCount(_book);
    final from = _from, to = _to ?? _from;
    final selected = from != null;
    final ref = BibleRef(book: _book, chapter: _chapter, from: from, to: to);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconButton(
          tooltip: 'Previous chapter',
          visualDensity: VisualDensity.compact,
          onPressed: _chapter > 1 ? () => _changeChapter(-1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Text(selected ? ref.label : '${BibleBooks.names[_book]} $_chapter',
              textAlign: TextAlign.center, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 15)),
        ),
        IconButton(
          tooltip: 'Next chapter',
          visualDensity: VisualDensity.compact,
          onPressed: _chapter < chapters ? () => _changeChapter(1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ]),
      Row(children: [
        Expanded(child: CButton(selected ? 'Show' : 'Show chapter', icon: Icons.slideshow_outlined, height: 32, onPressed: () => _submit(live: false))),
        const SizedBox(width: 6),
        Expanded(child: CButton('Live', icon: Icons.play_arrow_rounded, color: k.red, height: 32, onPressed: () => _submit(live: true))),
        const SizedBox(width: 6),
        CButton('', icon: Icons.playlist_add_rounded, color: k.green, height: 32, tooltip: 'Add to the schedule', onPressed: () {
          final slides = p.scriptureSlides(ref);
          if (slides.isEmpty) return;
          p.addToSchedule(ScheduleItem.scripture('${ref.label} (${p.versionLabel})', slides, version: p.versionLabel));
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Added ${ref.label} to the schedule'), duration: const Duration(seconds: 2)));
        }),
      ]),
      const SizedBox(height: 6),
      Expanded(
        child: SingleChildScrollView(
          controller: _scroll,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (v, text) in verses)
              _VerseRow(
                key: from == v ? _firstSelected : null,
                number: v,
                text: text,
                selected: from != null && v >= from && v <= (to ?? from),
                onTap: () => _select(v, extend: HardwareKeyboard.instance.isShiftPressed),
                onDoubleTap: () {
                  _select(v, extend: false);
                  _submit(live: true);
                },
              ),
          ]),
        ),
      ),
    ]);
  }

  Widget _wordsView(Cockpit k) {
    if (_hits.isEmpty) {
      return Center(child: Text('Type a reference, or words from a verse.', textAlign: TextAlign.center, style: TextStyle(color: k.muted)));
    }
    return ListView.builder(
      itemCount: _hits.length,
      itemBuilder: (_, i) {
        final h = _hits[i];
        return _VerseRow(
          number: null,
          label: h.ref.label,
          text: h.text,
          selected: i == _highlight,
          onTap: () {
            setState(() => _highlight = i);
            _setText(h.ref.label.replaceAll('–', '-'));
          },
          onDoubleTap: () => p.showPassage(h.ref, live: true),
        );
      },
    );
  }
}

/// A small button for books, chapters, suggestions and recent passages.
class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onTap, this.hot = false, this.width, this.trailing});

  final String label;
  final VoidCallback onTap;
  final bool hot;
  final double? width;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Pressable(
      child: Material(
        color: hot ? k.cyan.withValues(alpha: 0.18) : k.bezel,
        borderRadius: BorderRadius.circular(k.apple ? 8 : 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(k.apple ? 8 : 6),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            width: width,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(k.apple ? 8 : 6),
              border: Border.all(color: hot ? k.cyan : (k.apple ? Colors.transparent : k.line)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(color: hot ? k.cyan : k.text, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 6),
                Text(trailing!, style: AppFonts.label(k.muted, size: 9)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// One verse in the chapter list or the word-search results.
class _VerseRow extends StatelessWidget {
  const _VerseRow({super.key, required this.number, required this.text, required this.selected, required this.onTap, required this.onDoubleTap, this.label});

  final int? number;
  final String? label;
  final String text;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.only(bottom: 3),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? k.cyan.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(k.apple ? 8 : 6),
            border: Border.all(color: selected ? k.cyan : Colors.transparent),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (number != null) SizedBox(width: 28, child: Text('$number', style: AppFonts.readout(selected ? k.cyan : k.muted, size: 12))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (label != null) Text(label!, style: TextStyle(color: k.cyan, fontSize: 11, fontWeight: FontWeight.w700)),
                Text(text, style: TextStyle(color: k.text, fontSize: 13, height: 1.35)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// =================================================================== Bible versions

/// The version menus beside the reference box: the main version, and up to three more shown
/// with it on each slide (parallel), one under another or side by side.
class _VersionBar extends StatelessWidget {
  const _VersionBar();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Obx(() {
      final main = p.bible.value?.translation ?? 'KJV';
      final parallel = [for (final o in p.parallelBibles) o.translation];
      final layout = p.parallelLayout.value;
      final versions = p.bibleVersions.toList();
      final loading = p.bibleLoading.value;
      bool same(String a, String b) => a.toUpperCase() == b.toUpperCase();
      return Row(mainAxisSize: MainAxisSize.min, children: [
        PopupMenuButton<String>(
          tooltip: 'Bible version',
          onSelected: (v) => _onMain(context, v),
          itemBuilder: (_) => [
            for (final v in versions)
              CheckedPopupMenuItem<String>(
                value: v.abbr,
                checked: same(v.abbr, main),
                child: _VersionName(v),
              ),
            const PopupMenuDivider(),
            const PopupMenuItem<String>(
              value: '+add',
              child: Row(children: [Icon(Icons.add_rounded, size: 18), SizedBox(width: 8), Text('Add a Bible version…')]),
            ),
            if (versions.any((v) => !v.builtIn))
              const PopupMenuItem<String>(
                value: '+remove',
                child: Row(children: [Icon(Icons.delete_outline_rounded, size: 18), SizedBox(width: 8), Text('Remove a version…')]),
              ),
          ],
          child: _Pill(label: main, color: k.cyan, loading: loading),
        ),
        const SizedBox(width: 4),
        PopupMenuButton<String>(
          tooltip: 'Show other versions with it (parallel)',
          onSelected: (v) {
            switch (v) {
              case '+add':
                showAddBibleVersion(context);
              case '+none':
                p.clearParallel();
              case '+stacked':
                p.setParallelLayout('stacked');
              case '+columns':
                p.setParallelLayout('columns');
              default:
                p.toggleParallel(v);
            }
          },
          itemBuilder: (_) => [
            for (final v in versions)
              if (!same(v.abbr, main))
                CheckedPopupMenuItem<String>(value: v.abbr, checked: parallel.any((a) => same(a, v.abbr)), child: _VersionName(v)),
            if (versions.length < 2)
              const PopupMenuItem<String>(
                value: '+add',
                child: Row(children: [Icon(Icons.add_rounded, size: 18), SizedBox(width: 8), Text('Add a Bible version…')]),
              ),
            if (parallel.isNotEmpty) ...[
              const PopupMenuDivider(),
              CheckedPopupMenuItem<String>(value: '+stacked', checked: layout != 'columns', child: const Text('One under another')),
              CheckedPopupMenuItem<String>(value: '+columns', checked: layout == 'columns', child: const Text('Side by side')),
              const PopupMenuDivider(),
              PopupMenuItem<String>(value: '+none', child: Text('Show only $main')),
            ],
          ],
          child: _Pill(
            label: parallel.isEmpty ? '+ Parallel' : (parallel.length <= 2 ? '+ ${parallel.join(' · ')}' : '+ ${parallel.length} versions'),
            color: parallel.isEmpty ? k.muted : k.amber,
            icon: parallel.isEmpty ? null : (layout == 'columns' ? Icons.view_column_outlined : Icons.view_agenda_outlined),
          ),
        ),
      ]);
    });
  }

  Future<void> _onMain(BuildContext context, String v) async {
    if (v == '+add') return showAddBibleVersion(context);
    if (v == '+remove') return _removeVersion(context);
    await Presenter.to.chooseBible(v);
  }
}

class _VersionName extends StatelessWidget {
  const _VersionName(this.v);

  final BibleVersion v;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${v.abbr} · ${v.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
        if (v.copyright.isNotEmpty)
          Text(v.copyright, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: Theme.of(context).hintColor)),
      ]);
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color, this.loading = false, this.icon});

  final String label;
  final Color color;
  final bool loading;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.only(left: 8, right: 2, top: 3, bottom: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(k.apple ? 8 : 6),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(icon, size: 13, color: color)),
        Text(label, style: AppFonts.label(color, size: 11)),
        if (loading)
          Padding(padding: const EdgeInsets.only(left: 6, right: 4), child: SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: color)))
        else
          Icon(Icons.arrow_drop_down_rounded, size: 18, color: color),
      ]),
    );
  }
}

void _snack(BuildContext context, String m) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 4)));

/// Add a Bible version: choose the file(s), read them, then confirm the name and abbreviation.
Future<void> showAddBibleVersion(BuildContext context) async {
  final p = Presenter.to;
  if (!p.mayManageBibles()) return;
  List<String> paths;
  try {
    paths = await FileChooser.pickPaths(
      extensions: const ['zip', 'usfm', 'sfm', 'xml', 'xmm', 'osis', 'json', 'txt', 'vpl'],
      prompt: 'Choose a Bible: an eBible.org .zip download, USFM book files, or an OSIS / Zefania / OpenSong / USFX file',
    );
  } catch (e) {
    if (context.mounted) _snack(context, '$e'.replaceFirst('Exception: ', ''));
    return;
  }
  if (paths.isEmpty || !context.mounted) return;

  final nav = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(children: [
        SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
        SizedBox(width: 16),
        Text('Reading the Bible…'),
      ]),
    ),
  );
  BibleData? data;
  String? error;
  try {
    data = await p.readBibleFiles(paths);
  } catch (e) {
    error = '$e'.replaceFirst('Exception: ', '');
  }
  nav.pop();
  if (!context.mounted) return;
  if (data == null) {
    _snack(context, error ?? 'Could not read that Bible.');
    return;
  }
  final confirmed = await showDialog<BibleData>(context: context, builder: (_) => _AddVersionDialog(data: data!));
  if (confirmed != null) await p.addBibleVersion(confirmed);
}

Future<void> _removeVersion(BuildContext context) async {
  final p = Presenter.to;
  final added = p.bibleVersions.where((v) => !v.builtIn).toList();
  if (added.isEmpty) return;
  final pick = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Remove a Bible version'),
      children: [
        for (final v in added)
          SimpleDialogOption(onPressed: () => Navigator.pop(c, v.abbr), child: Text('${v.abbr} · ${v.name}')),
      ],
    ),
  );
  if (pick == null || !context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Remove $pick?'),
      content: const Text('It is deleted from this computer. You can add it again later from its file.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
      ],
    ),
  );
  if (ok == true) await p.removeBibleVersion(pick);
}

/// Confirms what was read, and lets the operator set the abbreviation, name and copyright line.
class _AddVersionDialog extends StatefulWidget {
  const _AddVersionDialog({required this.data});

  final BibleData data;

  @override
  State<_AddVersionDialog> createState() => _AddVersionDialogState();
}

class _AddVersionDialogState extends State<_AddVersionDialog> {
  late final _abbr = TextEditingController(text: widget.data.abbr);
  late final _name = TextEditingController(text: widget.data.name);
  late final _copy = TextEditingController(text: widget.data.copyright);

  @override
  void dispose() {
    _abbr.dispose();
    _name.dispose();
    _copy.dispose();
    super.dispose();
  }

  String get _cleanAbbr => _abbr.text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final d = widget.data;
    final abbr = _cleanAbbr;
    final builtIn = abbr == 'KJV';
    final replaces = !builtIn && Presenter.to.bibleVersions.any((v) => !v.builtIn && v.abbr.toUpperCase() == abbr);
    final error = abbr.isEmpty ? 'Give it a short abbreviation, e.g. YCB' : (builtIn ? 'KJV is built in — use another abbreviation, e.g. KJV2' : null);
    final count = d.verseCount.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
    return AlertDialog(
      title: const Text('Add a Bible version'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CTag(d.coverage, color: k.green),
            const SizedBox(width: 8),
            Text('$count verses', style: TextStyle(color: k.muted)),
          ]),
          const SizedBox(height: 14),
          TextField(
            controller: _abbr,
            maxLength: 8,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: 'Abbreviation (on the slides)', errorText: error, helperText: replaces ? 'Replaces the $abbr you already have' : null),
          ),
          const SizedBox(height: 8),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Full name')),
          const SizedBox(height: 8),
          TextField(controller: _copy, decoration: const InputDecoration(labelText: 'Copyright / licence (optional)')),
          const SizedBox(height: 12),
          Text(
            'Only add versions the church may use: public domain, an open licence (credit the source), '
            'or with the publisher\'s permission.',
            style: TextStyle(color: k.muted, fontSize: 12),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: error != null
              ? null
              : () => Navigator.pop(
                    context,
                    d.copyWith(abbr: abbr, name: _name.text.trim().isEmpty ? abbr : _name.text.trim(), copyright: _copy.text.trim()),
                  ),
          child: Text(replaces ? 'Replace' : 'Add'),
        ),
      ],
    );
  }
}
