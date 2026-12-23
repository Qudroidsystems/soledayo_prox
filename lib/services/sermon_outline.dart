import 'dart:convert';
import 'dart:io';

import '../core/os_open.dart';
import '../data/bible.dart';

/// One part of the sermon: a point (or the introduction before the first point), its lines, and
/// the Bible passages named in it.
class OutlineSection {
  OutlineSection(this.heading, {this.numbered = false});

  String heading;

  /// The pastor numbered it ("1.", "Point two").
  final bool numbered;
  final List<OutlineLine> lines = [];

  /// Passages named in the heading itself.
  final List<BibleRef> headingRefs = [];
}

/// One line under a point, with the passages it names. [refOnly]: the line is just a reference
/// ("John 3:16"), so it needs no slide of its own — the verses are the slide.
class OutlineLine {
  OutlineLine(this.text, this.refs, {this.refOnly = false});

  final String text;
  final List<BibleRef> refs;
  final bool refOnly;
}

/// A sermon outline read from the pastor's notes (Word, PDF, plain text, a WhatsApp message), with no
/// internet: the title, the points in order, and every scripture named.
class SermonOutline {
  SermonOutline(this.title, this.sections);

  final String title;
  final List<OutlineSection> sections;

  List<BibleRef> get refs => [
        for (final s in sections) ...[...s.headingRefs, for (final l in s.lines) ...l.refs],
      ];

  bool get isEmpty => sections.every((s) => s.heading.isEmpty && s.lines.isEmpty);

  // ------------------------------------------------------------------ reading files

  static const extensions = ['docx', 'doc', 'rtf', 'odt', 'pages', 'pdf', 'txt', 'md', 'text'];

  /// The notes in [path] as plain text. Word headings come back as "## Heading", the title as
  /// "Title: …", list items as "• …", so the outline keeps the pastor's structure.
  /// Throws a message the operator can act on when the file can't be read here.
  static Future<String> readFile(String path) async {
    final ext = path.split('.').last.toLowerCase();
    switch (ext) {
      case 'txt':
      case 'md':
      case 'text':
        return utf8.decode(await File(path).readAsBytes(), allowMalformed: true);
      case 'docx':
        final r = await Process.run(Platform.isWindows ? 'tar.exe' : 'tar', ['-xOf', path, 'word/document.xml'], stdoutEncoding: utf8);
        final xml = '${r.stdout}';
        if (r.exitCode != 0 || !xml.contains('<w:body')) throw 'Could not open this Word file. Open it, copy all the text and paste it here.';
        return fromDocx(xml);
      case 'pdf':
        if (Platform.isMacOS) {
          // PDFKit, built into macOS, through a short script.
          const script = r'''function run(argv) {
  ObjC.import('PDFKit');
  var d = $.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(argv[0]));
  if (d.isNil()) return '';
  var s = d.string;
  return s.isNil() ? '' : s.js;
}''';
          final r = await Process.run('/usr/bin/osascript', ['-l', 'JavaScript', '-e', script, path], stdoutEncoding: utf8);
          final text = '${r.stdout}'.trim();
          if (text.isEmpty) throw 'This PDF has no text in it (it may be a scanned page). Copy the notes as text and paste them here.';
          return text;
        }
        final tool = await OsOpen.findTool('pdftotext', also: [r'C:\Program Files\poppler\Library\bin\pdftotext.exe']);
        if (tool == null) throw 'Reading PDFs on Windows needs pdftotext (winget install poppler). Or open the PDF, copy all the text and paste it here.';
        final r = await Process.run(tool, ['-enc', 'UTF-8', path, '-'], stdoutEncoding: utf8);
        final text = '${r.stdout}'.trim();
        if (r.exitCode != 0 || text.isEmpty) throw 'This PDF has no text in it (it may be a scanned page). Copy the notes as text and paste them here.';
        return text;
      default: // doc, rtf, odt, pages
        if (Platform.isMacOS) {
          final r = await Process.run('/usr/bin/textutil', ['-convert', 'txt', '-stdout', path], stdoutEncoding: utf8);
          final text = '${r.stdout}'.trim();
          if (r.exitCode != 0 || text.isEmpty) throw 'Could not open this file. Save it as Word (.docx), or copy the text and paste it here.';
          return text;
        }
        throw 'Save it as Word (.docx) or PDF first, or copy the text and paste it here.';
    }
  }

