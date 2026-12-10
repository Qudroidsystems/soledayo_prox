import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart' as qr;

import '../../core/cockpit.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/toast.dart';

/// Shared pieces for the feature dialogs (captions, follow-along, livestream, band, controllers, imports,
/// sermon summary, song reports): a colourful header, switches, sections, links with QR codes.
class FeatureDialog extends StatelessWidget {
  const FeatureDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.child,
    this.width = 640,
    this.actions = const [],
    this.color2,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Color? color2;
  final Widget child;
  final double width;
  final List<Widget> actions;

  static Future<T?> open<T>(BuildContext context, Widget dialog) => showSmoothDialog<T>(context: context, builder: (_) => dialog);

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final c2 = color2 ?? Color.lerp(color, k.accent, 0.55)!;
    return AlertDialog(
      backgroundColor: k.panel,
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.radius + 4)),
      clipBehavior: Clip.antiAlias,
      title: Container(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [color.withValues(alpha: k.isDark ? 0.30 : 0.18), c2.withValues(alpha: k.isDark ? 0.16 : 0.10)]),
          border: Border(bottom: BorderSide(color: k.edge)),
        ),
        child: Row(children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.6, end: 1),
            duration: const Duration(milliseconds: 520),
            curve: Curves.elasticOut,
            builder: (_, t, child) => Transform.scale(scale: t, child: child),
            child: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(colors: [color, c2], begin: Alignment.topLeft, end: Alignment.bottomRight),
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 14, offset: const Offset(0, 4))],
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 18)),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(color: k.muted, fontSize: 12.5)),
            ]),
          ),
        ]),
      ),
      content: SizedBox(width: width, child: child),
      actions: [...actions, TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

/// A heading inside a feature dialog, with a small coloured bar.
class FSection extends StatelessWidget {
  const FSection(this.title, {super.key, this.color, this.trailing});

  final String title;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Row(children: [
        Container(width: 4, height: 14, decoration: BoxDecoration(color: color ?? k.brand, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 8),
        Expanded(child: Text(title.toUpperCase(), style: TextStyle(color: k.muted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1))),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// A setting that is on or off, with a line saying what it does.
class FSwitch extends StatelessWidget {
  const FSwitch(this.title, this.subtitle, this.value, this.onChanged, {super.key, this.color});

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13.5)),
              if (subtitle.isNotEmpty) Text(subtitle, style: TextStyle(color: k.muted, fontSize: 12)),
            ]),
          ),
          Switch(value: value, onChanged: onChanged, activeThumbColor: Colors.white, activeTrackColor: color ?? k.brand),
        ]),
      ),
    );
  }
}

/// A row of choices (one picked), as soft chips.
class FChoice<T> extends StatelessWidget {
  const FChoice({super.key, required this.label, required this.options, required this.value, required this.onChanged, this.color});

  final String label;
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(width: 130, child: Text(label, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13))),
        Expanded(
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (v, name) in options) SoftChip(label: name, selected: v == value, color: color, onTap: () => onChanged(v)),
          ]),
        ),
      ]),
    );
  }
}

/// A web address on the church network (for a phone, OBS or a Stream Deck), with Copy and QR code.
class LinkRow extends StatelessWidget {
  const LinkRow(this.label, this.url, {super.key, this.color, this.hint = ''});

  final String label;
  final String url;
  final String hint;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.edge)),
      child: Row(children: [
        Icon(Icons.link_rounded, size: 18, color: color ?? k.brand),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 12.5)),
            SelectableText(url, style: TextStyle(color: color ?? k.brand, fontSize: 12.5, fontFamily: 'monospace')),
            if (hint.isNotEmpty) Text(hint, style: TextStyle(color: k.muted, fontSize: 11.5)),
          ]),
        ),
        IconButton(
          tooltip: 'Copy',
          icon: Icon(Icons.copy_rounded, size: 18, color: k.muted),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: url));
            Toaster.show(context, 'Copied $url');
          },
        ),
        IconButton(
          tooltip: 'QR code',
          icon: Icon(Icons.qr_code_2_rounded, size: 20, color: k.muted),
          onPressed: () => showSmoothDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: k.panel,
              title: Text(label, style: TextStyle(color: k.text)),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                QrCode(url, size: 260),
                const SizedBox(height: 10),
                SelectableText(url, style: TextStyle(color: k.muted)),
              ]),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
            ),
          ),
        ),
      ]),
    );
  }
}

/// A QR code drawn by the app (no internet needed), dark modules on a white card.
class QrCode extends StatelessWidget {
  const QrCode(this.data, {super.key, this.size = 200, this.color = const Color(0xFF111827), this.background = Colors.white});

  final String data;
  final double size;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    qr.QrImage? img;
    try {
      img = qr.QrImage(qr.QrCode.fromData(data: data, errorCorrectLevel: qr.QrErrorCorrectLevel.M));
    } catch (_) {}
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.06),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(size * 0.06)),
      child: img == null ? const SizedBox.shrink() : CustomPaint(painter: _QrPainter(img, color)),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.img, this.color);

  final qr.QrImage img;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = img.moduleCount;
    final cell = size.width / n;
    final paint = Paint()..color = color;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.img != img || old.color != color;
}
