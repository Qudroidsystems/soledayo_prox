import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../data/led.dart';
import '../data/models.dart';
import '../services/media_store.dart';
import '../services/video_tools.dart';
import 'countdown_text.dart';
import 'motion_background.dart';
import 'slide_view.dart';
import 'video_layer.dart';

/// Draws one layout on an output canvas: every zone in its place, each showing its own content.
///
/// The same widget draws the LED output window (full size, videos playing) and the operator's
/// preview / live copies ([thumbnail]: videos shown as a still, nothing heavy).
class LedCanvas extends StatelessWidget {
  const LedCanvas({
    super.key,
    required this.layout,
    required this.canvas,
    required this.live,
    this.zoneStart = const {},
    this.themes = const {},
    this.emergency,
    this.thumbnail = false,
    this.fit = BoxFit.contain,
    this.brightness = 1.0,
    this.sound = false,
    this.selectedZone,
    this.onZoneTap,
    this.testPattern = false,
    this.cabinet = Size.zero,
  });

  /// null = nothing live on this output yet (black).
  final LedLayout? layout;

  /// The output's canvas in pixels (zones are scaled from the layout's canvas to this).
  final Size canvas;

  /// The live slide (for live-slide and countdown zones).
  final LiveState live;
  final Map<String, int> zoneStart;
  final Map<int, Map<String, dynamic>> themes;

  /// Shown over everything when set.
  final LedEmergency? emergency;
  final bool thumbnail;
  final BoxFit fit;
  final double brightness;
  final bool sound;

  /// Operator copies: outline one zone and report clicks on zones.
  final String? selectedZone;
  final void Function(String zoneId)? onZoneTap;

  final bool testPattern;
  final Size cabinet;

  @override
  Widget build(BuildContext context) {
    final l = layout;
    final sx = l == null ? 1.0 : canvas.width / l.width;
    final sy = l == null ? 1.0 : canvas.height / l.height;
    final e = emergency;
    final body = SizedBox(
      width: canvas.width,
      height: canvas.height,
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Colors.black),
        if (l != null)
          for (final z in l.zones)
            Positioned(
              key: ValueKey('${l.id}/${z.id}'),
              left: z.x * sx,
              top: z.y * sy,
              width: z.w * sx,
              height: z.h * sy,
              child: _ZoneFrame(
                selected: selectedZone == z.id,
                onTap: onZoneTap == null ? null : () => onZoneTap!(z.id),
                child: ClipRect(
                  child: ZoneView(
                    zone: z,
                    layoutId: l.id,
                    live: live,
                    startMs: zoneStart[LedTiming.key(l.id, z.id)] ?? 0,
                    theme: z.themeId == null ? null : themes[z.themeId],
                    thumbnail: thumbnail,
                    sound: sound,
                  ),
                ),
              ),
            ),
        if (testPattern) _TestPattern(canvas: canvas, cabinet: cabinet),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          child: e != null && e.on ? EmergencyView(key: const ValueKey('emergency'), emergency: e) : const SizedBox.shrink(key: ValueKey('none')),
        ),
        if (brightness < 0.99) IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: (1 - brightness).clamp(0.0, 0.9)))),
      ]),
    );
    return FittedBox(fit: fit, child: RepaintBoundary(child: body));
  }
}

class _ZoneFrame extends StatelessWidget {
  const _ZoneFrame({required this.child, required this.selected, this.onTap});

  final Widget child;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (onTap == null && !selected) return child;
    return MouseRegion(
      cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(fit: StackFit.expand, children: [
          child,
          if (selected) IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 12)))),
        ]),
      ),
    );
  }
}

/// One zone's content, laid out in the zone's own pixels.
class ZoneView extends StatelessWidget {
  const ZoneView({
    super.key,
    required this.zone,
    required this.layoutId,
    required this.live,
    this.startMs = 0,
    this.theme,
    this.thumbnail = false,
    this.sound = false,
  });

