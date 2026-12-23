import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/account.dart';
import '../controllers/presenter.dart';
import '../data/models.dart';
import 'activity_log.dart';
import 'hub_server.dart';
import 'media_store.dart';
import 'remote_pages.dart';

/// A room with its own screens: the overflow hall, the children's church, the foyer, a branch.
class Room {
  Room({required this.id, required this.name, this.mode = 'follow', this.message = '', this.ticker = '', this.delay = 0, this.color = 0xFF6C7BFF});

  final String id;
  String name;

  /// follow (the main screens) | hold (keep what is up now) | message (the room's own words) | logo | black
  String mode;

  /// The words shown in 'message' mode ("Welcome to the overflow room").
  String message;

  /// A line running along the bottom while following ("Children: please come to the main hall").
  String ticker;

  /// Seconds behind the main screens (to match a delayed video feed into the room).
  int delay;
  int color;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'mode': mode, 'msg': message, 'ticker': ticker, 'delay': delay, 'color': color};

  factory Room.fromJson(Map j) => Room(
        id: '${j['id']}',
        name: '${j['name'] ?? 'Room'}',
        mode: '${j['mode'] ?? 'follow'}',
        message: '${j['msg'] ?? ''}',
        ticker: '${j['ticker'] ?? ''}',
        delay: (j['delay'] as num?)?.toInt() ?? 0,
        color: (j['color'] as num?)?.toInt() ?? 0xFF6C7BFF,
      );

  static const modes = {'follow': 'Follow main', 'hold': 'Hold', 'message': 'Own message', 'logo': 'Logo', 'black': 'Black'};
}

/// A screen open in a room (a browser on a smart TV, a laptop or a Mac mini).
class RoomScreen {
  RoomScreen(this.ws, this.roomId, this.address);

  final WebSocket ws;
  final String roomId;
  final String address;
  final DateTime since = DateTime.now();
}

/// Overflow rooms and campuses.
///
/// Rooms: one operator drives screens in several halls at once. Each room's screens open
/// http://<this laptop>:4647/room?id=<room> in any browser (smart TV, laptop, Mac mini, OBS) and
/// follow the main screens, hold, show the room's own message, the logo or black, with an optional
/// delay and a line of text for that room only.
///
/// Campuses: a laptop at another branch, signed in to the same church server, follows what the
/// main campus puts up (the words, in the branch's own theme), over the internet.
class Rooms extends GetxService {
  static Rooms get to => Get.isRegistered<Rooms>() ? Get.find() : Get.put(Rooms(), permanent: true);

  static const int port = int.fromEnvironment('PROX_ROOMS_PORT', defaultValue: 4647);
  static final _box = GetStorage();

  final RxList<Room> rooms = <Room>[].obs;
  final RxList<RoomScreen> screens = <RoomScreen>[].obs;
  final RxString error = ''.obs;

  // ---- campus following
  final RxBool following = false.obs;
  final RxString campusStatus = ''.obs;
  final RxString campusLast = ''.obs;

  HttpServer? _server;
  final Map<String, Map<String, dynamic>> _held = {};
  final List<(int, Map<String, dynamic>)> _history = [];
  Timer? _delayTick;
  Timer? _campusPoll;
  int _campusAt = 0;
  int _msgId = 900000;
  bool _started = false;

