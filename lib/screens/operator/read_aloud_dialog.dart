import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/read_aloud.dart';
import '../../widgets/animated_menu.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'studio_panels.dart';

/// Read aloud: the computer reads the passage on the screens. The operator picks the voice: a saved
/// reader (Male reader, Female reader…), any of the computer's voices, or a natural voice from the
/// cloud; two voices can take turns verse by verse.
class ReadAloudDialog extends StatefulWidget {
  const ReadAloudDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ReadAloudDialog());

  @override
  State<ReadAloudDialog> createState() => _ReadAloudDialogState();
}

class _ReadAloudDialogState extends State<ReadAloudDialog> {
  String _gender = 'all'; // all | male | female
  bool _englishOnly = true;
  late String _source = ReadAloud.cloudVoice(ReadAloud.to.voice.value) != null ? 'cloud' : 'computer';

  @override
  void initState() {
    super.initState();
    final r = ReadAloud.to;
    if (ReadAloud.supported && r.voices.isEmpty) r.prepare(); // finds the computer's voices
  }

  Future<void> _saveReader(BuildContext context) async {
    final r = ReadAloud.to;
    final c = TextEditingController(text: r.currentReader?.name ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save as a reader'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Male reader, Pastor’s reading voice'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (name != null && name.trim().isNotEmpty) r.saveReader(name);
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
        width: 640,
        child: !ReadAloud.supported
            ? Text('Reading aloud uses the computer\'s voices, on a Mac or Windows PC. This computer (${Platform.operatingSystem}) has none SoleXpro can use.',
                style: TextStyle(color: k.muted))
            : Obx(() {
                p.version.value;
                final live = p.currentSlide;
                return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(live == null || live.text.trim().isEmpty ? 'Nothing with words is live.' : 'Live: ${live.group.isEmpty ? 'slide ${p.liveSlide.value + 1}' : live.group}',
                      style: TextStyle(color: k.muted, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  r.speaking.value
                      ? CButton('Stop reading', icon: CupertinoIcons.stop_fill, height: 40, color: k.red, filled: true, onPressed: r.stop)
                      : CButton('Read the live passage', icon: CupertinoIcons.play_fill, height: 40, color: k.accent, filled: true,
                          onPressed: live == null ? null : r.readLive),
                  const SizedBox(height: 14),
                  _readers(k, r),
                  const SizedBox(height: 12),
                  _voices(k, r),
                  const SizedBox(height: 10),
                  _slider(k, 'Speed', r.rate.value, 0.25, 0.75, r.setRate, (v) => v < 0.42 ? 'Slow' : v > 0.53 ? 'Fast' : 'Normal'),
                  _slider(k, 'Pitch', r.pitch.value, 0.7, 1.4, r.setPitch, (v) => v < 0.92 ? 'Deeper' : v > 1.08 ? 'Higher' : 'Natural'),
                  _slider(k, 'Volume', r.volume.value, 0.1, 1.0, r.setVolume, (v) => '${(v * 100).round()}%'),
                  if (ReadAloud.cloudVoice(r.voice.value) != null)
                    Text('Natural voices keep their own pitch; speed still works.', style: TextStyle(color: k.muted, fontSize: 11)),
                  const SizedBox(height: 6),
                  _switch(k, 'Read each new verse by itself', 'When a scripture slide goes live, it is read aloud', r.autoRead.value, r.setAutoRead),
                  _switch(k, 'Say the reference first', '“John chapter 3, verse 16”', r.sayReference.value, r.setSayReference),
                  _switch(k, 'Go on through the passage', 'After a slide is read, the next one goes live and is read', r.continueThrough.value, r.setContinue),
                  _switch(k, 'Responsive reading (two voices)', 'Verses take turns between the voice above and a second voice', r.alternate.value, r.setAlternate),
                  if (r.alternate.value) _secondVoice(k, r),
                  const SizedBox(height: 6),
                  Text('Say “read it” or “stop reading” with voice commands on (Live detection › Voice).', style: TextStyle(color: k.muted, fontSize: 11.5)),
                  if (Platform.isMacOS)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('More computer voices: System Settings › Accessibility › Spoken Content › System voice › Manage Voices (Premium and Enhanced sound best).',
                          style: TextStyle(color: k.muted, fontSize: 11.5)),
                    ),
                ]));
              }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }

