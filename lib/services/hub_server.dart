import 'dart:convert';
import 'dart:io';

import 'media_store.dart';
import 'remote_pages.dart';

/// Someone connected to the laptop: an output window, a stage display, a phone remote or a browser.
class HubClient {
  HubClient(this.id, this.ws, {required this.local});

  final String id;
  final WebSocket ws;
  final bool local;

  /// output | stage | led | remote | viewer
  String role = 'viewer';

  /// LED output windows: which LED output they draw.
  String ledId = '';
  String name = '';
  bool canControl = false;

  void send(String json) {
    try {
      ws.add(json);
    } catch (_) {}
  }
}

/// The local network server on the laptop (port 4646).
///
///  - ws://…:4646/ws   live updates for output windows, stage displays and phones
///  - http://…:4646/        phone remote (needs the PIN)
///  - http://…:4646/stage   stage display in any browser (pulpit TV, band monitor)
///  - http://…:4646/output  the main output in a browser (smart TV, OBS browser source)
///  - http://…:4646/lower   livestream lower third, see-through (OBS / vMix browser source; add ?timer for the countdown)
///
/// Windows on this laptop are trusted; phones must give the PIN before they can control anything.
class HubServer {
  HubServer({required this.port, required this.pin, required this.snapshot, required this.onCommand, this.onClientsChanged});

  final int port;

  /// Current PIN for phones.
  String Function() pin;

  /// The full state to send (live slide + what the phone needs).
  final Map<String, dynamic> Function() snapshot;

  /// A command from a phone (or another controller): {cmd: next | prev | goto | item | clear | logo | black | message, …}.
  final void Function(Map<String, dynamic> cmd, HubClient from) onCommand;

  /// Called whenever someone connects, identifies or leaves.
  final void Function(List<HubClient> clients)? onClientsChanged;

  HttpServer? _server;
  final Map<String, HubClient> _clients = {};
  int _next = 1;
  String? error;

  List<HubClient> get clients => _clients.values.toList();

  Future<bool> start() async {
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
      _server!.listen(_onRequest, onError: (_) {});
      return true;
    } catch (e) {
      error = 'Could not open port $port: $e';
      return false;
    }
  }

  Future<void> stop() async {
    for (final c in _clients.values) {
      try {
        await c.ws.close();
      } catch (_) {}
    }
    _clients.clear();
    await _server?.close(force: true);
  }

  Future<void> _onRequest(HttpRequest req) async {
    final path = req.uri.path;
    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
      final local = req.connectionInfo?.remoteAddress.isLoopback ?? false;
      try {
        final ws = await WebSocketTransformer.upgrade(req);
        final client = HubClient('c${_next++}', ws, local: local);
        _clients[client.id] = client;
        ws.listen((data) => _onMessage(client, data), onDone: () => _drop(client), onError: (_) => _drop(client));
      } catch (_) {}
      return;
    }
    if (path.startsWith('/media/')) {
      await _serveMedia(req, Uri.decodeComponent(path.substring(7)));
      return;
    }
    final page = switch (path) {
      '/' || '/remote' => remotePageHtml,
      '/stage' => stagePageHtml,
      '/output' => outputPageHtml,
      '/lower' => lowerThirdPageHtml,
      _ => null,
    };
    if (page == null) {
      req.response.statusCode = HttpStatus.notFound;
      req.response.write('Not found');
    } else {
      req.response.headers.contentType = ContentType.html;
      req.response.headers.set('Cache-Control', 'no-store');
      req.response.write(page);
    }
    await req.response.close();
  }

  /// Pictures and videos for browsers (only files inside the media folder; videos can be seeked).
  Future<void> _serveMedia(HttpRequest req, String rel) async {
    final res = req.response;
    final file = MediaStore.isSafe(rel) ? MediaStore.fileOf(rel) : null;
    if (file == null || !await file.exists()) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    const types = {
      'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp', 'bmp': 'image/bmp',
      'heic': 'image/heic', 'mp4': 'video/mp4', 'm4v': 'video/mp4', 'mov': 'video/quicktime',
    };
    final ext = MediaStore.extensionOf(rel);
    res.headers.set(HttpHeaders.contentTypeHeader, types[ext] ?? 'application/octet-stream');
    res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    res.headers.set(HttpHeaders.cacheControlHeader, 'max-age=3600');
    final length = await file.length();
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final m = range == null ? null : RegExp(r'bytes=(\d*)-(\d*)').firstMatch(range);
    try {
      if (m != null && length > 0) {
        final start = m.group(1)!.isEmpty ? 0 : int.parse(m.group(1)!);
        final end = m.group(2)!.isEmpty ? length - 1 : int.parse(m.group(2)!).clamp(start, length - 1);
        res.statusCode = HttpStatus.partialContent;
        res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$length');
        res.contentLength = end - start + 1;
        await res.addStream(file.openRead(start, end + 1));
      } else {
        res.contentLength = length;
        await res.addStream(file.openRead());
      }
    } catch (_) {}
    await res.close();
  }

  void _onMessage(HubClient c, dynamic data) {
    Map<String, dynamic> msg;
    try {
      msg = Map<String, dynamic>.from(jsonDecode(data as String) as Map);
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'hello':
        c.role = (msg['role'] as String?) ?? 'viewer';
        c.name = ((msg['name'] as String?) ?? '').trim();
        c.ledId = (msg['led'] as String?) ?? '';
        if (c.role == 'remote') {
          c.canControl = c.local || (msg['pin']?.toString() ?? '') == pin();
          if (c.name.isEmpty) c.name = 'Phone';
        }
        c.send(jsonEncode({'type': 'auth', 'ok': c.role != 'remote' || c.canControl, 'canControl': c.canControl}));
        if (c.role == 'remote' && !c.canControl) {
          Future<void>.delayed(const Duration(milliseconds: 300), () => c.ws.close());
          return;
        }
        c.send(jsonEncode({'type': 'state', ...snapshot()}));
        onClientsChanged?.call(clients);
      case 'cmd':
        if (c.canControl) onCommand(msg, c);
      case 'ping':
        c.send('{"type":"pong"}');
    }
  }

  void _drop(HubClient c) {
    if (_clients.remove(c.id) != null) onClientsChanged?.call(clients);
  }

  /// Sends the current state to everyone who has said hello.
  void broadcast() {
    if (_clients.isEmpty) return;
    final json = jsonEncode({'type': 'state', ...snapshot()});
    for (final c in _clients.values) {
      if (c.role != 'remote' || c.canControl) c.send(json);
    }
  }

  /// The laptop's address on the church Wi-Fi, for "connect your phone".
  static Future<List<String>> localAddresses() async {
    final out = <String>[];
    try {
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in ni.addresses) {
          if (!a.isLoopback && !a.address.startsWith('169.254')) out.add(a.address);
        }
      }
    } catch (_) {}
    return out;
  }
}
