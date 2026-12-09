import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/core/cockpit.dart';
import 'package:soledayo_prox/core/config.dart';

void main() {
  test('app identity', () {
    expect(AppConfig.appName, 'SOLEDAYO Xpro');
    expect(AppConfig.port, isNot(4545)); // does not clash with SOLEDAYO X
  });

  test('all four themes build', () {
    for (final name in Cockpit.themeNames.keys) {
      final theme = Cockpit.themeNamed(name);
      expect(theme.extension<Cockpit>(), isNotNull);
    }
  });
}
