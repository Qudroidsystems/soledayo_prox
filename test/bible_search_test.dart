import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/bible.dart';

void main() {
  String name(int i) => BibleBooks.names[i];

  test('book names complete as you type', () {
    expect(BibleBooks.complete('1 th').map(name).first, '1 Thessalonians');
    expect(BibleBooks.complete('jn').map(name).first, 'John');
    expect(BibleBooks.complete('jo').map(name), containsAll(['Joshua', 'Job', 'Joel', 'John', 'Jonah']));
    expect(BibleBooks.complete('song').map(name).first, 'Song of Solomon');
    expect(BibleBooks.complete('xyz'), isEmpty);
    expect(BibleBooks.short.length, 66);
  });

  test('space after the chapter adds the colon', () {
    expect(BibleRef.withColon('john 3'), 'John 3:');
    expect(BibleRef.withColon('jn 3 '), 'John 3:');
    expect(BibleRef.withColon('1 cor 13'), '1 Corinthians 13:');
    expect(BibleRef.withColon('ps 23'), 'Psalms 23:');
    expect(BibleRef.withColon('John 3:16'), isNull); // already has a verse
    expect(BibleRef.withColon('john'), isNull); // no chapter yet
    expect(BibleRef.withColon('love one another'), isNull); // a word search
  });

  test('several verses on one slide', () {
    final books = List.generate(66, (_) => <List<String>>[]);
    books[42] = [
      [],
      [],
      ['v1', 'v2', 'v3', 'v4', 'v5'],
    ];
    final b = Bible.fromBooks(books);
    final ref = BibleRef.parse('John 3:1-5')!;
    expect(b.slides(ref).length, 5);
    final two = b.slides(ref, perSlide: 2);
    expect(two.length, 3);
    expect(two.first.group, 'John 3:1–2');
    expect(two.first.text, '1 v1\n2 v2');
    expect(two.last.group, 'John 3:5');
    expect(two.last.text, 'v5');
  });
}
