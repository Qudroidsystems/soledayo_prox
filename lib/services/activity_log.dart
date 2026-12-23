import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../controllers/account.dart';

/// One thing someone did in SoleXpro: who, when, what.
class ActivityEntry {
  ActivityEntry({required this.at, required this.who, required this.role, required this.action, this.detail = ''});

  final DateTime at;
  final String who;
  final String role;

  /// Short kind: 'live', 'song', 'theme', 'bible', 'team', 'backup', 'rooms', 'giving', 'denied'…
  final String action;
  final String detail;

  Map<String, dynamic> toJson() => {'at': at.millisecondsSinceEpoch, 'who': who, 'role': role, 'action': action, 'detail': detail};

  factory ActivityEntry.fromJson(Map j) => ActivityEntry(
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
        who: '${j['who'] ?? ''}',
        role: '${j['role'] ?? ''}',
        action: '${j['action'] ?? ''}',
        detail: '${j['detail'] ?? ''}',
      );
}

/// The activity log: what each team member did on this laptop (went live, changed songs, themes,
/// Bible versions, the team, backups…). Kept on the laptop (the newest 5,000 lines) and, when the
/// laptop is signed in to the church server, copied there too so admins see every laptop together.
class ActivityLog extends GetxService {
  static ActivityLog get to => Get.isRegistered<ActivityLog>() ? Get.find() : Get.put(ActivityLog(), permanent: true);

  /// Who is using the laptop now (set by the team lock or the church account).
  static String Function() currentName = () => '';
  static String Function() currentRole = () => '';

  /// Who is using this laptop now (team login or church account), or ''.
  static String whoNow() {
    var w = currentName();
    if (w.isEmpty && Get.isRegistered<Account>() && Account.to.signedIn.value) w = Account.to.name.value;
    return w;
  }

  final RxList<ActivityEntry> entries = <ActivityEntry>[].obs;
  final List<ActivityEntry> _unsent = [];
  Timer? _save;
  Timer? _push;
  String _lastKey = '';
  DateTime _lastAt = DateTime(2000);
  bool _loaded = false;

  static Future<File> _file() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}activity');
    if (!await d.exists()) await d.create(recursive: true);
    return File('${d.path}${Platform.pathSeparator}activity.json');
  }

  Future<ActivityLog> start() async {
    if (_loaded) return this;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List;
        entries.assignAll([for (final j in list) ActivityEntry.fromJson(j as Map)]);
      }
    } catch (_) {}
    _push = Timer.periodic(const Duration(seconds: 45), (_) => _sendToServer());
    return this;
  }

  /// Writes a line. The same action and detail within 3 seconds is written once (a held key, a double click).
  void add(String action, [String detail = '']) {
    final now = DateTime.now();
    final key = '$action|$detail';
    if (key == _lastKey && now.difference(_lastAt).inSeconds < 3) return;
    _lastKey = key;
    _lastAt = now;
    var who = currentName();
    var role = currentRole();
    if (who.isEmpty && Get.isRegistered<Account>() && Account.to.signedIn.value) {
      who = Account.to.name.value;
      role = Account.to.roleSummary;
    }
    final e = ActivityEntry(at: now, who: who.isEmpty ? 'Operator' : who, role: role, action: action, detail: detail);
    entries.insert(0, e);
    if (entries.length > 5000) entries.removeRange(5000, entries.length);
    _unsent.add(e);
    _save?.cancel();
    _save = Timer(const Duration(seconds: 2), _write);
  }

  Future<void> _write() async {
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode([for (final e in entries) e.toJson()]));
    } catch (_) {}
  }

  /// Copies new lines to the church server (POST /activity) when signed in; kept for later when offline.
  Future<void> _sendToServer() async {
    if (_unsent.isEmpty || !Get.isRegistered<Account>()) return;
    final acc = Account.to;
    if (!acc.signedIn.value || acc.server.value.isEmpty) return;
    final batch = List<ActivityEntry>.of(_unsent.take(200));
    try {
      await acc.api.post('/activity', {
        'device': _device(),
        'entries': [for (final e in batch) e.toJson()],
      });
      _unsent.removeRange(0, batch.length);
    } catch (_) {}
  }

  static String _device() {
    try {
      return Platform.localHostname;
    } catch (_) {
      return 'SoleXpro';
    }
  }

  /// The log as a spreadsheet (CSV), newest first.
  String toCsv(Iterable<ActivityEntry> list) {
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    final b = StringBuffer('Time,Who,Role,Action,Detail\n');
    for (final e in list) {
      b.writeln([q(e.at.toIso8601String()), q(e.who), q(e.role), q(e.action), q(e.detail)].join(','));
    }
    return b.toString();
  }

  Future<void> clear() async {
    entries.clear();
    await _write();
  }

  @override
  void onClose() {
    _push?.cancel();
    _write();
    super.onClose();
  }
}
