import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/announcements.dart';
import '../../services/rooms.dart';
import '../../services/team.dart';
import '../../widgets/motion.dart';
import 'announcements_dialog.dart';
import 'backup_dialog.dart';
import 'bible_packs_dialog.dart';
import 'church_kit.dart';
import 'giving_dialog.dart';
import 'rooms_dialog.dart';
import 'sermon_archive_dialog.dart';
import 'team_dialog.dart';

class _Tool {
  const _Tool(this.icon, this.title, this.subtitle, this.color, this.open, {this.badge});

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Future<void> Function(BuildContext) open;
  final String Function()? badge;
}

/// Church (top bar): rooms and campuses, Bible packs, the announcements loop, the team, backup,
/// giving and the sermon archive, as colourful tiles that fly in one after another.
class ChurchToolsDialog extends StatelessWidget {
  const ChurchToolsDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ChurchToolsDialog());

  static final _tools = <_Tool>[
    _Tool(CupertinoIcons.rectangle_stack_person_crop_fill, 'Rooms & campuses', 'Overflow halls and branches from one laptop', ChurchColors.rooms, RoomsDialog.open,
        badge: () => Rooms.to.screens.isEmpty ? '' : '${Rooms.to.screens.length} on'),
    _Tool(CupertinoIcons.book_fill, 'Bible packs', 'Yorùbá, Igbo, Hausa and more, offline', ChurchColors.bibles, BiblePacksDialog.open),
    _Tool(CupertinoIcons.speaker_2_fill, 'Announcements loop', 'Notices, birthdays and a countdown', ChurchColors.announcements, AnnouncementsDialog.open,
        badge: () => Announcements.to.running.value ? 'Running' : ''),
    _Tool(CupertinoIcons.person_2_fill, 'Team & activity', 'Logins for media, music and pastors', ChurchColors.team, TeamDialog.open,
        badge: () => Team.to.enabled.value ? (Team.to.current.value?.name ?? 'Locked') : ''),
    _Tool(CupertinoIcons.cloud_upload_fill, 'Backup & sync', 'Songs, themes and services, safe and shared', ChurchColors.backup, BackupDialog.open),
    _Tool(CupertinoIcons.qrcode, 'Giving slide', 'Bank details and a QR code to give', ChurchColors.giving, GivingDialog.open),
    _Tool(CupertinoIcons.archivebox_fill, 'Sermon archive', 'Past sermons, verses and recordings', ChurchColors.sermons, SermonArchiveDialog.open),
  ];

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        ShaderMask(
          shaderCallback: (r) => LinearGradient(colors: [k.brand, k.accent]).createShader(r),
          child: const Icon(CupertinoIcons.building_2_fill, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Text('Church', style: TextStyle(color: k.text)),
        const Spacer(),
        IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.close_rounded, color: k.muted)),
      ]),
      content: SizedBox(
        width: 720,
        child: GridView.count(
          shrinkWrap: true,
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 3.4,
          children: [for (var i = 0; i < _tools.length; i++) _Tile(tool: _tools[i], index: i)],
        ),
      ),
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({required this.tool, required this.index});

  final _Tool tool;
  final int index;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final t = widget.tool;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + widget.index * 60),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child)),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedScale(
          scale: _hover ? 1.02 : 1,
          duration: const Duration(milliseconds: 160),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                colors: [t.color.withValues(alpha: _hover ? 0.24 : 0.14), t.color.withValues(alpha: 0.04)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: t.color.withValues(alpha: _hover ? 0.7 : 0.3)),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  final nav = Navigator.of(context);
                  final host = nav.context; // stays when this window closes
                  nav.pop();
                  t.open(host);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: LinearGradient(colors: [t.color, Color.lerp(t.color, k.accent, 0.4)!]),
                      ),
                      child: Icon(t.icon, color: Colors.white, size: 21),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t.title, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14.5)),
                        const SizedBox(height: 2),
                        Text(t.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
                      ]),
                    ),
                    if (t.badge != null)
                      Obx(() {
                        final b = t.badge!();
                        return b.isEmpty
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(color: t.color, borderRadius: BorderRadius.circular(20)),
                                child: Text(b, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                              );
                      }),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
