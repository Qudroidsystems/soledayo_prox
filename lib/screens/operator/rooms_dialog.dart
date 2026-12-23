import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:qr/qr.dart' as qr;

import '../../core/cockpit.dart';
import '../../services/rooms.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'church_kit.dart';

/// Rooms & campuses: each overflow hall gets a link for its screens, and its own mode, line and delay.
/// A branch laptop can follow the main campus over the church server.
class RoomsDialog extends StatefulWidget {
  const RoomsDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const RoomsDialog());

  @override
  State<RoomsDialog> createState() => _RoomsDialogState();
}

class _RoomsDialogState extends State<RoomsDialog> {
  final rooms = Rooms.to;
  final _newRoom = TextEditingController();

  @override
  void dispose() {
    _newRoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return ChurchDialog(
      icon: CupertinoIcons.rectangle_stack_person_crop_fill,
      color: ChurchColors.rooms,
      title: 'Rooms & campuses',
      subtitle: 'Drive the screens in every hall from this laptop, or follow the main campus from a branch',
      width: 860,
      actions: [
        CButton('All rooms follow main', icon: CupertinoIcons.arrow_2_squarepath, onPressed: rooms.allFollow),
        CButton('Done', filled: true, color: ChurchColors.rooms, onPressed: () => Navigator.pop(context)),
      ],
      child: Obx(() {
        final list = rooms.rooms.toList();
        rooms.screens.length; // redraw when screens come and go
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (rooms.error.value.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(rooms.error.value, style: TextStyle(color: k.red))),
          Text(
            'On a smart TV, a laptop or a Mac mini in each room, open the room\'s link in a browser and make it full screen. '
            'The screens must be on the same network as this laptop.',
            style: TextStyle(color: k.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          for (final r in list) Padding(padding: const EdgeInsets.only(bottom: 10), child: _RoomCard(room: r)),
          Row(children: [
            Expanded(child: TextField(controller: _newRoom, decoration: const InputDecoration(isDense: true, hintText: 'New room: Foyer, Youth hall, Ikeja branch…'), onSubmitted: (_) => _add())),
            const SizedBox(width: 8),
            CButton('Add room', icon: CupertinoIcons.add, color: ChurchColors.rooms, onPressed: _add),
          ]),
          const ChurchHead('Campuses over the internet'),
          ChurchCard(
            color: ChurchColors.rooms,
            selected: rooms.following.value,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(CupertinoIcons.globe, color: ChurchColors.rooms),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('This laptop is at a branch: follow the main campus', style: TextStyle(color: k.text, fontWeight: FontWeight.w600)),
                    Text(
                      'The main campus shares what is live through the church server. Here it appears in this laptop\'s own themes. '
                      'Both laptops sign in to the same church server.',
                      style: TextStyle(color: k.muted, fontSize: 12),
                    ),
                  ]),
                ),
                Switch(value: rooms.following.value, activeThumbColor: ChurchColors.rooms, onChanged: rooms.setFollowing),
              ]),
              if (rooms.following.value) ...[
                const SizedBox(height: 8),
                Text(rooms.campusStatus.value, style: TextStyle(color: rooms.campusReady ? k.green : k.amber, fontSize: 12.5)),
                if (rooms.campusLast.value.isNotEmpty) Text('Last: ${rooms.campusLast.value}', style: TextStyle(color: k.muted, fontSize: 12)),
              ],
            ]),
          ),
        ]);
      }),
    );
  }

  void _add() {
    final n = _newRoom.text.trim();
    if (n.isEmpty) return;
    rooms.addRoom(n);
    _newRoom.clear();
  }
}

class _RoomCard extends StatefulWidget {
  const _RoomCard({required this.room});

  final Room room;

  @override
  State<_RoomCard> createState() => _RoomCardState();
}

class _RoomCardState extends State<_RoomCard> {
  late final _msg = TextEditingController(text: widget.room.message);
  late final _ticker = TextEditingController(text: widget.room.ticker);
  bool _open = false;

