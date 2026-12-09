import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/account.dart';
import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/config.dart';
import '../../core/fonts.dart';
import '../../core/storage.dart';
import '../../services/output_service.dart';
import '../../services/connect_hub.dart';
import '../../services/operator_link.dart';
import '../../services/recorder.dart';
import '../../widgets/brand.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import 'account_screens.dart';
import 'library_panel.dart';
import 'live_panels.dart';
import 'schedule_panel.dart';
import 'connect_dialog.dart';
import 'operators_dialog.dart';
import 'stage_designer.dart';
import 'license_dialog.dart';

/// The operator's console: library · schedule · preview / live · slides · controls.
class OperatorScreen extends StatefulWidget {
  const OperatorScreen({super.key});

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen> {
  final List<Worker> _workers = [];

  @override
  void initState() {
    super.initState();
    void show(String? m) {
      if (m == null || !mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 3)));
    }

    _workers
      ..add(ever<String?>(OutputService.to.notice, show))
      ..add(ever<String?>(Presenter.to.notice, show));
    HardwareKeyboard.instance.addHandler(_keyHandler);
    // A church server is set up but nobody is signed in on this laptop: ask straight away.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Account.to.enforced && !Account.to.signedIn.value) SignInDialog.open(context);
    });
  }

  /// Keys reach the console wherever the focus is — except while typing or when a dialog is open.
  bool _keyHandler(KeyEvent e) {
    if (!mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    return _onKey(e) == KeyEventResult.handled;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_keyHandler);
    for (final w in _workers) {
      w.dispose();
    }
    super.dispose();
  }

  /// Arrow keys / space / Esc / B / L drive the screens, unless the operator is typing.
  KeyEventResult _onKey(KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus?.context?.widget;
    if (focused is EditableText) return KeyEventResult.ignored;
    final p = Presenter.to;
    final key = e.logicalKey;
    final down = e is KeyDownEvent;
    if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.pageDown) {
      p.next();
    } else if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.pageUp) {
      p.previous();
    } else if (down && key == LogicalKeyboardKey.escape) {
      p.toggleClearText();
    } else if (down && key == LogicalKeyboardKey.keyB) {
      p.toggleBlack();
    } else if (down && key == LogicalKeyboardKey.keyL) {
      p.toggleLogo();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Scaffold(
        backgroundColor: k.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _TopBar(),
              Expanded(
                child: LayoutBuilder(builder: (_, all) {
                  // Library and schedule take about a fifth of the width each, within sensible limits,
                  // and always leave at least 440 px for preview / live / slides.
                  final w = all.maxWidth;
                  var lib = (w * 0.22).clamp(240.0, 330.0);
                  var sch = (w * 0.19).clamp(220.0, 300.0);
                  final spare = w - 24 - 440;
                  if (lib + sch > spare) {
                    final each = (spare / 2).clamp(190.0, 330.0);
                    lib = each;
                    sch = each;
                  }
                  return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  SizedBox(width: lib, child: const LibraryPanel()),
                  const SizedBox(width: 12),
                  SizedBox(width: sch, child: const SchedulePanel()),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LayoutBuilder(builder: (_, box) {
                      // The preview / live panes keep 16:9 but never take more than 45% of the height.
                      final paneHeight = (box.maxWidth - 12) / 2 * 9 / 16 + 80;
                      final maxPanes = box.maxHeight * 0.45;
                      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        SizedBox(
                          height: paneHeight > maxPanes ? maxPanes : paneHeight,
                          child: FittedBox(
                            fit: BoxFit.contain,
                            alignment: Alignment.topCenter,
                            child: SizedBox(width: box.maxWidth, height: paneHeight, child: const PreviewLivePanes()),
                          ),
                        ),
                        const Expanded(child: SlideGrid()),
                        const ControlBar(),
                      ]);
                    }),
                  ),
                ]);
                }),
              ),
              const Center(child: BrandFooter()),
            ]),
          ),
        ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return CPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(children: [
        const Wordmark(size: 13),
        const SizedBox(width: 20),
        Flexible(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const CLabel('Service'),
            Obx(() => Text(p.serviceName.value,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 14))),
          ]),
        ),
        const SizedBox(width: 20),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const CLabel('Time'),
          _Clock(style: AppFonts.readout(k.text, size: 15)),
        ]),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
        const _OutputControl(kind: OutputKind.main),
        const SizedBox(width: 8),
        const _OutputControl(kind: OutputKind.stage),
        const SizedBox(width: 8),
        Obx(() {
          final r = p.remotes;
          if (r.isEmpty) {
            return CButton('Phone', icon: Icons.phone_iphone_rounded, height: 36, tooltip: 'Connect a phone remote', onPressed: () => _ConnectDialog.open(context));
          }
          final who = r.length == 1 ? r.first.name : '${r.length} phones';
          return GestureDetector(
            onTap: () => _ConnectDialog.open(context),
            child: Tooltip(
              message: p.lastRemote.value ?? 'Phones controlling the presentation',
              child: Annunciator('Remote · $who', color: k.amber),
            ),
          );
        }),
        const SizedBox(width: 8),
        Obx(() {
          final on = LedWall.to.emergency.value.on;
          return CButton(
            on ? 'Emergency on' : 'LED Wall',
            icon: on ? Icons.warning_amber_rounded : Icons.view_quilt_outlined,
            color: on ? k.red : k.cyan,
            filled: on,
            height: 36,
            tooltip: 'LED wall: layouts, zones, outputs and the emergency message',
            onPressed: () => Get.toNamed('/led-wall'),
          );
        }),
        const SizedBox(width: 8),
        Obx(() {
          final link = OperatorLink.to;
          final p = Presenter.to;
          if (link.joined.value) {
            return GestureDetector(
              onTap: () => OperatorsDialog.open(context),
              child: Tooltip(
                message: link.status.value,
                child: Annunciator(link.connected.value ? 'Joined · ${OperatorLanes.label(link.lane.value)}' : 'Reconnecting…',
                    color: link.connected.value ? k.cyan : k.amber, blink: !link.connected.value),
              ),
            );
          }
          final n = p.operators.length;
          final waiting = p.pendingLive.length;
          return CButton(
            waiting > 0 ? 'Operators · $waiting waiting' : (n > 0 ? 'Operators · $n' : 'Operators'),
            icon: Icons.groups_2_outlined,
            color: waiting > 0 ? k.amber : (n > 0 ? k.green : null),
            filled: waiting > 0,
            height: 36,
            tooltip: 'Several operators: let other laptops join this one, or join another',
            onPressed: () => OperatorsDialog.open(context),
          );
        }),
        const SizedBox(width: 8),
        Obx(() {
          final c = ConnectHub.to;
          if (!c.active) return const SizedBox.shrink();
          final n = c.waiting.value, m = c.unread.value;
          final label = n > 0 ? 'Connect · $n new' : (m > 0 ? 'Connect · $m message${m == 1 ? '' : 's'}' : 'Connect');
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: CButton(
              label,
              icon: Icons.phone_iphone_rounded,
              color: n > 0 || m > 0 ? k.amber : null,
              filled: n > 0,
              height: 36,
              tooltip: 'Songs and announcements from phones, and the team chat',
              onPressed: () => ConnectDialog.open(context),
            ),
          );
        }),
        const _RecordButton(),
        const SizedBox(width: 8),
        const LicenseBadge(),
        const AccountChip(),
        const SizedBox(width: 4),
        PopupMenuButton<String>(
          tooltip: 'Theme',
          icon: Icon(Icons.palette_outlined, color: k.text),
          color: k.panel,
          onSelected: (name) {
            Store.setThemeName(name);
            Get.changeTheme(Cockpit.themeNamed(name));
          },
          itemBuilder: (_) => [
            for (final e in Cockpit.themeNames.entries)
              PopupMenuItem(
                value: e.key,
                child: Row(children: [
                  Expanded(child: Text(e.value, style: TextStyle(color: k.text))),
                  if (Store.themeName == e.key) Icon(Icons.check_rounded, size: 18, color: k.green),
                ]),
              ),
          ],
        ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Status light + open / close for one output window. Click the light to pick its screen.
class _OutputControl extends StatelessWidget {
  const _OutputControl({required this.kind});

  final OutputKind kind;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final out = OutputService.to;
    final ch = out.channel(kind);
    final short = kind == OutputKind.main ? 'Output' : 'Stage';
    return Obx(() {
      final status = ch.status.value;
      final screen = out.screenById(ch.screenId.value) ?? out.defaultScreen(kind);
      final where = screen?.name ?? 'window';
      final light = switch (status) {
        OutputStatus.running => Annunciator('$short · $where', color: k.green),
        OutputStatus.starting => Annunciator('$short starting', color: k.amber, blink: true),
        OutputStatus.failed => Annunciator('$short failed', color: k.red, blink: true),
        OutputStatus.off => Annunciator('$short off', color: k.muted, dim: true),
      };
      final on = status == OutputStatus.running || status == OutputStatus.starting;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        PopupMenuButton<String>(
          tooltip: '${kind.label}: choose the screen',
          color: k.panel,
          onSelected: (id) {
            if (id == '_log') {
              _showLog(context, ch);
            } else if (id == '_design') {
              StageDesigner.open(context);
            } else if (Account.to.can('outputs.manage')) {
              out.open(kind, screenId: id);
            }
          },
          itemBuilder: (_) => [
            for (final s in out.screens)
              PopupMenuItem(
                value: s.id,
                child: Row(children: [
                  CTag(s.tag, color: s.isPrimary ? k.muted : k.cyan),
                  const SizedBox(width: 8),
                  Flexible(child: Text('${s.name}  ${s.size}', overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
                  if (s.id == ch.screenId.value) ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 16, color: k.green)],
                ]),
              ),
            if (kind == OutputKind.stage) ...[
              const PopupMenuDivider(),
              PopupMenuItem(
                value: '_design',
                child: Row(children: [
                  Icon(Icons.dashboard_customize_outlined, size: 18, color: k.cyan),
                  const SizedBox(width: 8),
                  Text('Design the stage display…', style: TextStyle(color: k.text)),
                ]),
              ),
            ],
            if (ch.log.isNotEmpty) PopupMenuItem(value: '_log', child: Text('Show window log', style: TextStyle(color: k.muted))),
          ],
          child: light,
        ),
        const SizedBox(width: 6),
        on
            ? CButton('', icon: Icons.close_rounded, tooltip: 'Close the ${kind.label.toLowerCase()}', height: 36,
                onPressed: Account.to.can('outputs.manage') ? () => out.close(kind) : null)
            : CButton(short,
                icon: kind == OutputKind.main ? Icons.connected_tv_rounded : Icons.speaker_notes_outlined,
                color: kind == OutputKind.main ? k.amber : k.cyan,
                filled: kind == OutputKind.main,
                height: 36,
                tooltip: 'Open the ${kind.label.toLowerCase()} on ${screen?.name ?? 'a window'}',
                onPressed: Account.to.can('outputs.manage') ? () => out.open(kind) : null),
      ]);
    });
  }

  static void _showLog(BuildContext context, OutputChannel ch) {
    final k = Cockpit.of(context);
    showSmoothDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('${ch.kind.label} log', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 560,
          height: 360,
          child: SingleChildScrollView(child: SelectableText(ch.log.join('\n'), style: AppFonts.readout(k.muted, size: 12, weight: FontWeight.w400))),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }
}

