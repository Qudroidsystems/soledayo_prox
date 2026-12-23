import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';

/// Livestream settings: what goes on the lower third sent to OBS, vMix and Qudroid (the /lower page and
/// the NDI "SoleXpro Lower Third" source), and how it looks.
class LiveStream extends GetxService {
  static LiveStream get to => Get.isRegistered<LiveStream>() ? Get.find() : Get.put(LiveStream(), permanent: true);

  static final _box = GetStorage();

  /// 'gold' (dark band, gold tag), 'brand' (indigo with orange), 'light', 'sunset'.
  final RxString look = (_box.read<String>('ls_look') ?? 'brand').obs;

  /// 'left' or 'center'.
  final RxString align = (_box.read<String>('ls_align') ?? 'left').obs;
  final RxDouble size = ((_box.read<num>('ls_size') ?? 1).toDouble()).obs;

  /// Song lyrics on the stream (some churches have no streaming licence for songs).
  final RxBool songs = (_box.read<bool>('ls_songs') ?? true).obs;
  final RxBool scripture = (_box.read<bool>('ls_scripture') ?? true).obs;

  /// The sermon's captions in the band while no words are live.
  final RxBool captions = (_box.read<bool>('ls_captions') ?? false).obs;

  LiveStream watch() {
    Presenter.snapshotExtras['stream'] = state;
    return this;
  }

  Map<String, dynamic> state() => {
        'look': look.value,
        'align': align.value,
        'size': size.value,
        'songs': songs.value,
        'scripture': scripture.value,
        'captions': captions.value,
      };

  void set(String key, Object value) {
    switch (key) {
      case 'look':
        look.value = value as String;
      case 'align':
        align.value = value as String;
      case 'size':
        size.value = (value as num).toDouble();
      case 'songs':
        songs.value = value as bool;
      case 'scripture':
        scripture.value = value as bool;
      case 'captions':
        captions.value = value as bool;
    }
    _box.write('ls_$key', value);
    Presenter.to.resend();
  }
}
