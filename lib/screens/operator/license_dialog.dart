import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/license_service.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';

/// Opens a web address in the computer's browser.
Future<void> openInBrowser(String url) async {
  try {
    if (Platform.isMacOS) {
      await Process.run('open', [url]);
    } else if (Platform.isWindows) {
      await Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
    } else {
      await Process.run('xdg-open', [url]);
    }
  } catch (_) {}
}

/// The top bar's licence light: "Trial · 12 days left", "Trial ended · Activate", "Licensed · Pro".
class LicenseBadge extends StatelessWidget {
  const LicenseBadge({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<LicenseService>()) return const SizedBox.shrink();
    final k = Cockpit.of(context);
    final l = LicenseService.to;
    return Obx(() {
      final s = l.status.value;
      final upd = l.update.value;
      final color = switch (s.kind) {
        LicenseKind.licensed => k.green,
        LicenseKind.trial => s.daysLeft <= 5 ? k.amber : k.cyan,
        LicenseKind.trialEnded || LicenseKind.unlicensed => k.red,
        _ => k.muted,
      };
      final label = upd != null && s.isLicensed ? 'Update ${upd.$1}' : s.badge;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: GestureDetector(
          onTap: () => LicenseDialog.open(context),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Tooltip(
              message: 'Licence, activation and updates',
              child: Annunciator(label, color: upd != null && s.isLicensed ? k.amber : color, blink: s.kind == LicenseKind.trialEnded, dim: s.isLicensed && upd == null),
            ),
          ),
        ),
      );
    });
  }
}

/// Activate a licence key, see the licence, or free this computer to move Xpro to another one.
class LicenseDialog extends StatefulWidget {
  const LicenseDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const LicenseDialog());

  @override
  State<LicenseDialog> createState() => _LicenseDialogState();
}

class _LicenseDialogState extends State<LicenseDialog> {
  final l = LicenseService.to;
  final _key = TextEditingController();
  bool _busy = false;
  String _error = '';
  String _done = '';

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job, String done) async {
    setState(() {
      _busy = true;
      _error = '';
      _done = '';
    });
    try {
      await job();
      _done = done;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _deactivate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deactivate this computer?'),
        content: const Text('Its place on the licence is freed so you can activate SOLEDAYO Xpro on another computer. '
            'This computer goes back to trial mode.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Deactivate')),
        ],
      ),
    );
    if (ok == true) await _run(l.deactivate, 'This computer was deactivated.');
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 130, child: Text(label, style: TextStyle(color: k.muted, fontSize: 13))),
            Expanded(child: SelectableText(value, style: TextStyle(color: k.text, fontSize: 14))),
          ]),
        );

    return AlertDialog(
      backgroundColor: k.bg,
      title: Row(children: [
        Icon(Icons.verified_outlined, color: k.amber),
        const SizedBox(width: 10),
        Text('Licence', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 520,
        child: Obx(() {
          final s = l.status.value;
          final upd = l.update.value;
          return SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              if (s.kind == LicenseKind.developer)
                Text('This is a developer build: licensing is off. Build with XPRO_LICENSE_URL and XPRO_PUBLIC_KEY to turn it on.',
                    style: TextStyle(color: k.muted))
              else if (s.isLicensed) ...[
                row('Licensed to', s.licensee),
                row('Plan', '${s.planName}${s.seats > 0 ? ' · ${s.seats} computers' : ''}'),
                row('Licence key', s.key),
                if (s.updatesUntil.isNotEmpty) row('Updates until', s.updatesUntil),
                if (s.needsCheck) Text('Xpro will confirm the licence the next time it is online.', style: TextStyle(color: k.amber, fontSize: 12)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  CButton('Manage computers', icon: Icons.open_in_new_rounded, height: 36, onPressed: () => openInBrowser(l.accountUrl)),
                  if (!_busy) CButton('Deactivate this computer', icon: Icons.logout_rounded, color: k.red, height: 36, onPressed: _deactivate),
                ]),
              ] else ...[
                Text(
                  switch (s.kind) {
                    LicenseKind.trial => 'You are using the free trial: every feature, ${s.daysLeft} day${s.daysLeft == 1 ? '' : 's'} left. '
                        'The screens show a small "Trial" mark.',
                    LicenseKind.trialEnded => 'The free trial has ended. You can still open and prepare everything; '
                        'the screens show a large mark until you activate a licence.',
                    LicenseKind.checking => s.note.isEmpty ? 'Starting the free trial…' : s.note,
                    _ => s.note.isEmpty ? 'This computer is not activated.' : s.note,
                  },
                  style: TextStyle(color: k.text, height: 1.4),
                ),
                const SizedBox(height: 16),
                const CLabel('Licence key'),
                const SizedBox(height: 6),
                TextField(
                  controller: _key,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
                  style: const TextStyle(fontFamily: 'Menlo', letterSpacing: 2),
                  decoration: const InputDecoration(hintText: 'XPRO-XXXX-XXXX-XXXX'),
                  onSubmitted: (_) => _run(() => l.activate(_key.text), 'Activated. Thank you!'),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _busy
                      ? const SizedBox(width: 36, height: 36, child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))))
                      : CButton('Activate', icon: Icons.key_rounded, color: k.green, filled: true, height: 36, onPressed: () => _run(() => l.activate(_key.text), 'Activated. Thank you!')),
                  CButton('Buy a licence', icon: Icons.open_in_new_rounded, height: 36, onPressed: () => openInBrowser(l.pricingUrl)),
                ]),
                const SizedBox(height: 8),
                Text('Bought already? The key is in your email and in your account on the website.', style: TextStyle(color: k.muted, fontSize: 12)),
              ],
              if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error, style: TextStyle(color: k.red, fontSize: 13))),
              if (_done.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_done, style: TextStyle(color: k.green, fontSize: 13))),
              if (upd != null) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: Text('SOLEDAYO Xpro ${upd.$1} is available.', style: TextStyle(color: k.amber))),
                  if (upd.$2.isNotEmpty) CButton('Download', icon: Icons.download_rounded, height: 32, onPressed: () => openInBrowser(upd.$2)),
                ]),
              ],
            ]),
          );
        }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}