  Future<Rooms> start() async {
    if (_started) return this;
    _started = true;
    try {
      final raw = _box.read<String>('rooms_v1');
      if (raw != null) rooms.assignAll([for (final r in (jsonDecode(raw) as List)) Room.fromJson(r as Map)]);
    } catch (_) {}
    if (rooms.isEmpty) {
      rooms.addAll([
        Room(id: 'overflow', name: 'Overflow hall', color: 0xFF6C7BFF),
        Room(id: 'children', name: 'Children\'s church', mode: 'message', message: 'Welcome to Children\'s Church!', color: 0xFF34C38F),
      ]);
    }
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port, shared: true);
      _server!.listen(_onRequest, onError: (_) {});
    } catch (e) {
      error.value = 'Rooms could not open port $port: $e';
    }
    ever(Presenter.to.version, (_) => _changed());
    _delayTick = Timer.periodic(const Duration(milliseconds: 500), (_) => _sendDelayed());
    if (_box.read<bool>('campus_follow') == true) setFollowing(true);
    return this;
  }

  void _save() {
    _box.write('rooms_v1', jsonEncode([for (final r in rooms) r.toJson()]));
    rooms.refresh();
  }

  bool get allowed => !Get.isRegistered<Account>() || Account.to.can('rooms.control');

  Room? byId(String id) => rooms.firstWhereOrNull((r) => r.id == id);

  /// http://192.168.1.20:4647/room?id=overflow (one per address of this laptop).
  List<String> urlsFor(Room r) => [for (final a in Presenter.to.addresses) 'http://$a:$port/room?id=${Uri.encodeQueryComponent(r.id)}'];

  int screensIn(String id) => screens.where((s) => s.roomId == id).length;

  Room addRoom(String name) {
    var base = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    if (base.isEmpty) base = 'room';
    var id = base;
    var n = 2;
    while (byId(id) != null) {
      id = '$base-${n++}';
    }
    final r = Room(id: id, name: name.trim().isEmpty ? 'Room' : name.trim(), color: [0xFF6C7BFF, 0xFF34C38F, 0xFFFF8A3D, 0xFFB98CFF, 0xFF4FC3F7][rooms.length % 5]);
    rooms.add(r);
    _save();
    ActivityLog.to.add('rooms', 'Added room ${r.name}');
    return r;
  }

  void removeRoom(Room r) {
    rooms.remove(r);
    _save();
    for (final s in screens.where((s) => s.roomId == r.id).toList()) {
      s.ws.close();
    }
  }

  /// Changes a room and sends it to its screens at once.
  void update(Room r, {String? mode, String? message, String? ticker, int? delay, String? name}) {
    if (!allowed) {
      Presenter.to.say('Your role does not allow changing rooms.');
      return;
    }
    if (mode != null && mode != r.mode) {
      if (mode == 'hold') _held[r.id] = _base();
      ActivityLog.to.add('rooms', '${r.name}: ${Room.modes[mode] ?? mode}');
      r.mode = mode;
    }
    if (message != null) r.message = message;
    if (ticker != null) {
      if (ticker.trim().isNotEmpty && ticker != r.ticker) ActivityLog.to.add('rooms', '${r.name}: line "${ticker.trim()}"');
      r.ticker = ticker;
      _msgId++;
    }
    if (delay != null) r.delay = delay.clamp(0, 60);
    if (name != null && name.trim().isNotEmpty) r.name = name.trim();
    _save();
    _sendRoom(r);
  }

  /// Every room back to following the main screens.
  void allFollow() {
    for (final r in rooms) {
      update(r, mode: 'follow');
    }
  }

  // ------------------------------------------------------------------ what each room's screens get

  Map<String, dynamic> _base() => Map<String, dynamic>.from(jsonDecode(jsonEncode(Presenter.to.audienceSnapshot())) as Map);

  /// What the screens of [r] get, from the main screens' state [base].
  Map<String, dynamic> stateFor(Room r, Map<String, dynamic> base) {
    final s = r.mode == 'hold' ? (_held[r.id] ?? base) : base;
    final out = Map<String, dynamic>.from(s);
    final live = Map<String, dynamic>.from((s['live'] as Map?) ?? const {});
    switch (r.mode) {
      case 'black':
        live['black'] = true;
      case 'logo':
        live['logo'] = true;
        live['black'] = false;
      case 'message':
        live
          ..['text'] = r.message.trim().isEmpty ? r.name : r.message.trim()
          ..['group'] = r.name
          ..['footer'] = ''
          ..['kind'] = 'song'
          ..['media'] = ''
          ..['mediaType'] = ''
          ..['clearText'] = false
          ..['logo'] = false
          ..['black'] = false
          ..['videoPlaying'] = false;
    }
    if (r.ticker.trim().isNotEmpty && r.mode != 'black') {
      live
        ..['screenMessage'] = r.ticker.trim()
        ..['messageStyle'] = 'ticker'
        ..['messageLabel'] = r.name
        ..['messageId'] = _msgId;
    }
    out['live'] = live;
    out['room'] = r.name;
    return out;
  }

  void _send(RoomScreen sc, Map<String, dynamic> state) {
    try {
      sc.ws.add(jsonEncode({'type': 'state', ...state}));
    } catch (_) {}
  }

  void _changed() {
    if (screens.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final base = _base();
    if (rooms.any((r) => r.delay > 0)) {
      _history.add((now, base));
      while (_history.isNotEmpty && now - _history.first.$1 > 65000) {
        _history.removeAt(0);
      }
    }
    for (final r in rooms) {
      if (r.delay == 0) _sendRoom(r, base: base);
    }
  }

  /// Delayed rooms get the state from [delay] seconds ago.
  final Map<String, int> _sentAt = {};
  void _sendDelayed() {
    if (screens.isEmpty || _history.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final r in rooms.where((r) => r.delay > 0)) {
      final due = now - r.delay * 1000;
      (int, Map<String, dynamic>)? pick;
      for (final h in _history) {
        if (h.$1 <= due) pick = h;
      }
      if (pick == null || _sentAt[r.id] == pick.$1) continue;
      _sentAt[r.id] = pick.$1;
      _sendRoom(r, base: pick.$2);
    }
  }

  void _sendRoom(Room r, {Map<String, dynamic>? base}) {
    final list = screens.where((s) => s.roomId == r.id).toList();
    if (list.isEmpty) return;
    final st = stateFor(r, base ?? _base());
    for (final sc in list) {
      _send(sc, st);
    }
  }

  // ------------------------------------------------------------------ the little web server

  Future<void> _onRequest(HttpRequest req) async {
    final path = req.uri.path;
    final res = req.response;
    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
      final id = req.uri.queryParameters['id'] ?? '';
      final room = byId(id) ?? (rooms.isEmpty ? null : rooms.first);
      if (room == null) {
        res.statusCode = HttpStatus.notFound;
        await res.close();
        return;
      }
      try {
        final ws = await WebSocketTransformer.upgrade(req);
        final sc = RoomScreen(ws, room.id, req.connectionInfo?.remoteAddress.address ?? '');
        screens.add(sc);
        ws.listen((data) {
          try {
            final m = jsonDecode(data as String) as Map;
            if (m['type'] == 'hello') _send(sc, stateFor(room, _base()));
            if (m['type'] == 'ping') ws.add('{"type":"pong"}');
          } catch (_) {}
        }, onDone: () => screens.remove(sc), onError: (_) => screens.remove(sc));
      } catch (_) {}
      return;
    }
    if (path.startsWith('/media/')) {
      await _media(req, Uri.decodeComponent(path.substring(7)));
      return;
    }
    res.headers.contentType = ContentType.html;
    res.headers.set('Cache-Control', 'no-store');
    if (path == '/room') {
      // The main output page, connected to this room's state instead of the main screens.
      res.write(outputPageHtml.replaceAll("location.host + '/ws'", "location.host + '/ws' + location.search"));
    } else {
      res.write(_indexHtml());
    }
    await res.close();
  }

  Future<void> _media(HttpRequest req, String rel) async {
    final res = req.response;
    final file = MediaStore.isSafe(rel) ? MediaStore.fileOf(rel) : null;
    if (file == null || !await file.exists()) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return;
    }
    // Same files the main hub serves; pass through ranges for videos.
    final ext = MediaStore.extensionOf(rel);
    const types = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'gif': 'image/gif', 'webp': 'image/webp', 'mp4': 'video/mp4', 'm4v': 'video/mp4', 'mov': 'video/quicktime'};
    res.headers.set(HttpHeaders.contentTypeHeader, types[ext] ?? 'application/octet-stream');
    res.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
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

  String _indexHtml() {
    String esc(String s) => const HtmlEscape().convert(s);
    final items = rooms
        .map((r) => '<a href="/room?id=${Uri.encodeQueryComponent(r.id)}" style="--c:#${(r.color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}">'
            '<b>${esc(r.name)}</b><span>${esc(Room.modes[r.mode] ?? r.mode)}</span></a>')
        .join();
    return '''<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>SoleXpro rooms</title><style>
body{margin:0;min-height:100vh;font-family:-apple-system,system-ui,sans-serif;color:#fff;background:linear-gradient(135deg,#151A3D,#3B2A8C);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:24px}
h1{font-weight:700;letter-spacing:.5px;margin:0}p{opacity:.7;margin:0}
.g{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:16px;width:min(900px,92vw)}
a{display:flex;flex-direction:column;gap:6px;padding:22px;border-radius:18px;background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.14);border-left:6px solid var(--c);color:#fff;text-decoration:none;transition:transform .2s}
a:hover{transform:translateY(-3px)}span{opacity:.7;font-size:14px}
</style></head><body><h1>SoleXpro rooms</h1><p>Choose the room this screen is in. Then make the browser full screen.</p><div class="g">$items</div></body></html>''';
  }

  // ------------------------------------------------------------------ campuses (over the church server)

  bool get campusReady => Get.isRegistered<Account>() && Account.to.signedIn.value && Account.to.server.value.isNotEmpty;

  /// This laptop follows the main campus: what it puts up appears here, in this laptop's theme.
  void setFollowing(bool on) {
    following.value = on;
    _box.write('campus_follow', on);
    _campusPoll?.cancel();
    if (on) {
      campusStatus.value = campusReady ? 'Following the main campus' : 'Sign in to the church server (Settings › Church account) to follow the main campus';
      _campusPoll = Timer.periodic(const Duration(seconds: 2), (_) => _pollCampus());
      ActivityLog.to.add('rooms', 'Following the main campus');
    } else {
      campusStatus.value = '';
    }
  }

  Future<void> _pollCampus() async {
    if (!campusReady) {
      campusStatus.value = 'Sign in to the church server to follow the main campus';
      return;
    }
    try {
      final r = await Account.to.api.get('/connect/live');
      final live = r['live'];
      if (live is! Map) {
        campusStatus.value = 'Following · the main campus has nothing on the screens';
        return;
      }
      final at = (live['at'] as num?)?.toInt() ?? 0;
      campusStatus.value = 'Following · ${live['title'] ?? ''}';
      if (at == _campusAt) return;
      _campusAt = at;
      _showCampus(Map<String, dynamic>.from(live));
    } catch (e) {
      campusStatus.value = 'Cannot reach the church server: $e';
    }
  }

  void _showCampus(Map<String, dynamic> live) {
    final p = Presenter.to;
    final text = '${live['text'] ?? ''}';
    final title = '${live['title'] ?? ''}';
    campusLast.value = text.isEmpty ? '(clear)' : text.split('\n').first;
    if (text.trim().isEmpty) {
      if (!p.clearText.value) p.toggleClearText();
      return;
    }
    final kind = switch ('${live['kind']}') { 'scripture' => ScheduleKind.scripture, _ => ScheduleKind.song };
    final group = '${live['group'] ?? ''}';
    final item = ScheduleItem(
      id: 'campus-${live['at']}',
      kind: kind,
      title: title.isEmpty ? 'Main campus' : title,
      subtitle: 'From the main campus',
      slides: [SlideData(group: group, text: text, footer: kind == ScheduleKind.scripture ? group : title)],
    );
    p.goLive(item, 0);
  }

  @override
  void onClose() {
    _delayTick?.cancel();
    _campusPoll?.cancel();
    _server?.close(force: true);
    super.onClose();
  }

  /// For the hub's address list.
  static Future<List<String>> addresses() => HubServer.localAddresses();
}
