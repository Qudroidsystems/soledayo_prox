import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/planning_center.dart';

void main() {
  test('part names on their own line become [headings]', () {
    expect(PlanningCenter.toBracketHeadings('VERSE 1\nAmazing grace\n\nChorus:\nMy chains'), '[Verse 1]\nAmazing grace\n\n[Chorus]\nMy chains');
  });

  test('items: songs with lyrics, key, tempo, CCLI and chords; other items kept as they are', () {
    final items = PlanningCenter.parseItems({
      'data': [
        {'id': '1', 'type': 'Item', 'attributes': {'item_type': 'header', 'title': 'Worship'}},
        {
          'id': '2',
          'type': 'Item',
          'attributes': {'item_type': 'song', 'title': 'Amazing Grace'},
          'relationships': {
            'song': {'data': {'type': 'Song', 'id': '9'}},
            'arrangement': {'data': {'type': 'Arrangement', 'id': '5'}},
            'key': {'data': {'type': 'Key', 'id': '7'}},
          },
        },
        {'id': '3', 'type': 'Item', 'attributes': {'item_type': 'item', 'title': 'Romans 8:28-30', 'description': ''}},
      ],
      'included': [
        {'type': 'Song', 'id': '9', 'attributes': {'title': 'Amazing Grace', 'author': 'John Newton', 'ccli_number': 22025}},
        {'type': 'Arrangement', 'id': '5', 'attributes': {'lyrics': 'VERSE 1\nAmazing grace how sweet the sound', 'chord_chart': 'VERSE 1\n[G]Amazing [C]grace how sweet the sound', 'bpm': 72.0}},
        {'type': 'Key', 'id': '7', 'attributes': {'starting_key': 'G'}},
      ],
    });
    expect(items.map((i) => i.kind), ['header', 'song', 'item']);
    final s = items[1].song!;
    expect(s.sections.single.label, 'Verse 1');
    expect(s.key, 'G');
    expect(s.bpm, '72');
    expect(s.ccli, '22025');
    expect(s.chordsFor('Verse 1'), '[G]Amazing [C]grace how sweet the sound');
  });
}
