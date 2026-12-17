import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:record/record.dart';

import '../../core/cockpit.dart';
import '../../core/storage.dart';
import '../../services/deepgram_transcriber.dart';
import '../../services/verse_listener.dart';
import 'speech_setup_dialog.dart';

/// Settings › Transcription: the computer's own speech recognition or Deepgram, the API key,
/// model, language and which input to listen to.
class TranscriptionSettings extends StatefulWidget {
  const TranscriptionSettings({super.key});

  @override
  State<TranscriptionSettings> createState() => _TranscriptionSettingsState();
}

class _TranscriptionSettingsState extends State<TranscriptionSettings> {
  late final _key = TextEditingController(text: Store.deepgramKey);
  bool _show = false;
  List<InputDevice> _inputs = const [];
  String _model = Store.deepgramModel;
  String _lang = Store.transcribeLanguage;
  String _device = Store.micDevice;

  static const _models = {'nova-3': 'Nova-3 (best)', 'nova-2': 'Nova-2'};
  static const _langs = {
    'en': 'English',
    'en-US': 'English (US)',
    'en-GB': 'English (UK)',
    'multi': 'Several languages (Nova-3)',
    'fr': 'French',
    'es': 'Spanish',
    'pt': 'Portuguese',
    'de': 'German',
  };

  @override
  void initState() {
    super.initState();
    DeepgramTranscriber.inputs().then((v) {
      if (mounted) setState(() => _inputs = v);
    });
  }

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Widget _drop<T>(Cockpit k, String label, T value, Map<T, String> items, ValueChanged<T> onChanged) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(color: k.muted, fontSize: 11)),
          const SizedBox(height: 4),
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: items.containsKey(value) ? value : items.keys.first,
                dropdownColor: k.panel,
                isDense: true,
                style: TextStyle(color: k.text, fontSize: 13),
                items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => v == null ? null : onChanged(v),
              ),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final l = VerseListener.to;
    return Obx(() {
      final cloud = l.engine.value == 'deepgram';
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Transcription', style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14)),
        const SizedBox(height: 4),
        Text(
          cloud
              ? 'Deepgram listens in the cloud: the most accurate, needs the internet and a Deepgram API key (console.deepgram.com).'
              : 'The computer\'s own speech recognition: free, and on a Mac it can work offline.',
          style: TextStyle(color: k.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'local', label: Text('This computer'), icon: Icon(Icons.computer_rounded, size: 16)),
            ButtonSegment(value: 'deepgram', label: Text('Deepgram'), icon: Icon(Icons.cloud_outlined, size: 16)),
          ],
          selected: {l.engine.value},
          onSelectionChanged: (v) => l.setEngine(v.first),
        ),
        if (cloud) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            obscureText: !_show,
            style: TextStyle(color: k.text, fontSize: 13),
            decoration: InputDecoration(
              labelText: 'Deepgram API key',
              isDense: true,
              suffixIcon: IconButton(
                tooltip: _show ? 'Hide' : 'Show',
                icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18),
                onPressed: () => setState(() => _show = !_show),
              ),
            ),
            onChanged: Store.setDeepgramKey,
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 12, runSpacing: 10, children: [
            _drop(k, 'Model', _model, _models, (v) {
              setState(() => _model = v);
              Store.setDeepgramModel(v);
            }),
            _drop(k, 'Language', _lang, _langs, (v) {
              setState(() => _lang = v);
              Store.setTranscribeLanguage(v);
            }),
            _drop(k, 'Input', _device, {'': 'Default microphone', for (final d in _inputs) d.id: d.label}, (v) {
              setState(() => _device = v);
              Store.setMicDevice(v);
            }),
          ]),
        ],
        if (!cloud)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Choose the input, gain and offline speech in Live scripture setup.', style: TextStyle(color: k.muted, fontSize: 11)),
          ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => SpeechSetupDialog.open(context),
          icon: const Icon(Icons.tune_rounded, size: 16),
          label: const Text('Live scripture setup…'),
        ),
      ]);
    });
  }
}
