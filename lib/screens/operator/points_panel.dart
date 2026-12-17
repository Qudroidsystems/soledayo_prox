import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/sermon_points.dart';
import '../../widgets/cockpit_widgets.dart';
import 'studio_panels.dart';

/// The Sermon points panel: points heard or suggested by the AI (add or dismiss), the sermon's points
/// in order (click to see, ▶ to put live, drag to reorder), and a box to type a point.
class PointsPanel extends StatefulWidget {
  const PointsPanel({super.key});

  @override
  State<PointsPanel> createState() => _PointsPanelState();
}

class _PointsPanelState extends State<PointsPanel> {
  final _new = TextEditingController();

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  void _add() {
    SermonPoints.to.add(_new.text);
    _new.clear();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final s = SermonPoints.to;
    Widget head(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
          child: Text(t, style: TextStyle(color: k.muted, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
        );
    return Obx(() {
      final sugg = s.suggestions.toList();
      final pts = s.points.toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StudioChip(
              label: s.auto.value ? 'Listening for points' : 'Points off',
              icon: Icons.hearing_rounded,
              selected: s.auto.value,
              tooltip: 'Suggest points from the sermon: numbered points the preacher says, and the AI help every couple of minutes',
              onTap: () => s.setAuto(!s.auto.value),
            ),
            StudioChip(
              label: s.busy.value ? 'Thinking…' : 'Points so far',
              icon: Icons.auto_awesome_rounded,
              tooltip: 'Ask the AI help for the points of the sermon so far',
              onTap: s.busy.value ? null : s.askNow,
            ),
            if (pts.isNotEmpty || sugg.isNotEmpty)
              StudioChip(label: 'New sermon', icon: Icons.restart_alt_rounded, tooltip: 'Clear the points', onTap: s.clear),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 8), children: [
            if (sugg.isNotEmpty) ...[
              head('HEARD — ADD TO THE POINTS?'),
              for (final x in sugg)
                Appear(
                  key: ValueKey('s$x'),
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                    padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                    decoration: BoxDecoration(
                      color: k.brand.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: k.brand.withValues(alpha: 0.35)),
                    ),
                    child: Row(children: [
                      Expanded(child: Text(x, style: TextStyle(color: k.text, fontSize: 12.5, height: 1.35))),
                      IconButton(tooltip: 'Not a point', visualDensity: VisualDensity.compact, icon: Icon(Icons.close_rounded, size: 16, color: k.muted), onPressed: () => s.dismiss(x)),
                      IconButton(tooltip: 'Add to the points', visualDensity: VisualDensity.compact, icon: Icon(Icons.add_rounded, size: 18, color: k.brand), onPressed: () => s.accept(x)),
                      IconButton(tooltip: 'Add and show live', visualDensity: VisualDensity.compact, icon: Icon(Icons.play_arrow_rounded, size: 18, color: k.accent), onPressed: () => s.accept(x, live: true)),
                    ]),
                  ),
                ),
            ],
            head('THE SERMON’S POINTS'),
            if (pts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Text('Points the preacher makes appear above; add them here, or type one below.', style: TextStyle(color: k.muted, fontSize: 12)),
              )
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: pts.length,
                onReorder: (a, b) => s.move(a, b > a ? b - 1 : b),
                itemBuilder: (_, i) => Container(
                  key: ValueKey('p$i${pts[i]}'),
                  margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                  decoration: BoxDecoration(color: k.text.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(8), border: Border.all(color: k.edge)),
                  child: Row(children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.drag_indicator_rounded, size: 16, color: k.muted))),
                    ),
                    SizedBox(width: 20, child: Text('${i + 1}', style: TextStyle(color: k.muted, fontSize: 12, fontWeight: FontWeight.w700))),
                    Expanded(
                      child: InkWell(
                        onTap: () => s.show(i),
                        child: Text(pts[i], style: TextStyle(color: k.text, fontSize: 12.5, height: 1.35)),
                      ),
                    ),
                    IconButton(tooltip: 'Remove', visualDensity: VisualDensity.compact, icon: Icon(Icons.close_rounded, size: 16, color: k.muted), onPressed: () => s.remove(i)),
                    IconButton(tooltip: 'Show live', visualDensity: VisualDensity.compact, icon: Icon(Icons.play_arrow_rounded, size: 18, color: k.accent), onPressed: () => s.show(i, live: true)),
                  ]),
                ),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _new,
                style: TextStyle(color: k.text, fontSize: 13),
                decoration: const InputDecoration(isDense: true, hintText: 'Type a point and press Enter'),
                onSubmitted: (_) => _add(),
              ),
            ),
            IconButton(tooltip: 'Add the point', icon: const Icon(Icons.add_rounded), onPressed: _add),
          ]),
        ),
      ]);
    });
  }
}