  final LedZone zone;
  final String layoutId;
  final LiveState live;
  final int startMs;
  final Map<String, dynamic>? theme;
  final bool thumbnail;
  final bool sound;

  @override
  Widget build(BuildContext context) {
    final z = zone;
    return LayoutBuilder(builder: (_, box) {
      final size = Size(box.maxWidth.isFinite ? box.maxWidth : z.w, box.maxHeight.isFinite ? box.maxHeight : z.h);
      Widget content;
      if (z.hidden) {
        content = const SizedBox.shrink();
      } else {
        content = switch (z.kind) {
          ZoneKind.live => _live(size),
          ZoneKind.media => z.items.isEmpty ? _empty('No picture or video chosen') : _media(z.items.first, size, loopVideo: true),
          ZoneKind.playlist => z.items.isEmpty ? _empty('Playlist is empty') : _Cycling(zone: z, startMs: startMs, builder: (i) => _media(z.items[i], size, loopVideo: true)),
          ZoneKind.announcements => z.items.isEmpty ? _empty('No announcements') : _Cycling(zone: z, startMs: startMs, builder: (i) => _announcement(i, size)),
          ZoneKind.scripture => _scripture(size),
          ZoneKind.clock => _ClockFace(zone: z, size: size),
          ZoneKind.countdown => _countdown(size),
          ZoneKind.ticker => _Ticker(zone: z, size: size, still: thumbnail),
          ZoneKind.camera => _camera(size),
        };
      }
      // Live slides draw their own background (the slide theme).
      if (z.kind == ZoneKind.live && !z.hidden) return content;
      return Stack(fit: StackFit.expand, children: [
        ColoredBox(color: Color(z.background)),
        if (MotionBackgrounds.indexOf(z.bgMedia) != null)
          MotionBackground(index: MotionBackgrounds.indexOf(z.bgMedia)!)
        else if (z.bgMedia.isNotEmpty)
          _file(z.bgMedia, z.bgMediaType, BoxFit.cover, loop: true, muted: true),
        content,
      ]);
    });
  }

  double get _scale => zone.textScale.clamp(0.3, 3.0);

  Color get _fg => Color(zone.textColor);

  Color get _accent => Color(zone.accent);

