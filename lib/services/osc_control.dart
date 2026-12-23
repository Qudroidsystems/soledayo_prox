import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'cue_macros.dart';
import 'hardware_control.dart';

/// One OSC message: an address ("/xpro/next") and its arguments (int, double, String or bool).
class OscMessage {
  const OscMessage(this.address, [this.args = const []]);

  final String address;
  final List<Object> args;

  @override
  String toString() => args.isEmpty ? address : '$address ${args.join(' ')}';
}

/// Open Sound Control over UDP: the codec. Messages and bundles; types i f s T F N h d (blobs are skipped).
class Osc {
  Osc._();

  static void _str(BytesBuilder b, String s) {
    final bytes = utf8.encode(s);
    b.add(bytes);
    b.add(List.filled(4 - bytes.length % 4, 0));
  }

  static Uint8List encode(OscMessage m) {
    final b = BytesBuilder();
    _str(b, m.address);
    final tags = StringBuffer(',');
    final data = BytesBuilder();
    for (final a in m.args) {
      switch (a) {
        case bool v:
          tags.write(v ? 'T' : 'F');
        case int v:
          tags.write('i');
          data.add((ByteData(4)..setInt32(0, v)).buffer.asUint8List());
        case double v:
          tags.write('f');
          data.add((ByteData(4)..setFloat32(0, v)).buffer.asUint8List());
        default:
          tags.write('s');
          _str(data, '$a');
      }
    }
    _str(b, tags.toString());
    b.add(data.takeBytes());
    return b.takeBytes();
  }

  /// Every message in [packet] (a bundle can hold several, and bundles inside bundles).
  static List<OscMessage> decode(Uint8List packet) {
    final out = <OscMessage>[];
    _decode(ByteData.sublistView(packet), out, 0);
    return out;
  }

  static void _decode(ByteData d, List<OscMessage> out, int depth) {
    if (d.lengthInBytes < 4 || depth > 8) return;
    var i = 0;
    String readStr() {
      final start = i;
      while (i < d.lengthInBytes && d.getUint8(i) != 0) {
        i++;
      }
      final s = utf8.decode(Uint8List.sublistView(d, start, i), allowMalformed: true);
      i = (i + 4) & ~3;
      return s;
    }

    final address = readStr();
    if (address == '#bundle') {
      i += 8; // time tag: everything runs now
      while (i + 4 <= d.lengthInBytes) {
        final size = d.getInt32(i);
        i += 4;
        if (size <= 0 || i + size > d.lengthInBytes) return;
        _decode(ByteData.sublistView(d, i, i + size), out, depth + 1);
        i += size;
      }
      return;
    }
    if (!address.startsWith('/')) return;
    final args = <Object>[];
    if (i < d.lengthInBytes && d.getUint8(i) == 0x2C) {
      final tags = readStr();
      for (final t in tags.substring(1).split('')) {
        if (t == 'T' || t == 'F' || t == 'N' || t == 'I') {
          if (t == 'T' || t == 'F') args.add(t == 'T');
          continue;
        }
        final need = switch (t) { 'h' || 'd' || 't' => 8, 's' || 'S' || 'b' => 0, _ => 4 };
        if (i + need > d.lengthInBytes) break;
        switch (t) {
          case 'i':
            args.add(d.getInt32(i));
            i += 4;
          case 'f':
            args.add(d.getFloat32(i));
            i += 4;
          case 'h':
            args.add(d.getInt64(i));
            i += 8;
          case 'd':
            args.add(d.getFloat64(i));
            i += 8;
          case 's' || 'S':
            args.add(readStr());
          case 'b':
            if (i + 4 > d.lengthInBytes) return;
            final n = d.getInt32(i);
            i = (i + 4 + n + 3) & ~3;
          default:
            i += need; // c, r, m, t: not used here
        }
      }
    }
    out.add(OscMessage(address, args));
  }
}

/// OSC control (Tools › Controllers › OSC): lighting and sound desks, TouchOSC, QLab and Companion can
/// drive SoleXpro, and SoleXpro can tell them what is live. Cues can also send OSC (the "Send OSC" step),
/// so one cue changes the slides, the lights and the sound together.
///
/// Received (the /xpro at the start is optional; a 0 or false argument is a button let go and is ignored):
///   /xpro/next  /xpro/prev  /xpro/black  /xpro/logo  /xpro/clear  … any action in Tools › Controllers
///   /xpro/item 3          schedule item 3 live
///   /xpro/slide 2         slide 2 of what is live
///   /xpro/cue "Sermon"    a cue by name, or by its number in the Cues panel (/xpro/cue 2)
///   /xpro/message "Text"  a message on the screen
///   /xpro/ping            answered with /xpro/pong to the sender
/// Sent to the feedback address when they change:
///   /xpro/live "Amazing Grace"  /xpro/slide 2  /xpro/slides 6  /xpro/black 0|1  /xpro/logo 0|1  /xpro/clear 0|1
class OscControl extends GetxService {
  static OscControl get to => Get.isRegistered<OscControl>() ? Get.find() : Get.put(OscControl(), permanent: true);

