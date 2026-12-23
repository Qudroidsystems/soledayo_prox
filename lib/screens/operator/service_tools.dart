import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/cockpit.dart';
import '../../widgets/motion.dart';
import 'audience_dialog.dart';
import 'motion_templates_dialog.dart';
import 'sermon_outline_dialog.dart';
import 'quote_cards_dialog.dart';
import 'preflight_dialog.dart';
import 'screens_dialog.dart';
import 'captions_dialog.dart';
import 'follow_dialog.dart';
import 'livestream_dialog.dart';
import 'band_dialog.dart';
import 'controllers_dialog.dart';
import 'imports_dialog.dart';
import 'sermon_summary_dialog.dart';
import 'song_reports_dialog.dart';

/// One of the service tools in the Tools window.
class ServiceTool {
  const ServiceTool(this.icon, this.title, this.subtitle, this.color, this.open);

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final void Function(BuildContext context) open;
}

/// Tools (top bar): captions, phones following along, livestream, band view, controllers, imports,
/// the sermon summary and song reports, as colourful tiles that fly in one after another.
class ServiceToolsDialog extends StatelessWidget {
  const ServiceToolsDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const ServiceToolsDialog());

  static List<ServiceTool> get tools => [
        ServiceTool(CupertinoIcons.checkmark_shield_fill, 'Ready for service?', 'Screens, media, microphone, internet, power: all checked', PreflightDialog.color, PreflightDialog.open),
        ServiceTool(CupertinoIcons.doc_richtext, 'Sermon notes', 'Word, PDF or WhatsApp notes become slides, scriptures in place', SermonOutlineDialog.color, SermonOutlineDialog.open),
        ServiceTool(CupertinoIcons.film, 'Motion templates', 'Animated welcome, offering, prayer, birthday and season screens', MotionTemplatesDialog.color, MotionTemplatesDialog.open),
        ServiceTool(CupertinoIcons.person_3_fill, 'Audience', 'Questions, prayer requests and live polls from phones', AudienceDialog.color, AudienceDialog.open),
        ServiceTool(CupertinoIcons.quote_bubble_fill, 'Quote cards', 'A line from the sermon as a picture for social media', QuoteCardsDialog.color, (c) => QuoteCardsDialog.open(c)),
        ServiceTool(CupertinoIcons.captions_bubble_fill, 'Live captions', 'Subtitles of the sermon, translated', CaptionsDialog.color, CaptionsDialog.open),
        ServiceTool(CupertinoIcons.qrcode_viewfinder, 'Follow along', 'A QR code for phones: verses, lyrics, notes', FollowDialog.color, FollowDialog.open),
        ServiceTool(CupertinoIcons.rectangle_on_rectangle, 'Screens & overlays', 'Logo in the corner, social line, timer, test patterns', ScreensDialog.color, ScreensDialog.open),
        ServiceTool(CupertinoIcons.dot_radiowaves_left_right, 'Livestream', 'NDI output and lower thirds for the stream', LivestreamDialog.color, LivestreamDialog.open),
        ServiceTool(CupertinoIcons.music_mic, 'Band view', 'Chords, key and next part for musicians', BandDialog.color, BandDialog.open),
        ServiceTool(CupertinoIcons.slider_horizontal_3, 'Controllers', 'Clickers, Stream Deck, MIDI pads, foot pedals', ControllersDialog.color, ControllersDialog.open),
        ServiceTool(CupertinoIcons.tray_arrow_down_fill, 'Imports', 'Planning Center plans, PowerPoint, Keynote, PDF', ImportsDialog.color, ImportsDialog.open),
        ServiceTool(CupertinoIcons.doc_text_fill, 'Sermon summary', 'After the service: summary and scriptures to share', SermonSummaryDialog.color, SermonSummaryDialog.open),
        ServiceTool(CupertinoIcons.chart_bar_alt_fill, 'Song reports', 'CCLI usage for your licence report', SongReportsDialog.color, SongReportsDialog.open),
      ];

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final list = tools;
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        ShaderMask(
          shaderCallback: (r) => LinearGradient(colors: [k.brand, k.accent]).createShader(r),
          child: const Icon(CupertinoIcons.square_grid_2x2_fill, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Text('Service tools', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 720,
        child: GridView.count(
          shrinkWrap: true,
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 3.4,
          children: [
            for (var i = 0; i < list.length; i++) _Tile(tool: list[i], index: i),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({required this.tool, required this.index});

  final ServiceTool tool;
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
    final c2 = Color.lerp(t.color, k.accent, 0.5)!;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + 60 * widget.index),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child)),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () => t.open(context),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(colors: [t.color.withValues(alpha: _hover ? 0.26 : 0.16), c2.withValues(alpha: _hover ? 0.12 : 0.06)]),
              border: Border.all(color: t.color.withValues(alpha: _hover ? 0.7 : 0.35)),
              boxShadow: [if (_hover) BoxShadow(color: t.color.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 6))],
            ),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(colors: [t.color, c2], begin: Alignment.topLeft, end: Alignment.bottomRight),
                ),
                child: Icon(t.icon, color: Colors.white, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.title, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(t.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12)),
                ]),
              ),
              AnimatedSlide(
                offset: Offset(_hover ? 0.15 : 0, 0),
                duration: const Duration(milliseconds: 180),
                child: Icon(CupertinoIcons.chevron_right, size: 16, color: t.color),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