  /// The text of a Word document's body (word/document.xml), keeping headings and lists.
  static String fromDocx(String xml) {
    final out = <String>[];
    for (final p in RegExp(r'<w:p[ >].*?</w:p>', dotAll: true).allMatches(xml)) {
      final para = p.group(0)!;
      final style = RegExp(r'<w:pStyle w:val="([^"]+)"').firstMatch(para)?.group(1)?.toLowerCase() ?? '';
      final runs = RegExp(r'<w:r[ >].*?</w:r>', dotAll: true).allMatches(para).map((m) => m.group(0)!).toList();
      final buf = StringBuffer();
      var allBold = true;
      var anyText = false;
      for (final r in runs) {
        final t = StringBuffer();
        for (final m in RegExp(r'<w:t(?:\s[^>]*)?>([^<]*)</w:t>|<w:tab/>|<w:br/>').allMatches(r)) {
          final s = m.group(0)!;
          t.write(s.startsWith('<w:tab') ? ' ' : s.startsWith('<w:br') ? ' ' : _entities(m.group(1) ?? ''));
        }
        if (t.toString().trim().isEmpty) {
          buf.write(t);
          continue;
        }
        anyText = true;
        final bold = RegExp(r'<w:b/>|<w:b w:val="(?:1|true|on)"/>').hasMatch(r);
        if (!bold) allBold = false;
        buf.write(t);
      }
      final text = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) {
        out.add('');
        continue;
      }
      if (style == 'title') {
        out.add('Title: $text');
      } else if (style.startsWith('heading') || style.startsWith('kop') || (anyText && allBold && text.length <= 80)) {
        out.add('## $text');
      } else if (para.contains('<w:numPr>')) {
        out.add('• $text');
      } else {
        out.add(text);
      }
    }
    return out.join('\n');
  }

  static String _entities(String s) => s
      .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16)))
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  // ------------------------------------------------------------------ finding scriptures

  static final _refRx = RegExp(
    r"\b((?:[1-3](?:st|nd|rd)?|i{1,3})\s?)?(song\s+of\s+(?:solomon|songs)|[a-z]+\.?)\s*(\d{1,3})(?:\s*(?:[:.]|\s+vs?\.?|\s+verses?)\s*(\d{1,3})(?:\s*[-–—]\s*(\d{1,3}))?)?\b",
    caseSensitive: false,
  );

  /// The Bible passages named in [text], with where each was found. "John 3:16", "1 Cor. 13:4-7",
  /// "Ps 23:1", "Romans 8 vs 28", and a whole chapter when the book is written in full ("Psalm 23").
  /// [valid] can check a passage exists in the Bible in use.
  static List<(BibleRef, int, int)> findRefs(String text, {bool Function(BibleRef)? valid}) {
    final out = <(BibleRef, int, int)>[];
    for (final m in _refRx.allMatches(text)) {
      final name = '${m[1] ?? ''}${m[2]!.replaceAll('.', '')}'.trim();
      final verse = m[4];
      final book = verse == null ? BibleBooks.findSpoken(name) : BibleBooks.find(name);
      if (book < 0) continue;
      // "is 5:3" or "am 10:30" are words and times, not Isaiah or Amos.
      if (m[1] == null && m[2]!.replaceAll('.', '').length < 3 && !RegExp(r'^[A-Z]').hasMatch(m[2]!)) continue;
      final chapter = int.parse(m[3]!);
      final from = verse == null ? null : int.parse(verse);
      var to = m[5] == null ? null : int.parse(m[5]!);
      if (from != null && to != null && to < from) to = null;
      if (chapter < 1 || (from != null && from < 1)) continue;
      final ref = BibleRef(book: book, chapter: chapter, from: from, to: to);
      if (valid != null && !valid(ref)) continue;
      out.add((ref, m.start, m.end));
    }
    return out;
  }

  // ------------------------------------------------------------------ the outline

  static final _bullet = RegExp(r'^\s*(?:[•●▪◦‣∙·\-–—*>]+|\(?(?:\d{1,2}|[a-zA-Z]|[ivxIVX]{1,4})[.)])\s+');
  static final _numbered = RegExp(r'^\s*(?:\d{1,2}[.)]|(?:point|key|step|lesson|part|truth|principle)\s+(?:\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten)\b[.:)\-–—]?)\s*',
      caseSensitive: false);
  static final _whatsApp = RegExp(r'^\s*(?:\[\d{1,2}/\d{1,2}/\d{2,4},?\s+\d{1,2}:\d{2}(?::\d{2})?\s*(?:[AaPp][Mm])?\]|\d{1,2}/\d{1,2}/\d{2,4},?\s+\d{1,2}:\d{2}\s*(?:[AaPp][Mm])?\s+-)\s*[^:]{1,40}:\s*');
  static final _parts = RegExp(r'^\s*(introduction|intro|conclusion|application|applications|recap|summary|prayer points?|prayer|altar call|closing|background|outline)\s*:?\s*$', caseSensitive: false);
  static final _label = RegExp(r'^\s*(title|topic|theme|subject|sermon|message|text|scriptures?|bible readings?|readings?|key verses?|memory verse)\s*[:\-–—]\s*', caseSensitive: false);

  /// Reads notes into an outline. Points are found from Word headings ("## …"), numbered lines
  /// ("1.", "Point two:"), lines in capitals, bold WhatsApp lines (*…*) and short lines ending in ":".
  static SermonOutline parse(String notes, {bool Function(BibleRef)? valid}) {
    var title = '';
    final sections = <OutlineSection>[OutlineSection('')];
    final lines = const LineSplitter().convert(notes);

    for (var raw in lines) {
      raw = raw.replaceFirst(_whatsApp, '').replaceAll('\u200e', '').trim();
      if (raw.isEmpty) continue;

      var heading = false;
      var text = raw;
      if (text.startsWith('#')) {
        heading = true;
        text = text.replaceFirst(RegExp(r'^#+\s*'), '');
      }
      // WhatsApp bold / italic markers around the whole line.
      final wa = RegExp(r'^\*(.+)\*$').firstMatch(text);
      if (wa != null) {
        text = wa[1]!.trim();
        if (text.length <= 90) heading = true;
      }
      text = text.replaceAllMapped(RegExp(r'(^|\s)[*_~]([^*_~]+)[*_~](?=\s|$|[.,;:!?])'), (m) => '${m[1]}${m[2]}');

      final label = _label.firstMatch(text);
      if (label != null) {
        final what = label[1]!.toLowerCase();
        final rest = text.substring(label.end).trim();
        if (['title', 'topic', 'theme', 'subject', 'sermon', 'message'].contains(what)) {
          if (title.isEmpty && rest.isNotEmpty) title = rest;
          continue;
        }
        // "Text: John 3:16" — the scriptures belong to the current part.
        final refs = findRefs(rest, valid: valid);
        if (refs.isNotEmpty) {
          sections.last.lines.add(OutlineLine(rest, [for (final r in refs) r.$1], refOnly: _onlyRefs(rest, refs)));
          continue;
        }
      }

      var numbered = false;
      if (_numbered.hasMatch(text) && text.length <= 110) {
        heading = numbered = true;
      } else if (!heading) {
        if (_parts.hasMatch(text)) heading = true;
        final letters = text.replaceAll(RegExp(r'[^A-Za-z]'), '');
        if (letters.length >= 4 && letters == letters.toUpperCase() && text.length <= 80) heading = true;
        if (text.endsWith(':') && text.length <= 70) heading = true;
      }

      if (heading) {
        final clean = text.replaceFirst(_bullet, '').replaceAll(RegExp(r':\s*$'), '').trim();
        if (clean.isEmpty) continue;
        // The first heading before any content, with no "Title:" line, is the sermon's title when
        // headings follow it ("Walking in Faith" then "1. …").
        final cased = clean == clean.toUpperCase() ? _titleCase(clean) : clean;
        final s = OutlineSection(cased, numbered: numbered);
        s.headingRefs.addAll([for (final r in findRefs(clean, valid: valid)) r.$1]);
        sections.add(s);
        continue;
      }

      final body = text.replaceFirst(_bullet, '').trim();
      if (body.isEmpty) continue;
      final refs = findRefs(body, valid: valid);
      sections.last.lines.add(OutlineLine(body, [for (final r in refs) r.$1], refOnly: _onlyRefs(body, refs)));
    }

    // No title line: a first heading with nothing under it, or a short first line, is the title.
    if (title.isEmpty) {
      final intro = sections.first;
      if (intro.lines.isNotEmpty && intro.lines.first.refs.isEmpty && intro.lines.first.text.length <= 70) {
        title = intro.lines.removeAt(0).text;
      } else if (intro.lines.isEmpty && sections.length > 2 && sections[1].lines.isEmpty && sections[1].headingRefs.isEmpty) {
        title = sections.removeAt(1).heading;
      } else if (intro.lines.isEmpty && sections.length > 2 && !sections[1].numbered && sections.skip(2).any((x) => x.numbered)) {
        // "WALKING BY FAITH", its text, then numbered points: the first heading is the title, and what is
        // under it is the introduction.
        title = sections[1].heading;
        sections[1].heading = '';
      }
    }
    final kept = [
      for (final s in sections)
        if (s.heading.isNotEmpty || s.lines.isNotEmpty) s,
    ];
    return SermonOutline(title, kept);
  }

  /// Is [text] nothing but references (and joining words)?
  static bool _onlyRefs(String text, List<(BibleRef, int, int)> refs) {
    if (refs.isEmpty) return false;
    final buf = StringBuffer();
    var at = 0;
    for (final r in refs) {
      buf.write(text.substring(at, r.$2));
      at = r.$3;
    }
    buf.write(text.substring(at));
    final rest = buf.toString().toLowerCase().replaceAll(RegExp(r'\b(and|also|see|read|cf|kjv|niv|nkjv|esv|amp|nlt)\b'), '');
    return rest.replaceAll(RegExp(r'[^a-z]'), '').length < 3;
  }

  static String _titleCase(String s) => s
      .toLowerCase()
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}
