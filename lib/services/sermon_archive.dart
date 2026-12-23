import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../controllers/account.dart';
import '../controllers/presenter.dart';
import '../data/models.dart';
import 'activity_log.dart';
import 'recorder.dart';
import 'verse_listener.dart';

/// One sermon: when, who, the verses shown, notes, the transcript and the recording.
class Sermon {
  Sermon({
    required this.id,
    required this.date,
    this.title = '',
    this.preacher = '',
    this.series = '',
    this.service = '',
    List<String>? verses,
    List<String>? songs,
    this.notes = '',
    this.transcript = '',
    this.recording = '',
  })  : verses = verses ?? [],
        songs = songs ?? [];

  final String id;
  DateTime date;
  String title;
  String preacher;
  String series;
  String service;

  /// Bible references shown, in order ("John 3:16-18").
  final List<String> verses;

  /// Songs sung in the same service.
  final List<String> songs;
  String notes;
  String transcript;

  /// The recording file on this computer ('' = none).
  String recording;

  String get heading => title.trim().isEmpty ? (service.isEmpty ? 'Sermon' : service) : title.trim();

  /// Everything searched, in lower case.
  String get haystack => [title, preacher, series, service, verses.join(' '), songs.join(' '), notes, transcript].join('\n').toLowerCase();

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.millisecondsSinceEpoch,
        'title': title,
        'preacher': preacher,
        'series': series,
        'service': service,
        'verses': verses,
        'songs': songs,
        'notes': notes,
        'transcript': transcript,
        'recording': recording,
      };

  factory Sermon.fromJson(Map j) => Sermon(
        id: '${j['id']}',
        date: DateTime.fromMillisecondsSinceEpoch((j['date'] as num?)?.toInt() ?? 0),
        title: '${j['title'] ?? ''}',
        preacher: '${j['preacher'] ?? ''}',
        series: '${j['series'] ?? ''}',
        service: '${j['service'] ?? ''}',
        verses: [for (final v in (j['verses'] as List? ?? const [])) '$v'],
        songs: [for (final v in (j['songs'] as List? ?? const [])) '$v'],
        notes: '${j['notes'] ?? ''}',
        transcript: '${j['transcript'] ?? ''}',
        recording: '${j['recording'] ?? ''}',
      );
}

/// The sermon archive: a searchable record of past sermons. While a service runs, the scriptures and
/// songs that go live and the recording are added to today's sermon by themselves; after the service
/// the operator adds the title, preacher, series and notes, and can keep the live transcript.
class SermonArchive extends GetxService {
  static SermonArchive get to => Get.isRegistered<SermonArchive>() ? Get.find() : Get.put(SermonArchive(), permanent: true);

  final RxList<Sermon> sermons = <Sermon>[].obs;

  /// Fill in today's sermon by itself from what goes live.
  final RxBool autoCapture = true.obs;
  final RxString lastPreacher = ''.obs;
  final RxString lastSeries = ''.obs;

  Timer? _save;
  bool _started = false;
  String _lastItem = '';

