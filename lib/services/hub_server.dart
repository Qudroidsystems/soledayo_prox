import 'dart:convert';
import 'dart:io';

import 'media_store.dart';
import 'remote_pages.dart';

/// The version of the messages below. Raise it when a message changes in a way older phones or laptops
/// would misread; adding a field does not need a new version. See docs/presenter-protocol.md.
const int hubProto = 1;

/// Someone connected to the laptop: an output window, a stage display, a phone remote or a browser.
class HubClient {
  HubClient(this.id, this.ws, {required this.local});

  /// Someone who is not on a socket here: a phone whose commands come through the church server.
  HubClient.relayed(this.id, {required this.name, this.role = 'remote'})
      : ws = null,
        local = false,
        canControl = true;

  final String id;

  /// null for commands that come over HTTP (Stream Deck, Companion) or through the church server.
  final WebSocket? ws;
  final bool local;

  /// What the other side said it is in its hello: app ("SoleXpro", "SOLEDAYO Connect", "browser"),
  /// its version and the protocol version it speaks (0 = an older one that did not say).
  String app = '';
  String version = '';
  int proto = 0;

  /// output | stage | led | remote | operator | viewer
  String role = 'viewer';

  /// Joined operators: what they may put live (see OperatorLanes).
  String lane = 'all';

  /// LED output windows: which LED output they draw.
  String ledId = '';
  String name = '';
  bool canControl = false;

