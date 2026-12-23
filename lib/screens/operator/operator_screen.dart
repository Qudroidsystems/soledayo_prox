import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../controllers/account.dart';
import '../../controllers/dock.dart';
import '../../controllers/led_wall.dart';
import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/config.dart';
import '../../core/fonts.dart';
import '../../core/storage.dart';
import '../../services/crash_log.dart';
import '../../services/ai_assist.dart';
import '../../services/hardware_control.dart';
import '../../services/output_history.dart';
import '../../services/output_service.dart';
import '../../services/connect_hub.dart';
import '../../services/operator_link.dart';
import '../../services/recorder.dart';
import '../../widgets/brand.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/animated_menu.dart';
import '../../widgets/glass.dart';
import '../../widgets/motion.dart';
import '../../widgets/toast.dart';
import 'account_screens.dart';
import 'church_tools.dart';
import 'team_dialog.dart';
import 'connect_dialog.dart';
import 'ai_cards.dart';
import 'command_palette.dart';
import 'dock_view.dart';
import 'message_dialog.dart';
import 'studio_panels.dart';
import 'transcription_settings.dart';
import 'appearance_settings.dart';
import 'operators_dialog.dart';
import 'phrase_asks.dart';
import 'service_tools.dart';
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
      Toaster.show(context, m);
    }

    _workers
      ..add(ever<String?>(OutputService.to.notice, show))
      ..add(ever<String?>(Presenter.to.notice, show));
    HardwareKeyboard.instance.addHandler(_keyHandler);
    // A church server is set up but nobody is signed in on this laptop: ask straight away.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Account.to.enforced && !Account.to.signedIn.value) SignInDialog.open(context);
      if (mounted && CrashLog.lastCrash != null) {
        Toaster.show(context, 'SoleXpro closed unexpectedly last time. What it was doing is saved in Settings › Diagnostics.',
            duration: const Duration(seconds: 8));
      }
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

  static const _digits = [
    PhysicalKeyboardKey.digit1,
    PhysicalKeyboardKey.digit2,
    PhysicalKeyboardKey.digit3,
    PhysicalKeyboardKey.digit4,
    PhysicalKeyboardKey.digit5,
    PhysicalKeyboardKey.digit6,
    PhysicalKeyboardKey.digit7,
    PhysicalKeyboardKey.digit8,
    PhysicalKeyboardKey.digit9,
  ];

  /// Arrow keys / space / Esc / B / L drive the screens, unless the operator is typing.
  KeyEventResult _onKey(KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final mod = hw.isMetaPressed || hw.isControlPressed;
    // ⌘K / Ctrl+K opens the search from anywhere, even from a text box.
    if (e is KeyDownEvent && mod && e.logicalKey == LogicalKeyboardKey.keyK) {
      CommandPalette.open(context);
      return KeyEventResult.handled;
    }
    // Typing in any text box: the focus sits on the Focus widget inside the EditableText, so
    // look up from it too (Space, L and B are letters there, not shortcuts).
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx != null && (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null)) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      // ⌘Z / Ctrl+Z undoes the last change on the screens; with Shift, redo.
      if (mod && e.logicalKey == LogicalKeyboardKey.keyZ) {
        hw.isShiftPressed ? OutputHistory.to.redo() : OutputHistory.to.undo();
        return KeyEventResult.handled;
      }
      // Esc while a verse counts down to going live: cancel it (not "clear the words").
      if (!hw.isShiftPressed && e.logicalKey == LogicalKeyboardKey.escape && AiAssist.to.cancelPending()) {
        return KeyEventResult.handled;
      }
      // Shift+Esc: panic, everything to the logo.
      if (hw.isShiftPressed && e.logicalKey == LogicalKeyboardKey.escape) {
        OutputHistory.to.panic();
        return KeyEventResult.handled;
      }
      // ⌘⌥1…9 / Ctrl+Alt+1…9: saved workspaces (by the key's place, since ⌥ changes the character).
      if (mod && hw.isAltPressed) {
        final n = _digits.indexOf(e.physicalKey);
        if (n >= 0) {
          final d = DockController.to;
          if (n >= d.workspaceNames.length) {
            Presenter.to.say('No workspace ${n + 1} yet: save one in DOCKS');
          } else if (!d.applyWorkspace(d.workspaceNames[n])) {
            Presenter.to.say('Unlock the layout to switch workspace');
          }
          return KeyEventResult.handled;
        }
      }
    }
    // Keys learned in Tools › Controllers (clickers, foot pedals, spare keys) come first.
    if (HardwareControl.to.handleKey(e)) return KeyEventResult.handled;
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
        body: Stack(children: [
          // Glass look: soft colour behind the frosted panels.
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              child: k.glass ? const AmbientBackdrop(key: ValueKey('glass')) : const SizedBox.shrink(key: ValueKey('solid')),
            ),
          ),
          SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _TopBar(),
              const _RehearsalBanner(),
              const SizedBox(height: 8),
              const Expanded(child: DockArea()),
              const SizedBox(height: 4),
              const StudioStatusBar(),
              const Center(child: BrandFooter()),
            ]),
          ),
        ),
          // Verses found from what the preacher said, waiting for a yes.
          // Above them: a verse counting down before it goes live, a song being sung that is not live.
          const Positioned(
            right: 18,
            bottom: 64,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [AiCards(), PhraseAsks()]),
          ),
          // Team logins: the PIN pad over the console when nobody is signed in.
          const TeamLock(),
        ]),
    );
  }
}

