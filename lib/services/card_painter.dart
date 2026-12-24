import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:qr/qr.dart' as qr;

import 'media_store.dart';

/// A colour scheme for the cards: two gradient colours, a glow and an accent for labels.
class CardScheme {
  const CardScheme(this.name, this.from, this.to, this.glow, this.accent);

  final String name;
  final Color from;
  final Color to;
  final Color glow;
  final Color accent;

  static const all = <CardScheme>[
    CardScheme('Indigo night', Color(0xFF151A3D), Color(0xFF3B2A8C), Color(0xFF6C7BFF), Color(0xFFFFB15C)),
    CardScheme('Sunset', Color(0xFF3A1240), Color(0xFFE0582A), Color(0xFFFF8A3D), Color(0xFFFFE08A)),
    CardScheme('Emerald', Color(0xFF062A2A), Color(0xFF0E7C66), Color(0xFF34C38F), Color(0xFFFFD66B)),
    CardScheme('Royal gold', Color(0xFF0D1730), Color(0xFF1E3A6E), Color(0xFFE2B254), Color(0xFFF5CF7A)),
    CardScheme('Berry', Color(0xFF2B0B2E), Color(0xFF8E2C6F), Color(0xFFE85D9E), Color(0xFFFFC2E0)),
    CardScheme('Ocean', Color(0xFF07243A), Color(0xFF1069A8), Color(0xFF4FC3F7), Color(0xFFB8F0FF)),
  ];

  static CardScheme at(int i) => all[i.abs() % all.length];
}

/// What goes on a card (an announcement, a birthday slide, the giving slide).
class CardSpec {
  const CardSpec({
    this.kicker = '',
    required this.title,
    this.body = '',
    this.scheme = 0,
    this.picture = '',
    this.qrData = '',
    this.qrCaption = '',
    this.rows = const [],
    this.footer = '',
    this.full = false,
  });

  /// [picture] is a finished graphic (from SoleXpro Social, a designer): shown as it is, full screen.
  final bool full;

  /// Small label above the title: "ANNOUNCEMENT", "HAPPY BIRTHDAY", "GIVING".
  final String kicker;
  final String title;
  final String body;
  final int scheme;

  /// A picture from the media library (file name), shown on the right.
  final String picture;

  /// A QR code shown on the right (a payment link, a website).
  final String qrData;
  final String qrCaption;

  /// Label / value lines, for bank details: ("Bank", "GTBank"), ("Account", "0123456789").
  final List<(String, String)> rows;
  final String footer;
}

/// Draws cards as 1920×1080 pictures, so they look the same on every screen, browser page and NDI,
/// and saves them in the media folder (under cards/, not listed with the other pictures).
class CardPainter {
  CardPainter._();

  static const double w = 1920, h = 1080;

  /// Draws [spec] and saves it as cards/[name].png. Returns the media name ("cards/….png").
  static Future<String> save(CardSpec spec, String name) async {
    if (spec.full && spec.picture.isNotEmpty) return spec.picture;
    final bytes = await render(spec);
    await MediaStore.init();
    final clean = name.replaceAll(RegExp(r'[^\w\-]'), '_');
    final rel = 'cards/${clean}_${DateTime.now().millisecondsSinceEpoch}.png';
    final f = MediaStore.fileOf(rel);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
    return rel;
  }

  /// Removes cards made earlier for [name] (all but [keep]).
  static Future<void> tidy(String name, {String keep = ''}) async {
    try {
      final clean = name.replaceAll(RegExp(r'[^\w\-]'), '_');
      final d = Directory(MediaStore.pathOf('cards'));
      if (!await d.exists()) return;
      await for (final e in d.list()) {
        final n = e.uri.pathSegments.last;
        if (e is File && n.startsWith('${clean}_') && 'cards/$n' != keep) await e.delete();
      }
    } catch (_) {}
  }

