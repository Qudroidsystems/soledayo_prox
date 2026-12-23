import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/account.dart';
import '../controllers/dock.dart';
import '../controllers/presenter.dart';
import '../data/models.dart';
import 'cue_macros.dart';
import 'hub_server.dart';
import 'library_db.dart';
import 'operator_link.dart';
import 'output_service.dart';
import 'service_templates.dart';
import 'slide_deck.dart';
import 'team.dart';

/// Several laptops working on one service together.
///
/// On the **main laptop** (the one with the screens):
///  - the schedule is shared: joined laptops read it (GET /api/op/schedule) and their changes to it
///    (add, remove, move, rename, a template or saved service) come here as commands;
///  - each operator's preview is known, so the schedule shows who is looking at which item;
///  - the main laptop's cues and templates are offered to joined laptops, and cues run here;
///  - a designed deck copied from a joined laptop brings its design and timing with it.
///
/// On a **joined laptop**: "Use the main laptop's schedule" (on by default) shows and edits the main
/// laptop's schedule instead of its own, which is kept aside and comes back when it leaves.
class CollabSync extends GetxService {
  static CollabSync get to => Get.isRegistered<CollabSync>() ? Get.find() : Get.put(CollabSync(), permanent: true);

  static final GetStorage _box = GetStorage();

  Presenter get _p => Presenter.to;

  CollabSync watch() {
    HubServer.api.add(_api);
    HubServer.onUploaded = _uploaded;
    _showingWorker?.dispose();
    _showingWorker = ever<ScheduleItem?>(_p.showing, (_) => _sendPresence());
    _joinWorker?.dispose();
    _joinWorker = ever<bool>(OperatorLink.to.joined, (j) {
      if (!j) {
        mainLost.value = false;
        if (!_takingOver) _restoreOwn();
        _takingOver = false;
      }
      _rev = -1;
    });
    // The main laptop stops answering: after a few seconds, offer to take over the screens.
    _linkWorker?.dispose();
    _linkWorker = ever<bool>(OperatorLink.to.connected, (c) {
      _lostTimer?.cancel();
      if (c) {
        mainLost.value = false;
        return;
      }
      if (!OperatorLink.to.joined.value) return;
      _lostTimer = Timer(const Duration(seconds: 8), () {
        if (OperatorLink.to.joined.value && !OperatorLink.to.connected.value) mainLost.value = true;
      });
    });
    // Each person signed in on this laptop has their own workspaces.
    void person() => DockController.to.personChanged(_personKey());
    _personWorkers
      ..forEach((w) => w.dispose())
      ..clear()
      ..add(ever(Team.to.current, (_) => person()))
      ..add(ever(Team.to.enabled, (_) => person()));
    if (Get.isRegistered<Account>()) {
      _personWorkers
        ..add(ever(Account.to.name, (_) => person()))
        ..add(ever(Account.to.signedIn, (_) => person()));
    }
    person();
    return this;
  }

  Worker? _linkWorker;
  Timer? _lostTimer;
  final List<Worker> _personWorkers = [];

