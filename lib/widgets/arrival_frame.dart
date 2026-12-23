import 'package:flutter/material.dart';

/// Marks the moment new content lands in a pane: the frame lights up in [color], a soft light passes
/// across the picture, and both fade away. Runs whenever [signature] changes.
class ArrivalFrame extends StatefulWidget {
  const ArrivalFrame({super.key, required this.signature, required this.color, required this.child, this.radius = 6});

  final Object signature;
  final Color color;
  final Widget child;
  final double radius;

  @override
  State<ArrivalFrame> createState() => _ArrivalFrameState();
}

class _ArrivalFrameState extends State<ArrivalFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 950), value: 1);
  }


  @override
  void didUpdateWidget(ArrivalFrame old) {
    super.didUpdateWidget(old);
    if (old.signature != widget.signature) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final v = Curves.easeOut.transform(_c.value);
              if (v >= 1) return const SizedBox.shrink();
              final glow = 1 - v;
              final x = -1.4 + 2.8 * v; // the light travels from the left edge to the right
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.radius),
                  border: Border.all(color: widget.color.withValues(alpha: 0.9 * glow), width: 3),
                  boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.45 * glow), blurRadius: 22 * glow, spreadRadius: 1)],
                  gradient: LinearGradient(
                    begin: Alignment(x - 0.5, -1),
                    end: Alignment(x + 0.5, 1),
                    colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.14 * glow), Colors.white.withValues(alpha: 0)],
                  ),
                ),
              );
            },
          ),
        ),
      ]);
}