  static Future<File> _file() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}sermons');
    if (!await d.exists()) await d.create(recursive: true);
    return File('${d.path}${Platform.pathSeparator}sermons.json');
  }

  Future<SermonArchive> start() async {
    if (_started) return this;
    _started = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map;
        sermons.assignAll([for (final s in (j['sermons'] as List? ?? const [])) Sermon.fromJson(s as Map)]);
        autoCapture.value = j['auto'] != false;
        lastPreacher.value = '${j['preacher'] ?? ''}';
        lastSeries.value = '${j['series'] ?? ''}';
      }
    } catch (_) {}
    _sort();
    if (Get.isRegistered<Presenter>()) ever(Presenter.to.liveItem, (_) => _captureLive());
    if (Get.isRegistered<Recorder>()) ever(Recorder.to.file, (String f) => _captureRecording(f));
    return this;
  }

  void _sort() => sermons.sort((a, b) => b.date.compareTo(a.date));

  void saveSoon() {
    _save?.cancel();
    _save = Timer(const Duration(seconds: 1), _write);
    sermons.refresh();
  }

  Future<void> _write() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({
        'auto': autoCapture.value,
        'preacher': lastPreacher.value,
        'series': lastSeries.value,
        'sermons': [for (final s in sermons) s.toJson()],
      }));
    } catch (_) {}
  }

  static String _newId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  bool get mayEdit => !Get.isRegistered<Account>() || Account.to.can('sermons.manage');

  /// Today's sermon (made when first needed; a new one after 6 quiet hours).
  Sermon today({bool create = true}) {
    final now = DateTime.now();
    final recent = sermons.firstWhereOrNull((s) => now.difference(s.date).inHours < 6);
    if (recent != null || !create) return recent ?? Sermon(id: '', date: now);
    final s = Sermon(
      id: _newId(),
      date: now,
      service: Get.isRegistered<Presenter>() ? Presenter.to.serviceName.value : '',
      preacher: lastPreacher.value,
      series: lastSeries.value,
    );
    sermons.insert(0, s);
    saveSoon();
    return s;
  }

  void _captureLive() {
    if (!autoCapture.value) return;
    final item = Presenter.to.liveItem.value;
    if (item == null || item.id == _lastItem) return;
    _lastItem = item.id;
    if (item.kind == ScheduleKind.scripture) {
      final s = today();
      final ref = item.title.trim();
      if (ref.isNotEmpty && !s.verses.contains(ref)) s.verses.add(ref);
      saveSoon();
    } else if (item.kind == ScheduleKind.song) {
      final s = today();
      if (!s.songs.contains(item.title)) s.songs.add(item.title);
      saveSoon();
    }
  }

  void _captureRecording(String file) {
    if (!autoCapture.value || file.isEmpty) return;
    final s = today();
    s.recording = file;
    saveSoon();
  }

  /// Keeps the live transcript (from Live detection) in [s].
  int keepTranscript(Sermon s) {
    if (!Get.isRegistered<VerseListener>()) return 0;
    final lines = VerseListener.to.lines.where((l) => l.at.isAfter(s.date.subtract(const Duration(hours: 1)))).map((l) => l.text).toList();
    if (lines.isEmpty) return 0;
    s.transcript = lines.join('\n');
    saveSoon();
    return lines.length;
  }

  Sermon add() {
    final s = Sermon(id: _newId(), date: DateTime.now(), preacher: lastPreacher.value, series: lastSeries.value);
    sermons.insert(0, s);
    saveSoon();
    return s;
  }

  void update(Sermon s) {
    if (s.preacher.trim().isNotEmpty) lastPreacher.value = s.preacher.trim();
    if (s.series.trim().isNotEmpty) lastSeries.value = s.series.trim();
    _sort();
    saveSoon();
  }

  void delete(Sermon s) {
    sermons.remove(s);
    ActivityLog.to.add('sermon', 'Deleted ${s.heading} (${s.date.toIso8601String().substring(0, 10)})');
    saveSoon();
  }

  void setAuto(bool v) {
    autoCapture.value = v;
    saveSoon();
  }

  /// Sermons matching every word of [q] (title, preacher, series, verses, songs, notes, transcript),
  /// optionally only one [preacher] or [series].
  List<Sermon> search(String q, {String preacher = '', String series = ''}) {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return [
      for (final s in sermons)
        if ((preacher.isEmpty || s.preacher == preacher) && (series.isEmpty || s.series == series) && words.every(s.haystack.contains)) s,
    ];
  }

  List<String> get preachers => {for (final s in sermons) if (s.preacher.trim().isNotEmpty) s.preacher.trim()}.toList()..sort();
  List<String> get seriesNames => {for (final s in sermons) if (s.series.trim().isNotEmpty) s.series.trim()}.toList()..sort();

  /// A plain-text page for one sermon (to share or print).
  String asText(Sermon s) {
    final b = StringBuffer()
      ..writeln(s.heading)
      ..writeln('${_date(s.date)}${s.preacher.isEmpty ? '' : ' · ${s.preacher}'}${s.series.isEmpty ? '' : ' · ${s.series}'}')
      ..writeln();
    if (s.verses.isNotEmpty) b.writeln('Scriptures: ${s.verses.join('; ')}');
    if (s.songs.isNotEmpty) b.writeln('Songs: ${s.songs.join('; ')}');
    if (s.notes.trim().isNotEmpty) {
      b
        ..writeln()
        ..writeln(s.notes.trim());
    }
    if (s.transcript.trim().isNotEmpty) {
      b
        ..writeln()
        ..writeln('Transcript')
        ..writeln(s.transcript.trim());
    }
    return b.toString();
  }

  /// The whole archive as a spreadsheet (CSV).
  String toCsv() {
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    final b = StringBuffer('Date,Title,Preacher,Series,Scriptures,Songs,Notes,Recording\n');
    for (final s in sermons) {
      b.writeln([q(_date(s.date)), q(s.heading), q(s.preacher), q(s.series), q(s.verses.join('; ')), q(s.songs.join('; ')), q(s.notes), q(s.recording)].join(','));
    }
    return b.toString();
  }

  static String _date(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// For the backup (recordings stay on the computer; their file names are kept).
  Map<String, dynamic> exportJson() => {'sermons': [for (final s in sermons) s.toJson()]};

  /// From a backup: adds sermons this laptop does not have yet.
  int importJson(Map j) {
    var n = 0;
    for (final x in (j['sermons'] as List? ?? const [])) {
      final s = Sermon.fromJson(x as Map);
      if (sermons.any((o) => o.id == s.id)) continue;
      sermons.add(s);
      n++;
    }
    _sort();
    saveSoon();
    return n;
  }
}
