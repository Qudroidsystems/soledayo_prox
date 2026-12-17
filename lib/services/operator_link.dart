import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';

import '../core/config.dart';
import '../core/storage.dart';
import '../data/models.dart';
import '../data/slide_theme.dart';
import 'media_store.dart';

/// What an operator may put on the screens.
class OperatorLanes {
  OperatorLanes._();

  static const names = {
    'all': 'Everything',
    'songs': 'Songs',
    'scripture': 'Scripture',
    'media': 'Media and slides',
    'support': 'Messages and name tags only',
  };

  static String label(String lane) => names[lane] ?? names['all']!;

  /// May an operator in [lane] put an item of [kind] live?
  static bool allows(String lane, ScheduleKind kind) => switch (lane) {
        'songs' => kind == ScheduleKind.song,
        'scripture' => kind == ScheduleKind.scripture,
        'media' => kind == ScheduleKind.media || kind == ScheduleKind.presentation,
        'support' => false,
        _ => true,
      };
}

/// A message between operators ("Pastor is coming up", "Next song: Way Maker").
class OperatorChat {
  const OperatorChat(this.from, this.text, this.at);

  final String from;
  final String text;
  final DateTime at;
}

/// This laptop joined to the main SoleXpro (the one with the screens) as a second operator.
///
/// The joined laptop keeps its own library, schedule and preview; going live, next / previous,
/// clear, logo, black, backgrounds, name tags and stage messages are sent to the main laptop,
/// and the Live panel shows what the main laptop shows. Pictures and videos the main laptop does
/// not have are copied to it first.
class OperatorLink extends GetxService {
  static OperatorLink get to => Get.find();

  /// Asked to be joined (stays true while reconnecting).
  final RxBool joined = false.obs;

  /// The link is up and the PIN was accepted.
  final RxBool connected = false.obs;
  final RxString status = ''.obs;
  final RxString host = ''.obs;
  final RxString name = ''.obs;
  final RxString lane = 'all'.obs;

  /// The main laptop's latest state (see Presenter.mirror).
  void Function(Map<String, dynamic> state)? onState;

  /// Notices from the main laptop ("Waiting for the main operator to approve").
  void Function(String text)? onNotice;

  final RxList<OperatorChat> chat = <OperatorChat>[].obs;

  WebSocket? _ws;
  Timer? _retry;
  Timer? _ping;
  String _pin = '';
  int _attempt = 0;

  Future<OperatorLink> start() async {
    host.value = Store.joinHost;
    name.value = Store.joinName;
    lane.value = Store.joinLane;
    return this;
  }

  /// Joins the main laptop at [address] ("192.168.1.20" or "192.168.1.20:4646").
  Future<void> join({required String address, required String pin, required String operatorName, required String operatorLane}) async {
    await leave();
    host.value = address.trim();
    name.value = operatorName.trim().isEmpty ? Platform.localHostname : operatorName.trim();
    lane.value = operatorLane;
    _pin = pin.trim();
    Store.setJoinHost(host.value);
    Store.setJoinName(name.value);
    Store.setJoinLane(lane.value);
    joined.value = true;
    _attempt = 0;
    await _connect();
  }

  Future<void> leave() async {
    joined.value = false;
    connected.value = false;
    _retry?.cancel();
    _ping?.cancel();
    final ws = _ws;
    _ws = null;
    try {
      await ws?.close();
    } catch (_) {}
    status.value = '';
  }

  /// "host:port" with the default port added.
  static String withPort(String address) {
    final a = address.trim().replaceFirst(RegExp(r'^(ws|http)s?://'), '').replaceAll(RegExp(r'/.*$'), '');
    return a.contains(':') ? a : '$a:${AppConfig.port}';
  }

