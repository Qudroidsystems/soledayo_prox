import 'dart:async';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'sermon_points.dart';
import '../data/models.dart';

/// Something that went live during the service.
class LogEntry {
  LogEntry({required this.kind, required this.title, required this.group, required this.text, required this.at, this.songId});

  /// 'song' | 'scripture' | 'media' | 'presentation'
  final String kind;

  /// The song title or Bible reference of the item ("John 3:16-18").
  final String title;

  /// The slide: "Verse 1", "John 3:16"…
  final String group;
  final String text;
  final DateTime at;
  final int? songId;

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'title': title,
        'group': group,
        'text': text,
        'at': at.millisecondsSinceEpoch,
        if (songId != null) 'songId': songId,
      };

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        kind: '${j['kind'] ?? ''}',
        title: '${j['title'] ?? ''}',
        group: '${j['group'] ?? ''}',
        text: '${j['text'] ?? ''}',
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
        songId: (j['songId'] as num?)?.toInt(),
      );
}

/// A scripture used in the service, with the words shown.
class UsedScripture {
  UsedScripture(this.ref, this.at);

  final String ref;
  final DateTime at;
  final List<String> verses = [];

  Map<String, dynamic> toJson() => {'ref': ref, 'at': at.millisecondsSinceEpoch, 'text': verses.join('\n')};
}

/// The service so far: every slide that went live, in order. Feeds the phones following along (scriptures),
/// the sermon summary (every scripture used) and the song reports (songs sung).
///
/// A new service starts by itself when nothing has gone live for 6 hours, or with [newService].
class ServiceLog extends GetxService {
  static ServiceLog get to => Get.isRegistered<ServiceLog>() ? Get.find() : Get.put(ServiceLog(), permanent: true);

  static final _box = GetStorage();

  final RxList<LogEntry> entries = <LogEntry>[].obs;
  final Rx<DateTime> started = DateTime.now().obs;

  /// Called when a song goes live (for song reports): the song id and title.
  final List<void Function(int? songId, String title)> onSong = [];

  String _lastKey = '';
  String _lastItem = '';
  Timer? _save;
  Worker? _worker;

  ServiceLog watch() {
    if (_worker != null) return this;
    try {
      final saved = _box.read<Map>('service_log');
      if (saved != null) {
        started.value = DateTime.fromMillisecondsSinceEpoch((saved['started'] as num?)?.toInt() ?? 0);
        entries.assignAll([for (final e in (saved['entries'] as List? ?? const [])) LogEntry.fromJson(Map<String, dynamic>.from(e as Map))]);
      }
    } catch (_) {}
    _worker = ever(Presenter.to.version, (_) => _onChange());
    return this;
  }

  void _onChange() {
    final p = Presenter.to;
    final item = p.liveItem.value;
    final slide = p.currentSlide;
    if (item == null || slide == null || p.liveSlide.value < 0) return;
    if (p.rehearsal.value) return; // a rehearsal is not part of the service's record
    final key = '${item.id}#${p.liveSlide.value}';
    if (key == _lastKey) return;
    _lastKey = key;
    final now = DateTime.now();
    if (entries.isNotEmpty && now.difference(entries.last.at).inHours >= 6) newService();
    if (entries.isEmpty) started.value = now;
    entries.add(LogEntry(kind: item.kind.name, title: item.title, group: slide.group, text: slide.text, at: now, songId: item.songId));
    if (entries.length > 3000) entries.removeRange(0, entries.length - 3000);
    // A song counts once each time it is put up (not for each slide).
    if (item.kind == ScheduleKind.song && _lastItem != item.id) {
      for (final f in onSong) {
        f(item.songId, item.title);
      }
    }
    _lastItem = item.id;
    _save?.cancel();
    _save = Timer(const Duration(seconds: 2), _persist);
  }

  void _persist() => _box.write('service_log', {
        'started': started.value.millisecondsSinceEpoch,
        'entries': [for (final e in entries) e.toJson()],
      });

  /// Starts a new service (clears the list).
  void newService() {
    entries.clear();
    started.value = DateTime.now();
    _lastKey = '';
    _lastItem = '';
    _persist();
  }

  /// Every scripture shown, in the order first shown, with the verses' words (parallel versions: the main one).
  List<UsedScripture> get scriptures {
    final out = <String, UsedScripture>{};
    for (final e in entries.where((e) => e.kind == 'scripture')) {
      // Sermon points and quotes are shown like scripture but are not Bible passages.
      if (e.title == SermonPoints.itemTitle || e.title == SermonPoints.quoteTitle) continue;
      final ref = e.group.isNotEmpty ? e.group : e.title;
      if (ref.trim().isEmpty) continue;
      final words = e.text.replaceAll(ParallelText.columnsMark, '').split(ParallelText.separator).first.trim();
      final u = out.putIfAbsent(ref, () => UsedScripture(ref, e.at));
      if (words.isNotEmpty && !u.verses.contains(words)) u.verses.add(words);
    }
    return out.values.toList();
  }

  /// The songs sung, in order (each once).
  List<String> get songs {
    final seen = <String>{};
    return [for (final e in entries.where((e) => e.kind == 'song')) if (seen.add(e.title)) e.title];
  }

  @override
  void onClose() {
    _worker?.dispose();
    _save?.cancel();
    super.onClose();
  }
}
