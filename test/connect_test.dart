import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/screens/operator/connect_dialog.dart';
import 'package:soledayo_prox/services/connect_hub.dart';

void main() {
  test('reads a song sent from Connect', () {
    final it = ConnectItem({
      'id': 7,
      'kind': 'song',
      'title': 'Way Maker',
      'status': 'waiting',
      'service_date': '2026-12-06',
      'details': {'when': 'After the offering', 'order': ['V1', 'C', 'V2', 'C', 'B', 'B', 'C'], 'note': 'Bridge twice'},
      'from': {'id': 3, 'name': 'Bisi', 'department': 'Choir'},
      'created_at': 1796550000,
    });
    expect(it.isSong, isTrue);
    expect(it.waiting, isTrue);
    expect(it.from, 'Bisi');
    expect(it.order.length, 7);
    expect(it.when, 'After the offering');
    // Details sent as an empty list (PHP's empty array) still read.
    expect(ConnectItem({'details': <dynamic>[]}).order, isEmpty);
  });

  test('the order the choir sings becomes the song arrangement', () {
    const song = Song(title: 'Way Maker', sections: [
      SongSection(label: 'Verse 1', text: 'You are here'),
      SongSection(label: 'Verse 2', text: 'You are here touching'),
      SongSection(label: 'Chorus', text: 'Way maker'),
      SongSection(label: 'Bridge', text: 'Even when I don\'t see it'),
    ]);
    expect(ConnectActions.arrangement(song, ['V1', 'C', 'V2', 'C', 'B', 'B', 'C']),
        ['Verse 1', 'Chorus', 'Verse 2', 'Chorus', 'Bridge', 'Bridge', 'Chorus']);
    expect(ConnectActions.arrangement(song, ['X9']), isEmpty);
  });

  test('team messages', () {
    final m = TeamMessage({'id': 4, 'name': 'Pastor', 'label': 'Pastor', 'text': 'Put Jeremiah 29:11 up', 'urgent': true, 'at': 1796550000});
    expect(m.urgent, isTrue);
    expect(m.at.year, 2026);
  });
}
