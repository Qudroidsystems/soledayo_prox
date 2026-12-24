import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:record/record.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/storage.dart';
import '../../services/ai_assist.dart';
import '../../services/deepgram_transcriber.dart';
import '../../services/mac_speech.dart';
import '../../services/speech_settings.dart';
import '../../services/verse_listener.dart';
import '../../services/whisper_transcriber.dart';
import '../../widgets/motion.dart';

/// Live scripture setup: everything about listening to the sermon in one place. Which speech
/// engine (cloud or on this computer, with whether each is ready), which microphone, input gain,
/// the Bible version, what happens to verses that are heard, voice commands, the church's own words
/// and sound-alike fixes.
class SpeechSetupDialog extends StatefulWidget {
  const SpeechSetupDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const SpeechSetupDialog());

  @override
  State<SpeechSetupDialog> createState() => _SpeechSetupDialogState();
}

/// A speech engine the operator can pick.
class _Engine {
  const _Engine(this.id, this.name, this.about, {this.cloud = false});

  final String id;
  final String name;
  final String about;
  final bool cloud;
}

class _SpeechSetupDialogState extends State<SpeechSetupDialog> {
  final _ss = SpeechSettings.to;
  final _l = VerseListener.to;
  List<InputDevice> _inputs = const [];
  bool _loadingInputs = true;
  bool? _offlineReady; // Mac: can this language be recognised offline
  bool? _whisperReady; // the Whisper program and a model are on this computer
  late final _key = TextEditingController(text: Store.deepgramKey);
  late final _words = TextEditingController(text: _ss.wordsText);
  late final _fixes = TextEditingController(text: _ss.fixesText);
  Timer? _save;

  // Microphone test while not listening.
  AudioRecorder? _test;
  StreamSubscription<Amplitude>? _testAmp;
  Timer? _testEnd;
  double _testLevel = 0;

  static final _engines = [
    const _Engine('deepgram:nova-3', 'Deepgram Nova-3', 'Most accurate, fast streaming; best with accents and names. Needs the internet and a key.', cloud: true),
    const _Engine('deepgram:nova-2', 'Deepgram Nova-2', 'The earlier cloud model. Needs the internet and a key.', cloud: true),
    const _Engine('whisper', 'Whisper (offline)', 'Runs on this computer with no internet or account. Models to download in Settings › Transcription.'),
    if (Platform.isMacOS) ...[
      const _Engine('local:device', 'Apple on-device', 'Runs on this Mac, works with no internet. Free.'),
      const _Engine('local:server', 'Apple speech (online)', 'Apple\'s servers; can be more accurate than on-device. Free, needs the internet.'),
    ] else
      const _Engine('local:device', 'This computer\'s speech recognition', 'Free; uses the computer\'s own recogniser.'),
  ];

  String get _current {
    if (_l.engine.value == 'whisper') return 'whisper';
    if (_l.engine.value == 'deepgram') return 'deepgram:${Store.deepgramModel == 'nova-2' ? 'nova-2' : 'nova-3'}';
    return Platform.isMacOS && !_ss.onDevice.value ? 'local:server' : 'local:device';
  }

