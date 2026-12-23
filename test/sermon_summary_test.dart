import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/sermon_summary.dart';

void main() {
  final r = SermonRecap(
    service: 'Sunday Service',
    date: DateTime(2026, 12, 13),
    title: 'Grace that saves',
    summary: 'God’s grace finds us. It changes how we live. It never runs out.',
    points: ['Grace finds us', 'Grace changes us', 'Grace keeps us', 'Grace sends us'],
    scriptures: [('Ephesians 2:8', 'For by grace are ye saved through faith'), ('Titus 2:11', '')],
    aiScriptures: ['Romans 5:20'],
    songs: ['Amazing Grace'],
  );

  test('the recap as text and as a short post', () {
    expect(r.text, contains('Grace that saves'));
    expect(r.text, contains('Sunday Service · 13 December 2026'));
    expect(r.text, contains('• Grace keeps us'));
    expect(r.text, contains('Ephesians 2:8\nFor by grace'));
    expect(r.post.split('\n').where((l) => l.startsWith('✅')).length, 3);
    expect(r.post, contains('📖 Ephesians 2:8 · Titus 2:11'));
    expect(SermonRecap.fromJson(r.toJson()).text, r.text);
  });

  test('the PDF handout is made', () async {
    final bytes = await SermonSummary.pdf(r);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
