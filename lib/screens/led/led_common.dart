import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/cockpit.dart';
import '../../data/led.dart';

/// Small pieces shared by the LED wall screens.

/// A whole-number field that commits when the operator presses Enter or leaves it.
class IntField extends StatefulWidget {
  const IntField({super.key, required this.label, required this.value, required this.onCommit, this.width = 92, this.min = 0, this.max = 16384});

  final String label;
  final int value;
  final void Function(int v) onCommit;
  final double width;
  final int min;
  final int max;

  @override
  State<IntField> createState() => _IntFieldState();
}

class _IntFieldState extends State<IntField> {
  late final TextEditingController _c = TextEditingController(text: '${widget.value}');
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(IntField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && old.value != widget.value) _c.text = '${widget.value}';
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final v = int.tryParse(_c.text.trim());
    if (v == null) {
      _c.text = '${widget.value}';
      return;
    }
    final clamped = v.clamp(widget.min, widget.max);
    if ('$clamped' != _c.text) _c.text = '$clamped';
    if (clamped != widget.value) widget.onCommit(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return SizedBox(
      width: widget.width,
      child: TextField(
        controller: _c,
        focusNode: _focus,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => _commit(),
        style: TextStyle(color: k.text, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]),
        decoration: InputDecoration(isDense: true, labelText: widget.label),
      ),
    );
  }
}

/// A text field that commits when the operator presses Enter or leaves it.
class TextCommitField extends StatefulWidget {
  const TextCommitField({super.key, required this.label, required this.value, required this.onCommit, this.maxLines = 1, this.hint});

  final String label;
  final String value;
  final void Function(String v) onCommit;
  final int maxLines;
  final String? hint;

  @override
  State<TextCommitField> createState() => _TextCommitFieldState();
}

class _TextCommitFieldState extends State<TextCommitField> {
  late final TextEditingController _c = TextEditingController(text: widget.value);
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(TextCommitField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && old.value != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    if (_c.text != widget.value) widget.onCommit(_c.text);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return TextField(
      controller: _c,
      focusNode: _focus,
      maxLines: widget.maxLines,
      onSubmitted: (_) => _commit(),
      style: TextStyle(color: k.text, fontSize: 13),
      decoration: InputDecoration(isDense: true, labelText: widget.label, hintText: widget.hint),
    );
  }
}

/// A row of colour dots to pick from.
class ColorDots extends StatelessWidget {
  const ColorDots({super.key, required this.colors, required this.value, required this.onPick, this.size = 24});

  final List<int> colors;
  final int value;
  final void Function(int c) onPick;
  final double size;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final c in colors)
        Tooltip(
          message: '#${(c & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
          child: InkWell(
            onTap: () => onPick(c),
            customBorder: const CircleBorder(),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: Color(c),
                shape: BoxShape.circle,
                border: Border.all(color: c == value ? k.text : k.line, width: c == value ? 2.5 : 1),
              ),
            ),
          ),
        ),
    ]);
  }

  static const backgrounds = [0xFF000000, 0xFF0B0F14, 0xFF0F2342, 0xFF1A1033, 0xFF12301F, 0xFF7A1F12, 0xFF3A2A06, 0xFFFFFFFF];
  static const texts = [0xFFFFFFFF, 0xFFE6EDF3, 0xFFFFD166, 0xFF4FC3F7, 0xFF3DDC84, 0xFF0B0F14];
  static const accents = [0xFFFFB020, 0xFF4FC3F7, 0xFF3DDC84, 0xFFB98CFF, 0xFFFF9F7A, 0xFFFF6B5E];
}

/// A tiny drawing of a layout: its zones as coloured blocks.
class LayoutThumb extends StatelessWidget {
  const LayoutThumb({super.key, required this.layout, this.width = 64, this.selectedZone});

  final LedLayout layout;
  final double width;
  final String? selectedZone;

  @override
  Widget build(BuildContext context) {
    final ratio = layout.width / layout.height;
    final h = (width / ratio).clamp(8.0, width);
    final sx = width / layout.width, sy = h / layout.height;
    return Container(
      width: width,
      height: h,
      decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(3)),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        for (final z in layout.zones)
          Positioned(
            left: z.x * sx,
            top: z.y * sy,
            width: (z.w * sx).clamp(1.0, width),
            height: (z.h * sy).clamp(1.0, h),
            child: Container(
              margin: const EdgeInsets.all(0.5),
              decoration: BoxDecoration(
                color: z.kind.color.withValues(alpha: z.id == selectedZone ? 0.95 : 0.6),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
      ]),
    );
  }
}

/// A coloured dot for a zone kind or a status.
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 10});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
}

/// A small title over a group of controls.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Row(children: [
        Expanded(child: Text(text.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8))),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// "5120 × 1080" with the preset's name when it is one.
String canvasLabel(int w, int h) {
  for (final (name, pw, ph) in LedTemplates.canvasPresets) {
    if (pw == w && ph == h) return '$name · $w × $h';
  }
  return 'Custom · $w × $h';
}
