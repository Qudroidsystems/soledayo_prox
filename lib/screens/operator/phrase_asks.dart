import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/verse_detector.dart';
import '../../services/ai_assist.dart';
import '../../services/verse_listener.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/glass.dart';

/// Verses found from what the preacher said ("all things work together for good"), waiting for
/// the operator: Preview, Show live or Not now. Shown when Live detection › Phrases is "Ask first".
class PhraseAsks extends StatelessWidget {
  const PhraseAsks({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<VerseListener>()) return const SizedBox.shrink();
    final l = VerseListener.to;
    return Obx(() {
      final list = l.asks.toList();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final v in list.reversed) _AskCard(key: ValueKey(v), v: v),
        ],
      );
    });
  }
}

class _AskCard extends StatelessWidget {
  const _AskCard({super.key, required this.v});

  final DetectedVerse v;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final l = VerseListener.to;
    final pct = (v.confidence * 100).round();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(40 * (1 - t), 0), child: Transform.scale(scale: 0.94 + 0.06 * t, child: child)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          width: 360,
          child: Glass(
            radius: 14,
            border: k.brand.withValues(alpha: 0.45),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(color: k.brandWash, borderRadius: BorderRadius.circular(7)),
                    alignment: Alignment.center,
                    child: Icon(CupertinoIcons.text_quote, size: 14, color: k.brand),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(v.how == 'quote' ? 'Verse heard' : 'Sounds like a verse',
                        style: TextStyle(color: k.muted, fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: (pct >= 85 ? k.green : k.amber).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('$pct%', style: TextStyle(color: pct >= 85 ? k.green : k.amber, fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 2),
                  IconButton(
                    tooltip: 'Not now',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    icon: Icon(CupertinoIcons.xmark, color: k.muted),
                    onPressed: () {
                      AiAssist.to.learnReject(v.ref.label);
                      l.dismissAsk(v);
                    },
                  ),
                ]),
                const SizedBox(height: 4),
                Text(v.ref.label, style: TextStyle(color: k.text, fontSize: 16, fontWeight: FontWeight.w700)),
                if (v.text.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(v.text, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text.withValues(alpha: 0.85), fontSize: 12.5, height: 1.35)),
                ],
                const SizedBox(height: 4),
                Text('Heard: “${v.heard}”',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 11, fontStyle: FontStyle.italic)),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: CButton('Preview', icon: CupertinoIcons.eye, height: 32, color: k.brand, tooltip: 'Show it in the slides (not live)', onPressed: () {
                      Presenter.to.showPassage(v.ref);
                      AiAssist.to.learnAccept(v.ref.label);
                      l.dismissAsk(v);
                    }),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CButton('Show live', icon: CupertinoIcons.play_fill, height: 32, color: k.accent, filled: true, tooltip: 'Put it on the screens now', onPressed: () {
                      Presenter.to.showPassage(v.ref, live: true);
                      AiAssist.to.learnAccept(v.ref.label);
                      l.dismissAsk(v);
                    }),
                  ),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
