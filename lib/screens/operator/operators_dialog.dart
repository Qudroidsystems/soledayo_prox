import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/config.dart';
import '../../core/fonts.dart';
import '../../services/operator_link.dart';
import '../../services/presenter_cloud.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';

/// Several operators on one service: the main laptop (with the screens) lets others join and
/// chooses their part; another laptop joins the main one. Both can send short messages to each other.
class OperatorsDialog extends StatefulWidget {
  const OperatorsDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const OperatorsDialog());

  @override
  State<OperatorsDialog> createState() => _OperatorsDialogState();
}

class _OperatorsDialogState extends State<OperatorsDialog> {
  final p = Presenter.to;
  final link = OperatorLink.to;
  late final _host = TextEditingController(text: link.host.value);
  late final _name = TextEditingController(text: link.name.value);
  final _pin = TextEditingController();
  final _chat = TextEditingController();
  late String _lane = link.lane.value;
  bool _joining = false;

  @override
  void dispose() {
    _host.dispose();
    _name.dispose();
    _pin.dispose();
    _chat.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (_host.text.trim().isEmpty || _pin.text.trim().isEmpty) return;
    setState(() => _joining = true);
    await link.join(address: _host.text, pin: _pin.text, operatorName: _name.text, operatorLane: _lane);
    if (mounted) setState(() => _joining = false);
  }

