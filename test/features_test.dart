import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/core/fonts.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/data/slide_theme.dart';
import 'package:soledayo_prox/data/stage_layout.dart';
import 'package:soledayo_prox/services/recorder.dart';
import 'package:soledayo_prox/services/song_follower.dart';
import 'package:soledayo_prox/widgets/motion_background.dart';
import 'package:soledayo_prox/widgets/name_tag.dart';
import 'package:soledayo_prox/widgets/slide_view.dart';
import 'package:soledayo_prox/widgets/stage_view.dart';

void main() {
  // Cockpit labels use the system font in tests (the others cannot be downloaded here).
  setUp(() => AppFonts.apple = true);

  group('stage layout', () {
    test('survives saving, and an empty map is the default', () {
      final l = StageLayout.preset('pastor').copyWith(nowSize: 1.3, uppercase: true, background: 0xFF0B1020);
      final back = StageLayout.fromJson(l.toJson());
      expect(back.arrangement, 'pastor');
      expect(back.showScreen, isTrue);
      expect(back.nowSize, closeTo(1.3, 0.001));
      expect(back.uppercase, isTrue);
      expect(back.background, 0xFF0B1020);
      expect(StageLayout.fromJson(const {}).arrangement, 'classic');
    });

    test('travels with the live state', () {
      final s = LiveState(
        text: 'Hello',
        nameTag: 'Pastor Soledayo Ilemobayo',
        nameTitle: 'Senior Pastor',
        nameStyle: 'royal',
        stageLayout: StageLayout.preset('lyrics').toJson(),
      );
      final back = LiveState.fromJson(s.toJson());
      expect(back.nameTag, 'Pastor Soledayo Ilemobayo');
      expect(back.nameTitle, 'Senior Pastor');
      expect(back.nameStyle, 'royal');
      expect(StageLayout.fromJson(back.stageLayout).arrangement, 'lyrics');
    });

    testWidgets('every arrangement draws', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const state = LiveState(
        text: 'Amazing grace, how sweet the sound',
        group: 'Verse 1',
        nextText: 'That saved a wretch like me',
        nextGroup: 'Verse 1',
        itemTitle: 'Amazing Grace',
        stageMessage: 'Five minutes left',
      );
      for (final a in StageLayout.arrangements.keys) {
        await tester.pumpWidget(MaterialApp(home: StageView(state: state, layout: StageLayout.preset(a), preview: true)));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull, reason: a);
        expect(find.textContaining('Amazing grace'), findsWidgets, reason: a);
        expect(find.text('Five minutes left'), findsOneWidget, reason: a);
      }
      // Capitals.
      await tester.pumpWidget(MaterialApp(home: StageView(state: state, layout: const StageLayout(uppercase: true), preview: true)));
      expect(find.textContaining('AMAZING GRACE, HOW'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('lyrics follow the singing', () {
    const slides = [
      'Amazing grace, how sweet the sound\nThat saved a wretch like me',
      'I once was lost, but now am found\nWas blind, but now I see',
      "'Twas grace that taught my heart to fear\nAnd grace my fears relieved",
      'Amazing grace, how sweet the sound\nThat saved a wretch like me',
    ];

    test('moves to the slide being sung', () {
      expect(SongFollower.bestSlide(slides, 'I once was lost but now am found', 0), 1);
      expect(SongFollower.bestSlide(slides, 'that taught my heart to fear and grace', 1), 2);
    });

    test('a repeated chorus goes to the next copy, not back to the first', () {
      expect(SongFollower.bestSlide(slides, 'amazing grace how sweet the sound', 2), 3);
    });

    test('does not move on a few common words', () {
      expect(SongFollower.bestSlide(slides, 'the', 0), isNull);
      expect(SongFollower.bestSlide(slides, 'thank you church please sit down', 0), isNull);
    });
  });

  group('recording', () {
    test('reads the capture devices ffmpeg lists', () {
      const text = '''
[AVFoundation indev @ 0x1] AVFoundation video devices:
[AVFoundation indev @ 0x1] [0] FaceTime HD Camera
[AVFoundation indev @ 0x1] [1] Capture screen 0
[AVFoundation indev @ 0x1] [2] Capture screen 1
[AVFoundation indev @ 0x1] AVFoundation audio devices:
[AVFoundation indev @ 0x1] [0] MacBook Pro Microphone
[AVFoundation indev @ 0x1] [1] Behringer UMC204HD
''';
      final (screens, audio) = Recorder.parseDevices(text);
      expect(screens.map((s) => s.$1), [1, 2]);
      expect(audio.map((a) => a.$2), ['MacBook Pro Microphone', 'Behringer UMC204HD']);
    });

    test('names files by the service time', () {
      expect(Recorder.fileName(DateTime(2026, 12, 6, 9, 5), 'mp4'), 'Service 2026-12-06 09.05.mp4');
      expect(Recorder.clock(65), '01:05');
      expect(Recorder.clock(3725), '1:02:05');
    });
  });

  group('moving backgrounds and name tags', () {
    test('motion background names', () {
      expect(MotionBackgrounds.indexOf('motion:3'), 3);
      expect(MotionBackgrounds.indexOf('welcome.mp4'), isNull);
      expect(MotionBackgrounds.nameOf('motion:0'), 'Flowing light');
    });

    testWidgets('every moving background draws', (tester) async {
      for (var i = 0; i < MotionBackgrounds.names.length; i++) {
        await tester.pumpWidget(SizedBox(width: 480, height: 270, child: MotionBackground(index: i)));
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull, reason: MotionBackgrounds.names[i]);
      }
      // As a theme background and as the live background.
      for (final s in [
        SlideView.stateFor(const SlideData(group: 'Verse 1', text: 'Holy, holy, holy'), theme: const SlideTheme(name: 'm', font: 'Poppins', bgKind: BackgroundKind.motion, bgPreset: 2), kind: 'song'),
        const LiveState(text: 'Holy, holy, holy', bgMedia: 'motion:5', bgMediaType: 'motion'),
      ]) {
        await tester.pumpWidget(MaterialApp(home: SizedBox(width: 960, height: 540, child: SlideView(state: s))));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(find.byType(MotionBackground), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a name tag slides in and away', (tester) async {
      Widget tag(String name) => MaterialApp(
            home: FittedBox(child: SizedBox(width: 1920, height: 1080, child: NameTagLayer(name: name, title: 'Senior Pastor', style: 'gold'))),
          );
      await tester.pumpWidget(tag('Pastor Soledayo Ilemobayo'));
      await tester.pump(const Duration(milliseconds: 1200));
      expect(find.text('Pastor Soledayo Ilemobayo'), findsOneWidget);
      expect(find.text('SENIOR PASTOR'), findsOneWidget);
      await tester.pumpWidget(tag(''));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Pastor Soledayo Ilemobayo'), findsOneWidget, reason: 'still sliding away');
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Pastor Soledayo Ilemobayo'), findsNothing);
    });

    testWidgets('a name tag shows over a live slide', (tester) async {
      const s = LiveState(text: 'Welcome', nameTag: 'Deaconess Ade', nameTitle: 'Head of Ushering');
      await tester.pumpWidget(const MaterialApp(home: SizedBox(width: 960, height: 540, child: SlideView(state: s, animate: false))));
      expect(find.text('Deaconess Ade'), findsOneWidget);
    });
  });
}
