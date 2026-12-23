import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/account.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/storage.dart';
import '../../services/live_captions.dart';
import '../../services/live_stream.dart';
import '../../services/ndi.dart';
import '../../services/output_service.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/lower_third_view.dart';
import 'captions_dialog.dart';
import 'feature_kit.dart';

/// Livestream ready: NDI output for vMix, OBS (DistroAV) and Qudroid, browser sources, and the lower third's look.
class LivestreamDialog extends StatelessWidget {
  const LivestreamDialog({super.key});

  static const color = Color(0xFFEF4466);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const LivestreamDialog());

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final s = LiveStream.to;
    final out = OutputService.to;
    final p = Presenter.to;
    const color = LivestreamDialog.color;
    return FeatureDialog(
      icon: CupertinoIcons.dot_radiowaves_left_right,
      title: 'Livestream',
      subtitle: 'NDI output and lower thirds for YouTube and Facebook streams',
      color: color,
      width: 720,
      child: Obx(() {
        p.version.value;
        final ch = out.channel(OutputKind.ndi);
        final status = ch.status.value;
        final on = status == OutputStatus.running || status == OutputStatus.starting;
        final ndiOk = NdiSender.available;
        final cap = LiveCaptions.to;
        cap.partial.value;
        cap.lines.length;
        return SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            // Preview: the lower third over a stand-in camera picture.
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: [Color(0xFF39445E), Color(0xFF6A5A78), Color(0xFFB07A5C)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                    ),
                  ),
                  const Center(child: Icon(CupertinoIcons.person_crop_rectangle, size: 90, color: Colors.white24)),
                  FittedBox(
                    child: LowerThirdView(state: p.liveState, stream: s.state(), caption: cap.state()),
                  ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Annunciator(on ? 'NDI ON AIR' : 'PREVIEW', color: on ? color : Colors.white70, blink: on),
                  ),
                ]),
              ),
            ),
            FSection('NDI output', color: color),
            Row(children: [
              Expanded(
                child: Text(
                  ndiOk
                      ? 'Sends "SoleXpro Main" and a see-through "SoleXpro Lower Third" to vMix, OBS (with DistroAV) and Qudroid on the network.'
                      : NdiSender.problem,
                  style: TextStyle(color: ndiOk ? k.muted : k.amber, fontSize: 12.5),
                ),
              ),
              const SizedBox(width: 10),
              CButton(
                on ? 'Stop NDI' : 'Start NDI',
                icon: on ? CupertinoIcons.stop_fill : CupertinoIcons.play_fill,
                color: color,
                filled: !on,
                height: 38,
                onPressed: !Account.to.can('outputs.manage')
                    ? null
                    : () {
                        if (on) {
                          out.close(OutputKind.ndi);
                        } else {
                          out.open(OutputKind.ndi);
                        }
                        Store.setNdiOn(!on);
                      },
              ),
            ]),
            FSection('Lower third', color: k.accent),
            FChoice<String>(
              label: 'Look',
              options: const [('brand', 'Indigo'), ('gold', 'Classic gold'), ('sunset', 'Sunset'), ('light', 'Light')],
              value: s.look.value,
              onChanged: (v) => s.set('look', v),
              color: color,
            ),
            FChoice<String>(label: 'Words', options: const [('left', 'Left'), ('center', 'Centred')], value: s.align.value, onChanged: (v) => s.set('align', v), color: color),
            Row(children: [
              SizedBox(width: 130, child: Text('Size', style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13))),
              Expanded(child: Slider(value: s.size.value.clamp(0.7, 1.5), min: 0.7, max: 1.5, divisions: 8, activeColor: color, onChanged: (v) => s.set('size', v))),
              Text('${(s.size.value * 100).round()}%', style: TextStyle(color: k.muted, fontSize: 12)),
            ]),
            FSwitch('Song lyrics', 'Turn off if your church has no streaming licence for songs', s.songs.value, (v) => s.set('songs', v), color: color),
            FSwitch('Scriptures', 'The verse and its reference', s.scripture.value, (v) => s.set('scripture', v), color: color),
            FSwitch('Sermon captions', 'While no words are on the screen, the band shows what the preacher says', s.captions.value, (v) => s.set('captions', v),
                color: color),
            FSection('Browser sources (OBS, vMix, Streamlabs)', color: k.brand),
            LinkRow('Lower third (see-through, 1920 × 1080)', hubUrl('/lower'), color: color),
            LinkRow('Lower third with the countdown', hubUrl('/lower?timer'), color: color),
            LinkRow('Full output', hubUrl('/output'), color: k.brand),
            LinkRow('Captions only', hubUrl('/captions'), color: CaptionsDialog.color),
          ]),
        );
      }),
    );
  }
}