/// The studio top bar: the name, DOCKS and the layout lock; the outputs in the middle;
/// LIVE, LOGO, BLACK, alerts, settings and the theme on the right.
class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final out = OutputService.to;
    return Glass(
      radius: k.radius,
      border: k.apple && !k.isDark && !k.glass ? Colors.transparent : null,
      clip: false,
      child: Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(children: [
        Tooltip(
          message: 'SoleXpro',
          child: Image.asset('assets/brand/solexpro-mark.png', width: 22, height: 22, filterQuality: FilterQuality.medium),
        ),
        const SizedBox(width: 7),
        const Wordmark(size: 14),
        const SizedBox(width: 18),
        const DocksMenu(),
        // While the layout is locked, panels cannot be dragged or resized: say so, with one-click unlock.
        Obx(() {
          final d = DockController.to;
          if (!d.locked.value) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Tooltip(
              message: 'The layout is locked: panels cannot be dragged or resized. Click to unlock.',
              child: InkWell(
                borderRadius: BorderRadius.circular(7),
                onTap: d.toggleLock,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: k.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: k.amber.withValues(alpha: 0.6)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.lock_outline_rounded, size: 14, color: k.amber),
                    const SizedBox(width: 4),
                    Text('Layout locked', style: TextStyle(color: k.text, fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          );
        }),
        const SizedBox(width: 8),
        const _SearchPill(),
        const SizedBox(width: 14),
        Flexible(
          child: Obx(() => Text(p.serviceName.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.muted, fontSize: 12))),
        ),
        Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const _OutputToggle(kind: OutputKind.main, label: 'Audience', icon: CupertinoIcons.desktopcomputer),
            const _OutputToggle(kind: OutputKind.stage, label: 'Stage', icon: CupertinoIcons.tv),
            const _NdiToggle(),
          ]),
        ),
        Obx(() {
          p.version.value;
          final onAir = out.channel(OutputKind.main).status.value == OutputStatus.running && !p.black.value;
          return Row(mainAxisSize: MainAxisSize.min, children: [
            _LiveBadge(onAir: onAir && !p.rehearsal.value),
            const SizedBox(width: 6),
            _WordToggle('REHEARSE',
                on: p.rehearsal.value,
                tooltip: 'Rehearsal: the congregation’s screens hold what they show now; the stage display and band view follow you',
                onTap: () => p.rehearsal.value ? _RehearsalBanner.leave(context) : p.startRehearsal()),
            _WordToggle('LOGO', on: p.logo.value, tooltip: 'Show the church logo (L)', onTap: p.toggleLogo),
            _WordToggle('BLACK', on: p.black.value, tooltip: 'Blank the screen (B)', onTap: p.toggleBlack),
            _WordToggle('PANIC', on: false, tooltip: 'Everything off to the logo (Shift+Esc). Undo brings it back.', onTap: OutputHistory.to.panic),
            const _UndoButton(),
          ]);
        }),
        const SizedBox(width: 10),
        _BarIcon(label: 'Tools', icon: CupertinoIcons.square_grid_2x2, tooltip: 'Captions, phones following along, livestream, band view, controllers, imports, sermon summary, song reports', onTap: () => ServiceToolsDialog.open(context)),
        _BarIcon(label: 'Alerts', icon: CupertinoIcons.bell, tooltip: 'Messages on the screen', onTap: () => MessageDialog.open(context)),
        _BarIcon(label: 'Settings', icon: CupertinoIcons.gear_alt, tooltip: 'Outputs, phone remote, LED wall, operators, recording, licence', onTap: () => _MoreTools.open(context)),
        const _ThemeMenuButton(),
        const SizedBox(width: 8),
        _BarIcon(
          label: 'Church',
          icon: CupertinoIcons.building_2_fill,
          tooltip: 'Rooms & campuses, Bible packs, announcements, team, backup, giving, sermon archive',
          onTap: () => ChurchToolsDialog.open(context),
        ),
        const SizedBox(width: 8),
        _Clock(style: AppFonts.readout(k.muted, size: 12)),
      ]),
    ),
    );
  }
}

