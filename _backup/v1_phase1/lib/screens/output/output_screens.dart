import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/output_client.dart';
import '../../core/fonts.dart';
import '../../services/display_window.dart';
import '../../widgets/slide_view.dart';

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
        body: Obx(() => Stack(fit: StackFit.expand, children: [
              SlideView(state: c.live.value),
              if (!c.connected.value)
                Positioned(
                  right: 16,
                  bottom: 12,
                  child: Text('Waiting for the operator…', style: AppFonts.label(Colors.white38, size: 13)),
                ),
            ])),
      ),
    );
  }
}

/// The stage display: for the pulpit and the band. This slide, the next one, the clock and messages.
class StageOutputScreen extends StatefulWidget {
  const StageOutputScreen({super.key});

  @override
  State<StageOutputScreen> createState() => _StageOutputScreenState();
}

class _StageOutputScreenState extends State<StageOutputScreen> {
  Timer? _clock;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<OutputClient>();
    const red = Color(0xFFFF6B5E), cyan = Color(0xFF4FC3F7), amber = Color(0xFFFFB020), muted = Color(0xFF93A1B2);
    final hh = _now.hour.toString().padLeft(2, '0'), mm = _now.minute.toString().padLeft(2, '0');

    Widget box({required String label, required Color color, required Widget child, double border = 2}) => Container(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
          decoration: BoxDecoration(border: Border.all(color: color, width: border), borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(label.toUpperCase(), style: AppFonts.label(color, size: 22)),
            const SizedBox(height: 10),
            Expanded(child: child),
          ]),
        );

    Widget fitText(String t, double size, Color color, {FontWeight w = FontWeight.w600}) => Align(
          alignment: Alignment.topLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1150),
              child: Text(t, style: TextStyle(color: color, fontSize: size, height: 1.35, fontWeight: w)),
            ),
          ),
        );

    return _OutputKeys(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: FittedBox(
          child: SizedBox(
            width: 1920,
            height: 1080,
            child: Obx(() {
              final l = c.live.value;
              final cleared = l.clearText || l.black || l.logo;
              return Padding(
                padding: const EdgeInsets.all(36),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    flex: 6,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                        flex: 2,
                        child: box(
                          label: 'Now${l.group.isEmpty ? '' : ' · ${l.group}'}${cleared ? ' · (screen clear)' : ''}',
                          color: red,
                          child: fitText(l.text, 58, cleared ? Colors.white54 : Colors.white),
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: box(
                          label: 'Clock',
                          color: const Color(0xFF333333),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('$hh:$mm', style: AppFonts.readout(Colors.white, size: 150)),
                            const Spacer(),
                            Text(l.itemTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppFonts.label(muted, size: 26)),
                            const SizedBox(height: 8),
                            Row(children: [
                              Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: c.connected.value ? const Color(0xFF3DDC84) : red)),
                              const SizedBox(width: 10),
                              Text(c.connected.value ? 'Connected' : 'Waiting for the operator', style: AppFonts.label(muted, size: 18)),
                            ]),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 24),
                  Expanded(
                    flex: 3,
                    child: box(
                      label: 'Next${l.nextGroup.isEmpty ? '' : ' · ${l.nextGroup}'}',
                      color: cyan,
                      child: fitText(l.nextText, 40, const Color(0xFFB8C4D0), w: FontWeight.w500),
                    ),
                  ),
                  if (l.stageMessage.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
                      decoration: BoxDecoration(color: amber, borderRadius: BorderRadius.circular(16)),
                      child: Row(children: [
                        Text('MESSAGE', style: AppFonts.label(Colors.black, size: 22)),
                        const SizedBox(width: 20),
                        Expanded(
                          child: Text(l.stageMessage,
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black, fontSize: 40, fontWeight: FontWeight.w700)),
                        ),
                      ]),
                    ),
                  ],
                ]),
              );
            }),
          ),
        ),
      ),
    );
  }
}
