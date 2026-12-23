import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';

import '../controllers/account.dart';
import 'cloud_api.dart';

/// A song or announcement sent in from SOLEDAYO Connect.
class ConnectItem {
  ConnectItem(this.j);

  final Map<String, dynamic> j;

  int get id => (j['id'] as num?)?.toInt() ?? 0;
  String get kind => '${j['kind'] ?? ''}';
  bool get isSong => kind == 'song';
  String get title => '${j['title'] ?? ''}';
  String get body => '${j['body'] ?? ''}';
  String get status => '${j['status'] ?? 'waiting'}';
  bool get waiting => status == 'waiting';
  String get reply => '${j['reply'] ?? ''}';
  bool get hasPicture => j['has_picture'] == true;
  String get from => '${(j['from'] as Map?)?['name'] ?? ''}';
  String get department => '${(j['from'] as Map?)?['department'] ?? ''}';
  String get serviceDate => '${j['service_date'] ?? ''}';
  Map<String, dynamic> get details => j['details'] is Map ? Map<String, dynamic>.from(j['details'] as Map) : const {};
  String get when => '${details['when'] ?? ''}';
  String get note => '${details['note'] ?? ''}';
  List<String> get order => [for (final o in (details['order'] as List?) ?? const []) '$o'];
  List<String> get show => [for (final o in (details['show'] as List?) ?? const []) '$o'];
  String get until => '${details['until'] ?? ''}';
  DateTime get sentAt => DateTime.fromMillisecondsSinceEpoch(((j['created_at'] as num?)?.toInt() ?? 0) * 1000);
}

/// A line in the team chat.
class TeamMessage {
  TeamMessage(this.j);

  final Map<String, dynamic> j;

  int get id => (j['id'] as num?)?.toInt() ?? 0;
  String get name => '${j['name'] ?? ''}';
  String get label => '${j['label'] ?? ''}';
  String get text => '${j['text'] ?? ''}';
  bool get urgent => j['urgent'] == true;
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(((j['at'] as num?)?.toInt() ?? 0) * 1000);
}

/// An AI passage suggestion.
class AiPassage {
  const AiPassage(this.ref, this.why);

  final String ref;
  final String why;
}

/// A slide drafted by the AI from sermon notes.
class AiSlide {
  const AiSlide(this.heading, this.lines, this.ref);

  final String heading;
  final List<String> lines;
  final String ref;
}

/// SoleXpro's link to SOLEDAYO Connect through the church server: the inbox of songs and announcements,
/// the team chat, the song titles the choir picks from, what is live (for phones following along),
/// and the AI help. Works only when this laptop is signed in to the church server.
class ConnectHub extends GetxService {
  static ConnectHub get to => Get.find();

  final RxList<ConnectItem> inbox = <ConnectItem>[].obs;
  final RxInt waiting = 0.obs;
  final RxList<TeamMessage> messages = <TeamMessage>[].obs;

  /// Messages that arrived since the chat was last opened.
  final RxInt unread = 0.obs;
  final RxString error = ''.obs;
  final RxBool aiEnabled = false.obs;

  /// New waiting requests and urgent messages, for the operator's notice bar.
  void Function(String text, bool urgent)? onNotice;

  Timer? _poll;
  int _lastMessage = 0;
  final Set<int> _seen = {};
  bool _first = true;
  String _lastLive = '';
  Timer? _liveTimer;
  String _lastSongs = '';

  Account? get _acc => Get.isRegistered<Account>() ? Account.to : null;

  /// Signed in to a church server.
  bool get active => (_acc?.signedIn.value ?? false) && (_acc?.server.value.isNotEmpty ?? false);

  CloudApi get _api => _acc!.api;

  bool can(String p) => _acc?.can(p) ?? false;

  Future<ConnectHub> start() async {
    _poll = Timer.periodic(const Duration(seconds: 8), (_) => refresh());
    final acc = _acc;
    if (acc != null) {
      ever(acc.signedIn, (_) {
        _first = true;
        _seen.clear();
        _lastMessage = 0;
        messages.clear();
        inbox.clear();
        refresh();
        checkAi();
      });
    }
    unawaited(refresh());
    unawaited(checkAi());
    return this;
  }

  Future<void> refresh() async {
    if (!active) return;
    try {
      if (can('inbox.review')) {
        final r = await _api.get('/connect/inbox');
        final list = [for (final e in (r['requests'] as List? ?? const [])) ConnectItem(Map<String, dynamic>.from(e as Map))];
        for (final it in list) {
          if (it.waiting && !_seen.contains(it.id) && !_first) {
            onNotice?.call('${it.from} sent ${it.isSong ? 'a song' : 'an announcement'}: ${it.title}', false);
          }
          _seen.add(it.id);
        }
        inbox.assignAll(list);
        waiting.value = (r['waiting'] as num?)?.toInt() ?? 0;
      }
      if (can('chat.use') || can('inbox.review') || can('live.control')) {
        final r = await _api.get('/connect/messages${_lastMessage > 0 ? '?after=$_lastMessage' : ''}');
        final list = [for (final e in (r['messages'] as List? ?? const [])) TeamMessage(Map<String, dynamic>.from(e as Map))];
        if (list.isNotEmpty) {
          if (!_first) {
            for (final m in list) {
              if (m.name != _acc?.name.value) {
                unread.value++;
                onNotice?.call('${m.name}${m.label.isEmpty ? '' : ' (${m.label})'}: ${m.text}', m.urgent);
              }
            }
          }
          messages.addAll(list);
          if (messages.length > 200) messages.removeRange(0, messages.length - 200);
          _lastMessage = list.last.id;
        }
      }
      _first = false;
      error.value = '';
    } on CloudError catch (e) {
      error.value = e.message;
    } catch (e) {
      error.value = '$e';
    }
  }

