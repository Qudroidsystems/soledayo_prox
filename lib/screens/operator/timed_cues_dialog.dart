import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/cue_macros.dart';
import '../../services/timed_cues.dart';
import 'feature_kit.dart';

/// Cues › Timed: cues that run by themselves at a time of day, on chosen days.
class TimedCuesDialog extends StatelessWidget {
  const TimedCuesDialog({super.key});

  static const color = Color(0xFFE0A100);

  static Future<void> open(BuildContext context) async {
    if (!Presenter.to.may('cues.edit', 'setting timed cues')) return;
    await FeatureDialog.open(context, const TimedCuesDialog());
  }

  Future<void> _pickTime(BuildContext context, TimedCue t) async {
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay(hour: t.hour, minute: t.minute));
    if (picked == null) return;
    t
      ..hour = picked.hour
      ..minute = picked.minute
      ..lastRun = '';
    TimedCues.to.changed();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final tc = TimedCues.to;
    final cues = CueMacros.to.cues;
    return FeatureDialog(
      icon: CupertinoIcons.clock_fill,
      title: 'Timed cues',
      subtitle: 'Cues that run by themselves at a time of day',
      color: color,
      width: 720,
      child: Obx(() {
        final items = tc.items.toList();
        final next = tc.next.value;
        final nextAt = tc.nextAt.value;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('For example: 9:55 start the pre-service loop and walk-in music, 9:59 the countdown, 10:00 the welcome. '
              'A card shows a minute before, with Skip. They run on this laptop only while SoleXpro is open.',
              style: TextStyle(color: k.muted, fontSize: 12.5)),
          const SizedBox(height: 8),
          Row(children: [
            Switch(value: !tc.pausedToday, onChanged: (v) => tc.pauseToday(!v)),
            Expanded(
              child: Text(
                tc.pausedToday
                    ? 'Off for today: nothing runs until tomorrow.'
                    : next == null || nextAt == null
                        ? 'On'
                        : 'On · next: ${next.time}${_dayWord(nextAt)} · ${tc.cueOf(next)?.name ?? ''}',
                style: TextStyle(color: tc.pausedToday ? k.amber : k.text, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          if (cues.isEmpty)
            Text('Make a cue first (Cues panel › New cue), then come back to give it a time.', style: TextStyle(color: k.amber, fontSize: 12.5)),
          for (final t in items)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(9), border: Border.all(color: k.edge)),
              child: Row(children: [
                Switch(
                  value: t.on,
                  onChanged: (v) {
                    t.on = v;
                    tc.changed();
                  },
                ),
                TextButton(
                  onPressed: () => _pickTime(context, t),
                  child: Text(t.time, style: TextStyle(color: k.text, fontSize: 18, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: DropdownButton<String>(
                    value: cues.any((c) => c.id == t.cueId) ? t.cueId : null,
                    hint: Text('Choose a cue', style: TextStyle(color: k.amber)),
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: k.panel,
                    style: TextStyle(color: k.text, fontSize: 13),
                    items: [for (final c in cues) DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) {
                      if (v == null) return;
                      t.cueId = v;
                      tc.changed();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                for (var d = 1; d <= 7; d++)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        if (!t.days.remove(d)) t.days.add(d);
                        tc.changed();
                      },
                      child: Container(
                        width: 26,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          color: t.days.contains(d) ? color.withValues(alpha: 0.85) : Colors.transparent,
                          border: Border.all(color: t.days.contains(d) ? color : k.edge),
                        ),
                        child: Text(TimedCue.dayNames[d - 1].substring(0, 2),
                            style: TextStyle(color: t.days.contains(d) ? Colors.black : k.muted, fontSize: 10.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                IconButton(tooltip: 'Run now', onPressed: () => tc.runNow(t), icon: Icon(Icons.play_arrow_rounded, size: 18, color: k.muted)),
                IconButton(tooltip: 'Delete', onPressed: () => tc.remove(t), icon: Icon(Icons.delete_outline_rounded, size: 18, color: k.muted)),
              ]),
            ),
          if (items.isNotEmpty) Text('No days picked: every day.', style: TextStyle(color: k.muted, fontSize: 11.5)),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: cues.isEmpty
                  ? null
                  : () {
                      final last = items.isEmpty ? null : items.last;
                      final mins = last == null ? 9 * 60 + 55 : (last.hour * 60 + last.minute + 1) % (24 * 60);
                      tc.add(TimedCue(
                        id: 't${DateTime.now().microsecondsSinceEpoch}',
                        cueId: cues.first.id,
                        hour: mins ~/ 60,
                        minute: mins % 60,
                        days: last == null ? {7} : {...last.days},
                      ));
                    },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add a time'),
            ),
          ),
        ]);
      }),
    );
  }

  static String _dayWord(DateTime at) {
    final now = DateTime.now();
    final days = DateTime(at.year, at.month, at.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    if (days == 0) return ' today';
    if (days == 1) return ' tomorrow';
    return ' ${TimedCue.dayNames[at.weekday - 1]}';
  }
}
