import 'dart:convert';

/// One part of a song: "Verse 1", "Chorus", "Bridge"…
class SongSection {
  const SongSection({required this.label, required this.text, this.translation = ''});

  final String label;
  final String text;

  /// The same section in a second language, line for line (shown instead of or under [text]).
  final String translation;

  List<String> get translationLines => translation.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

  List<String> get lines => text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

  /// Short code used in arrangements and on the phone: V1, C, B, P…
  String get code => SongSection.codeFor(label);

  static String codeFor(String label) {
    final l = label.trim().toLowerCase();
    final digits = RegExp(r'\d+').firstMatch(l)?.group(0) ?? '';
    if (l.startsWith('pre')) return 'P$digits';
    if (l.startsWith('verse')) return 'V$digits';
    if (l.startsWith('chorus') || l.startsWith('refrain')) return 'C$digits';
    if (l.startsWith('bridge')) return 'B$digits';
    if (l.startsWith('tag') || l.startsWith('ending') || l.startsWith('outro')) return 'E$digits';
    return l.isEmpty ? '?' : l[0].toUpperCase() + digits;
  }

  Map<String, dynamic> toJson() => {'label': label, 'text': text, if (translation.trim().isNotEmpty) 't': translation};
  factory SongSection.fromJson(Map<String, dynamic> j) =>
      SongSection(label: j['label'] as String? ?? '', text: j['text'] as String? ?? '', translation: j['t'] as String? ?? '');
}

/// A song in the library.
class Song {
  const Song({
    this.id,
    required this.title,
    this.author = '',
    this.year = '',
    this.copyright = '',
    this.sections = const [],
    this.arrangement = const [],
    this.meta = const {},
  });

  final int? id;
  final String title;
  final String author;
  final String year;
  final String copyright;
  final List<SongSection> sections;

  /// Section labels in the order they are sung. Empty = the default order (chorus after each verse).
  final List<String> arrangement;

  /// For the band and song reports: 'key' ("G"), 'bpm', 'ccli' (the CCLI song number), 'chords'
  /// (section label → the section's lines with chords in [brackets], ChordPro style).
  final Map<String, dynamic> meta;

  String get key => '${meta['key'] ?? ''}';
  String get bpm => '${meta['bpm'] ?? ''}';
  /// The CCLI song number: set on the song, or read from its copyright line ("CCLI Song #1234567").
  String get ccli {
    final m = '${meta['ccli'] ?? ''}'.trim();
    if (m.isNotEmpty) return m;
    return RegExp(r'CCLI\s*(?:Song)?\s*#?\s*(\d{3,})', caseSensitive: false).firstMatch(copyright)?.group(1) ?? '';
  }

