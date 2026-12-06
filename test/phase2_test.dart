import 'package:flutter_test/flutter_test.dart';
import 'package:soledayo_prox/controllers/presenter.dart';
import 'package:soledayo_prox/data/models.dart';
import 'package:soledayo_prox/data/slide_theme.dart';
import 'package:soledayo_prox/services/media_store.dart';

void main() {
  test('themes survive saving and loading', () {
    const t = SlideTheme(
      id: 7,
      name: 'Easter',
      font: 'Oswald',
      size: 1.2,
      color: 0xFFFFD54F,
      align: ThemeAlign.lowerThird,
      uppercase: true,
      band: true,
      bgKind: BackgroundKind.video,
      bgMedia: '1764_clouds.mp4',
      dim: 0.4,
    );
    final back = SlideTheme.decode(t.encode());
    expect(back.id, 7);
    expect(back.name, 'Easter');
    expect(back.align, ThemeAlign.lowerThird);
    expect(back.bgKind, BackgroundKind.video);
    expect(back.bgMedia, '1764_clouds.mp4');
    expect(back.uppercase, isTrue);
    expect(back.size, closeTo(1.2, 0.001));
  });

  test('a broken theme falls back to the classic look', () {
    expect(SlideTheme.decode('not json').name, 'Classic');
    expect(SlideTheme.builtIn, isNotEmpty);
  });

  test('media file names are checked', () {
    expect(MediaStore.typeOf('Welcome.MP4'), 'video');
    expect(MediaStore.typeOf('flyer.jpeg'), 'image');
    expect(MediaStore.typeOf('notes.docx'), '');
    expect(MediaStore.isSafe('1764_flyer.png'), isTrue);
    expect(MediaStore.isSafe('pres_1764/page-001.png'), isTrue);
    expect(MediaStore.isSafe('../secret.txt'), isFalse);
    expect(MediaStore.isSafe('/etc/passwd'), isFalse);
  });

  test('presentations become one picture slide per page', () {
    final item = ScheduleItem.presentation(name: 'Notices', pages: ['pres_1/page-001.png', 'pres_1/page-002.png']);
    expect(item.kind, ScheduleKind.presentation);
    expect(item.slides.length, 2);
    expect(item.slides.first.hasMedia, isTrue);
    expect(item.slides.first.mediaType, 'image');
    expect(Presenter.slideCodes(item.slides, scripture: false), ['1', '2']);
  });

  test('a video item and its theme survive the saved schedule', () {
    final v = ScheduleItem.media(name: 'Offering loop', file: '1764_offering.mp4', type: 'video').copyWith(themeId: 3);
    final back = ScheduleItem.fromJson(v.toJson());
    expect(back.kind, ScheduleKind.media);
    expect(back.slides.single.isVideo, isTrue);
    expect(back.themeId, 3);
    expect(back.copyWith(clearTheme: true).themeId, isNull);
  });

  test('video timing reaches the output windows', () {
    const s = LiveState(media: 'v.mp4', mediaType: 'video', videoPlaying: true, videoAnchorMs: 1234, videoLoop: true, bgMedia: 'bg.mp4', bgMediaType: 'video');
    final back = LiveState.fromJson(s.toJson());
    expect(back.isVideo, isTrue);
    expect(back.videoPlaying, isTrue);
    expect(back.videoAnchorMs, 1234);
    expect(back.videoLoop, isTrue);
    expect(back.bgMediaType, 'video');
  });
}