/// LIVE in the top bar: lights up in the accent colour and breathes while the audience screen shows.
class _LiveBadge extends StatefulWidget {
  const _LiveBadge({required this.onAir});

  final bool onAir;

  @override
  State<_LiveBadge> createState() => _LiveBadgeState();
}

class _LiveBadgeState extends State<_LiveBadge> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState();
    if (widget.onAir) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_LiveBadge old) {
    super.didUpdateWidget(old);
    if (widget.onAir && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!widget.onAir && _pulse.isAnimating) {
      _pulse.animateTo(0, duration: const Duration(milliseconds: 250));
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final on = widget.onAir;
    return Tooltip(
      message: on ? 'The audience screen is showing' : 'The audience screen is off or black',
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_pulse.value);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: on ? k.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: on ? k.accent : k.edge),
              boxShadow: on ? [BoxShadow(color: k.accent.withValues(alpha: 0.25 + 0.35 * t), blurRadius: 6 + 10 * t)] : const [],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Opacity(opacity: on ? 0.55 + 0.45 * (1 - t) : 1, child: Icon(Icons.circle, size: 7, color: on ? k.onAccent : k.muted)),
              const SizedBox(width: 6),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 250),
                style: TextStyle(color: on ? k.onAccent : k.muted, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1),
                child: const Text('LIVE'),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// Theme in the top bar: an animated menu with the six looks, each with a small colour preview.
class _ThemeMenuButton extends StatelessWidget {
  const _ThemeMenuButton();

