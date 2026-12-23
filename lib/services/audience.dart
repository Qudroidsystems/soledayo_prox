import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import '../data/models.dart';
import 'activity_log.dart';
import 'card_painter.dart';
import 'hub_server.dart';

/// Something sent from a phone following along: a question for the speaker, or a prayer request.
class AudienceNote {
  AudienceNote({required this.id, required this.kind, required this.text, this.name = '', required this.at, this.status = 'new'});

  final String id;

  /// 'question' or 'prayer'.
  final String kind;
  final String text;
  final String name;
  final DateTime at;

  /// new · shown (on the screens) · sent (to the pastor's stage screen) · done
  String status;

  bool get isPrayer => kind == 'prayer';
  String get who => name.trim().isEmpty ? 'Someone' : name.trim();

  Map<String, dynamic> toJson() => {'id': id, 'kind': kind, 'text': text, 'name': name, 'at': at.millisecondsSinceEpoch, 'status': status};

  factory AudienceNote.fromJson(Map<String, dynamic> j) => AudienceNote(
        id: '${j['id']}',
        kind: '${j['kind']}' == 'prayer' ? 'prayer' : 'question',
        text: '${j['text'] ?? ''}',
        name: '${j['name'] ?? ''}',
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
        status: '${j['status'] ?? 'new'}',
      );
}

/// A live poll: a question and two to six answers, voted on from phones (one vote per phone).
class LivePoll {
  LivePoll({required this.id, required this.question, required this.options, this.open = true});

  final String id;
  final String question;
  final List<String> options;
  bool open;

  /// Phone → the answer it chose (a phone can change its vote while the poll is open).
  final Map<String, int> votes = {};

  List<int> get counts {
    final c = List<int>.filled(options.length, 0);
    for (final v in votes.values) {
      if (v >= 0 && v < c.length) c[v]++;
    }
    return c;
  }

  int get total => votes.length;
}

/// The congregation taking part from their phones (the follow-along page, /follow):
///  - Questions for the speaker or a Q&A, which the media team reads first, then shows on the screens or
///    sends to the pastor's stage screen.
///  - Prayer requests, which are never shown on the screens: they go to the prayer team (copied or saved).
///  - Live polls: the results are drawn as a slide, shown when the media team chooses.
/// Everything waits for the media team: nothing a phone sends reaches the screens by itself.
class Audience extends GetxService {
  static Audience get to => Get.isRegistered<Audience>() ? Get.find() : Get.put(Audience(), permanent: true);

  static const _key = 'audience_v1';
  static final GetStorage _box = GetStorage();

  /// Phones may send questions / prayer requests.
  final RxBool questionsOn = false.obs;
  final RxBool prayerOn = false.obs;

  /// What the phone's question box says ("Ask the pastor a question").
  final RxString questionPrompt = 'Ask a question'.obs;

  final RxList<AudienceNote> notes = <AudienceNote>[].obs;
  final Rxn<LivePoll> poll = Rxn<LivePoll>();

  /// Bumped on every vote, for the results to redraw.
  final RxInt votes = 0.obs;

  /// Sends per phone address in the last 10 minutes (no flooding).
  final Map<String, List<DateTime>> _recent = {};

  int get unread => notes.where((n) => n.status == 'new').length;

  Audience watch() {
    try {
      final j = _box.read<Map>(_key);
      if (j != null) {
        questionsOn.value = j['questions'] == true;
        prayerOn.value = j['prayer'] == true;
        questionPrompt.value = '${j['prompt'] ?? 'Ask a question'}';
        // Notes are kept for the day only.
        final today = DateTime.now();
        notes.assignAll([
          for (final n in (j['notes'] as List? ?? const []))
            if (AudienceNote.fromJson(Map<String, dynamic>.from(n as Map)) case final note
                when note.at.year == today.year && note.at.month == today.month && note.at.day == today.day)
              note,
        ]);
      }
    } catch (_) {}
    HubServer.api.add(_api);
    Presenter.snapshotExtras['audience'] = () {
      final p = poll.value;
      return {
        'questions': questionsOn.value,
        'prayer': prayerOn.value,
        'prompt': questionPrompt.value,
        if (p != null) 'poll': {'id': p.id, 'q': p.question, 'options': p.options, 'open': p.open, 'counts': p.counts, 'total': p.total},
      };
    };
    return this;
  }

