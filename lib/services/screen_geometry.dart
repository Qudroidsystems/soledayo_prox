import 'dart:convert';
import 'dart:ui';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';

/// How one output window is fitted to its projector or TV (Tools › Screens & overlays › Projector fit).
///
///  - **Corner pin** (keystone): each corner of the picture moved in or out, for a projector that is not
///    straight in front of the screen. Offsets are fractions of the window's width and height.
///  - **Soft edges** (edge blending): the picture fades to black at an edge, for two or more projectors
///    whose pictures overlap. Width as a fraction of the window; [gamma] matches the projector's curve so
///    the overlap is as bright as the rest.
///  - **Flip** for rear projection or a projector hung upside down.
class ScreenFit {
  const ScreenFit({
    this.tl = Offset.zero,
    this.tr = Offset.zero,
    this.br = Offset.zero,
    this.bl = Offset.zero,
    this.left = 0,
    this.right = 0,
    this.top = 0,
    this.bottom = 0,
    this.gamma = 2.2,
    this.flipH = false,
    this.flipV = false,
  });

  final Offset tl, tr, br, bl;
  final double left, right, top, bottom;
  final double gamma;
  final bool flipH, flipV;

  static const none = ScreenFit();

  bool get pinned => tl != Offset.zero || tr != Offset.zero || br != Offset.zero || bl != Offset.zero;
  bool get blends => left > 0 || right > 0 || top > 0 || bottom > 0;
  bool get isNone => !pinned && !blends && !flipH && !flipV;

  /// The corners as fractions of the window: where (0,0), (1,0), (1,1) and (0,1) of the picture go.
  List<Offset> get quad => [tl, const Offset(1, 0) + tr, const Offset(1, 1) + br, const Offset(0, 1) + bl];

  Offset corner(String c) => switch (c) { 'tl' => tl, 'tr' => tr, 'br' => br, _ => bl };

  ScreenFit copyWith({
    Offset? tl,
    Offset? tr,
    Offset? br,
    Offset? bl,
    double? left,
    double? right,
    double? top,
    double? bottom,
    double? gamma,
    bool? flipH,
    bool? flipV,
  }) =>
      ScreenFit(
        tl: tl ?? this.tl,
        tr: tr ?? this.tr,
        br: br ?? this.br,
        bl: bl ?? this.bl,
        left: left ?? this.left,
        right: right ?? this.right,
        top: top ?? this.top,
        bottom: bottom ?? this.bottom,
        gamma: gamma ?? this.gamma,
        flipH: flipH ?? this.flipH,
        flipV: flipV ?? this.flipV,
      );

  ScreenFit withCorner(String c, Offset o) {
    final v = Offset(o.dx.clamp(-0.45, 0.45), o.dy.clamp(-0.45, 0.45));
    return switch (c) { 'tl' => copyWith(tl: v), 'tr' => copyWith(tr: v), 'br' => copyWith(br: v), _ => copyWith(bl: v) };
  }

  static List<double> _o(Offset o) => [double.parse(o.dx.toStringAsFixed(4)), double.parse(o.dy.toStringAsFixed(4))];
  static Offset _p(Object? v) {
    if (v is List && v.length == 2) return Offset((v[0] as num).toDouble(), (v[1] as num).toDouble());
    return Offset.zero;
  }

  static double _f(Object? v, double max) => ((v as num?)?.toDouble() ?? 0).clamp(0.0, max);

  Map<String, dynamic> toJson() => {
        'tl': _o(tl),
        'tr': _o(tr),
        'br': _o(br),
        'bl': _o(bl),
        'left': left,
        'right': right,
        'top': top,
        'bottom': bottom,
        'gamma': gamma,
        'flipH': flipH,
        'flipV': flipV,
      };

  factory ScreenFit.fromJson(Map<String, dynamic> j) => ScreenFit(
        tl: _p(j['tl']),
        tr: _p(j['tr']),
        br: _p(j['br']),
        bl: _p(j['bl']),
        left: _f(j['left'], 0.5),
        right: _f(j['right'], 0.5),
        top: _f(j['top'], 0.5),
        bottom: _f(j['bottom'], 0.5),
        gamma: ((j['gamma'] as num?)?.toDouble() ?? 2.2).clamp(1.0, 3.0),
        flipH: j['flipH'] == true,
        flipV: j['flipV'] == true,
      );
}

/// The fit of every output window, kept on this laptop and sent to the windows with every update ('geom').
/// Keys: 'main', 'stage', and 'led:<id>' for each LED output window.
class ScreenGeometry extends GetxService {
  static ScreenGeometry get to => Get.isRegistered<ScreenGeometry>() ? Get.find() : Get.put(ScreenGeometry(), permanent: true);

  static const _key = 'screen_fit_v1';
  static final GetStorage _box = GetStorage();

  final RxMap<String, ScreenFit> fits = <String, ScreenFit>{}.obs;

  ScreenGeometry watch() {
    try {
      final raw = _box.read<String>(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        fits.assignAll(j.map((k, v) => MapEntry(k, ScreenFit.fromJson(Map<String, dynamic>.from(v as Map)))));
      }
    } catch (_) {}
    Presenter.snapshotExtras['geom'] = () => {
          for (final e in fits.entries)
            if (!e.value.isNone) e.key: e.value.toJson(),
        };
    return this;
  }

  ScreenFit of(String window) => fits[window] ?? ScreenFit.none;

  /// Changes one window's fit and shows it on that window straight away. [keep] false while dragging.
  void set(String window, ScreenFit f, {bool keep = true}) {
    fits[window] = f;
    if (keep) _save();
    Presenter.to.publish();
  }

  void reset(String window) {
    if (!Presenter.to.may('screens.setup', 'fitting the screens')) return;
    fits.remove(window);
    _save();
    Presenter.to.publish();
  }

  void save() => _save();

  void _save() => _box.write(_key, jsonEncode(fits.map((k, v) => MapEntry(k, v.toJson()))));
}
