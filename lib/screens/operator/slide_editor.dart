import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/models.dart';
import '../../data/slide_design.dart';
import '../../services/file_chooser.dart';
import '../../services/media_store.dart';
import '../../services/output_history.dart';
import '../../services/presentation_import.dart';
import '../../services/slide_deck.dart';
import '../../widgets/common.dart';

/// The slide editor: design announcement, sermon and event slides inside SoleXpro.
///
///  - Slides on the left (drag to reorder, ⋯ to copy or delete, + for a new one from a layout).
///  - The slide in the middle: click to choose a layer, drag to move it, drag a corner to resize;
///    it snaps to the middle of the slide. Arrows nudge (Shift: further), Delete removes,
///    ⌘D / Ctrl+D copies, ⌘Z / Ctrl+Z undoes.
///  - The inspector on the right: the slide's background and timing, and the chosen layer's words,
///    font, size, colours, box, border, corners and see-through.
/// Save draws each slide as a 1920 × 1080 picture, so it looks the same on every screen.
class SlideEditor extends StatefulWidget {
  const SlideEditor({super.key, required this.deck, this.folder});

  final DeckDesign deck;

  /// The deck's folder when changing one that was saved before.
  final String? folder;

  /// A new deck, or [edit] (a deck designed here before).
  static Future<void> open(BuildContext context, {Presentation? edit}) async {
    if (!Presenter.to.may('slides.design', 'designing slides')) return;
    DeckDesign deck;
    String? folder;
    if (edit != null) {
      final d = await DeckStore.load(edit);
      if (d == null) {
        Presenter.to.say('Only slides designed in SoleXpro can be edited here.');
        return;
      }
      deck = d..title = edit.title;
      folder = edit.folder;
    } else {
      deck = DeckDesign(title: 'New slides', slides: [SlideDesign.templates().first.$2.copy()]);
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(PageRouteBuilder<void>(
      pageBuilder: (_, _, _) => SlideEditor(deck: deck, folder: folder),
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: ScaleTransition(scale: Tween(begin: 0.98, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
      ),
    ));
  }

  @override
  State<SlideEditor> createState() => _SlideEditorState();
}

class _SlideEditorState extends State<SlideEditor> {
  late DeckDesign deck = widget.deck;
  late String? folder = widget.folder;
  int cur = 0;
  String? selId;
  Map<String, ui.Image> images = {};
  int rev = 0;
  bool dirty = false;
  String? saving;

  final List<String> _undo = [];
  final List<String> _redo = [];

  late final _title = TextEditingController(text: deck.title);
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  final _keys = FocusNode();
  String? _textEditing; // the layer whose words are being typed (one undo step per layer)

  // Moving and resizing.
  bool _moving = false;
  bool _guideV = false, _guideH = false;

  SlideDesign get slide => deck.slides[cur.clamp(0, deck.slides.length - 1)];
  SlideLayer? get sel => slide.layers.where((l) => l.id == selId).firstOrNull;

  @override
  void initState() {
    super.initState();
    _loadImages();
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    _textFocus.dispose();
    _keys.dispose();
    super.dispose();
  }

  Future<void> _loadImages() async {
    final m = await SlidePainter.loadImages(deck.slides);
    await SlidePainter.loadFonts(deck.slides);
    if (!mounted) return;
    setState(() {
      images = m;
      rev++;
    });
  }

  // ------------------------------------------------------------------ changes and undo

  /// Call before a change: keeps the deck as it was for Undo.
  void _record() {
    _undo.add(jsonEncode(deck.toJson()));
    if (_undo.length > 80) _undo.removeAt(0);
    _redo.clear();
    dirty = true;
  }

  void _changed() => setState(() => rev++);

  void _restore(String json) {
    deck = DeckDesign.fromJson(Map<String, dynamic>.from(jsonDecode(json) as Map));
    cur = cur.clamp(0, deck.slides.length - 1);
    if (sel == null) selId = null;
    _text.text = sel?.text ?? '';
    _textEditing = null;
    _changed();
  }

  void _undoOnce() {
    if (_undo.isEmpty) return;
    _redo.add(jsonEncode(deck.toJson()));
    _restore(_undo.removeLast());
  }

  void _redoOnce() {
    if (_redo.isEmpty) return;
    _undo.add(jsonEncode(deck.toJson()));
    _restore(_redo.removeLast());
  }

  void _select(String? id) {
    if (id == selId) return;
    selId = id;
    _textEditing = null;
    _text.text = sel?.text ?? '';
    _changed();
  }

  // ------------------------------------------------------------------ slides

  void _addSlide(SlideDesign s) {
    _record();
    deck.slides.insert(cur + 1, s.copy());
    cur++;
    _select(null);
    _loadImages();
  }

  void _duplicateSlide(int i) {
    _record();
    deck.slides.insert(i + 1, deck.slides[i].copy());
    cur = i + 1;
    _changed();
  }

  void _deleteSlide(int i) {
    if (deck.slides.length <= 1) return;
    _record();
    deck.slides.removeAt(i);
    cur = cur.clamp(0, deck.slides.length - 1);
    _select(null);
    _changed();
  }

  // ------------------------------------------------------------------ layers

  void _addLayer(String kind, {String image = ''}) {
    _record();
    final id = DeckDesign.newId();
    final l = switch (kind) {
      'text' => SlideLayer(id: id, kind: 'text', x: 260, y: 440, w: 1400, h: 200, text: 'Your words here', size: 80, bold: true),
      'rect' => SlideLayer(id: id, kind: 'rect', x: 560, y: 340, w: 800, h: 400, fill: 0x80000000, radius: 24),
      'ellipse' => SlideLayer(id: id, kind: 'ellipse', x: 760, y: 340, w: 400, h: 400, fill: 0xFFFFC14D),
      _ => SlideLayer(id: id, kind: 'image', x: 560, y: 240, w: 800, h: 600, image: image, radius: 16),
    };
    slide.layers.add(l);
    selId = null;
    _select(id);
    if (kind == 'image') _loadImages();
    if (kind == 'text') WidgetsBinding.instance.addPostFrameCallback((_) => _textFocus.requestFocus());
  }

  void _deleteLayer() {
    final l = sel;
    if (l == null) return;
    _record();
    slide.layers.remove(l);
    _select(null);
  }

  void _duplicateLayer() {
    final l = sel;
    if (l == null) return;
    _record();
    final c = l.copy(id: DeckDesign.newId())
      ..x += 40
      ..y += 40;
    slide.layers.add(c);
    _select(c.id);
  }

  void _arrange(int to) {
    final l = sel;
    if (l == null) return;
    _record();
    slide.layers.remove(l);
    if (to < 0) {
      slide.layers.insert(0, l);
    } else {
      slide.layers.add(l);
    }
    _changed();
  }

  /// Changes the chosen layer (one undo step each).
  void _edit(void Function(SlideLayer l) f) {
    final l = sel;
    if (l == null) return;
    _record();
    f(l);
    _changed();
  }

  /// Changes the slide (one undo step each).
  void _editSlide(void Function(SlideDesign s) f) {
    _record();
    f(slide);
    _changed();
  }

  // ------------------------------------------------------------------ keys

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx != null && (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null)) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final mod = hw.isMetaPressed || hw.isControlPressed;
    final k = e.logicalKey;
    if (mod && k == LogicalKeyboardKey.keyZ) {
      hw.isShiftPressed ? _redoOnce() : _undoOnce();
      return KeyEventResult.handled;
    }
    if (mod && k == LogicalKeyboardKey.keyD) {
      _duplicateLayer();
      return KeyEventResult.handled;
    }
    if (mod && k == LogicalKeyboardKey.keyS) {
      _save();
      return KeyEventResult.handled;
    }
    final l = sel;
    if (l == null) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) {
      _deleteLayer();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      _select(null);
      return KeyEventResult.handled;
    }
    final step = hw.isShiftPressed ? 20.0 : 4.0;
    final (dx, dy) = switch (k) {
      LogicalKeyboardKey.arrowLeft => (-step, 0.0),
      LogicalKeyboardKey.arrowRight => (step, 0.0),
      LogicalKeyboardKey.arrowUp => (0.0, -step),
      LogicalKeyboardKey.arrowDown => (0.0, step),
      _ => (0.0, 0.0),
    };
    if (dx == 0 && dy == 0) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _record();
    l.x += dx;
    l.y += dy;
    _changed();
    return KeyEventResult.handled;
  }

  // ------------------------------------------------------------------ moving and resizing on the slide

  SlideLayer? _hit(Offset slidePoint) {
    for (final l in slide.layers.reversed) {
      if (Rect.fromLTWH(l.x, l.y, l.w, l.h).contains(slidePoint)) return l;
    }
    return null;
  }

  void _move(SlideLayer l, Offset delta) {
    l.x += delta.dx;
    l.y += delta.dy;
    // Snap the middle of the layer to the middle of the slide.
    const snap = 14.0;
    final cx = l.x + l.w / 2, cy = l.y + l.h / 2;
    _guideV = (cx - SlidePainter.w / 2).abs() < snap;
    _guideH = (cy - SlidePainter.h / 2).abs() < snap;
    if (_guideV) l.x = SlidePainter.w / 2 - l.w / 2;
    if (_guideH) l.y = SlidePainter.h / 2 - l.h / 2;
  }

  /// Resizing from a corner: [cx], [cy] say which (-1 left/top, 1 right/bottom).
  void _resize(SlideLayer l, Offset d, int cx, int cy) {
    const min = 30.0;
    if (cx < 0) {
      final nw = (l.w - d.dx).clamp(min, 4000.0);
      l.x += l.w - nw;
      l.w = nw;
    } else {
      l.w = (l.w + d.dx).clamp(min, 4000.0);
    }
    if (cy < 0) {
      final nh = (l.h - d.dy).clamp(min, 4000.0);
      l.y += l.h - nh;
      l.h = nh;
    } else {
      l.h = (l.h + d.dy).clamp(min, 4000.0);
    }
  }

  // ------------------------------------------------------------------ saving

  Future<void> _save() async {
    if (saving != null) return;
    deck.title = _title.text.trim().isEmpty ? 'Slides' : _title.text.trim();
    setState(() => saving = 'Saving…');
    try {
      final pres = await DeckStore.save(deck, into: folder, progress: (m) {
        if (mounted) setState(() => saving = m);
      });
      folder = pres.folder;
      dirty = false;
      final p = Presenter.to;
      await p.refreshMedia();
      _relink(pres);
      p.say('Saved: ${pres.title} (${pres.pages.length} slide${pres.pages.length == 1 ? '' : 's'})');
    } catch (e) {
      Presenter.to.say('Could not save the slides: $e');
    } finally {
      if (mounted) setState(() => saving = null);
    }
  }

  /// The schedule, the slide grid and the screens get the new pictures of a deck saved again.
  void _relink(Presentation pres) {
    final p = Presenter.to;
    final fresh = ScheduleItem.presentation(name: pres.title, pages: pres.pages);
    bool ours(ScheduleItem? it) =>
        it != null && it.kind == ScheduleKind.presentation && it.slides.isNotEmpty && it.slides.first.media.startsWith('${pres.folder}/');
    ScheduleItem swap(ScheduleItem it) => it.copyWith(title: pres.title, subtitle: fresh.subtitle, slides: fresh.slides);
    var touched = false;
    for (var i = 0; i < p.schedule.length; i++) {
      if (ours(p.schedule[i])) {
        p.schedule[i] = swap(p.schedule[i]);
        touched = true;
      }
    }
    final showing = p.showing.value;
    if (ours(showing)) {
      p.showing.value = swap(showing!);
    } else if (folder != null && widget.folder == null) {
      p.showPresentation(pres); // a new deck: show it in the slide grid
    }
    final live = p.liveItem.value;
    if (ours(live)) {
      p.liveItem.value = swap(live!);
      p.liveSlides.assignAll(fresh.slides);
      if (p.liveSlide.value >= fresh.slides.length) p.liveSlide.value = fresh.slides.length - 1;
    }
    touched ? p.scheduleChanged() : p.publish();
  }

  Future<void> _close() async {
    if (dirty && !await confirm(context, 'Close without saving?', 'The changes to these slides will be lost.', yes: 'Close', danger: true)) return;
    if (mounted) Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------ pictures

  Future<String?> _pickPicture() async {
    final p = Presenter.to;
    final k = Cockpit.of(context);
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) {
          final pics = p.media.where((m) => !m.isVideo).toList();
          return AlertDialog(
            backgroundColor: k.panel,
            title: Text('Choose a picture', style: TextStyle(color: k.text)),
            content: SizedBox(
              width: 680,
              height: 440,
              child: pics.isEmpty
                  ? Center(child: Text('No pictures in the media library yet.', style: TextStyle(color: k.muted)))
                  : GridView.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 160, childAspectRatio: 16 / 10, mainAxisSpacing: 8, crossAxisSpacing: 8),
                      itemCount: pics.length,
                      itemBuilder: (_, i) => InkWell(
                        onTap: () => Navigator.pop(d, pics[i].file),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.file(MediaStore.fileOf(pics[i].file), fit: BoxFit.cover, cacheWidth: 320, errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black26)),
                        ),
                      ),
                    ),
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('From this computer…'),
                onPressed: () async {
                  final paths = await FileChooser.pickPaths(extensions: MediaStore.imageExtensions, prompt: 'Choose pictures for the slides');
                  if (paths.isEmpty) return;
                  final added = await p.importMediaFiles(paths);
                  if (added.isNotEmpty && d.mounted) Navigator.pop(d, added.first.file);
                },
              ),
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            ],
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ building

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: k.bg,
          body: SafeArea(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _topBar(k),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(width: 210, child: _slideList(k)),
                  VerticalDivider(width: 1, color: k.edge),
                  Expanded(child: _stage(k)),
                  VerticalDivider(width: 1, color: k.edge),
                  SizedBox(width: 330, child: _inspector(k)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _topBar(Cockpit k) {
    Widget tool(String label, IconData icon, VoidCallback? onTap, {String? tip}) => Tooltip(
          message: tip ?? label,
          child: TextButton.icon(onPressed: onTap, icon: Icon(icon, size: 18), label: Text(label)),
        );
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: k.panel, border: Border(bottom: BorderSide(color: k.edge))),
      child: Row(children: [
        IconButton(tooltip: 'Close', onPressed: _close, icon: Icon(Icons.close_rounded, color: k.text)),
        const SizedBox(width: 6),
        SizedBox(
          width: 300,
          child: TextField(
            controller: _title,
            style: TextStyle(color: k.text, fontSize: 15, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Name of these slides'),
            onChanged: (_) => dirty = true,
          ),
        ),
        const Spacer(),
        tool('Text', Icons.title_rounded, () => _addLayer('text'), tip: 'Add words'),
        tool('Box', Icons.crop_square_rounded, () => _addLayer('rect'), tip: 'Add a box (behind words: send it back)'),
        tool('Circle', Icons.circle_outlined, () => _addLayer('ellipse')),
        tool('Picture', Icons.image_outlined, () async {
          final f = await _pickPicture();
          if (f != null) _addLayer('image', image: f);
        }),
        const SizedBox(width: 8),
        IconButton(tooltip: 'Undo (${_mod}Z)', onPressed: _undo.isEmpty ? null : _undoOnce, icon: const Icon(Icons.undo_rounded)),
        IconButton(tooltip: 'Redo (${_mod}Shift+Z)', onPressed: _redo.isEmpty ? null : _redoOnce, icon: const Icon(Icons.redo_rounded)),
        const SizedBox(width: 8),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: saving != null
              ? Row(key: const ValueKey('saving'), mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: k.brand)),
                  const SizedBox(width: 8),
                  Text(saving!, style: TextStyle(color: k.muted, fontSize: 12)),
                ])
              : FilledButton.icon(
                  key: const ValueKey('save'),
                  onPressed: _save,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(dirty || folder == null ? 'Save' : 'Saved'),
                ),
        ),
      ]),
    );
  }

  static String get _mod => OutputHistory.mod;

  // ------------------------------------------------------------------ slide list

  Widget _slideList(Cockpit k) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ReorderableListView.builder(
          padding: const EdgeInsets.all(10),
          buildDefaultDragHandles: false,
          itemCount: deck.slides.length,
          onReorder: (a, b) {
            _record();
            final s = deck.slides.removeAt(a);
            final to = b > a ? b - 1 : b;
            deck.slides.insert(to, s);
            cur = to;
            _changed();
          },
          itemBuilder: (_, i) => ReorderableDragStartListener(
            key: ObjectKey(deck.slides[i]),
            index: i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GestureDetector(
                onTap: () {
                  cur = i;
                  _select(null);
                },
                onSecondaryTapUp: (d) => _slideMenu(i, d.globalPosition),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 18, child: Text('${i + 1}', style: TextStyle(color: k.muted, fontSize: 11))),
                  Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: i == cur ? k.brand : k.edge, width: i == cur ? 2 : 1),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Stack(fit: StackFit.expand, children: [
                            CustomPaint(painter: _DesignPainter(deck.slides[i], images, rev)),
                            if (deck.slides[i].advance > 0)
                              Positioned(
                                right: 4,
                                bottom: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(3)),
                                  child: Text('${deck.slides[i].advance}s', style: const TextStyle(color: Colors.white, fontSize: 9)),
                                ),
                              ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(10),
        child: PopupMenuButton<int>(
          tooltip: 'Add a slide',
          onSelected: (i) => _addSlide(SlideDesign.templates()[i].$2),
          itemBuilder: (_) => [
            for (final (i, (name, _)) in SlideDesign.templates().indexed) PopupMenuItem(value: i, child: Text(name)),
          ],
          child: Container(
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.all(color: k.edge), borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_rounded, size: 18, color: k.text), const SizedBox(width: 6), Text('Slide', style: TextStyle(color: k.text))]),
          ),
        ),
      ),
    ]);
  }

  Future<void> _slideMenu(int i, Offset at) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        const PopupMenuItem(value: 'copy', child: Text('Duplicate')),
        PopupMenuItem(value: 'delete', enabled: deck.slides.length > 1, child: const Text('Delete')),
      ],
    );
    if (choice == 'copy') _duplicateSlide(i);
    if (choice == 'delete') _deleteSlide(i);
  }

  // ------------------------------------------------------------------ the slide

  Widget _stage(Cockpit k) {
    return Container(
      color: Color.lerp(k.bg, Colors.black, 0.25),
      padding: const EdgeInsets.all(28),
      child: LayoutBuilder(builder: (_, box) {
        var w = box.maxWidth, h = w * 9 / 16;
        if (h > box.maxHeight) {
          h = box.maxHeight;
          w = h * 16 / 9;
        }
        final scale = w / SlidePainter.w;
        final l = sel;
        Offset toSlide(Offset local) => local / scale;
        return Center(
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 8))]),
                  child: CustomPaint(painter: _DesignPainter(slide, images, rev)),
                ),
              ),
              // Click to choose, drag to move.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _select(_hit(toSlide(d.localPosition))?.id),
                  onDoubleTapDown: (d) {
                    final hit = _hit(toSlide(d.localPosition));
                    if (hit != null && hit.isText) {
                      _select(hit.id);
                      _textFocus.requestFocus();
                    }
                  },
                  onDoubleTap: () {},
                  onPanStart: (d) {
                    final hit = _hit(toSlide(d.localPosition));
                    _select(hit?.id);
                    if (hit != null) {
                      _record();
                      _moving = true;
                    }
                  },
                  onPanUpdate: (d) {
                    final m = sel;
                    if (!_moving || m == null) return;
                    _move(m, d.delta / scale);
                    _changed();
                  },
                  onPanEnd: (_) => setState(() {
                    _moving = false;
                    _guideV = _guideH = false;
                  }),
                ),
              ),
              if (_guideV) Positioned(left: w / 2 - 0.5, top: 0, bottom: 0, child: Container(width: 1, color: k.accent)),
              if (_guideH) Positioned(top: h / 2 - 0.5, left: 0, right: 0, child: Container(height: 1, color: k.accent)),
              if (l != null) ...[
                Positioned(
                  left: l.x * scale,
                  top: l.y * scale,
                  width: l.w * scale,
                  height: l.h * scale,
                  child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: k.brand, width: 1.5)))),
                ),
                for (final (cx, cy) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)])
                  Positioned(
                    left: (cx < 0 ? l.x : l.x + l.w) * scale - 7,
                    top: (cy < 0 ? l.y : l.y + l.h) * scale - 7,
                    child: MouseRegion(
                      cursor: cx == cy ? SystemMouseCursors.resizeUpLeftDownRight : SystemMouseCursors.resizeUpRightDownLeft,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) => _record(),
                        onPanUpdate: (d) {
                          _resize(l, d.delta / scale, cx, cy);
                          _changed();
                        },
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: k.brand, width: 2), borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                    ),
                  ),
              ],
            ]),
          ),
        );
      }),
    );
  }

  // ------------------------------------------------------------------ inspector

  Widget _inspector(Cockpit k) {
    final s = slide;
    final l = sel;
    Widget head(String t) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(t.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
        );
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text(t, style: TextStyle(color: k.text, fontSize: 12)));

    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      if (l != null) ...[
        head(switch (l.kind) { 'text' => 'Words', 'image' => 'Picture', 'ellipse' => 'Circle', _ => 'Box' }),
        if (l.isText) ...[
          TextField(
            controller: _text,
            focusNode: _textFocus,
            maxLines: 5,
            minLines: 2,
            style: TextStyle(color: k.text),
            decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), hintText: 'Type the words'),
            onChanged: (v) {
              if (_textEditing != l.id) {
                _record();
                _textEditing = l.id;
              }
              l.text = v;
              _changed();
            },
          ),
          label('Font'),
          DropdownButton<String>(
            isExpanded: true,
            value: AppFonts.all.contains(l.font) ? l.font : 'Poppins',
            items: [for (final f in AppFonts.all) DropdownMenuItem(value: f, child: Text(f, style: AppFonts.style(f, const TextStyle(fontSize: 14))))],
            onChanged: (f) => _edit((x) => x.font = f ?? 'Poppins'),
          ),
          label('Size · ${l.size.round()}'),
          _slider(l.size, 16, 260, (v) => l.size = v),
          Wrap(spacing: 4, runSpacing: 4, children: [
            _toggle(k, Icons.format_bold_rounded, l.bold, 'Bold', () => _edit((x) => x.bold = !x.bold)),
            _toggle(k, Icons.format_italic_rounded, l.italic, 'Italic', () => _edit((x) => x.italic = !x.italic)),
            _toggle(k, Icons.blur_on_rounded, l.shadow, 'Shadow behind the words', () => _edit((x) => x.shadow = !x.shadow)),
            const SizedBox(width: 8),
            for (final (a, icon) in const [('left', Icons.format_align_left_rounded), ('center', Icons.format_align_center_rounded), ('right', Icons.format_align_right_rounded)])
              _toggle(k, icon, l.align == a, 'Align $a', () => _edit((x) => x.align = a)),
            const SizedBox(width: 8),
            for (final (a, icon) in const [('top', Icons.vertical_align_top_rounded), ('middle', Icons.vertical_align_center_rounded), ('bottom', Icons.vertical_align_bottom_rounded)])
              _toggle(k, icon, l.valign == a, 'Place at the $a', () => _edit((x) => x.valign = a)),
          ]),
          label('Line spacing · ${l.lineHeight.toStringAsFixed(1)}'),
          _slider(l.lineHeight, 0.8, 2.0, (v) => l.lineHeight = v),
          label('Colour of the words'),
          _Swatches(value: l.color, onPick: (c) => _edit((x) => x.color = c)),
          label('Box behind the words'),
          _Swatches(value: l.fill, allowNone: true, onPick: (c) => _edit((x) => x.fill = c)),
        ],
        if (l.kind == 'image') ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.image_search_rounded, size: 18),
            label: const Text('Change picture…'),
            onPressed: () async {
              final f = await _pickPicture();
              if (f == null) return;
              _edit((x) => x.image = f);
              _loadImages();
            },
          ),
        ],
        if (l.kind == 'rect' || l.kind == 'ellipse') ...[
          label('Fill'),
          _Swatches(value: l.fill, allowNone: true, onPick: (c) => _edit((x) => x.fill = c)),
        ],
        if (l.kind != 'ellipse') ...[
          label('Rounded corners · ${l.radius.round()}'),
          _slider(l.radius, 0, 200, (v) => l.radius = v),
        ],
        label('Border · ${l.strokeWidth.round()}'),
        _slider(l.strokeWidth, 0, 30, (v) => l.strokeWidth = v),
        if (l.strokeWidth > 0) _Swatches(value: l.stroke, onPick: (c) => _edit((x) => x.stroke = c)),
        label('See-through · ${(100 - l.opacity * 100).round()}%'),
        _slider(1 - l.opacity, 0, 0.95, (v) => l.opacity = 1 - v),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _small(k, 'To front', Icons.flip_to_front_rounded, () => _arrange(1)),
          _small(k, 'To back', Icons.flip_to_back_rounded, () => _arrange(-1)),
          _small(k, 'Copy', Icons.copy_rounded, _duplicateLayer),
          _small(k, 'Delete', Icons.delete_outline_rounded, _deleteLayer),
        ]),
      ] else ...[
        head('Slide ${cur + 1}'),
        Text('Click something on the slide to change it, or add words, a box, a circle or a picture from the top.',
            style: TextStyle(color: k.muted, fontSize: 12, height: 1.4)),
      ],
      head('Background'),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'solid', label: Text('Colour')),
          ButtonSegment(value: 'gradient', label: Text('Blend')),
          ButtonSegment(value: 'image', label: Text('Picture')),
        ],
        selected: {s.bg},
        showSelectedIcon: false,
        onSelectionChanged: (v) async {
          final kind = v.first;
          if (kind == 'image' && s.bgImage.isEmpty) {
            final f = await _pickPicture();
            if (f == null) return;
            _editSlide((x) => x
              ..bg = 'image'
              ..bgImage = f);
            _loadImages();
            return;
          }
          _editSlide((x) => x.bg = kind);
        },
      ),
      if (s.bg == 'image') ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.image_search_rounded, size: 18),
          label: const Text('Change picture…'),
          onPressed: () async {
            final f = await _pickPicture();
            if (f == null) return;
            _editSlide((x) => x.bgImage = f);
            _loadImages();
          },
        ),
        label('Darken · ${(s.dim * 100).round()}%'),
        _slider(s.dim, 0, 0.8, (v) => s.dim = v, slideWide: true),
      ] else ...[
        label(s.bg == 'gradient' ? 'From' : 'Colour'),
        _Swatches(value: s.c1, onPick: (c) => _editSlide((x) => x.c1 = c)),
        if (s.bg == 'gradient') ...[
          label('To'),
          _Swatches(value: s.c2, onPick: (c) => _editSlide((x) => x.c2 = c)),
        ],
      ],
      head('Timing'),
      DropdownButton<int>(
        isExpanded: true,
        value: const [0, 3, 5, 8, 10, 15, 20, 30, 45, 60].contains(s.advance) ? s.advance : 0,
        items: [
          for (final n in const [0, 3, 5, 8, 10, 15, 20, 30, 45, 60])
            DropdownMenuItem(value: n, child: Text(n == 0 ? 'Move on by hand' : 'Next slide after $n seconds')),
        ],
        onChanged: (n) => _editSlide((x) => x.advance = n ?? 0),
      ),
      if (deck.slides.any((x) => x.advance > 0))
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: deck.loop,
          title: Text('Start again after the last slide', style: TextStyle(color: k.text, fontSize: 13)),
          subtitle: Text('For a loop before the service', style: TextStyle(color: k.muted, fontSize: 11)),
          onChanged: (v) {
            _record();
            deck.loop = v;
            _changed();
          },
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.timer_outlined, size: 18),
        label: const Text('Same timing for every slide'),
        onPressed: () {
          _record();
          for (final x in deck.slides) {
            x.advance = s.advance;
          }
          _changed();
        },
      ),
      head('Notes for the operator'),
      TextFormField(
        key: ValueKey('notes-${identityHashCode(s)}'),
        initialValue: s.notes,
        maxLines: 3,
        style: TextStyle(color: k.text, fontSize: 13),
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), hintText: 'Not shown on the screens'),
        onChanged: (v) {
          s.notes = v;
          dirty = true;
        },
      ),
    ]);
  }

  /// A slider for the chosen layer (or the slide): one undo step per drag.
  Widget _slider(double value, double min, double max, void Function(double v) set, {bool slideWide = false}) => Slider(
        value: value.clamp(min, max),
        min: min,
        max: max,
        onChangeStart: (_) => _record(),
        onChanged: (v) {
          set(v);
          _changed();
        },
      );

  Widget _toggle(Cockpit k, IconData icon, bool on, String tip, VoidCallback onTap) => Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(color: on ? k.brand.withValues(alpha: 0.2) : Colors.transparent, borderRadius: BorderRadius.circular(6), border: Border.all(color: on ? k.brand : k.edge)),
            child: Icon(icon, size: 18, color: on ? k.brand : k.text),
          ),
        ),
      );

  Widget _small(Cockpit k, String label, IconData icon, VoidCallback onTap) =>
      OutlinedButton.icon(onPressed: onTap, icon: Icon(icon, size: 16), label: Text(label, style: const TextStyle(fontSize: 12)));
}

