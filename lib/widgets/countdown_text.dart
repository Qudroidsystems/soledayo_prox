import 'dart:async';

import 'package:flutter/material.dart';

import '../data/models.dart';

/// A countdown that ticks by itself from the timer in [state] (the operator only sends changes).
/// Turns amber near the end and red when time is up (the limits come from SOLEDAYO X when linked).
class CountdownText extends StatefulWidget {
  const CountdownText({super.key, required this.state, required this.style, this.normal = Colors.white, this.amber = const Color(0xFFFFB020), this.red = const Color(0xFFFF6B5E)});

  final LiveState state;
  final TextStyle style;
  final Color normal;
  final Color amber;
  final Color red;

  /// The colour for [leftMs] with these limits.
  static Color colorFor(LiveState s, int leftMs, {Color normal = Colors.white, Color amber = const Color(0xFFFFB020), Color red = const Color(0xFFFF6B5E)}) {
    if (leftMs <= s.timerDangerMs) return red;
    if (leftMs <= s.timerWarnMs) return amber;
    return normal;
  }

  @override
  State<CountdownText> createState() => _CountdownTextState();
}

class _CountdownTextState extends State<CountdownText> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && widget.state.timerRunning) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final left = s.timerLeftMs();
    final color = CountdownText.colorFor(s, left, normal: widget.normal, amber: widget.amber, red: widget.red);
    return Text(
      formatCountdown(left),
      style: widget.style.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()]),
    );
  }
}
