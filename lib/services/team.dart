import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'package:crypto/crypto.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import 'activity_log.dart';

/// What a permission lets someone do, grouped as in the role editor.
class TeamPermission {
  const TeamPermission(this.key, this.label, this.group);

  final String key;
  final String label;
  final String group;
}

/// A role on this laptop's own team (Media, Music, Pastor…): a colour and what it may do.
class TeamRole {
  TeamRole({required this.id, required this.name, required this.color, required this.permissions});

  final String id;
  String name;
  int color;
  Set<String> permissions;

  bool allows(String p) => permissions.contains('*') || permissions.contains(p);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color, 'perms': permissions.toList()};

  factory TeamRole.fromJson(Map j) => TeamRole(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        color: (j['color'] as num?)?.toInt() ?? 0xFF6C7BFF,
        permissions: {for (final p in (j['perms'] as List? ?? const [])) '$p'},
      );
}

/// Someone on the team, with their own PIN.
class TeamMember {
  TeamMember({required this.id, required this.name, required this.roleId, required this.pinHash, this.active = true});

  final String id;
  String name;
  String roleId;
  String pinHash;
  bool active;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'role': roleId, 'pin': pinHash, 'active': active};

  factory TeamMember.fromJson(Map j) => TeamMember(
        id: '${j['id']}',
        name: '${j['name'] ?? ''}',
        roleId: '${j['role'] ?? ''}',
        pinHash: '${j['pin'] ?? ''}',
        active: j['active'] != false,
      );
}

/// Team logins on this laptop, for churches without a church server: each person (media, music,
/// pastors…) signs in with their own PIN, their role decides what they may do, and the activity log
/// records who did what. With a church server set up, the server's accounts and roles are used instead.
///
/// Off until an admin turns it on (then everything is allowed, as before).
class Team extends GetxService {
  static Team get to => Get.isRegistered<Team>() ? Get.find() : Get.put(Team(), permanent: true);

  static final _box = GetStorage();

  static const permissions = <TeamPermission>[
    TeamPermission('live.control', 'Put slides on the screens (go live, next, clear, black, logo)', 'Presenting'),
    TeamPermission('schedule.edit', 'Build and change the service schedule', 'Presenting'),
    TeamPermission('bible.show', 'Find and show Bible passages', 'Presenting'),
    TeamPermission('songs.edit', 'Add, edit and delete songs', 'Presenting'),
    TeamPermission('media.manage', 'Add and delete pictures, videos and presentations', 'Presenting'),
    TeamPermission('themes.edit', 'Create and change slide themes', 'Presenting'),
    TeamPermission('stage.message', 'Send messages to the stage display', 'Presenting'),
    TeamPermission('cues.run', 'Run cues', 'Presenting'),
    TeamPermission('cues.edit', 'Make and change cues', 'Presenting'),
    TeamPermission('slides.design', 'Design slides in the slide editor', 'Presenting'),
    TeamPermission('voice.control', 'Turn on voice commands', 'Presenting'),
    TeamPermission('outputs.manage', 'Open, close and set up output screens and NDI', 'Screens'),
    TeamPermission('led.control', 'Control the LED wall', 'Screens'),
    TeamPermission('screens.setup', 'Logo in the corner, social line and test patterns', 'Screens'),
    TeamPermission('rooms.control', 'Run overflow rooms and campuses', 'Screens'),
    TeamPermission('timer.control', 'Control the SOLEDAYO X timer', 'Screens'),
    TeamPermission('bible.versions', 'Add and remove Bible versions and packs', 'Church'),
    TeamPermission('announcements.manage', 'Make and run the announcements loop', 'Church'),
    TeamPermission('giving.show', 'Set up and show the giving slide', 'Church'),
    TeamPermission('sermons.manage', 'Edit and delete sermons in the archive', 'Church'),
    TeamPermission('backup.manage', 'Back up and restore the library', 'Admin'),
    TeamPermission('team.manage', 'Add team members and change roles', 'Admin'),
    TeamPermission('activity.view', 'See the activity log', 'Admin'),
  ];