  Widget _empty(String why) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: FittedBox(child: Text(why, style: TextStyle(color: _fg.withValues(alpha: 0.5), fontSize: 40))),
        ),
      );

  /// The live slide, laid out for this zone's shape (words wrap to the zone's width).
  Widget _live(Size size) {
    var s = live;
    if (theme != null) s = s.copyWith(theme: theme);
    final ratio = size.width / (size.height <= 0 ? 1 : size.height);
    return SlideView(
      state: s,
      animate: !thumbnail,
      thumbnail: thumbnail,
      playVideo: !thumbnail,
      forceMute: !sound,
      canvas: Size((1080 * ratio).clamp(480.0, 8000.0), 1080),
    );
  }

  BoxFit get _fit => switch (zone.fit) {
        'contain' => BoxFit.contain,
        'fill' => BoxFit.fill,
        _ => BoxFit.cover,
      };

  Widget _media(ZoneItem item, Size size, {bool loopVideo = true}) {
    if (item.media.isEmpty) return _empty(item.title.isEmpty ? 'Nothing chosen' : item.title);
    return _file(item.media, item.mediaType, _fit, loop: loopVideo, muted: !(zone.sound && sound));
  }

  Widget _file(String rel, String type, BoxFit fit, {required bool loop, required bool muted}) {
    final path = MediaStore.pathOf(rel);
    if (path.isEmpty) return const SizedBox.shrink();
    if (type == 'video') {
      if (thumbnail) {
        final thumb = MediaStore.pathOf(VideoTools.thumbnailOf(rel));
        if (thumb.isNotEmpty && File(thumb).existsSync()) {
          return Image.file(File(thumb), fit: fit, cacheWidth: 480, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink());
        }
        return const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white54, size: 64));
      }
      return VideoLayer(key: ValueKey('v$rel'), path: path, fit: fit, loop: loop, muted: muted, volume: muted ? 0 : 100);
    }
    return Image.file(File(path), key: ValueKey('i$rel'), fit: fit, cacheWidth: thumbnail ? 480 : null, gaplessPlayback: true, errorBuilder: (_, __, ___) => const SizedBox.shrink());
  }

  /// A card: small heading, title, words, and "2 of 5" — sized from the zone's height.
  Widget _announcement(int i, Size size) {
    final it = zone.items[i];
    final unit = (size.shortestSide / 12) * _scale;
    final hasMedia = it.media.isNotEmpty;
    final words = Padding(
      padding: EdgeInsets.all(unit * 0.9),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (zone.heading.isNotEmpty)
          Text(zone.heading.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: _accent, fontSize: unit * 0.55, fontWeight: FontWeight.w800, letterSpacing: unit * 0.06)),
        if (zone.heading.isNotEmpty) SizedBox(height: unit * 0.4),
        if (it.title.isNotEmpty)
          Text(it.title, maxLines: 3, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: _fg, fontSize: unit * 1.15, fontWeight: FontWeight.w800, height: 1.15)),
        if (it.body.isNotEmpty) ...[
          SizedBox(height: unit * 0.35),
          Flexible(
            child: Text(it.body, overflow: TextOverflow.fade,
                style: TextStyle(color: _fg.withValues(alpha: 0.85), fontSize: unit * 0.7, height: 1.35)),
          ),
        ],
        const Spacer(),
        if (zone.items.length > 1)
          Text('${i + 1} of ${zone.items.length}', style: TextStyle(color: _fg.withValues(alpha: 0.55), fontSize: unit * 0.45)),
      ]),
    );
    if (!hasMedia) return words;
    // With a picture: the picture fills the zone, the words sit on a dark band at the bottom.
    return Stack(fit: StackFit.expand, children: [
      _file(it.media, it.mediaType, BoxFit.cover, loop: true, muted: true),
      if (it.title.isNotEmpty || it.body.isNotEmpty)
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: double.infinity,
            color: Colors.black.withValues(alpha: 0.55),
            padding: EdgeInsets.all(unit * 0.6),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (it.title.isNotEmpty) Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: unit * 0.9, fontWeight: FontWeight.w800)),
              if (it.body.isNotEmpty) Text(it.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white70, fontSize: unit * 0.6)),
            ]),
          ),
        ),
    ]);
  }

  Widget _scripture(Size size) {
    final unit = (size.shortestSide / 12) * _scale;
    if (zone.passage.trim().isEmpty) return _empty('Choose a Bible verse');
    return Padding(
      padding: EdgeInsets.all(unit * 0.9),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(zone.reference.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(color: _accent, fontSize: unit * 0.6, fontWeight: FontWeight.w800, letterSpacing: unit * 0.05)),
        SizedBox(height: unit * 0.4),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: size.width - unit * 1.8,
              child: Text(zone.passage, style: TextStyle(color: _fg, fontSize: unit * 0.85, height: 1.4, fontWeight: FontWeight.w500)),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _countdown(Size size) {
    final unit = (size.shortestSide / 6) * _scale;
    if (!live.hasTimer) {
      return Center(child: Text('No countdown running', textAlign: TextAlign.center, style: TextStyle(color: _fg.withValues(alpha: 0.5), fontSize: unit * 0.35)));
    }
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: EdgeInsets.all(unit * 0.3),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (live.timerLabel.isNotEmpty) Text(live.timerLabel, style: TextStyle(color: _fg.withValues(alpha: 0.8), fontSize: unit * 0.4, fontWeight: FontWeight.w600)),
            CountdownText(state: live, normal: _fg, style: TextStyle(fontSize: unit * 1.6, fontWeight: FontWeight.w700, height: 1.1)),
          ]),
        ),
      ),
    );
  }

  Widget _camera(Size size) => Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2B3440), Color(0xFF11161D)])),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.videocam_outlined, color: Colors.white54, size: 120),
                const SizedBox(height: 16),
                Text(zone.name, style: const TextStyle(color: Colors.white70, fontSize: 48, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                const Text('Live camera comes in part 2', style: TextStyle(color: Colors.white38, fontSize: 32)),
              ]),
            ),
          ),
        ),
      );
}

