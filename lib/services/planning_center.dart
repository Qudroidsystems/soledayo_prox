import 'dart:convert';
import 'dart:io';

import 'package:get_storage/get_storage.dart';

import '../data/models.dart';

/// A service type in Planning Center ("Sunday Morning").
class PcoServiceType {
  const PcoServiceType(this.id, this.name);
  final String id;
  final String name;
}

/// A plan (one service on one date).
class PcoPlan {
  const PcoPlan(this.id, this.title, this.dates, this.series);
  final String id;
  final String title;
  final String dates;
  final String series;

  String get label => [if (title.isNotEmpty) title, if (series.isNotEmpty) series, dates].join(' · ');
}

/// An item of a plan, as SoleXpro understands it.
class PcoItem {
  PcoItem({required this.kind, required this.title, this.description = '', this.song});

  /// 'song' | 'header' | 'media' | 'item'
  final String kind;
  final String title;
  final String description;

  /// For songs: the song made from Planning Center's song and arrangement (lyrics, key, tempo, chords, CCLI).
  final Song? song;
}

/// Planning Center Services: reads service plans with a Personal Access Token (made at
/// api.planningcenteronline.com/oauth/applications › Personal Access Tokens: an application id and a secret).
class PlanningCenter {
  PlanningCenter._();

  static const base = 'https://api.planningcenteronline.com/services/v2';
  static final _box = GetStorage();

  static String get appId => _box.read<String>('pco_app_id') ?? '';
  static String get secret => _box.read<String>('pco_secret') ?? '';
  static bool get connected => appId.isNotEmpty && secret.isNotEmpty;

  static Future<void> saveToken(String id, String s) async {
    await _box.write('pco_app_id', id.trim());
    await _box.write('pco_secret', s.trim());
  }

  static Future<void> forget() async {
    await _box.remove('pco_app_id');
    await _box.remove('pco_secret');
  }

  static Future<Map<String, dynamic>> _get(String path) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await c.getUrl(Uri.parse(path.startsWith('http') ? path : '$base$path'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Basic ${base64Encode(utf8.encode('$appId:$secret'))}');
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 25));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 401) throw Exception('Planning Center did not accept the token. Check the application id and secret.');
      if (res.statusCode == 403) throw Exception('This Planning Center account cannot read Services plans.');
      if (res.statusCode >= 400) throw Exception('Planning Center answered ${res.statusCode}.');
      return Map<String, dynamic>.from(jsonDecode(body) as Map);
    } on SocketException {
      throw Exception('Could not reach Planning Center. Is the internet on?');
    } finally {
      c.close(force: true);
    }
  }

  static List<Map<String, dynamic>> _data(Map<String, dynamic> j) => [for (final x in (j['data'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];

  static Map<String, dynamic> _attrs(Map<String, dynamic> x) => Map<String, dynamic>.from((x['attributes'] as Map?) ?? const {});

  static Future<List<PcoServiceType>> serviceTypes() async {
    final j = await _get('/service_types?per_page=50&order=sequence');
    return [for (final x in _data(j)) PcoServiceType('${x['id']}', '${_attrs(x)['name'] ?? ''}')];
  }

  /// The next plans (and the most recent one) of a service type.
  static Future<List<PcoPlan>> plans(String typeId) async {
    final future = await _get('/service_types/$typeId/plans?filter=future&order=sort_date&per_page=8');
    final past = await _get('/service_types/$typeId/plans?filter=past&order=-sort_date&per_page=2');
    PcoPlan plan(Map<String, dynamic> x) {
      final a = _attrs(x);
      return PcoPlan('${x['id']}', '${a['title'] ?? ''}', '${a['dates'] ?? a['short_dates'] ?? ''}', '${a['series_title'] ?? ''}');
    }

    return [for (final x in _data(future)) plan(x), for (final x in _data(past)) plan(x)];
  }

  /// The items of a plan, with songs built from their arrangements.
  static Future<List<PcoItem>> items(String typeId, String planId) async {
    final j = await _get('/service_types/$typeId/plans/$planId/items?per_page=100&include=song,arrangement,key');
    return parseItems(j);
  }

  /// Reads an items response (with included songs, arrangements and keys). Public for tests.
  static List<PcoItem> parseItems(Map<String, dynamic> j) {
    final included = <String, Map<String, dynamic>>{};
    for (final x in (j['included'] as List? ?? const [])) {
      final m = Map<String, dynamic>.from(x as Map);
      included['${m['type']}:${m['id']}'] = m;
    }
    Map<String, dynamic>? rel(Map<String, dynamic> x, String name) {
      final r = ((x['relationships'] as Map?)?[name] as Map?)?['data'];
      if (r is! Map) return null;
      return included['${r['type']}:${r['id']}'];
    }

    final out = <PcoItem>[];
    for (final x in _data(j)) {
      final a = _attrs(x);
      final type = '${a['item_type'] ?? 'item'}';
      final title = '${a['title'] ?? ''}'.trim();
      final desc = '${a['description'] ?? ''}'.trim();
      if (type != 'song') {
        out.add(PcoItem(kind: type, title: title, description: desc));
        continue;
      }
      final song = rel(x, 'song');
      final arr = rel(x, 'arrangement');
      final key = rel(x, 'key');
      final sa = song == null ? <String, dynamic>{} : _attrs(song);
      final aa = arr == null ? <String, dynamic>{} : _attrs(arr);
      final ka = key == null ? <String, dynamic>{} : _attrs(key);
      final lyrics = toBracketHeadings('${aa['lyrics'] ?? ''}');
      final chart = toBracketHeadings('${aa['chord_chart'] ?? ''}');
      final s = Song(
        title: '${sa['title'] ?? title}'.trim().isEmpty ? title : '${sa['title'] ?? title}'.trim(),
        author: '${sa['author'] ?? ''}'.trim(),
        copyright: '${sa['copyright'] ?? ''}'.trim(),
        sections: Song.parseLyrics(lyrics),
      ).withMeta({
        'key': '${ka['starting_key'] ?? aa['chord_chart_key'] ?? ''}',
        'bpm': aa['bpm'] == null ? '' : '${(aa['bpm'] as num).round()}',
        'ccli': sa['ccli_number'] == null ? '' : '${sa['ccli_number']}',
        'chords': RegExp(r'\[[A-G][^\]]{0,8}\]').hasMatch(chart) ? Song.parseChords(chart) : const <String, String>{},
      });
      out.add(PcoItem(kind: 'song', title: title.isEmpty ? s.title : title, description: desc, song: s));
    }
    return out;
  }

  static final _heading = RegExp(r'^\s*((?:verse|chorus|refrain|bridge|pre-?chorus|tag|ending|intro|outro|interlude|instrumental)\s*\d*)\s*:?\s*$', caseSensitive: false);

  /// Planning Center writes part names on their own line ("VERSE 1", "Chorus:"): SoleXpro wants [Verse 1].
  static String toBracketHeadings(String text) => [
        for (final line in text.replaceAll('\r\n', '\n').split('\n'))
          () {
            final m = _heading.firstMatch(line);
            if (m == null) return line;
            final name = m.group(1)!.trim().toLowerCase();
            return '[${name[0].toUpperCase()}${name.substring(1)}]';
          }(),
      ].join('\n');
}
