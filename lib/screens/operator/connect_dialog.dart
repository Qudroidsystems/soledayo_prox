import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/account.dart';
import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/models.dart';
import '../../data/song_import.dart';
import '../../services/connect_hub.dart';
import '../../services/media_store.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';

/// What happens when the media team accepts something sent in from Connect.
class ConnectActions {
  ConnectActions._();

  /// The library song with this title, if there is one.
  static Song? findSong(String title) {
    final t = title.trim().toLowerCase();
    for (final s in Presenter.to.songs) {
      if (s.title.trim().toLowerCase() == t) return s;
    }
    return null;
  }

  /// Labels in the order the choir sings ("V1 C V2 C B" → "Verse 1, Chorus, Verse 2, …").
  static List<String> arrangement(Song s, List<String> codes) {
    final out = <String>[];
    for (final c in codes) {
      for (final sec in s.sections) {
        if (SongSection.codeFor(sec.label).toUpperCase() == c.toUpperCase()) {
          out.add(sec.label);
          break;
        }
      }
    }
    return out;
  }

  /// Adds the song to the schedule (from the library, or made from the words sent); returns what to tell the sender.
  static Future<String?> acceptSong(ConnectItem it) async {
    final p = Presenter.to;
    var song = findSong(it.title);
    if (song == null) {
      if (it.body.trim().isEmpty) return null;
      final made = SongImport.parse('${it.title}.txt', it.body);
      if (made == null) return null;
      song = await p.saveSong(made.copyWith(title: it.title));
      if (song == null) return null;
    }
    final order = arrangement(song, it.order);
    final item = ScheduleItem.song(song);
    p.addToSchedule(order.isEmpty ? item : item.copyWith(subtitle: '${song.author} · ${it.order.join(' ')}'.replaceFirst(RegExp(r'^ · '), '')));
    if (order.isNotEmpty && order.join('|') != song.arrangement.join('|')) {
      await p.saveSong(song.copyWith(arrangement: order));
    }
    return 'Added to the schedule${it.when.isEmpty ? '' : ' (${it.when})'}';
  }

  /// Adds the announcement to the schedule (picture slide, then the words) and, if asked, to the LED wall.
  static Future<String?> acceptAnnouncement(ConnectItem it, {bool led = false}) async {
    final p = Presenter.to;
    String media = '';
    if (it.hasPicture) {
      final bytes = await ConnectHub.to.picture(it);
      if (bytes != null && bytes.isNotEmpty) {
        try {
          final m = await MediaStore.importBytes('connect_${it.id}.jpg', bytes);
          media = m.file;
          await p.refreshMedia();
        } catch (_) {}
      }
    }
    final text = it.body.trim().isEmpty ? it.title : '${it.title}\n${it.body.trim()}';
    final slides = [
      if (media.isNotEmpty) SlideData(group: it.title, text: '', media: media, mediaType: 'image'),
      SlideData(group: 'Announcement', text: text, footer: it.until.isEmpty ? '' : 'Until ${it.until}'),
    ];
    p.addToSchedule(ScheduleItem(id: ScheduleItem.newId(), kind: ScheduleKind.presentation, title: it.title, subtitle: 'Announcement · from ${it.from}', slides: slides));
    var where = 'Added to the schedule';
    if (led && Get.isRegistered<LedWall>()) {
      final n = LedWall.to.addAnnouncement(it.title, it.body, media: media, mediaType: media.isEmpty ? '' : 'image');
      if (n > 0) where += ' and the LED announcements';
    }
    return where;
  }
}

