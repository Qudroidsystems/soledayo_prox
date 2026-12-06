import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:printing/printing.dart';

import 'media_store.dart';

/// An imported presentation: its pages saved as pictures in the media folder (pres_<id>/page-001.png…).
class Presentation {
  const Presentation({required this.folder, required this.title, required this.pages, required this.source, required this.added});

  /// "pres_1764…" inside the media folder.
  final String folder;
  final String title;

  /// Page pictures, as media names ("pres_1764…/page-001.png").
  final List<String> pages;

  /// The file it came from: "Sunday notices.pptx".
  final String source;
  final DateTime added;

  Map<String, dynamic> toJson() => {'title': title, 'pages': pages, 'source': source, 'added': added.millisecondsSinceEpoch};

  factory Presentation.fromJson(String folder, Map<String, dynamic> j) => Presentation(
        folder: folder,
        title: j['title'] as String? ?? folder,
        pages: ((j['pages'] as List?) ?? const []).map((e) => e.toString()).toList(),
        source: j['source'] as String? ?? '',
        added: DateTime.fromMillisecondsSinceEpoch((j['added'] as num?)?.toInt() ?? 0),
      );
}

/// Turns PowerPoint, Keynote, LibreOffice and PDF files into slide pictures.
///
/// PDF pages are drawn by the app itself. Other formats are first saved as a PDF by a program on the
/// computer: Keynote or PowerPoint on a Mac, PowerPoint on Windows, or LibreOffice anywhere
/// (free, from libreoffice.org). The pictures keep the original look exactly: fonts, colours and pictures.
class PresentationImporter {
  PresentationImporter._();

  static const extensions = ['pdf', 'pptx', 'ppt', 'key', 'odp'];

  /// Imports [sourcePath]. [progress] receives short messages ("Page 3 of 12").
  static Future<Presentation> import(String sourcePath, {void Function(String)? progress}) async {
    final name = sourcePath.split(Platform.pathSeparator).last;
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    final title = dot < 0 ? name : name.substring(0, dot);
    if (!extensions.contains(ext)) throw Exception('$name is not a presentation (use PowerPoint, Keynote or PDF).');

    Uint8List pdf;
    if (ext == 'pdf') {
      pdf = await File(sourcePath).readAsBytes();
    } else {
      progress?.call('Converting $name to PDF…');
      pdf = await _toPdf(sourcePath, ext);
    }
    return fromPdf(pdf, title: title, source: name, progress: progress);
  }

  /// Images chosen together become one presentation (one picture per slide).
  static Future<Presentation> fromImages(List<String> paths, {required String title}) async {
    final folder = await MediaStore.newPresentationFolder();
    final pages = <String>[];
    for (var i = 0; i < paths.length; i++) {
      final src = paths[i];
      final ext = src.split('.').last.toLowerCase();
      final rel = '$folder/page-${(i + 1).toString().padLeft(3, '0')}.$ext';
      await File(src).copy(MediaStore.pathOf(rel));
      pages.add(rel);
    }
    return _save(folder, title, pages, 'pictures');
  }

  /// Draws every page of [pdf] as a 1920-wide picture.
  static Future<Presentation> fromPdf(Uint8List pdf, {required String title, required String source, void Function(String)? progress}) async {
    final folder = await MediaStore.newPresentationFolder();
    final pages = <String>[];
    var n = 0;
    try {
      // 144 dpi makes a 16:9 slide (13.33 in wide) 1920 px wide; a letter page 1224 px.
      await for (final page in Printing.raster(pdf, dpi: 144)) {
        n++;
        progress?.call('Page $n…');
        final png = await page.toPng();
        final rel = '$folder/page-${n.toString().padLeft(3, '0')}.png';
        await File(MediaStore.pathOf(rel)).writeAsBytes(png, flush: true);
        pages.add(rel);
      }
    } catch (e) {
      await MediaStore.deleteFolder(folder);
      throw Exception('Could not read the PDF: $e');
    }
    if (pages.isEmpty) {
      await MediaStore.deleteFolder(folder);
      throw Exception('The file has no pages.');
    }
    return _save(folder, title, pages, source);
  }

  static Future<Presentation> _save(String folder, String title, List<String> pages, String source) async {
    final p = Presentation(folder: folder, title: title, pages: pages, source: source, added: DateTime.now());
    await File(MediaStore.pathOf('$folder/meta.json')).writeAsString(jsonEncode(p.toJson()));
    return p;
  }

  /// Every imported presentation, newest first.
  static Future<List<Presentation>> list() async {
    await MediaStore.init();
    final out = <Presentation>[];
    await for (final e in Directory(MediaStore.dir).list()) {
      if (e is! Directory) continue;
      final folder = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (!folder.startsWith('pres_')) continue;
      final meta = File(MediaStore.pathOf('$folder/meta.json'));
      if (!await meta.exists()) continue;
      try {
        out.add(Presentation.fromJson(folder, Map<String, dynamic>.from(jsonDecode(await meta.readAsString()) as Map)));
      } catch (_) {}
    }
    out.sort((a, b) => b.added.compareTo(a.added));
    return out;
  }

