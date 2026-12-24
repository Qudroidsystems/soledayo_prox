import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/announcements.dart';
import 'package:soledayo_prox/services/card_painter.dart';
import 'package:soledayo_prox/services/hub_server.dart';
import 'package:soledayo_prox/services/social_link.dart';

void main() {
  test('the live slide becomes a Social moment', () {
    final v = SocialLink.momentFor(kind: 'scripture', text: '16 For God so loved the world', title: 'John 3:16 (KJV)', group: 'John 3:16')!;
    expect((v['kind'], v['ref']), ('verse', 'John 3:16'));
    final s = SocialLink.momentFor(kind: 'song', text: 'Way maker, miracle worker', title: 'Way Maker', group: 'Chorus')!;
    expect((s['kind'], s['ref'], s['title']), ('song', 'Chorus', 'Way Maker'));
    final q = SocialLink.momentFor(kind: 'presentation', text: 'Grace is enough', title: 'Sermon', group: '', speaker: 'Pastor Ade')!;
    expect((q['kind'], q['speaker']), ('quote', 'Pastor Ade'));
    expect(SocialLink.momentFor(kind: 'song', text: '  ', title: '', group: ''), isNull);
  });

  test('graphic names', () {
    expect(SocialLink.nameOf('social_birthday_card_1734567890123.jpg'), 'Birthday card');
    expect(SocialLink.nameOf('social__1734567890123.jpg'), 'Graphic from Social');
  });

  test('a graphic from Social is shown full screen in the loop, as it is', () async {
    final a = Announcement(id: 'x', title: 'Birthday card', picture: 'social_birthday.jpg', graphic: true);
    final back = Announcement.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map);
    expect(back.graphic, isTrue);
    expect(Announcement.fromJson(Announcement(id: 'y', title: 't').toJson()).graphic, isFalse);
    // Not drawn as a card: the page is the picture itself.
    expect(await CardPainter.save(const CardSpec(title: '', picture: 'social_birthday.jpg', full: true), 'loop0'), 'social_birthday.jpg');
  });

  test('Social joins the hub, gets moments, and its "sent" message reaches SoleXpro', () async {
    final hub = HubServer(port: 0, pin: () => '1234', snapshot: () => {'live': {}, 'social': {'speaker': 'Pastor Ade'}}, onCommand: (_, _) {});
    final got = Completer<String>();
    HubServer.handlers['social.sent'] = (c, msg) => got.complete('${c.role}:${msg['file']}');
    expect(await hub.start(), isTrue);
    final ws = await WebSocket.connect('ws://127.0.0.1:${hub.boundPort}/ws');
    final msgs = StreamController<Map>.broadcast();
    ws.listen((d) => msgs.add(jsonDecode(d as String) as Map));
    final auth = msgs.stream.firstWhere((m) => m['type'] == 'auth');
    final state = msgs.stream.firstWhere((m) => m['type'] == 'state');
    ws.add(jsonEncode({'type': 'hello', 'role': 'social', 'app': 'SoleXpro Social', 'pin': '1234', 'name': 'Media desk'}));
    expect((await auth)['ok'], isTrue);
    expect(((await state)['social'] as Map)['speaker'], 'Pastor Ade');
    final moment = msgs.stream.firstWhere((m) => m['type'] == 'social');
    hub.sendAll({'type': 'social', 'moment': {'kind': 'verse', 'text': 'Jesus wept.'}}, roles: {'social'});
    expect(((await moment)['moment'] as Map)['text'], 'Jesus wept.');
    ws.add(jsonEncode({'type': 'social.sent', 'file': 'social_quote_1.jpg'}));
    expect(await got.future.timeout(const Duration(seconds: 3)), 'social:social_quote_1.jpg');
    await ws.close();
    await hub.stop();
  });
}
