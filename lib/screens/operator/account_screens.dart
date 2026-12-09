import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/account.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../services/cloud_api.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';

Color _hex(String h) {
  final v = int.tryParse(h.replaceFirst('#', ''), radix: 16) ?? 0x4FC3F7;
  return Color(0xFF000000 | v);
}

String _initial(String? name) => (name == null || name.trim().isEmpty) ? '?' : name.trim().substring(0, 1).toUpperCase();

String _date(int? s) {
  if (s == null) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(s * 1000);
  return '${d.day}/${d.month}/${d.year}';
}

void _toast(BuildContext context, String m) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 3)));

// ============================================================================ top bar chip

/// Who is signed in, their role, and the programme being run. Opens the account menu.
class AccountChip extends StatelessWidget {
  const AccountChip({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final a = Account.to;
    return Obx(() {
      a.version.value;
      if (!a.signedIn.value) {
        return CButton(a.enforced ? 'Sign in' : 'Church account', icon: Icons.person_outline_rounded, height: 36, color: a.enforced ? k.amber : null,
            onPressed: () => SignInDialog.open(context));
      }
      String? progName;
      for (final p in a.programmes) {
        if (p.id == a.programme.value) progName = p.name;
      }
      return PopupMenuButton<String>(
        tooltip: '${a.name.value} · ${a.roleSummary}',
        color: k.panel,
        onSelected: (v) async {
          switch (v) {
            case 'admin':
              AdminDialog.open(context);
            case 'password':
              ChangePasswordDialog.open(context);
            case 'refresh':
              await a.refresh();
              if (context.mounted) _toast(context, 'Roles updated');
            case 'signout':
              await a.signOut();
            case 'disconnect':
              await a.disconnectServer();
            default:
              if (v.startsWith('prog:')) a.setProgramme(int.tryParse(v.substring(5)));
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(enabled: false, value: '_', child: Text('${a.name.value}\n${a.email.value}', style: TextStyle(color: k.text, fontSize: 13))),
          const PopupMenuDivider(),
          PopupMenuItem(enabled: false, value: '_', child: Text('Programme now', style: AppFonts.label(k.muted, size: 11))),
          PopupMenuItem(value: 'prog:', child: Text('All programmes', style: TextStyle(color: k.text, fontWeight: a.programme.value == null ? FontWeight.w700 : FontWeight.w400))),
          for (final p in a.programmes.where((p) => p.active))
            PopupMenuItem(value: 'prog:${p.id}', child: Text(p.name, style: TextStyle(color: k.text, fontWeight: a.programme.value == p.id ? FontWeight.w700 : FontWeight.w400))),
          const PopupMenuDivider(),
          if (a.can('users.manage') || a.can('roles.manage') || a.can('programs.manage'))
            PopupMenuItem(value: 'admin', child: Text('People, roles and programmes…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'password', child: Text('Change my password…', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'refresh', child: Text('Update my roles', style: TextStyle(color: k.text))),
          PopupMenuItem(value: 'signout', child: Text('Sign out', style: TextStyle(color: k.red))),
          if (a.isSuper.value) PopupMenuItem(value: 'disconnect', child: Text('Stop using the church server', style: TextStyle(color: k.muted))),
        ],
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(k.apple ? 10 : 8), border: Border.all(color: a.offline.value ? k.amber : (k.apple ? Colors.transparent : k.line))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(a.offline.value ? Icons.cloud_off_rounded : Icons.verified_user_outlined, size: 16, color: a.offline.value ? k.amber : k.green),
            const SizedBox(width: 6),
            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.name.value, style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600)),
              Text(progName == null ? a.roleSummary : '${a.roleSummary} · $progName', style: TextStyle(color: k.muted, fontSize: 10)),
            ]),
          ]),
        ),
      );
    });
  }
}

// ============================================================================ signing in

class SignInDialog extends StatefulWidget {
  const SignInDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const SignInDialog());

  @override
  State<SignInDialog> createState() => _SignInDialogState();
}

