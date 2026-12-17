import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../services/cloud_api.dart';
import '../services/team.dart';

/// One set of permissions someone holds: in every programme (programId null) or in one.
class Grant {
  const Grant(this.programId, this.permissions);

  final int? programId;
  final Set<String> permissions;

  bool allows(String p) => permissions.contains('*') || permissions.contains(p);
}

/// A role someone holds, for showing ("Lyrics Operator · Youth Service").
class HeldRole {
  const HeldRole(this.name, this.color, this.programId, this.programName);

  final String name;
  final String color;
  final int? programId;
  final String? programName;
}

/// A programme (a service or event) roles can be limited to.
class Programme {
  const Programme(this.id, this.name, this.active);

  final int id;
  final String name;
  final bool active;
}

/// The church account on this laptop: the server, who is signed in, and what their roles allow.
///
/// With no church server set up, SoleXpro works as before and everything is allowed.
/// With a server, the person must sign in, and each action checks their roles. The last sign-in is
/// kept on the laptop, so SoleXpro keeps working (with the same permissions) when the internet drops.
class Account extends GetxService {
  static Account get to => Get.find();

  final _box = GetStorage();
  static const _kServer = 'cloud_server';
  static const _kToken = 'cloud_token';
  static const _kMe = 'cloud_me';
  static const _kProgram = 'cloud_program';

  final RxString server = ''.obs;
  final RxBool signedIn = false.obs;
  final RxBool offline = false.obs; // signed in, but the server cannot be reached right now
  final RxString name = ''.obs;
  final RxString email = ''.obs;
  final RxBool isSuper = false.obs;
  final RxList<Grant> grants = <Grant>[].obs;
  final RxList<HeldRole> roles = <HeldRole>[].obs;
  final RxList<Programme> programmes = <Programme>[].obs;

  /// The programme being run now (roles limited to a programme count only during it).
  final RxnInt programme = RxnInt();

  /// Bumped whenever permissions change, so screens can redraw.
  final RxInt version = 0.obs;

  CloudApi get api => CloudApi(server.value, token: _box.read<String>(_kToken));

  /// No server = the laptop works on its own, with everything allowed.
  bool get enforced => server.value.isNotEmpty;

  Future<Account> start() async {
    server.value = _box.read<String>(_kServer) ?? '';
    programme.value = _box.read<int>(_kProgram);
    final cached = _box.read<String>(_kMe);
    if (cached != null && _box.read<String>(_kToken) != null) {
      try {
        _apply(Map<String, dynamic>.from(jsonDecode(cached) as Map));
        signedIn.value = true;
      } catch (_) {}
    }
    if (signedIn.value) refresh(); // in the background: newer roles, or signed out on the server
    return this;
  }

  /// May the signed-in person do [perm] (in the current programme)? Always yes without a server.
  bool can(String perm) {
    if (!enforced) return !Get.isRegistered<Team>() || Team.to.can(perm); // team logins on this laptop, if turned on
    if (!signedIn.value) return false;
    // Permissions newer than some church servers: allowed with the older permission they grew from.
    final older = _olderPermission[perm];
    if (older != null && _granted(older)) return true;
    return _granted(perm);
  }

  static const _olderPermission = {
    'rooms.control': 'outputs.manage',
    'announcements.manage': 'live.control',
    'giving.show': 'live.control',
    'sermons.manage': 'live.control',
    'backup.manage': 'settings.manage',
    'team.manage': 'users.manage',
    'activity.view': 'audit.view',
    'cues.run': 'live.control',
    'cues.edit': 'live.control',
    'slides.design': 'media.manage',
    'voice.control': 'live.control',
    'screens.setup': 'outputs.manage',
  };

  bool _granted(String perm) {
    final p = programme.value;
    for (final g in grants) {
      if ((g.programId == null || g.programId == p) && g.allows(perm)) return true;
    }
    return false;
  }

  /// "Lyrics Operator" etc. for the top bar.
  String get roleSummary {
    if (isSuper.value) return 'Super admin';
    final p = programme.value;
    final now = roles.where((r) => r.programId == null || r.programId == p).map((r) => r.name).toSet();
    return now.isEmpty ? 'No role' : now.join(', ');
  }

