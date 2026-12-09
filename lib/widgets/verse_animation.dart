import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Verse text that arrives in steps: word by word, line by line, letter by letter (typewriter),
/// words rising in, or words coming into focus. [speed] is words (lines for 'lines') per second.
/// The text keeps its final layout from the start, so nothing jumps while it appears.
class AnimatedVerseText extends StatefulWidget {
  const AnimatedVerseText({super.key, required this.text, required this.style, required this.kind, this.speed = 4, this.textAlign = TextAlign.center});

  final String text;
  final TextStyle style;
  final String kind; // words | lines | typewriter | rise | focus
  final double speed;
  final TextAlign textAlign;

  @override
  State<AnimatedVerseText> createState() => _AnimatedVerseTextState();
}

class _AnimatedVerseTextState extends State<AnimatedVerseText> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late List<String> _parts; // words with their spaces / line breaks kept

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this);
    _start();
  }

  @override
  void didUpdateWidget(AnimatedVerseText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.kind != widget.kind || old.speed != widget.speed) _start();
  }

  void _start() {
    _parts = RegExp(r'\S+\s*').allMatches(widget.text).map((m) => m.group(0)!).toList();
    final steps = switch (widget.kind) {
      'lines' => '\n'.allMatches(widget.text).length + 1,
      'typewriter' => widget.text.length / 5, // about five letters a word
      _ => _parts.length.toDouble(),
    };
    final seconds = math.max(0.3, steps / widget.speed.clamp(0.5, 20.0)) + 0.4;
    _c
      ..duration = Duration(milliseconds: (seconds * 1000).round())
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        final base = widget.style;
        final color = base.color ?? Colors.white;
        if (widget.kind == 'typewriter') {
          final shown = (widget.text.length * t).floor();
          return Text.rich(
            TextSpan(children: [
              TextSpan(text: widget.text.substring(0, shown)),
              TextSpan(text: widget.text.substring(shown), style: TextStyle(color: color.withValues(alpha: 0))),
            ]),
            textAlign: widget.textAlign,
            style: base,
          );
        }
        // How far each word has come in: 0 = not yet, 1 = fully there.
        final n = _parts.length;
        final lines = widget.text.split('\n');
        var lineOf = <int>[];
        if (widget.kind == 'lines') {
          var line = 0;
          for (final p in _parts) {
            lineOf.add(line);
            line += '\n'.allMatches(p).length;
          }
        }
        double progress(int i) {
          if (widget.kind == 'lines') {
            final count = lines.length;
            final at = t * (count + 0.5);
            return (at - lineOf[i]).clamp(0.0, 1.0);
          }
          final at = t * (n + 1.5);
          return ((at - i) / 1.5).clamp(0.0, 1.0);
        }

        return Text.rich(
          TextSpan(children: [
            for (var i = 0; i < n; i++)
              if (widget.kind == 'rise' || widget.kind == 'focus')
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: _Word(text: _parts[i], style: base, p: Curves.easeOutCubic.transform(progress(i)), focus: widget.kind == 'focus'),
                )
              else
                TextSpan(text: _parts[i], style: TextStyle(color: color.withValues(alpha: color.a * Curves.easeOut.transform(progress(i))))),
          ]),
          textAlign: widget.textAlign,
          style: base,
        );
      },
    );
  }
}

class _Word extends StatelessWidget {
  const _Word({required this.text, required this.style, required this.p, required this.focus});

  final String text;
  final TextStyle style;
  final double p;
  final bool focus;

  @override
  Widget build(BuildContext context) {
    final w = Opacity(opacity: p, child: Text(text, style: style));
    if (focus) {
      final blur = (1 - p) * 8;
      return blur < 0.2 ? w : ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: w);
    }
    return Transform.translate(offset: Offset(0, (1 - p) * (style.fontSize ?? 40) * 0.5), child: w);
  }
}
