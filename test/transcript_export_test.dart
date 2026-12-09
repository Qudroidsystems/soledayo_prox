import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/transcript_export.dart';
import 'package:soledayo_prox/services/verse_listener.dart';

void main() {
  test('transcript as text and PDF', () async {
    final t = DateTime(2026, 12, 9, 10, 30, 5);
    final lines = [TranscriptLine(t, 'Turn with me to John chapter three.'), TranscriptLine(t.add(const Duration(seconds: 9)), 'For God so loved the world.')];
    expect(TranscriptExport.fileName(t, 'pdf'), 'SoleXpro Transcript 2026-12-09 1030.pdf');
    expect(TranscriptExport.text(lines), contains('[10:30:14] For God so loved the world.'));
    final pdf = await TranscriptExport.pdf(lines, subtitle: 'Sunday Service');
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
  });
}
