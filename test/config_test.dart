import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/core/cockpit.dart';
import 'package:soledayo_prox/core/config.dart';

void main() {
  test('app identity', () {
    expect(AppConfig.appName, 'SoleXpro');
    expect(AppConfig.port, isNot(4545)); // does not clash with SOLEDAYO X
  });

  test('every theme builds', () {
    for (final name in Cockpit.themeNames.keys) {
      final theme = Cockpit.themeNamed(name);
      expect(theme.extension<Cockpit>(), isNotNull);
    }
  });
}
