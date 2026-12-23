import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/bible_packs.dart';
import '../../services/file_chooser.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'church_kit.dart';

/// Bible packs: translations in Nigerian and other languages, downloaded once and then used offline.
class BiblePacksDialog extends StatefulWidget {
  const BiblePacksDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const BiblePacksDialog());

  @override
  State<BiblePacksDialog> createState() => _BiblePacksDialogState();
}

class _BiblePacksDialogState extends State<BiblePacksDialog> {
  final packs = BiblePacks.to;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    packs.loadWebsite();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return ChurchDialog(
      icon: CupertinoIcons.book_fill,
      color: ChurchColors.bibles,
      title: 'Bible packs',
      subtitle: 'Download once, then show them with no internet. Every pack here is public domain or openly licensed.',
      width: 820,
      actions: [
        CButton('Add a pack from a file (USB)…', icon: CupertinoIcons.folder, onPressed: _fromFile),
        CButton('Done', filled: true, color: ChurchColors.bibles, onPressed: () => Navigator.pop(context)),
      ],
      child: Obx(() {
        Presenter.to.bibleVersions.length;
        packs.busy.length;
        packs.errors.length;
        final all = packs.all.where((p) => _filter.isEmpty || '${p.name} ${p.language} ${p.abbr}'.toLowerCase().contains(_filter)).toList();
        final groups = <String, List<BiblePack>>{};
        for (final p in all) {
          groups.putIfAbsent(p.region, () => []).add(p);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            decoration: const InputDecoration(isDense: true, prefixIcon: Icon(CupertinoIcons.search, size: 18), hintText: 'Search: Yoruba, Igbo, Hausa, French…'),
            onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
          ),
          for (final g in groups.entries) ...[
            ChurchHead(g.key == 'Nigeria' ? 'Nigerian languages' : g.key),
            Wrap(spacing: 10, runSpacing: 10, children: [for (final p in g.value) _PackCard(pack: p)]),
          ],
          const SizedBox(height: 14),
          Text(
            'Packs come from eBible.org and the SoleXpro library. Licences: the Yorùbá, Igbo and Hausa contemporary Bibles are © Biblica, Inc. under '
            'Creative Commons BY-SA 4.0: free to show and share, with the credit kept beside the version. '
            'For a church with no internet, download the .zip on another computer and use "Add a pack from a file".',
            style: TextStyle(color: k.muted, fontSize: 11.5),
          ),
        ]);
      }),
    );
  }

  Future<void> _fromFile() async {
    final paths = await FileChooser.pickPaths(extensions: ['zip', 'xml', 'usfm', 'usfx', 'sfm', 'txt', 'json'], prompt: 'Choose a Bible pack (.zip) or Bible files', multiple: true);
    if (paths.isEmpty) return;
    final err = await packs.installFile(paths.first);
    if (!mounted) return;
    Presenter.to.say(err ?? 'Bible pack added');
  }
}

class _PackCard extends StatelessWidget {
  const _PackCard({required this.pack});

  final BiblePack pack;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final packs = BiblePacks.to;
    final have = packs.installed(pack.abbr);
    final busy = packs.busy[pack.abbr];
    final err = packs.errors[pack.abbr];
    final c = pack.featured ? ChurchColors.bibles : k.brand;
    return SizedBox(
      width: 380,
      child: ChurchCard(
        color: c,
        selected: have,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: c.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(8)),
              child: Text(pack.abbr, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: pack.language, style: TextStyle(color: k.text, fontWeight: FontWeight.w700)),
                  TextSpan(text: '  · ${pack.testament}', style: TextStyle(color: k.muted, fontSize: 12)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            if (have)
              Row(children: [Icon(CupertinoIcons.checkmark_seal_fill, color: k.green, size: 16), const SizedBox(width: 4), Text('Installed', style: TextStyle(color: k.green, fontSize: 12))])
            else if (busy != null)
              SizedBox(
                width: 90,
                child: busy < 0
                    ? Text('Reading…', style: TextStyle(color: k.muted, fontSize: 12))
                    : LinearProgressIndicator(value: busy == 0 ? null : busy, color: c, backgroundColor: c.withValues(alpha: 0.15)),
              )
            else
              SoftChip(icon: CupertinoIcons.cloud_download, label: 'Download', color: c, selected: true, onTap: () => packs.install(pack)),
          ]),
          const SizedBox(height: 6),
          Text(pack.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 12.5)),
          const SizedBox(height: 2),
          Text(pack.licence, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11)),
          if (err != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(err, style: TextStyle(color: k.red, fontSize: 11.5))),
        ]),
      ),
    );
  }
}
