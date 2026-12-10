import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/read_aloud.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'studio_panels.dart';

/// Read aloud: the computer reads the passage on the screens, with a choice of voices.
class ReadAloudDialog extends StatefulWidget {
  const ReadAloudDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ReadAloudDialog());

  @override
  State<ReadAloudDialog> createState() => _ReadAloudDialogState();
}

class _ReadAloudDialogState extends State<ReadAloudDialog> {
  String _gender = 'all'; // all | male | female
  bool _englishOnly = true;

  @override
  void initState() {
    super.initState();
    final r = ReadAloud.to;
    if (ReadAloud.supported && r.voices.isEmpty) r.prepare(); // finds the computer's voices
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final r = ReadAloud.to;
    final p = Presenter.to;
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(CupertinoIcons.speaker_2_fill, color: k.brand),
        const SizedBox(width: 10),
        Text('Read aloud', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 600,
        child: !ReadAloud.supported
            ? Text('Reading aloud uses the computer\'s voices, on a Mac or Windows PC. This computer (${Platform.operatingSystem}) has none SoleXpro can use.',
                style: TextStyle(color: k.muted))
            : Obx(() {
                p.version.value;
                final live = p.currentSlide;
                final list = r.voices.where((v) => (!_englishOnly || v.locale.startsWith('en')) && (_gender == 'all' || v.gender == _gender)).toList();
                return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(live == null || live.text.trim().isEmpty ? 'Nothing with words is live.' : 'Live: ${live.group.isEmpty ? 'slide ${p.liveSlide.value + 1}' : live.group}',
                      style: TextStyle(color: k.muted, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: r.speaking.value
                          ? CButton('Stop reading', icon: CupertinoIcons.stop_fill, height: 40, color: k.red, filled: true, onPressed: r.stop)
                          : CButton('Read the live passage', icon: CupertinoIcons.play_fill, height: 40, color: k.accent, filled: true,
                              onPressed: live == null ? null : r.readLive),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  _switch(k, 'Read each new verse by itself', 'When a scripture slide goes live, it is read aloud', r.autoRead.value, r.setAutoRead),
                  _switch(k, 'Say the reference first', '“John chapter 3, verse 16”', r.sayReference.value, r.setSayReference),
                  _switch(k, 'Go on through the passage', 'After a slide is read, the next one goes live and is read', r.continueThrough.value, r.setContinue),
                  const SizedBox(height: 6),
                  _slider(k, 'Speed', r.rate.value, 0.25, 0.75, r.setRate, (v) => v < 0.42 ? 'Slow' : v > 0.53 ? 'Fast' : 'Normal'),
                  _slider(k, 'Pitch', r.pitch.value, 0.7, 1.4, r.setPitch, (v) => v < 0.92 ? 'Deeper' : v > 1.08 ? 'Higher' : 'Natural'),
                  const SizedBox(height: 8),
                  Row(children: [
                    Text('Voice', style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    for (final (id, name) in const [('all', 'All'), ('male', 'Male'), ('female', 'Female')])
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: StudioChip(label: name, selected: _gender == id, onTap: () => setState(() => _gender = id)),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: StudioChip(label: 'English', selected: _englishOnly, onTap: () => setState(() => _englishOnly = !_englishOnly)),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Container(
                    height: 190,
                    decoration: BoxDecoration(color: k.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.edge)),
                    child: r.voices.isEmpty
                        ? Center(child: Text('Finding the computer\'s voices…', style: TextStyle(color: k.muted)))
                        : list.isEmpty
                            ? Center(child: Text('No ${_gender == 'all' ? '' : '$_gender '}voices here', style: TextStyle(color: k.muted)))
                            : ListView.builder(
                                itemCount: list.length,
                                itemBuilder: (_, i) {
                                  final v = list[i];
                                  final on = r.voice.value == v.key || (r.voice.value.isEmpty && i == 0);
                                  return ListTile(
                                    dense: true,
                                    selected: on,
                                    selectedTileColor: k.brand.withValues(alpha: 0.14),
                                    leading: Icon(
                                      v.gender == 'female' ? Icons.face_3_rounded : v.gender == 'male' ? Icons.face_rounded : Icons.record_voice_over_rounded,
                                      color: on ? k.brand : k.muted,
                                      size: 20,
                                    ),
                                    title: Text(v.label, style: TextStyle(color: k.text, fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
                                    trailing: IconButton(
                                      tooltip: 'Hear it',
                                      icon: Icon(CupertinoIcons.play_circle, color: k.brand),
                                      onPressed: () => r.sample(v.key),
                                    ),
                                    onTap: () => r.setVoice(v.key),
                                  );
                                },
                              ),
                  ),
                  const SizedBox(height: 6),
                  if (Platform.isMacOS)
                    Text('More natural voices: Mac System Settings › Accessibility › Spoken Content › System voice › Manage Voices (the Premium and Enhanced ones sound best).',
                        style: TextStyle(color: k.muted, fontSize: 11.5)),
                ]));
              }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }

  Widget _switch(Cockpit k, String title, String sub, bool v, void Function(bool) set) => SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        value: v,
        onChanged: set,
        title: Text(title, style: TextStyle(color: k.text, fontSize: 13)),
        subtitle: Text(sub, style: TextStyle(color: k.muted, fontSize: 11.5)),
      );

  Widget _slider(Cockpit k, String label, double v, double min, double max, void Function(double) set, String Function(double) word) => Row(children: [
        SizedBox(width: 60, child: Text(label, style: TextStyle(color: k.text, fontSize: 13))),
        Expanded(child: Slider(value: v.clamp(min, max), min: min, max: max, onChanged: set)),
        SizedBox(width: 60, child: Text(word(v), style: TextStyle(color: k.muted, fontSize: 12))),
      ]);
}
