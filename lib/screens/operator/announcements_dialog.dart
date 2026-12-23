import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/announcements.dart';
import '../../services/card_painter.dart';
import '../../services/media_store.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'church_kit.dart';

/// The announcements loop: notices, this week's birthdays and anniversaries, and a countdown to the
/// service, going round by themselves before the service.
class AnnouncementsDialog extends StatefulWidget {
  const AnnouncementsDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const AnnouncementsDialog());

  @override
  State<AnnouncementsDialog> createState() => _AnnouncementsDialogState();
}

class _AnnouncementsDialogState extends State<AnnouncementsDialog> {
  final a = Announcements.to;
  int _sel = 0;
  final _kicker = TextEditingController();
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _until = TextEditingController();
  late final _start = TextEditingController(text: a.startAt.value);
  late final _label = TextEditingController(text: a.countdownLabel.value);
  final _person = TextEditingController();
  int _month = DateTime.now().month, _day = DateTime.now().day;
  String _kind = 'birthday';
  String _tab = 'notices';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_kicker, _title, _body, _until, _start, _label, _person]) {
      c.dispose();
    }
    super.dispose();
  }

  Announcement? get _cur => _sel >= 0 && _sel < a.items.length ? a.items[_sel] : null;

  void _load() {
    final c = _cur;
    _kicker.text = c?.kicker ?? '';
    _title.text = c?.title ?? '';
    _body.text = c?.body ?? '';
    _until.text = c?.until ?? '';
  }

  void _edit(void Function(Announcement) f) {
    final c = _cur;
    if (c == null) return;
    setState(() => f(c));
    a.save();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return ChurchDialog(
      icon: CupertinoIcons.speaker_2_fill,
      color: ChurchColors.announcements,
      title: 'Announcements loop',
      subtitle: 'Notices, birthdays and a countdown to the service, going round by themselves',
      width: 920,
      actions: [
        Obx(() => a.running.value
            ? CButton('Stop the loop', icon: CupertinoIcons.stop_fill, color: k.red, onPressed: a.stop)
            : CButton(
                a.building.value ? 'Making slides…' : 'Start the loop on the screens',
                icon: CupertinoIcons.play_fill,
                filled: true,
                color: ChurchColors.announcements,
                onPressed: a.building.value ? null : _startLoop,
              )),
        CButton('Done', onPressed: () => Navigator.pop(context)),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          for (final t in const {'notices': 'Notices', 'people': 'Birthdays & anniversaries', 'timing': 'Countdown & timing'}.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: SoftChip(label: t.value, selected: _tab == t.key, color: ChurchColors.announcements, onTap: () => setState(() => _tab = t.key)),
            ),
          const Spacer(),
          Obx(() => Text(
                a.running.value ? 'Running · ${a.slideCount.value} slides' : '${a.specs().length} slides ready',
                style: TextStyle(color: a.running.value ? k.green : k.muted, fontSize: 12.5),
              )),
        ]),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(
            key: ValueKey(_tab),
            child: switch (_tab) { 'people' => _people(k), 'timing' => _timing(k), _ => _notices(k) },
          ),
        ),
      ]),
    );
  }

  Widget _notices(Cockpit k) {
    final c = _cur;
    return Obx(() {
      final list = a.items.toList();
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 260,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ReorderableListView(
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              onReorder: (o, n) {
                if (n > o) n--;
                final x = a.items.removeAt(o);
                a.items.insert(n, x);
                a.save();
                setState(() => _sel = n);
              },
              children: [
                for (var i = 0; i < list.length; i++)
                  Padding(
                    key: ValueKey(list[i].id),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ChurchCard(
                      color: CardScheme.at(list[i].scheme).glow,
                      selected: i == _sel,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      onTap: () => setState(() {
                        _sel = i;
                        _load();
                      }),
                      child: Row(children: [
                        ReorderableDragStartListener(index: i, child: Icon(Icons.drag_indicator, size: 16, color: k.muted)),
                        const SizedBox(width: 6),
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(colors: [CardScheme.at(list[i].scheme).from, CardScheme.at(list[i].scheme).glow]),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(list[i].title.isEmpty ? '(no title)' : list[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: list[i].current ? k.text : k.muted, decoration: list[i].current ? null : TextDecoration.lineThrough)),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
            CButton('Add a notice', icon: CupertinoIcons.add, color: ChurchColors.announcements, onPressed: () {
              a.items.add(a.blank());
              a.save();
              setState(() {
                _sel = a.items.length - 1;
                _load();
              });
            }),
          ]),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: c == null
              ? Padding(padding: const EdgeInsets.all(30), child: Text('Add a notice to begin.', style: TextStyle(color: k.muted)))
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: CardPreview(spec: CardSpec(kicker: c.kicker, title: c.title.isEmpty ? 'Title' : c.title, body: c.body, picture: c.picture, scheme: c.scheme), width: 520)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(flex: 2, child: ChurchField(controller: _kicker, label: 'Label', hint: 'Announcement · This week · Welcome', onChanged: (v) => _edit((x) => x.kicker = v))),
                    const SizedBox(width: 10),
                    Expanded(flex: 5, child: ChurchField(controller: _title, label: 'Title', hint: 'Youth conference', onChanged: (v) => _edit((x) => x.title = v))),
                  ]),
                  const SizedBox(height: 8),
                  ChurchField(controller: _body, label: 'Words', hint: 'Friday 6 pm in the main hall. Register at the welcome desk.', lines: 3, onChanged: (v) => _edit((x) => x.body = v)),
                  const SizedBox(height: 10),
                  Row(children: [
                    const CLabel('Colours', size: 11),
                    const SizedBox(width: 10),
                    for (var i = 0; i < CardScheme.all.length; i++)
                      Tooltip(
                        message: CardScheme.all[i].name,
                        child: GestureDetector(
                          onTap: () => _edit((x) => x.scheme = i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            margin: const EdgeInsets.only(right: 6),
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(colors: [CardScheme.all[i].from, CardScheme.all[i].to, CardScheme.all[i].glow]),
                              border: Border.all(color: c.scheme == i ? k.text : Colors.transparent, width: 2.5),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    SoftChip(
                      icon: CupertinoIcons.photo,
                      label: c.picture.isEmpty ? 'Add a picture' : 'Change picture',
                      color: ChurchColors.announcements,
                      onTap: () => _pickPicture(c),
                    ),
                    if (c.picture.isNotEmpty)
                      IconButton(tooltip: 'No picture', onPressed: () => _edit((x) => x.picture = ''), icon: Icon(CupertinoIcons.xmark_circle, size: 18, color: k.muted)),
                  ]),
                  const SizedBox(height: 8),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    ChurchField(controller: _until, label: 'Show until (yyyy-mm-dd, empty = always)', hint: '2026-12-24', width: 240, onChanged: (v) => _edit((x) => x.until = v.trim())),
                    const SizedBox(width: 12),
                    Row(children: [
                      Switch(value: c.on, activeThumbColor: ChurchColors.announcements, onChanged: (v) => _edit((x) => x.on = v)),
                      Text('In the loop', style: TextStyle(color: k.text)),
                    ]),
                    const Spacer(),
                    CButton('Delete', icon: CupertinoIcons.trash, color: k.red, height: 36, onPressed: () {
                      a.items.removeAt(_sel);
                      a.save();
                      setState(() {
                        _sel = (_sel - 1).clamp(0, a.items.length);
                        _load();
                      });
                    }),
                  ]),
                ]),
        ),
      ]);
    });
  }

  Future<void> _pickPicture(Announcement c) async {
    final media = Presenter.to.media.where((m) => m.type == 'image').toList();
    final picked = await showSmoothDialog<String>(
      context: context,
      builder: (ctx) {
        final k = Cockpit.of(ctx);
        return AlertDialog(
          backgroundColor: k.panel,
          title: Text('Choose a picture', style: TextStyle(color: k.text)),
          content: SizedBox(
            width: 640,
            height: 420,
            child: media.isEmpty
                ? Center(child: Text('Add pictures to the media library first (Library › Media).', style: TextStyle(color: k.muted)))
                : GridView.count(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 16 / 10,
                    children: [
                      for (final m in media)
                        InkWell(
                          onTap: () => Navigator.pop(ctx, m.file),
                          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(MediaStore.pathOf(m.file)), fit: BoxFit.cover, cacheWidth: 300)),
                        ),
                    ],
                  ),
          ),
        );
      },
    );
    if (picked != null) _edit((x) => x.picture = picked);
  }

  Widget _people(Cockpit k) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return Obx(() {
      final week = a.thisWeek;
      final list = a.celebrations.toList()..sort((x, y) => x.month != y.month ? x.month - y.month : x.day - y.day);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Switch(value: a.birthdays.value, activeThumbColor: ChurchColors.announcements, onChanged: (v) {
            a.birthdays.value = v;
            a.save();
          }),
          Expanded(child: Text('Celebrate this week\'s birthdays and anniversaries in the loop (${week.length} this week)', style: TextStyle(color: k.text))),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: ChurchField(controller: _person, label: 'Name', hint: 'Sister Funmi Adeyemi · Mr & Mrs Okafor')),
          const SizedBox(width: 8),
          DropdownButton<int>(value: _month, items: [for (var i = 1; i <= 12; i++) DropdownMenuItem(value: i, child: Text(months[i - 1]))], onChanged: (v) => setState(() => _month = v ?? 1)),
          const SizedBox(width: 6),
          DropdownButton<int>(value: _day, items: [for (var i = 1; i <= 31; i++) DropdownMenuItem(value: i, child: Text('$i'))], onChanged: (v) => setState(() => _day = v ?? 1)),
          const SizedBox(width: 6),
          DropdownButton<String>(
            value: _kind,
            items: const [DropdownMenuItem(value: 'birthday', child: Text('Birthday')), DropdownMenuItem(value: 'anniversary', child: Text('Anniversary'))],
            onChanged: (v) => setState(() => _kind = v ?? 'birthday'),
          ),
          const SizedBox(width: 8),
          CButton('Add', icon: CupertinoIcons.add, color: ChurchColors.announcements, height: 38, onPressed: () {
            if (_person.text.trim().isEmpty) return;
            a.celebrations.add(Celebration(name: _person.text.trim(), month: _month, day: _day, kind: _kind));
            a.save();
            _person.clear();
          }),
        ]),
        const SizedBox(height: 12),
        if (list.isEmpty) Text('No one added yet.', style: TextStyle(color: k.muted)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in list)
            Chip(
              backgroundColor: week.contains(c) ? ChurchColors.announcements.withValues(alpha: 0.2) : k.chip,
              side: BorderSide(color: week.contains(c) ? ChurchColors.announcements : k.edge),
              avatar: Icon(c.kind == 'birthday' ? CupertinoIcons.gift_fill : CupertinoIcons.heart_fill, size: 15, color: ChurchColors.announcements),
              label: Text('${c.name} · ${c.day} ${months[c.month - 1]}', style: TextStyle(color: k.text, fontSize: 12.5)),
              onDeleted: () {
                a.celebrations.remove(c);
                a.save();
              },
            ),
        ]),
        if (week.isNotEmpty) ...[
          const ChurchHead('This week\'s slide'),
          Center(child: CardPreview(spec: a.specs().lastWhere((s) => s.kicker.startsWith('Happy'), orElse: () => a.specs().last), width: 420)),
        ],
      ]);
    });
  }

  Widget _timing(Cockpit k) {
    return Obx(() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const CLabel('Each slide stays', size: 11),
            Expanded(
              child: Slider(
                value: a.seconds.value.toDouble().clamp(3, 30),
                min: 3,
                max: 30,
                divisions: 27,
                activeColor: ChurchColors.announcements,
                label: '${a.seconds.value} s',
                onChanged: (v) {
                  a.seconds.value = v.round();
                  a.save();
                },
              ),
            ),
            SizedBox(width: 40, child: Text('${a.seconds.value} s', style: TextStyle(color: k.text))),
          ]),
          Row(children: [
            Switch(value: a.animated.value, activeThumbColor: ChurchColors.announcements, onChanged: (v) {
              a.animated.value = v;
              a.save();
            }),
            Text('Animated slides', style: TextStyle(color: k.text)),
            const SizedBox(width: 12),
            if (a.animated.value)
              DropdownButton<String>(
                value: a.motionId.value,
                underline: const SizedBox.shrink(),
                dropdownColor: k.panel,
                style: TextStyle(color: k.text, fontSize: 13),
                items: [for (final e in Announcements.motionLooks.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) {
                  if (v == null) return;
                  a.motionId.value = v;
                  a.save();
                },
              ),
          ]),
          if (a.animated.value)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 6),
              child: Text('Each announcement comes in with moving words and background (Tools › Motion templates style). Ones with a picture stay as cards.',
                  style: TextStyle(color: k.muted, fontSize: 11.5)),
            ),
          Row(children: [
            Switch(value: a.showCountdown.value, activeThumbColor: ChurchColors.announcements, onChanged: (v) {
              a.showCountdown.value = v;
              a.save();
            }),
            Text('Show a countdown on the main screen', style: TextStyle(color: k.text)),
          ]),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            ChurchField(controller: _start, label: 'Service starts at (24h)', hint: '09:00', width: 160, onChanged: (v) {
              a.startAt.value = v.trim();
              a.save();
            }),
            const SizedBox(width: 12),
            Expanded(
              child: ChurchField(controller: _label, label: 'Countdown words', hint: 'Service starts in', onChanged: (v) {
                a.countdownLabel.value = v;
                a.save();
              }),
            ),
          ]),
          const SizedBox(height: 6),
          Text('Starting now, the countdown runs for ${_fmt(a.untilStart())}. If the time has passed, it runs for ${a.minutes.value} minutes.',
              style: TextStyle(color: k.muted, fontSize: 12)),
          const ChurchHead('When the countdown ends'),
          Wrap(spacing: 8, children: [
            for (final e in const {'logo': 'Show the logo', 'first': 'First item of the service goes live', 'keep': 'Keep looping'}.entries)
              SoftChip(label: e.value, selected: a.atEnd.value == e.key, color: ChurchColors.announcements, onTap: () {
                a.atEnd.value = e.key;
                a.save();
              }),
          ]),
          const SizedBox(height: 6),
          Text('The loop also stops by itself when you put anything else on the screens.', style: TextStyle(color: k.muted, fontSize: 12)),
        ]));
  }

  static String _fmt(Duration d) => d.inHours > 0 ? '${d.inHours} h ${d.inMinutes % 60} min' : '${d.inMinutes} min';

  Future<void> _startLoop() async {
    final err = await a.start();
    if (!mounted) return;
    Presenter.to.say(err ?? 'Announcements are going round on the screens');
  }
}