  static String _personKey() {
    final t = Team.to;
    if (t.enabled.value && t.current.value != null) return 'team-${t.current.value!.id}';
    if (Get.isRegistered<Account>() && Account.to.signedIn.value && Account.to.name.value.isNotEmpty) {
      return 'acct-${Account.to.name.value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')}';
    }
    return '';
  }

  // =================================================================== taking over the screens

  /// A joined laptop lost the main laptop for a while (it may have frozen, run out of power or left the network).
  final RxBool mainLost = false.obs;
  bool _takingOver = false;

  /// This joined laptop becomes the one that drives the screens: it keeps the shared schedule and what
  /// was live, opens its own audience window, and leaves the main laptop. Used when the main laptop
  /// fails, or to hand over on purpose (then move the projector cable or point the TVs here).
  Future<void> takeOver() async {
    final p = _p;
    if (!p.joinedToMain) return;
    if (!p.may('live.control', 'taking over the screens')) return;
    final link = OperatorLink.to;
    if (link.connected.value) link.command('op.takeover');
    final keep = List<ScheduleItem>.of(p.schedule);
    final name = p.serviceName.value;
    _ownItems = null;
    _ownName = null;
    _takingOver = true;
    mainLost.value = false;
    await link.leave();
    p.schedule.assignAll(keep);
    p.serviceName.value = name;
    p.liveItemIndex.value = p.schedule.indexWhere((x) => x.id == p.liveItem.value?.id);
    p.liveBy.value = '';
    p.scheduleChanged();
    if (OutputService.to.secondaries.isNotEmpty) await OutputService.to.open(OutputKind.main);
    p.say(OutputService.to.secondaries.isNotEmpty
        ? 'This laptop now drives the screens. Its audience window is open on the second screen.'
        : 'This laptop now drives the screens. Connect the projector, then open the Audience output.');
  }

  void keepWaiting() => mainLost.value = false;

  Worker? _showingWorker;
  Worker? _joinWorker;

  // =================================================================== main laptop

  /// Operators' previews: client id → (name, item id).
  final Map<String, (String, String)> _previews = {};

  /// Bumped when anything about the schedule changes, so joined laptops fetch it again.
  int get scheduleRev => Object.hashAll([
        _p.serviceName.value,
        for (final i in _p.schedule) '${i.id}|${i.title}|${i.themeId}|${i.slides.length}',
        _p.songs.length,
      ]);

  /// Who is previewing what, for the schedule (main laptop included as "Main").
  List<Map<String, String>> get _people => [
        if (_p.showing.value != null) {'name': 'Main', 'id': _p.showing.value!.id},
        for (final e in _previews.entries) {'name': e.value.$1, 'id': e.value.$2},
      ];

  /// Added to what joined laptops receive with every update.
  Map<String, dynamic> operatorExtra() => {
        'schedRev': scheduleRev,
        'people': _people,
        'cues': [for (final c in CueMacros.to.cues) {'id': c.id, 'name': c.name, 'color': c.color, 'steps': c.steps.length}],
        'templates': [for (final t in ServiceTemplates.to.templates) t.name],
      };

  void clientsChanged(List<HubClient> list) {
    final ids = {for (final c in list) c.id};
    final before = _previews.length;
    _previews.removeWhere((id, _) => !ids.contains(id));
    if (_previews.length != before) _p.publish();
  }

  /// Commands from joined laptops about working together; true when handled here.
  bool onCommand(Map<String, dynamic> m, HubClient from) {
    final cmd = '${m['cmd']}';
    final full = from.lane == 'all';
    switch (cmd) {
      case 'op.presence':
        final id = '${m['id'] ?? ''}';
        if (id.isEmpty) {
          _previews.remove(from.id);
        } else {
          _previews[from.id] = (from.name, id);
        }
        _p.publish();
        return true;
      case 'sched.add':
        if (m['item'] is! Map) return true;
        final item = ScheduleItem.fromJson(Map<String, dynamic>.from(m['item'] as Map)).copyWith(id: ScheduleItem.newId());
        final at = (m['at'] as num?)?.toInt() ?? _p.schedule.length;
        _p.schedule.insert(at.clamp(0, _p.schedule.length), item);
        _reindex();
        _p.say('${from.name} added ${item.title} to the schedule');
        return true;
      case 'sched.remove':
        final i = _p.schedule.indexWhere((x) => x.id == '${m['id']}');
        if (i >= 0) {
          final title = _p.schedule[i].title;
          _p.removeFromSchedule(i);
          _p.say('${from.name} took $title out of the schedule');
        }
        return true;
      case 'sched.move':
        final i = _p.schedule.indexWhere((x) => x.id == '${m['id']}');
        final to = (m['to'] as num?)?.toInt() ?? -1;
        if (i >= 0 && to >= 0) {
          final it = _p.schedule.removeAt(i);
          _p.schedule.insert(to.clamp(0, _p.schedule.length), it);
          _reindex();
        }
        return true;
      case 'sched.rename':
        final name = '${m['name'] ?? ''}'.trim();
        if (name.isNotEmpty) _p.renameService(name);
        return true;
      case 'sched.replace':
        // A whole new service (a template, a saved schedule, "new empty") changes everyone's work: Everything lane only.
        if (!full) {
          _p.notifyOperator(from, 'Only an operator with “Everything” can start a new service');
          return true;
        }
        _p.openSchedule(SavedSchedule(
          id: -1,
          name: '${m['name'] ?? _p.serviceName.value}',
          items: [
            for (final i in (m['items'] as List? ?? const []))
              ScheduleItem.fromJson(Map<String, dynamic>.from(i as Map)).copyWith(id: ScheduleItem.newId()),
          ],
          updatedAt: DateTime.now(),
        ));
        _p.say('${from.name} started “${_p.serviceName.value}”');
        return true;
      case 'template.start':
        if (!full) {
          _p.notifyOperator(from, 'Only an operator with “Everything” can start a new service');
          return true;
        }
        final t = ServiceTemplates.to.templates.firstWhereOrNull((x) => x.name == '${m['name']}');
        if (t != null) ServiceTemplates.to.start(t);
        return true;
      case 'cue.run':
        _runCueFrom(m, from);
        return true;
      case 'op.takeover':
        _p.say('${from.name} took over the screens from their laptop. Close this laptop’s outputs once the projector is moved.');
        return true;
    }
    return false;
  }

  void _reindex() {
    _p.showingIndex.value = _p.schedule.indexWhere((x) => x.id == _p.showing.value?.id);
    _p.liveItemIndex.value = _p.schedule.indexWhere((x) => x.id == _p.liveItem.value?.id);
    _p.scheduleChanged();
  }

  /// A cue from a joined laptop: one of this laptop's (by id) or its own steps.
  /// Only "Everything" operators may move the slides or put items live with a cue.
  void _runCueFrom(Map<String, dynamic> m, HubClient from) {
    final m0 = CueMacros.to;
    Cue? cue;
    if (m['id'] != null) {
      cue = m0.byId('${m['id']}')?.copy();
    } else if (m['steps'] is List) {
      cue = Cue(
        id: 'op-${from.id}',
        name: '${m['name'] ?? 'Cue'}',
        steps: [for (final s in (m['steps'] as List)) CueStep.fromJson(Map<String, dynamic>.from(s as Map))],
      );
    }
    if (cue == null) return;
    // Panels and workspaces belong to the laptop that ran the cue; it did those itself.
    cue.steps.removeWhere((s) => s.kind == 'panel' || s.kind == 'workspace');
    if (from.lane != 'all') {
      final before = cue.steps.length;
      cue.steps.removeWhere((s) => const {'item', 'next', 'prev', 'panic'}.contains(s.kind));
      if (cue.steps.length != before) _p.notifyOperator(from, 'Some steps of “${cue.name}” need the “Everything” part and were skipped');
    }
    m0.run(cue);
    _p.say('${from.name} ran the cue “${cue.name}”');
  }

  /// GET /api/op/schedule (with the PIN): the schedule with every item's slides written out,
  /// so a joined laptop can show songs it does not have in its own library.
  Future<bool> _api(HttpRequest req, bool trusted) async {
    if (req.uri.path != '/api/op/schedule') return false;
    if (!trusted) {
      await HubServer.json(req, {'ok': false, 'error': 'PIN needed'}, status: 403);
      return true;
    }
    await HubServer.json(req, {
      'rev': scheduleRev,
      'name': _p.serviceName.value,
      'items': [for (final i in _p.schedule) OperatorLink.payload(i, _p.slidesOf(i))],
    });
    return true;
  }

  /// A file copied here by a joined laptop: a designed deck's design brings its timing, and the deck
  /// shows in this laptop's Slides library too.
  Timer? _refresh;
  void _uploaded(String rel) {
    if (!rel.startsWith('pres_') || !rel.endsWith('.json')) return;
    DeckStore.forget(rel.substring(0, rel.indexOf('/')));
    _refresh?.cancel();
    _refresh = Timer(const Duration(milliseconds: 800), () => _p.refreshMedia());
  }

  // =================================================================== joined laptop

  /// Use the main laptop's schedule while joined (otherwise this laptop keeps its own).
  final RxBool followMain = (_box.read<bool>('follow_main_schedule') ?? true).obs;

  bool get following => _p.joinedToMain && followMain.value;

  /// From the main laptop: who previews what, its cues and its templates.
  final RxList<Map<String, String>> people = <Map<String, String>>[].obs;
  final RxList<Map<String, dynamic>> mainCues = <Map<String, dynamic>>[].obs;
  final RxList<String> mainTemplates = <String>[].obs;

  int _rev = -1;
  bool _fetching = false;
  List<ScheduleItem>? _ownItems;
  String? _ownName;

  void setFollow(bool v) {
    followMain.value = v;
    _box.write('follow_main_schedule', v);
    if (v) {
      _rev = -1;
      _fetch();
    } else {
      _restoreOwn();
    }
  }

  /// The main laptop's update (its 'op' part).
  void onMainState(Map<String, dynamic> op) {
    people.assignAll([
      for (final x in (op['people'] as List? ?? const []))
        if (x is Map) {'name': '${x['name'] ?? ''}', 'id': '${x['id'] ?? ''}'},
    ]);
    mainCues.assignAll([for (final x in (op['cues'] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)]);
    mainTemplates.assignAll([for (final x in (op['templates'] as List? ?? const [])) '$x']);
    final rev = (op['schedRev'] as num?)?.toInt() ?? -1;
    if (following && rev != _rev) _fetch();
  }

  Future<void> _fetch() async {
    if (_fetching || !following) return;
    _fetching = true;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final link = OperatorLink.to;
      final req = await http.getUrl(Uri.parse('http://${OperatorLink.withPort(link.host.value)}/api/op/schedule'));
      req.headers.set('x-prox-pin', link.pin);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) return;
      final j = Map<String, dynamic>.from(jsonDecode(body) as Map);
      if (!following) return;
      // This laptop's own schedule waits aside until it stops using the main one.
      _ownItems ??= List<ScheduleItem>.of(_p.schedule);
      _ownName ??= _p.serviceName.value;
      _rev = (j['rev'] as num?)?.toInt() ?? -1;
      _p.serviceName.value = '${j['name'] ?? ''}';
      _p.schedule.assignAll([for (final i in (j['items'] as List? ?? const [])) ScheduleItem.fromJson(Map<String, dynamic>.from(i as Map))]);
      _p.showingIndex.value = _p.schedule.indexWhere((x) => x.id == _p.showing.value?.id);
      _p.liveItemIndex.value = _p.schedule.indexWhere((x) => x.id == _p.liveItem.value?.id);
      _p.publish();
    } catch (_) {
      // Tried again with the next update.
    } finally {
      http.close();
      _fetching = false;
    }
  }

  void _restoreOwn() {
    final items = _ownItems;
    if (items == null) return;
    _p.schedule.assignAll(items);
    _p.serviceName.value = _ownName ?? _p.serviceName.value;
    _ownItems = null;
    _ownName = null;
    _p.showingIndex.value = _p.schedule.indexWhere((x) => x.id == _p.showing.value?.id);
    _p.liveItemIndex.value = -1;
    _p.publish();
  }

  void _sendPresence() {
    if (!_p.joinedToMain || !OperatorLink.to.connected.value) return;
    final s = _p.showing.value;
    OperatorLink.to.command('op.presence', {'id': s?.id ?? ''});
  }

  // ---- changes to the shared schedule, sent to the main laptop

  Future<void> addItem(ScheduleItem item) async {
    final slides = _p.slidesOf(item);
    await OperatorLink.to.sendMedia(OperatorLink.mediaOf(slides, null));
    OperatorLink.to.command('sched.add', {'item': OperatorLink.payload(item, slides)});
  }

  void removeItem(int i) {
    if (i < 0 || i >= _p.schedule.length) return;
    OperatorLink.to.command('sched.remove', {'id': _p.schedule[i].id});
  }

  /// [newIndex] as the list widget gives it (counting the moved item).
  void moveItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _p.schedule.length) return;
    final to = newIndex > oldIndex ? newIndex - 1 : newIndex;
    OperatorLink.to.command('sched.move', {'id': _p.schedule[oldIndex].id, 'to': to});
  }

  void rename(String name) => OperatorLink.to.command('sched.rename', {'name': name});

  Future<void> replace(String name, List<ScheduleItem> items) async {
    final payloads = <Map<String, dynamic>>[];
    for (final i in items) {
      final slides = _p.slidesOf(i);
      await OperatorLink.to.sendMedia(OperatorLink.mediaOf(slides, null));
      payloads.add(OperatorLink.payload(i, slides));
    }
    OperatorLink.to.command('sched.replace', {'name': name, 'items': payloads});
  }

  // ---- presence, for the schedule rows

  /// Names of the other people previewing item [id].
  List<String> previewing(String id) {
    if (_p.joinedToMain) {
      final me = OperatorLink.to.name.value;
      return [for (final x in people) if (x['id'] == id && x['name'] != me) x['name']!];
    }
    return [for (final e in _previews.values) if (e.$2 == id) e.$1];
  }

  @override
  void onClose() {
    _showingWorker?.dispose();
    _joinWorker?.dispose();
    _linkWorker?.dispose();
    _lostTimer?.cancel();
    for (final w in _personWorkers) {
      w.dispose();
    }
    HubServer.api.remove(_api);
    super.onClose();
  }
}