/// Draws a designed slide scaled to the space it is given.
class _DesignPainter extends CustomPainter {
  _DesignPainter(this.slide, this.images, this.rev);

  final SlideDesign slide;
  final Map<String, ui.Image> images;
  final int rev;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / SlidePainter.w, size.height / SlidePainter.h);
    SlidePainter.paint(canvas, slide, images);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DesignPainter old) => old.rev != rev || old.slide != slide || old.images != images;
}

/// Colour choices: a row of swatches and a box for a colour code.
class _Swatches extends StatelessWidget {
  const _Swatches({required this.value, required this.onPick, this.allowNone = false});

  final int value;
  final ValueChanged<int> onPick;
  final bool allowNone;

  static const colors = <int>[
    0xFFFFFFFF, 0xFFE5E7EB, 0xFF9CA3AF, 0xFF374151, 0xFF000000,
    0xFFFFC14D, 0xFFFF8A3D, 0xFFEF4444, 0xFFF72585, 0xFF8E5CF7,
    0xFF4B2C83, 0xFF1B1F4B, 0xFF2563EB, 0xFF5CC8FF, 0xFF0F766E,
    0xFF22C55E, 0xFF5A3A1A, 0x59000000, 0x99000000, 0x59FFFFFF,
  ];

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Widget dot(int c, {Widget? child}) => GestureDetector(
          onTap: () => onPick(c),
          child: Container(
            width: 24,
            height: 24,
            margin: const EdgeInsets.only(right: 5, bottom: 5),
            decoration: BoxDecoration(
              color: Color(c),
              shape: BoxShape.circle,
              border: Border.all(color: value == c ? k.brand : k.edge, width: value == c ? 2.5 : 1),
            ),
            child: child,
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(children: [
        if (allowNone) dot(0, child: Icon(Icons.block_rounded, size: 14, color: k.muted)),
        for (final c in colors) dot(c),
      ]),
      SizedBox(
        width: 140,
        child: TextFormField(
          key: ValueKey('hex$value'),
          initialValue: value == 0 ? '' : '#${(value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
          style: TextStyle(color: k.text, fontSize: 12),
          decoration: const InputDecoration(isDense: true, hintText: '#RRGGBB'),
          onFieldSubmitted: (v) {
            final hex = v.replaceAll('#', '').trim();
            final n = int.tryParse(hex, radix: 16);
            if (n == null || (hex.length != 6 && hex.length != 8)) return;
            onPick(hex.length == 6 ? 0xFF000000 | n : n);
          },
        ),
      ),
    ]);
  }
}
