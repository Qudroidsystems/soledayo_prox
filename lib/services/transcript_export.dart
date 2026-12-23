import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'verse_listener.dart';

/// The live transcript as a text file or a PDF document.
class TranscriptExport {
  TranscriptExport._();

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  static String day(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  static String longDay(DateTime t) => '${t.day} ${_months[t.month - 1]} ${t.year}';

  /// "SoleXpro Transcript 2026-12-09 1030.pdf"
  static String fileName(DateTime t, String ext) => 'SoleXpro Transcript ${day(t)} ${_two(t.hour)}${_two(t.minute)}.$ext';

  /// The PDF's built-in font has no curly quotes or long dashes.
  static String _plain(String s) => s
      .replaceAll(RegExp('[\u2018\u2019]'), "'")
      .replaceAll(RegExp('[\u201C\u201D]'), '"')
      .replaceAll(RegExp('[\u2013\u2014]'), '-')
      .replaceAll('\u2026', '...')
      .replaceAll(RegExp(r'[^\x00-\xFF]'), '');

  static String text(List<TranscriptLine> lines, {String title = 'Transcript'}) {
    final when = lines.isEmpty ? DateTime.now() : lines.first.at;
    return [
      '$title · ${longDay(when)}',
      '',
      for (final l in lines) '[${clock(l.at)}] ${l.text}',
    ].join('\n');
  }

  static Future<Uint8List> pdf(List<TranscriptLine> lines, {String title = 'Transcript', String subtitle = ''}) async {
    final doc = pw.Document(title: title, creator: 'SoleXpro');
    final when = lines.isEmpty ? DateTime.now() : lines.first.at;
    final words = lines.fold<int>(0, (a, l) => a + l.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length);
    final span = lines.length < 2 ? Duration.zero : lines.last.at.difference(lines.first.at);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(48, 48, 48, 56),
        header: (c) => c.pageNumber == 1
            ? pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text(title, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 4),
                pw.Text(
                  [if (subtitle.isNotEmpty) subtitle, longDay(when), '${lines.length} lines', '$words words', if (span > Duration.zero) '${span.inMinutes} min'].join('  ·  '),
                  style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                ),
                pw.SizedBox(height: 10),
                pw.Divider(color: PdfColors.grey400, thickness: 0.5),
                pw.SizedBox(height: 8),
              ])
            : pw.SizedBox(),
        footer: (c) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('SoleXpro', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          pw.Text('${c.pageNumber} / ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
        ]),
        build: (c) => [
          for (final l in lines)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.SizedBox(width: 52, child: pw.Text(clock(l.at), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600))),
                pw.Expanded(child: pw.Text(_plain(l.text), style: const pw.TextStyle(fontSize: 11, lineSpacing: 2))),
              ]),
            ),
        ],
      ),
    );
    return doc.save();
  }
}