  Future<void> _connect() async {
    if (!joined.value) return;
    status.value = _attempt == 0 ? 'Connecting to ${host.value}…' : 'Reconnecting to ${host.value}…';
    try {
      final ws = await WebSocket.connect('ws://${withPort(host.value)}/ws').timeout(const Duration(seconds: 6));
      _ws = ws;
      ws.add(jsonEncode({'type': 'hello', 'role': 'operator', 'name': name.value, 'pin': _pin, 'lane': lane.value}));
      ws.listen(_onMessage, onDone: _lost, onError: (_) => _lost(), cancelOnError: true);
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 10), (_) => _send({'type': 'ping'}));
    } catch (e) {
      _lost();
    }
  }

  void _lost() {
    _ws = null;
    _ping?.cancel();
    final was = connected.value;
    connected.value = false;
    if (!joined.value) return;
    if (was) _notice('Lost the link to the main laptop; trying again');
    _attempt++;
    status.value = 'Not connected to ${host.value}; trying again…';
    _retry?.cancel();
    _retry = Timer(Duration(seconds: _attempt < 4 ? 2 : 5), _connect);
  }

  void _onMessage(dynamic data) {
    Map<String, dynamic> m;
    try {
      m = Map<String, dynamic>.from(jsonDecode(data as String) as Map);
    } catch (_) {
      return;
    }
    switch (m['type']) {
      case 'auth':
        if (m['ok'] == true) {
          connected.value = true;
          _attempt = 0;
          status.value = 'Joined ${host.value} · ${OperatorLanes.label(lane.value)}';
        } else {
          status.value = 'The main laptop did not accept the PIN';
          joined.value = false;
        }
      case 'state':
        onState?.call(m);
      case 'lane':
        lane.value = '${m['lane'] ?? 'all'}';
        Store.setJoinLane(lane.value);
        status.value = 'Joined ${host.value} · ${OperatorLanes.label(lane.value)}';
        _notice('The main operator set your part to ${OperatorLanes.label(lane.value)}');
      case 'notice':
        _notice('${m['text'] ?? ''}');
      case 'chat':
        chat.insert(0, OperatorChat('${m['from'] ?? ''}', '${m['text'] ?? ''}', DateTime.now()));
        if (chat.length > 50) chat.removeRange(50, chat.length);
        if ('${m['from']}' != name.value) _notice('${m['from']}: ${m['text']}');
      case 'removed':
        _notice('The main operator removed this laptop');
        leave();
    }
  }

  void _notice(String t) {
    if (t.isNotEmpty) onNotice?.call(t);
  }

  void _send(Map<String, dynamic> m) {
    try {
      _ws?.add(jsonEncode(m));
    } catch (_) {}
  }

  /// A command for the main laptop (same as the phone remote's: next, prev, goto, clear, logo, black…).
  bool command(String cmd, [Map<String, dynamic> extra = const {}]) {
    if (!joined.value) return false;
    if (!connected.value) {
      _notice('Not connected to the main laptop');
      return true;
    }
    _send({'type': 'cmd', 'cmd': cmd, ...extra});
    return true;
  }

  void say(String text) {
    if (text.trim().isEmpty) return;
    command('op.chat', {'text': text.trim()});
  }

  /// Sends [item] to the main laptop's screens, at [slide], in [theme] (copying its pictures first).
  Future<void> goLive(ScheduleItem item, List<SlideData> slides, int slide, SlideTheme theme) async {
    if (!connected.value) {
      _notice('Not connected to the main laptop');
      return;
    }
    await sendMedia(mediaOf(slides, theme));
    command('op.live', {
      'item': payload(item, slides),
      'slide': slide,
      'theme': theme.toJson(),
    });
  }

  /// The item as the main laptop needs it: its slides written out (songs are not in its library).
  static Map<String, dynamic> payload(ScheduleItem item, List<SlideData> slides) => ScheduleItem(
        id: item.id,
        kind: item.kind,
        title: item.title,
        subtitle: item.subtitle,
        slides: slides,
      ).toJson();

  /// Picture and video files an item needs.
  static Set<String> mediaOf(List<SlideData> slides, SlideTheme? theme) => {
        for (final s in slides)
          if (s.media.isNotEmpty) s.media,
        if (theme != null && theme.bgMedia.isNotEmpty) theme.bgMedia,
        // A deck designed in SoleXpro: its design (timing) and title go too, after the pictures.
        for (final s in slides)
          if (s.media.startsWith('pres_') && s.media.contains('/')) ...[
            '${s.media.substring(0, s.media.indexOf('/'))}/meta.json',
            '${s.media.substring(0, s.media.indexOf('/'))}/design.json',
          ],
      };

  /// The PIN this laptop joined with (for the main laptop's /api/op/… calls).
  String get pin => _pin;

  /// Copies files the main laptop does not have yet.
  Future<void> sendMedia(Iterable<String> files) async {
    final base = 'http://${withPort(host.value)}';
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      for (final rel in files) {
        if (!MediaStore.isSafe(rel)) continue;
        final f = MediaStore.fileOf(rel);
        if (!await f.exists()) continue;
        final url = Uri.parse('$base/media/${Uri.encodeComponent(rel)}');
        try {
          final head = await (await http.headUrl(url)).close();
          await head.drain<void>();
          if (head.statusCode == 200) continue;
          status.value = 'Copying ${rel.split('/').last} to the main laptop…';
          final req = await http.postUrl(Uri.parse('$base/upload?name=${Uri.encodeComponent(rel)}'));
          req.headers.set('x-prox-pin', _pin);
          req.contentLength = await f.length();
          await req.addStream(f.openRead());
          final res = await req.close();
          await res.drain<void>();
          if (res.statusCode != 200) _notice('Could not copy ${rel.split('/').last} to the main laptop');
        } catch (_) {
          _notice('Could not copy ${rel.split('/').last} to the main laptop');
        }
      }
    } finally {
      http.close();
      if (connected.value) status.value = 'Joined ${host.value} · ${OperatorLanes.label(lane.value)}';
    }
  }

  @override
  void onClose() {
    leave();
    super.onClose();
  }
}
