import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/bible.dart';
import 'package:soledayo_prox/data/scripture_matcher.dart';

void main() {
  late Bible kjv;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    kjv = await Bible.kjv();
  });

  test('a paraphrase finds the verse', () {
    final m = ScriptureMatcher.of(kjv);
    final sw = Stopwatch()..start();
    final r = m.rank('the bible says god loved the world so much that he gave his only son so that whoever believes in him will not perish but have eternal life');
    // ignore: avoid_print
    print('search ${sw.elapsedMilliseconds} ms · ${r.take(3).map((c) => '${c.ref.label} ${c.percent}% ${c.tier.name}').join(' | ')}');
    expect(r.first.ref.label, 'John 3:16');
  });

  test('read aloud from the KJV is a strong match', () {
    final r = ScriptureMatcher.of(kjv).rank('the lord is my shepherd i shall not want');
    expect(r.first.ref.label, 'Psalms 23:1');
    expect(r.first.percent, greaterThan(70));
  });

  test('typed search: the verse with most of the words comes first', () {
    final r = ScriptureMatcher.of(kjv).rank('god loved the world so much he gave his son', focus: 0.75, floor: 0.3);
    expect(r.first.ref.label, 'John 3:16');
  });

  test('chatter finds nothing confident', () {
    final r = ScriptureMatcher.of(kjv).rank('okay church turn to your neighbour and say good morning how are you today');
    expect(r.where((c) => c.percent > 70), isEmpty);
  });

  test('songs: the section being sung', () {
    final songs = [
      (1, 'Amazing Grace', 'John Newton', [('Verse 1', 'Amazing grace how sweet the sound\nthat saved a wretch like me'), ('Verse 2', 'Twas grace that taught my heart to fear')]),
      (2, 'Way Maker', 'Sinach', [('Chorus', 'Way maker miracle worker promise keeper light in the darkness')]),
    ];
    final r = SongMatcher.rank(songs, 'we sing way maker miracle worker promise keeper');
    expect(r.first.title, 'Way Maker');
    expect(r.first.section, 'Chorus');
  });
}
