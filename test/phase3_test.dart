import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/bible.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/data/verse_detector.dart';
import 'package:soledayo_prox/services/timer_link.dart';

void main() {
  group('hearing references', () {
    List<String> heard(String s, {BibleRef? context}) => VerseDetector.references(s, context: context).map((v) => v.ref.label).toList();

    test('numbers in words become digits', () {
      expect(VerseDetector.tokens('Psalm one hundred and nineteen verse one hundred and five'), ['psalm', '119', 'verse', '105']);
      expect(VerseDetector.tokens('twenty-three'), ['23']);
      expect(VerseDetector.tokens('Romans 8:28'), ['romans', '8', ':', '28']);
    });

    test('common ways preachers say a passage', () {
      expect(heard('turn with me to John chapter three verse sixteen'), ['John 3:16']);
      expect(heard('Romans eight twenty eight'), ['Romans 8:28']);
      expect(heard('first Corinthians thirteen verses four to seven'), ['1 Corinthians 13:4–7']);
      expect(heard('Psalm one hundred and nineteen verse one hundred and five'), ['Psalms 119:105']);
      expect(heard('open your Bibles to Romans 8:28 and'), ['Romans 8:28']);
      expect(heard('let us read Psalm twenty three'), ['Psalms 23']);
      expect(heard('in second Timothy three sixteen'), ['2 Timothy 3:16']);
    });

    test('ordinary words are not books', () {
      expect(heard('it is well with my soul'), isEmpty);
      expect(heard('I am going to be there in two minutes'), isEmpty);
      expect(heard('my job is to serve'), isEmpty);
    });

    test('"verse seventeen" continues the same chapter', () {
      final ctx = BibleRef.parse('John 3:16');
      expect(heard('and verse seventeen says', context: ctx), ['John 3:17']);
    });
  });

  test('verses read aloud are recognised', () {
    final books = List.generate(66, (_) => <List<String>>[]);
    books[42] = [
      [],
      [],
      ['a', 'b', 'For God so loved the world, that he gave his only begotten Son, that whosoever believeth in him should not perish.'],
    ];
    final b = Bible.fromBooks(books);
    final found = VerseDetector.quotes(b, 'and the scripture says for God so loved the world that he gave his only');
    expect(found.single.ref.label, 'John 3:3');
    expect(VerseDetector.quotes(b, 'nothing like any verse at all here today'), isEmpty);
  });

  group('timer', () {
    test('countdown format', () {
      expect(formatCountdown(65000), '1:05');
      expect(formatCountdown(3723000), '1:02:03');
      expect(formatCountdown(-35000), '-0:35');
      expect(formatCountdown(500), '0:01');
    });

    test('reads the SOLEDAYO X timer', () {
      final t = TimerLink.parse({
        'type': 'state',
        'segments': [
          {'title': 'Praise', 'durationSec': 600},
          {'title': 'Sermon', 'durationSec': 2400, 'anchor': 'Pastor Ade', 'showAnchor': true},
          {'title': 'Offering', 'durationSec': 300},
        ],
        'currentIndex': 1,
        'running': true,
        'startedAtMs': 1000,
        'elapsedBeforeMs': 0,
        'serverNowMs': 61000,
        'warnAtSec': 120,
        'dangerAtSec': 30,
      }, 500000)!;
      expect(t.title, 'Sermon');
      expect(t.anchor, 'Pastor Ade');
      expect(t.next, 'Offering');
      expect(t.remainingMs, 2400000 - 60000);
      expect(t.endLocalMs, 500000 + 2340000);
      expect(t.warnMs, 120000);
    });

    test('the timer reaches the screens', () {
      const s = LiveState(timerSource: 'prox', timerLabel: 'Service starts in', timerRunning: false, timerRemainingMs: 90000, timerOnMain: true);
      final back = LiveState.fromJson(s.toJson());
      expect(back.hasTimer, isTrue);
      expect(back.timerLeftMs(), 90000);
      expect(back.timerOnMain, isTrue);
    });
  });
}