  void save() => _box.write(_key, {
        'questions': questionsOn.value,
        'prayer': prayerOn.value,
        'prompt': questionPrompt.value,
        'notes': [for (final n in notes.take(300)) n.toJson()],
      });

  void setQuestions(bool on) {
    questionsOn.value = on;
    save();
    Presenter.to.publish();
  }

  void setPrayer(bool on) {
    prayerOn.value = on;
    save();
    Presenter.to.publish();
  }

  void setPrompt(String v) {
    questionPrompt.value = v.trim().isEmpty ? 'Ask a question' : v.trim();
    save();
    Presenter.to.publish();
  }

  // ------------------------------------------------------------------ from phones

  bool _allow(String address) {
    final now = DateTime.now();
    final list = (_recent[address] ??= [])..removeWhere((t) => now.difference(t) > const Duration(minutes: 10));
    if (list.length >= 6) return false;
    list.add(now);
    return true;
  }

  Future<bool> _api(HttpRequest req, bool trusted) async {
    final path = req.uri.path;
    if (path != '/api/follow/note' && path != '/api/follow/vote') return false;
    if (req.method != 'POST') {
      await HubServer.json(req, {'error': 'POST only'}, status: 405);
      return true;
    }
    Map<String, dynamic> body;
    try {
      final raw = await utf8.decoder.bind(req).join();
      if (raw.length > 4000) throw const FormatException('too long');
      body = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      await HubServer.json(req, {'error': 'Could not read that'}, status: 400);
      return true;
    }
    final address = req.connectionInfo?.remoteAddress.address ?? '?';
    if (path == '/api/follow/note') {
      final kind = '${body['kind']}' == 'prayer' ? 'prayer' : 'question';
      if ((kind == 'prayer' && !prayerOn.value) || (kind == 'question' && !questionsOn.value)) {
        await HubServer.json(req, {'error': kind == 'prayer' ? 'Prayer requests are closed just now' : 'Questions are closed just now'}, status: 403);
        return true;
      }
      final text = '${body['text'] ?? ''}'.trim();
      if (text.length < 2) {
        await HubServer.json(req, {'error': 'Write something first'}, status: 400);
        return true;
      }
      if (!_allow(address)) {
        await HubServer.json(req, {'error': 'Thank you! Please wait a few minutes before sending more.'}, status: 429);
        return true;
      }
      final note = AudienceNote(
        id: 'n${DateTime.now().microsecondsSinceEpoch}',
        kind: kind,
        text: text.length > 500 ? text.substring(0, 500) : text,
        name: () {
          final n = '${body['name'] ?? ''}'.trim();
          return n.length > 40 ? n.substring(0, 40) : n;
        }(),
        at: DateTime.now(),
      );
      notes.insert(0, note);
      save();
      Presenter.to.say(note.isPrayer ? 'New prayer request' : 'New question from ${note.who}');
      await HubServer.json(req, {'ok': true});
      return true;
    }
    // A vote.
    final p = poll.value;
    final voter = '${body['voter'] ?? ''}'.trim();
    final option = (body['option'] as num?)?.toInt() ?? -1;
    if (p == null || !p.open || '${body['poll']}' != p.id) {
      await HubServer.json(req, {'error': 'This poll has closed'}, status: 409);
      return true;
    }
    if (voter.length < 6 || voter.length > 64 || option < 0 || option >= p.options.length) {
      await HubServer.json(req, {'error': 'Could not read that vote'}, status: 400);
      return true;
    }
    // One phone, one vote; and not too many new "phones" from one address (a refreshed private tab).
    final fromHere = p.votes.keys.where((k) => k.startsWith('$address|')).length;
    final key = '$address|$voter';
    if (!p.votes.containsKey(key) && fromHere >= 8) {
      await HubServer.json(req, {'error': 'Too many votes from this network address'}, status: 429);
      return true;
    }
    p.votes[key] = option;
    votes.value++;
    Presenter.to.publish();
    await HubServer.json(req, {'ok': true, 'counts': p.counts, 'total': p.total});
    return true;
  }