/// Connect: songs and announcements sent in from phones, and the team chat.
class ConnectDialog extends StatefulWidget {
  const ConnectDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ConnectDialog());

  @override
  State<ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<ConnectDialog> {
  final hub = ConnectHub.to;
  final _chat = TextEditingController();
  bool _urgent = false;
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    // Clear the unread badge after the first frame, not during the build.
    // Doing it here directly notified the Obx that shows the badge while the
    // dialog was still mounting, which caused the "setState() called during build" error.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) hub.markRead();
    });
    hub.refresh();
  }

  @override
  void dispose() {
    _chat.dispose();
    super.dispose();
  }

  Future<void> _do(ConnectItem it, Future<String?> Function() accept) async {
    setState(() => _busy.add(it.id));
    try {
      final reply = await accept();
      if (reply == null) {
        Presenter.to.say('Could not add ${it.title}: no words were sent and it is not in the library');
      } else {
        await hub.review(it, 'accepted', reply: reply);
      }
    } catch (e) {
      Presenter.to.say('Could not answer: $e');
    }
    if (mounted) setState(() => _busy.remove(it.id));
  }

  Future<void> _return(ConnectItem it) async {
    final reason = TextEditingController();
    final ok = await showSmoothDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Send back "${it.title}"'),
        content: SizedBox(
          width: 420,
          child: TextField(controller: reason, autofocus: true, decoration: const InputDecoration(labelText: 'Why (they see this)', hintText: 'We already have three songs after the offering')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send back')),
        ],
      ),
    );
    if (ok == true) await hub.review(it, 'returned', reply: reason.text.trim());
    reason.dispose();
  }

  Future<void> _send() async {
    final t = _chat.text.trim();
    if (t.isEmpty) return;
    _chat.clear();
    try {
      await hub.say(t, urgent: _urgent);
      setState(() => _urgent = false);
    } catch (e) {
      Presenter.to.say('$e');
    }
  }

  Widget _card(Cockpit k, ConnectItem it) {
    final tag = it.isSong ? ('SONG', const Color(0xFFB7AEFF)) : ('ANNOUNCEMENT', const Color(0xFF7DD3FC));
    final busy = _busy.contains(it.id);
    final inLibrary = it.isSong && ConnectActions.findSong(it.title) != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(10), border: Border.all(color: it.waiting ? k.amber : k.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CTag(tag.$1, color: tag.$2),
          const SizedBox(width: 8),
          Expanded(child: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 15))),
          Text('${it.from}${it.department.isEmpty ? '' : ' · ${it.department}'}', style: TextStyle(color: k.muted, fontSize: 12)),
        ]),
        const SizedBox(height: 6),
        Text(
          [
            if (it.serviceDate.isNotEmpty) it.serviceDate,
            if (it.when.isNotEmpty) it.when,
            if (it.order.isNotEmpty) it.order.join(' '),
            if (it.show.isNotEmpty) 'Show: ${it.show.join(', ')}',
            if (it.until.isNotEmpty) 'until ${it.until}',
            if (it.note.isNotEmpty) '“${it.note}”',
          ].join(' · '),
          style: TextStyle(color: k.text.withValues(alpha: 0.8), fontSize: 13),
        ),
        if (!it.isSong && it.body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(it.body, style: TextStyle(color: k.muted, fontSize: 13))),
        if (it.isSong)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(inLibrary ? 'In the library' : (it.body.isEmpty ? 'Not in the library and no words sent' : 'New song: words sent'),
                style: TextStyle(color: inLibrary ? k.green : (it.body.isEmpty ? k.red : k.amber), fontSize: 12)),
          ),
        if (it.hasPicture) Padding(padding: const EdgeInsets.only(top: 4), child: Text('With a picture', style: TextStyle(color: k.cyan, fontSize: 12))),
        const SizedBox(height: 8),
        if (!it.waiting)
          Text('${it.status == 'accepted' ? 'Accepted' : 'Sent back'}${it.reply.isEmpty ? '' : ': ${it.reply}'}',
              style: TextStyle(color: it.status == 'accepted' ? k.green : k.muted, fontSize: 12))
        else if (busy)
          const SizedBox(height: 32, child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
        else
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (it.isSong) CButton('Add to the schedule', icon: Icons.playlist_add_rounded, color: k.amber, filled: true, height: 32, onPressed: () => _do(it, () => ConnectActions.acceptSong(it))),
            if (!it.isSong) ...[
              CButton('Add to the schedule', icon: Icons.playlist_add_rounded, color: k.amber, filled: true, height: 32, onPressed: () => _do(it, () => ConnectActions.acceptAnnouncement(it))),
              CButton('Schedule + LED wall', icon: Icons.view_quilt_outlined, height: 32, onPressed: () => _do(it, () => ConnectActions.acceptAnnouncement(it, led: true))),
            ],
            CButton('Send back', height: 32, onPressed: () => _return(it)),
          ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AlertDialog(
      backgroundColor: k.bg,
      title: Row(children: [
        Icon(Icons.phone_iphone_rounded, color: k.amber),
        const SizedBox(width: 10),
        Text('Connect', style: TextStyle(color: k.text)),
        const SizedBox(width: 12),
        Obx(() => hub.error.value.isEmpty ? const SizedBox.shrink() : Flexible(child: Text(hub.error.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.red, fontSize: 12)))),
      ]),
      content: SizedBox(
        width: 1040,
        height: 600,
        child: !hub.active
            ? Center(child: Text('Sign in to the church server (top bar › account) to receive songs and announcements from phones.', style: TextStyle(color: k.muted)))
            : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Obx(() => CLabel(hub.can('inbox.review') ? 'Sent in · ${hub.waiting.value} waiting' : 'Your role cannot review songs and announcements')),
              const SizedBox(height: 8),
              Expanded(
                child: Obx(() => hub.inbox.isEmpty
                    ? Center(child: Text('Nothing sent in yet. The choir and ushers send from the SOLEDAYO Connect app.', textAlign: TextAlign.center, style: TextStyle(color: k.muted)))
                    : ListView(children: [for (final it in hub.inbox) _card(k, it)])),
              ),
            ]),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 2,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const CLabel('Team chat'),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: k.panel, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.line)),
                  child: Obx(() {
                    final me = Account.to.name.value;
                    final list = hub.messages.reversed.toList();
                    return ListView.builder(
                      reverse: true,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final m = list[i];
                        final mine = m.name == me;
                        return Align(
                          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            constraints: const BoxConstraints(maxWidth: 320),
                            decoration: BoxDecoration(
                              color: m.urgent ? k.red.withValues(alpha: 0.15) : (mine ? k.amber.withValues(alpha: 0.15) : k.bezel),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: m.urgent ? k.red : Colors.transparent),
                            ),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              if (!mine) Text('${m.name}${m.label.isEmpty ? '' : ' · ${m.label}'}${m.urgent ? ' · URGENT' : ''}', style: TextStyle(color: m.urgent ? k.red : k.cyan, fontSize: 11, fontWeight: FontWeight.w600)),
                              Text(m.text, style: TextStyle(color: k.text, fontSize: 13)),
                            ]),
                          ),
                        );
                      },
                    );
                  }),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _chat,
                    decoration: const InputDecoration(isDense: true, hintText: 'Message the pastor and the team'),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                if (hub.can('chat.urgent'))
                  IconButton(
                    tooltip: 'Urgent',
                    onPressed: () => setState(() => _urgent = !_urgent),
                    icon: Icon(Icons.priority_high_rounded, color: _urgent ? k.red : k.muted),
                  ),
                IconButton(tooltip: 'Send', onPressed: _send, icon: Icon(Icons.send_rounded, color: k.cyan)),
              ]),
            ]),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}