import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/led.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/widgets/camera_feed.dart';
import 'package:soledayo_prox/widgets/led_canvas.dart';

void main() {
  test('camera zones keep their camera', () {
    final z = LedZone.create(ZoneKind.camera, const Rect.fromLTWH(0, 0, 960, 1080))
      ..camera = '0x1420000046d0825'
      ..cameraName = 'Blackmagic UltraStudio'
      ..mirror = true;
    final back = LedZone.fromJson(z.toJson());
    expect(back.camera, '0x1420000046d0825');
    expect(back.cameraName, 'Blackmagic UltraStudio');
    expect(back.mirror, isTrue);
    // Zones saved before cameras existed.
    expect(LedZone.fromJson({'kind': 'camera'}).camera, '');
  });

  test('one wide layout split across cables', () {
    final parts = LedOutput.split(name: 'Wall', layoutId: 'l1', cols: 2, rows: 1, width: 1920, height: 1080);
    expect(parts.map((o) => o.name), ['Wall 1', 'Wall 2']);
    expect(parts[0].regionLabel, 'Left half');
    expect(parts[1].regionLabel, 'Right half');
    expect(parts[1].region, const Rect.fromLTWH(0.5, 0, 0.5, 1));

    final grid = LedOutput.split(name: 'W', layoutId: 'l1', cols: 3, rows: 2, width: 1280, height: 720);
    expect(grid.length, 6);
    expect(grid[4].regionLabel, 'Part 5 of 6');
    expect(grid[4].rx, closeTo(1 / 3, 1e-9));
    expect(grid[4].ry, closeTo(0.5, 1e-9));

    final back = LedOutput.fromJson(parts[1].toJson());
    expect(back.region, parts[1].region);
    expect(LedOutput.fromJson({'name': 'old'}).isPart, isFalse);
  });

  testWidgets('a part of the canvas and a camera zone draw', (tester) async {
    final l = LedLayout(id: 'l1', name: 'Wide', width: 3840, height: 1080, zones: [
      LedZone.create(ZoneKind.camera, const Rect.fromLTWH(0, 0, 1920, 1080))..name = 'Pulpit camera',
      LedZone.create(ZoneKind.clock, const Rect.fromLTWH(1920, 0, 1920, 1080)),
    ]);
    for (final region in const [Rect.fromLTWH(0, 0, 0.5, 1), Rect.fromLTWH(0.5, 0, 0.5, 1)]) {
      await tester.pumpWidget(MaterialApp(
        home: SizedBox(
          width: 960,
          height: 540,
          child: LedCanvas(layout: l, canvas: const Size(1920, 1080), live: const LiveState(), thumbnail: true, region: region),
        ),
      ));
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(CameraFeed), findsOneWidget);
    expect(find.text('Pulpit camera'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
