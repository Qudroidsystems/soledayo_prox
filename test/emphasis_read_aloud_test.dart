import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/emphasis.dart';
import 'package:soledayo_prox/services/read_aloud.dart';
import 'package:soledayo_prox/services/verse_listener.dart';

void main() {
  const verse = 'For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish, but have everlasting life.';

  test('voice commands to mark words', () {
    expect(VerseListener.markCommand('underline the word world'), ('u', 'the word world'));
    expect(VerseListener.markCommand('Please make everlasting life bold.'), ('b', 'everlasting life'));
    expect(VerseListener.markCommand('bold and underline only begotten son'), ('bu', 'only begotten son'));
    expect(VerseListener.markCommand('put a line under whosoever'), ('u', 'whosoever'));
    expect(VerseListener.markCommand('clear the underlines'), ('clear', ''));
    expect(VerseListener.markCommand('God so loved the world'), isNull);
  });

  test('marks find the words on the slide', () {
    final e = Emphasis();
    expect(e.mark('the word world', 'u', verse), 'world');
    expect(e.mark('everlasting life for me please', 'b', verse), 'everlasting life');
    expect(e.mark('believes in him', 'bu', verse), 'believeth in him'); // modern speech, KJV words
    expect(e.mark('the', 'b', verse), isNull);
    expect(e.mark('grace', 'b', verse), isNull);
    final styles = Emphasis.wordStyles(verse, e.marks);
    final words = verse.split(' ');
    expect(styles[words.indexOf('world,')], 'u');
    expect(styles[words.indexOf('everlasting')], 'b');
    expect(styles[words.indexOf('believeth')], 'bu');
    expect(styles.length, 6);
  });

  test('reading aloud: references and verse numbers', () {
    expect(ReadAloud.spokenReference('John 3:16'), 'John chapter 3, verse 16');
    expect(ReadAloud.spokenReference('1 Corinthians 13:4–7'), 'First Corinthians chapter 13, verses 4 to 7');
    expect(ReadAloud.spokenReference('Psalms 23:1'), 'Psalm chapter 23, verse 1');
    final (spoken, map) = ReadAloud.speakable('16 For God so loved\n17 For God sent');
    expect(spoken, 'For God so loved For God sent');
    expect(map, [1, 2, 3, 4, 6, 7, 8]);
  });
}