  static final GetStorage _box = GetStorage();
  static const _key = 'osc_v1';

  final RxBool enabled = false.obs;
  final RxInt port = 8030.obs;

  /// Only these addresses may send commands (comma separated); empty = any device on the local network.
  final RxString allowFrom = ''.obs;

  /// Where to send what is live ('' = nowhere).
  final RxString feedbackHost = ''.obs;
  final RxInt feedbackPort = 9030.obs;

  /// "Listening on 8030", or what went wrong.
  final RxString status = 'Off'.obs;

  /// The last messages received, newest first, for the dialog.
  final RxList<String> recent = <String>[].obs;

  RawDatagramSocket? _sock;
  Worker? _watch;
  Timer? _debounce;
  final Map<String, Object> _sent = {};

  OscControl watch() {
    try {
      final j = _box.read<Map>(_key);
      if (j != null) {
        enabled.value = j['on'] == true;
        port.value = ((j['port'] as num?)?.toInt() ?? 8030).clamp(1024, 65535);
        allowFrom.value = '${j['allow'] ?? ''}';
        feedbackHost.value = '${j['fbHost'] ?? ''}';
        feedbackPort.value = ((j['fbPort'] as num?)?.toInt() ?? 9030).clamp(1, 65535);
      }
    } catch (_) {}
    _watch = ever(Presenter.to.version, (_) => _feedbackSoon());
    if (enabled.value) start();
    return this;
  }

  void save() => _box.write(_key, {
        'on': enabled.value,
        'port': port.value,
        'allow': allowFrom.value,
        'fbHost': feedbackHost.value,
        'fbPort': feedbackPort.value,
      });

  Future<void> setEnabled(bool on) async {
    enabled.value = on;
    save();
    if (on) {
      await start();
    } else {
      stop();
    }
  }

  Future<void> setPort(int p) async {
    port.value = p.clamp(1024, 65535);
    save();
    if (enabled.value) await start();
  }