  @override
  Widget build(BuildContext context) {
    final dark = Cockpit.of(context).isDark;
    return Builder(
      builder: (anchor) => _BarIcon(
        label: 'Theme',
        icon: dark ? CupertinoIcons.moon_stars : CupertinoIcons.sun_max,
        tooltip: 'Studio, Cockpit or Apple, dark or light',
        onTap: () => showAnimatedMenu<String>(
          anchor: anchor,
          width: 280,
          alignRight: true,
          builder: (context, close) {
            final current = Store.themeName;
            var i = 0;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const MenuHeading('Theme'),
              for (final e in Cockpit.themeNames.entries)
                MenuItemRow(
                  index: i++,
                  title: e.value,
                  subtitle: _blurb[e.key],
                  checked: current == e.key,
                  leading: _Swatch(Cockpit.byName(e.key)),
                  onTap: () {
                    Store.setThemeName(e.key);
                    Get.changeTheme(Cockpit.themeNamed(e.key));
                    close(e.key);
                  },
                ),
              const SizedBox(height: 4),
            ]);
          },
        ),
      ),
    );
  }

  static const _blurb = {
    'studio-dark': 'Slate navy, indigo and orange',
    'studio-light': 'Cool white, indigo and orange',
    'cockpit-dark': 'Instrument panel, amber',
    'cockpit-light': 'Instrument panel, daylight',
    'apple-dark': 'macOS style, system blue',
    'apple-light': 'macOS style, light',
  };
}

/// A tiny picture of a look: its background, a panel and the accent.
class _Swatch extends StatelessWidget {
  const _Swatch(this.c);

  final Cockpit c;

