import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/connect_hub.dart';
import '../../services/file_chooser.dart';
import '../../services/sermon_summary.dart';
import '../../services/service_log.dart';
import '../../services/verse_listener.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/toast.dart';
import 'feature_kit.dart';

/// After the service: the sermon's summary with every scripture used, ready to share.
class SermonSummaryDialog extends StatefulWidget {
  const SermonSummaryDialog({super.key});

  static const color = Color(0xFFE0457B);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const SermonSummaryDialog());

  @override
  State<SermonSummaryDialog> createState() => _SermonSummaryDialogState();
}

class _SermonSummaryDialogState extends State<SermonSummaryDialog> {
  final _notes = TextEditingController();
  SermonRecap? _shown;

  @override
  void initState() {
    super.initState();
    final r = SermonSummary.to.recaps;
    if (r.isNotEmpty && DateTime.now().difference(r.first.date).inHours < 12) _shown = r.first;
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    final r = await SermonSummary.to.make(notes: _notes.text);
    if (r != null && mounted) setState(() => _shown = r);
  }

  void _copy(String text, String what) {
    Clipboard.setData(ClipboardData(text: text));
    Toaster.show(context, '$what copied');
  }

  Future<void> _save(SermonRecap r, String ext) async {
    final name = 'Sermon ${r.date.year}-${r.date.month.toString().padLeft(2, '0')}-${r.date.day.toString().padLeft(2, '0')}.$ext';
    final Uint8List bytes = switch (ext) {
      'pdf' => await SermonSummary.pdf(r),
      'md' => Uint8List.fromList(utf8.encode(r.markdown)),
      'doc' => Uint8List.fromList(utf8.encode(r.wordHtml)),
      _ => Uint8List.fromList(utf8.encode(r.text)),
    };
    final mime = switch (ext) { 'pdf' => 'application/pdf', 'md' => 'text/markdown', 'doc' => 'application/msword', _ => 'text/plain' };
    final path = await FileChooser.save(name: name, bytes: bytes, prompt: 'Save the sermon summary', mime: mime);
    if (path != null && mounted) Toaster.show(context, 'Saved $path');
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final s = SermonSummary.to;
    const color = SermonSummaryDialog.color;
    return FeatureDialog(
      icon: CupertinoIcons.doc_text_fill,
      title: 'Sermon summary',
      subtitle: 'After the service: the message in a few lines, with every scripture used',
      color: color,
      width: 760,
      child: Obx(() {
        final log = ServiceLog.to;
        log.entries.length;
        final words = Get.isRegistered<VerseListener>() ? VerseListener.to.transcript.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length : 0;
        final r = _shown;
        return SizedBox(
          height: 520,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // ---- left: this service and past recaps
            SizedBox(
              width: 230,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  Annunciator('$words words heard', color: words > 300 ? k.green : k.muted),
                  Annunciator('${log.scriptures.length} scriptures', color: k.brand),
                  Annunciator('${log.songs.length} songs', color: k.accent),
                ]),
                const SizedBox(height: 10),
                TextField(
                  controller: _notes,
                  maxLines: 3,
                  style: TextStyle(color: k.text, fontSize: 12.5),
                  decoration: const InputDecoration(isDense: true, labelText: 'Your notes (optional)', hintText: 'Title, preacher, main idea…'),
                ),
                const SizedBox(height: 8),
                CButton(s.busy.value ? 'Writing…' : 'Make the summary', icon: CupertinoIcons.sparkles, color: color, filled: true, height: 40,
                    onPressed: s.busy.value ? null : _make),
                const SizedBox(height: 6),
                Text(
                  !s.canUseAi
                      ? 'The written summary uses the AI help on your church server (sign in under Settings › Account). Without it you still get the scriptures and songs.'
                      : words < 80
                          ? 'Turn on listening (Live detection) during the sermon so there is something to summarise.'
                          : 'Made from what was heard and what was on the screens.',
                  style: TextStyle(color: !s.canUseAi ? k.amber : k.muted, fontSize: 11.5),
                ),
                if (s.error.value.isNotEmpty) Text(s.error.value, style: TextStyle(color: k.red, fontSize: 11.5)),
                FSection('Earlier', color: k.muted),
                Expanded(
                  child: ListView(children: [
                    for (final x in s.recaps)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: identical(x, r) ? color.withValues(alpha: 0.16) : k.chip,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => setState(() => _shown = x),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(x.title.isEmpty ? x.service : x.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 12.5)),
                                Text(x.day, style: TextStyle(color: k.muted, fontSize: 11.5)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
            const SizedBox(width: 14),
            // ---- right: the recap
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(a), child: child),
                ),
                child: r == null
                    ? Center(
                        key: const ValueKey('none'),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(CupertinoIcons.sparkles, size: 46, color: color.withValues(alpha: 0.6)),
                          const SizedBox(height: 8),
                          Text('When the sermon ends, make the summary here.', style: TextStyle(color: k.muted)),
                        ]),
                      )
                    : _recap(k, r),
              ),
            ),
          ]),
        );
      }),
    );
  }

  Widget _recap(Cockpit k, SermonRecap r) => Column(key: ValueKey(r), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: const LinearGradient(colors: [Color(0xFF5B67E8), Color(0xFF8A96FF), SermonSummaryDialog.color], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.title.isEmpty ? r.service : r.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
            Text('${r.service} · ${r.day}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(children: [
            if (r.summary.isNotEmpty) SelectableText(r.summary, style: TextStyle(color: k.text, fontSize: 13, height: 1.45)),
            if (r.points.isNotEmpty) ...[
              FSection('Key points', color: SermonSummaryDialog.color),
              for (final p in r.points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(CupertinoIcons.checkmark_circle_fill, size: 15, color: SermonSummaryDialog.color),
                    const SizedBox(width: 6),
                    Expanded(child: Text(p, style: TextStyle(color: k.text, fontSize: 13))),
                  ]),
                ),
            ],
            FSection('Scriptures on the screens', color: k.brand),
            if (r.scriptures.isEmpty) Text('None this service', style: TextStyle(color: k.muted, fontSize: 12.5)),
            for (final (ref, t) in r.scriptures)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ref, style: TextStyle(color: k.brand, fontWeight: FontWeight.w700, fontSize: 13)),
                  if (t.isNotEmpty) Text(t, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
                ]),
              ),
            if (r.aiScriptures.isNotEmpty) Text('Also mentioned: ${r.aiScriptures.join(', ')}', style: TextStyle(color: k.muted, fontSize: 12)),
            if (r.songs.isNotEmpty) ...[
              FSection('Songs', color: k.accent),
              Text(r.songs.join(' · '), style: TextStyle(color: k.text, fontSize: 12.5)),
            ],
          ]),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          CButton('Copy', icon: CupertinoIcons.doc_on_doc, height: 34, onPressed: () => _copy(r.text, 'Summary')),
          CButton('Copy a social post', icon: CupertinoIcons.heart_fill, height: 34, color: SermonSummaryDialog.color, onPressed: () => _copy(r.post, 'Post')),
          CButton('Save PDF', icon: CupertinoIcons.doc_richtext, height: 34, color: k.brand, onPressed: () => _save(r, 'pdf')),
          CButton('Save for Word', icon: CupertinoIcons.doc_text, height: 34, onPressed: () => _save(r, 'doc')),
          CButton('Save Markdown', icon: CupertinoIcons.number, height: 34, onPressed: () => _save(r, 'md')),
          CButton('Save text', icon: CupertinoIcons.doc_plaintext, height: 34, onPressed: () => _save(r, 'txt')),
          if (Get.isRegistered<ConnectHub>() && ConnectHub.to.active)
            CButton('Send to the team', icon: CupertinoIcons.paperplane_fill, height: 34, color: k.green, onPressed: () async {
              await ConnectHub.to.say(r.text);
              if (mounted) Toaster.show(context, 'Sent to the team chat');
            }),
          IconButton(tooltip: 'Delete this summary', icon: Icon(CupertinoIcons.trash, size: 18, color: k.muted), onPressed: () {
            SermonSummary.to.remove(r);
            setState(() => _shown = null);
          }),
        ]),
      ]);
}