/// Shows item after item, changing at the times every window works out from [startMs].
class _Cycling extends StatefulWidget {
  const _Cycling({required this.zone, required this.startMs, required this.builder});

  final LedZone zone;
  final int startMs;
  final Widget Function(int index) builder;

  @override
  State<_Cycling> createState() => _CyclingState();
}

class _CyclingState extends State<_Cycling> {
  Timer? _timer;
  int _index = 0;

  int _now() => DateTime.now().millisecondsSinceEpoch;

  int _current() => LedTiming.index(startMs: widget.startMs, nowMs: _now(), seconds: widget.zone.seconds, count: widget.zone.items.length);

  @override
  void initState() {
    super.initState();
    _index = _current();
    _schedule();
  }

  @override
  void didUpdateWidget(_Cycling old) {
    super.didUpdateWidget(old);
    _index = _current();
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (widget.zone.items.length <= 1) return;
    final wait = LedTiming.untilNext(startMs: widget.startMs, nowMs: _now(), seconds: widget.zone.seconds);
    _timer = Timer(Duration(milliseconds: wait + 20), () {
      if (!mounted) return;
      setState(() => _index = _current());
      _schedule();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.zone.items.length;
    final i = n == 0 ? 0 : _index.clamp(0, n - 1);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 600),
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, if (current != null) current]),
      child: KeyedSubtree(key: ValueKey('${widget.zone.id}#$i#${n == 0 ? '' : widget.zone.items[i].media}${n == 0 ? '' : widget.zone.items[i].title}'), child: widget.builder(i)),
    );
  }
}

class _ClockFace extends StatefulWidget {
  const _ClockFace({required this.zone, required this.size});

  final LedZone zone;
  final Size size;

  @override
  State<_ClockFace> createState() => _ClockFaceState();
}

class _ClockFaceState extends State<_ClockFace> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  Widget build(BuildContext context) {
    final z = widget.zone;
    final unit = (widget.size.shortestSide / 5) * z.textScale.clamp(0.3, 3.0);
    final fg = Color(z.textColor);
    var h = _now.hour;
    var suffix = '';
    if (!z.clock24) {
      suffix = h >= 12 ? ' PM' : ' AM';
      h = h % 12 == 0 ? 12 : h % 12;
    }
    final time = '${z.clock24 ? h.toString().padLeft(2, '0') : h}:${_now.minute.toString().padLeft(2, '0')}';
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: EdgeInsets.all(unit * 0.2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: time, style: TextStyle(fontSize: unit * 1.4, fontWeight: FontWeight.w700)),
              if (suffix.isNotEmpty) TextSpan(text: suffix, style: TextStyle(fontSize: unit * 0.5, fontWeight: FontWeight.w600)),
            ]), style: TextStyle(color: fg, height: 1.1)),
            Text('${_days[_now.weekday - 1]} ${_now.day} ${_months[_now.month - 1]}', style: TextStyle(color: fg.withValues(alpha: 0.7), fontSize: unit * 0.32)),
          ]),
        ),
      ),
    );
  }
}

/// Text moving from right to left, over and over.
class _Ticker extends StatefulWidget {
  const _Ticker({required this.zone, required this.size, this.still = false});

