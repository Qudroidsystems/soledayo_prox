import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/strongs.dart';
import 'package:soledayo_prox/widgets/word_study.dart';

void main() {
  test('word study as plain text for the stage display and phones', () {
    const e = StrongsEntry(id: 'G26', lemma: 'ἀγάπη', translit: 'agápē', definition: 'love, i.e. affection', kjvUsage: 'charity, love');
    final plain = WordStudy.plain(WordStudy.encode(e));
    expect(plain, startsWith('ἀγάπη  ·  agápē  ·  G26'));
    expect(plain, contains('love, i.e. affection'));
    expect(WordStudy.plain('Amazing grace'), 'Amazing grace');
  });
}