  static Future<Uint8List> render(CardSpec spec) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec, const Rect.fromLTWH(0, 0, w, h));
    final s = CardScheme.at(spec.scheme);
    _background(c, s);

    ui.Image? pic;
    if (spec.picture.isNotEmpty) pic = await _load(MediaStore.pathOf(spec.picture));
    final side = pic != null || spec.qrData.isNotEmpty;
    final textW = side ? 1000.0 : 1560.0;
    const left = 150.0;
    var y = 200.0;

    if (spec.kicker.isNotEmpty) {
      final k = _text(spec.kicker.toUpperCase(), 34, FontWeight.w700, s.accent, textW, spacing: 6);
      // A soft pill behind the label.
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left - 22, y - 12, k.width + 44, k.height + 24), const Radius.circular(40)),
        Paint()..color = s.accent.withValues(alpha: 0.14),
      );
      k.paint(c, Offset(left, y));
      y += k.height + 60;
    }

    // Room kept at the bottom for the bank details and the footer line, so they are never cut off.
    // Several accounts ("Tithes", "Building fund"): side by side, one column each.
    final groups = <List<(String, String)>>[];
    for (final r in spec.rows) {
      if (r.$1.isEmpty || groups.isEmpty) groups.add([]);
      groups.last.add(r);
    }
    final columns = groups.length > 1;
    final rowH = spec.rows.isEmpty ? 0.0 : (columns ? 56.0 : 70.0);
    final panelH = columns ? groups.map((g) => g.length).reduce(math.max) * rowH + 40 : spec.rows.length * rowH + 30;
    final reserve = (spec.rows.isEmpty ? 0 : panelH) + (spec.footer.isNotEmpty ? 90 : 0) + 30;
    var titleSize = spec.rows.isEmpty ? 110.0 : 84.0;
    TextPainter t;
    do {
      t = _text(spec.title, titleSize, FontWeight.w700, Colors.white, textW, height: 1.08, maxLines: 4);
      titleSize -= 8;
    } while ((t.didExceedMaxLines || t.height > (spec.rows.isEmpty ? 440 : 220)) && titleSize > 48);
    t.paint(c, Offset(left, y));
    y += t.height + 30;

    // An accent bar under the title.
    c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(left, y, 140, 10), const Radius.circular(5)),
      Paint()..shader = ui.Gradient.linear(Offset(left, y), Offset(left + 140, y), [s.accent, s.glow]),
    );
    y += 50;

    if (spec.body.isNotEmpty) {
      var bodySize = spec.rows.isEmpty ? 50.0 : 38.0;
      TextPainter b;
      do {
        b = _text(spec.body, bodySize, FontWeight.w400, Colors.white.withValues(alpha: 0.88), textW, height: 1.35, maxLines: 9);
        bodySize -= 3;
      } while ((b.didExceedMaxLines || y + b.height > h - 70 - reserve) && bodySize > 24);
      b.paint(c, Offset(left, y));
      y += b.height + 40;
    }

    if (spec.rows.isNotEmpty) {
      // A soft panel behind the bank details.
      final top = math.max(y, h - reserve - 10 - (spec.footer.isNotEmpty ? 0 : 60));
      y = top + 22;
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left - 28, top, textW + 40, panelH), const Radius.circular(26)),
        Paint()..color = Colors.white.withValues(alpha: 0.07),
      );
      if (columns) {
        final colW = (textW - 20) / groups.length;
        for (var gi = 0; gi < groups.length; gi++) {
          var cy = y;
          final x = left + gi * (colW + 20);
          for (final r in groups[gi]) {
            final heading = r.$1.isEmpty;
            final number = r.$1.toLowerCase().contains('number');
            final v = _text(r.$2, heading ? 30 : (number ? 42 : 32), FontWeight.w700, heading ? s.accent : Colors.white, colW - 10, maxLines: 1);
            v.paint(c, Offset(x, cy + (rowH - v.height) / 2));
            cy += rowH;
          }
        }
      }
      for (final r in columns ? const <(String, String)>[] : spec.rows) {
        final heading = r.$1.isEmpty; // an account's own name ("Building fund")
        final l = _text(r.$1.toUpperCase(), 24, FontWeight.w600, s.accent, 320, spacing: 3);
        final v = _text(r.$2, heading ? 34 : 46, FontWeight.w700, heading ? s.accent : Colors.white, textW - 340, maxLines: 1);
        if (!heading) l.paint(c, Offset(left, y + (v.height - l.height) / 2));
        v.paint(c, Offset(heading ? left : left + 330, y));
        y += rowH;
      }
    }

    if (spec.footer.isNotEmpty) {
      final f = _text(spec.footer, 30, FontWeight.w500, Colors.white.withValues(alpha: 0.6), textW);
      f.paint(c, Offset(left, h - 110));
    }

    if (spec.qrData.isNotEmpty) {
      _qr(c, spec.qrData, spec.qrCaption, s);
    } else if (pic != null) {
      _picture(c, pic, s);
    }

    final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }

  static void _background(Canvas c, CardScheme s) {
    const r = Rect.fromLTWH(0, 0, w, h);
    c.drawRect(r, Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(w, h), [s.from, s.to]));
    // Two soft glows and a few faint rings, for depth.
    c.drawCircle(const Offset(w * 0.86, h * 0.12), 620,
        Paint()..shader = ui.Gradient.radial(const Offset(w * 0.86, h * 0.12), 620, [s.glow.withValues(alpha: 0.45), s.glow.withValues(alpha: 0)]));
    c.drawCircle(const Offset(w * 0.08, h * 0.98), 520,
        Paint()..shader = ui.Gradient.radial(const Offset(w * 0.08, h * 0.98), 520, [s.accent.withValues(alpha: 0.22), s.accent.withValues(alpha: 0)]));
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: 0.05);
    for (var i = 1; i <= 4; i++) {
      c.drawCircle(const Offset(w * 0.9, h * 0.9), 160.0 * i, ring);
    }
  }

  static void _picture(Canvas c, ui.Image pic, CardScheme s) {
    const box = Rect.fromLTWH(1210, 150, 580, 780);
    final rr = RRect.fromRectAndRadius(box, const Radius.circular(36));
    c.drawRRect(rr.shift(const Offset(0, 18)), Paint()..color = Colors.black.withValues(alpha: 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30));
    c.save();
    c.clipRRect(rr);
    // Cover: fill the box, crop the rest.
    final src = Size(pic.width.toDouble(), pic.height.toDouble());
    final scale = math.max(box.width / src.width, box.height / src.height);
    final sw = box.width / scale, sh = box.height / scale;
    final from = Rect.fromLTWH((src.width - sw) / 2, (src.height - sh) / 2, sw, sh);
    c.drawImageRect(pic, from, box, Paint()..filterQuality = FilterQuality.high);
    c.restore();
    c.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = Colors.white.withValues(alpha: 0.25));
  }

  static void _qr(Canvas c, String data, String caption, CardScheme s) {
    qr.QrImage? img;
    try {
      img = qr.QrImage(qr.QrCode.fromData(data: data, errorCorrectLevel: qr.QrErrorCorrectLevel.M));
    } catch (_) {
      return;
    }
    const size = 560.0;
    const box = Rect.fromLTWH(1220, 200, size, size);
    final rr = RRect.fromRectAndRadius(box.inflate(36), const Radius.circular(44));
    c.drawRRect(rr.shift(const Offset(0, 20)), Paint()..color = Colors.black.withValues(alpha: 0.35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30));
    c.drawRRect(rr, Paint()..color = Colors.white);
    final n = img.moduleCount;
    final cell = size / n;
    final dark = Paint()..color = s.from;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (img.isDark(y, x)) c.drawRect(Rect.fromLTWH(box.left + x * cell, box.top + y * cell, cell + 0.6, cell + 0.6), dark);
      }
    }
    if (caption.isNotEmpty) {
      final t = _text(caption, 34, FontWeight.w600, Colors.white, size + 72, align: TextAlign.center, maxLines: 2);
      t.paint(c, Offset(box.left - 36 + (size + 72 - t.width) / 2, box.bottom + 70));
    }
  }

  static TextPainter _text(String text, double size, FontWeight weight, Color color, double width,
      {double height = 1.2, int? maxLines, double spacing = 0, TextAlign align = TextAlign.left}) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontFamily: 'Poppins', fontSize: size, fontWeight: weight, color: color, height: height, letterSpacing: spacing)),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    );
    tp.layout(maxWidth: width);
    return tp;
  }

  static Future<ui.Image?> _load(String path) async {
    try {
      if (path.isEmpty || !await File(path).exists()) return null;
      final codec = await ui.instantiateImageCodec(await File(path).readAsBytes(), targetWidth: 1200);
      return (await codec.getNextFrame()).image;
    } catch (_) {
      return null;
    }
  }
}
