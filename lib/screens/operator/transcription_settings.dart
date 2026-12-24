import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:record/record.dart';

import '../../core/cockpit.dart';
import '../../core/storage.dart';
import '../../services/deepgram_transcriber.dart';
import '../../services/verse_listener.dart';
import '../../services/whisper_transcriber.dart';
import 'speech_setup_dialog.dart';

/// Settings › Transcription: the computer's own speech recognition, Whisper (offline, on this computer)
/// or Deepgram (cloud); the API key or model, the language and which input to listen to.
class TranscriptionSettings extends StatefulWidget {
  const TranscriptionSettings({super.key});

  @override
  State<TranscriptionSettings> createState() => _TranscriptionSettingsState();
}

class _TranscriptionSettingsState extends State<TranscriptionSettings> {
  late final _key = TextEditingController(text: Store.deepgramKey);
  late final _server = TextEditingController(text: Store.whisperServer);
  bool _show = false;
  List<InputDevice> _inputs = const [];
  String _model = Store.deepgramModel;
  String _lang = Store.transcribeLanguage;
  String _device = Store.micDevice;

  // Whisper.
  String? _foundServer;
  String? _foundModel;
  final Set<String> _downloaded = {};
  String _downloading = '';
  double _progress = 0;
  bool _cancel = false;
  String _whisperNote = '';

  static const _models = {'nova-3': 'Nova-3 (best)', 'nova-2': 'Nova-2'};
  static const _langs = {
    'en': 'English',
    'en-US': 'English (US)',
    'en-GB': 'English (UK)',
    'multi': 'Several languages',
    'fr': 'French',
    'es': 'Spanish',
    'pt': 'Portuguese',
    'de': 'German',
    'yo': 'Yoruba (Whisper)',
    'sw': 'Swahili (Whisper)',
  };

  @override
  void initState() {
    super.initState();
    DeepgramTranscriber.inputs().then((v) {
      if (mounted) setState(() => _inputs = v);
    });
    _checkWhisper();
  }

  @override
  void dispose() {
    _cancel = true;
    _key.dispose();
    _server.dispose();
    super.dispose();
  }

  Future<void> _checkWhisper() async {
    final server = await WhisperEngine.findServer();
    final model = await WhisperEngine.findModel();
    final have = <String>{};
    for (final m in WhisperEngine.models) {
      if (await WhisperEngine.hasModel(m)) have.add(m.id);
    }
    if (!mounted) return;
    setState(() {
      _foundServer = server;
      _foundModel = model;
      _downloaded
        ..clear()
        ..addAll(have);
    });
  }

  Future<void> _download(WhisperModel m) async {
    setState(() {
      _downloading = m.id;
      _progress = 0;
      _cancel = false;
      _whisperNote = '';
    });
    try {
      final path = await WhisperEngine.download(m, progress: (p) {
        if (mounted) setState(() => _progress = p);
      }, cancelled: () => _cancel);
      await Store.setWhisperModel(path);
      if (mounted) setState(() => _whisperNote = '${m.label}: ready.');
    } catch (e) {
      if (mounted) setState(() => _whisperNote = _cancel ? 'Download stopped.' : 'Could not download the model: ${'$e'.replaceFirst('HttpException: ', '')}');
    } finally {
      if (mounted) setState(() => _downloading = '');
      await _checkWhisper();
    }
  }

  Future<void> _useModel(WhisperModel m) async {
    await Store.setWhisperModel('${await WhisperEngine.folder()}${Platform.pathSeparator}${m.file}');
    await WhisperEngine.shutdown(); // the next start loads this model
    await _checkWhisper();
  }

