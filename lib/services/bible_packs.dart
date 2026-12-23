import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:get/get.dart';

import '../controllers/presenter.dart';
import '../core/config.dart';

/// A Bible translation that can be downloaded once and then used with no internet.
class BiblePack {
  const BiblePack({
    required this.abbr,
    required this.name,
    required this.language,
    required this.region,
    required this.url,
    required this.licence,
    this.testament = 'Whole Bible',
    this.featured = false,
  });

  /// Short name on the chip and slide footer: "YCB", "BIUO".
  final String abbr;
  final String name;
  final String language;

  /// 'Nigeria', 'Africa', 'English', 'World': how the list is grouped.
  final String region;

  /// A .zip of USFX / USFM / OSIS / VPL files (eBible.org, or the SoleXpro website's library).
  final String url;

  /// Copyright and licence line shown on the slide and in the version menu.
  final String licence;
  final String testament;
  final bool featured;

  static String _ebible(String id) => 'https://eBible.org/Scriptures/${id}_usfx.zip';

  /// Translations that are public domain or under an open licence (CC BY-SA) that allows churches
  /// to show and share them. Names keep the publishers' wording except trademarks, as their licences ask.
  static final List<BiblePack> catalogue = [
    BiblePack(
      abbr: 'YCB', name: 'Bíbélì Mímọ́ ní Èdè Yorùbá Òde-Òní (Yoruba Contemporary Bible)', language: 'Yorùbá', region: 'Nigeria',
      url: _ebible('yor'), licence: '© 2009, 2017 Biblica, Inc. · CC BY-SA 4.0 · eBible.org', featured: true,
    ),
    BiblePack(
      abbr: 'BIUO', name: 'Baịbụlụ Nsọ nʼIgbo Ndị Ugbu a (Igbo Contemporary Bible)', language: 'Igbo', region: 'Nigeria',
      url: _ebible('ibo'), licence: '© 2020 Biblica, Inc. · CC BY-SA 4.0 · eBible.org', featured: true,
    ),
    BiblePack(
      abbr: 'BSRK', name: 'Littafi Mai Tsarki, Sabon Rai Don Kowa (Hausa Contemporary Bible)', language: 'Hausa', region: 'Nigeria',
      url: _ebible('hausa'), licence: '© 2009, 2020 Biblica, Inc. · CC BY-SA 4.0 · eBible.org', featured: true,
    ),
    BiblePack(
      abbr: 'HAUULB', name: 'Litafi Mai-tsarki (Hausa New Testament, unlocked)', language: 'Hausa', region: 'Nigeria',
      url: _ebible('hauulb'), licence: '© 2020 Door43 World Missions Community · CC BY-SA 4.0', testament: 'New Testament',
    ),
    BiblePack(
      abbr: 'WEB', name: 'World English Bible', language: 'English', region: 'English',
      url: _ebible('engwebp'), licence: 'Public domain', featured: true,
    ),
    BiblePack(
      abbr: 'BSB', name: 'Berean Standard Bible', language: 'English', region: 'English',
      url: _ebible('engbsb'), licence: 'Public domain (dedicated 2023)',
    ),
    BiblePack(
      abbr: 'LSG', name: 'Louis Segond 1910', language: 'Français', region: 'World',
      url: _ebible('fraLSG'), licence: 'Public domain',
    ),
    BiblePack(
      abbr: 'LUT1912', name: 'Luther Bibel 1912', language: 'Deutsch', region: 'World',
      url: _ebible('deu1912'), licence: 'Public domain',
    ),
  ];
}

/// Downloads Bible packs once and adds them as versions; after that they work with no internet.
class BiblePacks extends GetxService {
  static BiblePacks get to => Get.isRegistered<BiblePacks>() ? Get.find() : Get.put(BiblePacks(), permanent: true);

  /// Packs the SoleXpro website offers in its library (kind = bible), added to the list.
  final RxList<BiblePack> fromWebsite = <BiblePack>[].obs;

