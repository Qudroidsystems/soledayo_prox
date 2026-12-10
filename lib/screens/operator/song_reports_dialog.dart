import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/file_chooser.dart';
import '../../services/song_reports.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/toast.dart';
import 'feature_kit.dart';

/// CCLI song reports: songs used in a period with their CCLI numbers, projected and streamed counts.
class SongReportsDialog extends StatefulWidget {
  const SongReportsDialog({super.key});

  static const color = Color(0xFF10B981);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const SongReportsDialog());

  @override
  State<SongReportsDialog> createState() => _SongReportsDialogState();
}

class _SongReportsDialogState extends State<SongReportsDialog> {
  String _period = '6m';
  List<SongUse>? _list;
  late final _lic = TextEditingController(text: SongReports.to.licence.value);
  late final _stream = TextEditingController(text: SongReports.to.streamingLicence.value);

  (DateTime, DateTime) get _range {
    final now = DateTime.now();
    final end = DateTime(now.year, now.month, now.day + 1);
    return switch (_period) {
      '1m' => (DateTime(now.year, now.month - 1, now.day), end),
      '3m' => (DateTime(now.year, now.month - 3, now.day), end),
      '1y' => (DateTime(now.year - 1, now.month, now.day), end),
      _ => (DateTime(now.year, now.month - 6, now.day), end),
    };
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _lic.dispose();
    _stream.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final (a, b) = _range;
    try {
      final l = await SongReports.to.report(a, b);
      if (mounted) setState(() => _list = l);
    } catch (_) {
      if (mounted) setState(() => _list = []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final r = SongReports.to;
    const color = SongReportsDialog.color;
    final list = _list;
    final reportable = list?.where((u) => u.reportable).toList() ?? const <SongUse>[];
    final missing = reportable.where((u) => u.ccli.isEmpty).length;
    return FeatureDialog(
      icon: CupertinoIcons.chart_bar_alt_fill,
      title: 'Song reports (CCLI)',
      subtitle: 'Every song used, with its CCLI number, ready for your licence report',
      color: color,
      width: 760,
      // ignore: sort_child_properties_last
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
            child: TextField(
              controller: _lic,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: const InputDecoration(isDense: true, labelText: 'CCLI Copyright Licence #'),
              onChanged: r.setLicence,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _stream,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: const InputDecoration(isDense: true, labelText: 'CCLI Streaming Licence # (if any)'),
              onChanged: r.setStreamingLicence,
            ),
          ),
          const SizedBox(width: 10),
          Obx(() => Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Counting', style: TextStyle(color: k.muted, fontSize: 12)),
                Switch(value: r.counting.value, onChanged: r.setCounting, activeThumbColor: Colors.white, activeTrackColor: color),
              ])),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          for (final (id, name) in const [('1m', 'Last month'), ('3m', '3 months'), ('6m', '6 months'), ('1y', 'A year')])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: SoftChip(label: name, selected: _period == id, color: color, onTap: () {
                setState(() => _period = id);
                _load();
              }),
            ),
          const Spacer(),
          if (list != null) ...[
            Annunciator('${reportable.length} to report', color: color),
            const SizedBox(width: 6),
            if (missing > 0) Annunciator('$missing without a CCLI #', color: k.amber),
          ],
        ]),
        const SizedBox(height: 8),
        // Header row
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Expanded(flex: 5, child: Text('SONG', style: _h(k))),
            Expanded(flex: 2, child: Text('CCLI #', style: _h(k))),
            SizedBox(width: 80, child: Text('PROJECTED', textAlign: TextAlign.right, style: _h(k))),
            SizedBox(width: 80, child: Text('STREAMED', textAlign: TextAlign.right, style: _h(k))),
          ]),
        ),
        SizedBox(
          height: 330,
          child: list == null
              ? const Center(child: CircularProgressIndicator())
              : list.isEmpty
                  ? Center(child: Text('No songs used in this period yet. Songs are counted as they are put up.', style: TextStyle(color: k.muted)))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final u = list[i];
                        final max = list.first.projected;
                        return TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: u.projected / (max == 0 ? 1 : max)),
                          duration: Duration(milliseconds: 500 + 25 * i),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, _) => Container(
                            margin: const EdgeInsets.only(top: 3),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              gradient: LinearGradient(
                                colors: [color.withValues(alpha: 0.16), color.withValues(alpha: 0.16), k.chip, k.chip],
                                stops: [0, v, v, 1],
                              ),
                            ),
                            child: Row(children: [
                              Expanded(
                                flex: 5,
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(u.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13)),
                                  if (u.author.isNotEmpty || u.publicDomain)
                                    Text(u.publicDomain ? 'Public domain · no report needed' : u.author,
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11.5)),
                                ]),
                              ),
                              Expanded(
                                flex: 2,
                                child: u.ccli.isEmpty && u.reportable
                                    ? Text('add in song editor', style: TextStyle(color: k.amber, fontSize: 11.5))
                                    : SelectableText(u.ccli, style: TextStyle(color: k.text, fontSize: 12.5, fontFamily: 'monospace')),
                              ),
                              SizedBox(width: 80, child: Text('${u.projected}', textAlign: TextAlign.right, style: TextStyle(color: k.text, fontWeight: FontWeight.w700))),
                              SizedBox(
                                  width: 80,
                                  child: Text('${u.streamed}', textAlign: TextAlign.right, style: TextStyle(color: u.streamed > 0 ? k.accent : k.muted, fontWeight: FontWeight.w700))),
                            ]),
                          ),
                        );
                      },
                    ),
        ),
        const SizedBox(height: 8),
        Text('Enter these on reporting.ccli.com (or let SongSelect do it). Songs count once per service; “streamed” means NDI or a livestream page was on.',
            style: TextStyle(color: k.muted, fontSize: 11.5)),
      ]),
      actions: [
        TextButton.icon(
          icon: const Icon(CupertinoIcons.doc_on_clipboard, size: 16),
          label: const Text('Copy'),
          onPressed: list == null
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: [
                    'Song report${r.licence.value.isEmpty ? '' : ' · CCLI licence ${r.licence.value}'}',
                    for (final u in reportable) '${u.ccli.isEmpty ? '(no CCLI #)' : u.ccli}  ${u.title}  ×${u.projected}${u.streamed > 0 ? ' (streamed ${u.streamed})' : ''}',
                  ].join('\n')));
                  Toaster.show(context, 'Report copied');
                },
        ),
        TextButton.icon(
          icon: const Icon(CupertinoIcons.arrow_down_doc, size: 16),
          label: const Text('Save CSV'),
          onPressed: list == null
              ? null
              : () async {
                  final now = DateTime.now();
                  final path = await FileChooser.save(
                    name: 'SoleXpro song report ${now.year}-${now.month.toString().padLeft(2, '0')}.csv',
                    bytes: Uint8List.fromList(utf8.encode(SongReports.csv(list))),
                    prompt: 'Save the song report',
                    mime: 'text/csv',
                  );
                  if (path != null && context.mounted) Toaster.show(context, 'Saved $path');
                },
        ),
      ],
    );
  }

  TextStyle _h(Cockpit k) => TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1);
}
