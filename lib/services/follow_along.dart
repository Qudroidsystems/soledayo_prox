import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'feature_pages.dart';
import 'hub_server.dart';
import 'service_log.dart';

/// Phones following along: members scan a QR code (on the main screen or a printed card) and open
/// http://<laptop>:4646/follow on the church Wi-Fi — the live verse and lyrics, every scripture of the service,
/// the sermon as captions in their language, and notes kept on the phone.
class FollowAlong extends GetxService {
  static FollowAlong get to => Get.isRegistered<FollowAlong>() ? Get.find() : Get.put(FollowAlong(), permanent: true);

  static final _box = GetStorage();

  /// A QR code card in a corner of the main screen ("Scan to follow along").
  final RxBool qrOnMain = false.obs;

  /// Which corner: 'br' (bottom right), 'bl', 'tr', 'tl'.
  final RxString corner = (_box.read<String>('follow_corner') ?? 'br').obs;

  /// The words on the card.
  final RxString caption = (_box.read<String>('follow_caption') ?? 'Scan to follow along').obs;

  /// Phones following now.
  final RxInt phones = 0.obs;

  /// An address members can reach (for example a public link to the laptop); '' = the laptop's own address.
  final RxString customUrl = (_box.read<String>('follow_url') ?? '').obs;

  FollowAlong watch() {
    HubServer.pages['/follow'] = () => followPageHtml;
    HubServer.api.add(_api);
    Presenter.snapshotExtras['follow'] = () => {
          'scriptures': ServiceLog.to.scriptures.length,
          'qr': qrOnMain.value,
          'url': url,
          'corner': corner.value,
          'caption': caption.value,
        };
    ever(Presenter.to.clients, (_) => phones.value = Presenter.to.clients.where((c) => c.name == 'Phone following along').length);
    return this;
  }

  /// The address phones open.
  String get url {
    if (customUrl.value.trim().isNotEmpty) return customUrl.value.trim();
    final p = Presenter.to;
    final host = p.addresses.isEmpty ? 'localhost' : p.addresses.first;
    return 'http://$host:${p.hubPort}/follow';
  }

  void setQrOnMain(bool v) {
    qrOnMain.value = v;
    Presenter.to.resend();
  }

  void setCorner(String v) {
    corner.value = v;
    _box.write('follow_corner', v);
    Presenter.to.resend();
  }

  void setCaption(String v) {
    caption.value = v;
    _box.write('follow_caption', v);
    Presenter.to.resend();
  }

  void setCustomUrl(String v) {
    customUrl.value = v.trim();
    _box.write('follow_url', v.trim());
    Presenter.to.resend();
  }

  Future<bool> _api(HttpRequest req, bool trusted) async {
    if (req.uri.path != '/api/follow') return false;
    final log = ServiceLog.to;
    await HubServer.json(req, {
      'service': Presenter.to.serviceName.value,
      'started': log.started.value.millisecondsSinceEpoch,
      'scriptures': [for (final s in log.scriptures) s.toJson()],
      'songs': log.songs,
    });
    return true;
  }
}
