import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:soledayo_prox/controllers/presenter.dart';
import 'package:soledayo_prox/core/cockpit.dart';
import 'package:soledayo_prox/screens/operator/announcements_dialog.dart';
import 'package:soledayo_prox/screens/operator/backup_dialog.dart';
import 'package:soledayo_prox/screens/operator/bible_packs_dialog.dart';
import 'package:soledayo_prox/screens/operator/church_tools.dart';
import 'package:soledayo_prox/screens/operator/giving_dialog.dart';
import 'package:soledayo_prox/screens/operator/rooms_dialog.dart';
import 'package:soledayo_prox/screens/operator/sermon_archive_dialog.dart';
import 'package:soledayo_prox/screens/operator/team_dialog.dart';
import 'package:soledayo_prox/services/announcements.dart';
import 'package:soledayo_prox/services/giving.dart';
import 'package:soledayo_prox/services/rooms.dart';
import 'package:soledayo_prox/services/sermon_archive.dart';
import 'package:soledayo_prox/services/team.dart';

/// Every Church window opens and draws without errors, in a dark and a light look.
/// With SHOTS=<folder> set, each window is also saved as a picture there (for checking by eye).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final shots = Platform.environment['SHOTS'] ?? '';
  late Directory tmp;
  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('solexpro_church_ui');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    await GetStorage.init();
    if (shots.isNotEmpty) {
      // Real letters in the pictures (tests draw boxes otherwise).
      final loader = FontLoader('Poppins');
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        loader.addFont(rootBundle.load('assets/fonts/Poppins-$w.ttf'));
      }
      await loader.load();
    }
    Get.put(Presenter(), permanent: true);
    Rooms.to.rooms.addAll([Room(id: 'overflow', name: 'Overflow hall'), Room(id: 'kids', name: 'Children\'s church', mode: 'message', message: 'Welcome!', color: 0xFF34C38F)]);
    Team.to.start();
    Announcements.to.load();
    Giving.to.load();
    final arc = await SermonArchive.to.start();
    final s = arc.add()
      ..title = 'Walking in grace'
      ..preacher = 'Pastor Soledayo'
      ..series = 'Romans';
    s.verses.addAll(['Romans 5:1-2', 'Ephesians 2:8']);
    s.songs.add('Way Maker');
  });

  final windows = <String, Widget Function()>{
    'church': () => const ChurchToolsDialog(),
    'rooms': () => const RoomsDialog(),
    'bible-packs': () => const BiblePacksDialog(),
    'announcements': () => const AnnouncementsDialog(),
    'team': () => const TeamDialog(),
    'backup': () => const BackupDialog(),
    'giving': () => const GivingDialog(),
    'sermons': () => const SermonArchiveDialog(),
  };

  for (final look in ['studio-dark', 'studio-light']) {
    for (final w in windows.entries) {
      testWidgets('${w.key} ($look)', (tester) async {
        tester.view.physicalSize = const Size(1600, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final key = GlobalKey();
        await tester.pumpWidget(GetMaterialApp(
          theme: Cockpit.themeNamed(look, prefs: false),
          home: Scaffold(body: RepaintBoundary(key: key, child: Material(child: Center(child: w.value())))),
        ));
        await tester.pump(const Duration(milliseconds: 900));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600))); // card previews
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        if (shots.isNotEmpty) {
          await tester.runAsync(() async {
            final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 1);
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            await File('$shots/${w.key}-$look.png').writeAsBytes(data!.buffer.asUint8List());
          });
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
