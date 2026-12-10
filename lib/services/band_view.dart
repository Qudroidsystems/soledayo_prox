import 'package:get/get.dart';

import '../controllers/presenter.dart';
import '../data/models.dart';
import 'feature_pages.dart';
import 'hub_server.dart';

/// Musician stage view: what the band needs on a tablet or TV (/band): the song's key and tempo,
/// the part being sung with its chords, the next part, and the song's road map (V1 C V2 C B C).
class BandView extends GetxService {
  static BandView get to => Get.isRegistered<BandView>() ? Get.find() : Get.put(BandView(), permanent: true);

  BandView watch() {
    HubServer.pages['/band'] = () => bandPageHtml;
    Presenter.snapshotExtras['band'] = state;
    return this;
  }

  static final _chord = RegExp(r'\[[^\]]*\]');

  static String _plain(String s) => s.replaceAll(_chord, '').replaceAll(RegExp(r'[^a-z0-9]+', caseSensitive: false), ' ').trim().toLowerCase();

  /// The slide's lines with chords where the song has a chart for that part (lines without one stay plain).
  static List<String> chartFor(Song? song, SlideData slide) {
    final lines = slide.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final chart = song?.chordsFor(slide.group) ?? '';
    if (chart.isEmpty) return lines;
    final chartLines = chart.split('\n').where((l) => l.trim().isNotEmpty).toList();
    final used = <int>{};
    return [
      for (final l in lines)
        () {
          final want = _plain(l);
          for (var i = 0; i < chartLines.length; i++) {
            if (!used.contains(i) && _plain(chartLines[i]) == want) {
              used.add(i);
              return chartLines[i].trim();
            }
          }
          return l;
        }(),
    ];
  }

  Map<String, dynamic> state() {
    final p = Presenter.to;
    final item = p.liveItem.value;
    final i = p.liveSlide.value;
    final slides = p.liveSlides;
    Song? song;
    if (item?.kind == ScheduleKind.song && item?.songId != null) song = p.songs.firstWhereOrNull((s) => s.id == item!.songId);
    Map<String, dynamic>? part(int at) {
      if (at < 0 || at >= slides.length) return null;
      final s = slides[at];
      return {'label': s.group, 'lines': chartFor(song, s)};
    }

    // The next part that is different from this one (a part split over two slides counts once).
    var nextAt = i + 1;
    while (nextAt < slides.length && i >= 0 && slides[nextAt].group == slides[i].group) {
      nextAt++;
    }
    return {
      'kind': item?.kind.name ?? '',
      'title': item?.title ?? '',
      if (song != null) 'song': {'title': song.title, 'author': song.author, 'key': song.key, 'bpm': song.bpm, 'chords': song.chords.isNotEmpty},
      'now': part(i),
      'then': i >= 0 && i + 1 < slides.length && slides[i + 1].group == slides[i].group ? part(i + 1) : null,
      'next': part(nextAt),
    };
  }
}
