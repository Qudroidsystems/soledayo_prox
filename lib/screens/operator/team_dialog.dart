import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/account.dart';
import '../../core/cockpit.dart';
import '../../services/activity_log.dart';
import '../../services/file_chooser.dart';
import '../../services/team.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'church_kit.dart';

/// Team & activity: logins with PINs for media, music and pastors, what each role may do, and the
/// activity log of who did what.
class TeamDialog extends StatefulWidget {
  const TeamDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const TeamDialog());

  @override
  State<TeamDialog> createState() => _TeamDialogState();
}

class _TeamDialogState extends State<TeamDialog> {
  final team = Team.to;
  String _tab = 'people';

  bool get _server => Get.isRegistered<Account>() && Account.to.enforced;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final canLog = !Get.isRegistered<Account>() || Account.to.can('activity.view');
    return ChurchDialog(
      icon: CupertinoIcons.person_2_fill,
      color: ChurchColors.team,
      title: 'Team & activity',
      subtitle: 'Separate logins for media, music and pastors, and a log of who did what',
      width: 900,
      actions: [
        Obx(() => team.enabled.value && team.current.value != null
            ? CButton('Lock now', icon: CupertinoIcons.lock_fill, color: ChurchColors.team, onPressed: () {
                team.lock();
                Navigator.pop(context);
              })
            : const SizedBox.shrink()),
        CButton('Done', filled: true, color: ChurchColors.team, onPressed: () => Navigator.pop(context)),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          for (final t in {'people': 'People', 'roles': 'Roles & permissions', if (canLog) 'log': 'Activity log'}.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: SoftChip(label: t.value, selected: _tab == t.key, color: ChurchColors.team, onTap: () => setState(() => _tab = t.key)),
            ),
        ]),
        const SizedBox(height: 12),
        if (_server && _tab != 'log')
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ChurchCard(
              color: k.amber,
              selected: true,
              child: Text(
                'This laptop uses the church server\'s accounts and roles (Settings › Church account), so people sign in with their own email. '
                'The team below is used only when no church server is set up. The activity log works either way.',
                style: TextStyle(color: k.text, fontSize: 12.5),
              ),
            ),
          ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(key: ValueKey(_tab), child: switch (_tab) { 'roles' => _RolesTab(), 'log' => _LogTab(), _ => _PeopleTab() }),
        ),
      ]),
    );
  }
}

class _PeopleTab extends StatefulWidget {
  @override
  State<_PeopleTab> createState() => _PeopleTabState();
}

