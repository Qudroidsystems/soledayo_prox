import 'word_study.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/fonts.dart';
import '../data/models.dart';
import '../data/stage_layout.dart';
import 'countdown_text.dart';
import 'slide_view.dart';

/// The stage display (confidence monitor) for the pulpit and the band: the slide showing now, the next
/// one, the clock / timer, messages from the operator, and a small copy of the screen, arranged as the
/// Stage Display designer says. Drawn on a 1920 × 1080 page and scaled to the window.
class StageView extends StatefulWidget {
  const StageView({super.key, required this.state, required this.layout, this.connected = true, this.preview = false});

  final LiveState state;
  final StageLayout layout;
  final bool connected;

  /// The designer's copy: no video playing.
  final bool preview;

  @override
  State<StageView> createState() => _StageViewState();
}

class _StageViewState extends State<StageView> {
  Timer? _clock;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  static const red = Color(0xFFFF6B5E), cyan = Color(0xFF4FC3F7), amber = Color(0xFFFFB020), muted = Color(0xFF93A1B2);

  String get _time {
    final g = widget.layout;
    var h = _now.hour;
    final m = _now.minute.toString().padLeft(2, '0');
    if (g.clock24) return '${h.toString().padLeft(2, '0')}:$m';
    final pm = h >= 12;
    h = h % 12 == 0 ? 12 : h % 12;
    return '$h:$m ${pm ? 'PM' : 'AM'}';
  }