/// "Connect a phone": the address to open on the church Wi-Fi and the PIN.
class _ConnectDialog {
  static void open(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    showSmoothDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        backgroundColor: k.panel,
        title: Text('Phones, tablets and other screens', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 520,
          child: Obx(() {
            final ips = p.addresses.isEmpty ? const ['<this laptop’s IP>'] : p.addresses.toList();
            final base = 'http://${ips.first}:${AppConfig.port}';
            Widget line(String label, String url, String hint) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CLabel(label),
                    const SizedBox(height: 4),
                    Row(children: [
                      Expanded(child: SelectableText(url, style: AppFonts.readout(k.cyan, size: 16, weight: FontWeight.w600))),
                      IconButton(
                        tooltip: 'Copy',
                        icon: Icon(Icons.copy_rounded, size: 18, color: k.muted),
                        onPressed: () => Clipboard.setData(ClipboardData(text: url)),
                      ),
                    ]),
                    Text(hint, style: TextStyle(color: k.muted, fontSize: 12)),
                  ]),
                );
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Connect to the same Wi-Fi as this laptop, then open:', style: TextStyle(color: k.text)),
              const SizedBox(height: 12),
              line('Phone remote', base, 'Next / previous, jump to a verse or chorus, the schedule, clear / logo / black.'),
              Row(children: [
                const CLabel('PIN'),
                const SizedBox(width: 12),
                Text(p.pin.value, style: AppFonts.readout(k.amber, size: 30)),
                const SizedBox(width: 12),
                TextButton(onPressed: p.newPin, child: const Text('New PIN')),
              ]),
              const SizedBox(height: 12),
              line('Stage display in a browser', '$base/stage', 'For a TV with a browser at the pulpit or for the band.'),
              line('Main output in a browser', '$base/output', 'For a smart TV, or as a full-screen browser source in OBS / vMix.'),
              line('Livestream lower third', '$base/lower', 'See-through words over the camera: add as a 1920×1080 browser source in OBS / vMix. '
                  'Add ?timer to the address to show the countdown too. For NDI, use OBS with its NDI plugin (DistroAV) to send it on.'),
              if (p.remotes.isNotEmpty) ...[
                const CLabel('Connected now'),
                const SizedBox(height: 4),
                for (final r in p.remotes) Text('• ${r.name}', style: TextStyle(color: k.text)),
              ],
            ]);
          }),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock({required this.style});

  final TextStyle style;

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return Text('${two(n.hour)}:${two(n.minute)}:${two(n.second)}', style: widget.style);
  }
}