  // ------------------------------------------------------------------ the media team

  void mark(AudienceNote n, String status) {
    n.status = status;
    notes.refresh();
    save();
  }

  void remove(AudienceNote n) {
    notes.remove(n);
    save();
  }

  void clearDone() {
    notes.removeWhere((n) => n.status == 'done');
    save();
  }

  /// A question on the screens, as a card.
  Future<void> showQuestion(AudienceNote n, {int scheme = 0}) async {
    if (n.isPrayer) return; // prayer requests never go on the screens
    final rel = await CardPainter.save(
      CardSpec(kicker: 'QUESTION', title: n.text, body: n.name.trim().isEmpty ? '' : '— ${n.name.trim()}', scheme: scheme),
      'question',
    );
    await CardPainter.tidy('question', keep: rel);
    Presenter.to.goLive(ScheduleItem.media(name: 'Question', file: rel, type: 'image'), 0);
    mark(n, 'shown');
    ActivityLog.to.add('audience', 'Showed a question on the screens');
  }

  /// A question on the pastor's stage screen only.
  void sendToStage(AudienceNote n) {
    Presenter.to.sendStageMessage('${n.isPrayer ? 'Prayer' : 'Question'}${n.name.trim().isEmpty ? '' : ' from ${n.name.trim()}'}: ${n.text}');
    mark(n, 'sent');
  }

  /// The prayer requests as text, for the prayer team.
  String prayerText() {
    final list = notes.where((n) => n.isPrayer).toList().reversed;
    final d = DateTime.now();
    final b = StringBuffer('Prayer requests · ${Presenter.to.serviceName.value} · ${d.day}/${d.month}/${d.year}\n\n');
    for (final n in list) {
      b.writeln('• ${n.text}${n.name.trim().isEmpty ? '' : ' — ${n.name.trim()}'}');
    }
    return b.toString();
  }

  // ------------------------------------------------------------------ polls

  void startPoll(String question, List<String> options) {
    final opts = options.map((o) => o.trim()).where((o) => o.isNotEmpty).take(6).toList();
    if (question.trim().isEmpty || opts.length < 2) return;
    poll.value = LivePoll(id: 'p${DateTime.now().millisecondsSinceEpoch}', question: question.trim(), options: opts);
    votes.value++;
    Presenter.to.publish();
    ActivityLog.to.add('audience', 'Started a poll: ${question.trim()}');
  }

  void closePoll() {
    final p = poll.value;
    if (p == null) return;
    p.open = false;
    poll.refresh();
    votes.value++;
    Presenter.to.publish();
  }

  void endPoll() {
    poll.value = null;
    votes.value++;
    Presenter.to.publish();
  }

  /// The results on the screens, as a card with a line per answer.
  Future<void> showResults({int scheme = 3}) async {
    final p = poll.value;
    if (p == null) return;
    final counts = p.counts;
    final total = p.total;
    String bar(int c) {
      final share = total == 0 ? 0.0 : c / total;
      final full = (share * 12).round();
      return '${'█' * full}${'░' * (12 - full)}  ${(share * 100).round()}%';
    }

    final rel = await CardPainter.save(
      CardSpec(
        kicker: p.open ? 'LIVE POLL · VOTE ON YOUR PHONE' : 'POLL RESULTS',
        title: p.question,
        rows: [for (var i = 0; i < p.options.length; i++) (p.options[i], bar(counts[i]))],
        footer: '$total vote${total == 1 ? '' : 's'}',
        scheme: scheme,
      ),
      'poll',
    );
    await CardPainter.tidy('poll', keep: rel);
    Presenter.to.goLive(ScheduleItem.media(name: 'Poll', file: rel, type: 'image'), 0);
  }
}