  Future<void> _openFolder() async {
    final dir = await WhisperEngine.folder();
    if (Platform.isMacOS) {
      await Process.run('open', [dir]);
    } else if (Platform.isWindows) {
      await Process.run('explorer', [dir]);
    } else {
      await Process.run('xdg-open', [dir]);
    }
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

  Widget _languageAndInput(Cockpit k, {required bool whisper}) => Wrap(spacing: 12, runSpacing: 10, children: [
        if (!whisper)
          _drop(k, 'Model', _model, _models, (v) {
            setState(() => _model = v);
            Store.setDeepgramModel(v);
          }),
        _drop(k, 'Language', _lang, {
          for (final e in _langs.entries)
            if (whisper || !e.value.contains('Whisper')) e.key: e.value,
        }, (v) {
          setState(() => _lang = v);
          Store.setTranscribeLanguage(v);
          if (whisper) WhisperEngine.shutdown();
        }),
        _drop(k, 'Input', _device, {'': 'Default microphone', for (final d in _inputs) d.id: d.label}, (v) {
          setState(() => _device = v);
          Store.setMicDevice(v);
        }),
      ]);

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final l = VerseListener.to;
    return Obx(() {
      final engine = l.engine.value;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Transcription', style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14)),
        const SizedBox(height: 4),
        Text(
          switch (engine) {
            'deepgram' => 'Deepgram listens in the cloud: the most accurate, needs the internet and a Deepgram API key (console.deepgram.com).',
            'whisper' => 'Whisper listens on this computer: no internet and no account, on Mac and Windows. A recent computer keeps up best.',
            _ => 'The computer\'s own speech recognition: free, and on a Mac it can work offline.',
          },
          style: TextStyle(color: k.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'local', label: Text('This computer'), icon: Icon(Icons.computer_rounded, size: 16)),
            ButtonSegment(value: 'whisper', label: Text('Whisper (offline)'), icon: Icon(Icons.graphic_eq_rounded, size: 16)),
            ButtonSegment(value: 'deepgram', label: Text('Deepgram'), icon: Icon(Icons.cloud_outlined, size: 16)),
          ],
          selected: {engine},
          onSelectionChanged: (v) {
            l.setEngine(v.first);
            if (v.first == 'whisper') _checkWhisper();
          },
        ),
        if (engine == 'deepgram') ...[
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
          _languageAndInput(k, whisper: false),
        ],
        if (engine == 'whisper') ..._whisper(k, l),
        if (engine == 'local')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              Platform.isWindows ? 'Uses the microphone chosen in Windows Settings › System › Sound › Input.' : 'Uses the input chosen in System Settings › Sound › Input.',
              style: TextStyle(color: k.muted, fontSize: 11),
            ),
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

  List<Widget> _whisper(Cockpit k, VerseListener l) {
    final ok = k.green;
    Widget line(bool good, String text) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(good ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 16, color: good ? ok : k.amber),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: TextStyle(color: k.text, fontSize: 12.5))),
          ]),
        );
    final install = Platform.isMacOS ? 'brew install whisper-cpp' : '';
    return [
      const SizedBox(height: 10),
      if (l.starting.value.isNotEmpty) Text(l.starting.value, style: TextStyle(color: k.accent, fontSize: 12, fontWeight: FontWeight.w600)),
      // 1. The program.
      line(_foundServer != null, _foundServer != null ? 'Whisper program: ${_foundServer!}' : 'Whisper program not found yet.'),
      if (_foundServer == null) ...[
        const SizedBox(height: 4),
        if (Platform.isMacOS)
          Row(children: [
            Expanded(
              child: Text('Install it once with Homebrew (brew.sh). In Terminal run:', style: TextStyle(color: k.muted, fontSize: 12)),
            ),
            SelectableText(install, style: TextStyle(color: k.text, fontSize: 12.5, fontFamily: 'Menlo')),
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy_rounded, size: 16),
              onPressed: () => Clipboard.setData(ClipboardData(text: install)),
            ),
          ])
        else
          Text('Download whisper-bin-x64.zip from github.com/ggml-org/whisper.cpp/releases and unzip it into the Whisper folder.',
              style: TextStyle(color: k.muted, fontSize: 12)),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _server,
              style: TextStyle(color: k.text, fontSize: 12.5),
              decoration: const InputDecoration(isDense: true, labelText: 'Or the full path of whisper-server'),
              onSubmitted: (v) async {
                await Store.setWhisperServer(v);
                await _checkWhisper();
              },
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(onPressed: _checkWhisper, icon: const Icon(Icons.refresh_rounded, size: 16), label: const Text('Look again')),
        ]),
      ],
      // 2. The model.
      line(_foundModel != null, _foundModel != null ? 'Model: ${_foundModel!.split(Platform.pathSeparator).last}' : 'Download a model (once).'),
      const SizedBox(height: 6),
      for (final m in WhisperEngine.models)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            Expanded(child: Text('${m.label} · ${m.mb} MB', style: TextStyle(color: k.text, fontSize: 12.5))),
            if (_downloading == m.id) ...[
              SizedBox(width: 120, child: LinearProgressIndicator(value: _progress)),
              const SizedBox(width: 8),
              Text('${(_progress * 100).round()}%', style: TextStyle(color: k.muted, fontSize: 12)),
              TextButton(onPressed: () => _cancel = true, child: const Text('Stop')),
            ] else if (_downloaded.contains(m.id))
              (_foundModel ?? '').endsWith(m.file)
                  ? Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('In use', style: TextStyle(color: ok, fontSize: 12, fontWeight: FontWeight.w600)))
                  : TextButton(onPressed: () => _useModel(m), child: const Text('Use'))
            else
              TextButton.icon(
                onPressed: _downloading.isEmpty ? () => _download(m) : null,
                icon: const Icon(Icons.download_rounded, size: 16),
                label: const Text('Download'),
              ),
          ]),
        ),
      if (_whisperNote.isNotEmpty) Text(_whisperNote, style: TextStyle(color: k.muted, fontSize: 12)),
      const SizedBox(height: 8),
      _languageAndInput(k, whisper: true),
      const SizedBox(height: 8),
      Row(children: [
        TextButton.icon(onPressed: _openFolder, icon: const Icon(Icons.folder_open_rounded, size: 16), label: const Text('Open the Whisper folder')),
        const Spacer(),
        Flexible(
          child: Text('Words appear about a second after they are said. Models come from Hugging Face (whisper.cpp).',
              textAlign: TextAlign.end, style: TextStyle(color: k.muted, fontSize: 11)),
        ),
      ]),
    ];
  }
}
