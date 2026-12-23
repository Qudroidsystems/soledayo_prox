
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/output_client.dart';
import '../../core/fonts.dart';
import '../../services/display_window.dart';
import '../../data/led.dart';
import '../../widgets/animated_logo.dart';
import '../../widgets/caption_bar.dart';
import '../../widgets/follow_qr_card.dart';
import '../../widgets/led_canvas.dart';
import '../../widgets/output_geometry.dart';
import '../../widgets/screen_props_layer.dart';
import '../../widgets/slide_view.dart';
import '../../widgets/stage_view.dart';
import '../../data/stage_layout.dart';

/// Lets the F key switch an output window to true full screen and back.
class _OutputKeys extends StatelessWidget {
  const _OutputKeys({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: (_, e) {
          if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.keyF) {
            DisplayWindow.toggleFullScreen();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: child,
      );
}

/// The main output: what the congregation sees on the projector / TV.
class MainOutputScreen extends StatelessWidget {
  const MainOutputScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<OutputClient>();
    return _OutputKeys(
      child: Scaffold(
        backgroundColor: Colors.black,
        // Fitted to the projector (Tools › Screens & overlays › Projector fit): flip, corner pin, soft edges.
        body: Obx(() => OutputGeometry(fit: OutputGeometry.pick(c.extras['geom'], 'main'), child: Stack(fit: StackFit.expand, children: [
              SlideView(state: c.live.value, playVideo: true),
              // The logo in the corner and the social line (Tools › Screens & overlays).
              if (c.extras['props'] is Map)
                Positioned.fill(
                  child: ScreenPropsLayer(
                    props: Map<String, dynamic>.from(c.extras['props'] as Map),
                    hidden: c.live.value.black || c.live.value.logo,
                  ),
                ),
              if (c.caption['on'] == true) Positioned.fill(child: IgnorePointer(child: CaptionBar(cap: Map<String, dynamic>.of(c.caption)))),
              if (c.extras['follow'] is Map) Positioned.fill(child: IgnorePointer(child: FollowQrCard(follow: Map<String, dynamic>.from(c.extras['follow'] as Map)))),
              _EmergencyCover(emergency: c.led.value.emergency, outputId: 'main'),
              if (_testPattern(c, 'main') case final kind?) Positioned.fill(child: ScreenTestPattern(kind: kind)),
              if (!c.connected.value) ...[
                const Center(child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: EdgeInsets.all(60), child: AnimatedLogo(size: 80)))),
                Positioned(
                  right: 16,
                  bottom: 12,
                  child: Text('Waiting for the operator…', style: AppFonts.label(Colors.white38, size: 13)),
                ),
              ],
            ]))),
      ),
    );
  }
}

/// The stage display: for the pulpit and the band, arranged in the operator's Stage Display designer.
class StageOutputScreen extends StatelessWidget {
  const StageOutputScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<OutputClient>();
    return _OutputKeys(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Obx(() {
          final l = c.live.value;
          return OutputGeometry(fit: OutputGeometry.pick(c.extras['geom'], 'stage'), child: Stack(fit: StackFit.expand, children: [
            StageView(state: l, layout: StageLayout.fromJson(l.stageLayout), connected: c.connected.value),
            _EmergencyCover(emergency: c.led.value.emergency, outputId: 'stage'),
            if (_testPattern(c, 'stage') case final kind?) Positioned.fill(child: ScreenTestPattern(kind: kind)),
          ]));
        }),
      ),
    );
  }
}

/// The test pattern this window shows ('grid', 'bars', 'white', 'black'), or null.
String? _testPattern(OutputClient c, String window) {
  final t = c.extras['test'];
  if (t is! Map) return null;
  final on = '${t['on'] ?? ''}';
  if (on != window && on != 'both') return null;
  return '${t['kind'] ?? 'grid'}';
}

/// The emergency message over a main or stage window, when the operator includes it.
class _EmergencyCover extends StatelessWidget {
  const _EmergencyCover({required this.emergency, required this.outputId});

  final LedEmergency emergency;
  final String outputId;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        child: emergency.covers(outputId)
            ? SizedBox.expand(key: const ValueKey('on'), child: EmergencyView(emergency: emergency))
            : const SizedBox.shrink(key: ValueKey('off')),
      );
}

/// An LED wall output: the live layout of this LED output, at the canvas size the processor expects.
class LedOutputScreen extends StatelessWidget {
  const LedOutputScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<OutputClient>();
    return _OutputKeys(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Obx(() {
          final snap = c.led.value;
          final o = snap.output(c.ledId);
          return OutputGeometry(fit: OutputGeometry.pick(c.extras['geom'], 'led:${c.ledId}'), child: Stack(fit: StackFit.expand, children: [
            if (o == null)
              Center(child: Text(c.connected.value ? 'This LED output was removed on the laptop' : '', style: AppFonts.label(Colors.white38, size: 14)))
            else
              LedCanvas(
                layout: snap.layouts[o.layoutId],
                canvas: o.size,
                live: c.live.value,
                zoneStart: snap.zoneStart,
                themes: snap.themes,
                emergency: snap.emergency.covers(o.id) ? snap.emergency : null,
                fit: o.fit == 'stretch' ? BoxFit.fill : BoxFit.contain,
                brightness: o.brightness,
                sound: o.sound,
                testPattern: o.testPattern,
                cabinet: Size(o.cabinetW.toDouble(), o.cabinetH.toDouble()),
                region: o.region,
              ),
            if (!c.connected.value)
              Positioned(right: 16, bottom: 12, child: Text('Waiting for the operator…', style: AppFonts.label(Colors.white38, size: 13))),
          ]));
        }),
      ),
    );
  }
}
