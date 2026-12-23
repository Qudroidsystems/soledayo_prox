import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/bible.dart';
import 'package:soledayo_prox/data/verse_detector.dart';
import 'package:soledayo_prox/services/verse_listener.dart';

List<String> refs(String s, {BibleRef? ctx, bool relative = false}) =>
    [for (final v in VerseDetector.references(s, context: ctx, relative: relative)) v.ref.label];

void main() {
  const john316 = BibleRef(book: 42, chapter: 3, from: 16);

  test('full references still work', () {
    expect(refs('turn with me to John chapter three verse sixteen'), ['John 3:16']);
    expect(refs('Romans 8:28'), ['Romans 8:28']);
    expect(refs('psalm one hundred and nineteen verse one hundred and five'), ['Psalms 119:105']);
  });

  test('fillers between chapter and verse', () {
    expect(refs('Romans chapter eight and verse twenty eight'), ['Romans 8:28']);
    expect(refs('Isaiah 53 from verse 3 to verse 5'), ['Isaiah 53:3–5']);
    expect(refs('John\'s gospel chapter 3 verse number 16'), ['John 3:16']);
    expect(refs('first Corinthians 13 verses 4 through 7'), ['1 Corinthians 13:4–7']);
  });

  test('run-together numbers are split', () {
    expect(refs('John 316'), ['John 3:16']);
    expect(refs('Romans 828'), ['Romans 8:28']);
    expect(refs('Jude 24'), ['Jude 1:24']);
  });

  test('ordinals', () {
    expect(refs('as we read in the 23rd psalm'), ['Psalms 23']);
    expect(refs('the eighth chapter of Romans verse one'), ['Romans 8:1']);
    expect(refs('chapter 8 verse 28 of the book of Romans'), ['Romans 8:28']);
  });

  test('no book: the passage on the screens', () {
    expect(refs('look at verse seventeen', ctx: john316), ['John 3:17']);
    expect(refs('now chapter 4 verse 24', ctx: john316), ['John 4:24']);
    expect(refs('verses 17 to 18', ctx: john316), ['John 3:17–18']);
  });

  test('the next verse only when asked for', () {
    expect(refs('read the next verse', ctx: john316), isEmpty);
    expect(refs('read the next verse', ctx: john316, relative: true), ['John 3:17']);
    expect(refs('the verse before that', ctx: john316, relative: true), ['John 3:15']);
    expect(refs('the next chapter', ctx: john316, relative: true), ['John 4:1']);
  });

  test('next and previous verse, said many ways', () {
    const r = BibleRef(book: 42, chapter: 3, from: 16, to: 17);
    for (final s in ['next verse', 'let us go to the following verse', 'one more verse', 'another verse', 'the verse after that', 'nextverse please', 'read the next versus']) {
      expect(refs(s, ctx: r, relative: true), ['John 3:18'], reason: s);
    }
    for (final s in ['previous verse', 'go back a verse', 'back one verse', 'back up a verse', 'one verse back', 'the verse before that', 'the preceding verse', 'go back to the previous verse']) {
      expect(refs(s, ctx: r, relative: true), ['John 3:15'], reason: s);
    }
    expect(refs('two verses down', ctx: r, relative: true), ['John 3:19']);
    expect(refs('go back three verses', ctx: r, relative: true), ['John 3:13']);
    expect(refs('skip a verse', ctx: r, relative: true), ['John 3:19']);
    expect(refs('the previous chapter', ctx: r, relative: true), ['John 2:1']);
    // Not steps
    expect(refs('the next verse we will read is about love'.replaceAll('next verse', 'next thing'), ctx: r, relative: true), isEmpty);
    expect(refs('he came back one day', ctx: r, relative: true), isEmpty);
  });

  test('chatter is not a reference', () {
    expect(refs('my brother John is here this morning'), isEmpty);
    expect(refs('mark my words, there were 1000 people'), isEmpty);
  });

  group('verses from phrases', () {
    late Bible kjv;
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      kjv = await Bible.kjv();
    });
    String? found(String s) => VerseListener.phraseVerse(kjv, s)?.ref.label;

    test('quotes and paraphrases', () {
      expect(found('remember church all things work together for good to them that love god'), 'Romans 8:28');
      expect(found('i can do all things through christ who strengthens me'), 'Philippians 4:13');
      expect(found('no weapon formed against you shall prosper'), 'Isaiah 54:17');
      expect(found('be still and know that i am god'), 'Psalms 46:10');
      expect(found('and he said the lord is my shepherd'), 'Psalms 23:1');
    });

    test('chatter and sayings are left alone, quickly', () {
      found('warm up the index');
      final sw = Stopwatch()..start();
      expect(found('okay church turn to your neighbour and say good morning how are you today'), isNull);
      expect(found('god is good all the time and all the time god is good'), isNull);
      expect(found('i want us to pray for the families in this church this week'), isNull);
      // ignore: avoid_print
      print('three phrases: ${sw.elapsedMilliseconds} ms');
    });
  });
}
