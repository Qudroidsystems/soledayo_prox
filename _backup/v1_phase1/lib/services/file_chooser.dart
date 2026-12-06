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
    if (Platform.isMacOS) return _pickMac(extensions, prompt);
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions);
    if (f == null) return null;
    return ChosenFile(f.name, await f.readAsBytes());
  }

  static Future<ChosenFile?> _pickMac(List<String> extensions, String prompt) async {
    final types = extensions.map((e) => '"${e.replaceAll('"', '')}"').join(', ');
    final safePrompt = prompt.replaceAll('"', "'");
    final script = 'POSIX path of (choose file with prompt "$safePrompt" of type {$types})';
    final r = await Process.run('/usr/bin/osascript', ['-e', script]);
    if (r.exitCode != 0) {
      final err = '${r.stderr}';
      if (err.contains('-128')) return null; // the user pressed Cancel
      throw Exception('The file window could not open: ${err.trim()}');
    }
    final path = '${r.stdout}'.trim();
    if (path.isEmpty) return null;
    final file = File(path);
    return ChosenFile(path.split('/').last, await file.readAsBytes());
  }
}