class _SignInDialogState extends State<SignInDialog> {
  final _server = TextEditingController(text: Account.to.server.value);
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool? _installed; // null = not checked yet
  String? _church;
  String? _error;

  @override
  void dispose() {
    for (final c in [_server, _name, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on CloudError catch (e) {
      _error = e.message;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _check() => _run(() async {
        final (_, installed, church) = await Account.to.check(_server.text);
        _installed = installed;
        _church = church;
      });

  Future<void> _go() => _run(() async {
        if (_installed == null) {
          final (_, installed, church) = await Account.to.check(_server.text);
          _installed = installed;
          _church = church;
          if (!installed) return; // show the "create the super admin" form first
        }
        if (_installed == true) {
          await Account.to.signIn(_server.text, _email.text, _password.text);
        } else {
          await Account.to.setUp(_server.text, _name.text, _email.text, _password.text);
        }
        if (mounted) Navigator.pop(context);
      });

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final firstTime = _installed == false;
    return AlertDialog(
      backgroundColor: k.panel,
      scrollable: true,
      title: Row(children: [
        Icon(Icons.verified_user_outlined, color: k.cyan),
        const SizedBox(width: 10),
        Text(firstTime ? 'Set up the church server' : 'Sign in', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Sign in to use the church account: roles, the department app, chat. Without it, SoleXpro works on this laptop as before.',
              style: TextStyle(color: k.muted, fontSize: 12)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _server,
                onChanged: (_) => setState(() => _installed = null),
                style: TextStyle(color: k.text),
                decoration: const InputDecoration(isDense: true, labelText: 'Church server', hintText: 'prox.church.org'),
              ),
            ),
            const SizedBox(width: 8),
            CButton('Check', height: 40, onPressed: _busy ? null : _check),
          ]),
          if (_installed != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                firstTime ? 'Connected to a new server — create the super admin account.' : 'Connected${_church == null || _church!.isEmpty ? '' : ' · $_church'}',
                style: TextStyle(color: k.green, fontSize: 12),
              ),
            ),
          if (firstTime) ...[
            const SizedBox(height: 10),
            TextField(controller: _name, style: TextStyle(color: k.text), decoration: const InputDecoration(isDense: true, labelText: 'Your name')),
          ],
          const SizedBox(height: 10),
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, style: TextStyle(color: k.text), decoration: const InputDecoration(isDense: true, labelText: 'Email')),
          const SizedBox(height: 10),
          TextField(
            controller: _password,
            obscureText: true,
            onSubmitted: (_) => _go(),
            style: TextStyle(color: k.text),
            decoration: InputDecoration(isDense: true, labelText: firstTime ? 'Password (at least 8 characters)' : 'Password'),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: k.red, fontSize: 13))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy ? null : _go,
          child: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Text(firstTime ? 'Create super admin' : 'Sign in'),
        ),
      ],
    );
  }
}

class ChangePasswordDialog extends StatefulWidget {
  const ChangePasswordDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ChangePasswordDialog());

  @override
  State<ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AlertDialog(
      backgroundColor: k.panel,
      title: Text('Change my password', style: TextStyle(color: k.text)),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _current, obscureText: true, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Current password')),
          TextField(controller: _next, obscureText: true, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'New password (at least 8 characters)')),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: k.red))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () async {
            try {
              await Account.to.changePassword(_current.text, _next.text);
              if (context.mounted) {
                Navigator.pop(context);
                _toast(context, 'Password changed. Other devices will ask you to sign in again.');
              }
            } on CloudError catch (e) {
              setState(() => _error = e.message);
            }
          },
          child: const Text('Change'),
        ),
      ],
    );
  }
}

// ============================================================================ administration

/// People, roles and programmes (for the super admin and anyone whose role allows it).
class AdminDialog extends StatefulWidget {
  const AdminDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const AdminDialog());

  @override
  State<AdminDialog> createState() => _AdminDialogState();
}

