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
import 'package:soledayo_prox/data/bible.dart';
import 'package:soledayo_prox/screens/operator/bible_panel.dart';
import 'package:soledayo_prox/services/speech_settings.dart';

/// The Bible panel follows the screens: a verse that goes live opens there, scrolled to and marked
/// LIVE, and stays put when the operator turns following off.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final shots = Platform.environment['SHOTS'] ?? '';
  late Directory tmp;
  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('solexpro_follow');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
    await GetStorage.init();
    if (shots.isNotEmpty) {
      final loader = FontLoader('Poppins');
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        loader.addFont(rootBundle.load('assets/fonts/Poppins-$w.ttf'));
      }
      await loader.load();
    }
    final p = Get.put(Presenter(), permanent: true);
    final kjv = await Bible.kjv();
    p.kjv.value = kjv;
    p.bible.value = kjv;
  });

  Future<void> shot(WidgetTester tester, GlobalKey key, String name) async {
    if (shots.isEmpty) return;
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 1);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      await File('$shots/$name.png').writeAsBytes(data!.buffer.asUint8List());
    });
  }

  testWidgets('a live verse opens in the Bible panel, highlighted; off leaves it alone', (tester) async {
    tester.view.physicalSize = const Size(700, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final p = Presenter.to;
    SpeechSettings.to.setBibleFollow(true);
    final key = GlobalKey();
    await tester.pumpWidget(GetMaterialApp(
      theme: Cockpit.themeNamed('studio-dark', prefs: false),
      home: Scaffold(body: RepaintBoundary(key: key, child: const Material(child: BiblePanel()))),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    // Found by listening and put on the screens.
    p.showVerse(BibleRef.parse('John 3:16')!, live: true);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.textContaining('For God so loved the world'), findsOneWidget);
    expect(find.text('John 3:16'), findsWidgets); // the reference box and the heading
    await shot(tester, key, 'bible-follow-john');

    // Later in the sermon: another chapter; the panel moves with it.
    p.showVerse(BibleRef.parse('Romans 8:28')!, live: true);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.textContaining('all things work together for good'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    // Scrolled to: the verse is on screen.
    final at = tester.getRect(find.textContaining('all things work together for good'));
    expect(at.top, inInclusiveRange(0, 900));
    await shot(tester, key, 'bible-follow-romans');

    // Turned off: the next live verse does not move the panel, and no LIVE mark.
    SpeechSettings.to.setBibleFollow(false);
    await tester.pump(const Duration(milliseconds: 100));
    p.showVerse(BibleRef.parse('Psalms 23:1')!, live: true);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('LIVE'), findsNothing);
    expect(find.textContaining('all things work together for good'), findsOneWidget);
    expect(find.textContaining('The LORD is my shepherd'), findsNothing);

    // On again: it catches up with the verse on the screens.
    SpeechSettings.to.setBibleFollow(true);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('The LORD is my shepherd'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // the old chapter's scroll controller is let go
  });
}
