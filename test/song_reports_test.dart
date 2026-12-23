import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/services/song_reports.dart';

void main() {
  test('usage is grouped by CCLI number, most used first, with a CSV', () {
    final day = DateTime(2026, 12, 6).millisecondsSinceEpoch;
    final list = SongReports.summarise([
      {'title': 'Way Maker', 'ccli': '7115744', 'author': 'Sinach', 'streamed': 1, 'at': day},
      {'title': 'Way maker', 'ccli': '7115744', 'author': 'Sinach', 'streamed': 0, 'at': day + 7 * 86400000},
      {'title': 'Amazing Grace', 'ccli': '', 'copyright': 'Public domain', 'streamed': 0, 'at': day},
    ]);
    expect(list.first.title, 'Way Maker');
    expect(list.first.projected, 2);
    expect(list.first.streamed, 1);
    expect(list.last.reportable, isFalse);
    final csv = SongReports.csv(list).split('\n');
    expect(csv[1], '"7115744","Way Maker","Sinach",2,1,no,"2026-12-06 2026-12-13"');
  });
}
