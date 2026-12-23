import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/preflight.dart';
import '../../widgets/cockpit_widgets.dart';
import 'feature_kit.dart';

/// Tools › Ready for service?: a green, amber or red light for everything that can go wrong at 10:05,
/// each with a button that fixes it where SoleXpro can.
class PreflightDialog extends StatefulWidget {
  const PreflightDialog({super.key});

  static const color = Color(0xFF1DB37A);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const PreflightDialog());

  @override
  State<PreflightDialog> createState() => _PreflightDialogState();
}

class _PreflightDialogState extends State<PreflightDialog> {
  final f = Preflight.to;

  @override
  void initState() {
    super.initState();
    f.runAll();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Color colorOf(CheckState s) => switch (s) {
          CheckState.ok => k.green,
          CheckState.warn => k.amber,
          CheckState.fail => const Color(0xFFE5484D),
          CheckState.info => k.muted,
          CheckState.checking => k.muted,
        };
    IconData iconOf(CheckState s) => switch (s) {
          CheckState.ok => CupertinoIcons.checkmark_circle_fill,
          CheckState.warn => CupertinoIcons.exclamationmark_triangle_fill,
          CheckState.fail => CupertinoIcons.xmark_octagon_fill,
          CheckState.info => CupertinoIcons.info_circle,
          CheckState.checking => CupertinoIcons.hourglass,
        };

    return FeatureDialog(
      icon: CupertinoIcons.checkmark_shield_fill,
      title: 'Ready for service?',
      subtitle: 'Screens, schedule, media, microphone, internet, licence, power and space',
      color: PreflightDialog.color,
      width: 760,
      child: Obx(() {
        final busy = f.running.value;
        final overall = f.overall;
        final list = [for (final id in Preflight.order) ?f.results[id]];
        final fails = list.where((r) => r.state == CheckState.fail).length;
        final warns = list.where((r) => r.state == CheckState.warn).length;
        final headline = busy
            ? 'Checking… (listening to the microphone for 3 seconds)'
            : switch (overall) {
                CheckState.fail => '$fails thing${fails == 1 ? '' : 's'} to fix before the service${warns > 0 ? ', $warns to look at' : ''}',
                CheckState.warn => 'Nearly ready: $warns thing${warns == 1 ? '' : 's'} to look at',
                _ => 'Ready for service',
              };
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: (busy ? k.muted : colorOf(overall)).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: (busy ? k.muted : colorOf(overall)).withValues(alpha: 0.5)),
            ),
            child: Row(children: [
              if (busy)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(iconOf(overall), color: colorOf(overall), size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(headline, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14))),
              CButton('Check again', icon: CupertinoIcons.arrow_clockwise, height: 30, color: PreflightDialog.color, onPressed: busy ? null : f.runAll),
            ]),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 440,
            child: ListView(children: [
              for (final r in list)
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(9), border: Border.all(color: k.edge)),
                  child: Row(children: [
                    Icon(iconOf(r.state), size: 18, color: colorOf(r.state)),
                    const SizedBox(width: 10),
                    SizedBox(width: 170, child: Text(r.title, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13))),
                    Expanded(child: Text(r.detail, style: TextStyle(color: r.state == CheckState.info || r.state == CheckState.ok ? k.muted : k.text, fontSize: 12.5))),
                    if (r.fix != null && r.fixLabel.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      CButton(r.fixLabel, height: 28, color: colorOf(r.state == CheckState.info ? CheckState.ok : r.state), onPressed: () async {
                        await r.fix!();
                        await Future<void>.delayed(const Duration(seconds: 2));
                        if (mounted && !f.running.value) f.runAll();
                      }),
                    ],
                  ]),
                ),
            ]),
          ),
          if (f.checkedAt.value != null && !busy)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Checked at ${f.checkedAt.value!.hour.toString().padLeft(2, '0')}:${f.checkedAt.value!.minute.toString().padLeft(2, '0')}. '
                'Best done 20–30 minutes before the service, with the sound desk on.',
                style: TextStyle(color: k.muted, fontSize: 11.5),
              ),
            ),
        ]);
      }),
    );
  }
}
