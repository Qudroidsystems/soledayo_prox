import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/follow_along.dart';
import '../../services/service_log.dart';
import '../../widgets/cockpit_widgets.dart';
import 'feature_kit.dart';

/// Follow along on phones: the QR code, showing it on the main screen, and what phones see.
class FollowDialog extends StatefulWidget {
  const FollowDialog({super.key});

  static const color = Color(0xFF8A5CF6);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const FollowDialog());

  @override
  State<FollowDialog> createState() => _FollowDialogState();
}

class _FollowDialogState extends State<FollowDialog> {
  late final _caption = TextEditingController(text: FollowAlong.to.caption.value);
  late final _url = TextEditingController(text: FollowAlong.to.customUrl.value);

  @override
  void dispose() {
    _caption.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final f = FollowAlong.to;
    const color = FollowDialog.color;
    return FeatureDialog(
      icon: CupertinoIcons.qrcode_viewfinder,
      title: 'Follow along on phones',
      subtitle: 'Members scan a code to see the live verse and lyrics, the sermon, and keep notes',
      color: color,
      width: 700,
      child: Obx(() {
        final log = ServiceLog.to;
        log.entries.length;
        return SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // The code itself, with a soft colourful glow.
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(colors: [Color(0xFF5B67E8), color, Color(0xFFFF8A3D)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 8))],
                ),
                child: QrCode(f.url, size: 190),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('On the church Wi-Fi, members open:', style: TextStyle(color: k.muted, fontSize: 12.5)),
                  const SizedBox(height: 4),
                  SelectableText(f.url, style: const TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 15)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    Annunciator(f.phones.value == 1 ? '1 phone following' : '${f.phones.value} phones following', color: f.phones.value > 0 ? k.green : k.muted),
                    Annunciator('${log.scriptures.length} scriptures · ${log.songs.length} songs so far', color: k.brand),
                  ]),
                  const SizedBox(height: 10),
                  for (final line in const [
                    'The verse or lyrics on the screen, as they change',
                    'Every scripture of the service, to save',
                    'The sermon as captions, in their language',
                    'Notes that stay on their phone, to copy or share',
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(children: [
                        const Icon(CupertinoIcons.checkmark_circle_fill, size: 15, color: color),
                        const SizedBox(width: 6),
                        Expanded(child: Text(line, style: TextStyle(color: k.text, fontSize: 12.5))),
                      ]),
                    ),
                ]),
              ),
            ]),
            FSection('On the main screen', color: color),
            FSwitch('Show the QR code on the main screen', 'A small card in a corner, over the slides', f.qrOnMain.value, f.setQrOnMain, color: color),
            FChoice<String>(
              label: 'Corner',
              options: const [('br', 'Bottom right'), ('bl', 'Bottom left'), ('tr', 'Top right'), ('tl', 'Top left')],
              value: f.corner.value,
              onChanged: f.setCorner,
              color: color,
            ),
            Row(children: [
              SizedBox(width: 130, child: Text('Words', style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13))),
              Expanded(
                child: TextField(
                  controller: _caption,
                  style: TextStyle(color: k.text, fontSize: 13),
                  decoration: const InputDecoration(isDense: true, hintText: 'Scan to follow along'),
                  onSubmitted: f.setCaption,
                  onChanged: f.setCaption,
                ),
              ),
            ]),
            FSection('Address', color: k.brand),
            Text('Phones must be on the same Wi-Fi as this laptop. If your church gives the laptop a fixed name or a public link, put it here.',
                style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(height: 6),
            TextField(
              controller: _url,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: const InputDecoration(isDense: true, hintText: 'Leave empty to use this laptop’s address'),
              onChanged: f.setCustomUrl,
            ),
            FSection('Service', color: k.accent),
            Row(children: [
              Expanded(
                child: Text('Started ${TimeOfDay.fromDateTime(log.started.value).format(context)} · phones see the scriptures from this service',
                    style: TextStyle(color: k.muted, fontSize: 12.5)),
              ),
              CButton('Start a new service', icon: CupertinoIcons.arrow_counterclockwise, height: 34, onPressed: log.newService),
            ]),
          ]),
        );
      }),
    );
  }
}
