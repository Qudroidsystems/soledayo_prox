import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/presenter.dart';
import '../core/fonts.dart';
import '../data/slide_design.dart';
import 'media_store.dart';
import 'presentation_import.dart';

/// Draws designed slides. The same drawing is used in the editor and for the pictures the screens
/// show, so what the operator designs is exactly what the church sees.
class SlidePainter {
  SlidePainter._();

  static const double w = 1920, h = 1080;

  /// Draws [s] in slide pixels (1920 × 1080) on [c]. [images] holds the pictures already loaded.
  static void paint(Canvas c, SlideDesign s, Map<String, ui.Image> images) {
    const full = Rect.fromLTWH(0, 0, w, h);
    c.save();
    c.clipRect(full);
    // Background.
    final bgImage = s.bg == 'image' ? images[s.bgImage] : null;
    if (bgImage != null) {
      _cover(c, bgImage, full);
      if (s.dim > 0) c.drawRect(full, Paint()..color = Colors.black.withValues(alpha: s.dim.clamp(0.0, 0.9)));
    } else if (s.bg == 'solid') {
      c.drawRect(full, Paint()..color = Color(s.c1));
    } else {
      c.drawRect(
        full,
        Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(w, h), [Color(s.c1), Color(s.c2)]),
      );
    }
    for (final l in s.layers) {
      _layer(c, l, images);
    }
    c.restore();
  }

  static void _cover(Canvas c, ui.Image img, Rect into) {
    final iw = img.width.toDouble(), ih = img.height.toDouble();
    final scale = (into.width / iw) > (into.height / ih) ? into.width / iw : into.height / ih;
    final sw = into.width / scale, sh = into.height / scale;
    final src = Rect.fromLTWH((iw - sw) / 2, (ih - sh) / 2, sw, sh);
    c.drawImageRect(img, src, into, Paint()..filterQuality = FilterQuality.high);
  }

  static void _layer(Canvas c, SlideLayer l, Map<String, ui.Image> images) {
    final r = Rect.fromLTWH(l.x, l.y, l.w < 1 ? 1 : l.w, l.h < 1 ? 1 : l.h);
    final fade = l.opacity < 1;
    if (fade) c.saveLayer(r.inflate(60), Paint()..color = Colors.black.withValues(alpha: l.opacity.clamp(0.0, 1.0)));
    final rr = RRect.fromRectAndRadius(r, Radius.circular(l.radius.clamp(0, r.shortestSide / 2)));
    switch (l.kind) {
      case 'ellipse':
        if (l.fill != 0) c.drawOval(r, Paint()..color = Color(l.fill));
        if (l.stroke != 0 && l.strokeWidth > 0) {
          c.drawOval(r.deflate(l.strokeWidth / 2), Paint()
            ..color = Color(l.stroke)
            ..style = PaintingStyle.stroke
            ..strokeWidth = l.strokeWidth);
        }
      case 'image':
        final img = images[l.image];
        c.save();
        c.clipRRect(rr);
        if (img != null) {
          _cover(c, img, r);
        } else {
          c.drawRect(r, Paint()..color = const Color(0x33FFFFFF));
        }
        c.restore();
        _border(c, l, rr);
      default: // 'rect' and the box behind words
        if (l.fill != 0) c.drawRRect(rr, Paint()..color = Color(l.fill));
        _border(c, l, rr);
        if (l.isText) _words(c, l, r);
    }
    if (fade) c.restore();
  }

  static void _border(Canvas c, SlideLayer l, RRect rr) {
    if (l.stroke == 0 || l.strokeWidth <= 0) return;
    c.drawRRect(rr.deflate(l.strokeWidth / 2), Paint()
      ..color = Color(l.stroke)
      ..style = PaintingStyle.stroke
      ..strokeWidth = l.strokeWidth);
  }

  static TextStyle style(SlideLayer l) => AppFonts.style(
        l.font,
        TextStyle(
          fontSize: l.size,
          fontWeight: l.bold ? FontWeight.w700 : FontWeight.w400,
          fontStyle: l.italic ? FontStyle.italic : FontStyle.normal,
          color: Color(l.color),
          height: l.lineHeight,
          shadows: l.shadow ? const [Shadow(color: Color(0xAA000000), blurRadius: 18, offset: Offset(0, 4))] : null,
        ),
      );

  static void _words(Canvas c, SlideLayer l, Rect r) {
    if (l.text.trim().isEmpty) return;
    final pad = l.fill != 0 ? 28.0 : 0.0;
    final tp = TextPainter(
      text: TextSpan(text: l.text, style: style(l)),
      textDirection: TextDirection.ltr,
      textAlign: switch (l.align) { 'left' => TextAlign.left, 'right' => TextAlign.right, _ => TextAlign.center },
    )..layout(minWidth: r.width - 2 * pad, maxWidth: r.width - 2 * pad);
    final dy = switch (l.valign) {
      'top' => pad,
      'bottom' => r.height - pad - tp.height,
      _ => (r.height - tp.height) / 2,
    };
    c.save();
    c.clipRect(r.inflate(40));
    tp.paint(c, Offset(r.left + pad, r.top + dy));
    c.restore();
  }

  // ------------------------------------------------------------------ pictures

  static final Map<String, ui.Image> _cache = {};

  /// Every picture [slides] use, loaded (from the cache when already loaded).
  static Future<Map<String, ui.Image>> loadImages(Iterable<SlideDesign> slides) async {
    final names = <String>{
      for (final s in slides) ...[
        if (s.bg == 'image' && s.bgImage.isNotEmpty) s.bgImage,
        for (final l in s.layers)
          if (l.kind == 'image' && l.image.isNotEmpty) l.image,
      ],
    };
    final out = <String, ui.Image>{};
    for (final n in names) {
      final img = _cache[n] ?? await _load(n);
      if (img != null) {
        _cache[n] = img;
        out[n] = img;
      }
    }
    return out;
  }

  static Future<ui.Image?> _load(String name) async {
    try {
      final f = MediaStore.fileOf(name);
      if (!await f.exists()) return null;
      final codec = await ui.instantiateImageCodec(await f.readAsBytes(), targetWidth: 1920);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }

  /// Waits for the fonts [slides] use, so the pictures are not drawn in a stand-in font.
  static Future<void> loadFonts(Iterable<SlideDesign> slides) async {
    for (final s in slides) {
      for (final l in s.layers) {
        if (l.isText) style(l);
      }
    }
    try {
      await GoogleFonts.pendingFonts().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Offline: the font shows as soon as it can; Poppins is always there.
    }
  }

  /// [s] as a 1920 × 1080 PNG.
  static Future<Uint8List> render(SlideDesign s, Map<String, ui.Image> images) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec, const Rect.fromLTWH(0, 0, w, h));
    paint(c, s, images);
    final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data!.buffer.asUint8List();
  }
}

