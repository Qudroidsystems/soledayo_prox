import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/card_painter.dart';
import '../../services/giving.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'church_kit.dart';

/// The giving slide: a payment link as a QR code and the church's bank details, in the church colours.
class GivingDialog extends StatefulWidget {
  const GivingDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const GivingDialog());

  @override
  State<GivingDialog> createState() => _GivingDialogState();
}

class _GivingDialogState extends State<GivingDialog> {
  final g = Giving.to;
  late final _title = TextEditingController(text: g.title.value);
  late final _msg = TextEditingController(text: g.message.value);
  late final _link = TextEditingController(text: g.link.value);
  late final _cap = TextEditingController(text: g.qrCaption.value);
  late final _verse = TextEditingController(text: g.verse.value);
  late final List<List<TextEditingController>> _acc = [for (final a in g.accounts) _ctl(a)];
  bool _busy = false;

  List<TextEditingController> _ctl(GivingAccount a) => [
        TextEditingController(text: a.label),
        TextEditingController(text: a.bank),
        TextEditingController(text: a.name),
        TextEditingController(text: a.number),
        TextEditingController(text: a.sortCode),
      ];

  @override
  void dispose() {
    for (final c in [_title, _msg, _link, _cap, _verse, for (final l in _acc) ...l]) {
      c.dispose();
    }
    super.dispose();
  }

  void _sync() {
    g.title.value = _title.text;
    g.message.value = _msg.text;
    g.link.value = _link.text.trim();
    g.qrCaption.value = _cap.text;
    g.verse.value = _verse.text;
    g.accounts.assignAll([
      for (final l in _acc) GivingAccount(label: l[0].text, bank: l[1].text, name: l[2].text, number: l[3].text, sortCode: l[4].text),
    ]);
    g.save();
    setState(() {});
  }

  Future<void> _show(bool live) async {
    _sync();
    setState(() => _busy = true);
    final err = await g.show(live: live);
    if (!mounted) return;
    setState(() => _busy = false);
    Presenter.to.say(err ?? (live ? 'Giving slide is on the screens' : 'Giving slide is in preview'));
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return ChurchDialog(
      icon: CupertinoIcons.qrcode,
      color: ChurchColors.giving,
      title: 'Giving slide',
      subtitle: 'A QR code for giving online and the bank details, ready for the offering',
      width: 940,
      actions: [
        CButton('Add to the service', icon: CupertinoIcons.text_badge_plus, onPressed: _busy
            ? null
            : () async {
                _sync();
                await g.addToSchedule();
                Presenter.to.say('Giving slide added to the service');
              }),
        CButton('Preview', icon: CupertinoIcons.eye, onPressed: _busy ? null : () => _show(false)),
        CButton('Show on the screens', icon: CupertinoIcons.play_fill, filled: true, color: ChurchColors.giving, onPressed: _busy ? null : () => _show(true)),
      ],
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ChurchField(controller: _title, label: 'Title', hint: 'Give to God\'s work', onChanged: (_) => _sync()),
            const SizedBox(height: 8),
            ChurchField(controller: _msg, label: 'Words', lines: 2, onChanged: (_) => _sync()),
            const ChurchHead('Online giving (QR code)'),
            ChurchField(controller: _link, label: 'Payment link', hint: 'https://paystack.com/pay/your-church · https://flutterwave.com/pay/…', onChanged: (_) => _sync()),
            const SizedBox(height: 8),
            ChurchField(controller: _cap, label: 'Under the code', hint: 'Scan to give', onChanged: (_) => _sync()),
            ChurchHead('Bank accounts', trailing: _acc.length < 2
                ? TextButton.icon(
                    onPressed: () {
                      _acc.add(_ctl(GivingAccount(label: 'Building fund')));
                      _sync();
                    },
                    icon: const Icon(CupertinoIcons.add, size: 15, color: ChurchColors.giving),
                    label: const Text('Another account', style: TextStyle(color: ChurchColors.giving)),
                  )
                : null),
            for (var i = 0; i < _acc.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ChurchCard(
                  color: ChurchColors.giving,
                  padding: const EdgeInsets.all(10),
                  child: Column(children: [
                    Row(children: [
                      Expanded(child: ChurchField(controller: _acc[i][0], label: 'For', hint: 'Tithes & offering', onChanged: (_) => _sync())),
                      const SizedBox(width: 8),
                      Expanded(child: ChurchField(controller: _acc[i][1], label: 'Bank', hint: 'GTBank', onChanged: (_) => _sync())),
                      if (_acc.length > 1)
                        IconButton(
                          onPressed: () {
                            _acc.removeAt(i);
                            _sync();
                          },
                          icon: Icon(CupertinoIcons.trash, size: 15, color: k.muted),
                        ),
                    ]),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(flex: 3, child: ChurchField(controller: _acc[i][2], label: 'Name', hint: 'The Expression Church', onChanged: (_) => _sync())),
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: ChurchField(controller: _acc[i][3], label: 'Number', hint: '0123456789', onChanged: (_) => _sync())),
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: ChurchField(controller: _acc[i][4], label: 'SWIFT', hint: 'optional', onChanged: (_) => _sync())),
                    ]),
                  ]),
                ),
              ),
            ChurchField(controller: _verse, label: 'Bottom line (a verse or a thank-you)', onChanged: (_) => _sync()),
          ]),
        ),
        const SizedBox(width: 18),
        SizedBox(
          width: 420,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CLabel('Preview', size: 11),
            const SizedBox(height: 6),
            Obx(() {
              g.scheme.value;
              return CardPreview(spec: g.spec(), width: 420);
            }),
            const SizedBox(height: 12),
            const CLabel('Colours', size: 11),
            const SizedBox(height: 6),
            Obx(() => Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var i = 0; i < CardScheme.all.length; i++)
                    Tooltip(
                      message: CardScheme.all[i].name,
                      child: GestureDetector(
                        onTap: () {
                          g.scheme.value = i;
                          g.save();
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: [CardScheme.all[i].from, CardScheme.all[i].to, CardScheme.all[i].glow]),
                            border: Border.all(color: g.scheme.value == i ? k.text : Colors.transparent, width: 2.5),
                          ),
                        ),
                      ),
                    ),
                ])),
            const SizedBox(height: 12),
            Text(
              'The slide is one picture, so it looks the same on the main screen, the rooms, the livestream and NDI. '
              'Check the account number on the preview before the service.',
              style: TextStyle(color: k.muted, fontSize: 12),
            ),
          ]),
        ),
      ]),
    );
  }
}
