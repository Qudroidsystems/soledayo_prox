import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/ai_assist.dart';
import '../../services/collab_sync.dart';
import '../../services/session_guard.dart';
import '../../services/timed_cues.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/glass.dart';

/// Cards over the console from the AI helpers: a verse counting down before it goes live by itself,
/// and a song being sung that is not live. They sit above the phrase cards, bottom right.
class AiCards extends StatelessWidget {
  const AiCards({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AiAssist>()) return const SizedBox.shrink();
    final a = AiAssist.to;
    return Obx(() {
      final p = a.pending.value;
      final s = a.songAsk.value;
      final lost = CollabSync.to.mainLost.value;
      final last = SessionGuard.to.offer.value;
      final soon = TimedCues.to.soon.value;
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: _slideIn,
          child: soon == null ? const SizedBox.shrink(key: ValueKey('nosoon')) : _TimedCard(key: ValueKey('timed${soon.id}'), t: soon),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: _slideIn,
          child: last == null ? const SizedBox.shrink(key: ValueKey('nolast')) : _RecoveryCard(key: ObjectKey(last), last: last),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: _slideIn,
          child: lost ? const _MainLostCard(key: ValueKey('lost')) : const SizedBox.shrink(key: ValueKey('notlost')),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: _slideIn,
          child: p == null ? const SizedBox.shrink(key: ValueKey('none')) : _Countdown(key: ObjectKey(p), p: p),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: _slideIn,
          child: s == null
              ? const SizedBox.shrink(key: ValueKey('nosong'))
              : _SongCard(key: ValueKey('song${s.songId}'), title: s.title, section: s.section, percent: s.percent),
        ),
      ]);
    });
  }

  static Widget _slideIn(Widget c, Animation<double> a) => FadeTransition(
        opacity: a,
        child: SlideTransition(position: Tween(begin: const Offset(0.15, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: c),
      );
}

class _Shell extends StatelessWidget {
  const _Shell({required this.child, required this.color});

  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          width: 360,
          child: Glass(
            radius: 14,
            border: color.withValues(alpha: 0.55),
            child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 12, 12), child: child),
          ),
        ),
      );
}

/// "Romans 8:28 goes live in 2 s" with a shrinking bar, Cancel (Esc) and Now.
class _Countdown extends StatelessWidget {
  const _Countdown({super.key, required this.p});

  final PendingLive p;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final a = AiAssist.to;
    final total = p.seconds * 1000;
    final left = p.until.difference(DateTime.now()).inMilliseconds.clamp(0, total);
    return _Shell(
      color: k.accent,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(Icons.bolt_rounded, size: 16, color: k.accent),
          const SizedBox(width: 6),
          Expanded(child: Text('Going live', style: TextStyle(color: k.muted, fontSize: 11.5, fontWeight: FontWeight.w600))),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: left / 1000, end: 0),
            duration: Duration(milliseconds: left),
            builder: (_, v, _) => Text('${v.ceil()} s', style: TextStyle(color: k.accent, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(p.label, style: TextStyle(color: k.text, fontSize: 16, fontWeight: FontWeight.w700)),
        if (p.text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(p.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text.withValues(alpha: 0.8), fontSize: 12.5, height: 1.35)),
          ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: total == 0 ? 0 : left / total, end: 0),
            duration: Duration(milliseconds: left),
            builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 4, color: k.accent, backgroundColor: k.accent.withValues(alpha: 0.15)),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: CButton('Cancel', icon: CupertinoIcons.xmark, height: 32, color: k.muted, tooltip: 'Esc · and it needs a surer match next time', onPressed: a.cancelPending),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: CButton('Now', icon: CupertinoIcons.play_fill, height: 32, color: k.accent, filled: true, tooltip: 'Put it live without waiting', onPressed: a.sendNow),
          ),
        ]),
      ]),
    );
  }
}

/// The main laptop stopped answering: take over the screens, or keep waiting.
class _MainLostCard extends StatelessWidget {
  const _MainLostCard({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final c = CollabSync.to;
    return _Shell(
      color: k.red,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(Icons.link_off_rounded, size: 16, color: k.red),
          const SizedBox(width: 6),
          Expanded(child: Text('The main laptop is not answering', style: TextStyle(color: k.text, fontSize: 13.5, fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 4),
        Text('This laptop has the schedule and what was live. Take over to drive the screens from here '
            '(move the projector cable, or point the TVs to this laptop).',
            style: TextStyle(color: k.muted, fontSize: 12, height: 1.35)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: CButton('Keep waiting', icon: CupertinoIcons.time, height: 32, color: k.muted, onPressed: c.keepWaiting)),
          const SizedBox(width: 8),
          Expanded(child: CButton('Take over', icon: CupertinoIcons.tv, height: 32, color: k.red, filled: true, onPressed: c.takeOver)),
        ]),
      ]),
    );
  }
}

