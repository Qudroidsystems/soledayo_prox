import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'hub_server.dart';

/// A SoleXpro laptop seen on the church Wi-Fi.
class FoundPresenter {
  FoundPresenter({required this.host, required this.port, required this.name, required this.id, required this.version, required this.proto, required this.seenMs});

  final String host;
  final int port;
  final String name;
  final String id;
  final String version;
  final int proto;
  int seenMs;

  /// "192.168.1.20:4646", for the join box.
  String get address => port == 4646 ? host : '$host:$port';
}

/// SoleXpro says it is here on the Wi-Fi (UDP broadcast on port 4647, every two seconds), and listens
/// for other SoleXpro laptops, so a second operator or a phone can pick the main laptop from a list
/// instead of typing its address. SOLEDAYO X (the timer) does the same on 4547.
///
/// The message is JSON: {"app":"SoleXpro","proto":1,"id":"…","name":"Main laptop","port":4646,"version":"0.1.0"}
class PresenterBeacon {
  PresenterBeacon({required this.id, required this.name, required this.port, required this.version});

  static const discoveryPort = 4647;

  /// This laptop's own id (its announcements are not listed as found).
  final String id;
  String Function() name;
  int Function() port;
  final String version;

  /// Other SoleXpro laptops heard in the last 8 seconds, by address.
  final Map<String, FoundPresenter> found = {};

  /// Called when the list of found laptops changes.
  void Function()? onChange;

  RawDatagramSocket? _udp;
  Timer? _tick;

  Future<void> start() async {
    if (_udp != null) return;
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
      _udp!.broadcastEnabled = true;
      _udp!.listen((e) {
        if (e == RawSocketEvent.read) _heard(_udp?.receive());
      });
    } catch (_) {
      // Port in use: still announce from any port, typing the address still works.
      try {
        _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        _udp!.broadcastEnabled = true;
      } catch (_) {
        return;
      }
    }
    _tick = Timer.periodic(const Duration(seconds: 2), (_) => _announce());
    _announce();
  }

  void stop() {
    _tick?.cancel();
    _tick = null;
    _udp?.close();
    _udp = null;
  }

  Map<String, dynamic> get message => {'app': 'SoleXpro', 'proto': hubProto, 'id': id, 'name': name(), 'port': port(), 'version': version};

  void _announce() {
    final u = _udp;
    if (u == null) return;
    final bytes = utf8.encode(jsonEncode(message));
    try {
      u.send(bytes, InternetAddress('255.255.255.255'), discoveryPort);
    } catch (_) {}
    // Drop laptops not heard for a while.
    final now = DateTime.now().millisecondsSinceEpoch;
    final before = found.length;
    found.removeWhere((_, f) => now - f.seenMs > 8000);
    if (found.length != before) onChange?.call();
  }

  void _heard(Datagram? d) {
    if (d == null) return;
    try {
      final m = Map<String, dynamic>.from(jsonDecode(utf8.decode(d.data)) as Map);
      final f = parse(m, d.address.address, DateTime.now().millisecondsSinceEpoch);
      if (f == null || f.id == id) return;
      final isNew = !found.containsKey(f.host) || found[f.host]!.name != f.name;
      found[f.host] = f;
      if (isNew) onChange?.call();
    } catch (_) {}
  }

  /// A SoleXpro announcement, or null for anything else.
  static FoundPresenter? parse(Map<String, dynamic> m, String host, int nowMs) {
    if (m['app'] != 'SoleXpro') return null;
    return FoundPresenter(
      host: host,
      port: (m['port'] as num?)?.toInt() ?? 4646,
      name: '${m['name'] ?? 'SoleXpro'}',
      id: '${m['id'] ?? ''}',
      version: '${m['version'] ?? ''}',
      proto: (m['proto'] as num?)?.toInt() ?? 1,
      seenMs: nowMs,
    );
  }
}
