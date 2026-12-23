import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:soledayo_prox/services/activity_log.dart';
import 'package:soledayo_prox/services/announcements.dart';
import 'package:soledayo_prox/services/bible_packs.dart';
import 'package:soledayo_prox/services/card_painter.dart';
import 'package:soledayo_prox/services/giving.dart';
import 'package:soledayo_prox/services/rooms.dart';
import 'package:soledayo_prox/services/sermon_archive.dart';
import 'package:soledayo_prox/services/team.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('solexpro_church_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    await GetStorage.init();
  });
  tearDown(() async {
    await GetStorage().erase();
    Get.reset();
  });

  group('team logins', () {
    test('off: everything allowed; on: only what the role allows', () {
      final t = Team.to.start();
      expect(t.can('songs.edit'), isTrue);
      expect(t.turnOn(), isNotNull); // needs an admin first
      expect(t.saveMember(name: 'Ade', roleId: 'admin', pin: '1234'), isNull);
      expect(t.saveMember(name: 'Bisi', roleId: 'music', pin: '5555'), isNull);
      expect(t.saveMember(name: 'Clash', roleId: 'music', pin: '5555'), contains('already'));
      expect(t.saveMember(name: 'Short', roleId: 'music', pin: '12'), contains('4 to 8'));
      expect(t.turnOn(), isNull);
      expect(t.current.value?.name, 'Ade'); // the admin who turned it on
      expect(t.can('backup.manage'), isTrue);

      t.lock();
      expect(t.locked, isTrue);
      expect(t.can('live.control'), isFalse);
      expect(t.signIn('0000'), isNull);
      expect(t.signIn('5555')?.name, 'Bisi');
      expect(t.can('songs.edit'), isTrue);
      expect(t.can('themes.edit'), isFalse);
      expect(t.isAdmin, isFalse);
    });

    test('PINs are kept hashed', () {
      final t = Team.to.start();
      t.saveMember(name: 'Ade', roleId: 'admin', pin: '2468');
      expect(t.exportJson().toString().contains('2468'), isFalse);
    });
  });

  group('activity log', () {
    test('records who did what and writes a spreadsheet', () async {
      final log = await ActivityLog().start();
      ActivityLog.currentName = () => 'Tolu';
      ActivityLog.currentRole = () => 'Media team';
      log.add('live', 'SONG · Way Maker');
      log.add('live', 'SONG · Way Maker'); // a double click is written once
      log.add('song', 'Changed "Grace"');
      expect(log.entries.length, 2);
      expect(log.entries.first.action, 'song');
      final csv = log.toCsv(log.entries);
      expect(csv, contains('"Tolu","Media team","live","SONG · Way Maker"'));
      expect(csv, contains('"Changed ""Grace"""'));
    });
  });

  group('announcements', () {
    test('birthdays this week and notices past their date', () {
      final a = Announcements.to.load();
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));
      a.items
        ..clear()
        ..add(Announcement(id: '1', title: 'Welcome'))
        ..add(Announcement(id: '2', title: 'Old', until: '${yesterday.year}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}'))
        ..add(Announcement(id: '3', title: 'Off', on: false));
      a.celebrations
        ..clear()
        ..add(Celebration(name: 'Funmi', month: now.month, day: now.day))
        ..add(Celebration(name: 'Mr & Mrs Okafor', month: now.add(const Duration(days: 2)).month, day: now.add(const Duration(days: 2)).day, kind: 'anniversary'))
        ..add(Celebration(name: 'Later', month: now.add(const Duration(days: 40)).month, day: now.add(const Duration(days: 40)).day));
      final s = a.specs();
      expect(s.map((x) => x.title), ['Welcome', 'Funmi', 'Mr & Mrs Okafor']);
      expect(s[1].kicker, 'Happy birthday');
      expect(s[2].kicker, 'Happy anniversary');
    });

    test('countdown to the start time, or minutes when it has passed', () {
      final a = Announcements.to.load();
      final soon = DateTime.now().add(const Duration(minutes: 30));
      a.startAt.value = '${soon.hour.toString().padLeft(2, '0')}:${soon.minute.toString().padLeft(2, '0')}';
      final d = a.untilStart();
      if (soon.day == DateTime.now().day) expect(d.inMinutes, inInclusiveRange(28, 30));
      a.startAt.value = '';
      a.minutes.value = 12;
      expect(a.untilStart().inMinutes, 12);
    });
  });

  group('rooms', () {
    final base = {
      'live': {'text': 'Amazing grace', 'group': 'Verse 1', 'black': false, 'logo': false, 'kind': 'song', 'media': ''},
      'service': 'Sunday',
    };

    test('follow, message, black, logo and a line for one room', () {
      final rooms = Rooms();
      final r = Room(id: 'overflow', name: 'Overflow hall');
      expect((rooms.stateFor(r, base)['live'] as Map)['text'], 'Amazing grace');

      r.mode = 'message';
      r.message = 'Welcome to the overflow room';
      var live = rooms.stateFor(r, base)['live'] as Map;
      expect(live['text'], 'Welcome to the overflow room');
      expect(live['group'], 'Overflow hall');

      r.mode = 'black';
      expect((rooms.stateFor(r, base)['live'] as Map)['black'], isTrue);
      r.mode = 'logo';
      expect((rooms.stateFor(r, base)['live'] as Map)['logo'], isTrue);

      r
        ..mode = 'follow'
        ..ticker = 'Parents of Tobi, please come to the children\'s church';
      live = rooms.stateFor(r, base)['live'] as Map;
      expect(live['screenMessage'], contains('Tobi'));
      expect(live['messageStyle'], 'ticker');
      expect((base['live'] as Map).containsKey('screenMessage'), isFalse); // the main screens are untouched
    });
  });

  group('sermon archive', () {
    test('search by words, verses and preacher', () async {
      final arc = await SermonArchive().start();
      final a = arc.add()
        ..title = 'Walking in grace'
        ..preacher = 'Pastor Soledayo'
        ..series = 'Romans'
        ..notes = 'Justified by faith';
      a.verses.addAll(['Romans 5:1-2', 'Ephesians 2:8']);
      final b = arc.add()
        ..title = 'The good shepherd'
        ..preacher = 'Pastor Ola';
      b.verses.add('John 10:11');
      expect(arc.search('grace').map((s) => s.title), ['Walking in grace']);
      expect(arc.search('john 10').map((s) => s.title), ['The good shepherd']);
      expect(arc.search('faith romans').length, 1);
      expect(arc.search('', preacher: 'Pastor Ola').single.title, 'The good shepherd');
      expect(arc.preachers, ['Pastor Ola', 'Pastor Soledayo']);
      expect(arc.toCsv(), contains('"Romans 5:1-2; Ephesians 2:8"'));
      final copy = SermonArchive();
      await copy.start();
      expect(copy.importJson(arc.exportJson()), greaterThanOrEqualTo(0));
    });
  });

  group('giving and cards', () {
    test('the giving slide has the bank details and the QR code', () {
      final g = Giving.to.load();
      g.link.value = 'https://paystack.com/pay/church';
      g.accounts.first
        ..bank = 'GTBank'
        ..name = 'The Expression Church'
        ..number = '0123456789';
      final s = g.spec();
      expect(s.qrData, 'https://paystack.com/pay/church');
      expect(s.rows, contains(('Account number', '0123456789')));
      expect(s.rows, contains(('Bank', 'GTBank')));
    });

    test('cards draw as 1920×1080 PNG pictures', () async {
      final png = await CardPainter.render(const CardSpec(kicker: 'Giving', title: 'Give', body: 'Thank you', qrData: 'https://example.org', rows: [('Bank', 'GTBank')]));
      expect(png.sublist(1, 4), [0x50, 0x4E, 0x47]); // "PNG"
      // Width and height from the IHDR chunk.
      int be(int o) => (png[o] << 24) | (png[o + 1] << 16) | (png[o + 2] << 8) | png[o + 3];
      expect(be(16), 1920);
      expect(be(20), 1080);
    });
  });

  group('Bible packs', () {
    test('every pack is public domain or openly licensed, with a unique short name', () {
      final abbrs = <String>{};
      for (final p in BiblePack.catalogue) {
        expect(abbrs.add(p.abbr), isTrue, reason: p.abbr);
        expect(p.licence, anyOf(contains('Public domain'), contains('CC BY-SA')), reason: p.abbr);
        expect(p.url, startsWith('https://'));
      }
      expect(BiblePack.catalogue.map((p) => p.language), containsAll(['Yorùbá', 'Igbo', 'Hausa']));
    });
  });
}