  void _send() {
    final t = _chat.text.trim();
    if (t.isEmpty) return;
    p.operatorChat(link.joined.value ? link.name.value : 'Main', t, mine: true);
    _chat.clear();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: CLabel(t));

    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.groups_2_outlined, color: k.cyan),
        const SizedBox(width: 10),
        Text('Operators', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Obx(() {
            final joined = link.joined.value;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (joined) ..._joinedView(k, head) else ..._mainView(k, head),
              head('Messages between operators'),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _chat,
                    decoration: const InputDecoration(isDense: true, hintText: 'Pastor is coming up · Next song: Way Maker'),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(onPressed: _send, icon: Icon(Icons.send_rounded, color: k.cyan)),
              ]),
              const SizedBox(height: 6),
              for (final c in link.chat.take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${c.from}  ', style: TextStyle(color: k.cyan, fontWeight: FontWeight.w600, fontSize: 13)),
                    TextSpan(text: c.text, style: TextStyle(color: k.text, fontSize: 13)),
                  ])),
                ),
            ]);
          }),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }

  /// This laptop is joined to the main one.
  List<Widget> _joinedView(Cockpit k, Widget Function(String) head) => [
        Row(children: [
          Annunciator(link.connected.value ? 'Joined' : 'Reconnecting', color: link.connected.value ? k.green : k.amber, blink: !link.connected.value),
          const SizedBox(width: 10),
          Expanded(child: Text(link.status.value, style: TextStyle(color: k.text))),
        ]),
        const SizedBox(height: 10),
        Text(
          'Your Go Live, next / previous, clear, logo, black, backgrounds, name tags and stage messages go to the main laptop’s screens. '
          'Your Live panel shows what is on the screens now. Your library, schedule and preview stay your own.',
          style: TextStyle(color: k.muted, fontSize: 12),
        ),
        head('Your part'),
        Text(OperatorLanes.label(link.lane.value), style: TextStyle(color: k.text, fontWeight: FontWeight.w600)),
        Text('The main operator can change it.', style: TextStyle(color: k.muted, fontSize: 12)),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(onPressed: p.leaveMain, icon: const Icon(Icons.link_off_rounded), label: const Text('Leave · use this laptop’s own screens')),
        ),
      ];

  /// The name phones see, and whether phones may control this laptop from off the Wi-Fi.
  List<Widget> _phones(Cockpit k) {
    final c = PresenterCloud.to;
    return [
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: TextFormField(
            initialValue: c.name.value,
            decoration: const InputDecoration(isDense: true, labelText: 'Name phones and other laptops see', hintText: 'Main laptop'),
            onFieldSubmitted: c.setName,
            onChanged: (v) => c.name.value = v,
            onTapOutside: (_) => c.setName(c.name.value),
          ),
        ),
        const SizedBox(width: 12),
        Icon(c.online.value ? Icons.cloud_done_rounded : Icons.cloud_off_rounded, size: 18, color: c.online.value ? k.green : k.muted),
        const SizedBox(width: 6),
        Text(c.online.value ? 'Listed on the church server' : 'Wi-Fi only', style: TextStyle(color: k.muted, fontSize: 12)),
      ]),
      if (c.problem.value.isNotEmpty) Text(c.problem.value, style: TextStyle(color: k.amber, fontSize: 12)),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: c.relay.value,
        onChanged: c.setRelay,
        title: Text('Phones can control this laptop from anywhere', style: TextStyle(color: k.text, fontSize: 13)),
        subtitle: Text('Through the church server, for team members whose role allows it. Off: only on this Wi-Fi with the PIN.', style: TextStyle(color: k.muted, fontSize: 12)),
      ),
    ];
  }

  /// This laptop drives the screens: others can join it, or it can join another.
  List<Widget> _mainView(Cockpit k, Widget Function(String) head) {
    final ops = p.operators;
    final ips = p.addresses.isEmpty ? const ['<this laptop’s IP>'] : p.addresses.toList();
    return [
      Text('This laptop drives the screens. Other laptops with SoleXpro on the same network can join it, '
          'for example one for songs and one for scripture.',
          style: TextStyle(color: k.muted, fontSize: 12)),
      head('To join this laptop, enter on the other laptop'),
      Row(children: [
        Text('Address  ', style: TextStyle(color: k.muted)),
        SelectableText(ips.first, style: AppFonts.readout(k.cyan, size: 18)),
        const SizedBox(width: 24),
        Text('PIN  ', style: TextStyle(color: k.muted)),
        Text(p.pin.value, style: AppFonts.readout(k.amber, size: 18)),
      ]),
      Text('Or open SOLEDAYO Connect on the laptop or phone: it finds this laptop by itself.', style: TextStyle(color: k.muted, fontSize: 12)),
      if (Get.isRegistered<PresenterCloud>()) ..._phones(k),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: p.operatorApprove.value,
        onChanged: p.setOperatorApprove,
        title: Text('I approve before their items go live', style: TextStyle(color: k.text, fontSize: 13)),
        subtitle: Text('Off: they put their items up themselves, within their part.', style: TextStyle(color: k.muted, fontSize: 12)),
      ),
      if (p.pendingLive.isNotEmpty) ...[
        head('Waiting for you'),
        for (final r in p.pendingLive)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            decoration: BoxDecoration(border: Border.all(color: k.amber), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Expanded(child: Text('${r.by}: ${r.item.title}', style: TextStyle(color: k.text))),
              TextButton(onPressed: () => p.declineOperatorLive(r), child: const Text('Decline')),
              FilledButton(onPressed: () => p.takeOperatorLive(r), child: const Text('Put it up')),
            ]),
          ),
      ],
      head(ops.isEmpty ? 'No other operators yet' : 'Joined now'),
      for (final c in ops)
        Row(children: [
          Icon(Icons.laptop_mac_rounded, size: 18, color: k.green),
          const SizedBox(width: 8),
          Expanded(child: Text(c.name, style: TextStyle(color: k.text))),
          DropdownButton<String>(
            value: OperatorLanes.names.containsKey(c.lane) ? c.lane : 'all',
            dropdownColor: k.panel,
            items: [for (final e in OperatorLanes.names.entries) DropdownMenuItem(value: e.key, child: Text(e.value, style: TextStyle(color: k.text, fontSize: 13)))],
            onChanged: (v) => p.setOperatorLane(c, v ?? 'all'),
          ),
          IconButton(tooltip: 'Remove', icon: Icon(Icons.close_rounded, color: k.red, size: 18), onPressed: () => p.removeOperator(c)),
        ]),
      const Divider(height: 28),
      head('Or join another laptop'),
      Text('Use this when another laptop drives the screens and you help with one part.', style: TextStyle(color: k.muted, fontSize: 12)),
      const SizedBox(height: 8),
      if (Get.isRegistered<PresenterCloud>() && PresenterCloud.to.nearby.isNotEmpty) ...[
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final f in PresenterCloud.to.nearby)
            ActionChip(
              avatar: Icon(Icons.laptop_mac_rounded, size: 16, color: k.green),
              label: Text('${f.name} · ${f.host}'),
              onPressed: () => setState(() => _host.text = f.address),
            ),
        ]),
        const SizedBox(height: 8),
      ],
      Row(children: [
        Expanded(flex: 3, child: TextField(controller: _host, decoration: InputDecoration(isDense: true, labelText: 'Main laptop address', hintText: '192.168.1.20 (port ${AppConfig.port})'))),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: TextField(controller: _pin, decoration: const InputDecoration(isDense: true, labelText: 'Its PIN'))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: _name, decoration: const InputDecoration(isDense: true, labelText: 'Your name', hintText: 'Tolu · Lyrics'))),
        const SizedBox(width: 8),
        DropdownButton<String>(
          value: _lane,
          dropdownColor: k.panel,
          items: [for (final e in OperatorLanes.names.entries) DropdownMenuItem(value: e.key, child: Text(e.value, style: TextStyle(color: k.text, fontSize: 13)))],
          onChanged: (v) => setState(() => _lane = v ?? 'all'),
        ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        FilledButton.icon(
          onPressed: _joining ? null : _join,
          icon: _joining ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.link_rounded),
          label: const Text('Join'),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(link.status.value, style: TextStyle(color: k.muted, fontSize: 12))),
      ]),
    ];
  }
}
