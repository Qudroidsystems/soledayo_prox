import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/easyworship_import.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/services/band_view.dart';

void main() {
  test('chord charts: part names are headings, chords stay', () {
    final c = Song.parseChords('[Verse 1]\n[G]Amazing [C]grace\n[G] [D]\n\n[Chorus]\n[C]My chains are gone');
    expect(c.keys, ['Verse 1', 'Chorus']);
    expect(c['Verse 1'], '[G]Amazing [C]grace\n[G] [D]');
  });

  test('ChordPro keeps chords, key, tempo and CCLI number for the band', () {
    final s = ChordProImport.parse('x', '{title: Amazing Grace}\n{key: G}\n{tempo: 72}\n{ccli: 22025}\n{start_of_verse: Verse 1}\n[G]Amazing [C]grace how [G]sweet\n{end_of_verse}\n')!;
    expect(s.sections.first.text, 'Amazing grace how sweet');
    expect(s.key, 'G');
    expect(s.bpm, '72');
    expect(s.ccli, '22025');
    expect(s.chordsFor('Verse 1'), '[G]Amazing [C]grace how [G]sweet');
  });

  test('CCLI number is read from the copyright line', () {
    expect(const Song(title: 't', copyright: '© 2001 Someone · CCLI Song #3350395').ccli, '3350395');
  });

  test('a slide gets the chart lines that match its words', () {
    const song = Song(title: 't', meta: {
      'chords': {'Verse 1': '[G]Amazing [C]grace\n[D]How sweet the [G]sound'}
    });
    const slide = SlideData(group: 'Verse 1', text: 'How sweet the sound');
    expect(BandView.chartFor(song, slide), ['[D]How sweet the [G]sound']);
    expect(BandView.chartFor(null, slide), ['How sweet the sound']);
  });
}
