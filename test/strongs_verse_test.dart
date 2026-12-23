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

  test('English to Greek and Hebrew', () {
    final s = Strongs.fromBytes(File('assets/bible/strongs/kjv_strongs.json.gz').readAsBytesSync(), File('assets/bible/strongs/strongs_dictionary.json.gz').readAsBytesSync());
    final love = s.forEnglish('love').map((e) => e.id).toList();
    // ignore: avoid_print
    print('love → ${love.join(' ')} · world → ${s.forEnglish('world').take(3).map((e) => e.id).join(' ')} · peace(H) → ${s.forEnglish('peace', language: 'H').take(2).map((e) => e.id).join(' ')}');
    expect(love, containsAll(['G26', 'G25', 'G5368', 'H157']));
    expect(s.forEnglish('world').first.id, 'G2889');
    expect(s.forEnglish('peace', language: 'H').first.id, 'H7965');
    expect(s.forEnglish('G26').single.translit, 'agápē');
    expect(s.wordForPhrases('the Greek word for love here is').single.entry.id, anyOf('G26', 'G25'));
    expect(s.wordForPhrases("so what's the Hebrew for peace").single.entry.id, 'H7965');
    expect(s.wordForPhrases('in the Greek, love is agape').single.entry.id.startsWith('G'), true);
    expect(s.wordForPhrases('the word grace in the Greek').single.entry.id, 'G5485');
    expect(s.wordForPhrases('I love the Greek people'), isEmpty);
  });
}
