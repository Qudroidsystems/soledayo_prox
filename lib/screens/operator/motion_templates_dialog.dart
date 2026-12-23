import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/os_open.dart';
import '../../data/models.dart';
import '../../data/motion_templates.dart';
import '../../services/motion_export.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion_template_view.dart';
import 'feature_kit.dart';

/// Tools › Motion templates: animated screens for the moments of a service ("Welcome to church",
/// "Offering time", "Let us pray", a countdown, birthdays, Christmas…). Change the words and colours,
/// then put it live, add it to the schedule, or save it as an MP4 video.
class MotionTemplatesDialog extends StatefulWidget {
  const MotionTemplatesDialog({super.key});

  static const color = Color(0xFFFF7A45);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const MotionTemplatesDialog());

  @override
  State<MotionTemplatesDialog> createState() => _MotionTemplatesDialogState();
}

class _MotionTemplatesDialogState extends State<MotionTemplatesDialog> {
  static final GetStorage _box = GetStorage();

  String _group = MotionTemplate.groups.first;
  late MotionTemplate _tpl = MotionTemplate.all.first;
  late MotionSpec _spec = MotionSpec.of(_tpl, church: _box.read<String>('motion_church') ?? '');
  int _replay = 0;
  int _seconds = 15;
  double? _saving;
  bool _stop = false;
  String _note = '';

  late final _kicker = TextEditingController(text: _spec.kicker);
  late final _title = TextEditingController(text: _spec.title);
  late final _subtitle = TextEditingController(text: _spec.subtitle);
  late final _line = TextEditingController(text: _spec.line);
  late final _church = TextEditingController(text: _spec.church);

  @override
  void dispose() {
    _stop = true;
    for (final c in [_kicker, _title, _subtitle, _line, _church]) {
      c.dispose();
    }
    super.dispose();
  }

  void _pick(MotionTemplate t) {
    setState(() {
      _tpl = t;
      _spec = MotionSpec.of(t, church: _church.text.trim());
      _kicker.text = _spec.kicker;
      _title.text = _spec.title;
      _subtitle.text = _spec.subtitle;
      _line.text = _spec.line;
      _replay++;
      _note = '';
    });
  }

  void _edited() {
    setState(() {
      _spec = _spec.copyWith(kicker: _kicker.text, title: _title.text, subtitle: _subtitle.text, line: _line.text, church: _church.text);
    });
  }

  String get _name => _title.text.trim().isEmpty ? _tpl.name : _title.text.trim();

