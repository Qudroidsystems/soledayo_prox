import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/easyworship_import.dart';
import 'package:soledayo_prox/data/song_import.dart';

void main() {
  const rtf = r'{\rtf1\ansi\deff0\sdeasyworship2{\fonttbl{\f0 Tahoma;}}{\colortbl ;\red255\green255\blue255;}'
      r'\pard\sdlistlevel0\sdewparatemplatestyle101{\*\sdasfactor 1}{\*\sdasbaseline 30}\sdparawordwrap1 Verse 1\par '
      r'Amazing grace how sweet the sound\par That saved a wretch like me\par\par '
      r'I once was lost but now am found\par Was blind but now I see\par\par '
      r'Chorus\par My chains are gone\par I\rquote ve been set free\par\par '
      r'Verse 2\par \u8216?Twas grace that taught\par}';

  test('EasyWorship RTF to text', () {
    final t = EasyWorshipImport.rtfToText(rtf);
    expect(t, contains('Amazing grace how sweet the sound'));
    expect(t, contains('I’ve been set free'));
    expect(t, contains('‘Twas grace'));
    expect(t, isNot(contains('Tahoma')));
    expect(t, isNot(contains('sdasfactor')));
  });

  test('EasyWorship sections', () {
    final s = EasyWorshipImport.song(title: 'Amazing Grace', author: 'John Newton', words: rtf)!;
    expect(s.sections.map((x) => x.label), ['Verse 1', 'Chorus', 'Verse 2']);
    expect(s.sections.first.lines.length, 4);
  });

  test('ChordPro', () {
    const pro = '{title: Way Maker}\n{artist: Sinach}\n\n{comment: Verse 1}\n[G]You are here, [D]moving in our midst\n\n{soc}\nWay maker, miracle worker\n{eoc}\n';
    final s = SongImport.parse('waymaker.pro', pro)!;
    expect(s.title, 'Way Maker');
    expect(s.author, 'Sinach');
    expect(s.sections.map((x) => x.label), ['Verse 1', 'Chorus']);
    expect(s.sections.first.text, 'You are here, moving in our midst');
  });
}
