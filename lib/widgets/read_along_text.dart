import 'package:flutter/material.dart';

/// Slide words that light up as they are read or sung: the words already read take [color] with a
/// soft glow, the newest ones fade into it, and the rest stay as they are.
class ReadAlongText extends StatefulWidget {
  const ReadAlongText({
    super.key,
    required this.text,
    required this.style,
    required this.readTo,
    required this.color,
    this.textAlign = TextAlign.center,
    this.marks = const {},
  });

  final String text;
  final TextStyle style;
  final int readTo;
  final Color color;
  final TextAlign textAlign;

  /// Words made bold or underlined: word position → 'b', 'u' or 'bu' (Emphasis.wordStyles).
  final Map<int, String> marks;

  @override
  State<ReadAlongText> createState() => _ReadAlongTextState();
}

class _ReadAlongTextState extends State<ReadAlongText> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 380), value: 1);
  int _from = 0; // words before this were already lit when the fade started

  static final _parts = RegExp(r'(\s*)(\S+)');

  @override
  void didUpdateWidget(ReadAlongText old) {
    super.didUpdateWidget(old);
    if (widget.text != old.text) {
      _from = 0;
      _fade.value = 1;
    } else if (widget.readTo > old.readTo) {
      _from = old.readTo;
      _fade.forward(from: 0);
    } else if (widget.readTo < old.readTo) {
      _from = widget.readTo;
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.style;
    final plain = base.color ?? Colors.white;
    final lit = widget.color;
    final glow = [
      ...?base.shadows,
      Shadow(color: lit.withValues(alpha: 0.55), blurRadius: (base.fontSize ?? 60) * 0.35),
    ];
    return AnimatedBuilder(
      animation: _fade,
      builder: (context, _) {
        final t = Curves.easeOut.transform(_fade.value);
        final spans = <InlineSpan>[];
        var i = 0;
        for (final m in _parts.allMatches(widget.text)) {
          final space = m.group(1)!;
          final word = m.group(2)!;
          if (space.isNotEmpty) {
            // The line runs on under the space between two underlined words.
            final joined = (widget.marks[i - 1]?.contains('u') ?? false) && (widget.marks[i]?.contains('u') ?? false);
            spans.add(TextSpan(
              text: space,
              style: joined ? TextStyle(decoration: TextDecoration.underline, decorationColor: lit, decorationThickness: 2.2) : null,
            ));
          }
          TextStyle? style;
          if (i < widget.readTo) {
            final fresh = i >= _from;
            style = TextStyle(color: fresh ? Color.lerp(plain, lit, t) : lit, shadows: fresh && t < 1 ? [...?base.shadows] : glow);
          }
          final mark = widget.marks[i];
          if (mark != null) {
            final under = mark.contains('u');
            final markStyle = TextStyle(
              fontWeight: mark.contains('b') ? FontWeight.w900 : null,
              decoration: under ? TextDecoration.underline : null,
              decorationColor: under ? lit : null,
              decorationThickness: under ? 2.2 : null,
            );
            style = style == null ? markStyle : style.merge(markStyle);
          }
          spans.add(TextSpan(text: word, style: style));
          i++;
        }
        return Text.rich(TextSpan(children: spans), textAlign: widget.textAlign, style: base);
      },
    );
  }
}
