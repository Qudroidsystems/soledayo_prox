import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// A file the user chose: its name and contents.
class ChosenFile {
  const ChosenFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;

  String get extension => name.contains('.') ? name.split('.').last.toLowerCase() : '';
}

/// Opens the computer's "choose a file" window.
///
/// On a Mac it uses the system's own Open dialog (through AppleScript), which always appears;
/// on Windows and Linux it uses the file_picker package.
class FileChooser {
  FileChooser._();

  /// [extensions] without dots, e.g. ['pdf'] or ['jpg', 'jpeg', 'png'].
  /// Returns null if the user cancels.
  static Future<ChosenFile?> pick({required List<String> extensions, required String prompt}) async {
    if (Platform.isMacOS) {
      final paths = await _pickMacPaths(extensions, prompt, multiple: false);
      if (paths.isEmpty) return null;
      return ChosenFile(paths.first.split('/').last, await File(paths.first).readAsBytes());
    }
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions);
    if (f == null) return null;
    return ChosenFile(f.name, await f.readAsBytes());
  }

  /// Paths of one or more files on the computer (videos can be large, so they are not read here).
  /// On Windows / Linux one file is chosen and copied to a temporary folder first.
  static Future<List<String>> pickPaths({required List<String> extensions, required String prompt, bool multiple = true}) async {
    if (Platform.isMacOS) return _pickMacPaths(extensions, prompt, multiple: multiple);
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions);
    if (f == null) return const [];
    final dir = await Directory.systemTemp.createTemp('prox_pick_');
    final safe = f.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final copy = File('${dir.path}${Platform.pathSeparator}$safe');
    await copy.writeAsBytes(await f.readAsBytes(), flush: true);
    return [copy.path];
  }

  static Future<List<String>> _pickMacPaths(List<String> extensions, String prompt, {required bool multiple}) async {
    final types = extensions.map((e) => '"${e.replaceAll('"', '')}"').join(', ');
    final safePrompt = prompt.replaceAll('"', "'");
    final lines = [
      'set fs to (choose file with prompt "$safePrompt" of type {$types}${multiple ? ' with multiple selections allowed' : ''})',
      if (!multiple) 'set fs to {fs}',
      'set out to ""',
      'repeat with f in fs',
      'set out to out & (POSIX path of f) & linefeed',
      'end repeat',
      'return out',
    ];
    final r = await Process.run('/usr/bin/osascript', [for (final l in lines) ...['-e', l]]);
    if (r.exitCode != 0) {
      final err = '${r.stderr}';
      if (err.contains('-128')) return const []; // the user pressed Cancel
      throw Exception('The file window could not open: ${err.trim()}');
    }
    return '${r.stdout}'.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  }
}
