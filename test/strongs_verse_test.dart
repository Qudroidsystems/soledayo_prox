import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/strongs.dart';

void main() {
  test('Genesis 1:1 and John 3:16 carry Strong\'s numbers (0-based book index)', () {
    final s = Strongs.fromBytes(File('assets/bible/strongs/kjv_strongs.json.gz').readAsBytesSync(), File('assets/bible/strongs/strongs_dictionary.json.gz').readAsBytesSync());
    final g = s.verse(0, 1, 1);
    expect(g.expand((t) => t.numbers), contains('H430'));
    final j = s.verse(42, 3, 16);
    expect(j.expand((t) => t.numbers), contains('G2316'));
  });
}
