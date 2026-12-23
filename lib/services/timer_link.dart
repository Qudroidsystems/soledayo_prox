import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What SOLEDAYO X is timing right now, as seen from SoleXpro.
class LinkedTimer {
  const LinkedTimer({
    required this.title,
    required this.anchor,
    required this.next,
    required this.running,
    required this.remainingMs,
    required this.endLocalMs,
    required this.warnMs,
    required this.dangerMs,
    this.index = 0,
    this.segments = const [],
    this.serviceTitle = '',
  });

  /// The segment ("Sermon"), its minister / anchor, and the one after it.
  final String title;
  final String anchor;
  final String next;
  final bool running;

  /// Left when the message arrived (paused) …
  final int remainingMs;

  /// … or, while running, the moment (on this computer's clock) it reaches 0:00.
  final int endLocalMs;
  final int warnMs;
  final int dangerMs;

  /// The whole rundown: (title, minutes) and which one is current.
  final int index;
  final List<(String, int)> segments;
  final String serviceTitle;

  int leftMs([int? now]) => running ? endLocalMs - (now ?? DateTime.now().millisecondsSinceEpoch) : remainingMs;
}

/// A SOLEDAYO X found on the network (it announces itself every few seconds).
class FoundTimer {
  const FoundTimer(this.host, this.port, this.name, this.seenMs);

  final String host;
  final int port;
  final String name;
  final int seenMs;

  String get label => name.isEmpty ? host : '$name ($host)';
}

/// The link to SOLEDAYO X, the church timer.
///
///  - finds it by itself: SOLEDAYO X announces itself on UDP port 4547 (same laptop or the church Wi-Fi)
///  - follows its timer: segment, time left, what is next, warning colours
///  - controls it when allowed: on the same laptop always; from another computer with SOLEDAYO X's PIN
///  - can load SoleXpro's service order into it as the rundown, and pass on stage messages
class TimerLink {
  TimerLink({required this.onChange});

  static const discoveryPort = 4547;

  /// Called whenever the timer, the connection or the list of found timers changes.
  final void Function() onChange;

  /// Typed by the operator; empty = this laptop, or the first SOLEDAYO X found on the network.
  String host = '';
  int port = 4545;
  String pin = '';
  bool enabled = true;

  bool connected = false;
  bool canControl = false;
  String? connectedTo;
  LinkedTimer? timer;
  final Map<String, FoundTimer> found = {};

  WebSocket? _ws;
  Timer? _retry;
  RawDatagramSocket? _udp;
  bool _stopped = false;
  bool _triedLocal = false;

  void start({String? host, int? port, String? pin}) {
    if (host != null) this.host = host.trim();
    if (port != null) this.port = port;
    if (pin != null) this.pin = pin.trim();
    _stopped = false;
    _triedLocal = false;
    _retry?.cancel();
    _ws?.close();
    _listenForAnnouncements();
    _connect();
  }

  void stop() {
    _stopped = true;
    _retry?.cancel();
    _ws?.close();
    _ws = null;
    _udp?.close();
    _udp = null;
    connected = false;
    canControl = false;
    timer = null;
    onChange();
  }

  // ------------------------------------------------------------------ finding it

  Future<void> _listenForAnnouncements() async {
    if (_udp != null) return;
    try {
      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
      _udp!.listen((e) {
        if (e != RawSocketEvent.read) return;
        final d = _udp?.receive();
        if (d == null) return;
        try {
          final m = Map<String, dynamic>.from(jsonDecode(utf8.decode(d.data)) as Map);
          if (m['app'] != 'SOLEDAYO X') return;
          final host = d.address.address;
          final isNew = !found.containsKey(host);
          found[host] = FoundTimer(host, (m['port'] as num?)?.toInt() ?? 4545, (m['name'] as String?) ?? '', DateTime.now().millisecondsSinceEpoch);
          if (isNew) onChange();
          // Not connected and nothing typed: use the first one found.
          if (!connected && this.host.isEmpty && _ws == null) _connect(to: host, toPort: found[host]!.port);
        } catch (_) {}
      });
    } catch (_) {
      // Port in use (another SoleXpro?): typing the address still works.
    }
  }

  // ------------------------------------------------------------------ connecting