  Future<void> _saveVideo() async {
    setState(() {
      _saving = 0;
      _stop = false;
      _note = '';
    });
    try {
      final path = await MotionExport.export(context, spec: _spec, seconds: _seconds, progress: (p) {
        if (mounted) setState(() => _saving = p);
      }, cancelled: () => _stop);
      if (!mounted) return;
      setState(() => _note = 'Saved in ${Platform.isWindows ? 'Videos' : 'Movies'} › SoleXpro › Templates.');
      await OsOpen.revealFile(path);
    } catch (e) {
      if (mounted) setState(() => _note = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const color = MotionTemplatesDialog.color;
    final list = MotionTemplate.all.where((t) => t.group == _group).toList();
    Widget field(TextEditingController c, String label, {String hint = ''}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            controller: c,
            style: TextStyle(color: k.text, fontSize: 13),
            decoration: InputDecoration(isDense: true, labelText: label, hintText: hint),
            onChanged: (_) => _edited(),
          ),
        );

    return FeatureDialog(
      icon: CupertinoIcons.film,
      title: 'Motion templates',
      subtitle: 'Animated screens for welcome, offering, prayer, celebrations and seasons',
      color: color,
      width: 1180,
      child: SizedBox(
        height: 640,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // ---- the templates
          SizedBox(
            width: 470,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final g in MotionTemplate.groups) ChoiceChip(label: Text(g), selected: _group == g, onSelected: (_) => setState(() => _group = g)),
              ]),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 16 / 11.2, mainAxisSpacing: 10, crossAxisSpacing: 10),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final t = list[i];
                    final on = t.id == _tpl.id;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _pick(t),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        AspectRatio(
                          aspectRatio: 16 / 9,
                          child: Container(
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: on ? color : k.edge, width: on ? 2.5 : 1)),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: MotionTemplateView(spec: MotionSpec.of(t, church: _church.text.trim()), still: true),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: on ? k.text : k.muted, fontSize: 12, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
                      ]),
                    );
                  },
                ),
              ),
            ]),
          ),
          const SizedBox(width: 18),
          // ---- the chosen one, playing, with its words and colours
          Expanded(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: MotionTemplateView(key: ValueKey('preview$_replay${_tpl.id}'), spec: _spec, demoClock: true),
                  ),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Text(_tpl.name, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13)),
                  const Spacer(),
                  TextButton.icon(onPressed: () => setState(() => _replay++), icon: const Icon(Icons.replay_rounded, size: 16), label: const Text('Play again')),
                ]),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var i = 0; i < MotionPalette.all.length; i++)
                    Tooltip(
                      message: MotionPalette.all[i].name,
                      child: InkWell(
                        onTap: () => setState(() => _spec = _spec.copyWith(palette: i)),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: [MotionPalette.all[i].a, MotionPalette.all[i].accent]),
                            border: Border.all(color: _spec.palette == i ? Colors.white : Colors.transparent, width: 2.5),
                          ),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 10),
                field(_kicker, 'Small line on top'),
                field(_title, _tpl.style == MotionStyle.countdown ? 'Under the countdown' : 'Title'),
                field(_subtitle, 'Line under it'),
                field(_line, _tpl.lineHint.isEmpty ? 'Extra line (optional)' : _tpl.lineHint,
                    hint: _tpl.style == MotionStyle.countdown ? 'The countdown runs to this time today, e.g. 10:00' : ''),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: _church,
                    style: TextStyle(color: k.text, fontSize: 13),
                    decoration: const InputDecoration(isDense: true, labelText: 'Church name (at the bottom, remembered)'),
                    onChanged: (v) {
                      _box.write('motion_church', v.trim());
                      _edited();
                    },
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  CButton('Live now', icon: Icons.play_arrow_rounded, height: 34, color: k.red, filled: true, onPressed: () {
                    Presenter.to.goLive(ScheduleItem.motion(name: _name, media: _spec.media), 0);
                    setState(() => _note = 'Live on the screens.');
                  }),
                  CButton('Add to the schedule', icon: Icons.playlist_add_rounded, height: 34, color: k.green, onPressed: () {
                    Presenter.to.addToSchedule(ScheduleItem.motion(name: _name, media: _spec.media));
                    setState(() => _note = 'Added “$_name” to the schedule.');
                  }),
                  if (_saving == null) ...[
                    CButton('Save as video', icon: CupertinoIcons.film, height: 34, color: color, onPressed: _saveVideo),
                    DropdownButton<int>(
                      value: _seconds,
                      underline: const SizedBox.shrink(),
                      dropdownColor: k.panel,
                      style: TextStyle(color: k.text, fontSize: 12.5),
                      items: const [
                        DropdownMenuItem(value: 10, child: Text('10 s')),
                        DropdownMenuItem(value: 15, child: Text('15 s')),
                        DropdownMenuItem(value: 30, child: Text('30 s')),
                        DropdownMenuItem(value: 60, child: Text('1 min')),
                      ],
                      onChanged: (v) => setState(() => _seconds = v ?? 15),
                    ),
                  ] else ...[
                    SizedBox(width: 180, child: LinearProgressIndicator(value: _saving)),
                    Text('${((_saving ?? 0) * 100).round()}%', style: TextStyle(color: k.muted, fontSize: 12)),
                    TextButton(onPressed: () => _stop = true, child: const Text('Stop')),
                  ],
                ]),
                if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_note, style: TextStyle(color: k.muted, fontSize: 12.5))),
                const SizedBox(height: 6),
                Text('On the screens the template plays live, with your words, at full sharpness. “Save as video” makes an MP4 (1920×1080) '
                    'for WhatsApp, Instagram or other software; keep this window open while it saves.',
                    style: TextStyle(color: k.muted, fontSize: 11.5)),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
