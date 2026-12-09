import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/read_along.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // GetStorage asks for a documents folder: give it a temporary one.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (call) async => Directory.systemTemp.path,
  );

  ReadAlong fresh(String text) => ReadAlong()..setLiveText(text);

  const john = '16 For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.';

  test('follows a reader word by word, through partial phrases', () {
    final r = fresh(john);
    r.heard('for God so', false);
    expect(r.readTo.value, 4); // "16" skipped, then For God so
    r.heard('for God so loved the world', false);
    expect(r.readTo.value, 7);
    r.heard('for God so loved the world that he gave his only begotten son', true);
    expect(r.readTo.value, 14);
  });

  test('modern speech matches KJV words', () {
    final r = fresh(john);
    r.heard('for God so loved the world that he gave his only begotten son that whoever believes in him', true);
    expect(r.readTo.value, 19);
  });

  test('a jump ahead is followed only when two words agree', () {
    final r = fresh(john);
    r.heard('for God', true);
    expect(r.readTo.value, 3);
    r.heard('perish', false);
    expect(r.readTo.value, 3); // one far word is not enough
    r.heard('perish but have', true);
    expect(r.readTo.value, 24);
  });

  test('a new slide starts again', () {
    final r = fresh(john);
    r.heard('for God so loved', true);
    r.setLiveText('Amazing grace how sweet the sound');
    expect(r.readTo.value, 0);
    r.heard('amazing grace', true);
    expect(r.readTo.value, 2);
  });
}