  void send(String json) {
    try {
      ws?.add(json);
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
///  - POST http://…:4646/upload?name=…   a second operator copies a picture or video here (needs the PIN)
///  - GET  http://…:4646/info    who this is (name, version, protocol, features): phones check an address with it
///
/// Laptops also say they are here on UDP port 4647 every two seconds (see presenter_beacon.dart), and
/// check in with the church server when signed in (presenter_cloud.dart).
///
/// Windows on this laptop are trusted; phones must give the PIN before they can control anything.
class HubServer {
  HubServer({required this.port, required this.pin, required this.snapshot, required this.onCommand, this.onClientsChanged, this.operatorExtra, this.info});

  /// More web pages (path → HTML), added by features such as follow-along, captions and the band view.
  static final Map<String, String Function()> pages = {};

  /// Small JSON / HTTP endpoints under /api/… (Stream Deck, Companion, follow-along history…).
  /// Each handler answers the request and returns true, or returns false to pass it on.
  static final List<Future<bool> Function(HttpRequest req, bool trusted)> api = [];

  /// Told about each file a second operator copied here (media name).
  static void Function(String rel)? onUploaded;

  /// More listeners for copied files (several services may want to know).
  static final List<void Function(String rel)> uploadListeners = [];

  /// Other message types from apps that have said hello (e.g. 'social.sent' from SoleXpro Social).
  static final Map<String, void Function(HubClient c, Map<String, dynamic> msg)> handlers = {};

  final int port;

  /// Current PIN for phones.
  String Function() pin;

  /// Rehearsal mode: what the congregation's screens keep showing (null = the live state, as usual).
  /// Audience screens are the output windows, LED and NDI outputs, and browser pages that face the
  /// congregation; the stage display, band view, phone remotes and other operators follow the rehearsal.
  Map<String, dynamic>? Function()? audienceSnapshot;

  static const _rehearsalFollowers = {'Band view'};

  bool isAudience(HubClient c) =>
      c.role == 'output' || c.role == 'led' || c.role == 'ndi' || (c.role == 'viewer' && !_rehearsalFollowers.contains(c.name));

  /// The full state to send (live slide + what the phone needs).
  final Map<String, dynamic> Function() snapshot;

  /// A command from a phone (or another controller): {cmd: next | prev | goto | item | clear | logo | black | message, …}.
  final void Function(Map<String, dynamic> cmd, HubClient from) onCommand;

  /// Added to the state sent to joined operators (the live item's slides and theme).
  final Map<String, dynamic> Function()? operatorExtra;

  /// Who this laptop is, for /info and the auth answer: {name, version, features}.
  final Map<String, dynamic> Function()? info;

  /// The whole answer of GET /info.
  Map<String, dynamic> infoJson() => {
        'app': 'SoleXpro',
        'proto': hubProto,
        'port': boundPort,
        'needsPin': true,
        ...?info?.call(),
      };

  /// Called whenever someone connects, identifies or leaves.
  final void Function(List<HubClient> clients)? onClientsChanged;

  HttpServer? _server;
  final Map<String, HubClient> _clients = {};
  int _next = 1;
  String? error;

  List<HubClient> get clients => _clients.values.toList();

  /// The port actually opened (differs from [port] when 0 was asked for).
  int get boundPort => _server?.port ?? port;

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
        await c.ws?.close();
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
    if (path == '/info') {
      req.response.headers.contentType = ContentType.json;
      req.response.headers.set('Access-Control-Allow-Origin', '*');
      req.response.headers.set('Cache-Control', 'no-store');
      req.response.write(jsonEncode(infoJson()));
      await req.response.close();
      return;
    }
    if (path == '/upload' && req.method == 'POST') {
      await _upload(req);
      return;
    }
    if (path.startsWith('/api/')) {
      final trusted = (req.connectionInfo?.remoteAddress.isLoopback ?? false) ||
          req.headers.value('x-prox-pin') == pin() ||
          req.uri.queryParameters['pin'] == pin();
      for (final h in api) {
        try {
          if (await h(req, trusted)) return;
        } catch (_) {
          try {
            req.response.statusCode = HttpStatus.internalServerError;
            await req.response.close();
          } catch (_) {}
          return;
        }
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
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
      _ => pages[path]?.call(),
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
    if (req.method == 'HEAD') {
      res.contentLength = length;
      await res.close();
      return;
    }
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

  /// A second operator copies a picture or video into this laptop's media folder (same name).
  Future<void> _upload(HttpRequest req) async {
    final res = req.response;
    final rel = req.uri.queryParameters['name'] ?? '';
    final ok = (req.connectionInfo?.remoteAddress.isLoopback ?? false) || req.headers.value('x-prox-pin') == pin();
    // Pictures and videos, and a designed deck's design.json / meta.json (its timing and title).
    final deckFile = RegExp(r'^pres_[\w]+/(design|meta)\.json$').hasMatch(rel);
    if (!ok || !MediaStore.isSafe(rel) || (MediaStore.typeOf(rel).isEmpty && !deckFile)) {
      res.statusCode = ok ? HttpStatus.badRequest : HttpStatus.forbidden;
      await req.drain<void>();
      await res.close();
      return;
    }
    try {
      final f = MediaStore.fileOf(rel);
      await f.parent.create(recursive: true);
      final part = File('${f.path}.part');
      await req.cast<List<int>>().pipe(part.openWrite());
      await part.rename(f.path);
      res.statusCode = HttpStatus.ok;
      onUploaded?.call(rel);
      for (final l in uploadListeners) {
        l(rel);
      }
    } catch (_) {
      res.statusCode = HttpStatus.internalServerError;
    }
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
        c.app = '${msg['app'] ?? ''}';
        c.version = '${msg['version'] ?? ''}';
        c.proto = (msg['proto'] as num?)?.toInt() ?? 0;
        // SoleXpro Social sends pictures to the screens and gets the sermon's words: it needs the PIN too.
        final needsPin = c.role == 'remote' || c.role == 'operator' || c.role == 'social';
        if (needsPin) {
          c.canControl = c.local || (msg['pin']?.toString() ?? '') == pin();
          if (c.name.isEmpty) c.name = switch (c.role) { 'operator' => 'Operator', 'social' => 'Social app', _ => 'Phone' };
        }
        if (c.role == 'operator') c.lane = (msg['lane'] as String?) ?? 'all';
        c.send(jsonEncode({'type': 'auth', 'ok': !needsPin || c.canControl, 'canControl': c.canControl, 'id': c.id, ...infoJson()}));
        if (needsPin && !c.canControl) {
          Future<void>.delayed(const Duration(milliseconds: 300), () => c.ws?.close());
          return;
        }
        final frozen = isAudience(c) ? audienceSnapshot?.call() : null;
        c.send(jsonEncode({'type': 'state', ...(frozen ?? snapshot()), if (c.role == 'operator' && operatorExtra != null) 'op': operatorExtra!()}));
        onClientsChanged?.call(clients);
      case 'cmd':
        if (c.canControl) onCommand(msg, c);
      case 'ping':
        c.send('{"type":"pong"}');
      default:
        final h = handlers['${msg['type']}'];
        if (h != null && (c.canControl || c.local)) h(c, msg);
    }
  }

  void _drop(HubClient c) {
    if (_clients.remove(c.id) != null) onClientsChanged?.call(clients);
  }

  /// Sends the current state to everyone who has said hello.
  void broadcast() {
    if (_clients.isEmpty) return;
    final snap = snapshot();
    final json = jsonEncode({'type': 'state', ...snap});
    final frozen = audienceSnapshot?.call();
    final frozenJson = frozen == null ? null : jsonEncode({'type': 'state', ...frozen});
    String? opJson;
    for (final c in _clients.values) {
      if (c.role == 'operator') {
        if (!c.canControl) continue;
        opJson ??= jsonEncode({'type': 'state', ...snap, if (operatorExtra != null) 'op': operatorExtra!()});
        c.send(opJson);
      } else if (frozenJson != null && isAudience(c)) {
        c.send(frozenJson);
      } else if (c.role != 'remote' || c.canControl) {
        c.send(json);
      }
    }
  }

  /// A message for everyone connected (captions and other quick updates that are not the full state).
  /// [roles] limits it to those roles; phone remotes without the PIN never get it.
  void sendAll(Map<String, dynamic> msg, {Set<String>? roles}) {
    if (_clients.isEmpty) return;
    final json = jsonEncode(msg);
    for (final c in _clients.values) {
      if (roles != null && !roles.contains(c.role)) continue;
      if ((c.role == 'remote' || c.role == 'operator' || c.role == 'social') && !c.canControl) continue;
      c.send(json);
    }
  }

  /// Writes [body] as JSON with CORS open (pages and Stream Deck plug-ins on the same network).
  static Future<void> json(HttpRequest req, Object? body, {int status = 200}) async {
    final res = req.response;
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Cache-Control', 'no-store');
    res.write(jsonEncode(body));
    await res.close();
  }

  /// A message for one client.
  void sendTo(String id, Map<String, dynamic> msg) => _clients[id]?.send(jsonEncode(msg));

  /// A message for every joined operator.
  void sendToOperators(Map<String, dynamic> msg) {
    final json = jsonEncode(msg);
    for (final c in _clients.values) {
      if (c.role == 'operator' && c.canControl) c.send(json);
    }
  }

  /// Disconnects a joined operator or phone.
  void remove(String id) {
    final c = _clients[id];
    if (c == null) return;
    c.send(jsonEncode({'type': 'removed'}));
    Future<void>.delayed(const Duration(milliseconds: 200), () {
      try {
        c.ws?.close();
      } catch (_) {}
    });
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
