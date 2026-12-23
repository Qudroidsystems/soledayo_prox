/// Times for zones that cycle through items (announcements, scripture, media).
class LedTiming {
  LedTiming._();

  /// Key used in LedWall.zoneStart: 'layoutId/zoneId'.
  static String key(String layoutId, String zoneId) => '$layoutId/$zoneId';

  /// Length of one item's turn, in milliseconds (never less than 1 second).
  static int _stepMs(num seconds) {
    final ms = (seconds * 1000).round();
    return ms < 1000 ? 1000 : ms;
  }

  /// Which item of a cycling zone shows now.
  static int index({
    required int startMs,
    required int nowMs,
    required num seconds,
    required int count,
  }) {
    if (count <= 1) return 0;
    final elapsed = nowMs - startMs;
    if (elapsed < 0) return 0;
    return (elapsed ~/ _stepMs(seconds)) % count;
  }

  /// The start time (ms since epoch) that makes item [i] show right now.
  static int startFor({
    required int i,
    required int nowMs,
    required num seconds,
  }) {
    return nowMs - i * _stepMs(seconds);
  }

  /// Milliseconds until the current item gives way to the next one.
  static int untilNext({
    required int startMs,
    required int nowMs,
    required num seconds,
  }) {
    final step = _stepMs(seconds);
    final elapsed = nowMs - startMs;
    if (elapsed < 0) return -elapsed; // start is in the future: wait for it
    return step - (elapsed % step);
  }
}