  static List<TeamRole> get starterRoles => [
        TeamRole(id: 'admin', name: 'Admin', color: 0xFFFF8A3D, permissions: {'*'}),
        TeamRole(id: 'media', name: 'Media team', color: 0xFF6C7BFF, permissions: {
          'live.control', 'schedule.edit', 'bible.show', 'songs.edit', 'media.manage', 'themes.edit', 'stage.message',
          'outputs.manage', 'led.control', 'rooms.control', 'timer.control', 'announcements.manage', 'giving.show',
          'cues.run', 'cues.edit', 'slides.design', 'voice.control', 'screens.setup',
        }),
        TeamRole(id: 'music', name: 'Music team', color: 0xFF34C38F, permissions: {'live.control', 'songs.edit', 'stage.message', 'cues.run'}),
        TeamRole(id: 'pastor', name: 'Pastor', color: 0xFFB98CFF, permissions: {
          'live.control', 'bible.show', 'stage.message', 'sermons.manage', 'announcements.manage', 'activity.view',
        }),
        TeamRole(id: 'viewer', name: 'Helper (view only)', color: 0xFF4FC3F7, permissions: {}),
      ];

  final RxBool enabled = false.obs;
  final RxList<TeamRole> roles = <TeamRole>[].obs;
  final RxList<TeamMember> members = <TeamMember>[].obs;

  /// Who is signed in now (null = locked).
  final Rxn<TeamMember> current = Rxn<TeamMember>();

  /// Locks by itself after this many idle minutes (0 = never).
  final RxInt autoLockMinutes = 0.obs;

  /// Bumped when anything changes, for screens to redraw.
  final RxInt version = 0.obs;

  bool _started = false;
  DateTime _lastUse = DateTime.now();
  Timer? _idle;