  /// Saved readers: one click to switch voice, speed and pitch together.
  Widget _readers(Cockpit k, ReadAloud r) {
    final cur = r.currentReader;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('Readers', style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
        const SizedBox(width: 8),
        Text('one click switches voice, speed and pitch', style: TextStyle(color: k.muted, fontSize: 11.5)),
        const Spacer(),
        TextButton.icon(
          onPressed: () => _saveReader(context),
          icon: const Icon(Icons.bookmark_add_outlined, size: 16),
          label: const Text('Save current'),
        ),
      ]),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        if (r.readers.isEmpty) Text('No readers yet: pick a voice below and save it.', style: TextStyle(color: k.muted, fontSize: 12)),
        for (final x in r.readers)
          GestureDetector(
            onSecondaryTap: () => r.removeReader(x),
            onLongPress: () => r.removeReader(x),
            child: StudioChip(
              label: x.name,
              icon: x.gender == 'female' ? Icons.face_3_rounded : x.gender == 'male' ? Icons.face_rounded : Icons.record_voice_over_rounded,
              selected: cur == x,
              tooltip: '${r.voiceLabel(x.voice)}${x.cloud && !ReadAloud.cloudReady ? ' (needs the Deepgram key)' : ''}\nRight-click to remove',
              onTap: () {
                if (x.cloud) setState(() => _source = 'cloud');
                r.useReader(x);
              },
            ),
          ),
      ]),
    ]);
  }

  Widget _voices(Cockpit k, ReadAloud r) {
    final cloud = _source == 'cloud';
    final computer = r.voices.where((v) => (!_englishOnly || v.locale.startsWith('en')) && (_gender == 'all' || v.gender == _gender)).toList();
    final natural = ReadAloud.cloudVoices.where((v) => _gender == 'all' || v.gender == _gender).toList();
    final selected = r.voice.value;
    Widget row({required String key, required String label, required String gender, String? sub, required bool on}) => ListTile(
          dense: true,
          selected: on,
          selectedTileColor: k.brand.withValues(alpha: 0.14),
          leading: Icon(
            gender == 'female' ? Icons.face_3_rounded : gender == 'male' ? Icons.face_rounded : Icons.record_voice_over_rounded,
            color: on ? k.brand : k.muted,
            size: 20,
          ),
          title: Text(label, style: TextStyle(color: k.text, fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w400)),
          subtitle: sub == null ? null : Text(sub, style: TextStyle(color: k.muted, fontSize: 11)),
          trailing: IconButton(tooltip: 'Hear it', icon: Icon(CupertinoIcons.play_circle, color: k.brand), onPressed: () => r.sample(key)),
          onTap: () => r.setVoice(key),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text('Voice', style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
        const SizedBox(width: 10),
        SegmentedButton<String>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: 'computer', label: Text('This computer'), icon: Icon(Icons.computer_rounded, size: 15)),
            ButtonSegment(value: 'cloud', label: Text('Natural (internet)'), icon: Icon(Icons.cloud_outlined, size: 15)),
          ],
          selected: {_source},
          onSelectionChanged: (v) => setState(() => _source = v.first),
        ),
        const Spacer(),
        for (final (id, name) in const [('all', 'All'), ('male', 'Male'), ('female', 'Female')])
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: StudioChip(label: name, selected: _gender == id, onTap: () => setState(() => _gender = id)),
          ),
        if (!cloud)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: StudioChip(label: 'English', selected: _englishOnly, onTap: () => setState(() => _englishOnly = !_englishOnly)),
          ),
      ]),
      const SizedBox(height: 4),
      Text('In use: ${r.voiceLabel(selected)}', style: TextStyle(color: k.muted, fontSize: 11.5)),
      const SizedBox(height: 6),
      if (cloud && !ReadAloud.cloudReady)
        Container(
          padding: const EdgeInsets.all(10),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(color: k.accentWash, borderRadius: BorderRadius.circular(8)),
          child: Text('Natural voices are made by Deepgram: add the Deepgram API key in Settings › Transcription. '
              'Without the internet, the computer\'s voice of the same kind (male or female) reads instead.',
              style: TextStyle(color: k.text, fontSize: 12)),
        ),
      Container(
        height: 200,
        decoration: BoxDecoration(color: k.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.edge)),
        child: cloud
            ? ListView(children: [
                for (final v in natural) row(key: v.key, label: '${v.name} · ${v.gender == 'male' ? 'Male' : 'Female'} · ${v.accent}', sub: v.about, gender: v.gender, on: selected == v.key),
              ])
            : r.voices.isEmpty
                ? Center(child: Text('Finding the computer\'s voices…', style: TextStyle(color: k.muted)))
                : computer.isEmpty
                    ? Center(child: Text('No ${_gender == 'all' ? '' : '$_gender '}voices here', style: TextStyle(color: k.muted)))
                    : ListView.builder(
                        itemCount: computer.length,
                        itemBuilder: (_, i) {
                          final v = computer[i];
                          return row(key: v.key, label: v.label, gender: v.gender, on: selected == v.key || (selected.isEmpty && i == 0));
                        },
                      ),
      ),
    ]);
  }

  /// Responsive reading: the voice that takes every other verse.
  Widget _secondVoice(Cockpit k, ReadAloud r) {
    final items = <String, String>{
      for (final v in r.voices.where((v) => v.locale.startsWith('en'))) v.key: v.label,
      for (final v in ReadAloud.cloudVoices) v.key: v.label,
    };
    final value = items.containsKey(r.altVoice.value) ? r.altVoice.value : null;
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 4),
      child: Row(children: [
        Text('Second voice', style: TextStyle(color: k.text, fontSize: 13)),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                hint: Text('Pick a voice', style: TextStyle(color: k.muted, fontSize: 13)),
                dropdownColor: k.panel,
                isDense: true,
                style: TextStyle(color: k.text, fontSize: 13),
                items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => v == null ? null : r.setAltVoice(v),
              ),
            ),
          ),
        ),
        IconButton(tooltip: 'Hear it', icon: Icon(CupertinoIcons.play_circle, color: k.brand), onPressed: value == null ? null : () => r.sample(value)),
      ]),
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

