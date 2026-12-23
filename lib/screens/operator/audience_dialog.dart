import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/audience.dart';
import '../../services/file_chooser.dart';
import '../../services/follow_along.dart';
import '../../widgets/cockpit_widgets.dart';
import 'feature_kit.dart';

/// Tools › Audience: questions, prayer requests and live polls from phones following along.
/// Nothing from a phone reaches the screens until someone here chooses it.
class AudienceDialog extends StatefulWidget {
  const AudienceDialog({super.key});

  static const color = Color(0xFF8E5CF7);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const AudienceDialog());

  @override
  State<AudienceDialog> createState() => _AudienceDialogState();
}

class _AudienceDialogState extends State<AudienceDialog> {
  final a = Audience.to;
  String tab = 'question';
  final _q = TextEditingController();
  final _opts = [TextEditingController(text: 'Yes'), TextEditingController(text: 'No')];
  late final _prompt = TextEditingController(text: a.questionPrompt.value);
  String _note = '';

  @override
  void dispose() {
    _q.dispose();
    _prompt.dispose();
    for (final c in _opts) {
      c.dispose();
    }
    super.dispose();
  }

  String _ago(DateTime t) {
    final m = DateTime.now().difference(t).inMinutes;
    return m < 1 ? 'just now' : m < 60 ? '$m min ago' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const color = AudienceDialog.color;
    return FeatureDialog(
      icon: CupertinoIcons.person_3_fill,
      title: 'Audience',
      subtitle: 'Questions, prayer requests and live polls from phones',
      color: color,
      width: 760,
      child: Obx(() {
        a.votes.value;
        final notes = a.notes.toList();
        final qs = notes.where((n) => !n.isPrayer).toList();
        final prayers = notes.where((n) => n.isPrayer).toList();
        final newQ = qs.where((n) => n.status == 'new').length;
        final newP = prayers.where((n) => n.status == 'new').length;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('People take part on the follow-along page (${FollowAlong.to.url}): the QR code in Tools › Follow along. '
              '${FollowAlong.to.phones.value} phone${FollowAlong.to.phones.value == 1 ? '' : 's'} following now.',
              style: TextStyle(color: k.muted, fontSize: 12)),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'question', label: Text('Questions${newQ > 0 ? ' ($newQ new)' : ''}'), icon: const Icon(Icons.help_outline_rounded, size: 16)),
              ButtonSegment(value: 'prayer', label: Text('Prayer requests${newP > 0 ? ' ($newP new)' : ''}'), icon: const Icon(Icons.volunteer_activism_outlined, size: 16)),
              const ButtonSegment(value: 'poll', label: Text('Live poll'), icon: Icon(Icons.bar_chart_rounded, size: 16)),
            ],
            selected: {tab},
            onSelectionChanged: (v) => setState(() => tab = v.first),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 430,
            child: switch (tab) {
              'question' => _notes(k, qs, prayer: false),
              'prayer' => _notes(k, prayers, prayer: true),
              _ => _poll(k),
            },
          ),
          if (_note.isNotEmpty) Text(_note, style: TextStyle(color: k.muted, fontSize: 12)),
        ]);
      }),
    );
  }

  Widget _notes(Cockpit k, List<AudienceNote> list, {required bool prayer}) {
    final on = prayer ? a.prayerOn.value : a.questionsOn.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Switch(value: on, onChanged: (v) => prayer ? a.setPrayer(v) : a.setQuestions(v)),
        Expanded(
          child: Text(
            prayer
                ? (on ? 'Phones can send prayer requests. They are never shown on the screens.' : 'Prayer requests are closed.')
                : (on ? 'Phones can send questions. You choose which go on the screens.' : 'Questions are closed.'),
            style: TextStyle(color: k.text, fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
        if (prayer && list.isNotEmpty) ...[
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: a.prayerText()));
              setState(() => _note = 'Prayer requests copied: paste them into the prayer team’s chat.');
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy for the prayer team'),
          ),
          TextButton.icon(
            onPressed: () async {
              final d = DateTime.now();
              final path = await FileChooser.save(
                name: 'Prayer requests ${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.txt',
                bytes: Uint8List.fromList(utf8.encode(a.prayerText())),
                prompt: 'Save the prayer requests',
              );
              if (path != null && mounted) setState(() => _note = 'Saved: $path');
            },
            icon: const Icon(Icons.save_alt_rounded, size: 16),
            label: const Text('Save'),
          ),
        ],
      ]),
      if (!prayer)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: TextField(
            controller: _prompt,
            style: TextStyle(color: k.text, fontSize: 13),
            decoration: const InputDecoration(isDense: true, labelText: 'The button on the phones', hintText: 'Ask the pastor a question'),
            onSubmitted: a.setPrompt,
            onTapOutside: (_) => a.setPrompt(_prompt.text),
          ),
        ),
      Expanded(
        child: list.isEmpty
            ? Center(
                child: Text(on ? 'Nothing yet. They arrive here as people send them.' : 'Turn it on to let phones send ${prayer ? 'prayer requests' : 'questions'}.',
                    style: TextStyle(color: k.muted, fontSize: 12.5)),
              )
            : ListView(children: [
                for (final n in list)
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                    decoration: BoxDecoration(
                      color: k.chip,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: n.status == 'new' ? AudienceDialog.color.withValues(alpha: 0.7) : k.edge),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(n.text, style: TextStyle(color: n.status == 'done' ? k.muted : k.text, fontSize: 13.5, height: 1.35)),
                          const SizedBox(height: 3),
                          Text(
                            '${n.who} · ${_ago(n.at)}${switch (n.status) { 'shown' => ' · shown on the screens', 'sent' => ' · sent to the stage screen', 'done' => ' · done', _ => '' }}',
                            style: TextStyle(color: k.muted, fontSize: 11.5),
                          ),
                        ]),
                      ),
                      if (!prayer)
                        CButton('Show', icon: CupertinoIcons.tv, height: 28, color: AudienceDialog.color, onPressed: () => a.showQuestion(n)),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Send to the pastor’s stage screen',
                        onPressed: () => a.sendToStage(n),
                        icon: Icon(Icons.record_voice_over_outlined, size: 18, color: k.muted),
                      ),
                      IconButton(
                        tooltip: n.status == 'done' ? 'Delete' : 'Done',
                        onPressed: () => n.status == 'done' ? a.remove(n) : a.mark(n, 'done'),
                        icon: Icon(n.status == 'done' ? Icons.delete_outline_rounded : Icons.check_rounded, size: 18, color: k.muted),
                      ),
                    ]),
                  ),
              ]),
      ),
    ]);
  }

  Widget _poll(Cockpit k) {
    final p = a.poll.value;
    if (p == null) {
      return ListView(children: [
        Text('Ask a question with two to six answers. Phones following along vote with one tap; show the results when you like.',
            style: TextStyle(color: k.muted, fontSize: 12.5)),
        const SizedBox(height: 8),
        TextField(controller: _q, style: TextStyle(color: k.text), decoration: const InputDecoration(labelText: 'Question', hintText: 'Which song should we sing next?')),
        for (var i = 0; i < _opts.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(child: TextField(controller: _opts[i], style: TextStyle(color: k.text), decoration: InputDecoration(isDense: true, labelText: 'Answer ${i + 1}'))),
              if (_opts.length > 2)
                IconButton(
                  onPressed: () => setState(() => _opts.removeAt(i).dispose()),
                  icon: Icon(Icons.close_rounded, size: 18, color: k.muted),
                ),
            ]),
          ),
        Row(children: [
          if (_opts.length < 6)
            TextButton.icon(
              onPressed: () => setState(() => _opts.add(TextEditingController())),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add an answer'),
            ),
          const Spacer(),
          CButton('Start the poll', icon: CupertinoIcons.chart_bar_fill, height: 34, color: AudienceDialog.color, filled: true, onPressed: () {
            final opts = _opts.map((c) => c.text).where((t) => t.trim().isNotEmpty).toList();
            if (_q.text.trim().isEmpty || opts.length < 2) {
              setState(() => _note = 'A question and at least two answers, please.');
              return;
            }
            a.startPoll(_q.text, opts);
            setState(() => _note = 'Voting is open on the phones.');
          }),
        ]),
      ]);
    }
    final counts = p.counts;
    final total = p.total;
    return ListView(children: [
      Row(children: [
        Expanded(child: Text(p.question, style: TextStyle(color: k.text, fontSize: 16, fontWeight: FontWeight.w800))),
        CTag(p.open ? 'VOTING OPEN' : 'CLOSED', color: p.open ? k.green : k.muted),
      ]),
      const SizedBox(height: 10),
      for (var i = 0; i < p.options.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(p.options[i], style: TextStyle(color: k.text, fontSize: 13.5, fontWeight: FontWeight.w600))),
              Text('${counts[i]} · ${total == 0 ? 0 : (counts[i] * 100 / total).round()}%', style: TextStyle(color: k.muted, fontSize: 12.5)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: total == 0 ? 0 : counts[i] / total, minHeight: 10, color: AudienceDialog.color, backgroundColor: k.edge),
            ),
          ]),
        ),
      Text('$total vote${total == 1 ? '' : 's'}', style: TextStyle(color: k.muted, fontSize: 12)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        CButton('Show results on the screens', icon: CupertinoIcons.tv, height: 32, color: AudienceDialog.color, filled: true, onPressed: () => a.showResults()),
        if (p.open) CButton('Close voting', icon: CupertinoIcons.lock, height: 32, color: k.amber, onPressed: a.closePoll),
        CButton('End the poll', icon: CupertinoIcons.xmark, height: 32, color: k.muted, onPressed: a.endPoll),
      ]),
      const SizedBox(height: 6),
      Text('“Show results” puts a snapshot up; press it again to update it while votes come in.', style: TextStyle(color: k.muted, fontSize: 11.5)),
    ]);
  }
}
