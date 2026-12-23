import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/widgets/name_tag.dart';
import 'package:soledayo_prox/widgets/screen_message.dart';

void main() {
  test('screen messages travel with the live state', () {
    const s = LiveState(screenMessage: 'Car park: ABC 123', messageStyle: 'alert', messageColor: 'red', messageLabel: 'Parking', messageSpeed: 3, messageId: 7);
    final back = LiveState.fromJson(s.toJson());
    expect(back.screenMessage, 'Car park: ABC 123');
    expect(back.messageStyle, 'alert');
    expect(back.messageColor, 'red');
    expect(back.messageLabel, 'Parking');
    expect(back.messageSpeed, 3);
    expect(back.messageId, 7);
    expect(LiveState.fromJson(const LiveState().toJson()).messageStyle, 'ticker');
  });

  Widget page(Widget child) => MaterialApp(home: FittedBox(child: SizedBox(width: 1920, height: 1080, child: child)));

  for (final style in ScreenMessages.styles.keys) {
    testWidgets('a $style message comes in, moves and leaves', (tester) async {
      Widget msg(String t, int id) => page(ScreenMessageLayer(text: t, style: style, label: 'Notice', id: id));
      await tester.pumpWidget(msg('Parents of child number 12, please come to the children\'s church', 1));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('child number 12'), findsWidgets);
      await tester.pumpWidget(msg('', 1));
      await tester.pump(const Duration(milliseconds: 800));
      expect(find.textContaining('child number 12'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('removing a name tag that never showed does not fail', (tester) async {
    await tester.pumpWidget(page(const NameTagLayer(name: '', title: '')));
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