  /// Chord charts by section label.
  Map<String, String> get chords => {for (final e in ((meta['chords'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'};

  /// Chord charts as typed in the editor: [Verse 1] headings, then lines with chords in brackets.
  String get chordsText => chords.entries.map((e) => '[${e.key}]\n${e.value.trim()}').join('\n\n');

  static final _chordHeading =
      RegExp(r'^\s*\[\s*((?:verse|chorus|refrain|bridge|pre-?chorus|tag|ending|intro|outro|interlude|instrumental)[^\]]*)\]\s*$', caseSensitive: false);

  /// Reads chord charts typed in the editor. Only part names count as headings, so "[G]" stays a chord.
  static Map<String, String> parseChords(String raw) {
    final out = <String, String>{};
    String? label;
    final buf = <String>[];
    void flush() {
      final t = buf.join('\n').trim();
      if (label != null && t.isNotEmpty) out[label!] = t;
      buf.clear();
    }

    for (final line in raw.replaceAll('\r\n', '\n').split('\n')) {
      final m = _chordHeading.firstMatch(line);
      if (m != null) {
        flush();
        label = m.group(1)!.trim();
        continue;
      }
      buf.add(line.trimRight());
    }
    flush();
    return out;
  }

  /// The chord chart of [label] (lines with [C] chords), or '' when none.
  String chordsFor(String label) => chords[label] ?? '';

  Song withMeta(Map<String, dynamic> changes) {
    final m = Map<String, dynamic>.of(meta);
    changes.forEach((k, v) {
      if (v == null || (v is String && v.trim().isEmpty) || (v is Map && v.isEmpty)) {
        m.remove(k);
      } else {
        m[k] = v is String ? v.trim() : v;
      }
    });
    return copyWith(meta: m);
  }

  Song copyWith({int? id, String? title, String? author, String? year, String? copyright, List<SongSection>? sections, List<String>? arrangement, Map<String, dynamic>? meta}) => Song(
        id: id ?? this.id,
        title: title ?? this.title,
        author: author ?? this.author,
        year: year ?? this.year,
        copyright: copyright ?? this.copyright,
        sections: sections ?? this.sections,
        arrangement: arrangement ?? this.arrangement,
        meta: meta ?? this.meta,
      );

  /// "John Newton · 1779"
  String get credit => [author, year].where((s) => s.trim().isNotEmpty).join(' · ');

  /// Lyrics as typed in the editor:
  ///   [Verse 1]
  ///   Amazing grace! How sweet the sound
  ///   …
  String get lyricsText => sections.map((s) => '[${s.label}]\n${s.text.trim()}').join('\n\n');

  /// Turns editor text into sections. Lines in [brackets] start a new section; text before the
  /// first bracket (or a song with no brackets) becomes "Verse 1", "Verse 2"… split on blank lines.
  static List<SongSection> parseLyrics(String raw) {
    final out = <SongSection>[];
    final header = RegExp(r'^\s*\[(.+?)\]\s*$');
    String? label;
    final buf = <String>[];
    var autoVerse = 0;

    void flush() {
      final text = buf.join('\n').trim();
      buf.clear();
      if (text.isEmpty) return;
      final current = label; // a local copy, so Dart knows it is not null below
      if (current == null) {
        // No header: split on blank lines into verses.
        for (final block in text.split(RegExp(r'\n\s*\n'))) {
          if (block.trim().isEmpty) continue;
          autoVerse++;
          out.add(SongSection(label: 'Verse $autoVerse', text: block.trim()));
        }
      } else {
        out.add(SongSection(label: current, text: text));
      }
    }

    for (final line in raw.replaceAll('\r\n', '\n').split('\n')) {
      final m = header.firstMatch(line);
      if (m != null) {
        flush();
        label = m.group(1)!.trim();
      } else {
        buf.add(line);
      }
    }
    flush();
    return out;
  }

  /// The order sections are shown in.
  List<SongSection> get ordered {
    if (arrangement.isNotEmpty) {
      final list = <SongSection>[];
      for (final a in arrangement) {
        final s = _find(a);
        if (s != null) list.add(s);
      }
      if (list.isNotEmpty) return list;
    }
    final chorus = sections.where((s) => s.code.startsWith('C')).toList();
    final hasVerses = sections.any((s) => s.code.startsWith('V'));
    if (chorus.length != 1 || !hasVerses) return sections;
    // Classic hymn: the chorus after every verse.
    final list = <SongSection>[];
    for (final s in sections) {
      if (s == chorus.first) continue;
      list.add(s);
      if (s.code.startsWith('V')) list.add(chorus.first);
    }
    return list;
  }

  SongSection? _find(String labelOrCode) {
    final t = labelOrCode.trim().toLowerCase();
    for (final s in sections) {
      if (s.label.toLowerCase() == t || s.code.toLowerCase() == t) return s;
    }
    return null;
  }

  /// Arrangement as codes, for the editor: "V1 C V2 C".
  String get arrangementCodes => arrangement.map(SongSection.codeFor).join(' ');

  /// Reads "V1 C V2 C" back into section labels (unknown codes are dropped).
  List<String> parseArrangement(String codes) {
    final list = <String>[];
    for (final t in codes.split(RegExp(r'[\s,]+'))) {
      if (t.isEmpty) continue;
      final s = _find(t);
      if (s != null) list.add(s.label);
    }
    return list;
  }

  /// The slides for this song. A section longer than [maxLines] is split into even slides.
  /// [language]: 'primary', 'translation' (the second language where a section has one) or
  /// 'both' (the translation under each line block).
  List<SlideData> slides({int maxLines = 4, String language = 'primary'}) {
    final list = <SlideData>[];
    final footer = [title, author, copyright].where((s) => s.trim().isNotEmpty).join(' · ');
    maxLines = maxLines.clamp(1, 40);
    for (final s in ordered) {
      final tr = s.translationLines;
      final useTr = language == 'translation' && tr.isNotEmpty;
      final lines = useTr ? tr : s.lines;
      if (lines.isEmpty) continue;
      final parts = (lines.length / maxLines).ceil();
      final per = (lines.length / parts).ceil();
      for (var i = 0; i < lines.length; i += per) {
        final end = (i + per).clamp(0, lines.length);
        var text = lines.sublist(i, end).join('\n');
        if (language == 'both' && tr.isNotEmpty && i < tr.length) {
          text = '$text\n${tr.sublist(i, end.clamp(0, tr.length)).join('\n')}';
        }
        list.add(SlideData(group: s.label, text: text, footer: footer));
      }
    }
    return list;
  }

  /// "Verse 1 (2/3)" when a section runs over several slides, else "Verse 1".
  static String partLabel(List<SlideData> slides, int i) {
    if (i < 0 || i >= slides.length) return '';
    final g = slides[i].group;
    var start = i, end = i;
    while (start > 0 && slides[start - 1].group == g) {
      start--;
    }
    while (end < slides.length - 1 && slides[end + 1].group == g) {
      end++;
    }
    final n = end - start + 1;
    return n <= 1 ? g : '$g (${i - start + 1}/$n)';
  }

  Map<String, Object?> toRow() => {
        'title': title,
        'author': author,
        'year': year,
        'copyright': copyright,
        'lyrics': jsonEncode(sections.map((s) => s.toJson()).toList()),
        'arrangement': jsonEncode(arrangement),
        'meta': jsonEncode(meta),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      };

  factory Song.fromRow(Map<String, Object?> r) {
    List<dynamic> list(Object? v) {
      try {
        return (jsonDecode(v as String? ?? '[]') as List?) ?? const [];
      } catch (_) {
        return const [];
      }
    }

    return Song(
      id: r['id'] as int?,
      title: r['title'] as String? ?? '',
      author: r['author'] as String? ?? '',
      year: r['year'] as String? ?? '',
      copyright: r['copyright'] as String? ?? '',
      sections: list(r['lyrics']).map((e) => SongSection.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      arrangement: list(r['arrangement']).map((e) => e.toString()).toList(),
      meta: () {
        try {
          return Map<String, dynamic>.from((jsonDecode(r['meta'] as String? ?? '{}') as Map?) ?? const {});
        } catch (_) {
          return <String, dynamic>{};
        }
      }(),
    );
  }
}

/// Several Bible versions on one slide. Their texts are joined with [separator] (a long dash line, so screens
/// that don't know about it still show the versions one under another); a leading [columnsMark]
/// (an invisible character) asks for them side by side.
class ParallelText {
  ParallelText._();

  static const separator = '\n⸻\n';
  static const columnsMark = '\u2060';

  static String join(List<String> parts, {required bool columns}) => (columns ? columnsMark : '') + parts.join(separator);

  static bool isParallel(String text) => text.contains(separator);

  static bool isColumns(String text) => text.startsWith(columnsMark);

  static List<String> parts(String text) => (isColumns(text) ? text.substring(columnsMark.length) : text).split(separator);
}

/// One slide: what goes on the screen.
class SlideData {
  const SlideData({required this.group, required this.text, this.footer = '', this.media = '', this.mediaType = ''});

  /// "Verse 1", "Chorus", "John 3:16", "Slide 3", "Welcome video"…
  final String group;
  final String text;

  /// Small credit line at the bottom: song title · author, or the Bible reference.
  final String footer;

  /// A picture or video filling the screen (file name in the media folder, or "pres_…/page-001.png").
  final String media;

  /// 'image' | 'video' | 'web' (a web page; media is its address) | 'mtpl' (a motion template) | '' (words only).
  final String mediaType;

  bool get isVideo => mediaType == 'video';
  bool get hasMedia => media.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'group': group,
        'text': text,
        'footer': footer,
        if (media.isNotEmpty) 'media': media,
        if (mediaType.isNotEmpty) 'mediaType': mediaType,
      };

  factory SlideData.fromJson(Map<String, dynamic> j) => SlideData(
        group: j['group'] as String? ?? '',
        text: j['text'] as String? ?? '',
        footer: j['footer'] as String? ?? '',
        media: j['media'] as String? ?? '',
        mediaType: j['mediaType'] as String? ?? '',
      );
}

enum ScheduleKind {
  song('SONG'),
  scripture('BIBLE'),
  media('MEDIA'),
  presentation('SLIDES');

  const ScheduleKind(this.tag);
  final String tag;
}

/// An item in the service schedule.
class ScheduleItem {
  ScheduleItem({required this.id, required this.kind, required this.title, this.subtitle = '', this.songId, this.slides = const [], this.themeId});

  final String id;
  final ScheduleKind kind;
  final String title;
  final String subtitle;

  /// For songs: the library song (its slides come from the library, so edits show at once).
  final int? songId;

  /// For scriptures, media and presentations: the slides themselves.
  final List<SlideData> slides;

  /// A theme chosen for this item only (null = the default theme for its kind).
  final int? themeId;

  static int _n = 0;
  static String newId() => '${DateTime.now().microsecondsSinceEpoch}-${_n++}';

  ScheduleItem copyWith({String? id, String? title, String? subtitle, int? songId, List<SlideData>? slides, int? themeId, bool clearTheme = false}) =>
      ScheduleItem(
        id: id ?? this.id,
        kind: kind,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        songId: songId ?? this.songId,
        slides: slides ?? this.slides,
        themeId: clearTheme ? null : (themeId ?? this.themeId),
      );

  factory ScheduleItem.scripture(String reference, List<SlideData> slides, {String version = 'KJV'}) =>
      ScheduleItem(id: newId(), kind: ScheduleKind.scripture, title: reference, subtitle: '$version · ${slides.length} slide${slides.length == 1 ? '' : 's'}', slides: slides);

  factory ScheduleItem.song(Song s) =>
      ScheduleItem(id: newId(), kind: ScheduleKind.song, title: s.title, subtitle: s.credit, songId: s.id);

  /// One picture or video.
  factory ScheduleItem.media({required String name, required String file, required String type}) => ScheduleItem(
        id: newId(),
        kind: ScheduleKind.media,
        title: name,
        subtitle: type == 'video' ? 'Video' : 'Picture',
        slides: [SlideData(group: name, text: '', media: file, mediaType: type)],
      );

  /// A web page shown live (a giving page, a website): [url] may end in "#xpro-zoom=125".
  factory ScheduleItem.web({required String name, required String url}) => ScheduleItem(
        id: newId(),
        kind: ScheduleKind.media,
        title: name,
        subtitle: 'Web page',
        slides: [SlideData(group: name, text: '', media: url, mediaType: 'web')],
      );

  /// An animated screen ("Welcome to church", "Offering time"): [media] is a MotionSpec's "mtpl:…".
  factory ScheduleItem.motion({required String name, required String media}) => ScheduleItem(
        id: newId(),
        kind: ScheduleKind.media,
        title: name,
        subtitle: 'Motion template',
        slides: [SlideData(group: name, text: '', media: media, mediaType: 'mtpl')],
      );

  /// An imported PowerPoint / PDF: one picture per page.
  factory ScheduleItem.presentation({required String name, required List<String> pages}) => ScheduleItem(
        id: newId(),
        kind: ScheduleKind.presentation,
        title: name,
        subtitle: '${pages.length} slide${pages.length == 1 ? '' : 's'}',
        slides: [for (var i = 0; i < pages.length; i++) SlideData(group: 'Slide ${i + 1}', text: '', media: pages[i], mediaType: 'image')],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'subtitle': subtitle,
        'songId': songId,
        'slides': slides.map((s) => s.toJson()).toList(),
        'themeId': themeId,
      };

  factory ScheduleItem.fromJson(Map<String, dynamic> j) => ScheduleItem(
        id: j['id'] as String? ?? newId(),
        kind: ScheduleKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => ScheduleKind.song),
        title: j['title'] as String? ?? '',
        subtitle: j['subtitle'] as String? ?? '',
        songId: (j['songId'] as num?)?.toInt(),
        slides: ((j['slides'] as List?) ?? const []).map((e) => SlideData.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
        themeId: (j['themeId'] as num?)?.toInt(),
      );
}

/// Everything an output screen needs to draw. Sent from the operator to every output window.
class LiveState {
  const LiveState({
    this.text = '',
    this.footer = '',
    this.group = '',
    this.clearText = false,
    this.clearBackground = false,
    this.logo = false,
    this.black = false,
    this.theme = const {},
    this.kind = 'song',
    this.media = '',
    this.mediaType = '',
    this.bgMedia = '',
    this.bgMediaType = '',
    this.videoPlaying = false,
    this.videoAnchorMs = 0,
    this.videoPosMs = 0,
    this.videoLoop = false,
    this.videoVolume = 100,
    this.videoStartMs = 0,
    this.videoEndMs = 0,
    this.videoLengthMs = 0,
    this.timerSource = '',
    this.timerLabel = '',
    this.timerNext = '',
    this.timerRunning = false,
    this.timerEndMs = 0,
    this.timerRemainingMs = 0,
    this.timerWarnMs = 120000,
    this.timerDangerMs = 30000,
    this.timerOnMain = false,
    this.transition = 'fade',
    this.transitionMs = 300,
    this.itemTitle = '',
    this.nextText = '',
    this.nextGroup = '',
    this.stageMessage = '',
    this.nameTag = '',
    this.nameTitle = '',
    this.nameStyle = 'gold',
    this.stageLayout = const {},
    this.screenMessage = '',
    this.messageStyle = 'ticker',
    this.messageColor = 'gold',
    this.messageLabel = '',
    this.messageSpeed = 2,
    this.messageId = 0,
    this.watermark = '',
    this.readTo = -1,
    this.readColor = 0,
    this.marks = const [],
  });

  final String text;
  final String footer;
  final String group;
  final bool clearText;
  final bool clearBackground;
  final bool logo;
  final bool black;

  /// The slide theme (SlideTheme.toJson()).
  final Map<String, dynamic> theme;

  /// 'song' | 'scripture' | 'media' | 'presentation'.
  final String kind;

  /// Picture / video filling the screen (in front of the background).
  final String media;
  final String mediaType;

  /// Background layer chosen by the operator (overrides the theme's background).
  final String bgMedia;
  final String bgMediaType;

  /// Video on the slide: playing since [videoAnchorMs] (wall clock of position 0), or paused at [videoPosMs].
  final bool videoPlaying;
  final int videoAnchorMs;
  final int videoPosMs;

  /// Start the video again when it ends.
  final bool videoLoop;

  /// 0–100 on the main output.
  final int videoVolume;

  /// The part of the file that plays (trimmed start / end; end 0 = to the end), and how long that is.
  final int videoStartMs;
  final int videoEndMs;
  final int videoLengthMs;

  /// Where the video is now, within its trimmed part.
  int videoElapsedMs([int? nowMs]) {
    var e = videoPlaying ? (nowMs ?? DateTime.now().millisecondsSinceEpoch) - videoAnchorMs : videoPosMs;
    if (videoLoop && videoLengthMs > 0) e %= videoLengthMs;
    if (videoLengthMs > 0 && e > videoLengthMs) e = videoLengthMs;
    return e < 0 ? 0 : e;
  }

  /// Countdown for the stage display (and, if [timerOnMain], the main screen):
  /// '' = none, 'x' = followed from SOLEDAYO X, 'prox' = SoleXpro's own countdown.
  final String timerSource;
  final String timerLabel; // "Sermon", "Service starts in"
  final String timerNext; // next segment in SOLEDAYO X
  final bool timerRunning;

  /// When running: the wall-clock moment it reaches 0:00. When paused: [timerRemainingMs].
  final int timerEndMs;
  final int timerRemainingMs;
  final int timerWarnMs;
  final int timerDangerMs;
  final bool timerOnMain;

  bool get hasTimer => timerSource.isNotEmpty;

  /// How one slide gives way to the next: cut | fade | slide | zoom, and how long it takes.
  final String transition;
  final int transitionMs;

  /// Milliseconds left now (negative = over time).
  int timerLeftMs([int? nowMs]) => timerRunning ? timerEndMs - (nowMs ?? DateTime.now().millisecondsSinceEpoch) : timerRemainingMs;

  /// For the stage display: the schedule item, the slide after this one, and the operator's message.
  final String itemTitle;
  final String nextText;
  final String nextGroup;
  final String stageMessage;

  /// A name tag over everything (a speaker's name and title), and its colour style.
  final String nameTag;
  final String nameTitle;
  final String nameStyle;

  /// A message on the main screen for the congregation (see ScreenMessageLayer): its look
  /// ('ticker' scrolls along the bottom, 'banner' slides in, 'alert' pops up in the middle),
  /// colour, label ("ANNOUNCEMENT"), scrolling speed (1 slow … 3 fast) and a number that changes
  /// with every new message, so the same words sent twice still play their entrance again.
  final String screenMessage;
  final String messageStyle;
  final String messageColor;
  final String messageLabel;
  final int messageSpeed;
  final int messageId;

  /// The licence mark on the screens: '' none, 'trial' small in a corner, 'expired' large.
  final String watermark;

  /// Words of [text] already read aloud (highlighted on the screens); -1 = not following.
  final int readTo;

  /// Colour of the words already read (ARGB); 0 = the theme's accent.
  final int readColor;

  /// Words made bold or underlined: 'b|words', 'u|words' or 'bu|words' (see Emphasis).
  final List<String> marks;

  /// How the stage display is arranged (StageLayout.toJson()).
  final Map<String, dynamic> stageLayout;

  bool get showsText => !black && !logo && !clearText && text.trim().isNotEmpty;

  bool get hasMedia => media.isNotEmpty;
  bool get isVideo => mediaType == 'video';

  LiveState copyWith({
    String? text,
    String? footer,
    String? group,
    bool? clearText,
    bool? clearBackground,
    bool? logo,
    bool? black,
    Map<String, dynamic>? theme,
    String? kind,
    String? media,
    String? mediaType,
    String? bgMedia,
    String? bgMediaType,
    bool? videoPlaying,
    int? videoAnchorMs,
    int? videoPosMs,
    bool? videoLoop,
    int? videoVolume,
    int? videoStartMs,
    int? videoEndMs,
    int? videoLengthMs,
    String? timerSource,
    String? timerLabel,
    String? timerNext,
    bool? timerRunning,
    int? timerEndMs,
    int? timerRemainingMs,
    int? timerWarnMs,
    int? timerDangerMs,
    bool? timerOnMain,
    String? transition,
    int? transitionMs,
    String? itemTitle,
    String? nextText,
    String? nextGroup,
    String? stageMessage,
    String? nameTag,
    String? nameTitle,
    String? nameStyle,
    Map<String, dynamic>? stageLayout,
    String? screenMessage,
    String? messageStyle,
    String? messageColor,
    String? messageLabel,
    int? messageSpeed,
    int? messageId,
    String? watermark,
    int? readTo,
    int? readColor,
    List<String>? marks,
  }) =>
      LiveState(
        text: text ?? this.text,
        footer: footer ?? this.footer,
        group: group ?? this.group,
        clearText: clearText ?? this.clearText,
        clearBackground: clearBackground ?? this.clearBackground,
        logo: logo ?? this.logo,
        black: black ?? this.black,
        theme: theme ?? this.theme,
        kind: kind ?? this.kind,
        media: media ?? this.media,
        mediaType: mediaType ?? this.mediaType,
        bgMedia: bgMedia ?? this.bgMedia,
        bgMediaType: bgMediaType ?? this.bgMediaType,
        videoPlaying: videoPlaying ?? this.videoPlaying,
        videoAnchorMs: videoAnchorMs ?? this.videoAnchorMs,
        videoPosMs: videoPosMs ?? this.videoPosMs,
        videoLoop: videoLoop ?? this.videoLoop,
        videoVolume: videoVolume ?? this.videoVolume,
        videoStartMs: videoStartMs ?? this.videoStartMs,
        videoEndMs: videoEndMs ?? this.videoEndMs,
        videoLengthMs: videoLengthMs ?? this.videoLengthMs,
        timerSource: timerSource ?? this.timerSource,
        timerLabel: timerLabel ?? this.timerLabel,
        timerNext: timerNext ?? this.timerNext,
        timerRunning: timerRunning ?? this.timerRunning,
        timerEndMs: timerEndMs ?? this.timerEndMs,
        timerRemainingMs: timerRemainingMs ?? this.timerRemainingMs,
        timerWarnMs: timerWarnMs ?? this.timerWarnMs,
        timerDangerMs: timerDangerMs ?? this.timerDangerMs,
        timerOnMain: timerOnMain ?? this.timerOnMain,
        transition: transition ?? this.transition,
        transitionMs: transitionMs ?? this.transitionMs,
        itemTitle: itemTitle ?? this.itemTitle,
        nextText: nextText ?? this.nextText,
        nextGroup: nextGroup ?? this.nextGroup,
        stageMessage: stageMessage ?? this.stageMessage,
        nameTag: nameTag ?? this.nameTag,
        nameTitle: nameTitle ?? this.nameTitle,
        nameStyle: nameStyle ?? this.nameStyle,
        stageLayout: stageLayout ?? this.stageLayout,
        screenMessage: screenMessage ?? this.screenMessage,
        messageStyle: messageStyle ?? this.messageStyle,
        messageColor: messageColor ?? this.messageColor,
        messageLabel: messageLabel ?? this.messageLabel,
        messageSpeed: messageSpeed ?? this.messageSpeed,
        messageId: messageId ?? this.messageId,
        watermark: watermark ?? this.watermark,
        readTo: readTo ?? this.readTo,
        readColor: readColor ?? this.readColor,
        marks: marks ?? this.marks,
      );

  Map<String, dynamic> toJson() => {
        'text': text,
        'footer': footer,
        'group': group,
        'clearText': clearText,
        'clearBackground': clearBackground,
        'logo': logo,
        'black': black,
        'theme': theme,
        'kind': kind,
        'media': media,
        'mediaType': mediaType,
        'bgMedia': bgMedia,
        'bgMediaType': bgMediaType,
        'videoPlaying': videoPlaying,
        'videoAnchorMs': videoAnchorMs,
        'videoPosMs': videoPosMs,
        'videoLoop': videoLoop,
        'videoVolume': videoVolume,
        'videoStartMs': videoStartMs,
        'videoEndMs': videoEndMs,
        'videoLengthMs': videoLengthMs,
        'timerSource': timerSource,
        'timerLabel': timerLabel,
        'timerNext': timerNext,
        'timerRunning': timerRunning,
        'timerEndMs': timerEndMs,
        'timerRemainingMs': timerRemainingMs,
        'timerWarnMs': timerWarnMs,
        'timerDangerMs': timerDangerMs,
        'timerOnMain': timerOnMain,
        'transition': transition,
        'transitionMs': transitionMs,
        'itemTitle': itemTitle,
        'nextText': nextText,
        'nextGroup': nextGroup,
        'stageMessage': stageMessage,
        'nameTag': nameTag,
        'nameTitle': nameTitle,
        'nameStyle': nameStyle,
        'stageLayout': stageLayout,
        'screenMessage': screenMessage,
        'messageStyle': messageStyle,
        'messageColor': messageColor,
        'messageLabel': messageLabel,
        'messageSpeed': messageSpeed,
        'messageId': messageId,
        'watermark': watermark,
        'readTo': readTo,
        'readColor': readColor,
        'marks': marks,
      };

  factory LiveState.fromJson(Map<String, dynamic> j) => LiveState(
        text: j['text'] as String? ?? '',
        footer: j['footer'] as String? ?? '',
        group: j['group'] as String? ?? '',
        clearText: j['clearText'] == true,
        clearBackground: j['clearBackground'] == true,
        logo: j['logo'] == true,
        black: j['black'] == true,
        theme: j['theme'] is Map ? Map<String, dynamic>.from(j['theme'] as Map) : const {},
        kind: j['kind'] as String? ?? 'song',
        media: j['media'] as String? ?? '',
        mediaType: j['mediaType'] as String? ?? '',
        bgMedia: j['bgMedia'] as String? ?? '',
        bgMediaType: j['bgMediaType'] as String? ?? '',
        videoPlaying: j['videoPlaying'] == true,
        videoAnchorMs: (j['videoAnchorMs'] as num?)?.toInt() ?? 0,
        videoPosMs: (j['videoPosMs'] as num?)?.toInt() ?? 0,
        videoLoop: j['videoLoop'] == true,
        videoVolume: (j['videoVolume'] as num?)?.toInt() ?? 100,
        videoStartMs: (j['videoStartMs'] as num?)?.toInt() ?? 0,
        videoEndMs: (j['videoEndMs'] as num?)?.toInt() ?? 0,
        videoLengthMs: (j['videoLengthMs'] as num?)?.toInt() ?? 0,
        timerSource: j['timerSource'] as String? ?? '',
        timerLabel: j['timerLabel'] as String? ?? '',
        timerNext: j['timerNext'] as String? ?? '',
        timerRunning: j['timerRunning'] == true,
        timerEndMs: (j['timerEndMs'] as num?)?.toInt() ?? 0,
        timerRemainingMs: (j['timerRemainingMs'] as num?)?.toInt() ?? 0,
        timerWarnMs: (j['timerWarnMs'] as num?)?.toInt() ?? 120000,
        timerDangerMs: (j['timerDangerMs'] as num?)?.toInt() ?? 30000,
        timerOnMain: j['timerOnMain'] == true,
        transition: j['transition'] as String? ?? 'fade',
        transitionMs: (j['transitionMs'] as num?)?.toInt() ?? 300,
        itemTitle: j['itemTitle'] as String? ?? '',
        nextText: j['nextText'] as String? ?? '',
        nextGroup: j['nextGroup'] as String? ?? '',
        stageMessage: j['stageMessage'] as String? ?? '',
        nameTag: j['nameTag'] as String? ?? '',
        nameTitle: j['nameTitle'] as String? ?? '',
        nameStyle: j['nameStyle'] as String? ?? 'gold',
        stageLayout: j['stageLayout'] is Map ? Map<String, dynamic>.from(j['stageLayout'] as Map) : const {},
        screenMessage: j['screenMessage'] as String? ?? '',
        messageStyle: j['messageStyle'] as String? ?? 'ticker',
        messageColor: j['messageColor'] as String? ?? 'gold',
        messageLabel: j['messageLabel'] as String? ?? '',
        messageSpeed: (j['messageSpeed'] as num?)?.toInt() ?? 2,
        messageId: (j['messageId'] as num?)?.toInt() ?? 0,
        watermark: j['watermark'] as String? ?? '',
        readTo: (j['readTo'] as num?)?.toInt() ?? -1,
        readColor: (j['readColor'] as num?)?.toInt() ?? 0,
        marks: [for (final m in (j['marks'] as List?) ?? const []) '$m'],
      );
}

/// "12:48", "1:02:40", "-0:35" (over time).
String formatCountdown(int ms) {
  final neg = ms < 0;
  var sec = (ms.abs() / 1000).ceil();
  if (neg) sec = (ms.abs() / 1000).floor();
  final h = sec ~/ 3600, m = (sec % 3600) ~/ 60, s = sec % 60;
  final body = h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}';
  return neg ? '-$body' : body;
}