  @override
  Widget build(BuildContext context) => Container(
        width: 34,
        height: 24,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(5), border: Border.all(color: c.line)),
        child: Row(children: [
          Expanded(child: Container(decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(width: 2),
          Column(children: [
            Expanded(child: Container(width: 7, decoration: BoxDecoration(color: c.brand, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 2),
            Expanded(child: Container(width: 7, decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(2)))),
          ]),
        ]),
      );
}

/// An icon with a small label under it (top bar). Under the mouse a soft tile appears behind it
/// and the icon grows a little; pressed, it dips.
class _BarIcon extends StatefulWidget {
  const _BarIcon({required this.label, required this.icon, required this.onTap, this.tooltip, this.on = false});

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool on;

  @override
  State<_BarIcon> createState() => _BarIconState();
}

class _BarIconState extends State<_BarIcon> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final w = widget;
    final enabled = w.onTap != null;
    final lift = enabled && _hover;
    final fg = !enabled ? k.muted.withValues(alpha: 0.5) : (w.on ? k.onBrand : (lift ? k.text : k.text.withValues(alpha: 0.85)));
    return Tooltip(
      message: w.tooltip ?? w.label,
      waitDuration: const Duration(milliseconds: 400),
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() {
          _hover = false;
          _down = false;
        }),
        child: GestureDetector(
          onTapDown: enabled ? (_) => setState(() => _down = true) : null,
          onTapUp: enabled ? (_) => setState(() => _down = false) : null,
          onTapCancel: () => setState(() => _down = false),
          onTap: w.onTap,
          child: AnimatedScale(
            scale: _down ? 0.92 : 1,
            duration: const Duration(milliseconds: 110),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              width: 58,
              height: 44,
              decoration: BoxDecoration(
                color: w.on ? k.brand : (lift ? k.text.withValues(alpha: k.isDark ? 0.07 : 0.05) : Colors.transparent),
                borderRadius: BorderRadius.circular(k.apple ? 10 : 8),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                AnimatedScale(
                  scale: lift ? 1.14 : 1,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  child: Icon(w.icon, size: 17, color: fg),
                ),
                const SizedBox(height: 2),
                Text(w.label, style: TextStyle(color: fg, fontSize: 9.5, fontWeight: lift ? FontWeight.w600 : FontWeight.w500)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// LOGO / BLACK: a word that fills in when on.
class _WordToggle extends StatelessWidget {
  const _WordToggle(this.label, {required this.on, required this.onTap, this.tooltip});

  final String label;
  final bool on;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Tooltip(
      message: tooltip ?? label,
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(left: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: on ? k.accent : Colors.transparent, borderRadius: BorderRadius.circular(5)),
          child: Text(label, style: TextStyle(color: on ? k.onAccent : k.text, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1)),
        ),
      ),
    );
  }
}

/// Audience / Stage in the top bar: click to open or close that output; the arrow picks the screen.
class _OutputToggle extends StatelessWidget {
  const _OutputToggle({required this.kind, required this.label, required this.icon});

  final OutputKind kind;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final out = OutputService.to;
    final ch = out.channel(kind);
    return Obx(() {
      final status = ch.status.value;
      final on = status == OutputStatus.running || status == OutputStatus.starting;
      final screen = out.screenById(ch.screenId.value) ?? out.defaultScreen(kind);
      final may = Account.to.can('outputs.manage');
      return Row(mainAxisSize: MainAxisSize.min, children: [
        _BarIcon(
          label: status == OutputStatus.failed ? '$label!' : label,
          icon: icon,
          on: on,
          tooltip: on ? 'Close the ${kind.label.toLowerCase()}' : 'Open the ${kind.label.toLowerCase()} on ${screen?.name ?? 'a window'}',
          onTap: may ? () => on ? out.close(kind) : out.open(kind) : null,
        ),
      ]);
    });
  }
}

/// NDI output on and off: the main output and the see-through lower third for vMix, OBS (DistroAV) and Qudroid.
class _NdiToggle extends StatelessWidget {
  const _NdiToggle();

  @override
  Widget build(BuildContext context) {
    final out = OutputService.to;
    final ch = out.channel(OutputKind.ndi);
    return Obx(() {
      final status = ch.status.value;
      final on = status == OutputStatus.running || status == OutputStatus.starting;
      final may = Account.to.can('outputs.manage');
      return _BarIcon(
        label: status == OutputStatus.failed ? 'NDI!' : 'NDI',
        icon: CupertinoIcons.dot_radiowaves_left_right,
        on: on,
        tooltip: on
            ? 'Stop NDI ("SoleXpro Main" and "SoleXpro Lower Third")'
            : 'Send the output and a see-through lower third over NDI, for vMix, OBS (DistroAV) and Qudroid',
        onTap: may
            ? () {
                if (on) {
                  out.close(OutputKind.ndi);
                } else {
                  out.open(OutputKind.ndi);
                }
                Store.setNdiOn(!on);
              }
            : null,
      );
    });
  }
}

/// Settings: the outputs with their screens, phone remote, LED wall, operators, Connect, recording,
/// licence and account (everything the old top bar held).
class _MoreTools {
  static void open(BuildContext context) {
    final k = Cockpit.of(context);
    showSmoothDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('Settings', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 640,
          child: Builder(builder: (context) {
            final p = Presenter.to;
            return SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 8, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        const _OutputControl(kind: OutputKind.main),
              const _OutputControl(kind: OutputKind.stage),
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
              const LicenseBadge(),
              const AccountChip(),
            ]),
                Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1, color: k.edge)),
                const AppearanceSettings(),
                Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1, color: k.edge)),
                const TranscriptionSettings(),
                Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1, color: k.edge)),
                const _Diagnostics(),
              ]),
            );
          }),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }
}

/// Settings › Diagnostics: where the diary is, and what happened if the app closed unexpectedly.
class _Diagnostics extends StatelessWidget {
  const _Diagnostics();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final crash = CrashLog.lastCrash;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Diagnostics', style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 14)),
      const SizedBox(height: 6),
      Text(
        'SoleXpro keeps a diary of clicks and errors. If it ever closes by itself, send the log to support.',
        style: TextStyle(color: k.muted, fontSize: 12),
      ),
      if (crash != null) ...[
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: k.red.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: k.red.withValues(alpha: 0.4))),
          child: Text('The last session ended unexpectedly.${crash.isEmpty ? '' : '\n$crash'}', style: TextStyle(color: k.text, fontSize: 12)),
        ),
      ],
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: SelectableText(CrashLog.folder, style: TextStyle(color: k.muted, fontSize: 11.5))),
        CButton('Show log', icon: Icons.folder_open_rounded, height: 32, onPressed: () async {
          final f = CrashLog.file;
          if (f == null) return;
          try {
            if (Platform.isMacOS) {
              await Process.run('open', ['-R', f.path]);
            } else if (Platform.isWindows) {
              await Process.run('explorer', ['/select,', f.path]);
            } else {
              await Process.run('xdg-open', [CrashLog.folder]);
            }
          } catch (_) {}
        }),
      ]),
    ]);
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

