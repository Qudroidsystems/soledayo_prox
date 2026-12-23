import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/cockpit.dart';
import '../../services/card_painter.dart';
import '../../widgets/cockpit_widgets.dart';

/// The colours of the Church tools (one each, so the window and its tiles read at a glance).
class ChurchColors {
  ChurchColors._();

  static const rooms = Color(0xFF6C7BFF);
  static const bibles = Color(0xFFE2B254);
  static const announcements = Color(0xFFFF8A3D);
  static const team = Color(0xFFB98CFF);
  static const backup = Color(0xFF4FC3F7);
  static const giving = Color(0xFF34C38F);
  static const sermons = Color(0xFFE85D9E);
}

/// A Church tool window: a coloured icon badge and title, a line saying what it is for, the body
/// (scrolling) and buttons.
class ChurchDialog extends StatelessWidget {
  const ChurchDialog({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.child,
    this.width = 760,
    this.actions = const [],
    this.scroll = true,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget child;
  final double width;
  final List<Widget> actions;
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final h = MediaQuery.sizeOf(context).height;
    return AlertDialog(
      backgroundColor: k.panel,
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
      contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
      title: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            gradient: LinearGradient(colors: [color, Color.lerp(color, k.accent, 0.45)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 4))],
          ),
          child: Icon(icon, color: Colors.white, size: 21),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: k.text, fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(subtitle, style: TextStyle(color: k.muted, fontSize: 12.5, fontWeight: FontWeight.w400)),
          ]),
        ),
        IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.close_rounded, color: k.muted), tooltip: 'Close'),
      ]),
      content: SizedBox(
        width: width,
        height: scroll ? null : h * 0.72,
        child: scroll
            ? ConstrainedBox(constraints: BoxConstraints(maxHeight: h * 0.72), child: SingleChildScrollView(child: child))
            : child,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
      actions: actions,
    );
  }
}

/// A small heading inside a Church tool window.
class ChurchHead extends StatelessWidget {
  const ChurchHead(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Row(children: [Expanded(child: CLabel(text)), ?trailing]),
      );
}

/// A rounded, softly coloured card.
class ChurchCard extends StatelessWidget {
  const ChurchCard({super.key, required this.child, this.color, this.padding = const EdgeInsets.all(14), this.onTap, this.selected = false});

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final c = color ?? k.brand;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: selected ? c.withValues(alpha: k.isDark ? 0.16 : 0.10) : k.chip,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected ? c.withValues(alpha: 0.7) : k.edge),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// A text field with a label above it.
class ChurchField extends StatelessWidget {
  const ChurchField({super.key, required this.controller, required this.label, this.hint = '', this.lines = 1, this.onChanged, this.obscure = false, this.width});

  final TextEditingController controller;
  final String label;
  final String hint;
  final int lines;
  final ValueChanged<String>? onChanged;
  final bool obscure;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final f = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      CLabel(label, size: 11),
      const SizedBox(height: 5),
      TextField(
        controller: controller,
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 4,
        obscureText: obscure,
        onChanged: onChanged,
        decoration: InputDecoration(isDense: true, hintText: hint),
      ),
    ]);
    return width == null ? f : SizedBox(width: width, child: f);
  }
}

/// "3 min ago", "Yesterday 14:05", "12 Dec 09:30".
String churchWhen(DateTime t) {
  final now = DateTime.now();
  final d = now.difference(t);
  String hm() => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (now.day == t.day && d.inHours < 24) return 'Today ${hm()}';
  if (d.inHours < 48) return 'Yesterday ${hm()}';
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${m[t.month - 1]}${t.year == now.year ? '' : ' ${t.year}'} ${hm()}';
}

/// A live preview of a card (announcement, birthday, giving), drawn again shortly after it changes.
class CardPreview extends StatefulWidget {
  const CardPreview({super.key, required this.spec, this.width = 360});

  final CardSpec spec;
  final double width;

  @override
  State<CardPreview> createState() => _CardPreviewState();
}

class _CardPreviewState extends State<CardPreview> {
  Uint8List? _png;
  Timer? _t;
  String _key = '';

  String _keyOf(CardSpec s) => [s.kicker, s.title, s.body, s.scheme, s.picture, s.qrData, s.qrCaption, s.footer, s.rows.map((r) => '${r.$1}=${r.$2}').join(';')].join('|');

  @override
  void initState() {
    super.initState();
    _draw();
  }

  @override
  void didUpdateWidget(CardPreview old) {
    super.didUpdateWidget(old);
    if (_keyOf(widget.spec) != _key) {
      _t?.cancel();
      _t = Timer(const Duration(milliseconds: 250), _draw);
    }
  }

  Future<void> _draw() async {
    final key = _keyOf(widget.spec);
    _key = key;
    try {
      final png = await CardPainter.render(widget.spec);
      if (mounted && key == _key) setState(() => _png = png);
    } catch (_) {}
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Container(
      width: widget.width,
      height: widget.width * 9 / 16,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: k.edge),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: _png == null
            ? Center(key: const ValueKey('wait'), child: CircularProgressIndicator(strokeWidth: 2, color: k.brand))
            : Image.memory(_png!, key: ValueKey(_png.hashCode), fit: BoxFit.cover, gaplessPlayback: true),
      ),
    );
  }
}