  @override
  void dispose() {
    _msg.dispose();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final rooms = Rooms.to;
    final r = widget.room;
    final c = Color(r.color);
    final urls = rooms.urlsFor(r);
    final n = rooms.screensIn(r.id);
    return ChurchCard(
      color: c,
      selected: r.mode != 'follow',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: n > 0 ? k.green : k.muted.withValues(alpha: 0.5), shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.name, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 15)),
              Text(n == 0 ? 'No screen open yet' : '$n screen${n == 1 ? '' : 's'} showing', style: TextStyle(color: k.muted, fontSize: 12)),
            ]),
          ),
          for (final m in Room.modes.entries)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: SoftChip(label: m.value, selected: r.mode == m.key, color: c, onTap: () => setState(() => rooms.update(r, mode: m.key))),
            ),
          IconButton(
            tooltip: _open ? 'Less' : 'Link, message, line and delay',
            onPressed: () => setState(() => _open = !_open),
            icon: AnimatedRotation(turns: _open ? 0.5 : 0, duration: const Duration(milliseconds: 200), child: Icon(CupertinoIcons.chevron_down, size: 16, color: k.muted)),
          ),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (urls.isNotEmpty) _qrBox(urls.first),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final u in urls.take(2))
                          Row(children: [
                            Expanded(child: SelectableText(u, style: TextStyle(color: c, fontSize: 13, fontWeight: FontWeight.w600))),
                            IconButton(
                              tooltip: 'Copy the link',
                              icon: Icon(CupertinoIcons.doc_on_doc, size: 16, color: k.muted),
                              onPressed: () => Clipboard.setData(ClipboardData(text: u)),
                            ),
                          ]),
                        if (urls.isEmpty) Text('This laptop is not on a network yet.', style: TextStyle(color: k.amber)),
                        const SizedBox(height: 8),
                        ChurchField(
                          controller: _msg,
                          label: 'Own message (shown in "Own message" mode)',
                          hint: 'Welcome to the overflow room · The service continues on the screen',
                          onChanged: (v) => rooms.update(r, message: v),
                        ),
                        const SizedBox(height: 8),
                        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Expanded(child: ChurchField(controller: _ticker, label: 'A line for this room only', hint: 'Parents of Tobi, please come to the children\'s church')),
                          const SizedBox(width: 6),
                          CButton('Show', color: c, height: 36, onPressed: () => rooms.update(r, ticker: _ticker.text)),
                          const SizedBox(width: 4),
                          CButton('Clear', height: 36, onPressed: () {
                            _ticker.clear();
                            rooms.update(r, ticker: '');
                          }),
                        ]),
                        const SizedBox(height: 8),
                        Row(children: [
                          CLabel('Delay', size: 11),
                          Expanded(
                            child: Slider(
                              value: r.delay.toDouble(),
                              max: 30,
                              divisions: 30,
                              activeColor: c,
                              label: '${r.delay} s',
                              onChanged: (v) => setState(() => rooms.update(r, delay: v.round())),
                            ),
                          ),
                          SizedBox(width: 44, child: Text('${r.delay} s', style: TextStyle(color: k.text))),
                          IconButton(
                            tooltip: 'Remove this room',
                            icon: Icon(CupertinoIcons.trash, size: 16, color: k.red),
                            onPressed: () => rooms.removeRoom(r),
                          ),
                        ]),
                      ]),
                    ),
                  ]),
                ),
        ),
      ]),
    );
  }

  Widget _qrBox(String data) {
    qr.QrImage? img;
    try {
      img = qr.QrImage(qr.QrCode.fromData(data: data, errorCorrectLevel: qr.QrErrorCorrectLevel.M));
    } catch (_) {}
    return Container(
      width: 130,
      height: 130,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: img == null ? null : CustomPaint(painter: QrPainter(img)),
    );
  }
}

/// Draws a QR code (dark modules) in its box.
class QrPainter extends CustomPainter {
  QrPainter(this.img, {this.color = const Color(0xFF151A3D)});

  final qr.QrImage img;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = img.moduleCount;
    final cell = size.width / n;
    final p = Paint()..color = color;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5), p);
      }
    }
  }

  @override
  bool shouldRepaint(QrPainter old) => old.img != img;
}
