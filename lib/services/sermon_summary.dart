import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../controllers/presenter.dart';
import 'connect_hub.dart';
import 'service_log.dart';
import 'verse_listener.dart';

/// A sermon recap: what the AI help wrote from the transcript, with every scripture actually shown.
class SermonRecap {
  SermonRecap({
    required this.service,
    required this.date,
    required this.title,
    required this.summary,
    required this.points,
    required this.scriptures,
    required this.songs,
    this.aiScriptures = const [],
  });

  final String service;
  final DateTime date;
  final String title;
  final String summary;
  final List<String> points;

  /// Scriptures shown on the screens: (reference, words).
  final List<(String, String)> scriptures;

  /// Scriptures the AI heard mentioned that were not put on the screens.
  final List<String> aiScriptures;
  final List<String> songs;

  Map<String, dynamic> toJson() => {
        'service': service,
        'date': date.millisecondsSinceEpoch,
        'title': title,
        'summary': summary,
        'points': points,
        'scriptures': [for (final (r, t) in scriptures) {'ref': r, 'text': t}],
        'ai': aiScriptures,
        'songs': songs,
      };

  factory SermonRecap.fromJson(Map<String, dynamic> j) => SermonRecap(
        service: '${j['service'] ?? ''}',
        date: DateTime.fromMillisecondsSinceEpoch((j['date'] as num?)?.toInt() ?? 0),
        title: '${j['title'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        points: [for (final x in (j['points'] as List? ?? const [])) '$x'],
        scriptures: [for (final x in (j['scriptures'] as List? ?? const [])) ('${(x as Map)['ref']}', '${x['text'] ?? ''}')],
        aiScriptures: [for (final x in (j['ai'] as List? ?? const [])) '$x'],
        songs: [for (final x in (j['songs'] as List? ?? const [])) '$x'],
      );

  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  String get day => '${date.day} ${_months[date.month - 1]} ${date.year}';

  /// The full recap as plain text (to copy, email or post on the church site).
  String get text => [
        title.isEmpty ? service : title,
        '$service · $day',
        '',
        if (summary.isNotEmpty) ...[summary, ''],
        if (points.isNotEmpty) ...['Key points', for (final p in points) '• $p', ''],
        if (scriptures.isNotEmpty) ...['Scriptures', for (final (r, t) in scriptures) ...[r, if (t.isNotEmpty) t, ''], ''],
        if (aiScriptures.isNotEmpty) ...['Also mentioned: ${aiScriptures.join(', ')}', ''],
        if (songs.isNotEmpty) 'Songs: ${songs.join(', ')}',
      ].join('\n').trim();

  /// The recap in Markdown (for a website, a blog or notes apps).
  String get markdown => [
        '# ${title.isEmpty ? service : title}',
        '',
        '*$service · $day*',
        '',
        if (summary.isNotEmpty) ...[summary, ''],
        if (points.isNotEmpty) ...['## Key points', '', for (final p in points) '- $p', ''],
        if (scriptures.isNotEmpty) ...[
          '## Scriptures',
          '',
          for (final (r, t) in scriptures) ...['**$r**', '', if (t.isNotEmpty) ...[for (final l in t.split('\n')) '> $l', ''], ''],
        ],
        if (aiScriptures.isNotEmpty) ...['Also mentioned: ${aiScriptures.join(', ')}', ''],
        if (songs.isNotEmpty) '**Songs:** ${songs.join(', ')}',
      ].join('\n').trim();

  /// The recap as a document Word opens (and Google Docs, Pages and LibreOffice): saved as .doc.
  String get wordHtml {
    String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('\n', '<br>');
    return '''<html xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:w="urn:schemas-microsoft-com:office:word"><head><meta charset="utf-8">
<title>${esc(title.isEmpty ? service : title)}</title>
<style>body{font-family:Calibri,Arial,sans-serif;font-size:12pt;line-height:1.4}h1{font-size:20pt;margin-bottom:2pt}h2{font-size:14pt;margin-top:16pt}.sub{color:#666}blockquote{margin:4pt 0 10pt 18pt;color:#333}</style></head><body>
<h1>${esc(title.isEmpty ? service : title)}</h1>
<p class="sub">${esc(service)} · ${esc(day)}</p>
${summary.isEmpty ? '' : '<p>${esc(summary)}</p>'}
${points.isEmpty ? '' : '<h2>Key points</h2><ul>${points.map((p) => '<li>${esc(p)}</li>').join()}</ul>'}
${scriptures.isEmpty ? '' : '<h2>Scriptures</h2>${scriptures.map((s) => '<p><b>${esc(s.$1)}</b></p>${s.$2.isEmpty ? '' : '<blockquote>${esc(s.$2)}</blockquote>'}').join()}'}
${aiScriptures.isEmpty ? '' : '<p>Also mentioned: ${esc(aiScriptures.join(', '))}</p>'}
${songs.isEmpty ? '' : '<p><b>Songs:</b> ${esc(songs.join(', '))}</p>'}
</body></html>''';
  }

  /// A short version for WhatsApp, Instagram or Facebook.
  String get post => [
        '🙏 ${title.isEmpty ? service : title}',
        if (summary.isNotEmpty) summary.split(RegExp(r'(?<=[.!?])\s+')).take(2).join(' '),
        if (points.isNotEmpty) ...['', for (final p in points.take(3)) '✅ $p'],
        if (scriptures.isNotEmpty) ...['', '📖 ${scriptures.map((s) => s.$1).take(6).join(' · ')}'],
      ].join('\n').trim();
}

/// After the service: a summary of the sermon from the live transcript (AI help on the church server),
/// with every scripture used, ready to share. Recent recaps are kept on this computer.
class SermonSummary extends GetxService {
  static SermonSummary get to => Get.isRegistered<SermonSummary>() ? Get.find() : Get.put(SermonSummary(), permanent: true);