/// Designed decks in the media folder: the slide pictures (like an imported presentation, so they show
/// on every screen, browser page and NDI the same way), meta.json, and design.json to edit them again.
class DeckStore {
  DeckStore._();

  static const source = 'Designed in SoleXpro';

  static File _designFile(String folder) => File(MediaStore.pathOf('$folder/design.json'));

  static bool isDesigned(Presentation p) => _designFile(p.folder).existsSync();

  static Future<DeckDesign?> load(Presentation p) async {
    try {
      final f = _designFile(p.folder);
      if (!await f.exists()) return null;
      return DeckDesign.fromJson(Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map));
    } catch (_) {
      return null;
    }
  }

  /// Seconds each page of [folder] waits before the next comes by itself (0 = by hand), and whether it loops.
  static final Map<String, (List<int>, bool)> _timing = {};

  /// A deck's design changed (copied from another laptop): read its timing again.
  static void forget(String folder) => _timing.remove(folder);

  static (List<int>, bool)? timing(String folder) {
    if (_timing.containsKey(folder)) return _timing[folder];
    try {
      final f = _designFile(folder);
      if (!f.existsSync()) {
        _timing[folder] = (const <int>[], false);
        return _timing[folder];
      }
      final d = DeckDesign.fromJson(Map<String, dynamic>.from(jsonDecode(f.readAsStringSync()) as Map));
      _timing[folder] = ([for (final s in d.slides) s.advance], d.loop);
    } catch (_) {
      _timing[folder] = (const <int>[], false);
    }
    return _timing[folder];
  }

  /// Draws every slide and saves the deck; [into] is the folder of the deck being changed (null = new).
  static Future<Presentation> save(DeckDesign deck, {String? into, void Function(String)? progress}) async {
    await MediaStore.init();
    final folder = into ?? await MediaStore.newPresentationFolder();
    await Directory(MediaStore.pathOf(folder)).create(recursive: true);
    // Pictures already on the screens keep their old names until replaced: new names each save.
    final old = <String>[];
    try {
      await for (final e in Directory(MediaStore.pathOf(folder)).list()) {
        final n = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (e is File && n.startsWith('slide-') && n.endsWith('.png')) old.add(e.path);
      }
    } catch (_) {}
    progress?.call('Loading fonts and pictures…');
    await SlidePainter.loadFonts(deck.slides);
    final images = await SlidePainter.loadImages(deck.slides);
    final stamp = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final pages = <String>[];
    for (var i = 0; i < deck.slides.length; i++) {
      progress?.call('Drawing slide ${i + 1} of ${deck.slides.length}…');
      final png = await SlidePainter.render(deck.slides[i], images);
      final rel = '$folder/slide-$stamp-${(i + 1).toString().padLeft(3, '0')}.png';
      await File(MediaStore.pathOf(rel)).writeAsBytes(png, flush: true);
      pages.add(rel);
    }
    final title = deck.title.trim().isEmpty ? 'Slides' : deck.title.trim();
    final p = Presentation(folder: folder, title: title, pages: pages, source: source, added: DateTime.now());
    await File(MediaStore.pathOf('$folder/meta.json')).writeAsString(jsonEncode(p.toJson()));
    await _designFile(folder).writeAsString(jsonEncode(deck.toJson()));
    _timing[folder] = ([for (final s in deck.slides) s.advance], deck.loop);
    for (final f in old) {
      try {
        await File(f).delete();
      } catch (_) {}
    }
    return p;
  }

  /// A designed deck's first slide as a picture, for "Duplicate".
  static Future<Presentation> duplicate(Presentation p) async {
    final d = await load(p);
    if (d == null) throw Exception('Only slides designed in SoleXpro can be copied here.');
    return save(d..title = '${d.title} (copy)');
  }
}

