import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/bible.dart';
import 'package:soledayo_prox/data/bible_import.dart';
import 'package:soledayo_prox/data/models.dart';

String verse(BibleData d, int book, int chapter, int v) => d.books[book][chapter - 1][v - 1];

void main() {
  test('USFM book (eBible.org style): markers, footnotes and headings removed', () {
    const usfm = r'''\id JHN 43-JHN-yor.sfm Yoruba Contemporary Bible
\ide UTF-8
\h Johanu
\mt1 Johanu
\c 3
\s1 Jesu kọ́ Nikodemu
\p
\v 1 \w Ọkùnrin|strong="G0444"\w* kan wà nínú \add àwọn\add* Farisi\f + \fr 3:1 \ft Àkíyèsí.\f*, \nd Olúwa\nd* ń jẹ́ Nikodemu.
\v 2 Òun ni ó tọ Jesu wá ní òru,
\q1 ó sì wí fún un pé,
\q2 “Rabbi, àwa mọ̀.”\x - \xo 3:2 \xt Jh 9:16.\x*
\s1 A heading that must not leak
\p
\v 16 Nítorí Ọlọ́run fẹ́ aráyé tó~bẹ́ẹ̀.
\c 4
\p \v 1 Next chapter \wj red letters\wj* here.
''';
    final d = BibleImport.parse({'43-JHN-yor.sfm': usfm})!;
    expect(d.name, 'Yoruba Contemporary Bible');
    expect(verse(d, 42, 3, 1), 'Ọkùnrin kan wà nínú àwọn Farisi, Olúwa ń jẹ́ Nikodemu.');
    expect(verse(d, 42, 3, 2), 'Òun ni ó tọ Jesu wá ní òru, ó sì wí fún un pé, “Rabbi, àwa mọ̀.”');
    expect(verse(d, 42, 3, 16), 'Nítorí Ọlọ́run fẹ́ aráyé tó bẹ́ẹ̀.');
    expect(verse(d, 42, 4, 1), 'Next chapter red letters here.');
    expect(d.coverage, '1 book');
  });

  test('USFM: several books together, book found from the file name when \\id is missing', () {
    final d = BibleImport.parse({
      '02-GENeng.usfm': '\\c 1\n\\p\n\\v 1 In the beginning.\n',
      '70-MATeng.usfm': '\\id MAT\n\\c 1\n\\v 1 The book of the generation.\n',
    })!;
    expect(verse(d, 0, 1, 1), 'In the beginning.');
    expect(verse(d, 39, 1, 1), 'The book of the generation.');
    expect(d.bookCount, 2);
  });

  test('OSIS with milestone verses (CrossWire / open-bibles)', () {
    const osis = '''<?xml version="1.0" encoding="utf-8"?><osis><osisText osisIDWork="Bible.en.kjv">
<header><work osisWork="kjv"><title>King James Version</title><rights>Public domain</rights></work></header>
<div type="book" osisID="Gen"><title type="main">Genesis</title><chapter osisRef="Gen.1" sID="Gen.1.seID.1" n="1" />
<p><verse osisID="Gen.1.1" sID="Gen.1.1.seID.2" n="1" />In the beginning God created the heaven and the earth.
<verse eID="Gen.1.1.seID.2" /><verse osisID="Gen.1.2" sID="Gen.1.2.seID.3" n="2" />And the earth was without form, and void; and darkness
<transChange type="added">was</transChange> upon the face of the deep.<note>A note.</note>
<verse eID="Gen.1.2.seID.3" /></p><chapter eID="Gen.1.seID.1" /></div>
<div type="book" osisID="John"><chapter osisID="John.3"><verse osisID="John.3.16">For God so loved the world.</verse></chapter></div>
</osisText></osis>''';
    final d = BibleImport.parse({'kjv.osis.xml': osis})!;
    expect(d.abbr, 'KJV');
    expect(d.name, 'King James Version');
    expect(d.copyright, 'Public domain');
    expect(verse(d, 0, 1, 1), 'In the beginning God created the heaven and the earth.');
    expect(verse(d, 0, 1, 2), 'And the earth was without form, and void; and darkness was upon the face of the deep.');
    expect(verse(d, 42, 3, 16), 'For God so loved the world.');
  });

  test('Zefania XML', () {
    const zef = '''﻿<?xml version="1.0" encoding="utf-8"?>
<XMLBIBLE biblename="American Standard Version"><INFORMATION><title>American Standard Version</title><identifier>ASV</identifier></INFORMATION>
<BIBLEBOOK bnumber="19" bname="Psalms"><CHAPTER cnumber="23">
<VERS vnumber="1">Jehovah is my shepherd; I shall not want.</VERS>
<VERS vnumber="2">He maketh me to lie down<NOTE type="x-studynote">Hebrew.</NOTE> in green pastures &amp; more.</VERS>
</CHAPTER></BIBLEBOOK></XMLBIBLE>''';
    final d = BibleImport.parse({'asv.xml': zef})!;
    expect(d.abbr, 'ASV');
    expect(d.name, 'American Standard Version');
    expect(verse(d, 18, 23, 1), 'Jehovah is my shepherd; I shall not want.');
    expect(verse(d, 18, 23, 2), 'He maketh me to lie down in green pastures & more.');
  });

  test('USFX (eBible.org one-file XML)', () {
    const usfx = '''<?xml version="1.0" encoding="UTF-8"?><usfx><book id="GEN"><id id="GEN">World English Bible (WEB)
</id><h>Genesis</h><c id="1"/>
<p><v id="1"/>In the beginning, God<f caller="+">The Hebrew word.</f> created the heavens and the earth.
<ve/><v id="2"/>The earth was formless and empty.
<ve/></p></book></usfx>''';
    final d = BibleImport.parse({'eng-web.usfx.xml': usfx})!;
    expect(d.name, 'World English Bible (WEB)');
    expect(d.abbr, 'ENG');
    expect(verse(d, 0, 1, 1), 'In the beginning, God created the heavens and the earth.');
    expect(verse(d, 0, 1, 2), 'The earth was formless and empty.');
  });

  test('OpenSong: English names, or book order for other languages (New Testament starts at Matthew)', () {
    final en = BibleImport.parse({'en.xmm': '<bible><b n="John"><c n="3"><v n="16">For God so loved.</v></c></b></bible>'})!;
    expect(verse(en, 42, 3, 16), 'For God so loved.');
    final books = [for (var i = 0; i < 27; i++) '<b n="Iwe$i"><c n="1"><v n="1">t$i</v></c></b>'].join();
    final nt = BibleImport.parse({'yo.xmm': '<bible>$books</bible>'})!;
    expect(verse(nt, 39, 1, 1), 't0'); // Matthew
    expect(nt.coverage, 'New Testament');
  });

  test('VPL lines', () {
    final d = BibleImport.parse({'web_vpl.txt': 'GEN 1:1 In the beginning.\nREV 22:21 Amen.\n'})!;
    expect(verse(d, 0, 1, 1), 'In the beginning.');
    expect(verse(d, 65, 22, 21), 'Amen.');
  });

  test('saved format round trip, and use as a Bible', () {
    final d = BibleImport.parse({'web_vpl.txt': 'JHN 3:16 For God so loved the world.\n'})!.copyWith(abbr: 'WEB', name: 'World English Bible');
    final back = BibleImport.parse({'WEB.json': jsonEncode(d.toJson())})!;
    expect(back.abbr, 'WEB');
    expect(back.name, 'World English Bible');
    final b = Bible.fromData(back);
    final s = b.slides(BibleRef.parse('John 3:16')!);
    expect(s.single.text, 'For God so loved the world.');
    expect(s.single.footer, 'John 3:16 · WEB');
    expect(b.hasBook(0), isFalse);
  });

  test('nothing readable gives null', () {
    expect(BibleImport.parse({'readme.txt': 'Hello there'}), isNull);
  });

  test('parallel versions on one slide: stacked or side by side', () {
    final stacked = ParallelText.join(['For God so loved the world.', 'Nítorí Ọlọ́run fẹ́ aráyé.'], columns: false);
    expect(ParallelText.isParallel(stacked), isTrue);
    expect(ParallelText.isColumns(stacked), isFalse);
    expect(ParallelText.parts(stacked), ['For God so loved the world.', 'Nítorí Ọlọ́run fẹ́ aráyé.']);
    final cols = ParallelText.join(['a', 'b', 'c'], columns: true);
    expect(ParallelText.isColumns(cols), isTrue);
    expect(ParallelText.parts(cols), ['a', 'b', 'c']);
    expect(ParallelText.isParallel('Just one version.'), isFalse);
  });
}
