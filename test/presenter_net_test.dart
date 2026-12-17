import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/hub_server.dart';
import 'package:soledayo_prox/services/presenter_beacon.dart';

/// Phones and other laptops finding this laptop and talking to it (docs/presenter-protocol.md).
void main() {
  late HubServer hub;
  final commands = <(Map<String, dynamic>, HubClient)>[];

  setUp(() async {
    commands.clear();
    hub = HubServer(
      port: 0,
      pin: () => '4821',
      snapshot: () => {'live': {'text': 'Amazing grace'}},
      onCommand: (m, from) => commands.add((m, from)),
      info: () => {'name': 'Main laptop', 'version': '0.1.0', 'features': ['core', 'bible'], 'id': 'sx-1'},
    );
    expect(await hub.start(), isTrue);
  });

  tearDown(() => hub.stop());

  test('GET /info says who the laptop is', () async {
    final c = HttpClient();
    final res = await (await c.getUrl(Uri.parse('http://127.0.0.1:${hub.boundPort}/info'))).close();
    final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
    expect(j['app'], 'SoleXpro');
    expect(j['proto'], hubProto);
    expect(j['name'], 'Main laptop');
    expect(j['features'], ['core', 'bible']);
    expect(j['port'], hub.boundPort);
    expect(j.containsKey('pin'), isFalse); // never the PIN itself
    c.close();
  });

  test('a phone says what it is and gets the laptop details with its answer', () async {
    final ws = await WebSocket.connect('ws://127.0.0.1:${hub.boundPort}/ws');
    final got = StreamController<Map>();
    ws.listen((d) => got.add(jsonDecode(d as String) as Map));
    final next = StreamIterator(got.stream);
    ws.add(jsonEncode({'type': 'hello', 'role': 'remote', 'app': 'SOLEDAYO Connect', 'version': '1.0.0', 'proto': 1, 'name': 'Ade', 'pin': '4821'}));
    expect(await next.moveNext(), isTrue);
    expect(next.current['type'], 'auth');
    expect(next.current['ok'], isTrue);
    expect(next.current['proto'], hubProto);
    expect(next.current['name'], 'Main laptop');
    expect(await next.moveNext(), isTrue);
    expect(next.current['type'], 'state');
    final phone = hub.clients.single;
    expect(phone.app, 'SOLEDAYO Connect');
    expect(phone.proto, 1);
    await ws.close();
  });

  test('a phone through the church server can send commands without a socket', () {
    final c = HubClient.relayed('cloud-7', name: 'Ade (phone)');
    expect(c.canControl, isTrue);
    expect(c.role, 'remote');
    c.send('{"type":"notice"}'); // nowhere to send: nothing breaks
  });

  test('announcements from other SoleXpro laptops are read, anything else ignored', () {
    final f = PresenterBeacon.parse({'app': 'SoleXpro', 'proto': 1, 'id': 'sx-2', 'name': 'Overflow', 'port': 4646, 'version': '0.1.0'}, '192.168.1.30', 1000)!;
    expect(f.name, 'Overflow');
    expect(f.address, '192.168.1.30');
    expect(PresenterBeacon.parse({'app': 'SOLEDAYO X', 'port': 4545}, '192.168.1.31', 1000), isNull);
    final odd = PresenterBeacon.parse({'app': 'SoleXpro', 'port': 5000}, '10.0.0.2', 1000)!;
    expect(odd.address, '10.0.0.2:5000');
  });
}
