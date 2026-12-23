import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/controllers/presenter.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/data/slide_theme.dart';
import 'package:soledayo_prox/services/hub_server.dart';
import 'package:soledayo_prox/services/media_store.dart';
import 'package:soledayo_prox/services/operator_link.dart';

void main() {
  group('parts (lanes)', () {
    test('each part may put up its own kind of item', () {
      expect(OperatorLanes.allows('all', ScheduleKind.media), isTrue);
      expect(OperatorLanes.allows('songs', ScheduleKind.song), isTrue);
      expect(OperatorLanes.allows('songs', ScheduleKind.scripture), isFalse);
      expect(OperatorLanes.allows('scripture', ScheduleKind.scripture), isTrue);
      expect(OperatorLanes.allows('media', ScheduleKind.presentation), isTrue);
      expect(OperatorLanes.allows('support', ScheduleKind.song), isFalse);
    });

    test('messages and name tags only', () {
      expect(Presenter.operatorMay('support', 'nametag'), isTrue);
      expect(Presenter.operatorMay('support', 'message'), isTrue);
      expect(Presenter.operatorMay('support', 'next'), isFalse);
      expect(Presenter.operatorMay('songs', 'next'), isTrue);
    });
  });

  group('sending an item to the main laptop', () {
    test('songs travel with their words, not a library number', () {
      final item = ScheduleItem(id: 'a1', kind: ScheduleKind.song, title: 'Way Maker', songId: 42, themeId: 3);
      final slides = [const SlideData(group: 'Verse 1', text: 'You are here, moving in our midst')];
      final back = ScheduleItem.fromJson(OperatorLink.payload(item, slides));
      expect(back.songId, isNull);
      expect(back.themeId, isNull);
      expect(back.slides.single.text, startsWith('You are here'));
      expect(back.kind, ScheduleKind.song);
    });

    test('lists the pictures and videos it needs', () {
      const slides = [
        SlideData(group: 'Welcome', text: '', media: 'welcome.mp4', mediaType: 'video'),
        SlideData(group: 'Verse', text: 'Words'),
      ];
      const theme = SlideTheme(name: 't', bgKind: BackgroundKind.image, bgMedia: 'cross.jpg');
      expect(OperatorLink.mediaOf(slides, theme), {'welcome.mp4', 'cross.jpg'});
    });

    test('addresses get the hub port', () {
      expect(OperatorLink.withPort('192.168.1.20'), '192.168.1.20:4646');
      expect(OperatorLink.withPort('http://192.168.1.20:5000/'), '192.168.1.20:5000');
    });
  });

  group('the hub with a joined operator', () {
    late HubServer hub;
    late Directory media;
    final commands = <(String, String, String)>[];

    setUp(() async {
      media = await Directory.systemTemp.createTemp('prox_media');
      MediaStore.useFolder(media.path);
      commands.clear();
      hub = HubServer(
        port: 0,
        pin: () => '1234',
        snapshot: () => {'live': const LiveState(text: 'Hello').toJson()},
        operatorExtra: () => {'item': null, 'slide': -1, 'by': ''},
        onCommand: (m, c) => commands.add(('${m['cmd']}', c.role, c.lane)),
      );
      expect(await hub.start(), isTrue);
    });

    tearDown(() async {
      await hub.stop();
      await media.delete(recursive: true);
    });

    test('joins, gets the state with the live item, sends commands and messages', () async {
      final ws = await WebSocket.connect('ws://127.0.0.1:${hub.boundPort}/ws');
      final inbox = StreamController<Map<String, dynamic>>.broadcast();
      ws.listen((d) => inbox.add(Map<String, dynamic>.from(jsonDecode(d as String) as Map)));
      Future<Map<String, dynamic>> next(String type) => inbox.stream.firstWhere((m) => m['type'] == type).timeout(const Duration(seconds: 3));

      final auth = next('auth');
      final state = next('state');
      ws.add(jsonEncode({'type': 'hello', 'role': 'operator', 'name': 'Tolu', 'pin': '1234', 'lane': 'scripture'}));
      expect((await auth)['ok'], isTrue);
      final s = await state;
      expect(s.containsKey('op'), isTrue);
      expect(hub.clients.single.lane, 'scripture');

      ws.add(jsonEncode({'type': 'cmd', 'cmd': 'next'}));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(commands.single, ('next', 'operator', 'scripture'));

      final chat = next('chat');
      hub.sendToOperators({'type': 'chat', 'from': 'Main', 'text': 'Pastor is coming up'});
      expect((await chat)['text'], 'Pastor is coming up');

      final removed = next('removed');
      hub.remove(hub.clients.single.id);
      await removed;
      await ws.close();
    });

    test('a joined operator copies a picture to the main laptop', () async {
      final http = HttpClient();
      final url = 'http://127.0.0.1:${hub.boundPort}';
      var head = await (await http.headUrl(Uri.parse('$url/media/cross.jpg'))).close();
      await head.drain<void>();
      expect(head.statusCode, 404);

      final req = await http.postUrl(Uri.parse('$url/upload?name=cross.jpg'));
      req.headers.set('x-prox-pin', '1234');
      req.add(List<int>.generate(2048, (i) => i % 256));
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, 200);
      expect(await File('${media.path}/cross.jpg').length(), 2048);

      head = await (await http.headUrl(Uri.parse('$url/media/cross.jpg'))).close();
      await head.drain<void>();
      expect(head.statusCode, 200);

      // Not a picture or video, or outside the media folder: refused.
      final bad = await http.postUrl(Uri.parse('$url/upload?name=../evil.sh'));
      bad.headers.set('x-prox-pin', '1234');
      final badRes = await bad.close();
      await badRes.drain<void>();
      expect(badRes.statusCode, 400);
      http.close();
    });
  });
}