class _PeopleTabState extends State<_PeopleTab> {
  final team = Team.to;
  final _name = TextEditingController();
  final _pin = TextEditingController();
  String _role = 'media';
  String? _editing;
  String _err = '';

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  void _save() {
    final e = team.saveMember(id: _editing, name: _name.text, roleId: _role, pin: _pin.text.trim());
    setState(() => _err = e ?? '');
    if (e == null) {
      _name.clear();
      _pin.clear();
      _editing = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Obx(() {
      team.version.value;
      final admin = team.isAdmin;
      if (!team.roles.any((r) => r.id == _role)) _role = team.roles.first.id;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ChurchCard(
          color: ChurchColors.team,
          selected: team.enabled.value,
          child: Row(children: [
            Icon(team.enabled.value ? CupertinoIcons.lock_shield_fill : CupertinoIcons.lock_open, color: ChurchColors.team),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(team.enabled.value ? 'Team logins are on' : 'Team logins are off: everyone can do everything',
                    style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
                Text(
                  team.enabled.value
                      ? 'Signed in: ${team.current.value?.name ?? 'nobody'} (${team.roleOf(team.current.value)?.name ?? '-'}). Lock the laptop when you leave it.'
                      : 'Add people with their own PIN, then turn logins on. Each person can only do what their role allows.',
                  style: TextStyle(color: k.muted, fontSize: 12),
                ),
              ]),
            ),
            if (admin)
              Switch(
                value: team.enabled.value,
                activeThumbColor: ChurchColors.team,
                onChanged: (v) {
                  if (v) {
                    final e = team.turnOn();
                    if (e != null) setState(() => _err = e);
                  } else {
                    team.turnOff();
                  }
                },
              ),
          ]),
        ),
        if (team.enabled.value)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              const CLabel('Lock by itself after', size: 11),
              const SizedBox(width: 8),
              for (final m in const [0, 5, 15, 30, 60])
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: SoftChip(
                    label: m == 0 ? 'Never' : '$m min',
                    selected: team.autoLockMinutes.value == m,
                    color: ChurchColors.team,
                    onTap: admin ? () => team.setAutoLock(m) : null,
                  ),
                ),
              const SizedBox(width: 6),
              Text('idle', style: TextStyle(color: k.muted, fontSize: 12)),
            ]),
          ),
        const ChurchHead('People'),
        if (team.members.isEmpty) Text('No one yet. Start with yourself as Admin.', style: TextStyle(color: k.muted)),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final m in team.members)
            SizedBox(
              width: 270,
              child: ChurchCard(
                color: Color(team.roleOf(m)?.color ?? 0xFF6C7BFF),
                selected: team.current.value?.id == m.id,
                padding: const EdgeInsets.all(10),
                onTap: admin
                    ? () => setState(() {
                          _editing = m.id;
                          _name.text = m.name;
                          _role = m.roleId;
                          _pin.clear();
                        })
                    : null,
                child: Row(children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: Color(team.roleOf(m)?.color ?? 0xFF6C7BFF),
                    child: Text(m.name.isEmpty ? '?' : m.name.characters.first.toUpperCase(), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.name, style: TextStyle(color: m.active ? k.text : k.muted, fontWeight: FontWeight.w600)),
                      Text('${team.roleOf(m)?.name ?? '?'}${m.active ? '' : ' · paused'}', style: TextStyle(color: k.muted, fontSize: 12)),
                    ]),
                  ),
                  if (admin)
                    IconButton(
                      tooltip: 'Remove',
                      onPressed: () => team.removeMember(m),
                      icon: Icon(CupertinoIcons.trash, size: 15, color: k.muted),
                    ),
                ]),
              ),
            ),
        ]),
        if (admin) ...[
          ChurchHead(_editing == null ? 'Add someone' : 'Change ${team.memberById(_editing)?.name ?? ''}'),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(flex: 3, child: ChurchField(controller: _name, label: 'Name', hint: 'Bro. Tunde (media)')),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const CLabel('Role', size: 11),
              DropdownButton<String>(
                value: _role,
                items: [for (final r in team.roles) DropdownMenuItem(value: r.id, child: Text(r.name))],
                onChanged: (v) => setState(() => _role = v ?? _role),
              ),
            ]),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: ChurchField(controller: _pin, label: _editing == null ? 'PIN (4–8 digits)' : 'New PIN (empty = keep)', hint: '••••', obscure: true)),
            const SizedBox(width: 8),
            CButton(_editing == null ? 'Add' : 'Save', icon: CupertinoIcons.checkmark_alt, filled: true, color: ChurchColors.team, height: 38, onPressed: _save),
            if (_editing != null)
              CButton('Cancel', height: 38, onPressed: () => setState(() {
                    _editing = null;
                    _name.clear();
                    _pin.clear();
                  })),
          ]),
        ],
        if (_err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_err, style: TextStyle(color: k.red))),
      ]);
    });
  }
}

class _RolesTab extends StatefulWidget {
  @override
  State<_RolesTab> createState() => _RolesTabState();
}

class _RolesTabState extends State<_RolesTab> {
  final team = Team.to;
  String _sel = 'media';
  late final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Obx(() {
      team.version.value;
      final admin = team.isAdmin;
      final role = team.roleById(_sel) ?? team.roles.first;
      if (_name.text != role.name && !_name.selection.isValid) _name.text = role.name;
      final groups = <String, List<TeamPermission>>{};
      for (final p in Team.permissions) {
        groups.putIfAbsent(p.group, () => []).add(p);
      }
      final everything = role.permissions.contains('*');
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 220,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final r in team.roles)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ChurchCard(
                  color: Color(r.color),
                  selected: r.id == role.id,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  onTap: () => setState(() {
                    _sel = r.id;
                    _name.text = r.name;
                  }),
                  child: Row(children: [
                    Container(width: 12, height: 12, decoration: BoxDecoration(color: Color(r.color), shape: BoxShape.circle)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(r.name, style: TextStyle(color: k.text))),
                    Text('${team.members.where((m) => m.roleId == r.id).length}', style: TextStyle(color: k.muted, fontSize: 12)),
                  ]),
                ),
              ),
            if (admin)
              CButton('New role', icon: CupertinoIcons.add, color: ChurchColors.team, onPressed: () {
                final r = team.newRole();
                team.saveRole(r);
                setState(() {
                  _sel = r.id;
                  _name.text = r.name;
                });
              }),
          ]),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: ChurchField(controller: _name, label: 'Role name', onChanged: admin ? (v) {
                  role.name = v.trim().isEmpty ? role.name : v.trim();
                  team.saveRole(role);
                } : null),
              ),
              const SizedBox(width: 8),
              for (final c in const [0xFFFF8A3D, 0xFF6C7BFF, 0xFF34C38F, 0xFFB98CFF, 0xFF4FC3F7, 0xFFE85D9E, 0xFFE2B254])
                GestureDetector(
                  onTap: admin ? () => team.saveRole(role..color = c) : null,
                  child: Container(
                    margin: const EdgeInsets.only(left: 4, bottom: 6),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: role.color == c ? k.text : Colors.transparent, width: 2)),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              activeColor: ChurchColors.team,
              value: everything,
              title: Text('Everything (admin)', style: TextStyle(color: k.text, fontWeight: FontWeight.w600)),
              onChanged: admin ? (v) => team.saveRole(role..permissions = v == true ? {'*'} : {}) : null,
            ),
            for (final g in groups.entries) ...[
              Padding(padding: const EdgeInsets.only(top: 6), child: CLabel(g.key, size: 11)),
              for (final p in g.value)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: Color(role.color),
                  value: everything || role.permissions.contains(p.key),
                  title: Text(p.label, style: TextStyle(color: k.text, fontSize: 13)),
                  onChanged: admin && !everything
                      ? (v) {
                          if (v == true) {
                            role.permissions.add(p.key);
                          } else {
                            role.permissions.remove(p.key);
                          }
                          team.saveRole(role);
                        }
                      : null,
                ),
            ],
            if (admin && !['admin'].contains(role.id))
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () {
                    final e = team.removeRole(role);
                    if (e != null) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e)));
                    } else {
                      setState(() => _sel = team.roles.first.id);
                    }
                  },
                  icon: Icon(CupertinoIcons.trash, size: 15, color: k.red),
                  label: Text('Delete this role', style: TextStyle(color: k.red)),
                ),
              ),
          ]),
        ),
      ]);
    });
  }
}

