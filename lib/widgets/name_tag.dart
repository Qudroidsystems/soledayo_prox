import 'package:flutter/material.dart';

/// A name tag (lower-third) for whoever is speaking: "Pastor Soledayo Ilemobayo · Senior Pastor".
/// It slides in from the left with a coloured bar, then the name and title rise in; it slides
/// away when hidden. Drawn on the 1920 × 1080 page.
class NameTagStyles {
  NameTagStyles._();

  /// id → (bar colour, panel colour, name colour, title colour, label)
  static const styles = <String, (int, int, int, int, String)>{
    'gold': (0xFFE8B04B, 0xE6101418, 0xFFFFFFFF, 0xFFE8B04B, 'Gold'),
    'royal': (0xFF6C5CE7, 0xE6140F2B, 0xFFFFFFFF, 0xFFB7AEFF, 'Royal'),
    'red': (0xFFE53935, 0xE6180808, 0xFFFFFFFF, 0xFFFF8A80, 'Red'),
    'teal': (0xFF26C6DA, 0xE6061A1D, 0xFFFFFFFF, 0xFF80DEEA, 'Teal'),
    'white': (0xFF111827, 0xF2FFFFFF, 0xFF111827, 0xFF4B5563, 'Clean white'),
  };

  static (int, int, int, int, String) of(String id) => styles[id] ?? styles['gold']!;
}

class NameTagLayer extends StatefulWidget {
  const NameTagLayer({super.key, required this.name, required this.title, this.style = 'gold', this.animate = true});

  final String name;
  final String title;
  final String style;
  final bool animate;

  @override
  State<NameTagLayer> createState() => _NameTagLayerState();
}

class _NameTagLayerState extends State<NameTagLayer> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  // What is drawn: kept while it slides away after the name is cleared.
  String _name = '', _title = '', _style = 'gold';

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100), reverseDuration: const Duration(milliseconds: 500));
    _take();
    if (_name.isEmpty) return;
    if (widget.animate) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  void _take() {
    _name = widget.name;
    _title = widget.title;
    _style = widget.style;
  }

  @override
  void didUpdateWidget(NameTagLayer old) {
    super.didUpdateWidget(old);
    if (widget.name.isEmpty && old.name.isNotEmpty) {
      if (widget.animate) {
        _c.reverse();
      } else {
        _c.value = 0;
      }
    } else if (widget.name.isNotEmpty && (widget.name != old.name || widget.title != old.title || widget.style != old.style)) {
      setState(_take);
      if (widget.animate) {
        _c.forward(from: 0);
      } else {
        _c.value = 1;
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_name.isEmpty) return const SizedBox.shrink();
    final (bar, panel, nameC, titleC, _) = NameTagStyles.of(_style);
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        if (_c.value == 0) return const SizedBox.shrink();
        double seg(double a, double b) => Curves.easeOutCubic.transform(((_c.value - a) / (b - a)).clamp(0.0, 1.0));
        final barIn = seg(0, 0.35); // the bar grows
        final panelIn = seg(0.15, 0.6); // the panel opens to the right
        final nameIn = seg(0.4, 0.8);
        final titleIn = seg(0.55, 1);
        return Align(
          alignment: const Alignment(-1, 0.72),
          child: Padding(
            padding: const EdgeInsets.only(left: 110),
            child: IntrinsicHeight(
              child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Transform.scale(scaleY: barIn, child: Container(width: 12, color: Color(bar))),
                ClipRect(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: panelIn,
                    child: Container(
                      color: Color(panel),
                      padding: const EdgeInsets.fromLTRB(36, 22, 56, 24),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Opacity(
                          opacity: nameIn,
                          child: Transform.translate(
                            offset: Offset(0, 24 * (1 - nameIn)),
                            child: Text(_name, maxLines: 1, style: TextStyle(color: Color(nameC), fontSize: 58, fontWeight: FontWeight.w700, height: 1.1)),
                          ),
                        ),
                        if (_title.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Opacity(
                            opacity: titleIn,
                            child: Transform.translate(
                              offset: Offset(0, 18 * (1 - titleIn)),
                              child: Text(_title.toUpperCase(), maxLines: 1, style: TextStyle(color: Color(titleC), fontSize: 30, fontWeight: FontWeight.w600, letterSpacing: 4)),
                            ),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
