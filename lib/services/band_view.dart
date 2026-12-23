import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import '../data/chords.dart';
import '../data/models.dart';
import 'feature_pages.dart';
import 'hub_server.dart';

/// Musician stage view: what the band needs on a tablet or TV (/band): the song's key and tempo,
/// the part being sung with its chords, the next part, and the song's road map (V1 C V2 C B C).
///
/// Today's key: the worship leader can set the key a song is sung in at this service (Tools › Band view);
/// every band screen follows, on top of the transpose and capo each player sets on their own device.
/// /band/charts is the whole service's chord sheet in today's keys, ready to print.
class BandView extends GetxService {
  static BandView get to => Get.isRegistered<BandView>() ? Get.find() : Get.put(BandView(), permanent: true);

  static const _keysKey = 'band_today_keys_v1';
  static final GetStorage _box = GetStorage();

  /// Today's key of a song in the schedule, by schedule item id (only where it differs from the song's key).
  final RxMap<String, String> todayKeys = <String, String>{}.obs;

  BandView watch() {
    HubServer.pages['/band'] = () => bandPageHtml;
    HubServer.pages['/band/charts'] = chartsHtml;
    Presenter.snapshotExtras['band'] = state;
    try {
      final j = _box.read<Map>(_keysKey);
      if (j != null) todayKeys.assignAll(j.map((k, v) => MapEntry('$k', '$v')));
    } catch (_) {}
    return this;
  }

  Song? songOf(ScheduleItem? item) {
    if (item?.kind != ScheduleKind.song || item?.songId == null) return null;
    return Presenter.to.songs.firstWhereOrNull((s) => s.id == item!.songId);
  }

  /// The key [item] is sung in today: set for this service, or the song's own key.
  String todayKey(ScheduleItem item, Song? song) => todayKeys[item.id] ?? song?.key ?? '';

  /// Half steps from the song's key to today's key.
  int shiftFor(ScheduleItem? item, Song? song) {
    if (item == null || song == null || song.key.isEmpty) return 0;
    return Chords.distance(song.key, todayKey(item, song));
  }

  /// Sets today's key for [item] (the song's own key clears it) and tells the band screens.
  void setTodayKey(ScheduleItem item, String key) {
    final song = songOf(item);
    if (song == null || key.trim().isEmpty || key == song.key) {
      todayKeys.remove(item.id);
    } else {
      todayKeys[item.id] = key;
    }
    // Only items still in the schedule are kept.
    final ids = Presenter.to.schedule.map((x) => x.id).toSet();
    todayKeys.removeWhere((id, _) => !ids.contains(id));
    _box.write(_keysKey, Map<String, String>.from(todayKeys));
    Presenter.to.publish();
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
    final song = songOf(item);
    final shift = shiftFor(item, song);
    final today = item == null || song == null ? '' : todayKey(item, song);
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
      // 'key' is the key the chords are written in; 'shift' moves them to today's key ('today').
      if (song != null)
        'song': {'title': song.title, 'author': song.author, 'key': song.key, 'today': today, 'shift': shift, 'bpm': song.bpm, 'chords': song.chords.isNotEmpty},
      'now': part(i),
      'then': i >= 0 && i + 1 < slides.length && slides[i + 1].group == slides[i].group ? part(i + 1) : null,
      'next': part(nextAt),
    };
  }
}

String _esc(String s) => const HtmlEscape().convert(s);

