import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/strongs.dart';

void main() {
  late Strongs s;
  setUpAll(() {
    s = Strongs.fromBytes(
      File('assets/bible/strongs/kjv_strongs.json.gz').readAsBytesSync(),
      File('assets/bible/strongs/strongs_dictionary.json.gz').readAsBytesSync(),
    );
  });

  test('verses carry Strong\'s numbers', () {
    final john316 = s.verse(42, 3, 16);
    expect(john316.map((t) => t.text).join(), contains('For God so loved the world'));
    expect(john316.firstWhere((t) => t.text.contains('believeth')).numbers, ['G4100']);
    final gen11 = s.verse(0, 1, 1);
    expect(gen11.first.text, 'In the beginning');
    expect(gen11.first.numbers, ['H7225']);
  });

  test('dictionary entries', () {
    final agape = s.entry('G26')!;
    expect(agape.lemma, 'ἀγάπη');
    expect(agape.isGreek, isTrue);
    expect(agape.related, contains('G25'));
    expect(s.entry('H853')!.language, 'Hebrew');
  });

  test('spoken Greek and Hebrew words are found, English words are not', () {
    expect(s.spokenWords('you can see agapi gives you the').map((w) => w.entry.id), contains('G26'));
    expect(s.spokenWords('the greek word agape means').first.entry.id, 'G26');
    expect(s.spokenWords('the word logos').map((w) => w.entry.id), contains('G3056'));
    expect(s.spokenWords('the hebrew word shalom').map((w) => w.entry.id), contains('H7965'));
    expect(s.spokenWords('the hebrew word chesed').map((w) => w.entry.id), contains('H2617'));
    expect(s.spokenWords('for god so loved the world that he gave his only begotten son'), isEmpty);
  });
}
