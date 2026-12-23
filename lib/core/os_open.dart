import 'dart:io';

/// The same everyday jobs on Mac, Windows and Linux: show a file in Finder / File Explorer, open a
/// folder or a web address, and find a helper program (ffmpeg, LibreOffice…).
class OsOpen {
  OsOpen._();

  /// Shows [path] selected in Finder / File Explorer (or opens its folder on Linux).
  static Future<void> revealFile(String path) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', ['-R', path]);
      } else if (Platform.isWindows) {
        await Process.run('explorer', ['/select,', path]);
      } else {
        await Process.run('xdg-open', [File(path).parent.path]);
      }
    } catch (_) {}
  }

  /// Opens [path] (a folder or a file) with the computer's usual program.
  static Future<void> open(String path) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [path]);
      } else if (Platform.isWindows) {
        await Process.run('explorer', [path]);
      } else {
        await Process.run('xdg-open', [path]);
      }
    } catch (_) {}
  }

  /// Opens a web address in the browser.
  static Future<void> url(String url) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [url]);
      } else if (Platform.isWindows) {
        await Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
      } else {
        await Process.run('xdg-open', [url]);
      }
    } catch (_) {}
  }

  static final Map<String, String?> _found = {};

  /// A helper program: the usual places for [name], then the PATH, then next to SoleXpro.
  /// [name] without ".exe"; on Windows ".exe" is added. Remembered once found.
  static Future<String?> findTool(String name, {List<String> also = const []}) async {
    if (_found.containsKey(name) && _found[name] != null && File(_found[name]!).existsSync()) return _found[name];
    final exe = Platform.isWindows ? '$name.exe' : name;
    final sep = Platform.pathSeparator;
    final candidates = <String>[
      ...also,
      if (Platform.isMacOS) ...['/opt/homebrew/bin/$name', '/usr/local/bin/$name'],
      if (Platform.isLinux || Platform.isMacOS) '/usr/bin/$name',
      if (Platform.isWindows) ...[
        'C:\\$name\\bin\\$exe',
        '${Platform.environment['ProgramFiles'] ?? r'C:\Program Files'}\\$name\\bin\\$exe',
        '${Platform.environment['LOCALAPPDATA'] ?? ''}\\Microsoft\\WinGet\\Links\\$exe',
      ],
      '${File(Platform.resolvedExecutable).parent.path}$sep$exe',
      '${File(Platform.resolvedExecutable).parent.path}$sep$name$sep$exe',
    ];
    for (final c in candidates) {
      if (c.isNotEmpty && File(c).existsSync()) return _found[name] = c;
    }
    // On the PATH (a program started from the Dock or Start menu may not see the shell's PATH, so this is last).
    try {
      final r = await Process.run(Platform.isWindows ? 'where' : 'which', [name]);
      final first = '${r.stdout}'.split(RegExp(r'[\r\n]+')).map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
      if (r.exitCode == 0 && first.isNotEmpty && File(first).existsSync()) return _found[name] = first;
    } catch (_) {}
    return null;
  }
}