  /// abbr → progress 0…1 while downloading, -1 while reading the files.
  final RxMap<String, double> busy = <String, double>{}.obs;
  final RxMap<String, String> errors = <String, String>{}.obs;

  List<BiblePack> get all => [...BiblePack.catalogue, ...fromWebsite.where((w) => !BiblePack.catalogue.any((c) => c.abbr == w.abbr))];

  bool installed(String abbr) => Presenter.to.bibleVersions.any((v) => v.abbr.toUpperCase() == abbr.toUpperCase());

  static final HttpClient _http = HttpClient()..connectionTimeout = const Duration(seconds: 15);

  /// Reads the website's library for Bible packs (skipped when no website is set when building).
  Future<void> loadWebsite() async {
    final site = AppConfig.licenseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (site.isEmpty) return;
    try {
      final req = await _http.getUrl(Uri.parse('$site/api/v1/library?kind=bible')).timeout(const Duration(seconds: 10));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      fromWebsite.assignAll([
        for (final it in (j['items'] as List? ?? const []))
          if ('${it['access']}' == 'free' || it['access'] == null)
            BiblePack(
              abbr: '${it['version'] ?? it['slug']}'.toUpperCase(),
              name: '${it['title']}',
              language: '${it['language'] ?? ''}',
              region: 'From the SoleXpro library',
              url: '${it['download']}',
              licence: '${it['description'] ?? ''}',
            ),
      ]);
    } catch (_) {}
  }

  /// Downloads [p], reads it and adds it as a Bible version. Returns an error message or null.
  Future<String?> install(BiblePack p) async {
    if (busy.containsKey(p.abbr)) return null;
    final presenter = Presenter.to;
    if (!presenter.mayManageBibles()) return 'Your role does not allow adding Bible versions.';
    errors.remove(p.abbr);
    busy[p.abbr] = 0;
    Directory? tmp;
    try {
      tmp = await Directory.systemTemp.createTemp('solexpro_pack_');
      final zip = File('${tmp.path}${Platform.pathSeparator}${p.abbr}.zip');
      await _download(p.url, zip, (f) => busy[p.abbr] = f);
      busy[p.abbr] = -1;
      final data = await presenter.readBibleFiles([zip.path]);
      await presenter.addBibleVersion(data.copyWith(abbr: p.abbr, name: p.name, copyright: p.licence));
      return null;
    } catch (e) {
      final m = e is Exception ? e.toString().replaceFirst('Exception: ', '') : '$e';
      errors[p.abbr] = m;
      return m;
    } finally {
      busy.remove(p.abbr);
      if (tmp != null) {
        try {
          await tmp.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  /// Adds a pack from a .zip already on this computer (for a church with no internet: copy it on a USB stick).
  Future<String?> installFile(String path, {BiblePack? as}) async {
    final presenter = Presenter.to;
    if (!presenter.mayManageBibles()) return 'Your role does not allow adding Bible versions.';
    try {
      var data = await presenter.readBibleFiles([path]);
      if (as != null) data = data.copyWith(abbr: as.abbr, name: as.name, copyright: as.licence);
      await presenter.addBibleVersion(data);
      return null;
    } catch (e) {
      return e.toString().replaceFirst('Exception: ', '');
    }
  }

  static Future<void> _download(String url, File to, void Function(double) progress) async {
    var uri = Uri.parse(url);
    for (var hop = 0; hop < 5; hop++) {
      final req = await _http.getUrl(uri).timeout(const Duration(seconds: 20));
      req.followRedirects = false;
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
        final loc = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (loc == null) break;
        uri = uri.resolve(loc);
        continue;
      }
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw Exception('The download failed (${res.statusCode}). Check the internet connection, or add the .zip from a USB stick.');
      }
      final total = res.contentLength;
      var got = 0;
      final sink = to.openWrite();
      await for (final chunk in res.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) progress(got / total);
      }
      await sink.close();
      return;
    }
    throw Exception('The download kept being redirected.');
  }
}
