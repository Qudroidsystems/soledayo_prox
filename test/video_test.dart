import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/services/video_tools.dart';

void main() {
  test('trimmed video length', () {
    const full = VideoMeta(durationMs: 120000);
    expect(full.lengthMs, 120000);
    expect(full.trimmed, isFalse);
    const cut = VideoMeta(durationMs: 120000, inMs: 5000, outMs: 100000);
    expect(cut.lengthMs, 95000);
    expect(cut.trimmed, isTrue);
    expect(VideoMeta.fromJson(cut.toJson()).lengthMs, 95000);
    // An end point past the real end means "to the end".
    expect(const VideoMeta(durationMs: 60000, outMs: 90000).lengthMs, 60000);
    expect(VideoTools.thumbnailOf('1764_welcome.mp4'), 'thumbs/1764_welcome.mp4.png');
  });

  test('where the video is', () {
    const paused = LiveState(media: 'v.mp4', mediaType: 'video', videoPosMs: 30000, videoLengthMs: 95000);
    expect(paused.videoElapsedMs(), 30000);
    const playing = LiveState(media: 'v.mp4', mediaType: 'video', videoPlaying: true, videoAnchorMs: 1000, videoLengthMs: 95000);
    expect(playing.videoElapsedMs(11000), 10000);
    expect(playing.videoElapsedMs(500000), 95000); // stops at the end
    const looping = LiveState(media: 'v.mp4', mediaType: 'video', videoPlaying: true, videoAnchorMs: 0, videoLengthMs: 10000, videoLoop: true);
    expect(looping.videoElapsedMs(25000), 5000);
    final back = LiveState.fromJson(const LiveState(videoVolume: 40, videoStartMs: 5000, videoEndMs: 100000, videoLengthMs: 95000).toJson());
    expect(back.videoVolume, 40);
    expect(back.videoStartMs, 5000);
    expect(back.videoLengthMs, 95000);
  });
}
