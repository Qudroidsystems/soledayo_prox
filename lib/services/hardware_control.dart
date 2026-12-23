import 'dart:io';

import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

import '../controllers/presenter.dart';
import 'cue_macros.dart';
import 'feature_pages.dart';
import 'follow_along.dart';
import 'hub_server.dart';
import 'live_captions.dart';
import 'output_history.dart';

/// Something a button, key or pad can do.
class ControlAction {
  const ControlAction(this.id, this.label, this.run);

  final String id;
  final String label;
  final void Function() run;
}

/// Hardware control: presentation clickers and keyboard keys (learned in Tools › Controllers),
/// Stream Deck and Bitfocus Companion over HTTP (/api/cmd/next…), and MIDI pads and game controllers
/// through the /controllers page (Chrome or Edge, using the browser's MIDI and gamepad support).
class HardwareControl extends GetxService {
  static HardwareControl get to => Get.isRegistered<HardwareControl>() ? Get.find() : Get.put(HardwareControl(), permanent: true);

  static final _box = GetStorage();

  /// Extra keys: action id → key ids (LogicalKeyboardKey.keyId). The usual keys keep working as well.
  final RxMap<String, List<int>> keys = <String, List<int>>{}.obs;

  /// The last control used ("Stream Deck · next"), for the dialog.
  final RxString last = ''.obs;

  /// Waiting for a key to learn for this action ('' = not learning).
  final RxString learning = ''.obs;

  static List<ControlAction> get actions {
    final p = Presenter.to;
    void cmd(String c, [Map<String, dynamic> extra = const {}]) => p.command({'cmd': c, ...extra}, by: 'Controller');
    return [
      ControlAction('next', 'Next slide', () => cmd('next')),
      ControlAction('prev', 'Previous slide', () => cmd('prev')),
      ControlAction('nextitem', 'Next item in the schedule', () {
        final i = p.liveItemIndex.value + 1;
        if (i < p.schedule.length) cmd('item', {'index': i});
      }),
      ControlAction('previtem', 'Previous item in the schedule', () {
        final i = p.liveItemIndex.value - 1;
        if (i >= 0) cmd('item', {'index': i});
      }),
      ControlAction('black', 'Black screen', () => cmd('black')),
      ControlAction('logo', 'Logo', () => cmd('logo')),
      ControlAction('clear', 'Clear the words', () => cmd('clear')),
      ControlAction('clearbg', 'Clear the background', () => cmd('clearbg')),
      ControlAction('play', 'Play / pause the video', () => cmd('play')),
      ControlAction('restart', 'Restart the video', () => cmd('restart')),
      ControlAction('fade', 'Fade out the video', () => cmd('fade')),
      ControlAction('captions', 'Captions on the screen on / off', () => LiveCaptions.to.setOnMain(!LiveCaptions.to.onMain.value)),
      ControlAction('qr', 'Follow-along QR code on / off', () => FollowAlong.to.setQrOnMain(!FollowAlong.to.qrOnMain.value)),
      ControlAction('undo', 'Undo the last change on the screens', () => OutputHistory.to.undo()),
      ControlAction('redo', 'Redo', () => OutputHistory.to.redo()),
      ControlAction('panic', 'Panic: everything to the logo', () => OutputHistory.to.panic()),
      // Every cue, so a key, a Stream Deck button or a MIDI pad can run it (/api/cmd/cue:<id>).
      if (Get.isRegistered<CueMacros>())
        for (final c in CueMacros.to.cues) ControlAction('cue:${c.id}', 'Cue · ${c.name}', () => CueMacros.to.run(c)),
    ];
  }

  static ControlAction? action(String id) => actions.firstWhereOrNull((a) => a.id == id);

  HardwareControl watch() {
    final saved = _box.read<Map>('hw_keys');
    if (saved != null) {
      keys.assignAll({for (final e in saved.entries) '${e.key}': [for (final x in (e.value as List)) (x as num).toInt()]});
    }
    HubServer.api.add(_api);
    HubServer.pages['/controllers'] = () => controllersPageHtml;
    return this;
  }

