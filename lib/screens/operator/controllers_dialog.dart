import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/hardware_control.dart';
import '../../services/osc_control.dart';
import '../../widgets/cockpit_widgets.dart';
import 'captions_dialog.dart' show hubUrl;
import 'feature_kit.dart';

/// Hardware control: clickers and keys, Stream Deck / Companion, MIDI pads and game controllers.
class ControllersDialog extends StatefulWidget {
  const ControllersDialog({super.key});

  static const color = Color(0xFF0EA5A4);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const ControllersDialog());

  @override
  State<ControllersDialog> createState() => _ControllersDialogState();
}

class _ControllersDialogState extends State<ControllersDialog> {
  String _tab = 'keys';

  bool _onKey(KeyEvent e) => HardwareControl.to.learning.value.isNotEmpty && HardwareControl.to.handleKey(e);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    HardwareControl.to.learning.value = '';
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final h = HardwareControl.to;
    const color = ControllersDialog.color;
    final pin = Presenter.to.pin.value;
    return FeatureDialog(
      icon: CupertinoIcons.slider_horizontal_3,
      title: 'Controllers',
      subtitle: 'Presentation clickers, Stream Deck, MIDI pads, foot pedals and OSC',
      color: color,
      width: 720,
      child: Obx(() {
        h.keys.length;
        final learning = h.learning.value;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            for (final (id, name, icon) in const [
              ('keys', 'Clickers and keys', CupertinoIcons.keyboard),
              ('deck', 'Stream Deck', CupertinoIcons.square_grid_3x2),
              ('midi', 'MIDI and game pads', CupertinoIcons.music_note_list),
              ('osc', 'OSC', CupertinoIcons.antenna_radiowaves_left_right),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SoftChip(icon: icon, label: name, selected: _tab == id, color: color, height: 32, onTap: () => setState(() => _tab = id)),
              ),
            const Spacer(),
            if (h.last.value.isNotEmpty) Annunciator(h.last.value, color: k.green),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            height: 430,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: switch (_tab) {
                'deck' => _deck(k, pin),
                'midi' => _midi(k),
                'osc' => const _OscTab(key: ValueKey('osc')),
                _ => _keys(k, h, learning),
              },
            ),
          ),
        ]);
      }),
    );
  }

  Widget _keys(Cockpit k, HardwareControl h, String learning) => ListView(key: const ValueKey('keys'), children: [
        Text('Clickers already work: their buttons send Page Down / Page Up (next, previous) and often B or “.” (black). '
            'Give any key or clicker button another job: press Learn, then the button.',
            style: TextStyle(color: k.muted, fontSize: 12.5)),
        const SizedBox(height: 6),
        for (final a in HardwareControl.actions)
          Container(
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: learning == a.id ? ControllersDialog.color.withValues(alpha: 0.15) : k.chip,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: learning == a.id ? ControllersDialog.color : k.edge),
            ),
            child: Row(children: [
              Expanded(child: Text(a.label, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13))),
              Wrap(spacing: 4, children: [
                for (final id in h.keys[a.id] ?? const <int>[])
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
                    child: Text(HardwareControl.keyName(id), style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
              ]),
              const SizedBox(width: 8),
              CButton(learning == a.id ? 'Press a key…' : 'Learn', height: 30, color: ControllersDialog.color, filled: learning == a.id, onPressed: () => h.learn(a.id)),
              if ((h.keys[a.id] ?? const []).isNotEmpty)
                IconButton(tooltip: 'Forget these keys', icon: Icon(CupertinoIcons.xmark_circle, size: 18, color: k.muted), onPressed: () => h.clearKeys(a.id)),
            ]),
          ),
      ]);

  Widget _deck(Cockpit k, String pin) => ListView(key: const ValueKey('deck'), children: [
        Text('Each button opens a web address. In Stream Deck use a “Website” or “API Ninja” action (set it to open in the background), '
            'in Bitfocus Companion a “Generic HTTP” GET. From this laptop no PIN is needed; from another computer add the PIN.',
            style: TextStyle(color: k.muted, fontSize: 12.5)),
        const SizedBox(height: 6),
        for (final a in HardwareControl.actions) LinkRow(a.label, hubUrl('/api/cmd/${a.id}?pin=$pin'), color: ControllersDialog.color),
        LinkRow('Put schedule item 3 live', hubUrl('/api/cmd/item?index=3&pin=$pin'), color: k.brand),
        LinkRow('Go to slide 2 of what is live', hubUrl('/api/cmd/goto?index=2&pin=$pin'), color: k.brand),
        LinkRow('Button feedback (what is live, black, logo…)', hubUrl('/api/state'), color: k.accent, hint: 'JSON for Companion variables'),
      ]);

  Widget _midi(Cockpit k) => ListView(key: const ValueKey('midi'), children: [
        Text('MIDI pads, keyboards, foot controllers (USB or Bluetooth) and game controllers work through a page in Chrome or Edge, '
            'which can read them. Open it on this laptop (or any computer on the church network), press Learn beside an action, then the pad.',
            style: TextStyle(color: k.muted, fontSize: 12.5)),
        const SizedBox(height: 8),
        LinkRow('Controllers page', hubUrl('/controllers'), color: ControllersDialog.color),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: CButton('Open in the browser', icon: CupertinoIcons.globe, color: ControllersDialog.color, filled: true, height: 36, onPressed: () {
            final url = 'http://localhost:${Presenter.to.hubPort}/controllers';
            if (Platform.isMacOS) {
              Process.run('open', ['-a', 'Google Chrome', url]).then((r) {
                if (r.exitCode != 0) Process.run('open', [url]);
              });
            } else if (Platform.isWindows) {
              Process.run('cmd', ['/c', 'start', 'msedge', url]);
            } else {
              Process.run('xdg-open', [url]);
            }
          }),
        ),
        FSection('Works with', color: k.accent),
        for (final t in const [
          'Akai APC / MPD / LPD, Novation Launchpad, Korg nanoKONTROL and other pads (notes, CC and program change)',
          'Foot pedals such as the PG Music / iRig BlueBoard, AirTurn (in MIDI mode)',
          'Keyboards and the band’s MIDI from the sound desk',
          'Xbox, PlayStation and Bluetooth game controllers',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(children: [
              const Icon(CupertinoIcons.checkmark_seal_fill, size: 14, color: ControllersDialog.color),
              const SizedBox(width: 6),
              Expanded(child: Text(t, style: TextStyle(color: k.text, fontSize: 12.5))),
            ]),
          ),
      ]);
}

