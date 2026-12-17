import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/deepgram_transcriber.dart';
import 'package:soledayo_prox/services/read_aloud.dart';
import 'package:soledayo_prox/services/speech_settings.dart';

void main() {
  group('sound-alike fixes', () {
    test('parse lines in several forms', () {
      final f = SpeechSettings.parseFixes('jon = John\nfilipians -> Philippians\nsam: Psalm\n\nnonsense');
      expect(f, {'jon': 'John', 'filipians': 'Philippians', 'sam': 'Psalm'});
    });

    test('whole words only, any case, longer first', () {
      final f = {'jon': 'John', 'first jon': '1 John', 'sam': 'Psalm'};
      expect(SpeechSettings.applyFixes('Turn to Jon three sixteen', f), 'Turn to John three sixteen');
      expect(SpeechSettings.applyFixes('first jon one nine', f), '1 John one nine');
      expect(SpeechSettings.applyFixes('Samuel and sam twenty three', f), 'Samuel and Psalm twenty three');
      expect(SpeechSettings.applyFixes('Johnson', f), 'Johnson');
    });

    test('church words split and deduplicated', () {
      expect(SpeechSettings.parseWords('Pastor Ade, Ebenezer;  ebenezer\nJehovah Jireh'), ['Pastor Ade', 'Ebenezer', 'Jehovah Jireh']);
    });
  });

  test('input gain doubles at +6 dB and clips', () {
    final pcm = Uint8List(4);
    ByteData.sublistView(pcm)
      ..setInt16(0, 1000, Endian.little)
      ..setInt16(2, 30000, Endian.little);
    final out = ByteData.sublistView(SpeechSettings.applyGain(pcm, 6.02));
    expect(out.getInt16(0, Endian.little), closeTo(2000, 2));
    expect(out.getInt16(2, Endian.little), 32767);
    expect(identical(SpeechSettings.applyGain(pcm, 0), pcm), isTrue);
  });

  group('auto-version switch', () {
    const versions = [('KJV', 'King James Version'), ('NIV', 'New International Version'), ('AMP', 'Amplified Bible'), ('NKJV', 'New King James Version')];
    test('versions named the way preachers do', () {
      expect(SpeechSettings.versionCue('Romans 8:28 in the NIV', versions), 'NIV');
      expect(SpeechSettings.versionCue('let me read it from the n i v', versions), 'NIV');
      expect(SpeechSettings.versionCue('the Amplified says it this way', versions), 'AMP');
      expect(SpeechSettings.versionCue('in the New King James Version it reads', versions), 'NKJV');
      expect(SpeechSettings.versionCue('NIV puts it like this', versions), 'NIV');
    });

    test('ordinary words are not a version', () {
      expect(SpeechSettings.versionCue('the king said to his servants', versions), isNull);
      expect(SpeechSettings.versionCue('I live in the city', versions), isNull);
    });
  });

  test('Deepgram key terms for Nova-3, keywords for Nova-2', () {
    final u3 = DeepgramTranscriber.url(model: 'nova-3', language: 'en', boost: ['Philippians', 'Pastor Ade']).toString();
    expect(u3, contains('keyterm=Philippians'));
    expect(u3, contains('keyterm=Pastor+Ade'));
    final u2 = DeepgramTranscriber.url(model: 'nova-2', language: 'en', boost: ['Philippians', 'Pastor Ade']).toString();
    expect(u2, contains('keywords=Philippians:2'));
    expect(u2, isNot(contains('Pastor')));
    final many = DeepgramTranscriber.url(model: 'nova-3', language: 'en', boost: List.generate(400, (i) => 'word$i')).toString();
    expect('keyterm='.allMatches(many).length, lessThan(220));
  });

  group('read aloud', () {
    test('a slide split into verses for two voices', () {
      final parts = ReadAloud.verseParts('16 For God so loved\nthe world\n17 For God sent not');
      expect(parts.length, 2);
      expect(parts[0].$2, 0);
      expect(parts[1].$1, '17 For God sent not');
      expect(parts[1].$2, 7); // 16 For God so loved the world = 7 words before
    });

    test('natural voices: male and female, Aura-2 model names', () {
      expect(ReadAloud.cloudVoices.where((v) => v.gender == 'male'), isNotEmpty);
      expect(ReadAloud.cloudVoices.where((v) => v.gender == 'female'), isNotEmpty);
      expect(ReadAloud.cloudVoice('cloud:aura-2-thalia-en')?.name, 'Thalia');
    });

    test('readers keep voice, speed and pitch', () {
      const r = Reader(name: 'Deep male', voice: 'Daniel|en-GB', rate: 0.42, pitch: 0.85, gender: 'male');
      final back = Reader.fromJson(r.toJson())!;
      expect((back.name, back.voice, back.rate, back.pitch, back.gender), ('Deep male', 'Daniel|en-GB', 0.42, 0.85, 'male'));
      expect(const Reader(name: 'n', voice: 'cloud:aura-2-orion-en').cloud, isTrue);
    });
  });
}