class _LogTab extends StatefulWidget {
  @override
  State<_LogTab> createState() => _LogTabState();
}

class _LogTabState extends State<_LogTab> {
  final log = ActivityLog.to;
  String _q = '';
  String _who = '';
  String _kind = '';

  static const _colors = {
    'live': Color(0xFFFF8A3D),
    'song': Color(0xFF34C38F),
    'theme': Color(0xFFB98CFF),
    'bible': Color(0xFFE2B254),
    'team': Color(0xFF6C7BFF),
    'denied': Color(0xFFFF5C5C),
    'backup': Color(0xFF4FC3F7),
    'rooms': Color(0xFF6C7BFF),
    'giving': Color(0xFF34C38F),
    'announcements': Color(0xFFFF8A3D),
    'sermon': Color(0xFFE85D9E),
  };

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Obx(() {
      final all = log.entries.toList();
      final people = {for (final e in all) e.who}.toList()..sort();
      final kinds = {for (final e in all) e.action}.toList()..sort();
      final q = _q.toLowerCase();
      final list = [
        for (final e in all)
          if ((_who.isEmpty || e.who == _who) && (_kind.isEmpty || e.action == _kind) && (q.isEmpty || '${e.detail} ${e.who}'.toLowerCase().contains(q))) e,
      ];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(CupertinoIcons.search, size: 17), hintText: 'Search the log'),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: _who,
            items: [const DropdownMenuItem(value: '', child: Text('Everyone')), for (final p in people) DropdownMenuItem(value: p, child: Text(p))],
            onChanged: (v) => setState(() => _who = v ?? ''),
          ),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: _kind,
            items: [const DropdownMenuItem(value: '', child: Text('All actions')), for (final x in kinds) DropdownMenuItem(value: x, child: Text(x))],
            onChanged: (v) => setState(() => _kind = v ?? ''),
          ),
          const SizedBox(width: 8),
          CButton('Export', icon: CupertinoIcons.square_arrow_up, height: 36, onPressed: () async {
            await FileChooser.save(name: 'solexpro-activity.csv', bytes: Uint8List.fromList(utf8.encode(log.toCsv(list))), prompt: 'Save the activity log', mime: 'text/csv');
          }),
        ]),
        const SizedBox(height: 10),
        Container(
          height: 380,
          decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(12), border: Border.all(color: k.edge)),
          child: list.isEmpty
              ? Center(child: Text('Nothing yet. Going live, song and theme changes, logins and refusals appear here.', style: TextStyle(color: k.muted)))
              : ListView.separated(
                  itemCount: list.length.clamp(0, 600),
                  separatorBuilder: (_, __) => Divider(height: 1, color: k.edge),
                  itemBuilder: (_, i) {
                    final e = list[i];
                    final c = _colors[e.action] ?? k.brand;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Row(children: [
                        SizedBox(width: 120, child: Text(churchWhen(e.at), style: TextStyle(color: k.muted, fontSize: 12))),
                        Container(
                          width: 96,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(6)),
                          child: Text(e.action, textAlign: TextAlign.center, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(width: 150, child: Text(e.role.isEmpty ? e.who : '${e.who} · ${e.role}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12.5, fontWeight: FontWeight.w600))),
                        Expanded(child: Text(e.detail, style: TextStyle(color: k.text, fontSize: 12.5))),
                        IconButton(
                          tooltip: 'Copy',
                          iconSize: 14,
                          onPressed: () => Clipboard.setData(ClipboardData(text: '${e.at.toIso8601String()} ${e.who}: ${e.action} ${e.detail}')),
                          icon: Icon(CupertinoIcons.doc_on_doc, color: k.muted),
                        ),
                      ]),
                    );
                  },
                ),
        ),
        const SizedBox(height: 6),
        Text(
          '${all.length} lines kept on this laptop${Get.isRegistered<Account>() && Account.to.signedIn.value ? ', also copied to the church server' : ''}.',
          style: TextStyle(color: k.muted, fontSize: 11.5),
        ),
      ]);
    });
  }
}