  @override
  void initState() {
    super.initState();
    _refreshInputs();
    () async {
      final ok = await WhisperEngine.findServer() != null && await WhisperEngine.findModel() != null;
      if (mounted) setState(() => _whisperReady = ok);
    }();
    if (Platform.isMacOS) {
      final l = Store.transcribeLanguage;
      final locale = l.contains('-') ? l : (l == 'en' ? 'en-US' : l);
      MacSpeech().status(locale: locale).then((s) {
        if (mounted) setState(() => _offlineReady = s['onDevice'] == 'true');
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _save?.cancel();
    _stopTest();
    _key.dispose();
    _words.dispose();
    _fixes.dispose();
    super.dispose();
  }

  Future<void> _refreshInputs() async {
    setState(() => _loadingInputs = true);
    final v = await DeepgramTranscriber.inputs();
    if (mounted) {
      setState(() {
        _inputs = v;
        _loadingInputs = false;
      });
    }
  }

  Future<void> _pick(String id) async {
    final was = _l.listening.value;
    if (was) await _l.stop();
    final parts = id.split(':');
    if (id == 'whisper') {
      await _l.setEngine('whisper');
    } else if (parts.first == 'deepgram') {
      await Store.setDeepgramModel(parts[1]);
      await _l.setEngine('deepgram');
    } else {
      _ss.setOnDevice(parts[1] == 'device');
      await _l.setEngine('local');
    }
    if (was) await _l.start();
    if (mounted) setState(() {});
  }

  Future<void> _setInput(String id) async {
    await Store.setMicDevice(id);
    setState(() {});
    // A new input takes effect when listening starts again.
    if (_l.listening.value) {
      await _l.stop();
      await _l.start();
    }
  }

  Future<void> _startTest() async {
    _stopTest();
    final r = _test = AudioRecorder();
    try {
      if (!await r.hasPermission()) return;
      InputDevice? device;
      for (final d in _inputs) {
        if (d.id == Store.micDevice) device = d;
      }
      final stream = await r.startStream(RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1, device: device));
      stream.listen((_) {});
      _testAmp = r.onAmplitudeChanged(const Duration(milliseconds: 90)).listen((a) {
        if (mounted) setState(() => _testLevel = ((a.current + _ss.gainDb.value + 60) / 60).clamp(0.0, 1.0));
      });
      _testEnd = Timer(const Duration(seconds: 8), _stopTest);
      setState(() {});
    } catch (_) {
      _stopTest();
    }
  }

  void _stopTest() {
    _testEnd?.cancel();
    _testAmp?.cancel();
    _testAmp = null;
    final r = _test;
    _test = null;
    if (r != null) {
      r.stop().catchError((_) => null).whenComplete(r.dispose);
    }
    _testLevel = 0;
    if (mounted) setState(() {});
  }

  void _saveLater() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), () {
      _ss.setWords(_words.text);
      _ss.setFixes(_fixes.text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.hearing_rounded, color: k.brand),
        const SizedBox(width: 10),
        Text('Live scripture setup', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 640,
        height: 620,
        child: Obx(() {
          _l.engine.value;
          _ss.onDevice.value;
          return ListView(children: [
            _heading(k, 'Speech engine', 'What turns the sermon into words'),
            _engineList(k),
            if (_current.startsWith('deepgram') && Store.deepgramKey.isEmpty) _keyField(k),
            if (_l.onComputer.value)
              _note(k, 'No internet: listening on this computer until Deepgram can be reached again.', k.amber),
            _row(k, 'Fall back to this computer', 'When the internet drops during the service, keep listening offline and switch back when it returns',
                Switch(value: _ss.fallback.value, onChanged: _ss.setFallback)),
            const SizedBox(height: 14),
            _heading(k, 'Audio input', 'The microphone or sound-desk feed to listen to'),
            _micRow(k),
            _gainRow(k),
            const SizedBox(height: 14),
            _heading(k, 'Scripture', 'What happens when a verse is heard'),
            _versionRow(k),
            _row(k, 'Bible follows the screens', 'Each verse that goes live opens in the Bible panel, scrolled to and highlighted',
                Switch(value: _ss.bibleFollow.value, onChanged: _ss.setBibleFollow)),
            _row(k, 'Auto-project spoken references', '“John three sixteen”, “verse 17”, “the next verse” go straight to the screens',
                Switch(value: _ss.autoLive.value, onChanged: _ss.setAutoLive)),
            _row(k, 'Quotes and phrases', 'Verses quoted or recited without the reference', _phraseChoice(k)),
            _row(k, 'Paraphrase and meaning matching', 'Find verses said in other words, not only word for word',
                Switch(value: _ss.paraphrase.value, onChanged: _ss.setParaphrase)),
            _row(k, 'Auto-version switch', '“Romans 8:28 in the NIV”, “the Amplified says…”: the screens change version',
                Switch(value: _ss.autoVersion.value, onChanged: _ss.setAutoVersion)),
            _row(k, 'Voice commands', '“Next slide”, “clear the screen”, “read it”, “switch to NIV”', _voiceChoice(k)),
            const SizedBox(height: 14),
            _heading(k, 'Words to expect', 'The pastor\'s name, the church\'s name, local words and places (commas between). Bible books and versions are always included.'),
            TextField(
              controller: _words,
              maxLines: 2,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: const InputDecoration(isDense: true, hintText: 'Pastor Adeyemi, Expression Church, Ebenezer, Jehovah Jireh'),
              onChanged: (_) => _saveLater(),
            ),
            const SizedBox(height: 12),
            _heading(k, 'Sound-alike fixes', 'One per line: what is heard = what was meant. Fixes words the recogniser keeps getting wrong for your preacher.'),
            TextField(
              controller: _fixes,
              maxLines: 4,
              style: TextStyle(color: k.text, fontSize: 13, fontFamily: 'monospace'),
              decoration: const InputDecoration(isDense: true, hintText: 'jon = John\nfilipians = Philippians\nsam = Psalm'),
              onChanged: (_) => _saveLater(),
            ),
          ]);
        }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }

  Widget _heading(Cockpit k, String title, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14)),
          Text(sub, style: TextStyle(color: k.muted, fontSize: 11.5)),
        ]),
      );

  Widget _note(Cockpit k, String text, Color c) => Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(color: k.text, fontSize: 12)),
      );

  Widget _row(Cockpit k, String title, String sub, Widget trailing) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w600)),
              Text(sub, style: TextStyle(color: k.muted, fontSize: 11.5)),
            ]),
          ),
          const SizedBox(width: 12),
          trailing,
        ]),
      );

  /// Whether an engine is ready: (colour, words).
  (Color, String) _status(Cockpit k, _Engine e) {
    if (e.cloud) return Store.deepgramKey.isEmpty ? (k.amber, 'Needs a Deepgram key') : (k.green, 'Ready · online');
    if (e.id == 'local:server') return (k.green, 'Ready · online');
    if (e.id == 'whisper') {
      return switch (_whisperReady) {
        true => (k.green, 'Ready · offline'),
        false => (k.amber, 'Needs the Whisper program and a model: Settings › Transcription › Whisper'),
        null => (k.muted, 'Checking…'),
      };
    }
    if (!Platform.isMacOS) return (k.green, 'Ready');
    return switch (_offlineReady) {
      true => (k.green, 'Ready · offline'),
      false => (k.amber, 'Offline model not on this Mac: turn on Dictation in System Settings › Keyboard to download it'),
      null => (k.muted, 'Checking…'),
    };
  }

  Widget _engineList(Cockpit k) {
    final cur = _current;
    Widget group(String label, List<_Engine> list) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2, left: 4),
            child: Text(label.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
          ),
          for (final e in list) _engineTile(k, e, cur == e.id),
        ]);
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: k.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.edge)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        group('Cloud', _engines.where((e) => e.cloud).toList()),
        group('On this computer', _engines.where((e) => !e.cloud).toList()),
      ]),
    );
  }

  Widget _engineTile(Cockpit k, _Engine e, bool on) {
    final (c, words) = _status(k, e);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _pick(e.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: on ? k.brandWash : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        child: Row(children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.name, style: TextStyle(color: on ? k.brand : k.text, fontWeight: FontWeight.w700, fontSize: 13)),
              Text(e.about, style: TextStyle(color: k.muted, fontSize: 11.5)),
              Text(words, style: TextStyle(color: c, fontSize: 11)),
            ]),
          ),
          if (on) Icon(Icons.check_rounded, color: k.brand, size: 18),
        ]),
      ),
    );
  }

  Widget _keyField(Cockpit k) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _key,
              obscureText: true,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: const InputDecoration(isDense: true, labelText: 'Deepgram API key (console.deepgram.com)'),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () async {
              await Store.setDeepgramKey(_key.text);
              setState(() {});
            },
            child: const Text('Save key'),
          ),
        ]),
      );

  Widget _micRow(Cockpit k) {
    final items = {'': 'Default microphone', for (final d in _inputs) d.id: d.label};
    final value = items.containsKey(Store.micDevice) ? Store.micDevice : '';
    final listening = _l.listening.value;
    final level = listening ? _l.level.value : _testLevel;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: value,
                isExpanded: true,
                dropdownColor: k.panel,
                style: TextStyle(color: k.text, fontSize: 13),
                items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => v == null ? null : _setInput(v),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(onPressed: _refreshInputs, icon: const Icon(Icons.refresh_rounded, size: 16), label: const Text('Refresh')),
        const SizedBox(width: 8),
        if (!listening)
          OutlinedButton.icon(
            onPressed: _test == null ? _startTest : _stopTest,
            icon: Icon(_test == null ? Icons.mic_none_rounded : Icons.stop_rounded, size: 16),
            label: Text(_test == null ? 'Test' : 'Stop'),
          ),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        Text(
          _loadingInputs ? 'Looking for inputs…' : '${_inputs.length} input${_inputs.length == 1 ? '' : 's'} available',
          style: TextStyle(color: k.muted, fontSize: 11.5),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: level,
              minHeight: 6,
              backgroundColor: k.chip,
              color: level > 0.9 ? k.red : level > 0.7 ? k.amber : k.green,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(listening ? 'listening' : _test != null ? 'testing' : 'level', style: TextStyle(color: k.muted, fontSize: 11)),
      ]),
    ]);
  }

  Widget _gainRow(Cockpit k) {
    final g = _ss.gainDb.value;
    return Row(children: [
      SizedBox(
        width: 150,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Input gain', style: TextStyle(color: k.text, fontSize: 13, fontWeight: FontWeight.w600)),
          Text('Louder for a quiet feed', style: TextStyle(color: k.muted, fontSize: 11.5)),
        ]),
      ),
      Expanded(
        child: Slider(
          value: g,
          min: -12,
          max: 24,
          divisions: 36,
          label: '${g >= 0 ? '+' : ''}${g.round()} dB',
          onChanged: (v) {
            _ss.setGain(v);
            _l.gainChanged();
          },
        ),
      ),
      SizedBox(width: 56, child: Text('${g >= 0 ? '+' : ''}${g.round()} dB', textAlign: TextAlign.right, style: TextStyle(color: k.muted, fontSize: 12))),
    ]);
  }

  Widget _versionRow(Cockpit k) {
    final p = Presenter.to;
    final cur = p.bible.value?.translation.toUpperCase() ?? 'KJV';
    final items = {for (final b in p.bibleVersions) b.abbr.toUpperCase(): '${b.abbr} · ${b.name}'};
    return _row(
      k,
      'Bible version',
      'The version verses are shown in',
      Container(
        height: 34,
        width: 240,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(6), border: Border.all(color: k.edge)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: items.containsKey(cur) ? cur : null,
            isExpanded: true,
            dropdownColor: k.panel,
            isDense: true,
            style: TextStyle(color: k.text, fontSize: 13),
            items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
            onChanged: (v) async {
              if (v == null) return;
              await p.chooseBible(p.bibleVersions.firstWhere((b) => b.abbr.toUpperCase() == v).abbr);
              if (mounted) setState(() {});
            },
          ),
        ),
      ),
    );
  }

  Widget _segments(Map<String, String> items, String value, ValueChanged<String> onChanged) => SegmentedButton<String>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [for (final e in items.entries) ButtonSegment(value: e.key, label: Text(e.value, style: const TextStyle(fontSize: 12)))],
        selected: {items.containsKey(value) ? value : items.keys.first},
        onSelectionChanged: (v) => onChanged(v.first),
      );

  Widget _phraseChoice(Cockpit k) => _segments(const {'ask': 'Ask first', 'auto': 'Show', 'off': 'Off'}, _l.phraseMode.value, _l.setPhraseMode);

  Widget _voiceChoice(Cockpit k) {
    final a = AiAssist.to;
    return _segments(const {'off': 'Off', 'short': 'On', 'wake': '“Hey Xpro”'}, a.voiceMode.value, a.setVoiceMode);
  }
}