/// "Way Maker is being sung" — Load live / Not now.
class _SongCard extends StatelessWidget {
  const _SongCard({super.key, required this.title, required this.section, required this.percent});

  final String title;
  final String section;
  final int percent;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final a = AiAssist.to;
    return _Shell(
      color: k.brand,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(Icons.music_note_rounded, size: 16, color: k.brand),
          const SizedBox(width: 6),
          Expanded(child: Text('Being sung, not live', style: TextStyle(color: k.muted, fontSize: 11.5, fontWeight: FontWeight.w600))),
          Text('$percent%', style: TextStyle(color: k.brand, fontSize: 11, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 4),
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text, fontSize: 16, fontWeight: FontWeight.w700)),
        Text(section, style: TextStyle(color: k.muted, fontSize: 12)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: CButton('Not now', icon: CupertinoIcons.xmark, height: 32, color: k.muted, onPressed: a.dismissSong)),
          const SizedBox(width: 8),
          Expanded(
            child: CButton('Load live', icon: CupertinoIcons.play_fill, height: 32, color: k.brand, filled: true, tooltip: 'Put this song live at the part being sung', onPressed: () {
              final c = a.songAsk.value;
              if (c != null) a.loadSong(c);
            }),
          ),
        ]),
      ]),
    );
  }
}

/// After a power cut or crash: "SoleXpro stopped at 10:32 during “Amazing Grace”, slide 3" — put it back?
class _RecoveryCard extends StatelessWidget {
  const _RecoveryCard({super.key, required this.last});

  final LastSession last;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final g = SessionGuard.to;
    final t = last.at;
    final when = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final screens = last.outputs.length;
    return _Shell(
      color: k.amber,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Icon(CupertinoIcons.bolt_horizontal_circle, size: 18, color: k.amber),
          const SizedBox(width: 8),
          Expanded(child: Text('SoleXpro stopped unexpectedly at $when', style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13))),
        ]),
        const SizedBox(height: 6),
        Text(
          [
            if (last.hadLive) 'Live: ${last.what}.',
            if (screens > 0) '$screens output window${screens == 1 ? '' : 's'} open.',
            if (last.countdown['set'] == true) 'A countdown was running.',
          ].join(' '),
          style: TextStyle(color: k.muted, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Obx(() => Row(children: [
              Expanded(
                child: CButton(g.resuming.value ? 'Putting it back…' : 'Go back to where I was',
                    icon: CupertinoIcons.arrow_counterclockwise, color: k.amber, filled: true, height: 32, onPressed: g.resuming.value ? null : g.resume),
              ),
              const SizedBox(width: 8),
              CButton('Start fresh', height: 32, color: k.muted, onPressed: g.resuming.value ? null : g.dismiss),
            ])),
      ]),
    );
  }
}

/// A minute before a timed cue: "10:00 · Welcome in 42 s" with Skip and Run now.
class _TimedCard extends StatefulWidget {
  const _TimedCard({super.key, required this.t});

  final TimedCue t;

  @override
  State<_TimedCard> createState() => _TimedCardState();
}

class _TimedCardState extends State<_TimedCard> {
  late final Timer _tick = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() {}));

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final tc = TimedCues.to;
    final at = tc.soonAt.value;
    final left = at == null ? 0 : at.difference(DateTime.now()).inSeconds.clamp(0, 99);
    return _Shell(
      color: const Color(0xFFE0A100),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Icon(CupertinoIcons.clock_fill, size: 16, color: Color(0xFFE0A100)),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${widget.t.time} · ${tc.cueOf(widget.t)?.name ?? 'Cue'}', style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
          Text(left <= 0 ? 'now' : 'in $left s', style: TextStyle(color: k.muted, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: CButton('Skip this time', height: 30, color: k.muted, onPressed: () => tc.skip(widget.t))),
          const SizedBox(width: 8),
          Expanded(child: CButton('Run now', height: 30, color: const Color(0xFFE0A100), filled: true, onPressed: () => tc.runNow(widget.t))),
        ]),
      ]),
    );
  }
}
