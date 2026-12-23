import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';

import '../core/config.dart';
import '../data/led.dart';
import '../data/models.dart';

/// Inside an output window (main screen or stage display): listens to the operator's laptop.
class OutputClient extends GetxController {
  OutputClient({required this.role, required this.name, this.ledId = ''});

  /// 'output' (main screen), 'stage' or 'led'.
  final String role;
  final String name;

  /// LED output windows: the LED output this window draws.
  final String ledId;

  final Rx<LiveState> live = const LiveState().obs;

  /// The LED wall: layouts live, outputs, and the emergency message (main and stage use it too).
  final Rx<LedSnapshot> led = LedSnapshot.empty.obs;
  final RxBool connected = false.obs;

  /// Live captions: what the preacher is saying, when the operator shows it on this screen ({on, text, …}).
  final RxMap<String, dynamic> caption = <String, dynamic>{}.obs;

  /// Extra parts of the state from features (band view, follow-along…), by key.
  final RxMap<String, dynamic> extras = <String, dynamic>{}.obs;

  WebSocket? _ws;
  Timer? _retry;
  bool _closed = false;

  @override
  void onInit() {
    super.onInit();
    _connect();
  }

  Future<void> _connect() async {
    if (_closed) return;
    try {
      final ws = await WebSocket.connect('ws://127.0.0.1:${AppConfig.port}/ws').timeout(const Duration(seconds: 4));
      _ws = ws;
      ws.add(jsonEncode({'type': 'hello', 'role': role, 'name': name, if (ledId.isNotEmpty) 'led': ledId}));
      stdout.writeln('Connected to the operator ($role)');
      connected.value = true;
      ws.listen(_onData, onDone: _lost, onError: (_) => _lost(), cancelOnError: true);
    } catch (e) {
      stdout.writeln('Waiting for the operator… ($e)');
      _lost();
    }
  }

  void _onData(dynamic data) {
    try {
      final m = Map<String, dynamic>.from(jsonDecode(data as String) as Map);
      if (m['type'] == 'state' && m['live'] is Map) {
        live.value = LiveState.fromJson(Map<String, dynamic>.from(m['live'] as Map));
      }
      if (m['type'] == 'state' && m['led'] is Map) {
        led.value = LedSnapshot.fromJson(Map<String, dynamic>.from(m['led'] as Map));
      }
      if (m['type'] == 'state') {
        if (m['cap'] is Map) caption.assignAll(Map<String, dynamic>.from(m['cap'] as Map));
        for (final key in const ['band', 'follow', 'stream', 'props', 'test', 'geom']) {
          if (m[key] is Map) extras[key] = Map<String, dynamic>.from(m[key] as Map);
        }
      }
      if (m['type'] == 'cap') caption.assignAll(m);
    } catch (_) {}
  }

  void _lost() {
    connected.value = false;
    _ws = null;
    _retry?.cancel();
    if (!_closed) _retry = Timer(const Duration(seconds: 2), _connect);
  }

  @override
  void onClose() {
    _closed = true;
    _retry?.cancel();
    _ws?.close();
    super.onClose();
  }
}
