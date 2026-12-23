import 'dart:convert';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';

/// Things that sit over the main screen whatever is live (like ProPresenter's props), and screen checks:
///
///  - **Logo in the corner**: the church logo (a picture from the media library) small in a corner.
///  - **Social line**: "@expressionchurch · Facebook · YouTube" in a corner.
///  - **Timer while words show**: in the corner (as before) or out of the way until the words are cleared.
///  - **Test pattern**: a grid, colour bars, white or black on the audience screen, the stage display or both,
///    to line up projectors and TVs before the service. Never kept on after a restart.
/// Sent to the output windows with every update ('props' and 'test').
class ScreenProps extends GetxService {
  static ScreenProps get to => Get.isRegistered<ScreenProps>() ? Get.find() : Get.put(ScreenProps(), permanent: true);

  static const _key = 'screen_props_v1';
  static final GetStorage _box = GetStorage();

  // Logo in the corner.
  final RxBool bugOn = false.obs;
  final RxString bugImage = ''.obs;
  final RxString bugCorner = 'tr'.obs; // tl | tr | bl | br
  final RxDouble bugSize = 0.09.obs; // share of the screen's height
  final RxDouble bugOpacity = 0.85.obs;

  // Social line.
  final RxBool socialOn = false.obs;
  final RxString socialText = ''.obs;
  final RxString socialCorner = 'bl'.obs;
  final RxInt socialStyle = 0.obs; // 0 dark pill · 1 brand colours · 2 words only

  /// While words are showing: 'corner' (the timer stays small in a corner) or 'hide'.
  final RxString timerWithWords = 'corner'.obs;

  /// Test pattern: '' (off) | 'main' | 'stage' | 'both'.
  final RxString testOn = ''.obs;
  final RxString testKind = 'grid'.obs; // grid | bars | white | black

  static const corners = {'tl': 'Top left', 'tr': 'Top right', 'bl': 'Bottom left', 'br': 'Bottom right'};
  static const testKinds = {'grid': 'Grid and edges', 'bars': 'Colour bars', 'white': 'White', 'black': 'Black'};

  ScreenProps watch() {
    _load();
    Presenter.snapshotExtras['props'] = () => {
          'bug': bugOn.value && bugImage.value.isNotEmpty,
          'bugImage': bugImage.value,
          'bugCorner': bugCorner.value,
          'bugSize': bugSize.value,
          'bugOpacity': bugOpacity.value,
          'social': socialOn.value && socialText.value.trim().isNotEmpty,
          'socialText': socialText.value.trim(),
          'socialCorner': socialCorner.value,
          'socialStyle': socialStyle.value,
        };
    Presenter.snapshotExtras['test'] = () => {'on': testOn.value, 'kind': testKind.value};
    return this;
  }

  void _load() {
    try {
      final raw = _box.read<String>(_key);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      bugOn.value = j['bugOn'] == true;
      bugImage.value = '${j['bugImage'] ?? ''}';
      bugCorner.value = '${j['bugCorner'] ?? 'tr'}';
      bugSize.value = ((j['bugSize'] as num?)?.toDouble() ?? 0.09).clamp(0.04, 0.25);
      bugOpacity.value = ((j['bugOpacity'] as num?)?.toDouble() ?? 0.85).clamp(0.1, 1.0);
      socialOn.value = j['socialOn'] == true;
      socialText.value = '${j['socialText'] ?? ''}';
      socialCorner.value = '${j['socialCorner'] ?? 'bl'}';
      socialStyle.value = (j['socialStyle'] as num?)?.toInt() ?? 0;
      timerWithWords.value = '${j['timerWithWords'] ?? 'corner'}';
    } catch (_) {}
  }

  /// Keeps the settings and sends them to the screens.
  void changed() {
    _box.write(
      _key,
      jsonEncode({
        'bugOn': bugOn.value,
        'bugImage': bugImage.value,
        'bugCorner': bugCorner.value,
        'bugSize': bugSize.value,
        'bugOpacity': bugOpacity.value,
        'socialOn': socialOn.value,
        'socialText': socialText.value,
        'socialCorner': socialCorner.value,
        'socialStyle': socialStyle.value,
        'timerWithWords': timerWithWords.value,
      }),
    );
    Presenter.to.publish();
  }

  void setTest(String on, {String? kind}) {
    if (!Presenter.to.may('screens.setup', 'showing test patterns')) return;
    testOn.value = on;
    if (kind != null) testKind.value = kind;
    Presenter.to.publish();
  }

  /// The timer on the main screen gives way to the words now.
  bool get timerHidesForWords {
    if (timerWithWords.value != 'hide') return false;
    final p = Presenter.to;
    if (p.clearText.value || p.logo.value || p.black.value) return false;
    final s = p.currentSlide;
    return s != null && s.text.trim().isNotEmpty;
  }
}
