/// How the stage display (confidence monitor) is arranged: which boxes show, how big the words are,
/// and the arrangement. Made in the Stage Display designer, sent to the stage window with every update.
class StageLayout {
  const StageLayout({
    this.arrangement = 'classic',
    this.showNow = true,
    this.showNext = true,
    this.showClock = true,
    this.showTimer = true,
    this.showMessage = true,
    this.showTitle = true,
    this.showScreen = false,
    this.showGroup = true,
    this.nowSize = 1.0,
    this.nextSize = 1.0,
    this.uppercase = false,
    this.clock24 = true,
    this.flashMessage = true,
    this.background = 0xFF000000,
  });

  /// classic | lyrics | pastor | band | minimal (see [arrangements]).
  final String arrangement;
  final bool showNow;
  final bool showNext;
  final bool showClock;
  final bool showTimer;
  final bool showMessage;

  /// The item's title (song / passage).
  final bool showTitle;

  /// A small copy of what the congregation sees.
  final bool showScreen;

  /// "Verse 1", "Chorus" labels.
  final bool showGroup;
  final double nowSize;
  final double nextSize;
  final bool uppercase;
  final bool clock24;

  /// A new message flashes for a few seconds.
  final bool flashMessage;
  final int background;

  static const arrangements = {
    'classic': 'Classic · now, next, clock',
    'lyrics': 'Lyrics · now large',
    'pastor': 'Pastor · timer and message large',
    'band': 'Band · now and next, equal',
    'minimal': 'Minimal · now only',
  };

  /// Ready-made settings for each arrangement.
  static StageLayout preset(String a) => switch (a) {
        'lyrics' => const StageLayout(arrangement: 'lyrics', nowSize: 1.25, nextSize: 0.8),
        'pastor' => const StageLayout(arrangement: 'pastor', showScreen: true, nowSize: 0.8, nextSize: 0.8),
        'band' => const StageLayout(arrangement: 'band', nowSize: 1.0, nextSize: 1.0),
        'minimal' => const StageLayout(arrangement: 'minimal', showNext: false, showClock: false, showTimer: false, showTitle: false, nowSize: 1.4),
        _ => const StageLayout(),
      };

  StageLayout copyWith({
    String? arrangement,
    bool? showNow,
    bool? showNext,
    bool? showClock,
    bool? showTimer,
    bool? showMessage,
    bool? showTitle,
    bool? showScreen,
    bool? showGroup,
    double? nowSize,
    double? nextSize,
    bool? uppercase,
    bool? clock24,
    bool? flashMessage,
    int? background,
  }) =>
      StageLayout(
        arrangement: arrangement ?? this.arrangement,
        showNow: showNow ?? this.showNow,
        showNext: showNext ?? this.showNext,
        showClock: showClock ?? this.showClock,
        showTimer: showTimer ?? this.showTimer,
        showMessage: showMessage ?? this.showMessage,
        showTitle: showTitle ?? this.showTitle,
        showScreen: showScreen ?? this.showScreen,
        showGroup: showGroup ?? this.showGroup,
        nowSize: nowSize ?? this.nowSize,
        nextSize: nextSize ?? this.nextSize,
        uppercase: uppercase ?? this.uppercase,
        clock24: clock24 ?? this.clock24,
        flashMessage: flashMessage ?? this.flashMessage,
        background: background ?? this.background,
      );

  Map<String, dynamic> toJson() => {
        'arrangement': arrangement,
        'showNow': showNow,
        'showNext': showNext,
        'showClock': showClock,
        'showTimer': showTimer,
        'showMessage': showMessage,
        'showTitle': showTitle,
        'showScreen': showScreen,
        'showGroup': showGroup,
        'nowSize': nowSize,
        'nextSize': nextSize,
        'uppercase': uppercase,
        'clock24': clock24,
        'flashMessage': flashMessage,
        'background': background,
      };

  factory StageLayout.fromJson(Map<String, dynamic> j) {
    if (j.isEmpty) return const StageLayout();
    double size(Object? v) => ((v is num ? v.toDouble() : 1.0)).clamp(0.5, 2.0);
    final a = j['arrangement'] as String? ?? 'classic';
    return StageLayout(
      arrangement: arrangements.containsKey(a) ? a : 'classic',
      showNow: j['showNow'] != false,
      showNext: j['showNext'] != false,
      showClock: j['showClock'] != false,
      showTimer: j['showTimer'] != false,
      showMessage: j['showMessage'] != false,
      showTitle: j['showTitle'] != false,
      showScreen: j['showScreen'] == true,
      showGroup: j['showGroup'] != false,
      nowSize: size(j['nowSize']),
      nextSize: size(j['nextSize']),
      uppercase: j['uppercase'] == true,
      clock24: j['clock24'] != false,
      flashMessage: j['flashMessage'] != false,
      background: (j['background'] as num?)?.toInt() ?? 0xFF000000,
    );
  }
}