  Future<void> review(ConnectItem it, String status, {String reply = ''}) async {
    await _api.post('/connect/requests/${it.id}/review', {'status': status, if (reply.isNotEmpty) 'reply': reply});
    await refresh();
  }

  Future<void> say(String text, {bool urgent = false}) async {
    if (text.trim().isEmpty) return;
    await _api.post('/connect/messages', {'text': text.trim(), 'urgent': urgent});
    await refresh();
  }

  /// The picture sent with an announcement.
  Future<List<int>?> picture(ConnectItem it) async {
    final acc = _acc;
    if (acc == null) return null;
    final base = CloudApi.apiBase(acc.server.value);
    final token = acc.api.token;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await http.getUrl(Uri.parse('$base/connect/requests/${it.id}/picture'));
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
      }
      return bytes;
    } catch (_) {
      return null;
    } finally {
      http.close();
    }
  }

  /// Shares the library's song titles so the choir can pick from them (only when the list changed).
  Future<void> shareSongs(List<(String, String, String)> songs) async {
    if (!active || !(can('songs.edit') || can('inbox.review'))) return;
    final list = [for (final (t, c, p) in songs) {'title': t, 'credit': c, 'parts': p}];
    final key = jsonEncode(list);
    if (key == _lastSongs) return;
    try {
      await _api.post('/connect/songs', {'songs': list});
      _lastSongs = key;
    } catch (_) {}
  }

  /// What is on the screens, for phones following along (sent a moment after it changes).
  void sendLive({required String text, required String group, required String title, required String kind, required String service, required bool clear}) {
    if (!active || !can('live.control')) return;
    final body = {'text': text, 'group': group, 'title': title, 'kind': kind, 'service': service, 'clear': clear};
    final key = jsonEncode(body);
    if (key == _lastLive) return;
    _liveTimer?.cancel();
    _liveTimer = Timer(const Duration(milliseconds: 1200), () async {
      try {
        await _api.post('/connect/live', body);
        _lastLive = key;
      } catch (_) {}
    });
  }

  // =================================================================== AI help

  Future<void> checkAi() async {
    if (!active) {
      aiEnabled.value = false;
      return;
    }
    try {
      final r = await _api.get('/ai/status');
      aiEnabled.value = r['enabled'] == true;
    } catch (_) {
      aiEnabled.value = false;
    }
  }

  /// Passages for what the preacher said ([preacher]) or what the operator typed.
  Future<List<AiPassage>> passages(String text, {bool preacher = false}) async {
    final r = await _api.post('/ai/passages', {'text': text, 'mode': preacher ? 'preacher' : 'operator'});
    return [
      for (final p in (r['passages'] as List? ?? const []))
        if (p is Map) AiPassage('${p['ref'] ?? ''}', '${p['why'] ?? ''}'),
    ];
  }

  /// Slides drafted from sermon notes: (sermon title, slides).
  Future<(String, List<AiSlide>)> slides(String notes, {String title = ''}) async {
    final r = await _api.post('/ai/slides', {'notes': notes, if (title.isNotEmpty) 'title': title});
    return (
    '${r['title'] ?? title}',
    [
      for (final s in (r['slides'] as List? ?? const []))
        if (s is Map) AiSlide('${s['heading'] ?? ''}', [for (final l in (s['lines'] as List? ?? const [])) '$l'], '${s['ref'] ?? ''}'),
    ],
    );
  }

  /// A sermon's summary: (title, summary, points, scriptures).
  Future<(String, String, List<String>, List<String>)> summary(String text) async {
    final r = await _api.post('/ai/summary', {'text': text});
    List<String> list(Object? v) => [for (final x in (v as List? ?? const [])) '$x'];
    return ('${r['title'] ?? ''}', '${r['summary'] ?? ''}', list(r['points']), list(r['scriptures']));
  }

  /// Lines translated into [language] (one line for one line). [kind]: song, scripture or announcement.
  Future<List<String>> translate(List<String> lines, String language, {String kind = 'announcement'}) async {
    final r = await _api.post('/ai/translate', {'lines': lines, 'language': language, 'kind': kind});
    return [for (final x in (r['lines'] as List? ?? const [])) '$x'];
  }

  /// Clears the unread count. Safe to call at any time: if Flutter is in the
  /// middle of building widgets, the change waits until the frame is finished.
  void markRead() {
    if (unread.value == 0) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => unread.value = 0);
    } else {
      unread.value = 0;
    }
  }

  @override
  void onClose() {
    _poll?.cancel();
    _liveTimer?.cancel();
    super.onClose();
  }
}