/// The lock screen shown over the console when team logins are on and nobody is signed in.
class TeamLock extends StatefulWidget {
  const TeamLock({super.key});

  @override
  State<TeamLock> createState() => _TeamLockState();
}

class _TeamLockState extends State<TeamLock> {
  final team = Team.to;
  String _pin = '';
  bool _wrong = false;

  void _key(String d) {
    if (_pin.length >= 8) return;
    setState(() {
      _pin += d;
      _wrong = false;
    });
    if (_pin.length >= 4 && team.members.any((m) => m.active && m.pinHash == Team.hashPin(_pin))) _go();
  }

  void _go() {
    if (team.signIn(_pin) == null) {
      setState(() {
        _wrong = true;
        _pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Positioned.fill(
      child: Obx(() {
      if (!team.locked) return const SizedBox.shrink();
      return Focus(
          autofocus: true,
          onKeyEvent: (_, e) {
            if (e is! KeyDownEvent) return KeyEventResult.ignored;
            final ch = e.character;
            if (ch != null && RegExp(r'^\d$').hasMatch(ch)) {
              _key(ch);
            } else if (e.logicalKey == LogicalKeyboardKey.backspace && _pin.isNotEmpty) {
              setState(() => _pin = _pin.substring(0, _pin.length - 1));
            } else if (e.logicalKey == LogicalKeyboardKey.enter && _pin.isNotEmpty) {
              _go();
            }
            return KeyEventResult.handled;
          },
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [k.bg.withValues(alpha: 0.96), Color.lerp(k.bg, ChurchColors.team, 0.25)!.withValues(alpha: 0.97)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.9, end: 1),
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutBack,
                builder: (_, v, c) => Transform.scale(scale: v, child: c),
                child: Container(
                  width: 360,
                  padding: const EdgeInsets.all(26),
                  decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(24), border: Border.all(color: k.edge), boxShadow: const [
                    BoxShadow(color: Colors.black38, blurRadius: 40, offset: Offset(0, 16)),
                  ]),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [ChurchColors.team, k.accent])),
                      child: const Icon(CupertinoIcons.lock_fill, color: Colors.white),
                    ),
                    const SizedBox(height: 12),
                    Text('SoleXpro is locked', style: TextStyle(color: k.text, fontSize: 20, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(_wrong ? 'That PIN is not right. Try again.' : 'Type your PIN to sign in', style: TextStyle(color: _wrong ? k.red : k.muted)),
                    const SizedBox(height: 16),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (var i = 0; i < 6; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: i < _pin.length ? ChurchColors.team : k.chip, border: Border.all(color: k.edge)),
                        ),
                    ]),
                    const SizedBox(height: 18),
                    for (final row in const [
                      ['1', '2', '3'],
                      ['4', '5', '6'],
                      ['7', '8', '9'],
                      ['⌫', '0', '→'],
                    ])
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (final d in row)
                          Padding(
                            padding: const EdgeInsets.all(5),
                            child: SizedBox(
                              width: 72,
                              height: 52,
                              child: CButton(d, color: d == '→' ? ChurchColors.team : null, filled: d == '→', onPressed: () {
                                if (d == '⌫') {
                                  if (_pin.isNotEmpty) setState(() => _pin = _pin.substring(0, _pin.length - 1));
                                } else if (d == '→') {
                                  if (_pin.isNotEmpty) _go();
                                } else {
                                  _key(d);
                                }
                              }),
                            ),
                          ),
                      ]),
                    const SizedBox(height: 8),
                    Text('Screens keep showing while the console is locked.', style: TextStyle(color: k.muted, fontSize: 11.5)),
                  ]),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