/// REC: records the live output to Movies › SoleXpro. Right-click (or the arrow) for sound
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
          tooltip: r.error.value.isNotEmpty ? r.error.value : (on ? 'Stop recording' : 'Record the live output to ${Platform.isWindows ? 'Videos' : 'Movies'} › SoleXpro'),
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

/// The search box in the top bar: opens the command palette (⌘K / Ctrl+K).
class _SearchPill extends StatefulWidget {
  const _SearchPill();

  @override
  State<_SearchPill> createState() => _SearchPillState();
}

class _SearchPillState extends State<_SearchPill> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Tooltip(
      message: 'Find and show anything: verses, songs, schedule, media, cues, actions',
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: () => CommandPalette.open(context),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: k.text.withValues(alpha: _hover ? 0.09 : 0.05),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: k.edge),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.search_rounded, size: 15, color: k.muted),
              const SizedBox(width: 6),
              Text('Search', style: TextStyle(color: k.muted, fontSize: 12)),
              const SizedBox(width: 10),
              Text('${OutputHistory.mod}K', style: TextStyle(color: k.muted.withValues(alpha: 0.8), fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Undo in the top bar: back to what the screens showed before the last change.
class _UndoButton extends StatelessWidget {
  const _UndoButton();

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final h = OutputHistory.to;
    return Obx(() {
      final can = h.undoCount.value > 0;
      final label = h.undoLabel.value;
      final by = h.undoBy.value;
      return Tooltip(
        message: can ? 'Undo (${OutputHistory.mod}Z)${by.isEmpty ? '' : ' $by’s change'}: back to $label' : 'Nothing to undo',
        child: IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: can ? h.undo : null,
          icon: Icon(Icons.undo_rounded, size: 18, color: can ? k.text : k.muted.withValues(alpha: 0.5)),
        ),
      );
    });
  }
}

/// Across the console while rehearsing: the congregation's screens are held.
class _RehearsalBanner extends StatelessWidget {
  const _RehearsalBanner();

  /// Leaving rehearsal: show what is live now, or only the background.
  static Future<void> leave(BuildContext context) async {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final choice = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: k.panel,
        title: Text('Leave rehearsal?', style: TextStyle(color: k.text)),
        content: SizedBox(
          width: 420,
          child: Text(
            'The congregation’s screens will follow the console again. '
            'What is live now is “${p.liveItem.value?.title ?? 'nothing'}”.',
            style: TextStyle(color: k.muted),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Keep rehearsing')),
          TextButton(onPressed: () => Navigator.pop(d, 'clear'), child: const Text('Leave, words cleared')),
          FilledButton(onPressed: () => Navigator.pop(d, 'show'), child: const Text('Leave and show it')),
        ],
      ),
    );
    if (choice == null) return;
    p.endRehearsal(clearWords: choice == 'clear');
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    return Obx(() => AnimatedSize(
          duration: const Duration(milliseconds: 240),
          child: !p.rehearsal.value
              ? const SizedBox(width: double.infinity)
              : Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: k.amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: k.amber.withValues(alpha: 0.7)),
                  ),
                  child: Row(children: [
                    Icon(CupertinoIcons.pause_circle_fill, size: 16, color: k.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'REHEARSAL · the congregation’s screens, rooms, livestream and phones are held. The stage display, band view and remotes follow you.',
                        style: TextStyle(color: k.text, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                    CButton('Leave rehearsal', height: 26, color: k.amber, onPressed: () => leave(context)),
                  ]),
                ),
        ));
  }
}