/// OSC: lighting and sound desks, TouchOSC, QLab and Companion drive SoleXpro, and hear what is live.
class _OscTab extends StatefulWidget {
  const _OscTab({super.key});

  @override
  State<_OscTab> createState() => _OscTabState();
}

class _OscTabState extends State<_OscTab> {
  final o = OscControl.to;
  late final _port = TextEditingController(text: '${o.port.value}');
  late final _allow = TextEditingController(text: o.allowFrom.value);
  late final _fbHost = TextEditingController(text: o.feedbackHost.value);
  late final _fbPort = TextEditingController(text: '${o.feedbackPort.value}');
  final _testAddr = TextEditingController(text: '/eos/cue/1/fire');
  final _testArgs = TextEditingController();
  List<String> _ips = const [];
  String _testResult = '';

  @override
  void initState() {
    super.initState();
    NetworkInterface.list(type: InternetAddressType.IPv4).then((list) {
      if (!mounted) return;
      setState(() => _ips = [for (final n in list) for (final a in n.addresses) if (!a.isLoopback) a.address]);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in [_port, _allow, _fbHost, _fbPort, _testAddr, _testArgs]) {
      c.dispose();
    }
    super.dispose();
  }

  void _saveFeedback() {
    o.feedbackHost.value = _fbHost.text.trim();
    o.feedbackPort.value = (int.tryParse(_fbPort.text.trim()) ?? 9030).clamp(1, 65535);
    o.save();
    o.resendFeedback();
  }

  bool get _mayChange => Presenter.to.may('screens.setup', 'setting up OSC');

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const color = ControllersDialog.color;
    Widget field(TextEditingController c, String label, {String? hint, double? width, VoidCallback? done}) {
      final f = TextField(
        controller: c,
        decoration: InputDecoration(isDense: true, labelText: label, hintText: hint),
        onSubmitted: (_) => done?.call(),
        onTapOutside: (_) => done?.call(),
      );
      return width == null ? Expanded(child: f) : SizedBox(width: width, child: f);
    }

    return Obx(() => ListView(children: [
          Text('Open Sound Control lets lighting and sound desks, TouchOSC, QLab and Bitfocus Companion press SoleXpro’s buttons, '
              'and hear what is live. Cues can send OSC too (the “Send OSC” step), so one cue changes the slides and the lights together.',
              style: TextStyle(color: k.muted, fontSize: 12.5)),
          const SizedBox(height: 8),
          Row(children: [
            Switch(
              value: o.enabled.value,
              onChanged: (v) {
                if (_mayChange) o.setEnabled(v);
              },
            ),
            const SizedBox(width: 6),
            Expanded(child: Text(o.status.value, style: TextStyle(color: o.status.value.startsWith('Listening') ? k.green : k.muted, fontSize: 13, fontWeight: FontWeight.w600))),
            field(_port, 'Port', width: 90, done: () {
              final p = int.tryParse(_port.text.trim());
              if (p != null && p != o.port.value && _mayChange) o.setPort(p);
            }),
          ]),
          if (_ips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SelectableText('Send to: ${_ips.map((ip) => '$ip : ${o.port.value}').join('   or   ')}', style: TextStyle(color: k.text, fontSize: 12.5)),
            ),
          const SizedBox(height: 8),
          Row(children: [
            field(_allow, 'Only accept from (optional)', hint: '192.168.1.40, 192.168.1.41', done: () {
              o.allowFrom.value = _allow.text.trim();
              o.save();
            }),
          ]),
          Text('Empty: any device on the church network. Devices on the internet are never accepted.', style: TextStyle(color: k.muted, fontSize: 11.5)),
          FSection('Tell a desk what is live', color: k.accent),
          Row(children: [
            field(_fbHost, 'Send feedback to', hint: '192.168.1.40 (empty: off)', done: _saveFeedback),
            const SizedBox(width: 8),
            field(_fbPort, 'Port', width: 90, done: _saveFeedback),
          ]),
          Text('Sends /xpro/live (title), /xpro/slide, /xpro/slides, /xpro/black, /xpro/logo and /xpro/clear when they change.', style: TextStyle(color: k.muted, fontSize: 11.5)),
          FSection('Try sending', color: k.accent),
          Row(children: [
            field(_testAddr, 'Address', hint: '/eos/cue/1/fire'),
            const SizedBox(width: 8),
            field(_testArgs, 'Values (optional)', hint: '1  or  "text"', width: 140),
            const SizedBox(width: 8),
            CButton('Send', height: 32, color: color, onPressed: () async {
              final host = _fbHost.text.trim();
              final port = int.tryParse(_fbPort.text.trim()) ?? 0;
              if (host.isEmpty) {
                setState(() => _testResult = 'Fill in “Send feedback to” first: tests go to that address.');
                return;
              }
              final ok = await o.send(host, port, _testAddr.text.trim(), OscControl.parseArgs(_testArgs.text));
              if (mounted) setState(() => _testResult = ok ? 'Sent to $host:$port' : 'Could not send to $host:$port');
            }),
          ]),
          if (_testResult.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_testResult, style: TextStyle(color: k.muted, fontSize: 12))),
          FSection('SoleXpro understands', color: k.accent),
          for (final (addr, what) in const [
            ('/xpro/next   /xpro/prev', 'next and previous slide'),
            ('/xpro/black   /xpro/logo   /xpro/clear', 'and every action in Clickers and keys, by the id in its Stream Deck link'),
            ('/xpro/item 3', 'schedule item 3 live'),
            ('/xpro/slide 2', 'slide 2 of what is live'),
            ('/xpro/cue "Sermon"   /xpro/cue 2', 'a cue by name, or its number in the Cues panel'),
            ('/xpro/message "Text"', 'a message on the screen'),
            ('/xpro/ping', 'answers /xpro/pong'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 290, child: SelectableText(addr, style: TextStyle(color: k.text, fontSize: 12.5, fontFamily: 'Menlo'))),
                Expanded(child: Text(what, style: TextStyle(color: k.muted, fontSize: 12.5))),
              ]),
            ),
          Text('Buttons that send 1 when pressed and 0 when let go work as they are: the 0 is ignored.', style: TextStyle(color: k.muted, fontSize: 11.5)),
          if (o.recent.isNotEmpty) ...[
            FSection('Last received', color: k.accent),
            for (final r in o.recent) Text(r, style: TextStyle(color: k.text, fontSize: 12, fontFamily: 'Menlo')),
          ],
        ]));
  }
}