  static Future<void> rename(Presentation p, String title) async {
    final meta = File(MediaStore.pathOf('${p.folder}/meta.json'));
    final updated = Presentation(folder: p.folder, title: title, pages: p.pages, source: p.source, added: p.added);
    await meta.writeAsString(jsonEncode(updated.toJson()));
  }

  static Future<void> delete(Presentation p) => MediaStore.deleteFolder(p.folder);

  // ------------------------------------------------------------------ converting to PDF

  static Future<Uint8List> _toPdf(String source, String ext) async {
    final tmp = await Directory.systemTemp.createTemp('prox_import_');
    final out = '${tmp.path}${Platform.pathSeparator}out.pdf';
    final tried = <String>[];
    try {
      if (Platform.isMacOS) {
        if (ext == 'key' || await Directory('/Applications/Keynote.app').exists()) {
          tried.add('Keynote');
          if (await _keynote(source, out)) return File(out).readAsBytes();
        }
        if (ext != 'key' && await Directory('/Applications/Microsoft PowerPoint.app').exists()) {
          tried.add('PowerPoint');
          if (await _powerPointMac(source, out)) return File(out).readAsBytes();
        }
      }
      if (Platform.isWindows && ext != 'key') {
        tried.add('PowerPoint');
        if (await _powerPointWindows(source, out)) return File(out).readAsBytes();
      }
      final soffice = await _findLibreOffice();
      if (soffice != null && ext != 'key') {
        tried.add('LibreOffice');
        final r = await Process.run(soffice, ['--headless', '--convert-to', 'pdf', '--outdir', tmp.path, source]);
        if (r.exitCode == 0) {
          final made = tmp.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.pdf')).toList();
          if (made.isNotEmpty) return made.first.readAsBytes();
        }
      }
    } finally {
      // Leave the temp folder for the OS to clear if reading failed; it is small.
    }
    final hint = ext == 'key'
        ? 'Keynote files need Keynote on this Mac.'
        : 'Install Keynote (free on the Mac App Store), Microsoft PowerPoint or LibreOffice (libreoffice.org) — or save the file as PDF and import that.';
    throw Exception(tried.isEmpty ? 'No program found to open this file. $hint' : 'Could not convert it with ${tried.join(' or ')}. $hint');
  }

  static String _q(String s) => s.replaceAll('\\', '\\\\').replaceAll('"', '\\"');

  static Future<bool> _osascript(List<String> lines) async {
    final args = <String>[for (final l in lines) ...['-e', l]];
    try {
      final r = await Process.run('/usr/bin/osascript', args).timeout(const Duration(minutes: 3));
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _keynote(String source, String out) async {
    final ok = await _osascript([
      'tell application "Keynote"',
      'set d to open (POSIX file "${_q(source)}")',
      'export d to (POSIX file "${_q(out)}") as PDF',
      'close d saving no',
      'end tell',
    ]);
    return ok && await File(out).exists();
  }

  static Future<bool> _powerPointMac(String source, String out) async {
    final ok = await _osascript([
      'tell application "Microsoft PowerPoint"',
      'open (POSIX file "${_q(source)}")',
      'set p to active presentation',
      'save p in (POSIX file "${_q(out)}") as save as PDF',
      'close p saving no',
      'end tell',
    ]);
    return ok && await File(out).exists();
  }

  static Future<bool> _powerPointWindows(String source, String out) async {
    String ps(String s) => s.replaceAll("'", "''");
    final script = "\$pp = New-Object -ComObject PowerPoint.Application; "
        "\$p = \$pp.Presentations.Open('${ps(source)}', \$true, \$false, \$false); "
        "\$p.SaveAs('${ps(out)}', 32); \$p.Close(); \$pp.Quit()";
    try {
      final r = await Process.run('powershell', ['-NoProfile', '-Command', script]).timeout(const Duration(minutes: 3));
      return r.exitCode == 0 && await File(out).exists();
    } catch (_) {
      return false;
    }
  }

  static Future<String?> _findLibreOffice() async {
    final candidates = [
      if (Platform.isMacOS) '/Applications/LibreOffice.app/Contents/MacOS/soffice',
      if (Platform.isWindows) r'C:\Program Files\LibreOffice\program\soffice.exe',
      if (Platform.isWindows) r'C:\Program Files (x86)\LibreOffice\program\soffice.exe',
      if (Platform.isLinux) '/usr/bin/soffice',
      if (Platform.isLinux) '/usr/bin/libreoffice',
    ];
    for (final c in candidates) {
      if (await File(c).exists()) return c;
    }
    return null;
  }
}