class _AdminDialogState extends State<AdminDialog> {
  final a = Account.to;
  String _tab = 'People';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _catalog = []; // permission groups

  @override
  void initState() {
    super.initState();
    _load();
  }

  List<Map<String, dynamic>> _list(Map<String, dynamic> r, String key) => [for (final x in (r[key] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final api = a.api;
      _roles = _list(await api.get('/roles'), 'roles');
      _programs = _list(await api.get('/programs'), 'programs');
      _catalog = _list(await api.get('/permissions'), 'groups');
      _users = a.can('users.manage') ? _list(await api.get('/users'), 'users') : [];
      _error = null;
    } on CloudError catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _loading = false);
    a.loadProgrammes();
  }

  Future<void> _do(Future<void> Function() job, {String? done}) async {
    try {
      await job();
      if (done != null && mounted) _toast(context, done);
      await _load();
    } on CloudError catch (e) {
      if (mounted) _toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final tabs = [
      if (a.can('users.manage')) 'People',
      if (a.can('roles.manage')) 'Roles',
      if (a.can('programs.manage')) 'Programmes',
    ];
    if (!tabs.contains(_tab) && tabs.isNotEmpty) _tab = tabs.first;
    return Dialog(
      backgroundColor: k.bg,
      insetPadding: const EdgeInsets.all(28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.admin_panel_settings_outlined, color: k.cyan),
              const SizedBox(width: 10),
              Expanded(child: Text('People, roles and programmes', style: TextStyle(color: k.text, fontSize: 20, fontWeight: FontWeight.w700))),
              for (final t in tabs) ...[
                CButton(t, height: 34, color: _tab == t ? k.cyan : null, onPressed: () => setState(() => _tab = t)),
                const SizedBox(width: 6),
              ],
              const SizedBox(width: 8),
              CButton('Close', height: 34, onPressed: () => Navigator.pop(context)),
            ]),
            const SizedBox(height: 14),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!, style: TextStyle(color: k.red)))
                      : AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: KeyedSubtree(
                            key: ValueKey(_tab),
                            child: switch (_tab) {
                              'People' => _people(k),
                              'Roles' => _rolesTab(k),
                              _ => _programsTab(k),
                            },
                          ),
                        ),
            ),
          ]),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- people

  Widget _people(Cockpit k) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${_users.length} people', style: TextStyle(color: k.muted))),
          CButton('Add person', icon: Icons.person_add_alt_rounded, color: k.green, height: 36, onPressed: () => _editUser(null)),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: _users.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final u = _users[i];
              final roles = [for (final r in (u['roles'] as List? ?? const [])) Map<String, dynamic>.from(r as Map)];
              final active = u['active'] == true;
              return Opacity(
                opacity: active ? 1 : 0.5,
                child: CPanel(
                  padding: const EdgeInsets.all(10),
                  child: Row(children: [
                    CircleAvatar(backgroundColor: k.bezel, child: Text(_initial(u['name'] as String?), style: TextStyle(color: k.text))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text(u['name'] as String? ?? '', style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
                          if (u['is_super'] == true) ...[const SizedBox(width: 8), CTag('SUPER ADMIN', color: k.amber)],
                          if (!active) ...[const SizedBox(width: 8), CTag('OFF', color: k.red, outline: true)],
                        ]),
                        Text('${u['email']}${(u['department'] as String? ?? '').isEmpty ? '' : ' · ${u['department']}'}', style: TextStyle(color: k.muted, fontSize: 12)),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          for (final r in roles)
                            InputChip(
                              label: Text([
                                r['role_name'],
                                r['program_name'] ?? 'All programmes',
                                if (r['starts_at'] != null || r['ends_at'] != null) '${_date(r['starts_at'] as int?)}–${_date(r['ends_at'] as int?)}',
                              ].join(' · ')),
                              avatar: CircleAvatar(backgroundColor: _hex(r['color'] as String? ?? '#4FC3F7'), radius: 6),
                              onDeleted: () => _do(() => a.api.delete('/assignments/${r['id']}'), done: 'Role removed'),
                            ),
                          ActionChip(avatar: const Icon(Icons.add_rounded, size: 16), label: const Text('Give a role'), onPressed: () => _assign(u)),
                        ]),
                      ]),
                    ),
                    PopupMenuButton<String>(
                      color: k.panel,
                      onSelected: (v) {
                        switch (v) {
                          case 'edit':
                            _editUser(u);
                          case 'password':
                            _resetPassword(u);
                          case 'toggle':
                            _do(() => a.api.patch('/users/${u['id']}', {'active': !active}), done: active ? 'Account switched off' : 'Account switched on');
                          case 'delete':
                            _confirm('Delete ${u['name']}\'s account?', () => _do(() => a.api.delete('/users/${u['id']}'), done: 'Account deleted'));
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'edit', child: Text('Edit details', style: TextStyle(color: k.text))),
                        PopupMenuItem(value: 'password', child: Text('Set a new password', style: TextStyle(color: k.text))),
                        PopupMenuItem(value: 'toggle', child: Text(active ? 'Switch account off' : 'Switch account on', style: TextStyle(color: k.text))),
                        PopupMenuItem(value: 'delete', child: Text('Delete account', style: TextStyle(color: k.red))),
                      ],
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ]);

  Future<void> _editUser(Map<String, dynamic>? u) async {
    final k = Cockpit.of(context);
    final name = TextEditingController(text: u?['name'] as String? ?? '');
    final email = TextEditingController(text: u?['email'] as String? ?? '');
    final dept = TextEditingController(text: u?['department'] as String? ?? '');
    final pw = TextEditingController();
    var superAdmin = u?['is_super'] == true;
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: k.panel,
          title: Text(u == null ? 'Add a person' : 'Edit ${u['name']}', style: TextStyle(color: k.text)),
          content: SizedBox(
            width: 400,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Name')),
              TextField(controller: email, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Email (they sign in with it)')),
              TextField(controller: dept, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Department (Media, Choir, Ushering…)')),
              if (u == null) TextField(controller: pw, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'First password (at least 8 characters)')),
              if (a.isSuper.value)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: superAdmin,
                  onChanged: (v) => set(() => superAdmin = v),
                  title: Text('Super admin (can do everything)', style: TextStyle(color: k.text)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(u == null ? 'Add' : 'Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      final body = {'name': name.text, 'email': email.text, 'department': dept.text, if (a.isSuper.value) 'is_super': superAdmin};
      await _do(
        () => u == null ? a.api.post('/users', {...body, 'password': pw.text}) : a.api.patch('/users/${u['id']}', body),
        done: u == null ? '${name.text} added — give them a role next' : 'Saved',
      );
    }
    for (final c in [name, email, dept, pw]) {
      c.dispose();
    }
  }

  Future<void> _resetPassword(Map<String, dynamic> u) async {
    final k = Cockpit.of(context);
    final pw = TextEditingController();
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('New password for ${u['name']}', style: TextStyle(color: k.text)),
        content: TextField(controller: pw, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'At least 8 characters')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Set')),
        ],
      ),
    );
    if (ok == true) await _do(() => a.api.post('/users/${u['id']}/password', {'password': pw.text}), done: 'Password set — they are signed out everywhere');
    pw.dispose();
  }

  /// Give a role: in every programme or one, optionally between two dates.
  Future<void> _assign(Map<String, dynamic> u) async {
    final k = Cockpit.of(context);
    int? role = _roles.isEmpty ? null : _roles.first['id'] as int;
    int? program;
    DateTime? from, to;
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Future<DateTime?> pick(DateTime? initial) => showDatePicker(
                context: ctx,
                initialDate: initial ?? DateTime.now(),
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
              );
          return AlertDialog(
            backgroundColor: k.panel,
            title: Text('Give ${u['name']} a role', style: TextStyle(color: k.text)),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                DropdownButtonFormField<int>(
                  initialValue: role,
                  dropdownColor: k.panel,
                  decoration: const InputDecoration(labelText: 'Role'),
                  items: [for (final r in _roles) DropdownMenuItem(value: r['id'] as int, child: Text(r['name'] as String, style: TextStyle(color: k.text)))],
                  onChanged: (v) => set(() => role = v),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int?>(
                  initialValue: program,
                  dropdownColor: k.panel,
                  decoration: const InputDecoration(labelText: 'For'),
                  items: [
                    DropdownMenuItem<int?>(value: null, child: Text('All programmes', style: TextStyle(color: k.text))),
                    for (final p in _programs) DropdownMenuItem<int?>(value: p['id'] as int, child: Text(p['name'] as String, style: TextStyle(color: k.text))),
                  ],
                  onChanged: (v) => set(() => program = v),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pick(from);
                        set(() => from = d);
                      },
                      child: Text(from == null ? 'From: now' : 'From ${from!.day}/${from!.month}/${from!.year}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pick(to);
                        set(() => to = d);
                      },
                      child: Text(to == null ? 'Until: no end' : 'Until ${to!.day}/${to!.month}/${to!.year}'),
                    ),
                  ),
                ]),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              FilledButton(onPressed: role == null ? null : () => Navigator.pop(ctx, true), child: const Text('Give role')),
            ],
          );
        },
      ),
    );
    if (ok == true && role != null) {
      await _do(
        () => a.api.post('/users/${u['id']}/roles', {
          'role_id': role,
          'program_id': program,
          if (from != null) 'starts_at': from!.millisecondsSinceEpoch ~/ 1000,
          if (to != null) 'ends_at': DateTime(to!.year, to!.month, to!.day, 23, 59, 59).millisecondsSinceEpoch ~/ 1000,
        }),
        done: 'Role given',
      );
    }
  }

  // ---------------------------------------------------------------- roles

  Widget _rolesTab(Cockpit k) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Roles can have any name. Tick what each one may do.', style: TextStyle(color: k.muted))),
          CButton('New role', icon: Icons.add_rounded, color: k.green, height: 36, onPressed: () => _editRole(null)),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: _roles.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final r = _roles[i];
              final perms = (r['permissions'] as List? ?? const []).length;
              return CPanel(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  CircleAvatar(backgroundColor: _hex(r['color'] as String? ?? '#4FC3F7'), radius: 8),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r['name'] as String? ?? '', style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
                      Text('${r['description']}${(r['description'] as String? ?? '').isEmpty ? '' : ' · '}$perms permissions · ${r['members']} people',
                          style: TextStyle(color: k.muted, fontSize: 12)),
                    ]),
                  ),
                  CButton('Edit', height: 32, onPressed: () => _editRole(r)),
                  const SizedBox(width: 6),
                  CButton('', icon: Icons.delete_outline_rounded, height: 32, color: k.red, tooltip: 'Delete role',
                      onPressed: () => _confirm('Delete the role “${r['name']}”? People lose it.', () => _do(() => a.api.delete('/roles/${r['id']}'), done: 'Role deleted'))),
                ]),
              );
            },
          ),
        ),
      ]);

  Future<void> _editRole(Map<String, dynamic>? r) async {
    final k = Cockpit.of(context);
    final name = TextEditingController(text: r?['name'] as String? ?? '');
    final desc = TextEditingController(text: r?['description'] as String? ?? '');
    var color = r?['color'] as String? ?? '#4FC3F7';
    final chosen = <String>{for (final p in (r?['permissions'] as List? ?? const [])) p.toString()};
    const colors = ['#FFB020', '#4FC3F7', '#3DDC84', '#B98CFF', '#FF9F7A', '#FF6B5E', '#93A1B2'];
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: k.panel,
          scrollable: true,
          title: Text(r == null ? 'New role' : 'Edit ${r['name']}', style: TextStyle(color: k.text)),
          content: SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: name, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Name (anything: “Projection Team”, “Youth Media”)')),
              TextField(controller: desc, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'What it is for (optional)')),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                for (final c in colors)
                  GestureDetector(
                    onTap: () => set(() => color = c),
                    child: CircleAvatar(
                      radius: 13,
                      backgroundColor: color == c ? k.text : Colors.transparent,
                      child: CircleAvatar(radius: 11, backgroundColor: _hex(c)),
                    ),
                  ),
              ]),
              for (final g in _catalog) ...[
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: CLabel(g['group'] as String? ?? '')),
                  TextButton(
                    onPressed: () => set(() {
                      final keys = [for (final p in (g['permissions'] as List)) (p as Map)['key'] as String];
                      final all = keys.every(chosen.contains);
                      if (all) {
                        chosen.removeAll(keys);
                      } else {
                        chosen.addAll(keys);
                      }
                    }),
                    child: const Text('All / none'),
                  ),
                ]),
                for (final p in (g['permissions'] as List))
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: chosen.contains((p as Map)['key']),
                    onChanged: (v) => set(() {
                      if (v == true) {
                        chosen.add(p['key'] as String);
                      } else {
                        chosen.remove(p['key']);
                      }
                    }),
                    title: Text(p['label'] as String, style: TextStyle(color: k.text, fontSize: 13)),
                  ),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      final body = {'name': name.text, 'description': desc.text, 'color': color, 'permissions': chosen.toList()};
      await _do(() => r == null ? a.api.post('/roles', body) : a.api.patch('/roles/${r['id']}', body), done: 'Role saved');
      await a.refresh(); // in case my own role changed
    }
    name.dispose();
    desc.dispose();
  }

  // ---------------------------------------------------------------- programmes

  Widget _programsTab(Cockpit k) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Services and events. A role can be given for one programme only (e.g. Youth Service).', style: TextStyle(color: k.muted))),
          CButton('New programme', icon: Icons.add_rounded, color: k.green, height: 36, onPressed: () => _editProgram(null)),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListView(children: [
            for (final p in _programs)
              ListTile(
                title: Text(p['name'] as String? ?? '', style: TextStyle(color: p['active'] == true ? k.text : k.muted, fontWeight: FontWeight.w600)),
                subtitle: (p['description'] as String? ?? '').isEmpty ? null : Text(p['description'] as String, style: TextStyle(color: k.muted)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Switch(value: p['active'] == true, onChanged: (v) => _do(() => a.api.patch('/programs/${p['id']}', {'active': v}))),
                  IconButton(icon: Icon(Icons.edit_outlined, color: k.muted), onPressed: () => _editProgram(p)),
                  IconButton(
                    icon: Icon(Icons.delete_outline_rounded, color: k.red),
                    onPressed: () => _confirm('Delete “${p['name']}”? Roles given for it are removed.', () => _do(() => a.api.delete('/programs/${p['id']}'))),
                  ),
                ]),
              ),
          ]),
        ),
      ]);

  Future<void> _editProgram(Map<String, dynamic>? p) async {
    final k = Cockpit.of(context);
    final name = TextEditingController(text: p?['name'] as String? ?? '');
    final desc = TextEditingController(text: p?['description'] as String? ?? '');
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text(p == null ? 'New programme' : 'Edit programme', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Name (Sunday Service, Youth Service, Crusade…)')),
            TextField(controller: desc, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      final body = {'name': name.text, 'description': desc.text};
      await _do(() => p == null ? a.api.post('/programs', body) : a.api.patch('/programs/${p['id']}', body), done: 'Programme saved');
    }
    name.dispose();
    desc.dispose();
  }

  Future<void> _confirm(String q, VoidCallback yes) async {
    final k = Cockpit.of(context);
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        content: Text(q, style: TextStyle(color: k.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Yes', style: TextStyle(color: k.red))),
        ],
      ),
    );
    if (ok == true) yes();
  }
}