  /// Runs [id]; [by] says where it came from.
  bool run(String id, {String by = 'Controller'}) {
    final a = action(id);
    if (a == null) return false;
    a.run();
    last.value = '$by · ${a.label}';
    return true;
  }

  /// A key pressed on the console (not while typing): learns it, or runs the action it is set for.
  bool handleKey(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final id = e.logicalKey.keyId;
    if (learning.value.isNotEmpty) {
      if (e.logicalKey == LogicalKeyboardKey.escape) {
        learning.value = '';
        return true;
      }
      final list = [...?keys[learning.value]];
      if (!list.contains(id)) list.add(id);
      // A key does one thing: take it away from any other action.
      for (final k in keys.keys.toList()) {
        if (k != learning.value) keys[k] = [for (final x in keys[k]!) if (x != id) x];
      }
      keys[learning.value] = list;
      learning.value = '';
      _save();
      return true;
    }
    for (final entry in keys.entries) {
      if (entry.value.contains(id)) return run(entry.key, by: 'Key ${e.logicalKey.keyLabel}');
    }
    return false;
  }

  void learn(String id) => learning.value = learning.value == id ? '' : id;

  void clearKeys(String id) {
    keys.remove(id);
    _save();
  }

  static String keyName(int id) {
    final k = LogicalKeyboardKey.findKeyByKeyId(id);
    if (k == null) return '#$id';
    final l = k.keyLabel.trim();
    return l.isEmpty ? (k.debugName ?? '#$id') : (l == ' ' ? 'Space' : l);
  }

  void _save() => _box.write('hw_keys', {for (final e in keys.entries) e.key: e.value});

  // ---- HTTP: Stream Deck (API Ninja / Web Requests), Bitfocus Companion (Generic HTTP) ----
  //   GET or POST /api/cmd/next?pin=1234          → {"ok":true}
  //   GET /api/state                              → what is live, black / logo / clear, for button feedback
  //   GET /api/actions                            → the actions this laptop knows

  Future<bool> _api(HttpRequest req, bool trusted) async {
    final path = req.uri.path;
    if (path == '/api/actions') {
      await HubServer.json(req, [for (final a in actions) {'id': a.id, 'label': a.label}]);
      return true;
    }
    if (path == '/api/state') {
      final p = Presenter.to;
      await HubServer.json(req, {
        'live': p.liveItem.value?.title ?? '',
        'slide': p.liveSlide.value,
        'slides': p.liveSlides.length,
        'black': p.black.value,
        'logo': p.logo.value,
        'clear': p.clearText.value,
        'captions': LiveCaptions.to.onMain.value,
        'qr': FollowAlong.to.qrOnMain.value,
      });
      return true;
    }
    if (!path.startsWith('/api/cmd/')) return false;
    if (!trusted) {
      await HubServer.json(req, {'ok': false, 'error': 'Add ?pin= with the phone-remote PIN shown on the laptop'}, status: 403);
      return true;
    }
    final id = path.substring('/api/cmd/'.length);
    var ok = false;
    if (id == 'item' || id == 'goto') {
      final i = int.tryParse(req.uri.queryParameters['index'] ?? '');
      if (i != null) {
        Presenter.to.command({'cmd': id, 'index': i - 1}, by: 'Stream Deck');
        last.value = 'Stream Deck · ${id == 'item' ? 'item' : 'slide'} $i';
        ok = true;
      }
    } else if (id == 'message') {
      Presenter.to.command({'cmd': 'message', 'text': req.uri.queryParameters['text'] ?? ''}, by: 'Stream Deck');
      ok = true;
    } else {
      ok = run(id, by: req.headers.value('x-source') ?? 'Stream Deck');
    }
    await HubServer.json(req, {'ok': ok, if (!ok) 'error': 'Unknown action $id'}, status: ok ? 200 : 404);
    return true;
  }
}
