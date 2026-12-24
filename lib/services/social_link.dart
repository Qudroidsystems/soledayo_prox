import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'announcements.dart';
import 'hub_server.dart';
import 'live_captions.dart';
import 'recorder.dart';
import 'sermon_archive.dart';

/// SoleXpro ⇄ SoleXpro Social, on the church Wi-Fi (the hub, role "social", with the PIN).
///
/// To Social: what is live (verses, songs) goes by itself in the state; "Send to Social" sends the
/// slide on the screens, or the last thing the preacher said, as a moment to design; the speaker
/// (from the name tag, or the sermon's preacher) and the service title ride along; GET /api/frame
/// gives Social a picture of the main screen.
///
/// From Social: graphics sent to the screens (POST /upload, then "social.sent") are added to the
/// announcements loop by themselves (they show for a week), and the operator is told.
class SocialLink extends GetxService {
  static SocialLink get to => Get.isRegistered<SocialLink>() ? Get.find() : Get.put(SocialLink(), permanent: true);

  static final _box = GetStorage();

  /// Graphics from Social join the announcements loop by themselves.
  final RxBool toLoop = (_box.read<bool>('social_to_loop') ?? true).obs;

  /// The person speaking now, and their title ("Pastor Ade", "Senior Pastor").
  final RxString speaker = ''.obs;
  final RxString speakerTitle = ''.obs;

  /// Social apps connected now.
  final RxInt connected = 0.obs;

  /// The last graphic Social sent (media name).
  final RxString lastGraphic = ''.obs;

  bool _watching = false;

  void setToLoop(bool v) {
    toLoop.value = v;
    _box.write('social_to_loop', v);
  }

  SocialLink watch() {
    if (_watching) return this;
    _watching = true;
    final p = Presenter.to;
    // A name tag shown on the screens says who is speaking.
    ever<String>(p.nameTag, (n) {
      if (n.trim().isEmpty) return;
      speaker.value = n.trim();
      speakerTitle.value = p.nameTitle.value.trim();
    });
    ever<List<HubClient>>(p.clients, (c) => connected.value = c.where((x) => x.role == 'social' && x.canControl).length);
    Presenter.snapshotExtras['social'] = state;
    HubServer.handlers['social.sent'] = (c, msg) => graphicArrived('${msg['file'] ?? ''}', from: c.name);
    HubServer.api.add(_api);
    return this;
  }

  /// Who is speaking: the last name tag, else the preacher of the sermon being kept.
  String get currentSpeaker {
    if (speaker.value.isNotEmpty) return speaker.value;
    if (Get.isRegistered<SermonArchive>()) return SermonArchive.to.lastPreacher.value;
    return '';
  }

  Map<String, dynamic> state() => {
        'speaker': currentSpeaker,
        'speakerTitle': speaker.value.isNotEmpty ? speakerTitle.value : '',
        'service': Presenter.to.liveItem.value?.title ?? '',
      };

  // ---- to Social ----

  /// The moment for the slide on the screens: a verse, a song line, or other words.
  static Map<String, dynamic>? momentFor({required String kind, required String text, required String title, required String group, String speaker = ''}) {
    final t = text.replaceAll(RegExp(r'[\u2060-\u206F\u0000-\u0008]'), '').trim();
    if (t.isEmpty) return null;
    final k = switch (kind) { 'scripture' => 'verse', 'song' => 'song', _ => 'quote' };
    return {
      'kind': k,
      'text': t,
      'title': title,
      'ref': k == 'verse' ? (group.isNotEmpty ? group : title) : group,
      if (k == 'quote' && speaker.isNotEmpty) 'speaker': speaker,
      'by': 'live',
      'at': DateTime.now().millisecondsSinceEpoch,
    };
  }

