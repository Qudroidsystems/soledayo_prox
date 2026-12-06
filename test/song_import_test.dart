import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/song_import.dart';

void main() {
  test('CCLI SongSelect lyrics (.txt)', () {
    const txt = '''Amazing Grace

Verse 1
Amazing grace how sweet the sound
That saved a wretch like me

Chorus
My chains are gone

Verse 2
'Twas grace that taught my heart to fear

John Newton | Edwin Excell
CCLI Song # 22025
© Words: Public Domain
For use solely with the SongSelect® Terms of Use.
CCLI License # 1234567''';
    final s = SongImport.parse('Amazing Grace.txt', txt)!;
    expect(s.title, 'Amazing Grace');
    expect(s.author, 'John Newton, Edwin Excell');
    expect(s.sections.map((x) => x.label), ['Verse 1', 'Chorus', 'Verse 2']);
    expect(s.copyright, contains('CCLI Song #22025'));
    expect(s.sections.last.text, "'Twas grace that taught my heart to fear");
  });

  test('SongSelect .usr', () {
    const usr = '''[File]
Type=SongPro
Version=3.0
[S A22025]
Title=Amazing Grace
Author=John Newton | Edwin Excell
Copyright=Public Domain
Fields=Verse 1/tChorus
Words=Amazing grace/nhow sweet the sound/tMy chains are gone/n''';
    final s = SongImport.parse('song.usr', usr)!;
    expect(s.title, 'Amazing Grace');
    expect(s.author, 'John Newton, Edwin Excell');
    expect(s.sections.first.text, 'Amazing grace\nhow sweet the sound');
    expect(s.sections.map((x) => x.label), ['Verse 1', 'Chorus']);
    expect(s.copyright, 'Public Domain · CCLI Song #22025');
  });

  test('OpenLyrics .xml', () {
    const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<song xmlns="http://openlyrics.info/namespace/2009/song" version="0.9">
  <properties>
    <titles><title>Holy, Holy, Holy</title></titles>
    <authors><author>Reginald Heber</author></authors>
    <released>1826</released>
  </properties>
  <lyrics>
    <verse name="v1"><lines>Holy, holy, holy! Lord God Almighty!<br/>Early in the morning</lines></verse>
    <verse name="c"><lines>A chorus &amp; more</lines></verse>
  </lyrics>
</song>''';
    final s = SongImport.parse('holy.xml', xml)!;
    expect(s.title, 'Holy, Holy, Holy');
    expect(s.author, 'Reginald Heber');
    expect(s.year, '1826');
    expect(s.sections.map((x) => x.label), ['Verse 1', 'Chorus']);
    expect(s.sections.first.text, 'Holy, holy, holy! Lord God Almighty!\nEarly in the morning');
    expect(s.sections.last.text, 'A chorus & more');
  });

  test('plain text with blank lines', () {
    final s = SongImport.parse('My Song.txt', 'line one\nline two\n\nline three\nline four')!;
    expect(s.title, 'My Song');
    expect(s.sections.length, 2);
  });

  test('an empty file is not a song', () {
    expect(SongImport.parse('empty.txt', '   '), isNull);
  });
}
