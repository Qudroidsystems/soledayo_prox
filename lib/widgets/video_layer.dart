import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../services/crash_log.dart';

/// Plays a video file inside a slide (media_kit: hardware decoding on macOS and Windows).
///
/// Several windows can show the same video in step: the operator sends the wall-clock moment the
/// video was at its start ([anchorMs]) and each window seeks to match if it drifts. [anchorMs] = 0
/// means "just play" (looping backgrounds).
///
/// [startMs] / [endMs] play only part of the file (a trimmed intro or ending); [volume] is 0–100.
class VideoLayer extends StatefulWidget {
  const VideoLayer({
    super.key,
    required this.path,
    this.playing = true,
    this.anchorMs = 0,
    this.posMs = 0,
    this.loop = false,
    this.muted = true,
    this.volume = 100,
    this.startMs = 0,
    this.endMs = 0,
    this.fit = BoxFit.cover,
    this.onDuration,
  });

  final String path;
  final bool playing;
  final int anchorMs;

  /// Position within the trimmed part while paused.
  final int posMs;
  final bool loop;
  final bool muted;
  final int volume;
  final int startMs;
  final int endMs;
  final BoxFit fit;

  /// Told the file's full length once it is known (the operator's Live pane reports it).
  final void Function(int ms)? onDuration;

  @override
  State<VideoLayer> createState() => _VideoLayerState();
}

class _VideoLayerState extends State<VideoLayer> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);
  Timer? _sync;
  String? _opened;
  StreamSubscription<Duration>? _pos;
  StreamSubscription<Duration>? _dur;

  @override
  void initState() {
    super.initState();
    _open();
    _sync = Timer.periodic(const Duration(seconds: 3), (_) => _align());
    _pos = _player.stream.position.listen(_watchEnd);
    _dur = _player.stream.duration.listen((d) {
      if (d > Duration.zero) widget.onDuration?.call(d.inMilliseconds);
    });
  }

  @override
  void didUpdateWidget(covariant VideoLayer old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      _open();
      return;
    }
    if (old.muted != widget.muted || old.volume != widget.volume) _player.setVolume(_volume);
    if (old.loop != widget.loop) _player.setPlaylistMode(_playlistMode);
    if (old.playing != widget.playing ||
        old.anchorMs != widget.anchorMs ||
        old.posMs != widget.posMs ||
        old.startMs != widget.startMs ||
        old.endMs != widget.endMs) {
      _align(force: true);
    }
  }

  double get _volume => widget.muted ? 0 : widget.volume.clamp(0, 100).toDouble();

  /// The player loops the whole file by itself; a trimmed part is looped by [_watchEnd].
  PlaylistMode get _playlistMode => widget.loop && widget.startMs == 0 && widget.endMs == 0 ? PlaylistMode.single : PlaylistMode.none;

  Future<void> _open() async {
    _opened = widget.path;
    try {
      await _player.setVolume(_volume);
      await _player.setPlaylistMode(_playlistMode);
      CrashLog.note('Video open ${widget.path.split(Platform.pathSeparator).last}');
      await _player.open(Media(Uri.file(widget.path).toString()), play: widget.playing);
      // Once loaded, jump to where the other screens are.
      Future<void>.delayed(const Duration(milliseconds: 500), () => _align(force: true));
    } catch (_) {}
  }

  int get _end {
    final total = _player.state.duration.inMilliseconds;
    if (widget.endMs > 0 && (total == 0 || widget.endMs < total)) return widget.endMs;
    return total;
  }

  /// Where the video should be now (in the file), from the operator's clock.
  Duration? get _target {
    final w = widget;
    final length = _end - w.startMs;
    if (!w.playing) return Duration(milliseconds: w.startMs + w.posMs);
    if (w.anchorMs == 0) return null;
    var ms = DateTime.now().millisecondsSinceEpoch - w.anchorMs;
    if (w.loop && length > 0) ms %= length;
    if (ms < 0) ms = 0;
    if (length > 0 && ms > length) ms = length;
    return Duration(milliseconds: w.startMs + ms);
  }

  /// A trimmed video stops (or loops) at its end point.
  void _watchEnd(Duration p) {
    final w = widget;
    if (w.endMs <= 0 || !_player.state.playing) return;
    if (p.inMilliseconds >= _end) {
      if (w.loop) {
        _player.seek(Duration(milliseconds: w.startMs));
      } else {
        _player.pause();
      }
    }
  }

  Future<void> _align({bool force = false}) async {
    if (!mounted || _opened != widget.path) return;
    try {
      final t = _target;
      if (t != null) {
        final drift = (_player.state.position - t).inMilliseconds.abs();
        if (drift > (force ? 250 : 700)) await _player.seek(t);
      }
      final atEnd = _end > 0 && t != null && t.inMilliseconds >= _end - 50 && !widget.loop;
      if (widget.playing && !atEnd && !_player.state.playing) await _player.play();
      if ((!widget.playing || atEnd) && _player.state.playing) await _player.pause();
    } catch (_) {}
  }

  @override
  void dispose() {
    _sync?.cancel();
    _pos?.cancel();
    _dur?.cancel();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Video(controller: _controller, controls: NoVideoControls, fit: widget.fit, fill: Colors.transparent);
}