  Widget _box({required String label, required Color color, required Widget child}) => Container(
        padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
        decoration: BoxDecoration(border: Border.all(color: color, width: 2), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (label.isNotEmpty) ...[Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.label(color, size: 22)), const SizedBox(height: 10)],
          Expanded(child: child),
        ]),
      );

  Widget _fit(String t, double size, Color color, {FontWeight w = FontWeight.w600, bool center = false}) {
    final text = widget.layout.uppercase ? t.toUpperCase() : t;
    return Align(
      alignment: center ? Alignment.center : Alignment.topLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: center ? Alignment.center : Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1760),
          child: Text(text, textAlign: center ? TextAlign.center : TextAlign.left, style: TextStyle(color: color, fontSize: size, height: 1.35, fontWeight: w)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.state;
    final g = widget.layout;
    final cleared = l.clearText || l.black || l.logo;
    final videoLeft = l.isVideo && l.videoLengthMs > 0 ? '  ·  ${formatCountdown(l.videoLengthMs - l.videoElapsedMs())} left' : '';
    final nowText = l.text.isNotEmpty ? WordStudy.plain(l.text) : (l.hasMedia ? '[${l.isVideo ? 'Video' : 'Picture'}: ${l.group}]$videoLeft' : '');
    final big = g.arrangement == 'lyrics' || g.arrangement == 'minimal';

    Widget now() => _box(
          label: g.arrangement == 'minimal' ? '' : 'Now${g.showGroup && l.group.isNotEmpty ? ' · ${l.group}' : ''}${cleared ? ' · (screen clear)' : ''}',
          color: red,
          child: _fit(nowText, (big ? 72 : 58) * g.nowSize, cleared ? Colors.white54 : Colors.white, center: g.arrangement == 'minimal'),
        );

    Widget next() => _box(
          label: 'Next${g.showGroup && l.nextGroup.isNotEmpty ? ' · ${l.nextGroup}' : ''}',
          color: cyan,
          child: _fit(WordStudy.plain(l.nextText), (g.arrangement == 'band' ? 56 : 40) * g.nextSize, const Color(0xFFB8C4D0), w: FontWeight.w500),
        );

    Widget clock({double size = 150}) {
      final timer = g.showTimer && l.hasTimer;
      return _box(
        label: timer ? (l.timerSource == 'x' ? 'Timer · SOLEDAYO X' : 'Countdown') : 'Clock',
        color: const Color(0xFF333333),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (timer) ...[
            Text(l.timerLabel.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.label(amber, size: 22)),
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: CountdownText(state: l, style: AppFonts.readout(Colors.white, size: size)))),
            if (l.timerNext.isNotEmpty) Text('Next: ${l.timerNext}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.label(muted, size: 20)),
            const Spacer(),
            if (g.showClock) Text('Clock $_time', style: AppFonts.readout(muted, size: 40)),
          ] else ...[
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(_time, style: AppFonts.readout(Colors.white, size: size)))),
            const Spacer(),
          ],
          if (g.showTitle) Text(l.itemTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppFonts.label(muted, size: 26)),
          const SizedBox(height: 8),
          Row(children: [
            Container(width: 14, height: 14, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.connected ? const Color(0xFF3DDC84) : red)),
            const SizedBox(width: 10),
            Text(widget.connected ? 'Connected' : 'Waiting for the operator', style: AppFonts.label(muted, size: 18)),
          ]),
        ]),
      );
    }

    Widget screen() => _box(
          label: 'On the screen',
          color: const Color(0xFF333333),
          child: Center(child: AspectRatio(aspectRatio: 16 / 9, child: SlideView(state: l, thumbnail: true, rounded: 8))),
        );

    Widget strip() => SizedBox(
          height: 84,
          child: Row(children: [
            if (g.showTitle) Expanded(child: Text(l.itemTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.label(muted, size: 30))) else const Spacer(),
            if (g.showTimer && l.hasTimer) ...[
              Text(l.timerLabel.toUpperCase(), style: AppFonts.label(amber, size: 22)),
              const SizedBox(width: 14),
              CountdownText(state: l, style: AppFonts.readout(Colors.white, size: 56)),
              const SizedBox(width: 30),
            ],
            if (g.showClock) Text(_time, style: AppFonts.readout(muted, size: 56)),
          ]),
        );

    final message = g.showMessage && l.stageMessage.isNotEmpty
        ? _MessageBar(text: l.stageMessage, flash: g.flashMessage, size: g.arrangement == 'pastor' ? 60 : 40)
        : null;

    Widget gapV() => const SizedBox(height: 24);
    Widget gapH() => const SizedBox(width: 24);

    final List<Widget> body;
    switch (g.arrangement) {
      case 'lyrics':
        body = [
          if (g.showTitle || g.showClock || g.showTimer) ...[strip(), const SizedBox(height: 12)],
          if (g.showNow) Expanded(flex: 7, child: now()),
          if (g.showNow && g.showNext) gapV(),
          if (g.showNext) Expanded(flex: 2, child: next()),
        ];
      case 'pastor':
        body = [
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (g.showClock || g.showTimer) Expanded(flex: 3, child: clock(size: 210)),
                  if ((g.showClock || g.showTimer) && g.showScreen) gapV(),
                  if (g.showScreen) Expanded(flex: 2, child: screen()),
                ]),
              ),
              gapH(),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (g.showNow) Expanded(child: now()),
                  if (g.showNow && g.showNext) gapV(),
                  if (g.showNext) Expanded(child: next()),
                ]),
              ),
            ]),
          ),
        ];
      case 'band':
        body = [
          if (g.showTitle || g.showClock || g.showTimer) ...[strip(), const SizedBox(height: 12)],
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (g.showNow) Expanded(child: now()),
              if (g.showNow && g.showNext) gapH(),
              if (g.showNext) Expanded(child: next()),
            ]),
          ),
        ];
      case 'minimal':
        body = [
          if (g.showClock || g.showTimer) ...[strip(), const SizedBox(height: 12)],
          if (g.showNow) Expanded(child: now()),
          if (g.showNext) ...[gapV(), SizedBox(height: 220, child: next())],
        ];
      default: // classic
        body = [
          Expanded(
            flex: 6,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (g.showNow) Expanded(flex: 2, child: now()),
              if (g.showNow && (g.showClock || g.showTimer || g.showScreen)) gapH(),
              if (g.showClock || g.showTimer || g.showScreen)
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (g.showScreen) Expanded(flex: 2, child: screen()),
                    if (g.showScreen && (g.showClock || g.showTimer)) gapV(),
                    if (g.showClock || g.showTimer) Expanded(flex: 3, child: clock()),
                  ]),
                ),
            ]),
          ),
          if (g.showNext) ...[gapV(), Expanded(flex: 3, child: next())],
        ];
    }

    return ColoredBox(
      color: Color(g.background),
      child: FittedBox(
        child: SizedBox(
          width: 1920,
          height: 1080,
          child: Padding(
            padding: const EdgeInsets.all(36),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (body.isEmpty) const Spacer() else ...body,
              if (message != null) ...[gapV(), message],
            ]),
          ),
        ),
      ),
    );
  }
}

/// The operator's message along the bottom; a new message flashes so the pastor notices it.
class _MessageBar extends StatefulWidget {
  const _MessageBar({required this.text, required this.flash, required this.size});

  final String text;
  final bool flash;
  final double size;

  @override
  State<_MessageBar> createState() => _MessageBarState();
}

class _MessageBarState extends State<_MessageBar> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  int _flashes = 0;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _c.reverse();
      } else if (s == AnimationStatus.dismissed && _flashes > 0) {
        _flashes--;
        _c.forward();
      }
    });
    _start();
  }

  void _start() {
    if (!widget.flash) return;
    _flashes = 3;
    _c.forward(from: 0);
  }

  @override
  void didUpdateWidget(_MessageBar old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _start();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
          decoration: BoxDecoration(
            color: Color.lerp(const Color(0xFFFFB020), Colors.white, _c.value * 0.8),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: const Color(0xFFFFB020).withValues(alpha: 0.6 * _c.value), blurRadius: 40 * _c.value)],
          ),
          child: child,
        ),
        child: Row(children: [
          Text('MESSAGE', style: AppFonts.label(Colors.black, size: 22)),
          const SizedBox(width: 20),
          Expanded(
            child: Text(widget.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.black, fontSize: widget.size, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
}
