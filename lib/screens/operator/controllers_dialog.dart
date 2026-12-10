import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/hardware_control.dart';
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
      subtitle: 'Presentation clickers, Stream Deck, MIDI pads and foot pedals',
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
