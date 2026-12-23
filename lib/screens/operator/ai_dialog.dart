import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/bible.dart';
import '../../data/models.dart';
import '../../services/connect_hub.dart';
import '../../services/verse_listener.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';

/// AI help (Claude, through the church server): find a passage, turn sermon notes into slides,
/// and summarise the sermon. Suggestions only: nothing goes on the screens until the operator says so.
class AiDialog extends StatefulWidget {
  const AiDialog({super.key, this.tab = 0});

  final int tab;

  static Future<void> open(BuildContext context, {int tab = 0}) => showSmoothDialog<void>(context: context, builder: (_) => AiDialog(tab: tab));

  @override
  State<AiDialog> createState() => _AiDialogState();
}

class _AiDialogState extends State<AiDialog> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this, initialIndex: widget.tab);
  final hub = ConnectHub.to;
  final p = Presenter.to;

  final _ask = TextEditingController();
  final _title = TextEditingController();
  final _notes = TextEditingController();
  final _sermon = TextEditingController();

  bool _busy = false;
  String _error = '';
  List<AiPassage> _passages = const [];
  String _slidesTitle = '';
  List<AiSlide> _slides = const [];
  bool _withVerses = true;
  (String, String, List<String>, List<String>)? _summary;

  String get _heard => Get.isRegistered<VerseListener>() ? VerseListener.to.transcript : '';

  @override
  void initState() {
    super.initState();
    if (_heard.isNotEmpty) _sermon.text = _heard;
  }

  @override
  void dispose() {
    for (final c in [_ask, _title, _notes, _sermon]) {
      c.dispose();
    }
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await job();
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _findPassages({required bool fromPreacher}) => _run(() async {
        final text = fromPreacher ? _tail(_heard, 1500) : _ask.text.trim();
        if (text.isEmpty) {
          _error = fromPreacher ? 'Nothing heard yet: start Listen in the library first.' : 'Type a topic, a question or the words you remember.';
          return;
        }
        _passages = await hub.passages(text, preacher: fromPreacher);
        if (_passages.isEmpty) _error = 'No passage matched.';
      });

  static String _tail(String s, int n) => s.length <= n ? s : s.substring(s.length - n);

  void _show(AiPassage a, {bool live = false}) {
    final ref = BibleRef.parse(a.ref);
    if (ref == null) {
      p.say('Could not read "${a.ref}"');
      return;
    }
    p.showPassage(ref, live: live);
  }

  Future<void> _makeSlides() => _run(() async {
        if (_notes.text.trim().isEmpty) {
          _error = 'Paste the sermon notes first.';
          return;
        }
        final (title, slides) = await hub.slides(_notes.text, title: _title.text.trim());
        _slidesTitle = title;
        _slides = slides;
      });

  /// One schedule item: the sermon's slides, with each scripture's verses right after the slide that names it.
  void _addSlides() {
    final out = <SlideData>[];
    for (final s in _slides) {
      final text = [if (s.heading.isNotEmpty) s.heading, ...s.lines].join('\n');
      if (text.isNotEmpty) out.add(SlideData(group: s.heading.isNotEmpty ? s.heading : 'Point', text: text, footer: s.ref));
      final ref = s.ref.isEmpty ? null : BibleRef.parse(s.ref);
      if (_withVerses && ref != null) out.addAll(p.scriptureSlides(ref));
    }
    if (out.isEmpty) return;
    final title = _slidesTitle.isEmpty ? 'Sermon' : _slidesTitle;
    p.addToSchedule(ScheduleItem(id: ScheduleItem.newId(), kind: ScheduleKind.presentation, title: title, subtitle: 'Sermon slides · ${out.length}', slides: out));
    p.say('Added "$title" to the schedule');
    Navigator.pop(context);
  }

  Future<void> _summarise() => _run(() async {
        if (_sermon.text.trim().length < 200) {
          _error = 'There is not enough of the sermon yet (Listen in the library records what is said).';
          return;
        }
        _summary = await hub.summary(_sermon.text.trim());
      });

  String get _summaryText {
    final s = _summary;
    if (s == null) return '';
    final (title, summary, points, scriptures) = s;
    return [
      title,
      '',
      summary,
      if (points.isNotEmpty) ...['', for (final x in points) '• $x'],
      if (scriptures.isNotEmpty) ...['', 'Scriptures: ${scriptures.join(', ')}'],
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Widget err() => _error.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: TextStyle(color: k.red, fontSize: 12)));
    Widget busy(String label, VoidCallback go, {IconData icon = Icons.auto_awesome_rounded}) => _busy
        ? const SizedBox(height: 36, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
        : CButton(label, icon: icon, color: k.cyan, filled: true, height: 36, onPressed: go);

    final find = ListView(children: [
      TextField(
        controller: _ask,
        decoration: const InputDecoration(labelText: 'Topic, question or words you remember', hintText: 'the Lord is my shepherd · faith without works · peace in trouble'),
        onSubmitted: (_) => _findPassages(fromPreacher: false),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        busy('Find passages', () => _findPassages(fromPreacher: false), icon: Icons.search_rounded),
        if (!_busy) CButton('From what the preacher just said', icon: Icons.record_voice_over_outlined, height: 36, onPressed: () => _findPassages(fromPreacher: true)),
      ]),
      err(),
      const SizedBox(height: 12),
      for (final a in _passages)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.edge)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.ref, style: TextStyle(color: k.text, fontWeight: FontWeight.w600)),
                if (a.why.isNotEmpty) Text(a.why, style: TextStyle(color: k.muted, fontSize: 12)),
              ]),
            ),
            TextButton(onPressed: () => _show(a), child: const Text('Preview')),
            CButton('Live', color: k.red, height: 30, onPressed: () => _show(a, live: true)),
          ]),
        ),
      const SizedBox(height: 8),
      Text('Check each reference before it goes live: the AI can be wrong.', style: TextStyle(color: k.muted, fontSize: 11)),
    ]);

    final slides = ListView(children: [
      TextField(controller: _title, decoration: const InputDecoration(labelText: 'Sermon title (optional)')),
      const SizedBox(height: 8),
      TextField(
        controller: _notes,
        minLines: 6,
        maxLines: 10,
        decoration: const InputDecoration(labelText: 'Sermon notes', hintText: 'Paste the pastor\'s notes: points, sub-points and the scriptures', alignLabelWithHint: true),
      ),
      const SizedBox(height: 10),
      busy('Make slides', _makeSlides),
      err(),
      if (_slides.isNotEmpty) ...[
        const SizedBox(height: 12),
        CLabel('${_slidesTitle.isEmpty ? 'Slides' : _slidesTitle} · ${_slides.length} slides'),
        const SizedBox(height: 6),
        for (final s in _slides)
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(6)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text([if (s.heading.isNotEmpty) s.heading, ...s.lines].join('\n'), style: TextStyle(color: k.text, fontSize: 13)),
              ),
              if (s.ref.isNotEmpty) CTag(s.ref, color: k.green),
            ]),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _withVerses,
          onChanged: (v) => setState(() => _withVerses = v ?? true),
          title: Text('Put each scripture\'s verses after the slide that names it', style: TextStyle(color: k.text, fontSize: 13)),
        ),
        Align(alignment: Alignment.centerLeft, child: CButton('Add to the schedule', icon: Icons.playlist_add_rounded, color: k.amber, filled: true, height: 36, onPressed: _addSlides)),
      ],
    ]);

    final summary = ListView(children: [
      TextField(
        controller: _sermon,
        minLines: 5,
        maxLines: 8,
        decoration: InputDecoration(
          labelText: 'The sermon',
          helperText: _heard.isEmpty ? 'Turn on Listen in the library during the sermon, or paste it here.' : 'What Listen heard during the service (you can correct it).',
          alignLabelWithHint: true,
        ),
      ),
      const SizedBox(height: 10),
      busy('Summarise', _summarise),
      err(),
      if (_summary != null) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.edge)),
          child: SelectableText(_summaryText, style: TextStyle(color: k.text, fontSize: 13, height: 1.4)),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          CButton('Copy', icon: Icons.copy_rounded, height: 34, onPressed: () => Clipboard.setData(ClipboardData(text: _summaryText))),
          CButton('Send to the team chat', icon: Icons.send_rounded, height: 34, onPressed: () async {
            await hub.say(_summaryText);
            p.say('Summary sent to the team chat');
          }),
        ]),
      ],
    ]);

    return AlertDialog(
      backgroundColor: k.bg,
      title: Row(children: [
        Icon(Icons.auto_awesome_rounded, color: k.cyan),
        const SizedBox(width: 10),
        Text('AI help', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 760,
        height: 560,
        child: Obx(() {
          if (!hub.active) return Center(child: Text('Sign in to the church server to use the AI help.', style: TextStyle(color: k.muted)));
          if (!hub.aiEnabled.value) {
            return Center(
              child: Text('The AI help is off on the church server. The administrator adds the church\'s Anthropic key to the server\'s .env (ANTHROPIC_API_KEY).',
                  textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
            );
          }
          return Column(children: [
            TabBar(controller: _tabs, tabs: const [Tab(text: 'Find a passage'), Tab(text: 'Sermon notes to slides'), Tab(text: 'Sermon summary')]),
            const SizedBox(height: 12),
            Expanded(child: TabBarView(controller: _tabs, children: [find, slides, summary])),
          ]);
        }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}
