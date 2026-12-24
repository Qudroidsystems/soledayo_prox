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
import '../../services/speech_settings.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../controllers/bible_style.dart';
import '../../data/scripture_matcher.dart';
import '../../data/cross_refs.dart';
import '../../data/strongs.dart';
import 'bible_popovers.dart';
import 'theme_editor.dart';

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
  // A new chapter gets its own scroll controller and selection key: while the old chapter fades
  // out it still holds its own (one key or controller in two places at once is an error).
  ScrollController _scroll = ScrollController();
  GlobalKey _firstSelected = GlobalKey();
  String _chapterKey = '';

  void _newChapter() {
    final key = '$_book-$_chapter';
    if (key == _chapterKey) return;
    _chapterKey = key;
    final old = _scroll;
    _scroll = ScrollController();
    _firstSelected = GlobalKey();
    Future<void>.delayed(const Duration(milliseconds: 600), old.dispose);
  }
  Timer? _searchDebounce;

  _Mode _mode = _Mode.books;
  List<int> _candidates = const []; // books matching what is typed
  int _highlight = 0; // in _candidates or _hits
  int _book = -1;
  int _chapter = 0;
  int? _from, _to; // selected verses in the chapter view
  List<VerseHit> _hits = const [];
  List<StrongsEntry> _lex = const []; // Greek and Hebrew words for what was typed
  List<VerseHit> _ai = const []; // closest verses by meaning (paraphrases, half-remembered verses)
  List<int> _aiPercent = const [];
  String? _message;

  Presenter get p => Presenter.to;

  // ---- following the screens: each verse that goes live is opened and highlighted here
  Worker? _follow, _followOn;
  String _followed = '';
  DateTime _typedAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _follow = ever<int>(p.version, (_) => _followLive());
    // Turned on or off here, in Live scripture setup, or elsewhere.
    _followOn = ever<bool>(SpeechSettings.to.bibleFollow, (_) {
      _followed = '';
      _followLive();
      if (mounted) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _followLive());
  }

  /// The verse on the screens, when scripture is live.
  BibleRef? get _liveRef {
    if (p.liveItem.value?.kind != ScheduleKind.scripture) return null;
    final r = p.liveVerse;
    return r?.from == null ? null : r;
  }

  void _followLive() {
    if (!mounted || !SpeechSettings.to.bibleFollow.value) return;
    final r = _liveRef;
    if (r == null || r.label == _followed) return;
    // The operator is typing a reference: leave the panel alone until they stop.
    if (_focus.hasFocus && DateTime.now().difference(_typedAt) < const Duration(seconds: 4)) return;
    final b = p.bible.value;
    if (b == null || b.chapterCount(r.book) < r.chapter) return;
    _followed = r.label;
    setState(() {
      _candidates = const [];
      _message = null;
      _mode = _Mode.chapter;
      _book = r.book;
      _chapter = r.chapter;
      _from = r.from;
      _to = r.to ?? r.from;
    });
    final t = r.label.replaceAll('–', '-');
    _ctl.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    _scrollToSelection();
  }

  void _setFollow(bool on) => SpeechSettings.to.setBibleFollow(on);

  @override
  void dispose() {
    _follow?.dispose();
    _followOn?.dispose();
    _searchDebounce?.cancel();
    _ctl.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ reading what is typed

  static String _clean(String s) => s.trim().replaceAll(RegExp(r'[:.\-–\s]+$'), '');

  void _onChanged(String text) {
    if (_focus.hasFocus) _typedAt = DateTime.now();
    _searchDebounce?.cancel();
    final t = text.trim();
    _message = null;
    if (t.isEmpty) {
      setState(() {
        _lex = const [];
        _mode = _Mode.books;
        _candidates = const [];
        _book = -1;
      });
      return;
    }
    // "G26", "H7965", "greek love", "hebrew peace": straight to the Greek and Hebrew words.
    final lexOnly = RegExp(r'^(?:[GHgh]\d{1,5}|(?:greek|hebrew|strongs?|strong.s)\s+[A-Za-z]+)$').hasMatch(t);
    if (lexOnly) {
      setState(() {
        _mode = _Mode.words;
        _hits = const [];
        _candidates = const [];
      });
      _lookUpWords(t);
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
      _lookUpWords(t);
      // AI search: with three words or more, also the verses closest in meaning, in any order and
      // in modern words ("God loved the world so much he gave his son"). Ranked on the KJV.
      final ai = <VerseHit>[];
      final pct = <int>[];
      if (t.trim().split(RegExp(r'\s+')).length >= 3) {
        final en = p.kjv.value ?? b;
        for (final c in ScriptureMatcher.of(en).rank(t, limit: 6, floor: 0.3, focus: 0.75)) {
          if (hits.take(3).any((h) => h.ref.label == c.ref.label)) continue;
          final v = b.verses(c.ref);
          ai.add(VerseHit(c.ref, v.isEmpty ? c.text : v.first.$2));
          pct.add(c.percent);
        }
      }
      setState(() {
        _mode = _Mode.words;
        _hits = hits;
        _ai = ai;
        _aiPercent = pct;
        _highlight = 0;
        _message = hits.isEmpty
            ? (ai.isEmpty ? 'No verse contains “$t”.' : 'No verse has these exact words. Closest by meaning:')
            : '${hits.length}${hits.length >= 60 ? '+' : ''} verses contain “$t”';
      });
    });
  }

  /// The Greek and Hebrew words for one English word ("love" → agapē, phileō, ʼâhab…).
  Future<void> _lookUpWords(String t) async {
    final m = RegExp(r'^(?:(greek|hebrew|strongs?|strong.s)\s+)?([A-Za-z]+\d*)$', caseSensitive: false).firstMatch(t.trim());
    if (m == null) {
      if (_lex.isNotEmpty) setState(() => _lex = const []);
      return;
    }
    final lang = switch (m.group(1)?.toLowerCase()) { 'greek' => 'G', 'hebrew' => 'H', _ => null };
    Strongs s;
    try {
      s = Strongs.loaded ?? await Strongs.load();
    } catch (_) {
      return;
    }
    if (!mounted || _ctl.text.trim() != t.trim()) return;
    final found = s.forEnglish(m.group(2)!, language: lang, limit: 10);
    setState(() {
      _lex = found;
      if (found.isEmpty && _hits.isEmpty && m.group(1) != null) _message = 'No Greek or Hebrew word for “${m.group(2)}”.';
    });
  }

  Widget _lexStrip(Cockpit k) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('GREEK AND HEBREW', style: TextStyle(color: k.muted, fontSize: 10, letterSpacing: 0.8, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in _lex)
              Builder(
                builder: (c) => Tooltip(
                  message: '${e.id} · ${e.gloss}',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => showStrongsCard(c, e.id),
                    onDoubleTap: () => p.showWordStudy(e, live: true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(e.lemma, style: TextStyle(color: k.text, fontSize: 14)),
                        const SizedBox(width: 6),
                        Text(e.translit, style: TextStyle(color: k.text, fontSize: 12, fontStyle: FontStyle.italic)),
                        const SizedBox(width: 6),
                        Text(e.id, style: TextStyle(color: k.muted, fontSize: 10, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      );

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
    final st = BibleStyle.to;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // ---- toolbar: Books · Strong's · dual · background · theme · fx · versions · more
      SizedBox(
        height: 32,
        child: Row(children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Obx(() {
                final versions = p.bibleVersions.toList();
                final main = p.bible.value?.translation ?? 'KJV';
                return Row(children: [
                  ToolIcon(icon: Icons.grid_view_rounded, label: 'Books', tooltip: 'All the books', onTap: () => _setText('')),
                  const SizedBox(width: 6),
                  ToolIcon(
                    icon: Icons.my_location_rounded,
                    tooltip: SpeechSettings.to.bibleFollow.value
                        ? 'Following the screens: each verse that goes live (found by listening or put up by hand) opens here, highlighted. Click to stop.'
                        : 'Follow the screens: open and highlight each verse here as it goes live',
                    on: SpeechSettings.to.bibleFollow.value,
                    onTap: () => _setFollow(!SpeechSettings.to.bibleFollow.value),
                  ),
                  const SizedBox(width: 6),
                  ToolIcon(
                    icon: Icons.translate_rounded,
                    tooltip: st.strongs.value ? 'Hide Strong\'s numbers' : 'Show Strong\'s Greek and Hebrew numbers (KJV)',
                    on: st.strongs.value,
                    onTap: _toggleStrongs,
                  ),
                  const SizedBox(width: 6),
                  const _DualButton(),
                  const SizedBox(width: 6),
                  Builder(
                    builder: (c) => ToolIcon(
                      icon: Icons.image_outlined,
                      tooltip: 'Bible background: colour, gradient, picture or video',
                      on: !st.background.isTheme,
                      onTap: () => showBibleBackground(c),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const _ThemeButton(),
                  const SizedBox(width: 6),
                  Builder(
                    builder: (c) => ToolIcon(
                      icon: Icons.animation_rounded,
                      label: 'fx',
                      tooltip: 'Text animation: word by word and more',
                      on: st.animation.value.on,
                      onTap: () => showTextAnimation(c),
                    ),
                  ),
                  Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 8), color: k.edge),
                  for (final v in versions) ...[
                    _VersionTab(abbr: v.abbr, name: v.name, selected: v.abbr.toUpperCase() == main.toUpperCase(), onTap: () => p.chooseBible(v.abbr)),
                    const SizedBox(width: 4),
                  ],
                ]);
              }),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Bible versions',
            color: k.panel,
            icon: Icon(Icons.expand_more_rounded, size: 18, color: k.muted),
            onSelected: (v) {
              if (v == 'add') showAddBibleVersion(context);
              if (v == 'remove') _removeVersion(context);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'add', child: Text('Add a Bible version…', style: TextStyle(color: k.text))),
              PopupMenuItem(value: 'remove', child: Text('Remove a version…', style: TextStyle(color: k.text))),
            ],
          ),
        ]),
      ),
      const SizedBox(height: 8),
      // ---- header: where you are, Books, Import, the version's name
      Obx(() {
        final b = p.bible.value;
        final title = switch (_mode) {
          _Mode.chapter when _book >= 0 => '${BibleBooks.names[_book]} $_chapter',
          _Mode.chapters when _book >= 0 => BibleBooks.names[_book],
          _Mode.words => 'Search results · ${_hits.length}',
          _ => 'Books',
        };
        return Row(children: [
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 14, fontWeight: FontWeight.w700))),
          TextButton(onPressed: () => showAddBibleVersion(context), child: Text('Import', style: TextStyle(color: k.text, fontSize: 12))),
          Flexible(
            child: Text(b == null ? '' : _versionName(b.translation),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11)),
          ),
        ]);
      }),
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
      if (_message != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_message!, style: TextStyle(color: k.muted, fontSize: 12))),
      const SizedBox(height: 6),
      Expanded(
        child: Obx(() {
          if (p.bibleError.value != null) return Center(child: Text(p.bibleError.value!, style: TextStyle(color: k.red)));
          final b = p.bible.value;
          st.strongs.value;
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
      const SizedBox(height: 8),
      // ---- bottom bar: version · search · previous / next · FS / link / LT · send live
      Row(children: [
        const _MainVersionMenu(),
        const SizedBox(width: 6),
        Expanded(
          child: SizedBox(
            height: 34,
            child: TextField(
              controller: _ctl,
              focusNode: _focus,
              onChanged: _onChanged,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                hintText: 'John 3:16 or keyword search…',
                suffixIcon: _ctl.text.isEmpty
                    ? null
                    : IconButton(tooltip: 'Clear (Esc)', icon: const Icon(Icons.close_rounded, size: 16), onPressed: () => _setText('')),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        ToolIcon(icon: Icons.chevron_left_rounded, tooltip: 'Previous verse', onTap: () => _step(-1)),
        const SizedBox(width: 4),
        ToolIcon(icon: Icons.chevron_right_rounded, tooltip: 'Next verse', onTap: () => _step(1)),
        const SizedBox(width: 6),
        Obx(() => Row(mainAxisSize: MainAxisSize.min, children: [
              ToolIcon(icon: Icons.crop_landscape_rounded, label: 'FS', tooltip: 'Full screen scripture', on: st.layout.value == 'fs', onTap: () => st.setLayout('fs')),
              const SizedBox(width: 4),
              ToolIcon(
                icon: st.linked.value ? Icons.link_rounded : Icons.link_off_rounded,
                tooltip: st.linked.value ? 'Linked: full screen and lower third share one background' : 'Not linked: each has its own background',
                on: st.linked.value,
                onTap: st.toggleLinked,
              ),
              const SizedBox(width: 4),
              ToolIcon(icon: Icons.call_to_action_outlined, label: 'LT', tooltip: 'Lower third scripture', on: st.layout.value == 'lt', onTap: () => st.setLayout('lt')),
              const SizedBox(width: 4),
              ToolIcon(
                icon: Icons.splitscreen_rounded,
                tooltip: Presenter.to.splitLongVerses.value ? 'Long verses go over two or more slides (click: one slide each)' : 'Each verse on one slide (click: split long verses)',
                on: Presenter.to.splitLongVerses.value,
                onTap: Presenter.to.toggleSplitLongVerses,
              ),
            ])),
        const SizedBox(width: 6),
        ToolIcon(icon: Icons.arrow_upward_rounded, tooltip: 'Send to the screens (⌘/Ctrl+Enter)', on: true, live: true, onTap: () => _submit(live: true)),
      ]),
    ]);
  }

  String _versionName(String abbr) {
    for (final v in p.bibleVersions) {
      if (v.abbr.toUpperCase() == abbr.toUpperCase()) return v.name;
    }
    return abbr;
  }

  Future<void> _toggleStrongs() async {
    final st = BibleStyle.to;
    st.toggleStrongs();
    if (st.strongs.value && Strongs.loaded == null) {
      try {
        await Strongs.load();
      } catch (e) {
        p.say('Could not load Strong\'s numbers: $e');
      }
      if (mounted) setState(() {});
    }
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
    _newChapter();
    final verses = b.verses(BibleRef(book: _book, chapter: _chapter));
    final chapters = b.chapterCount(_book);
    final from = _from, to = _to ?? _from;
    final selected = from != null;
    final ref = BibleRef(book: _book, chapter: _chapter, from: from, to: to);
    // The verse on the screens, when it is in this chapter (shown only while following).
    final live = SpeechSettings.to.bibleFollow.value ? _liveRef : null;
    final liveHere = live != null && live.book == _book && live.chapter == _chapter;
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
                strongs: _strongsFor(b, v),
                selected: from != null && v >= from && v <= (to ?? from),
                live: liveHere && v >= live.from! && v <= (live.to ?? live.from!),
                onTap: () => _select(v, extend: HardwareKeyboard.instance.isShiftPressed),
                onDoubleTap: () {
                  _select(v, extend: false);
                  _submit(live: true);
                },
              ),
          ]),
        ),
      ),
      if (selected) _crossRefs(k, b, from, to ?? from),
    ]);
  }

  /// Under the selected verses: the verses most often linked to them (OpenBible.info), best first.
  /// Click one to open it here; hover to read it.
  Widget _crossRefs(Cockpit k, Bible b, int from, int to) {
    if (!CrossRefs.loaded) {
      CrossRefs.load().then((_) {
        if (mounted) setState(() {});
      });
      return const SizedBox.shrink();
    }
    final list = CrossRefs.ofRange(_book, _chapter, from, to);
    if (list.isEmpty) return const SizedBox.shrink();
    String preview(CrossRef r) {
      final vs = b.verses(r.ref);
      final text = vs.take(3).map((v) => vs.length > 1 ? '${v.$1} ${v.$2}' : v.$2).join(' ');
      return '${r.label}\n${text.length > 320 ? '${text.substring(0, 320)}…' : text}\n\n${CrossRefs.credit}';
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Tooltip(
          message: 'Related verses: the ones most often linked to this verse (${CrossRefs.credit})',
          child: Text('RELATED', style: TextStyle(color: k.muted, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: SizedBox(
            height: 28,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final r in list)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Tooltip(
                    message: preview(r),
                    waitDuration: const Duration(milliseconds: 350),
                    child: ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(r.short, style: TextStyle(color: k.text, fontSize: 11.5)),
                      onPressed: () => _setText(r.ref.label),
                    ),
                  ),
                ),
              Center(child: Text('  OpenBible.info · CC BY', style: TextStyle(color: k.muted, fontSize: 9.5))),
            ]),
          ),
        ),
      ]),
    );
  }

  /// The KJV verse tagged with Strong's numbers, when they are switched on.
  List<StrongsToken>? _strongsFor(Bible b, int v) {
    if (!BibleStyle.to.strongs.value || b.translation.toUpperCase() != 'KJV') return null;
    final s = Strongs.loaded;
    if (s == null) return null;
    final t = s.verse(_book, _chapter, v);
    return t.isEmpty ? null : t;
  }

  Widget _wordsView(Cockpit k) {
    if (_hits.isEmpty && _lex.isEmpty && _ai.isEmpty) {
      return Center(
        child: Text('Type a reference, words from a verse, or an English word for its Greek and Hebrew (“greek love”, “G26”).',
            textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
      );
    }
    final lex = _lex.isEmpty ? 0 : 1;
    final ai = _ai.isEmpty ? 0 : _ai.length + 1;
    return ListView.builder(
      itemCount: _hits.length + lex + ai,
      itemBuilder: (_, j) {
        if (j < lex) return _lexStrip(k);
        if (j < lex + ai) {
          final a = j - lex;
          if (a == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4, top: 2),
              child: Row(children: [
                Icon(Icons.auto_awesome_rounded, size: 13, color: k.muted),
                const SizedBox(width: 5),
                Text('CLOSEST BY MEANING', style: TextStyle(color: k.muted, fontSize: 10, letterSpacing: 0.8, fontWeight: FontWeight.w700)),
              ]),
            );
          }
          final h = _ai[a - 1];
          return _VerseRow(
            number: null,
            label: '${h.ref.label}  ·  ${_aiPercent[a - 1]}%',
            text: h.text,
            selected: false,
            onTap: () => _setText(h.ref.label.replaceAll('–', '-')),
            onDoubleTap: () => p.showPassage(h.ref, live: true),
          );
        }
        final i = j - lex - ai;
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
        color: hot ? k.cyan.withValues(alpha: 0.18) : k.chip,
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
              border: Border.all(color: hot ? k.cyan : (k.apple ? Colors.transparent : k.edge)),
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
  const _VerseRow({super.key, required this.number, required this.text, required this.selected, required this.onTap, required this.onDoubleTap, this.label, this.strongs, this.live = false});

  /// On the screens now: shown in the live colour with a LIVE tag.
  final bool live;

  final List<StrongsToken>? strongs;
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
            color: live ? k.accentWash : selected ? k.brand.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(k.apple ? 8 : 6),
            border: Border.all(color: live ? k.accent : selected ? k.brand : Colors.transparent, width: live ? 1.5 : 1),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (number != null) SizedBox(width: 28, child: Text('$number', style: AppFonts.readout(live ? k.accent : selected ? k.brand : k.muted, size: 12))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (label != null) Text(label!, style: TextStyle(color: k.cyan, fontSize: 11, fontWeight: FontWeight.w700)),
                if (strongs == null)
                  Text(text, style: TextStyle(color: k.text, fontSize: 13, height: 1.35))
                else
                  Text.rich(
                    TextSpan(style: TextStyle(color: k.text, fontSize: 13, height: 1.5), children: [
                      for (final t in strongs!) ...[
                        TextSpan(text: t.text),
                        for (final n in t.numbers)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.top,
                            child: Builder(
                              builder: (c) => GestureDetector(
                                onTap: () => showStrongsCard(c, n),
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 2),
                                    child: Text(n, style: TextStyle(color: k.muted, fontSize: 9, fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: k.edge)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ]),
                  ),
              ]),
            ),
            if (live)
              Container(
                margin: const EdgeInsets.only(left: 6, top: 1),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: k.accent, borderRadius: BorderRadius.circular(4)),
                child: Text('LIVE', style: TextStyle(color: k.onAccent, fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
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
/// The main Bible version, in the bottom bar.
class _MainVersionMenu extends StatelessWidget {
  const _MainVersionMenu();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Obx(() {
      final main = p.bible.value?.translation ?? 'KJV';
      final versions = p.bibleVersions.toList();
      final loading = p.bibleLoading.value;
      bool same(String a, String b) => a.toUpperCase() == b.toUpperCase();
      return PopupMenuButton<String>(
        tooltip: 'Bible version',
        onSelected: (v) async {
          if (v == '+add') return showAddBibleVersion(context);
          if (v == '+remove') return _removeVersion(context);
          await p.chooseBible(v);
        },
        itemBuilder: (_) => [
          for (final v in versions) CheckedPopupMenuItem<String>(value: v.abbr, checked: same(v.abbr, main), child: _VersionName(v)),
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
        child: _Pill(label: main, color: k.text, loading: loading),
      );
    });
  }
}

/// Dual: show one or more other versions on the same slide, stacked or side by side.
class _DualButton extends StatelessWidget {
  const _DualButton();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Obx(() {
      final main = p.bible.value?.translation ?? 'KJV';
      final parallel = [for (final o in p.parallelBibles) o.translation];
      final layout = p.parallelLayout.value;
      final versions = p.bibleVersions.toList();
      bool same(String a, String b) => a.toUpperCase() == b.toUpperCase();
      return PopupMenuButton<String>(
        tooltip: parallel.isEmpty ? 'Dual: show a second version with $main' : 'Showing $main + ${parallel.join(' + ')}',
        color: k.panel,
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
          PopupMenuItem<String>(enabled: false, child: Text('Show with $main', style: TextStyle(color: k.muted, fontSize: 12))),
          for (final v in versions)
            if (!same(v.abbr, main))
              CheckedPopupMenuItem<String>(value: v.abbr, checked: parallel.any((a) => same(a, v.abbr)), child: _VersionName(v)),
          if (versions.length < 2)
            const PopupMenuItem<String>(
              value: '+add',
              child: Row(children: [Icon(Icons.add_rounded, size: 18), SizedBox(width: 8), Text('Add a Bible version…')]),
            ),
          const PopupMenuDivider(),
          CheckedPopupMenuItem<String>(value: '+stacked', checked: layout != 'columns', child: const Text('One under another')),
          CheckedPopupMenuItem<String>(value: '+columns', checked: layout == 'columns', child: const Text('Side by side')),
          if (parallel.isNotEmpty) ...[
            const PopupMenuDivider(),
            PopupMenuItem<String>(value: '+none', child: Text('Show only $main')),
          ],
        ],
        child: IgnorePointer(
          child: ToolIcon(
            icon: layout == 'columns' ? Icons.view_column_outlined : Icons.view_agenda_outlined,
            label: parallel.isEmpty ? null : '${parallel.length + 1}',
            tooltip: '',
            on: parallel.isNotEmpty,
            onTap: () {},
          ),
        ),
      );
    });
  }
}

/// Scripture themes: pick one for every verse, or open Theme Studio.
class _ThemeButton extends StatelessWidget {
  const _ThemeButton();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Obx(() {
      final current = p.scriptureThemeId.value;
      final themes = p.themes.toList();
      return PopupMenuButton<int>(
        tooltip: 'Scripture theme',
        color: k.panel,
        onSelected: (id) {
          if (id == -1) {
            ThemeEditor.open(context);
          } else {
            p.setDefaultTheme(ScheduleKind.scripture, id);
          }
        },
        itemBuilder: (_) => [
          for (final t in themes)
            if (t.id != null) CheckedPopupMenuItem<int>(value: t.id!, checked: t.id == current, child: Text(t.name)),
          const PopupMenuDivider(),
          const PopupMenuItem<int>(
            value: -1,
            child: Row(children: [Icon(Icons.palette_outlined, size: 18), SizedBox(width: 8), Text('Theme Studio…')]),
          ),
        ],
        child: const IgnorePointer(child: ToolIcon(icon: Icons.palette_outlined, tooltip: '', onTap: _noop)),
      );
    });
  }
}

void _noop() {}

class _VersionTab extends StatelessWidget {
  const _VersionTab({required this.abbr, required this.name, required this.selected, required this.onTap});

  final String abbr;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Tooltip(
      message: name,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? k.brand : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: selected ? k.brand : k.edge),
          ),
          child: Text(abbr, style: TextStyle(color: selected ? k.onBrand : k.text, fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ),
    );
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
  const _Pill({required this.label, required this.color, this.loading = false});

  final String label;
  final Color color;
  final bool loading;
  IconData? get icon => null;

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
