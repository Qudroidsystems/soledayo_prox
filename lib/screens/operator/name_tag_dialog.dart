import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../widgets/motion.dart';
import '../../widgets/name_tag.dart';
import '../../widgets/slide_view.dart';

/// Name tags: type a name and title (or pick a saved one) and show it over whatever is live.
/// It slides away by itself after the chosen seconds.
class NameTagDialog extends StatefulWidget {
  const NameTagDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const NameTagDialog());

  @override
  State<NameTagDialog> createState() => _NameTagDialogState();
}

class _NameTagDialogState extends State<NameTagDialog> {
  final p = Presenter.to;
  final _name = TextEditingController();
  final _title = TextEditingController();
  late String _style = p.nameStyle.value;

  @override
  void initState() {
    super.initState();
    if (p.nameTag.value.isNotEmpty) {
      _name.text = p.nameTag.value;
      _title.text = p.nameTitle.value;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    super.dispose();
  }

  void _show() {
    if (_name.text.trim().isEmpty) return;
    p.saveNameTag(_name.text, _title.text);
    p.showNameTag(_name.text, _title.text, style: _style);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.badge_outlined, color: k.amber),
        const SizedBox(width: 10),
        Text('Name tag', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _name,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Name', hintText: 'Pastor Soledayo Ilemobayo'),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _show(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _title,
                  decoration: const InputDecoration(labelText: 'Title', hintText: 'Senior Pastor'),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _show(),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in NameTagStyles.styles.entries)
                ChoiceChip(
                  label: Text(e.value.$5),
                  avatar: CircleAvatar(backgroundColor: Color(e.value.$1), radius: 7),
                  selected: _style == e.key,
                  onSelected: (_) => setState(() => _style = e.key),
                ),
            ]),
            const SizedBox(height: 12),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Obx(() => SlideView(
                      state: p.liveState.copyWith(
                        nameTag: _name.text.trim().isEmpty ? 'Name' : _name.text.trim(),
                        nameTitle: _title.text.trim(),
                        nameStyle: _style,
                      ),
                      thumbnail: true,
                      animate: false,
                    )),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Text('Hide after', style: TextStyle(color: k.muted, fontSize: 12)),
              const SizedBox(width: 8),
              Obx(() => DropdownButton<int>(
                    value: p.nameTagSeconds.value,
                    items: [for (final s in const [5, 8, 10, 15, 20, 30, 0]) DropdownMenuItem(value: s, child: Text(s == 0 ? 'until hidden' : '$s seconds'))],
                    onChanged: (s) => p.setNameTagSeconds(s ?? 10),
                  )),
            ]),
            Obx(() => p.savedNameTags.isEmpty
                ? const SizedBox.shrink()
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SizedBox(height: 8),
                    Text('SAVED', style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final (name, title) in p.savedNameTags)
                        InputChip(
                          label: Text(title.isEmpty ? name : '$name · $title'),
                          onPressed: () => setState(() {
                            _name.text = name;
                            _title.text = title;
                          }),
                          onDeleted: () => p.deleteNameTag(name),
                        ),
                    ]),
                  ])),
          ]),
        ),
      ),
      actions: [
        Obx(() => p.nameTag.value.isEmpty ? const SizedBox.shrink() : TextButton(onPressed: p.hideNameTag, child: const Text('Hide'))),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        FilledButton.icon(onPressed: _show, icon: const Icon(Icons.play_arrow), label: const Text('Show')),
      ],
    );
  }
}