/// Beside the Read aloud button: who reads (a saved reader), switched with one click, and Read / Stop.
class ReadAloudQuick extends StatelessWidget {
  const ReadAloudQuick({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final r = ReadAloud.to;
    if (!ReadAloud.supported) return const SizedBox.shrink();
    return Obx(() {
      final cur = r.currentReader;
      final g = r.genderOf(r.voice.value);
      return Builder(
        builder: (anchor) => StudioChip(
          label: cur?.name ?? (g == 'male' ? 'Male voice' : g == 'female' ? 'Female voice' : 'Voice'),
          icon: g == 'female' ? Icons.face_3_rounded : g == 'male' ? Icons.face_rounded : Icons.record_voice_over_rounded,
          tooltip: 'Who reads aloud: ${r.voiceLabel(r.voice.value)}',
          onTap: () {
            if (r.voices.isEmpty) r.prepare();
            showAnimatedMenu<int>(
              anchor: anchor,
              width: 280,
              builder: (context, close) {
                var i = 0;
                return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const MenuHeading('Read with'),
                  for (final x in r.readers)
                    MenuItemRow(
                      index: i++,
                      title: x.name,
                      subtitle: r.voiceLabel(x.voice),
                      checked: r.currentReader == x,
                      leading: Icon(x.gender == 'female' ? Icons.face_3_rounded : x.gender == 'male' ? Icons.face_rounded : Icons.record_voice_over_rounded,
                          size: 16, color: k.muted),
                      onTap: () {
                        r.useReader(x);
                        close(0);
                      },
                    ),
                  MenuItemRow(
                    index: i++,
                    title: r.speaking.value ? 'Stop reading' : 'Read the live passage now',
                    leading: Icon(r.speaking.value ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 16, color: k.accent),
                    onTap: () {
                      r.speaking.value ? r.stop() : r.readLive();
                      close(1);
                    },
                  ),
                  MenuItemRow(
                    index: i++,
                    title: 'More voices and settings…',
                    leading: Icon(Icons.tune_rounded, size: 16, color: k.muted),
                    onTap: () {
                      close(2);
                      ReadAloudDialog.open(context);
                    },
                  ),
                  const SizedBox(height: 4),
                ]);
              },
            );
          },
        ),
      );
    });
  }
}
