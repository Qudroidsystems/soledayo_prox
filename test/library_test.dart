import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/controllers/presenter.dart';
import 'package:soledayo_prox/data/bible.dart';
import 'package:soledayo_prox/data/hymns.dart';
import 'package:soledayo_prox/data/models.dart';

void main() {
  group('songs', () {
    test('lyrics with headings become sections', () {
      final s = Song.parseLyrics('[Verse 1]\na\nb\n\n[Chorus]\nc\nd\n\n[Verse 2]\ne\nf');
      expect(s.map((x) => x.label), ['Verse 1', 'Chorus', 'Verse 2']);
      expect(s.map((x) => x.code), ['V1', 'C', 'V2']);
    });

    test('pasted lyrics without headings become verses', () {
      final s = Song.parseLyrics('a\nb\n\nc\nd');
      expect(s.map((x) => x.label), ['Verse 1', 'Verse 2']);
    });

    test('the chorus is sung after every verse', () {
      final song = BuiltInHymns.all.firstWhere((x) => x.title == 'Blessed Assurance');
      expect(song.ordered.map((x) => x.code), ['V1', 'C', 'V2', 'C', 'V3', 'C']);
      expect(song.slides().length, 6);
    });

    test('an arrangement overrides the order', () {
      final song = BuiltInHymns.all.firstWhere((x) => x.title == 'Blessed Assurance');
      final arranged = song.copyWith(arrangement: song.parseArrangement('V1 C C'));
      expect(arranged.slides().map((x) => x.group), ['Verse 1', 'Chorus', 'Chorus']);
      expect(arranged.arrangementCodes, 'V1 C C');
    });

    test('long parts are split into even slides', () {
      final rock = BuiltInHymns.all.firstWhere((x) => x.title == 'Rock of Ages');
      final slides = rock.slides();
      expect(slides.length, 8); // 4 verses × 6 lines → 2 slides of 3 lines
      expect(slides.first.text.split('\n').length, 3);
    });

    test('a song survives the database round trip', () {
      final song = BuiltInHymns.all.first.copyWith(id: 7);
      final back = Song.fromRow({...song.toRow(), 'id': 7});
      expect(back.title, song.title);
      expect(back.sections.length, song.sections.length);
      expect(back.slides().length, song.slides().length);
    });

    test('every built-in hymn is public domain and has slides', () {
      for (final s in BuiltInHymns.all) {
        expect(s.copyright, 'Public domain');
        expect(s.slides(), isNotEmpty, reason: s.title);
      }
    });
  });

  group('Bible references', () {
    BibleRef ref(String s) => BibleRef.parse(s)!;

    test('common ways of typing', () {
      expect(ref('John 3:16').label, 'John 3:16');
      expect(ref('jn 3 16-17').label, 'John 3:16–17');
      expect(ref('1 Cor 13:4-7').label, '1 Corinthians 13:4–7');
      expect(ref('Ps 23').label, 'Psalms 23');
      expect(ref('psalm 23.1').label, 'Psalms 23:1');
      expect(ref('Song of Solomon 2:1').label, 'Song of Solomon 2:1');
      expect(ref('Phil 4:13').label, 'Philippians 4:13');
      expect(ref('Philem 1:4').label, 'Philemon 1:4');
      expect(ref('Rev 21:4').label, 'Revelation 21:4');
      expect(ref('ii tim 3:16').label, '2 Timothy 3:16');
      expect(ref('1st john 4:8').label, '1 John 4:8');
      expect(ref('Isaiah 40:31').label, 'Isaiah 40:31');
      expect(ref('Gen 1:1').label, 'Genesis 1:1');
    });

    test('words are not references', () {
      expect(BibleRef.parse('love one another'), isNull);
      expect(BibleRef.parse(''), isNull);
    });

    test('verses, ranges and search on a small Bible', () {
      final books = List.generate(66, (_) => <List<String>>[]);
      books[42] = [
        ['c1v1'],
        ['c2v1'],
        ['v1', 'v2', 'For God so loved the world', 'v4'],
      ]; // John
      final b = Bible.fromBooks(books);
      expect(b.verses(ref('John 3:3')).single.$2, 'For God so loved the world');
      expect(b.verses(ref('John 3:2-9')).length, 3); // clipped to the chapter
      expect(b.verses(ref('John 3')).length, 4);
      expect(b.verses(ref('John 9:1')), isEmpty);
      expect(b.slides(ref('John 3:3')).single.footer, 'John 3:3 · KJV');
      expect(b.search('god world').single.ref.label, 'John 3:3');
    });
  });

  test('jump-to codes for the phone', () {
    const slides = [
      SlideData(group: 'Verse 1', text: 'a'),
      SlideData(group: 'Verse 1', text: 'b'),
      SlideData(group: 'Chorus', text: 'c'),
    ];
    expect(Presenter.slideCodes(slides, scripture: false), ['V1', 'V1·2', 'C']);
    expect(Presenter.slideCodes(const [SlideData(group: 'John 3:16', text: 'x')], scripture: true), ['16']);
  });

  test('live state round trip', () {
    const s = LiveState(text: 'a', kind: 'scripture', nextText: 'b', stageMessage: 'wrap up', black: true);
    final back = LiveState.fromJson(s.toJson());
    expect(back.kind, 'scripture');
    expect(back.nextText, 'b');
    expect(back.stageMessage, 'wrap up');
    expect(back.black, isTrue);
  });
}