  /// Sends what is on the screens to Social. Returns what happened, for the operator.
  String sendLive() {
    final p = Presenter.to;
    final s = p.currentSlide;
    final item = p.liveItem.value;
    if (s == null || item == null) return 'Nothing is live to send.';
    final m = momentFor(kind: item.kind.name, text: s.text, title: item.title, group: s.group, speaker: currentSpeaker);
    if (m == null) return 'The live slide has no words to send.';
    return _send(m);
  }

  /// Sends the last thing the preacher said (live transcript) to Social as a quote.
  String sendLastWords() {
    if (!Get.isRegistered<LiveCaptions>() || LiveCaptions.to.lines.isEmpty) return 'No sermon words yet: turn on listening (Live detection).';
    final line = LiveCaptions.to.lines.last.text;
    return _send({'kind': 'quote', 'text': line, 'source': line, 'speaker': currentSpeaker, 'by': 'live', 'at': DateTime.now().millisecondsSinceEpoch});
  }

  String _send(Map<String, dynamic> moment) {
    if (connected.value == 0) return 'No Social app is connected. In SoleXpro Social, connect to this laptop with the PIN.';
    Presenter.to.sendAll({'type': 'social', 'moment': moment}, roles: {'social'});
    return 'Sent to Social';
  }

  // ---- from Social ----

  /// A graphic Social copied into the media library: into the announcements loop, and tell the operator.
  Future<void> graphicArrived(String file, {String from = 'Social'}) async {
    if (file.isEmpty) return;
    lastGraphic.value = file;
    final p = Presenter.to;
    await p.refreshMedia();
    if (!toLoop.value) {
      p.say('$from sent a graphic: it is in Library › Media');
      return;
    }
    final a = Announcements.to.load();
    final until = DateTime.now().add(const Duration(days: 7));
    a.items.add(Announcement(
      id: 'social_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      kicker: 'From Social',
      title: nameOf(file),
      picture: file,
      graphic: true,
      until: '${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}',
    ));
    a.save();
    // Running now: build it again so the new graphic is in it.
    if (a.running.value) await a.start();
    p.say('$from sent a graphic: added to the announcements loop for a week');
  }

  /// "social_birthday_card_1734..." → "Birthday card".
  static String nameOf(String file) {
    var n = file.split('/').last.replaceFirst(RegExp(r'\.\w+$'), '').replaceFirst(RegExp(r'^social_'), '').replaceFirst(RegExp(r'_\d{10,}$'), '');
    n = n.replaceAll('_', ' ').trim();
    if (n.isEmpty) return 'Graphic from Social';
    return n[0].toUpperCase() + n.substring(1);
  }

  // ---- a picture of the main screen for Social ----

  Future<bool> _api(HttpRequest req, bool trusted) async {
    if (req.uri.path != '/api/frame') return false;
    final res = req.response;
    if (!trusted) {
      res.statusCode = HttpStatus.forbidden;
      await res.close();
      return true;
    }
    final jpg = await frame();
    if (jpg == null) {
      res.statusCode = HttpStatus.notFound;
      await res.close();
      return true;
    }
    res.headers.contentType = ContentType('image', 'jpeg');
    res.headers.set('Cache-Control', 'no-store');
    res.add(jpg);
    await res.close();
    return true;
  }

  /// The main output screen as a JPEG (Mac). Only when the main output is on its own screen, so the
  /// operator's own screen is never sent.
  Future<List<int>?> frame() async {
    if (!Platform.isMacOS || !Get.isRegistered<Recorder>()) return null;
    final n = Recorder.to.outputScreenIndex;
    if (n <= 0) return null;
    final f = File('${Directory.systemTemp.path}/solexpro_frame_${DateTime.now().millisecondsSinceEpoch}.jpg');
    try {
      final r = await Process.run('/usr/sbin/screencapture', ['-x', '-t', 'jpg', '-D', '${n + 1}', f.path]).timeout(const Duration(seconds: 6));
      if (r.exitCode != 0 || !await f.exists()) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    } finally {
      if (await f.exists()) await f.delete();
    }
  }
}