  final LedZone zone;
  final Size size;
  final bool still;

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 20));
  double _textWidth = 0;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(_Ticker old) {
    super.didUpdateWidget(old);
    if (old.zone.text != widget.zone.text || old.size != widget.size || old.zone.textScale != widget.zone.textScale || old.still != widget.still) _measure();
  }

  /// Works out how long one pass takes: about 2.5 seconds per zone width, whatever the size.
  void _measure() {
    final tp = TextPainter(text: TextSpan(text: _text, style: _style), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    _textWidth = tp.width;
    final pxPerSecond = widget.size.width / 2.5;
    final seconds = ((widget.size.width + _textWidth) / (pxPerSecond <= 0 ? 200 : pxPerSecond)).clamp(4.0, 300.0);
    _c.duration = Duration(milliseconds: (seconds * 1000).round());
    if (widget.still) {
      _c.stop();
    } else {
      _c.repeat();
    }
  }

  String get _text => widget.zone.text.trim().isEmpty ? ' ' : widget.zone.text.trim();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  TextStyle get _style => TextStyle(
        color: Color(widget.zone.textColor),
        fontSize: widget.size.height * 0.5 * widget.zone.textScale.clamp(0.3, 2.0),
        fontWeight: FontWeight.w700,
      );

  @override
  Widget build(BuildContext context) {
    final text = _text;
    final w = _textWidth;
    final line = Text(text, maxLines: 1, softWrap: false, style: _style);
    if (widget.still) {
      return Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.only(left: widget.size.height * 0.3), child: line));
    }
    return ClipRect(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final x = widget.size.width - (widget.size.width + w) * _c.value;
          return Stack(children: [Positioned(left: x, top: 0, bottom: 0, child: Center(child: child))]);
        },
        child: line,
      ),
    );
  }
}

/// The emergency message, over everything.
class EmergencyView extends StatelessWidget {
  const EmergencyView({super.key, required this.emergency});

  final LedEmergency emergency;

  @override
  Widget build(BuildContext context) {
    final e = emergency;
    return ColoredBox(
      color: e.background,
      child: LayoutBuilder(builder: (_, box) {
        final unit = (box.maxHeight.isFinite ? box.maxHeight : 1080) / 10;
        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: (box.maxWidth.isFinite ? box.maxWidth : 1920) * 0.9),
              child: Padding(
                padding: EdgeInsets.all(unit * 0.5),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(e.headline.isEmpty ? 'Please wait' : e.headline,
                      textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: unit * 1.1, fontWeight: FontWeight.w800, height: 1.15)),
                  if (e.line2.isNotEmpty) ...[
                    SizedBox(height: unit * 0.4),
                    Text(e.line2, textAlign: TextAlign.center, style: TextStyle(color: const Color(0xFFFFD2CC), fontSize: unit * 0.5, fontWeight: FontWeight.w500)),
                  ],
                ]),
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// A grid to line up the LED processor: the canvas edge, cabinet lines, the centre and the size.
class _TestPattern extends StatelessWidget {
  const _TestPattern({required this.canvas, required this.cabinet});

  final Size canvas;
  final Size cabinet;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomPaint(
          painter: _PatternPainter(cabinet),
          child: Center(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: canvas.height * 0.04, vertical: canvas.height * 0.02),
              color: Colors.black,
              child: Text('${canvas.width.round()} × ${canvas.height.round()}',
                  style: TextStyle(color: Colors.white, fontSize: canvas.height * 0.08, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      );
}

class _PatternPainter extends CustomPainter {
  _PatternPainter(this.cabinet);

  final Size cabinet;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF101010));
    final grid = Paint()
      ..color = const Color(0xFF3A3A3A)
      ..strokeWidth = 2;
    final cw = cabinet.width > 8 ? cabinet.width : size.width / 10;
    final ch = cabinet.height > 8 ? cabinet.height : size.height / 4;
    for (var x = cw; x < size.width; x += cw) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = ch; y < size.height; y += ch) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final center = Paint()
      ..color = const Color(0xFF4FC3F7)
      ..strokeWidth = 3;
    canvas.drawLine(Offset(size.width / 2, 0), Offset(size.width / 2, size.height), center);
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), center);
    canvas.drawRect(
      (Offset.zero & size).deflate(3),
      Paint()
        ..color = const Color(0xFFFF6B5E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6,
    );
  }

  @override
  bool shouldRepaint(_PatternPainter old) => old.cabinet != cabinet;
}
