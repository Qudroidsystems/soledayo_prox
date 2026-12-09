import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../core/storage.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/countdown_text.dart';

/// The timer on the stage display (and optionally the main screen): followed from SOLEDAYO X,
/// or SoleXpro's own countdown ("Service starts in 5:00").
class TimerDialog extends StatefulWidget {
  const TimerDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const TimerDialog());

  @override
  State<TimerDialog> createState() => _TimerDialogState();
}

class _TimerDialogState extends State<TimerDialog> {
  final _label = TextEditingController(text: Presenter.to.countdownLabel.value);
  final _minutes = TextEditingController(text: '5');
  final _host = TextEditingController(text: Store.timerHost);
  final _pin = TextEditingController(text: Store.timerPin);

  @override
  void dispose() {
    _label.dispose();
    _minutes.dispose();
    _host.dispose();
    _pin.dispose();
    super.dispose();
  }

  /// Shows the schedule with a length for each item; the operator adjusts, then sends it.
  Future<void> _rundown(BuildContext context) async {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final rows = [for (final it in p.schedule) (it.title, TextEditingController(text: '${p.estimateMinutes(it)}'))];
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        scrollable: true,
        title: Text('Rundown for SOLEDAYO X', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Minutes for each item — guessed from its slides; change any. This replaces the rundown in SOLEDAYO X.',
                style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(height: 10),
            for (var i = 0; i < rows.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(width: 26, child: Text('${i + 1}', style: AppFonts.readout(k.muted, size: 12))),
                  Expanded(child: Text(rows[i].$1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
                  SizedBox(
                    width: 70,
                    child: TextField(
                      controller: rows[i].$2,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.right,
                      style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w500),
                      decoration: const InputDecoration(isDense: true, suffixText: 'min'),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send')),
        ],
      ),
    );
    if (ok == true) {
      p.sendRundownToTimer([for (final r in rows) (r.$1, (int.tryParse(r.$2.text.trim()) ?? 5).clamp(1, 240))]);
    }
    for (final r in rows) {
      r.$2.dispose();
    }
  }

  void _start(int minutes) => Presenter.to.startCountdown(Duration(minutes: minutes), label: _label.text);

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.timer_outlined, color: k.amber),
        const SizedBox(width: 10),
        Text('Timer', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 560,
        child: Obx(() {
          p.version.value;
          final state = p.liveState;
          final link = p.timerLink;
          return SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // ---- what shows now
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(10)),
                child: state.hasTimer
                    ? Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            CLabel(state.timerSource == 'x' ? 'From SOLEDAYO X' : 'SoleXpro countdown'),
                            Text(state.timerLabel, style: TextStyle(color: k.text, fontWeight: FontWeight.w600)),
                            if (state.timerNext.isNotEmpty) Text('Next: ${state.timerNext}', style: TextStyle(color: k.muted, fontSize: 12)),
                          ]),
                        ),
                        CountdownText(state: state, normal: k.text, style: AppFonts.readout(k.text, size: 40)),
                      ])
                    : Text('No timer on the screens.', style: TextStyle(color: k.muted)),
              ),
              const SizedBox(height: 14),
              const CLabel('Show'),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in const {'auto': 'Automatic', 'x': 'SOLEDAYO X', 'prox': 'Countdown', 'off': 'No timer'}.entries)
                  ChoiceChip(label: Text(m.value), selected: p.timerMode.value == m.key, onSelected: (_) => p.setTimerMode(m.key)),
              ]),
              const SizedBox(height: 4),
              Text('Automatic: the SOLEDAYO X timer when it is running, otherwise the countdown below.', style: TextStyle(color: k.muted, fontSize: 12)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: p.timerOnMain.value,
                onChanged: p.setTimerOnMain,
                title: Text('Also show it on the main screen', style: TextStyle(color: k.text)),
                subtitle: Text('Big in the middle when no words are showing (before the service); small in the corner otherwise.',
                    style: TextStyle(color: k.muted, fontSize: 12)),
              ),
              const Divider(),

              // ---- SOLEDAYO X
              Row(children: [
                const Expanded(child: CLabel('SOLEDAYO X')),
                Annunciator(
                  link.connected ? (link.canControl ? 'Connected · control' : 'Connected · watch only') : 'Looking…',
                  color: link.connected ? (link.canControl ? k.green : k.amber) : k.muted,
                  dim: !link.connected,
                  blink: !link.connected,
                ),
              ]),
              if (link.connectedTo != null && link.connected)
                Text('On ${link.connectedTo}', style: TextStyle(color: k.muted, fontSize: 12)),
              if (link.found.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  Text('Found on the network:', style: TextStyle(color: k.muted, fontSize: 12)),
                  for (final f in link.found.values)
                    ActionChip(
                      avatar: Icon(Icons.timer_outlined, size: 16, color: k.amber),
                      label: Text(f.label),
                      onPressed: () {
                        _host.text = f.host;
                        p.setTimerHost(f.host, pin: _pin.text);
                      },
                    ),
                ]),
              ],
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _host,
                    style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w500),
                    decoration: const InputDecoration(isDense: true, labelText: 'Computer', hintText: 'empty = find it by itself'),
                    onSubmitted: (v) => p.setTimerHost(v, pin: _pin.text),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _pin,
                    style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w500),
                    decoration: const InputDecoration(isDense: true, labelText: 'Its PIN', hintText: 'other computer'),
                    onSubmitted: (v) => p.setTimerHost(_host.text, pin: v),
                  ),
                ),
                const SizedBox(width: 8),
                CButton('Connect', height: 40, onPressed: () => p.setTimerHost(_host.text, pin: _pin.text)),
              ]),
              if (link.connected && link.timer != null) ...[
                const SizedBox(height: 10),
                // ---- control the timer from here
                Wrap(spacing: 6, runSpacing: 6, children: [
                  CButton('', icon: Icons.skip_previous_rounded, height: 36, tooltip: 'Previous segment', onPressed: link.canControl ? () => p.timerCommand('prev') : null),
                  CButton(link.timer!.running ? 'Pause' : 'Start',
                      icon: link.timer!.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: k.green,
                      height: 36,
                      onPressed: link.canControl ? () => p.timerCommand('toggle') : null),
                  CButton('', icon: Icons.skip_next_rounded, height: 36, tooltip: 'Next segment', onPressed: link.canControl ? () => p.timerCommand('next') : null),
                  CButton('−1 min', height: 36, onPressed: link.canControl ? () => p.timerCommand('adjust', {'seconds': -60}) : null),
                  CButton('+1 min', height: 36, onPressed: link.canControl ? () => p.timerCommand('adjust', {'seconds': 60}) : null),
                  CButton('Reset', height: 36, onPressed: link.canControl ? () => p.timerCommand('reset') : null),
                ]),
                const SizedBox(height: 8),
                // ---- the rundown, click to jump
                Container(
                  constraints: const BoxConstraints(maxHeight: 160),
                  decoration: BoxDecoration(color: k.bezel, borderRadius: BorderRadius.circular(8)),
                  child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 4), children: [
                    for (var i = 0; i < link.timer!.segments.length; i++)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        selected: i == link.timer!.index,
                        selectedColor: k.amber,
                        leading: Text('${i + 1}', style: AppFonts.readout(k.muted, size: 12)),
                        title: Text(link.timer!.segments[i].$1, style: TextStyle(color: i == link.timer!.index ? k.amber : k.text)),
                        trailing: Text('${link.timer!.segments[i].$2} min', style: AppFonts.readout(k.muted, size: 12)),
                        onTap: link.canControl ? () => p.timerCommand('select', {'index': i}) : null,
                      ),
                  ]),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                CButton('Send SoleXpro schedule as the rundown…',
                    icon: Icons.upload_rounded, height: 36, color: k.cyan, onPressed: link.canControl && p.schedule.isNotEmpty ? () => _rundown(context) : null),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: p.timerFollow.value,
                onChanged: link.canControl ? p.setTimerFollow : null,
                title: Text('Timer follows the schedule', style: TextStyle(color: k.text)),
                subtitle: Text('When a schedule item goes live, SOLEDAYO X jumps to the same segment and starts it (send the schedule as the rundown first).',
                    style: TextStyle(color: k.muted, fontSize: 12)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: p.timerMirror.value,
                onChanged: link.canControl ? p.setTimerMirror : null,
                title: Text('Stage messages also go to the timer screen', style: TextStyle(color: k.text)),
              ),
              const Divider(),

              // ---- SoleXpro countdown
              const CLabel('Countdown'),
              const SizedBox(height: 6),
              TextField(controller: _label, style: TextStyle(color: k.text), decoration: const InputDecoration(isDense: true, labelText: 'Label', hintText: 'Service starts in')),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final m in const [1, 2, 5, 10, 15, 30]) CButton('$m min', height: 36, onPressed: () => _start(m)),
                SizedBox(
                  width: 80,
                  child: TextField(
                    controller: _minutes,
                    keyboardType: TextInputType.number,
                    style: AppFonts.readout(k.text, size: 14, weight: FontWeight.w500),
                    decoration: const InputDecoration(isDense: true, suffixText: 'min'),
                    onSubmitted: (v) => _start(int.tryParse(v) ?? 5),
                  ),
                ),
                CButton('Start', color: k.green, height: 36, onPressed: () => _start(int.tryParse(_minutes.text) ?? 5)),
              ]),
              if (p.countdownSet.value) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  CButton(p.countdownRunning.value ? 'Pause' : 'Resume', icon: p.countdownRunning.value ? Icons.pause_rounded : Icons.play_arrow_rounded, height: 36, onPressed: p.toggleCountdown),
                  CButton('+1 min', height: 36, onPressed: () => p.addCountdown(const Duration(minutes: 1))),
                  CButton('Clear', color: k.red, height: 36, onPressed: p.clearCountdown),
                ]),
              ],
            ]),
          );
        }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}
