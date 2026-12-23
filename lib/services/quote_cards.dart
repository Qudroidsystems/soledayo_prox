import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';

import '../data/models.dart';
import '../controllers/presenter.dart';
import 'card_painter.dart';
import 'media_store.dart';
import 'verse_listener.dart';

/// Picture sizes for quote cards.
enum QuoteFormat {
  square('Square post', 1080, 1080),
  story('Story / status', 1080, 1920),
  wide('Screen (16:9)', 1920, 1080);

  const QuoteFormat(this.label, this.w, this.h);
  final String label;
  final double w, h;
}

/// Sermon quote cards: a strong line from the sermon as a branded picture for social media (a square
/// post, a story or WhatsApp status) or for the screens, straight after the service.
class QuoteCards {
  QuoteCards._();

  static final GetStorage _box = GetStorage();

  /// The line under the quote: "Pastor Ade · The Expression Church". Remembered.
  static String get attribution => _box.read<String>('quote_attribution') ?? '';
  static set attribution(String v) => _box.write('quote_attribution', v.trim());

  static const _strong = {
    'god', 'jesus', 'christ', 'lord', 'spirit', 'holy', 'faith', 'grace', 'love', 'hope', 'peace', 'prayer', 'pray', 'heaven', 'kingdom',
    'purpose', 'destiny', 'mercy', 'power', 'word', 'truth', 'life', 'never', 'always', 'every', 'must', 'will', 'cannot', 'can\'t', 'don\'t',
    'stop', 'start', 'remember', 'believe', 'trust', 'joy', 'victory', 'blessed', 'blessing', 'storm', 'season', 'future', 'today',
  };

  /// The lines of today's sermon most likely to make a good card: 7–28 words, strong words, few fillers.
  static List<String> suggestions({int max = 8}) {
    final lines = VerseListener.to.lines.map((l) => l.text.trim()).toList();
    final sentences = <String>[];
    for (final l in lines) {
      for (final s in l.split(RegExp(r'(?<=[.!?])\s+'))) {
        final t = s.trim();
        if (t.isNotEmpty) sentences.add(t);
      }
    }
    double score(String s) {
      final words = s.toLowerCase().replaceAll(RegExp(r"[^a-z' ]"), ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (words.length < 7 || words.length > 28) return -1;
      var sc = 0.0;
      for (final w in words) {
        if (_strong.contains(w)) sc += 1.2;
      }
      if (RegExp(r'^(you|your|we|god|jesus|never|don.t|stop|when|if|the)\b', caseSensitive: false).hasMatch(s)) sc += 1;
      if (s.endsWith('!')) sc += 0.8;
      const fillers = ['um', 'uh', 'okay', 'amen', 'hallelujah', 'turn to', 'somebody', 'say', 'shout', 'clap', 'neighbour', 'neighbor', 'please', 'be seated', 'let us', 'let\'s', 'open your bible'];
      for (final f in fillers) {
        if (s.toLowerCase().contains(f)) sc -= 1.5;
      }
      sc -= (words.length - 16).abs() * 0.08; // around 16 words reads best
      return sc;
    }

    final seen = <String>{};
    final scored = [
      for (final s in sentences)
        if (seen.add(s.toLowerCase()) && score(s) > 0) (s, score(s)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final x in scored.take(max)) _tidy(x.$1)];
  }

  /// A capital at the start, and no trailing comma.
  static String _tidy(String s) {
    var t = s.trim().replaceAll(RegExp(r'[,;:]+$'), '');
    if (t.isNotEmpty) t = t[0].toUpperCase() + t.substring(1);
    return t;
  }

  /// Draws the card.
  static Future<Uint8List> render(String quote, {required QuoteFormat format, int scheme = 0, String by = ''}) async {
    final w = format.w, h = format.h;
    final s = CardScheme.at(scheme);
    final rec = ui.PictureRecorder();
    final c = Canvas(rec, Rect.fromLTWH(0, 0, w, h));
    // Background: the scheme's gradient with a soft glow.
    c.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w, h), [s.from, s.to]),
    );
    c.drawCircle(
      Offset(w * 0.85, h * 0.12),
      w * 0.55,
      Paint()..shader = ui.Gradient.radial(Offset(w * 0.85, h * 0.12), w * 0.55, [s.glow.withValues(alpha: 0.35), s.glow.withValues(alpha: 0)]),
    );
    final pad = w * 0.09;
    final textW = w - pad * 2;
    // The big quote mark.
    final mark = TextPainter(
      text: TextSpan(text: '“', style: TextStyle(color: s.accent.withValues(alpha: 0.9), fontSize: w * 0.22, fontWeight: FontWeight.w900, height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    // The quote, as large as fits.
    final maxH = h * (format == QuoteFormat.story ? 0.5 : 0.52);
    var size = w * (format == QuoteFormat.wide ? 0.05 : 0.075);
    late TextPainter body;
    for (var i = 0; i < 30; i++) {
      body = TextPainter(
        text: TextSpan(text: quote.trim(), style: TextStyle(color: Colors.white, fontSize: size, fontWeight: FontWeight.w700, height: 1.25)),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: textW);
      if (body.height <= maxH || size < w * 0.028) break;
      size *= 0.93;
    }
    final byText = by.trim();
    final byP = TextPainter(
      text: TextSpan(text: byText.isEmpty ? '' : '— $byText', style: TextStyle(color: s.accent, fontSize: w * (format == QuoteFormat.wide ? 0.022 : 0.034), fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: textW);
    final block = mark.height * 0.55 + body.height + (byText.isEmpty ? 0 : byP.height + h * 0.035);
    var y = (h - block) / 2;
    mark.paint(c, Offset(pad - w * 0.01, y - mark.height * 0.25));
    y += mark.height * 0.55;
    body.paint(c, Offset(pad, y));
    y += body.height + h * 0.035;
    if (byText.isNotEmpty) byP.paint(c, Offset(pad, y));
    // A thin accent line at the bottom.
    c.drawRect(Rect.fromLTWH(pad, h - h * 0.06, w * 0.12, h * 0.006), Paint()..color = s.accent);
    final img = await rec.endRecording().toImage(w.toInt(), h.toInt());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return png!.buffer.asUint8List();
  }

  /// Saves the card in Pictures › SoleXpro › Quotes. Returns the path.
  static Future<String> savePicture(Uint8List png, String quote, QuoteFormat format) async {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';
    final sep = Platform.pathSeparator;
    final d = Directory('$home${sep}Pictures${sep}SoleXpro${sep}Quotes');
    await d.create(recursive: true);
    final words = quote.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), '').split(' ').where((x) => x.isNotEmpty).take(6).join('-');
    final t = DateTime.now();
    final stamp = '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    final f = File('${d.path}$sep$stamp ${words.isEmpty ? 'quote' : words} ${format.name}.png');
    await f.writeAsBytes(png, flush: true);
    return f.path;
  }

  /// Puts the card on the screens (the 16:9 version).
  static Future<void> showLive(String quote, {int scheme = 0, String by = ''}) async {
    final png = await render(quote, format: QuoteFormat.wide, scheme: scheme, by: by);
    await MediaStore.init();
    final rel = 'cards/quote_${DateTime.now().millisecondsSinceEpoch}.png';
    final f = MediaStore.fileOf(rel);
    await f.parent.create(recursive: true);
    await f.writeAsBytes(png, flush: true);
    await CardPainter.tidy('quote', keep: rel);
    Presenter.to.goLive(ScheduleItem.media(name: 'Quote', file: rel, type: 'image'), 0);
  }
}