/// REC: records the live output to Movies › SOLEDAYO Xpro. Right-click (or the arrow) for sound
/// and the recordings folder.
class _RecordButton extends StatelessWidget {
  const _RecordButton();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final r = Recorder.to;
    return Obx(() {
      final on = r.recording.value;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        CButton(
          on ? 'REC ${Recorder.clock(r.seconds.value)}' : 'Record',
          icon: on ? Icons.stop_rounded : Icons.fiber_manual_record_rounded,
          color: k.red,
          filled: on,
          height: 36,
          tooltip: r.error.value.isNotEmpty ? r.error.value : (on ? 'Stop recording' : 'Record the live output to Movies › SOLEDAYO Xpro'),
          onPressed: r.toggle,
        ),
        PopupMenuButton<String>(
          tooltip: 'Recording options',
          color: k.panel,
          icon: Icon(Icons.arrow_drop_down_rounded, color: k.muted),
          onSelected: (v) {
            if (v == '_audio') {
              r.setWithAudio(!r.withAudio.value);
            } else if (v == '_folder') {
              r.reveal();
            } else if (v.startsWith('in:')) {
              r.audioInput.value = int.tryParse(v.substring(3)) ?? 0;
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(value: '_audio', checked: r.withAudio.value, child: Text('Record sound', style: TextStyle(color: k.text))),
            for (final (i, name) in r.audioInputs)
              CheckedPopupMenuItem(value: 'in:$i', checked: r.audioInput.value == i, child: Text(name, style: TextStyle(color: k.text))),
            const PopupMenuDivider(),
            PopupMenuItem(value: '_folder', child: Text('Show recordings', style: TextStyle(color: k.text))),
          ],
        ),
      ]);
    });
  }
}
