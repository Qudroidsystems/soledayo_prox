import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:media_kit/media_kit.dart';

import '../controllers/presenter.dart';
import '../data/models.dart';
import 'crash_log.dart';

/// Walk-in music: a playlist for before and after the service (and the offering), played by this laptop
/// to the sound desk. It fades in when started and fades out when stopped, and can fade out by itself
/// when the service starts: a song or a Bible reading going live, or the countdown reaching zero
/// (pictures, videos and announcement loops going live leave it playing). Cues can start it and fade it ("Play walk-in music", "Fade out music").
class WalkInMusic extends GetxService {
  static WalkInMusic get to => Get.isRegistered<WalkInMusic>() ? Get.find() : Get.put(WalkInMusic(), permanent: true);

  static const _key = 'walk_in_music_v1';
  static final GetStorage _box = GetStorage();
  static const audioTypes = ['mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'opus', 'aiff', 'aif'];

  /// The tracks (full paths on this laptop).
  final RxList<String> tracks = <String>[].obs;

  /// How loud, 0–100 (the level it fades up to).
  final RxDouble volume = 80.0.obs;
  final RxBool shuffle = false.obs;

  /// Fade out by itself when the service starts (a song or reading goes live, or the countdown ends).
  final RxBool fadeOnLive = true.obs;

  /// Seconds for fading in and out.
  final RxDouble fadeSeconds = 4.0.obs;

  final RxBool playing = false.obs;
  final RxBool fading = false.obs;
  final RxInt index = 0.obs;
  final Rx<Duration> position = Duration.zero.obs;
  final Rx<Duration> duration = Duration.zero.obs;

  Player? _player;
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _fade;
  double _level = 0;
  Worker? _live;
  String? _lastLiveId;
  bool _opened = false;
  Timer? _watchCountdown;
  bool _countdownWasRunning = false;

  WalkInMusic watch() {
    try {
      final j = _box.read<Map>(_key);
      if (j != null) {
        tracks.assignAll([for (final t in (j['tracks'] as List? ?? const [])) '$t']);
        volume.value = ((j['volume'] as num?)?.toDouble() ?? 80).clamp(0, 100);
        shuffle.value = j['shuffle'] == true;
        fadeOnLive.value = j['fadeOnLive'] != false;
        fadeSeconds.value = ((j['fade'] as num?)?.toDouble() ?? 4).clamp(0.5, 15);
      }
    } catch (_) {}
    _lastLiveId = Presenter.to.liveItem.value?.id;
    _live = ever(Presenter.to.liveItem, (item) {
      final id = item?.id;
      final changed = id != null && id != _lastLiveId;
      _lastLiveId = id;
      final starts = item?.kind == ScheduleKind.song || item?.kind == ScheduleKind.scripture;
      if (changed && starts && fadeOnLive.value && playing.value && !fading.value) fadeOut(reason: '${item!.title} went live');
    });
    // The countdown reaching zero (checked twice a second while music plays).
    _watchCountdown = Timer.periodic(const Duration(milliseconds: 500), (_) {
      final p = Presenter.to;
      final running = p.countdownSet.value && p.countdownRunning.value && p.countdownEndMs.value > DateTime.now().millisecondsSinceEpoch;
      final ended = _countdownWasRunning && !running && p.countdownSet.value && p.countdownEndMs.value <= DateTime.now().millisecondsSinceEpoch;
      _countdownWasRunning = running;
      if (ended && fadeOnLive.value && playing.value && !fading.value) fadeOut(reason: 'the countdown ended');
    });
    return this;
  }

  void save() => _box.write(_key, {
        'tracks': tracks.toList(),
        'volume': volume.value,
        'shuffle': shuffle.value,
        'fadeOnLive': fadeOnLive.value,
        'fade': fadeSeconds.value,
      });

  static String titleOf(String path) {
    final name = path.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    return (dot > 0 ? name.substring(0, dot) : name).replaceAll('_', ' ');
  }

  String get nowTitle => tracks.isEmpty || index.value >= tracks.length ? '' : titleOf(tracks[index.value]);

  void addTracks(List<String> paths) {
    for (final p in paths) {
      final ext = p.split('.').last.toLowerCase();
      if (audioTypes.contains(ext) && !tracks.contains(p)) tracks.add(p);
    }
    save();
    if (!playing.value) _opened = false; // the next Play opens the new list
  }

  void removeAt(int i) {
    if (i < 0 || i >= tracks.length) return;
    tracks.removeAt(i);
    save();
    if (playing.value) _player?.remove(i);
  }

  void move(int from, int to) {
    if (to > from) to--;
    final t = tracks.removeAt(from);
    tracks.insert(to, t);
    save();
    if (!playing.value) _opened = false;
  }

  Player _make() {
    final p = Player();
    _subs
      ..add(p.stream.playing.listen((v) => playing.value = v))
      ..add(p.stream.position.listen((v) => position.value = v))
      ..add(p.stream.duration.listen((v) => duration.value = v))
      ..add(p.stream.playlist.listen((pl) => index.value = pl.index))
      ..add(p.stream.error.listen((e) => CrashLog.note('Walk-in music: $e')));
    return p;
  }

  /// Plays from track [from] (or carries on), fading up to the volume.
  Future<void> play({int? from}) async {
    final files = tracks.where((t) => File(t).existsSync()).toList();
    if (files.isEmpty) {
      Presenter.to.say(tracks.isEmpty ? 'Add some music first' : 'The music files are not on this laptop');
      return;
    }
    _fade?.cancel();
    fading.value = false;
    final p = _player ??= _make();
    if (from != null || !_opened) {
      _level = 0;
      await p.setVolume(0);
      await p.setPlaylistMode(PlaylistMode.loop);
      await p.open(Playlist([for (final f in files) Media(f)], index: (from ?? 0).clamp(0, files.length - 1)), play: false);
      await p.setShuffle(shuffle.value);
      _opened = true;
    }
    await p.play();
    _rampTo(volume.value);
  }

  Future<void> pause() async => _player?.pause();

  Future<void> togglePlay() async => playing.value ? pause() : play();

  Future<void> next() async => _player?.next();

  Future<void> previous() async => _player?.previous();

  void setVolume(double v) {
    volume.value = v.clamp(0, 100);
    if (!fading.value) {
      _level = volume.value;
      _player?.setVolume(_level);
    }
    save();
  }

  Future<void> setShuffle(bool v) async {
    shuffle.value = v;
    save();
    await _player?.setShuffle(v);
  }

  /// Fades to silence and stops.
  void fadeOut({String reason = ''}) {
    if (_player == null || !playing.value) return;
    if (reason.isNotEmpty) CrashLog.note('Walk-in music fading out ($reason)');
    _rampTo(0, then: () async {
      await _player?.pause();
    });
  }

  /// Straight to silence.
  Future<void> stop() async {
    _fade?.cancel();
    fading.value = false;
    await _player?.stop();
    _opened = false;
    position.value = Duration.zero;
  }

  void _rampTo(double target, {Future<void> Function()? then}) {
    _fade?.cancel();
    final start = _level;
    final steps = (fadeSeconds.value * 20).round().clamp(1, 400);
    var i = 0;
    fading.value = true;
    _fade = Timer.periodic(const Duration(milliseconds: 50), (t) async {
      i++;
      final x = i / steps;
      // Smooth: slow at both ends, so the fade sounds even.
      final eased = x * x * (3 - 2 * x);
      _level = start + (target - start) * eased;
      await _player?.setVolume(_level.clamp(0, 100));
      if (i >= steps) {
        t.cancel();
        fading.value = false;
        _level = target;
        await then?.call();
      }
    });
  }

  @override
  void onClose() {
    _live?.dispose();
    _fade?.cancel();
    _watchCountdown?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.onClose();
  }
}
