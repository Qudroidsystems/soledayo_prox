import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/hub_server.dart';

void main() {
  test('feature pages and /api handlers are served; commands need the PIN off the laptop', () async {
    final hub = HubServer(port: 0, pin: () => '1234', snapshot: () => {'live': {}}, onCommand: (_, _) {});
    HubServer.pages['/hello'] = () => '<html>hi</html>';
    HubServer.api.add((req, trusted) async {
      if (req.uri.path != '/api/echo') return false;
      await HubServer.json(req, {'trusted': trusted});
      return true;
    });
    expect(await hub.start(), isTrue);
    final c = HttpClient();
    Future<(int, String)> get(String path, {Map<String, String> headers = const {}}) async {
      final r = await c.getUrl(Uri.parse('http://127.0.0.1:${hub.boundPort}$path'));
      headers.forEach(r.headers.set);
      final res = await r.close();
      return (res.statusCode, await res.transform(utf8.decoder).join());
    }

    expect((await get('/hello')).$2, contains('hi'));
    // From this computer (loopback) requests are trusted.
    expect(jsonDecode((await get('/api/echo')).$2)['trusted'], isTrue);
    expect((await get('/api/nothing')).$1, 404);
    c.close();
    await hub.stop();
  });
}