  static final _box = GetStorage();

  final RxList<SermonRecap> recaps = <SermonRecap>[].obs;
  final RxBool busy = false.obs;
  final RxString error = ''.obs;

  SermonSummary watch() {
    for (final x in (_box.read<List>('sermon_recaps') ?? const [])) {
      try {
        recaps.add(SermonRecap.fromJson(Map<String, dynamic>.from(x as Map)));
      } catch (_) {}
    }
    // When listening stops after a sermon, say the recap can be made.
    if (Get.isRegistered<VerseListener>()) {
      ever(VerseListener.to.listening, (bool on) {
        if (!on && VerseListener.to.transcript.length > 3000) {
          Presenter.to.say('The sermon summary is ready to make: Tools › Sermon summary');
        }
      });
    }
    return this;
  }

  bool get canUseAi => Get.isRegistered<ConnectHub>() && ConnectHub.to.active;

  /// Makes the recap of this service. Without the AI help (or without a transcript) it still lists the
  /// scriptures and songs, with the operator's own notes as the summary.
  Future<SermonRecap?> make({String notes = ''}) async {
    busy.value = true;
    error.value = '';
    try {
      final log = ServiceLog.to;
      final transcript = Get.isRegistered<VerseListener>() ? VerseListener.to.transcript : '';
      var title = '', summary = notes.trim();
      var points = <String>[];
      var ai = <String>[];
      if (transcript.length > 400 && canUseAi) {
        final text = transcript.length > 59000 ? transcript.substring(transcript.length - 59000) : transcript;
        final (t, s, p, sc) = await ConnectHub.to.summary(notes.trim().isEmpty ? text : 'Operator notes: ${notes.trim()}\n\n$text');
        title = t;
        summary = s;
        points = p;
        ai = sc;
      }
      final shown = [for (final s in log.scriptures) (s.ref, s.verses.join('\n'))];
      String norm(String r) => r.toLowerCase().replaceAll(RegExp(r'\s+'), '');
      final shownKeys = {for (final s in shown) norm(s.$1)};
      final recap = SermonRecap(
        service: Presenter.to.serviceName.value,
        date: log.entries.isEmpty ? DateTime.now() : log.started.value,
        title: title,
        summary: summary,
        points: points,
        scriptures: shown,
        aiScriptures: [for (final a in ai) if (!shownKeys.any((k) => k.startsWith(norm(a)) || norm(a).startsWith(k))) a],
        songs: log.songs,
      );
      recaps.insert(0, recap);
      if (recaps.length > 20) recaps.removeRange(20, recaps.length);
      await _box.write('sermon_recaps', [for (final r in recaps) r.toJson()]);
      return recap;
    } catch (e) {
      error.value = e.toString().replaceFirst('Exception: ', '');
      return null;
    } finally {
      busy.value = false;
    }
  }

  void remove(SermonRecap r) {
    recaps.remove(r);
    _box.write('sermon_recaps', [for (final r in recaps) r.toJson()]);
  }

  static String _plain(String s) => s
      .replaceAll(RegExp('[‘’]'), "'")
      .replaceAll(RegExp('[“”]'), '"')
      .replaceAll(RegExp('[–—]'), '-')
      .replaceAll('…', '...')
      .replaceAll(RegExp(r'[^\x00-\xFF]'), '');

  /// The recap as a PDF handout: indigo heading, orange rules, points and scriptures.
  static Future<Uint8List> pdf(SermonRecap r) async {
    const brand = PdfColor.fromInt(0xFF4B57D6);
    const accent = PdfColor.fromInt(0xFFF0610F);
    final doc = pw.Document(title: r.title.isEmpty ? r.service : r.title, creator: 'SoleXpro');
    pw.Widget heading(String t) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
          child: pw.Row(children: [
            pw.Container(width: 4, height: 12, color: accent),
            pw.SizedBox(width: 6),
            pw.Text(t.toUpperCase(), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: brand, letterSpacing: 1)),
          ]),
        );
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(48, 44, 48, 52),
      footer: (c) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('SoleXpro', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
        pw.Text('${c.pageNumber} / ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ]),
      build: (c) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(16),
          decoration: pw.BoxDecoration(
            gradient: const pw.LinearGradient(colors: [brand, PdfColor.fromInt(0xFF8A96FF)]),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(_plain(r.title.isEmpty ? r.service : r.title), style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
            pw.SizedBox(height: 4),
            pw.Text(_plain('${r.service} · ${r.day}'), style: const pw.TextStyle(fontSize: 10, color: PdfColors.white)),
          ]),
        ),
        if (r.summary.isNotEmpty) ...[heading('Summary'), pw.Text(_plain(r.summary), style: const pw.TextStyle(fontSize: 11, lineSpacing: 3))],
        if (r.points.isNotEmpty) ...[
          heading('Key points'),
          for (final p in r.points) pw.Bullet(text: _plain(p), style: const pw.TextStyle(fontSize: 11), bulletColor: accent),
        ],
        if (r.scriptures.isNotEmpty) ...[
          heading('Scriptures'),
          for (final (ref, t) in r.scriptures)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(_plain(ref), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: brand)),
                if (t.isNotEmpty) pw.Text(_plain(t), style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 2)),
              ]),
            ),
        ],
        if (r.aiScriptures.isNotEmpty) pw.Text(_plain('Also mentioned: ${r.aiScriptures.join(', ')}'), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
        if (r.songs.isNotEmpty) ...[heading('Songs'), pw.Text(_plain(r.songs.join(' · ')), style: const pw.TextStyle(fontSize: 10.5))],
      ],
    ));
    return doc.save();
  }
}
