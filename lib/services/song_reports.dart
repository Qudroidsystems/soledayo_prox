import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'library_db.dart';
import 'output_service.dart';
import 'service_log.dart';

/// One song in a report: how often it was projected and streamed in the period.
class SongUse {
  SongUse(this.title, this.author, this.ccli, this.copyright);

  final String title;
  final String author;
  final String ccli;
  final String copyright;
  int projected = 0;
  int streamed = 0;
  final List<DateTime> dates = [];

  bool get publicDomain => copyright.toLowerCase().contains('public domain');

  /// Needs reporting to CCLI: not public domain.
  bool get reportable => !publicDomain;
}

/// CCLI song reports: every song put up in a service is counted (once per service), with whether the
/// livestream was on. The report lists each song with its CCLI number, ready to enter on the CCLI site
/// (Reporting › Submit), and exports a CSV.
class SongReports extends GetxService {
  static SongReports get to => Get.isRegistered<SongReports>() ? Get.find() : Get.put(SongReports(), permanent: true);

  static final _box = GetStorage();

  /// The church's CCLI Copyright Licence and Streaming Licence numbers (shown on the report).
  final RxString licence = (_box.read<String>('ccli_licence') ?? '').obs;
  final RxString streamingLicence = (_box.read<String>('ccli_stream') ?? '').obs;

  /// Counting on (default) or off.
  final RxBool counting = (_box.read<bool>('ccli_on') ?? true).obs;
  final RxInt recorded = 0.obs;

  SongReports watch() {
    ServiceLog.to.onSong.add(_onSong);
    return this;
  }

  void setLicence(String v) {
    licence.value = v.trim();
    _box.write('ccli_licence', v.trim());
  }

  void setStreamingLicence(String v) {
    streamingLicence.value = v.trim();
    _box.write('ccli_stream', v.trim());
  }

  void setCounting(bool v) {
    counting.value = v;
    _box.write('ccli_on', v);
  }

  /// Whether the service is being streamed now (NDI on, or a livestream page open).
  static bool get streaming {
    if (Get.isRegistered<OutputService>() && OutputService.to.channel(OutputKind.ndi).status.value == OutputStatus.running) return true;
    return Presenter.to.clients.any((c) => c.name == 'Livestream lower third' || c.name == 'Captions page');
  }

  Future<void> _onSong(int? songId, String title) async {
    if (!counting.value) return;
    if (Presenter.to.rehearsal.value) return; // songs sung in a rehearsal are not reported
    try {
      final db = LibraryDb.instance;
      final last = await db.lastUsage(title);
      // The same song again in the same service counts once.
      if (last != null && DateTime.now().millisecondsSinceEpoch - last < const Duration(hours: 4).inMilliseconds) return;
      final song = Presenter.to.songById(songId);
      await db.addUsage({
        'song_id': songId,
        'title': title,
        'author': song?.author ?? '',
        'ccli': song?.ccli ?? '',
        'copyright': song?.copyright ?? '',
        'service': Presenter.to.serviceName.value,
        'streamed': streaming ? 1 : 0,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
      recorded.value++;
    } catch (_) {}
  }

  /// The songs used from [from] up to [to], most used first.
  Future<List<SongUse>> report(DateTime from, DateTime to) async {
    final rows = await LibraryDb.instance.usage(from, to);
    return summarise(rows);
  }

  /// Groups usage rows by song (CCLI number, or title). Public for tests.
  static List<SongUse> summarise(List<Map<String, Object?>> rows) {
    final by = <String, SongUse>{};
    for (final r in rows) {
      final ccli = '${r['ccli'] ?? ''}'.trim();
      final title = '${r['title'] ?? ''}';
      final key = ccli.isNotEmpty ? 'c$ccli' : 't${title.toLowerCase()}';
      final u = by.putIfAbsent(key, () => SongUse(title, '${r['author'] ?? ''}', ccli, '${r['copyright'] ?? ''}'));
      u.projected++;
      if ((r['streamed'] as num?) == 1) u.streamed++;
      u.dates.add(DateTime.fromMillisecondsSinceEpoch((r['at'] as num?)?.toInt() ?? 0));
    }
    final list = by.values.toList()..sort((a, b) => b.projected != a.projected ? b.projected - a.projected : a.title.compareTo(b.title));
    return list;
  }

  /// CSV for the church's records or CCLI's bulk entry: CCLI number, title, author, times projected, times streamed, dates.
  static String csv(List<SongUse> list) {
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    String d(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    return [
      'CCLI Song Number,Title,Author,Times Projected,Times Streamed,Public Domain,Dates',
      for (final u in list)
        [q(u.ccli), q(u.title), q(u.author), '${u.projected}', '${u.streamed}', u.publicDomain ? 'yes' : 'no', q(u.dates.map(d).join(' '))].join(','),
    ].join('\n');
  }
}