  // ------------------------------------------------------------------ signing in and out

  /// Checks an address: returns (reachable, installed, church name).
  Future<(bool, bool, String)> check(String serverUrl) async {
    final h = await CloudApi(serverUrl).get('/health');
    return (h['ok'] == true, h['installed'] == true, h['church']?.toString() ?? '');
  }

  Future<void> signIn(String serverUrl, String emailAddress, String password) async {
    final r = await CloudApi(serverUrl).post('/auth/login', {'email': emailAddress, 'password': password, 'device': _deviceName()});
    _saveSession(serverUrl, r);
  }

  /// First use of a new server: creates the super admin and signs in.
  Future<void> setUp(String serverUrl, String fullName, String emailAddress, String password) async {
    final r = await CloudApi(serverUrl).post('/setup', {'name': fullName, 'email': emailAddress, 'password': password});
    _saveSession(serverUrl, r);
  }

  void _saveSession(String serverUrl, Map<String, dynamic> r) {
    server.value = serverUrl.trim();
    _box.write(_kServer, server.value);
    _box.write(_kToken, r['token']);
    final me = Map<String, dynamic>.from(r['me'] as Map);
    _box.write(_kMe, jsonEncode(me));
    _apply(me);
    signedIn.value = true;
    offline.value = false;
    loadProgrammes();
  }

  Future<void> signOut() async {
    try {
      await api.post('/auth/logout');
    } catch (_) {}
    _box.remove(_kToken);
    _box.remove(_kMe);
    signedIn.value = false;
    grants.clear();
    roles.clear();
    name.value = '';
    isSuper.value = false;
    version.value++;
  }

  /// Stop using a church server: the laptop works on its own again (everything allowed).
  Future<void> disconnectServer() async {
    await signOut();
    server.value = '';
    _box.remove(_kServer);
    version.value++;
  }

  /// Fetches the latest roles; if the server signed this laptop out, signs out here too.
  Future<void> refresh() async {
    if (!signedIn.value) return;
    try {
      final me = await api.get('/me');
      _box.write(_kMe, jsonEncode(me));
      _apply(me);
      offline.value = false;
      await loadProgrammes();
    } on CloudError catch (e) {
      if (e.signedOut) {
        await signOut();
      } else if (e.offline) {
        offline.value = true; // keep working with the saved permissions
      }
    }
  }

  Future<void> loadProgrammes() async {
    try {
      final r = await api.get('/programs');
      programmes.assignAll([
        for (final p in (r['programs'] as List? ?? const []))
          Programme((p['id'] as num).toInt(), p['name'] as String? ?? '', p['active'] != false),
      ]);
    } catch (_) {}
  }

  void setProgramme(int? id) {
    programme.value = id;
    if (id == null) {
      _box.remove(_kProgram);
    } else {
      _box.write(_kProgram, id);
    }
    version.value++;
  }

  Future<void> changePassword(String current, String next) => api.post('/me/password', {'current': current, 'password': next});

  void _apply(Map<String, dynamic> me) {
    final u = Map<String, dynamic>.from(me['user'] as Map);
    name.value = u['name'] as String? ?? '';
    email.value = u['email'] as String? ?? '';
    isSuper.value = u['is_super'] == true;
    grants.assignAll([
      for (final g in (me['grants'] as List? ?? const []))
        Grant((g['program_id'] as num?)?.toInt(), {for (final p in (g['permissions'] as List? ?? const [])) p.toString()}),
    ]);
    roles.assignAll([
      for (final r in (me['roles'] as List? ?? const []))
        HeldRole(r['name'] as String? ?? '', r['color'] as String? ?? '#4FC3F7', (r['program_id'] as num?)?.toInt(), r['program_name'] as String?),
    ]);
    version.value++;
  }

  static String _deviceName() {
    try {
      return 'SoleXpro on ${Platform.localHostname}';
    } catch (_) {
      return 'SoleXpro';
    }
  }
}
