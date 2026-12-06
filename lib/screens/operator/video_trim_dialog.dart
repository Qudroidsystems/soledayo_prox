import 'package:flutter/material.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../core/fonts.dart';
import '../../data/models.dart';
import '../../services/media_store.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/video_layer.dart';

/// Choose the part of a video to play: skip an intro, stop before the end.
class VideoTrimDialog extends StatefulWidget {
  const VideoTrimDialog({super.key, required this.item});

  final MediaItem item;

  static Future<void> open(BuildContext context, MediaItem item) =>
      showSmoothDialog<void>(context: context, builder: (_) => VideoTrimDialog(item: item));

  @override
  State<VideoTrimDialog> createState() => _VideoTrimDialogState();
}

class _VideoTrimDialogState extends State<VideoTrimDialog> {
  late int _duration = Presenter.to.metaFor(widget.item.file).durationMs;
  late RangeValues _range;
  int _previewAt = 0; // where the preview shows (ms in the file)
  bool _playing = false;
  int _anchor = 0;

  @override
  void initState() {
    super.initState();
    final m = Presenter.to.metaFor(widget.item.file);
    _range = RangeValues(m.inMs.toDouble(), (m.outMs > 0 ? m.outMs : m.durationMs).toDouble());
    _previewAt = m.inMs;
  }

  void _gotDuration(int ms) {
    if (_duration == ms) return;
    Presenter.to.reportVideoDuration(widget.item.file, ms);
    setState(() {
      final firstTime = _duration == 0;
      _duration = ms;
      if (firstTime || _range.end > ms || _range.end == 0) _range = RangeValues(_range.start.clamp(0.0, ms.toDouble()), ms.toDouble());
    });
  }

  void _play() => setState(() {
        _playing = !_playing;
        if (_playing) _anchor = DateTime.now().millisecondsSinceEpoch;
      });

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final max = _duration > 0 ? _duration.toDouble() : 1.0;
    final range = RangeValues(_range.start.clamp(0.0, max), _range.end.clamp(0.0, max) == 0 ? max : _range.end.clamp(0.0, max));
    final length = (range.end - range.start).round();

    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.content_cut_rounded, color: k.cyan),
        const SizedBox(width: 10),
        Expanded(child: Text('Trim “${widget.item.title}”', overflow: TextOverflow.ellipsis, style: TextStyle(color: k.text))),
      ]),
      content: SizedBox(
        width: 640,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: ColoredBox(
                color: Colors.black,
                child: VideoLayer(
                  path: MediaStore.pathOf(widget.item.file),
                  fit: BoxFit.contain,
                  playing: _playing,
                  anchorMs: _anchor,
                  posMs: _previewAt - range.start.round() < 0 ? 0 : _previewAt - range.start.round(),
                  startMs: range.start.round(),
                  endMs: range.end.round() >= max.round() ? 0 : range.end.round(),
                  muted: false,
                  volume: 70,
                  onDuration: _gotDuration,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_duration == 0)
            Text('Reading the video…', style: TextStyle(color: k.muted))
          else ...[
            RangeSlider(
              values: range,
              max: max,
              labels: RangeLabels(formatCountdown(range.start.round()), formatCountdown(range.end.round())),
              divisions: (_duration ~/ 500).clamp(1, 2000),
              onChanged: (r) => setState(() {
                // Show the frame at whichever end is being moved.
                _previewAt = (r.start != _range.start ? r.start : r.end).round();
                _range = r;
                _playing = false;
              }),
            ),
            Row(children: [
              Text('Start ${formatCountdown(range.start.round())}', style: AppFonts.readout(k.text, size: 13)),
              const Spacer(),
              Text('Plays ${formatCountdown(length)}', style: AppFonts.readout(k.cyan, size: 13)),
              const Spacer(),
              Text('End ${formatCountdown(range.end.round())}', style: AppFonts.readout(k.text, size: 13)),
            ]),
          ],
          const SizedBox(height: 10),
          Row(children: [
            CButton(_playing ? 'Pause' : 'Play part', icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded, onPressed: _duration == 0 ? null : _play),
            const SizedBox(width: 8),
            CButton('Reset', onPressed: _duration == 0 ? null : () => setState(() => _range = RangeValues(0, max))),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: _duration == 0
              ? null
              : () {
                  final end = range.end.round();
                  p.setVideoTrim(widget.item.file, range.start.round(), end >= _duration - 100 ? 0 : end);
                  Navigator.pop(context);
                },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
