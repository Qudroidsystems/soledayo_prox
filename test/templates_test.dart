import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/data/slide_theme.dart';
import 'package:soledayo_prox/widgets/animated_logo.dart';
import 'package:soledayo_prox/widgets/motion.dart';
import 'package:soledayo_prox/widgets/slide_view.dart';

void main() {
  test('template settings survive saving', () {
    const t = SlideTheme(
      name: 'Scripture · Side panel',
      layout: TextLayout.sidePanel,
      panelColor: 0xFF0B1220,
      panelOpacity: 0.6,
      accent: 0xFF7DD3FC,
      glass: true,
      entrance: 'blur',
      group: 'Sermon & scripture',
    );
    final back = SlideTheme.decode(t.encode());
    expect(back.layout, TextLayout.sidePanel);
    expect(back.panelOpacity, closeTo(0.6, 0.001));
    expect(back.accent, 0xFF7DD3FC);
    expect(back.glass, isTrue);
    expect(back.entrance, 'blur');
    expect(back.group, 'Sermon & scripture');
    // Old saved themes (no template settings) still open as full-screen themes.
    final old = SlideTheme.fromJson({'name': 'Classic', 'entrance': 'nonsense'});
    expect(old.layout, TextLayout.full);
    expect(old.entrance, '');
  });

  test('the gallery: unique names, grouped, entrances that exist', () {
    final names = SlideTheme.gallery.map((t) => t.name).toList();
    expect(names.toSet().length, names.length);
    for (final t in SlideTheme.gallery) {
      expect(t.group, isNotEmpty, reason: t.name);
      expect(Entrances.all.containsKey(t.entrance), isTrue, reason: t.name);
      expect(Motion.transitions.containsKey(t.entrance) || t.entrance.isEmpty || t.entrance == 'zoom', isTrue, reason: t.name);
    }
  });

  testWidgets('every template draws a scripture and a song', (tester) async {
    for (final t in SlideTheme.gallery) {
      for (final kind in ['scripture', 'song']) {
        final s = SlideView.stateFor(
          const SlideData(group: 'Psalm 46:1', text: 'God is our refuge and strength, a very present help in trouble.', footer: 'Psalm 46:1 · KJV'),
          theme: t.copyWith(font: 'Poppins'), // the bundled font: tests cannot download the others
          kind: kind,
        );
        await tester.pumpWidget(MaterialApp(home: SizedBox(width: 960, height: 540, child: SlideView(state: s, animate: false))));
        expect(tester.takeException(), isNull, reason: '${t.name} ($kind)');
        expect(find.textContaining(RegExp('refuge', caseSensitive: false)), findsOneWidget, reason: t.name);
      }
    }
  });

  testWidgets('the logo animates in and settles', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(backgroundColor: Colors.black, body: Center(child: AnimatedLogo(size: 40, loop: false, tagline: 'CHURCH PRESENTATION')))));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.text('X'), findsOneWidget);
    expect(find.text('CHURCH PRESENTATION'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