/// /band/charts: every song in the schedule with its chords, in today's keys, ready to print (or to read
/// on a tablet). ?nns=1 writes Nashville numbers instead of chord names.
String chartsHtml() {
  final p = Presenter.to;
  final b = BandView.to;
  final out = StringBuffer();
  var n = 0;
  for (final item in p.schedule) {
    final song = b.songOf(item);
    if (song == null) continue;
    n++;
    final shift = b.shiftFor(item, song);
    final key = b.todayKey(item, song);
    out.write('<section><h2><span class="n">$n</span>${_esc(song.title)}</h2><div class="meta">');
    if (key.isNotEmpty) out.write('<b class="key">Key ${_esc(key)}</b>');
    if (shift != 0 && song.key.isNotEmpty) out.write('<span>written in ${_esc(song.key)}</span>');
    if (song.bpm.isNotEmpty) out.write('<span>${_esc(song.bpm)} bpm</span>');
    if (song.author.isNotEmpty) out.write('<span>${_esc(song.author)}</span>');
    out.write('</div>');
    final order = song.arrangementCodes.trim();
    if (order.isNotEmpty) out.write('<div class="order">${_esc(order)}</div>');
    final charts = song.chords;
    final parts = charts.isNotEmpty ? charts.entries.map((e) => (e.key, e.value)) : song.sections.map((x) => (x.label, x.text));
    for (final (label, text) in parts) {
      out.write('<div class="part"><h3>${_esc(label)}</h3>');
      for (final raw in text.split('\n')) {
        final line = raw.trimRight();
        if (line.trim().isEmpty) continue;
        out.write(_chartLine(Chords.transposeText(line, shift, toKey: key), key));
      }
      out.write('</div>');
    }
    out.write('</section>');
  }
  final body = n == 0 ? '<p class="empty">No songs in the schedule yet.</p>' : out.toString();
  final title = _esc(p.serviceName.value.isEmpty ? 'Chord charts' : p.serviceName.value);
  return '''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>$title · chords</title><style>
*{box-sizing:border-box}body{margin:0;padding:24px;font:15px/1.3 -apple-system,system-ui,Segoe UI,Roboto,sans-serif;color:#111;background:#fff}
header{display:flex;align-items:center;gap:12px;margin-bottom:12px}header h1{flex:1;margin:0;font-size:22px}
button{font:600 14px system-ui;padding:6px 12px;border-radius:8px;border:1px solid #bbb;background:#f4f4f6;cursor:pointer}button.on{background:#5B67E8;color:#fff;border-color:#5B67E8}
main{columns:2 380px;column-gap:32px}
section{break-inside:avoid-page;margin:0 0 22px}h2{margin:0 0 4px;font-size:19px;display:flex;gap:8px;align-items:center}
h2 .n{display:inline-grid;place-items:center;width:24px;height:24px;border-radius:50%;background:#5B67E8;color:#fff;font-size:13px}
.meta{display:flex;gap:10px;flex-wrap:wrap;color:#555;font-size:13px;margin-bottom:4px}.key{color:#F0610F}
.order{font:700 12px ui-monospace,Menlo,monospace;color:#5B67E8;margin-bottom:6px}
.part{break-inside:avoid;margin:6px 0 10px}h3{margin:0 0 2px;font-size:12px;letter-spacing:.08em;text-transform:uppercase;color:#5B67E8}
.line{display:flex;flex-wrap:wrap;align-items:flex-end;margin:0 0 4px}.seg{display:inline-flex;flex-direction:column;white-space:pre}
.seg b{font-weight:800;color:#C2410C;font-size:13px;height:16px}.nns .seg b.c,.seg b.nn{display:none}.nns .seg b.nn{display:block}
.empty{color:#777}
@media print{body{padding:0}header button{display:none}main{columns:2;column-gap:24px}}
</style></head><body><header><h1>$title</h1><button id="nns">Nashville numbers</button><button onclick="print()">Print</button></header>
<main>$body</main><script>
const b=document.getElementById('nns');function set(on){document.body.classList.toggle('nns',on);b.classList.toggle('on',on);try{localStorage.setItem('charts_nns',on?'1':'')}catch(e){}}
b.onclick=()=>set(!document.body.classList.contains('nns'));
set(location.search.includes('nns=1')||(()=>{try{return localStorage.getItem('charts_nns')==='1'}catch(e){return false}})());
</script></body></html>''';
}

/// One chart line as chords over the words, each chord also as a Nashville number for [key].
String _chartLine(String line, String key) {
  final re = RegExp(r'\[([^\]]*)\]');
  final b = StringBuffer('<div class="line">');
  var last = 0;
  var chord = '';
  void seg(String c, String text) {
    if (c.isEmpty && text.isEmpty) return;
    final nn = c.isEmpty || key.isEmpty ? c : Chords.nashville(c, key);
    b.write('<span class="seg"><b class="c">${_esc(c.isEmpty ? ' ' : c)}</b><b class="nn">${_esc(nn.isEmpty ? ' ' : nn)}</b><span>${_esc(text.isEmpty ? ' ' : text)}</span></span>');
  }

  for (final m in re.allMatches(line)) {
    if (!Chords.isChord(m[1]!)) continue;
    if (m.start > last || chord.isNotEmpty) seg(chord, line.substring(last, m.start));
    chord = m[1]!;
    last = m.end;
  }
  seg(chord, line.substring(last));
  b.write('</div>');
  return b.toString();
}