/// Designed slides with a time move on by themselves while they are live (and can loop). The operator
/// can still move on by hand; black, logo and cleared words pause it.
class SlideAutoAdvance extends GetxService {
  static SlideAutoAdvance get to => Get.isRegistered<SlideAutoAdvance>() ? Get.find() : Get.put(SlideAutoAdvance(), permanent: true);

  Timer? _timer;
  String _key = '';
  Worker? _worker;

  /// Seconds left on the live slide (0 = not counting), for the operator.
  final RxInt left = 0.obs;
  Timer? _tick;

  SlideAutoAdvance watch() {
    _worker?.dispose();
    _worker = ever<int>(Presenter.to.version, (_) => _check());
    return this;
  }

  void _stop() {
    _timer?.cancel();
    _tick?.cancel();
    _timer = null;
    left.value = 0;
  }

  void _check() {
    final p = Presenter.to;
    final s = p.currentSlide;
    final paused = p.black.value || p.logo.value || p.clearText.value;
    final media = s?.media ?? '';
    final key = '${p.liveItem.value?.id}|${p.liveSlide.value}|$paused';
    if (key == _key) return;
    _key = key;
    _stop();
    if (s == null || paused || !media.startsWith('pres_') || !media.contains('/')) return;
    final t = DeckStore.timing(media.substring(0, media.indexOf('/')));
    if (t == null) return;
    final (secs, loop) = t;
    final i = p.liveSlide.value;
    if (i < 0 || i >= secs.length || secs[i] <= 0) return;
    final last = i >= p.liveSlides.length - 1;
    if (last && !loop) return;
    final item = p.liveItem.value?.id;
    left.value = secs[i];
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left.value > 0) left.value--;
    });
    _timer = Timer(Duration(seconds: secs[i]), () {
      _tick?.cancel();
      left.value = 0;
      if (p.liveItem.value?.id != item || p.liveSlide.value != i) return;
      last ? p.gotoLiveSlide(0) : p.gotoLiveSlide(i + 1);
    });
  }

  @override
  void onClose() {
    _stop();
    _worker?.dispose();
    super.onClose();
  }
}
