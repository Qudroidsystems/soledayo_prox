import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/models.dart';

void main() {
  const song = Song(title: 'Test', sections: [
    SongSection(label: 'Verse 1', text: 'a\nb\nc\nd\ne\nf', translation: 'A\nB\nC\nD\nE\nF'),
    SongSection(label: 'Chorus', text: 'x\ny'),
  ]);

  test('lines per slide and parts', () {
    final two = song.slides(maxLines: 2);
    expect(two.length, 4);
    expect(Song.partLabel(two, 1), 'Verse 1 (2/3)');
    expect(Song.partLabel(two, 3), 'Chorus');
    expect(song.slides(maxLines: 1).length, 8);
    expect(song.slides(maxLines: 6).length, 2);
  });

  test('translation and both languages', () {
    expect(song.slides(language: 'translation').first.text, startsWith('A\nB'));
    final both = song.slides(maxLines: 2, language: 'both');
    expect(both.first.text, 'a\nb\nA\nB');
    expect(both.last.text, 'x\ny'); // no translation: primary only
    final back = SongSection.fromJson(song.sections.first.toJson());
    expect(back.translation, startsWith('A'));
  });
}