  Future<void> start() async {
    stop();
    try {
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port.value, reuseAddress: true);
      _sock = s;
      s.listen((e) {
        if (e != RawSocketEvent.read) return;
        Datagram? d;
        while ((d = s.receive()) != null) {
          _onPacket(d!);
        }
      });
      status.value = 'Listening on port ${port.value}';
      _sent.clear();
      _feedbackSoon();
    } catch (e) {
      status.value = 'Could not listen on port ${port.value}: another program may be using it';
    }
  }

  void stop() {
    _sock?.close();
    _sock = null;
    if (!enabled.value) status.value = 'Off';
  }

  @override
  void onClose() {
    _watch?.dispose();
    _debounce?.cancel();
    stop();
    super.onClose();
  }

  // ------------------------------------------------------------------ receiving

  bool _allowed(InternetAddress from) {
    final list = allowFrom.value.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    if (list.isNotEmpty) return list.contains(from.address);
    return isLocal(from);
  }

  /// This computer, or a private address on the church network (10.x, 172.16–31.x, 192.168.x, 169.254.x).
  static bool isLocal(InternetAddress a) {
    if (a.isLoopback || a.isLinkLocal) return true;
    if (a.type != InternetAddressType.IPv4) return false;
    final b = a.rawAddress;
    return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168);
  }

  void _onPacket(Datagram d) {
    if (!_allowed(d.address)) {
      _log('${d.address.address}: ignored (not allowed)');
      return;
    }
    for (final m in Osc.decode(d.data)) {
      _log('${d.address.address}: $m');
      handle(m, from: d.address, fromPort: d.port);
    }
  }

  void _log(String line) {
    recent.insert(0, line);
    if (recent.length > 12) recent.removeRange(12, recent.length);
  }

  /// Runs one message. Returns false when the address means nothing here.
  bool handle(OscMessage m, {InternetAddress? from, int fromPort = 0}) {
    var path = m.address.toLowerCase();
    for (final prefix in const ['/xpro', '/solexpro', '/soledayo']) {
      if (path == prefix) path = '/';
      if (path.startsWith('$prefix/')) path = path.substring(prefix.length);
    }
    final parts = path.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return false;
    final a0 = m.args.isEmpty ? null : m.args.first;
    int? num0() => switch (a0) { int v => v, double v => v.round(), String v => int.tryParse(v.trim()), _ => null };
    // A button let go (0 / false) does nothing, so a press is not run twice.
    final released = a0 == false || (a0 is num && a0 == 0);
    final p = Presenter.to;
    final head = parts.first;
    final by = 'OSC';

    switch (head) {
      case 'ping':
        if (from != null && fromPort > 0) _sendTo(from.address, fromPort, const OscMessage('/xpro/pong'));
        return true;
      case 'item' || 'slide' || 'goto':
        final n = parts.length > 1 ? int.tryParse(parts[1]) : num0();
        if (n == null || n < 1) return false;
        p.command({'cmd': head == 'item' ? 'item' : 'goto', 'index': n - 1}, by: by);
        HardwareControl.to.last.value = 'OSC · ${head == 'item' ? 'item' : 'slide'} $n';
        return true;
      case 'message':
        final text = parts.length > 1 ? parts.sublist(1).join(' ') : '${a0 ?? ''}';
        p.command({'cmd': 'message', 'text': text}, by: by);
        return true;
      case 'cue':
        if (released && parts.length < 2) return true;
        final key = parts.length > 1 ? parts.sublist(1).join('/') : '${a0 ?? ''}';
        final cues = CueMacros.to.cues;
        final n = int.tryParse(key.trim());
        final cue = n != null && n >= 1 && n <= cues.length
            ? cues[n - 1]
            : cues.firstWhereOrNull((c) => c.name.toLowerCase() == key.trim().toLowerCase() || c.id == key.trim());
        if (cue == null) return false;
        CueMacros.to.run(cue);
        return true;
      case 'action':
        if (released || parts.length < 2) return released;
        return HardwareControl.to.run(parts.sublist(1).join('/'), by: by);
      default:
        if (released) return true;
        return HardwareControl.to.run(parts.join('/'), by: by);
    }
  }

  // ------------------------------------------------------------------ sending

  /// Sends one message (used by the "Send OSC" cue step and the dialog's test button).
  Future<bool> send(String host, int port, String address, List<Object> args) async {
    if (host.trim().isEmpty || port <= 0 || !address.startsWith('/')) return false;
    return _sendTo(host.trim(), port, OscMessage(address, args));
  }

  Future<bool> _sendTo(String host, int port, OscMessage m) async {
    try {
      InternetAddress? addr = InternetAddress.tryParse(host);
      addr ??= (await InternetAddress.lookup(host).timeout(const Duration(seconds: 2))).first;
      final sock = _sock ?? await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      if (addr.address == '255.255.255.255' || addr.address.endsWith('.255')) sock.broadcastEnabled = true;
      sock.send(Osc.encode(m), addr, port);
      if (_sock == null) sock.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// "3 · 1.5 · hello · true" → [3, 1.5, 'hello', true]. Quoted words stay together.
  static List<Object> parseArgs(String text) {
    final out = <Object>[];
    final re = RegExp(r'"([^"]*)"|(\S+)');
    for (final m in re.allMatches(text)) {
      if (m.group(1) != null) {
        out.add(m.group(1)!);
        continue;
      }
      final w = m.group(2)!;
      if (w == 'true' || w == 'false') {
        out.add(w == 'true');
      } else if (int.tryParse(w) != null) {
        out.add(int.parse(w));
      } else if (double.tryParse(w) != null) {
        out.add(double.parse(w));
      } else {
        out.add(w);
      }
    }
    return out;
  }

  void _feedbackSoon() {
    if (!enabled.value || feedbackHost.value.trim().isEmpty) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 60), _feedback);
  }

  void _feedback() {
    final p = Presenter.to;
    final now = <String, Object>{
      '/xpro/live': p.liveItem.value?.title ?? '',
      '/xpro/slide': p.liveSlide.value + 1,
      '/xpro/slides': p.liveSlides.length,
      '/xpro/black': p.black.value ? 1 : 0,
      '/xpro/logo': p.logo.value ? 1 : 0,
      '/xpro/clear': p.clearText.value ? 1 : 0,
    };
    for (final e in now.entries) {
      if (_sent[e.key] == e.value) continue;
      _sent[e.key] = e.value;
      _sendTo(feedbackHost.value, feedbackPort.value, OscMessage(e.key, [e.value]));
    }
  }

  /// Sends everything again (after the feedback address changes).
  void resendFeedback() {
    _sent.clear();
    _feedbackSoon();
  }
}
