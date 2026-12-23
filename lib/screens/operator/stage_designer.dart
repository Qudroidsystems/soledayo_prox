import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/models.dart';
import '../../data/stage_layout.dart';
import '../../widgets/motion.dart';
import '../../widgets/stage_view.dart';

/// Stage Display designer: choose what the pulpit and band screen shows and how, with a live copy
/// of the stage screen beside the settings. Changes go to the stage window at once.
class StageDesigner extends StatefulWidget {
  const StageDesigner({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const StageDesigner());

  @override
  State<StageDesigner> createState() => _StageDesignerState();
}

class _StageDesignerState extends State<StageDesigner> {
  final p = Presenter.to;

  StageLayout get g => p.stageLayout.value;
  void _set(StageLayout l) => setState(() => p.setStageLayout(l));

  static const _backgrounds = [0xFF000000, 0xFF0B1020, 0xFF101418, 0xFF1A0E0E, 0xFF0E1A12];

  /// What the preview shows when nothing is live yet.
  LiveState _sample(LiveState l) => l.text.isNotEmpty || l.hasMedia
      ? l
      : l.copyWith(
          text: 'Amazing grace, how sweet the sound\nThat saved a wretch like me',
          group: 'Verse 1',
          nextText: 'I once was lost, but now am found\nWas blind, but now I see',
          nextGroup: 'Verse 1',
          itemTitle: 'Amazing Grace',
          stageMessage: l.stageMessage.isEmpty ? 'Five minutes left' : l.stageMessage,
        );

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);

    Widget check(String label, bool v, StageLayout Function(bool) f) => CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: v,
          title: Text(label, style: TextStyle(color: k.text, fontSize: 13)),
          onChanged: (b) => _set(f(b ?? false)),
        );

    Widget slider(String label, double v, StageLayout Function(double) f) => Row(children: [
          SizedBox(width: 110, child: Text(label, style: TextStyle(color: k.muted, fontSize: 12))),
          Expanded(child: Slider(value: v.clamp(0.6, 1.6), min: 0.6, max: 1.6, divisions: 10, label: '${(v * 100).round()}%', onChanged: (x) => _set(f(x)))),
        ]);

    Widget head(String t) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 4),
          child: Text(t.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
        );

    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.speaker_notes_outlined, color: k.cyan),
        const SizedBox(width: 10),
        Text('Stage display', style: TextStyle(color: k.text)),
        const Spacer(),
        TextButton(onPressed: () => _set(StageLayout.preset(g.arrangement)), child: const Text('Reset')),
      ]),
      content: SizedBox(
        width: 1040,
        height: 560,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                head('Arrangement'),
                RadioGroup<String>(
                  groupValue: g.arrangement,
                  onChanged: (a) => _set(StageLayout.preset(a ?? 'classic').copyWith(background: g.background, clock24: g.clock24)),
                  child: Column(children: [
                    for (final e in StageLayout.arrangements.entries)
                      RadioListTile<String>(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: e.key,
                        title: Text(e.value, style: TextStyle(color: k.text, fontSize: 13)),
                      ),
                  ]),
                ),
                head('Show'),
                check('Now (the slide on the screen)', g.showNow, (b) => g.copyWith(showNow: b)),
                check('Next slide', g.showNext, (b) => g.copyWith(showNext: b)),
                check('Clock', g.showClock, (b) => g.copyWith(showClock: b)),
                check('Timer / countdown', g.showTimer, (b) => g.copyWith(showTimer: b)),
                check('Messages from the operator', g.showMessage, (b) => g.copyWith(showMessage: b)),
                check('Song or passage title', g.showTitle, (b) => g.copyWith(showTitle: b)),
                check('Verse / chorus labels', g.showGroup, (b) => g.copyWith(showGroup: b)),
                check('Small copy of the screen', g.showScreen, (b) => g.copyWith(showScreen: b)),
                head('Words'),
                slider('Now size', g.nowSize, (x) => g.copyWith(nowSize: x)),
                slider('Next size', g.nextSize, (x) => g.copyWith(nextSize: x)),
                check('Capital letters', g.uppercase, (b) => g.copyWith(uppercase: b)),
                check('24-hour clock', g.clock24, (b) => g.copyWith(clock24: b)),
                check('Flash new messages', g.flashMessage, (b) => g.copyWith(flashMessage: b)),
                head('Background'),
                Wrap(spacing: 8, children: [
                  for (final c in _backgrounds)
                    InkWell(
                      onTap: () => _set(g.copyWith(background: c)),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: g.background == c ? k.cyan : k.line, width: 2)),
                      ),
                    ),
                ]),
              ]),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('The stage screen now', style: TextStyle(color: k.muted, fontSize: 12)),
              const SizedBox(height: 8),
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Obx(() => StageView(state: _sample(p.liveState), layout: p.stageLayout.value, preview: true)),
                ),
              ),
              const SizedBox(height: 10),
              Text('Open the stage window from Outputs › Stage display. Changes show there at once.', style: TextStyle(color: k.muted, fontSize: 12)),
            ]),
          ),
        ]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}
