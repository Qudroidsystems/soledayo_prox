import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/account.dart';
import '../controllers/presenter.dart';
import '../core/config.dart';
import '../widgets/word_study.dart';
import 'cloud_api.dart';
import 'hub_server.dart';
import 'presenter_beacon.dart';

/// This laptop working with the others: phones, second operators and the church server.
///
///  - Says it is here on the Wi-Fi (PresenterBeacon) and lists the other SoleXpro laptops it hears.
///  - When signed in to the church server, checks in every few seconds (POST /presenters/sync) with its
///    Wi-Fi addresses, phone PIN, licensed features and what is live, so SOLEDAYO Connect on a phone
///    finds it and joins without typing anything.
///  - Runs the commands phones send through the server when they are not on the church Wi-Fi
///    (Settings: "Phones can control this laptop from anywhere").
class PresenterCloud extends GetxService {
  static PresenterCloud get to => Get.find();

  /// The features the licence unlocks, sent to phones so they only offer what the church has.
  /// ['*'] = everything. The licensing code sets this when it knows the plan.
  static List<String> Function() features = () => const ['*'];

  final _box = GetStorage();
  static const _kDevice = 'presenter_device';
  static const _kName = 'presenter_name';
  static const _kRelay = 'presenter_relay';

  /// This laptop's random id (not the hardware id): the server keeps one entry per laptop.
  late final String device;

  /// The name phones see ("Main laptop", "Overflow room"); the computer's name until changed.
  final RxString name = ''.obs;

  /// Phones signed in to the church account may control this laptop through the server, off the Wi-Fi.
  final RxBool relay = true.obs;

  /// Checked in with the server just now.
  final RxBool online = false.obs;

  /// Why it is not checking in ('' when fine).
  final RxString problem = ''.obs;

  /// Other SoleXpro laptops on the Wi-Fi.
  final RxList<FoundPresenter> nearby = <FoundPresenter>[].obs;

  late final PresenterBeacon beacon;
  Timer? _timer;
  bool _busy = false;
  int _failures = 0;

  static String computerName() {
    final h = Platform.localHostname.replaceAll(RegExp(r'\.local$'), '').replaceAll('-', ' ').trim();
    return h.isEmpty ? AppConfig.appName : h;
  }

  Future<PresenterCloud> start() async {
    var id = _box.read<String>(_kDevice) ?? '';
    if (id.isEmpty) {
      final r = Random.secure();
      id = 'sx-${List.generate(12, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
      await _box.write(_kDevice, id);
    }
    device = id;
    name.value = _box.read<String>(_kName) ?? computerName();
    relay.value = _box.read<bool>(_kRelay) ?? true;

    beacon = PresenterBeacon(id: device, name: () => name.value, port: () => AppConfig.port, version: AppConfig.version)
      ..onChange = () => nearby.assignAll(beacon.found.values.toList()..sort((a, b) => a.name.compareTo(b.name)));
    unawaited(beacon.start());

    if (Get.isRegistered<Account>()) {
      ever(Account.to.signedIn, (_) {
        _failures = 0;
        problem.value = '';
        _schedule(Duration.zero);
      });
    }
    _schedule(const Duration(seconds: 2));
    return this;
  }

  void setName(String v) {
    name.value = v.trim().isEmpty ? computerName() : v.trim();
    _box.write(_kName, name.value);
    _schedule(Duration.zero);
  }

  void setRelay(bool v) {
    relay.value = v;
    _box.write(_kRelay, v);
    _schedule(Duration.zero);
  }

  Account? get _acc => Get.isRegistered<Account>() ? Account.to : null;

  bool get _signedIn => (_acc?.signedIn.value ?? false) && (_acc?.server.value.isNotEmpty ?? false);

  /// May this person check the laptop in (the same roles the server asks for)?
  bool get _allowed => (_acc?.can('live.control') ?? false) || (_acc?.can('outputs.manage') ?? false);

  void _schedule(Duration d) {
    _timer?.cancel();
    _timer = Timer(d, _sync);
  }

  Future<void> _sync() async {
    if (_busy) return;
    if (!_signedIn || !_allowed || !Get.isRegistered<Presenter>()) {
      online.value = false;
      return; // checked again when someone signs in
    }
    final p = Presenter.to;
    // A laptop joined to another as second operator is not the one phones should control.
    if (p.joinedToMain) {
      online.value = false;
      _schedule(const Duration(seconds: 10));
      return;
    }
    _busy = true;
    try {
      final l = p.liveState;
      final r = await _acc!.api.post('/presenters/sync', {
        'device': device,
        'name': name.value,
        'version': AppConfig.version,
        'proto': hubProto,
        'addresses': p.addresses.toList(),
        'port': AppConfig.port,
        'pin': p.pin.value,
        'features': features(),
        'relay': relay.value,
        'live': {
          'text': WordStudy.plain(l.text),
          'title': l.itemTitle,
          'group': l.group,
          'kind': p.liveItem.value?.kind.name ?? '',
          'slide': p.liveSlide.value,
          'item': p.liveItemIndex.value,
        },
      });
      online.value = true;
      problem.value = '';
      _failures = 0;
      for (final c in (r['commands'] as List? ?? const [])) {
        if (c is! Map) continue;
        final m = Map<String, dynamic>.from(c);
        final who = '${m['who'] ?? ''}'.trim();
        p.remoteCommand(m, HubClient.relayed('cloud-${m['id']}', name: who.isEmpty ? 'A phone' : '$who (phone)'));
      }
    } on CloudError catch (e) {
      online.value = false;
      _failures++;
      if (e.status == 403 || e.signedOut) {
        problem.value = e.message;
        _busy = false;
        return; // tried again when the account changes
      }
      // Servers without this feature yet answer 404: try again rarely.
      problem.value = e.status == 404 ? 'The church server needs updating to find laptops.' : e.message;
    } catch (_) {
      online.value = false;
      _failures++;
    }
    _busy = false;
    final every = relay.value ? 2500 : 15000;
    _schedule(Duration(milliseconds: _failures == 0 ? every : min(60000, every * (1 << min(_failures, 4)))));
  }

  /// Tells the server this laptop is closing (phones stop listing it at once).
  Future<void> leave() async {
    _timer?.cancel();
    beacon.stop();
    if (!_signedIn || !_allowed) return;
    try {
      await _acc!.api.post('/presenters/leave', {'device': device}).timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
}
