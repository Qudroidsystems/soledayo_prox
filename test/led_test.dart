import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/led.dart';
import 'package:soledayo_prox/data/led_timing.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/widgets/led_canvas.dart';

void main() {
  test('layouts, zones and outputs survive the trip to the output windows', () {
    final l = LedTemplates.build('Sunday', 5120, 1080, LedTemplates.all[1].$2);
    expect(l.zones.map((z) => z.kind), [ZoneKind.camera, ZoneKind.live, ZoneKind.announcements]);
    expect(l.zones[1].x, 1280);
    expect(l.zones[1].w, 2560);
    l.zones[2].items.add(ZoneItem(title: 'Youth Retreat', body: 'Saturday', media: 'a.png', mediaType: 'image'));
    final o = LedOutput(id: 'o1', name: 'Main LED', width: 5120, height: 1080, layoutId: l.id, brightness: 0.8);
    final snap = LedSnapshot(
      layouts: {l.id: l},
      outputs: [o],
      zoneStart: {LedTiming.key(l.id, l.zones[2].id): 1000},
      emergency: const LedEmergency(on: true, headline: 'Please stay calm', outputs: ['o1', 'stage']),
      themes: {3: {'name': 'Worship'}},
    );
    // Through JSON text, as the hub sends it.
    final back = LedSnapshot.fromJson(Map<String, dynamic>.from(jsonDecode(jsonEncode(snap.toJson())) as Map));
    final l2 = back.layouts[l.id]!;
    expect(l2.width, 5120);
    expect(l2.zones[2].items.last.title, 'Youth Retreat');
    expect(l2.zones[2].heading, 'ANNOUNCEMENT');
    expect(back.output('o1')!.brightness, closeTo(0.8, 0.001));
    expect(back.zoneStart.values.single, 1000);
    expect(back.themes[3]!['name'], 'Worship');
    expect(back.emergency.covers('o1'), isTrue);
    expect(back.emergency.covers('stage'), isTrue);
    expect(back.emergency.covers('main'), isFalse);
    expect(const LedEmergency(on: true).covers('anything'), isTrue, reason: 'no list = every screen');
    expect(const LedEmergency(on: false).covers('o1'), isFalse);
  });

  test('cycling zones: every window works out the same item', () {
    const start = 1000000;
    int at(int ms) => LedTiming.index(startMs: start, nowMs: start + ms, seconds: 10, count: 3);
    expect(at(0), 0);
    expect(at(9999), 0);
    expect(at(10000), 1);
    expect(at(25000), 2);
    expect(at(30000), 0);
    expect(at(-5000), 2, reason: 'a start time in the future still gives a valid item');
    expect(LedTiming.index(startMs: start, nowMs: start + 99999, seconds: 10, count: 1), 0);
    // Jumping to item 2 now.
    const now = start + 123456;
    final s = LedTiming.startFor(i: 2, nowMs: now, seconds: 10);
    expect(LedTiming.index(startMs: s, nowMs: now, seconds: 10, count: 3), 2);
    expect(LedTiming.index(startMs: s, nowMs: now + 10000, seconds: 10, count: 3), 0);
    expect(LedTiming.untilNext(startMs: start, nowMs: start + 2500, seconds: 10), 7500);
  });

  test('changing the canvas size keeps the zones in proportion', () {
    final l = LedTemplates.build('Three', 1920, 1080, LedTemplates.all[1].$2);
    l.resizeCanvas(5120, 1080);
    expect(l.width, 5120);
    expect(l.zones[0].w, 1280);
    expect(l.zones[1].x, 1280);
    expect(l.zones[2].x + l.zones[2].w, 5120);
  });

  test('snapping to the grid and to other edges', () {
    expect(LedTemplates.snap(37), 32);
    expect(LedTemplates.snap(1285, edges: [1280]), 1280);
    expect(LedTemplates.snap(1300, edges: [1280]), 1296);
  });

  test('a zone keeps its settings through a copy', () {
    final z = LedZone.create(ZoneKind.scripture, const Rect.fromLTWH(10, 20, 300, 400))
      ..reference = 'Lamentations 3:22 · KJV'
      ..passage = 'It is of the LORD\'s mercies that we are not consumed'
      ..hidden = true
      ..themeId = 4;
    final c = z.copy();
    expect(c.kind, ZoneKind.scripture);
    expect(c.rect, const Rect.fromLTWH(10, 20, 300, 400));
    expect(c.reference, z.reference);
    expect(c.hidden, isTrue);
    expect(c.themeId, 4);
    expect(ZoneKind.byName('nonsense'), ZoneKind.live);
  });

  testWidgets('the LED canvas draws zones, the test pattern and the emergency message', (tester) async {
    final l = LedTemplates.build('Clock and ticker', 1920, 1080, [(ZoneKind.clock, 0.0, 0.0, 0.5, 1.0), (ZoneKind.ticker, 0.5, 0.0, 0.5, 1.0)]);
    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 960,
        height: 540,
        child: LedCanvas(layout: l, canvas: const Size(1920, 1080), live: const LiveState(), thumbnail: true, testPattern: true),
      ),
    ));
    expect(find.byType(ZoneView), findsNWidgets(2));
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(find.text('Welcome to church today'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 960,
        height: 540,
        child: LedCanvas(
          layout: l,
          canvas: const Size(1920, 1080),
          live: const LiveState(),
          thumbnail: true,
          emergency: const LedEmergency(on: true, headline: 'Please remain calm'),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Please remain calm'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink()); // stops the clock's timer
  });
}