  Future<void> _connect({String? to, int? toPort}) async {
    if (_stopped || !enabled) return;
    // Try in order: what the operator typed, this laptop, then a SOLEDAYO X that announced itself.
    var target = to ?? (host.isNotEmpty ? host : null);
    if (target == null) {
      if (!_triedLocal) {
        target = '127.0.0.1';
        _triedLocal = true;
      } else if (found.isNotEmpty) {
        final f = found.values.reduce((a, b) => a.seenMs > b.seenMs ? a : b);
        target = f.host;
        toPort = f.port;
      } else {
        target = '127.0.0.1';
      }
    }
    final p = toPort ?? port;
    try {
      final ws = await WebSocket.connect('ws://$target:$p').timeout(const Duration(seconds: 3));
      _ws = ws;
      ws.add(jsonEncode({'type': 'hello', 'role': 'controller', 'name': 'SoleXpro', if (pin.isNotEmpty) 'pin': pin}));
      connected = true;
      connectedTo = target == '127.0.0.1' ? 'this laptop' : target;
      onChange();
      ws.listen(_onData, onDone: _lost, onError: (_) => _lost(), cancelOnError: true);
    } catch (_) {
      _ws = null;
      _lost();
    }
  }

  void _lost() {
    final was = connected || timer != null;
    connected = false;
    canControl = false;
    timer = null;
    _ws = null;
    if (was) onChange();
    _retry?.cancel();
    // Quietly keep trying: SOLEDAYO X may be opened later.
    if (!_stopped && enabled) _retry = Timer(Duration(seconds: _triedLocal && found.isEmpty ? 5 : 2), () => _connect());
  }

  void _onData(dynamic data) {
    try {
      final m = Map<String, dynamic>.from(jsonDecode(data as String) as Map);
      switch (m['type']) {
        case 'auth':
          canControl = m['canControl'] == true;
          onChange();
        case 'state':
          timer = parse(m, DateTime.now().millisecondsSinceEpoch);
          onChange();
      }
    } catch (_) {}
  }

  // ------------------------------------------------------------------ controlling it

  /// Sends a SOLEDAYO X command: start, pause, toggle, reset, next, prev, select {index}, adjust {seconds},
  /// addMessage {text, fadeAfterSec}, loadRundown {segments, title}. Returns false when not allowed.
  bool send(String action, [Map<String, dynamic> extra = const {}]) {
    final ws = _ws;
    if (ws == null || !canControl) return false;
    try {
      ws.add(jsonEncode({'type': 'command', 'action': action, ...extra}));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Replaces SOLEDAYO X's rundown: each (title, minutes) becomes a segment.
  bool loadRundown(String title, List<(String, int)> items) => send('loadRundown', {
        'title': title,
        'segments': [
          for (var i = 0; i < items.length; i++)
            {'id': 'prox${DateTime.now().millisecondsSinceEpoch}_$i', 'title': items[i].$1, 'durationSec': items[i].$2 * 60, 'anchor': '', 'showAnchor': true},
        ],
      });

  // ------------------------------------------------------------------ reading it

  /// Reads a SOLEDAYO X state message. [localNowMs] is this computer's clock when it arrived.
  static LinkedTimer? parse(Map<String, dynamic> m, int localNowMs) {
    int i(Object? v, [int d = 0]) => (v as num?)?.toInt() ?? d;
    final segments = ((m['segments'] as List?) ?? const []).whereType<Map>().toList();
    final index = i(m['currentIndex'], -1);
    if (index < 0 || index >= segments.length) return null;
    final seg = segments[index];
    final running = m['running'] == true;
    final serverNow = i(m['serverNowMs'], localNowMs);
    final started = (m['startedAtMs'] as num?)?.toInt();
    final elapsed = i(m['elapsedBeforeMs']) + (running && started != null ? serverNow - started : 0);
    final remaining = i(seg['durationSec'], 0) * 1000 - elapsed;
    final next = index + 1 < segments.length ? (segments[index + 1]['title'] as String? ?? '') : '';
    final showAnchor = seg['showAnchor'] != false;
    return LinkedTimer(
      title: seg['title'] as String? ?? '',
      anchor: showAnchor ? (seg['anchor'] as String? ?? '') : '',
      next: next,
      running: running,
      remainingMs: remaining,
      endLocalMs: localNowMs + remaining,
      warnMs: i(m['warnAtSec'], 120) * 1000,
      dangerMs: i(m['dangerAtSec'], 30) * 1000,
      index: index,
      segments: [for (final s in segments) (s['title'] as String? ?? '', (i(s['durationSec'], 0) / 60).round())],
      serviceTitle: m['serviceTitle'] as String? ?? '',
    );
  }
}