  Team start() {
    if (_started) return this;
    _started = true;
    try {
      final raw = _box.read<String>('team_v1');
      if (raw != null) {
        final j = jsonDecode(raw) as Map;
        enabled.value = j['enabled'] == true;
        roles.assignAll([for (final r in (j['roles'] as List? ?? const [])) TeamRole.fromJson(r as Map)]);
        members.assignAll([for (final m in (j['members'] as List? ?? const [])) TeamMember.fromJson(m as Map)]);
        autoLockMinutes.value = (j['autolock'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {}
    if (roles.isEmpty) roles.assignAll(starterRoles);
    // The last person stays signed in across restarts only if there is no auto-lock.
    final last = _box.read<String>('team_current');
    if (enabled.value && last != null && autoLockMinutes.value == 0) current.value = memberById(last);
    // Auto-lock: any click, scroll or key counts as someone using the laptop.
    try {
      GestureBinding.instance.pointerRouter.addGlobalRoute((_) => _lastUse = DateTime.now());
      HardwareKeyboard.instance.addHandler((_) {
        _lastUse = DateTime.now();
        return false;
      });
    } catch (_) {}
    _idle = Timer.periodic(const Duration(seconds: 20), (_) {
      final m = autoLockMinutes.value;
      if (m > 0 && enabled.value && current.value != null && DateTime.now().difference(_lastUse).inMinutes >= m) lock();
    });
    ActivityLog.currentName = () => enabled.value ? (current.value?.name ?? '') : '';
    ActivityLog.currentRole = () => enabled.value ? (roleOf(current.value)?.name ?? '') : '';
    return this;
  }

  void _save() {
    _box.write('team_v1', jsonEncode({
      'enabled': enabled.value,
      'roles': [for (final r in roles) r.toJson()],
      'members': [for (final m in members) m.toJson()],
      'autolock': autoLockMinutes.value,
    }));
    version.value++;
  }

  static String hashPin(String pin) => sha256.convert(utf8.encode('solexpro-team:${pin.trim()}')).toString();

  TeamMember? memberById(String? id) => members.firstWhereOrNull((m) => m.id == id);
  TeamRole? roleById(String? id) => roles.firstWhereOrNull((r) => r.id == id);
  TeamRole? roleOf(TeamMember? m) => m == null ? null : roleById(m.roleId);

  /// Team logins are on and someone must be signed in.
  bool get active => enabled.value;
  bool get locked => enabled.value && current.value == null;

  /// May the person signed in now do [perm]? Always yes when team logins are off.
  bool can(String perm) {
    if (!enabled.value) return true;
    final r = roleOf(current.value);
    if (r == null) return false;
    if (r.allows(perm)) return true;
    // Roles made before a permission existed: allowed with the permission it grew from.
    final older = newerPermissions[perm];
    return older != null && r.allows(older);
  }

  /// Permissions added later, and the older permission that allows them in roles made before.
  static const newerPermissions = {
    'cues.run': 'live.control',
    'cues.edit': 'live.control',
    'slides.design': 'media.manage',
    'voice.control': 'live.control',
    'screens.setup': 'outputs.manage',
  };

  bool get isAdmin => !enabled.value || (roleOf(current.value)?.allows('team.manage') ?? false);

  /// Signs in by PIN. Returns the member, or null for a wrong PIN.
  TeamMember? signIn(String pin) {
    final h = hashPin(pin);
    final m = members.firstWhereOrNull((x) => x.active && x.pinHash == h);
    if (m == null) {
      ActivityLog.to.add('team', 'Wrong PIN typed');
      return null;
    }
    current.value = m;
    _lastUse = DateTime.now();
    _box.write('team_current', m.id);
    version.value++;
    ActivityLog.to.add('team', '${m.name} signed in');
    return m;
  }

  void lock() {
    final m = current.value;
    if (m != null) ActivityLog.to.add('team', '${m.name} locked the laptop');
    current.value = null;
    _box.remove('team_current');
    version.value++;
  }

  /// Turns team logins on. Needs at least one active admin with a PIN, who is signed in at once.
  String? turnOn() {
    final admins = members.where((m) => m.active && (roleOf(m)?.allows('team.manage') ?? false)).toList();
    if (admins.isEmpty) return 'Add yourself as an Admin with a PIN first.';
    enabled.value = true;
    current.value ??= admins.first;
    _box.write('team_current', current.value!.id);
    _save();
    ActivityLog.to.add('team', 'Team logins turned on');
    return null;
  }

  void turnOff() {
    ActivityLog.to.add('team', 'Team logins turned off');
    enabled.value = false;
    current.value = null;
    _box.remove('team_current');
    _save();
  }

  /// Adds or changes someone. [pin] empty keeps the old PIN. Returns an error message or null.
  String? saveMember({String? id, required String name, required String roleId, String pin = '', bool active = true}) {
    if (name.trim().isEmpty) return 'Type a name.';
    if (pin.isNotEmpty && !RegExp(r'^\d{4,8}$').hasMatch(pin)) return 'The PIN must be 4 to 8 digits.';
    final h = pin.isEmpty ? null : hashPin(pin);
    if (h != null && members.any((m) => m.pinHash == h && m.id != id)) return 'Someone else already has that PIN.';
    final m = memberById(id);
    if (m == null) {
      if (h == null) return 'Choose a PIN.';
      members.add(TeamMember(id: _newId(), name: name.trim(), roleId: roleId, pinHash: h, active: active));
      ActivityLog.to.add('team', 'Added ${name.trim()} (${roleById(roleId)?.name ?? roleId})');
    } else {
      m
        ..name = name.trim()
        ..roleId = roleId
        ..active = active;
      if (h != null) m.pinHash = h;
      members.refresh();
      ActivityLog.to.add('team', 'Changed ${m.name} (${roleById(roleId)?.name ?? roleId})');
    }
    _save();
    return null;
  }

  void removeMember(TeamMember m) {
    members.remove(m);
    if (current.value?.id == m.id) current.value = null;
    ActivityLog.to.add('team', 'Removed ${m.name}');
    _save();
  }

  void saveRole(TeamRole r) {
    final i = roles.indexWhere((x) => x.id == r.id);
    if (i < 0) {
      roles.add(r);
    } else {
      roles[i] = r;
    }
    ActivityLog.to.add('team', 'Role ${r.name}: ${r.permissions.contains('*') ? 'everything' : '${r.permissions.length} permissions'}');
    _save();
  }

  String? removeRole(TeamRole r) {
    if (members.any((m) => m.roleId == r.id)) return 'Move the people in ${r.name} to another role first.';
    roles.remove(r);
    _save();
    return null;
  }

  TeamRole newRole() => TeamRole(id: _newId(), name: 'New role', color: 0xFF4FC3F7, permissions: {'live.control', 'bible.show'});

  void setAutoLock(int minutes) {
    autoLockMinutes.value = minutes;
    _save();
  }

  /// Team data for the backup (PINs stay hashed).
  Map<String, dynamic> exportJson() => jsonDecode(_box.read<String>('team_v1') ?? '{}') as Map<String, dynamic>;

  void importJson(Map j) {
    if (j.isEmpty) return;
    roles.assignAll([for (final r in (j['roles'] as List? ?? const [])) TeamRole.fromJson(r as Map)]);
    members.assignAll([for (final m in (j['members'] as List? ?? const [])) TeamMember.fromJson(m as Map)]);
    if (roles.isEmpty) roles.assignAll(starterRoles);
    _save();
  }

  @override
  void onClose() {
    _idle?.cancel();
    super.onClose();
  }

  static String _newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(999)}';
}
