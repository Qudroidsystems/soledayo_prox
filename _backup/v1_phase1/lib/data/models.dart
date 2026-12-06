import 'dart:convert';

/// One part of a song: "Verse 1", "Chorus", "Bridge"…
class SongSection {
  const SongSection({required this.label, required this.text});

  final String label;
  final String text;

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

  Map<String, dynamic> toJson() => {'label': label, 'text': text};
  factory SongSection.fromJson(Map<String, dynamic> j) => SongSection(label: j['label'] as String? ?? '', text: j['text'] as String? ?? '');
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
  });

  final int? id;
  final String title;
  final String author;
  final String year;
  final String copyright;
  final List<SongSection> sections;

  /// Section labels in the order they are sung. Empty = the default order (chorus after each verse).
  final List<String> arrangement;

  Song copyWith({int? id, String? title, String? author, String? year, String? copyright, List<SongSection>? sections, List<String>? arrangement}) => Song(
        id: id ?? this.id,
        title: title ?? this.title,
        author: author ?? this.author,
        year: year ?? this.year,
        copyright: copyright ?? this.copyright,
        sections: sections ?? this.sections,
        arrangement: arrangement ?? this.arrangement,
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
      if (label == null) {
        // No header: split on blank lines into verses.
        for (final block in text.split(RegExp(r'\n\s*\n'))) {
          if (block.trim().isEmpty) continue;
          autoVerse++;
          out.add(SongSection(label: 'Verse $autoVerse', text: block.trim()));
        }
      } else {
        out.add(SongSection(label: label!, text: text));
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
  List<SlideData> slides({int maxLines = 4}) {
    final list = <SlideData>[];
    final footer = [title, author, copyright].where((s) => s.trim().isNotEmpty).join(' · ');
    for (final s in ordered) {
      final lines = s.lines;
      if (lines.isEmpty) continue;
      final parts = (lines.length / maxLines).ceil();
      final per = (lines.length / parts).ceil();
      for (var i = 0; i < lines.length; i += per) {
        final end = (i + per).clamp(0, lines.length);
        list.add(SlideData(group: s.label, text: lines.sublist(i, end).join('\n'), footer: footer));
      }
    }
    return list;
  }

  Map<String, Object?> toRow() => {
        'title': title,
        'author': author,
        'year': year,
        'copyright': copyright,
        'lyrics': jsonEncode(sections.map((s) => s.toJson()).toList()),
        'arrangement': jsonEncode(arrangement),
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
    );
  }
}

/// One slide: what goes on the screen.
class SlideData {
  const SlideData({required this.group, required this.text, this.footer = ''});

  /// "Verse 1", "Chorus", "John 3:16"…
  final String group;
  final String text;

  /// Small credit line at the bottom: song title · author, or the Bible reference.
  final String footer;

  Map<String, dynamic> toJson() => {'group': group, 'text': text, 'footer': footer};
  factory SlideData.fromJson(Map<String, dynamic> j) =>
      SlideData(group: j['group'] as String? ?? '', text: j['text'] as String? ?? '', footer: j['footer'] as String? ?? '');
}

enum ScheduleKind { song, scripture }

/// An item in the service schedule.
class ScheduleItem {
  ScheduleItem({required this.id, required this.kind, required this.title, this.subtitle = '', this.songId, this.slides = const []});

  final String id;
  final ScheduleKind kind;
  final String title;
  final String subtitle;

  /// For songs: the library song (its slides come from the library, so edits show at once).
  final int? songId;

  /// For scriptures (and later media / slides): the slides themselves.
  final List<SlideData> slides;

  static int _n = 0;
  static String newId() => '${DateTime.now().microsecondsSinceEpoch}-${_n++}';

  factory ScheduleItem.scripture(String reference, List<SlideData> slides) =>
      ScheduleItem(id: newId(), kind: ScheduleKind.scripture, title: reference, subtitle: 'KJV · ${slides.length} slide${slides.length == 1 ? '' : 's'}', slides: slides);

  factory ScheduleItem.song(Song s) =>
      ScheduleItem(id: newId(), kind: ScheduleKind.song, title: s.title, subtitle: s.credit, songId: s.id);

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'title': title,
        'subtitle': subtitle,
        'songId': songId,
        'slides': slides.map((s) => s.toJson()).toList(),
      };

  factory ScheduleItem.fromJson(Map<String, dynamic> j) => ScheduleItem(
        id: j['id'] as String? ?? newId(),
        kind: ScheduleKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => ScheduleKind.song),
        title: j['title'] as String? ?? '',
        subtitle: j['subtitle'] as String? ?? '',
        songId: j['songId'] as int?,
        slides: ((j['slides'] as List?) ?? const []).map((e) => SlideData.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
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
    this.background = 0,
    this.font = 'Poppins',
    this.scale = 1.0,
    this.showFooter = true,
    this.kind = 'song',
    this.itemTitle = '',
    this.nextText = '',
    this.nextGroup = '',
    this.stageMessage = '',
  });

  final String text;
  final String footer;
  final String group;
  final bool clearText;
  final bool clearBackground;
  final bool logo;
  final bool black;

  /// Index into SlideBackgrounds.presets.
  final int background;
  final String font;
  final double scale;
  final bool showFooter;

  /// 'song' or 'scripture' (scripture is drawn left-aligned with its reference).
  final String kind;

  /// For the stage display: the schedule item, the slide after this one, and the operator's message.
  final String itemTitle;
  final String nextText;
  final String nextGroup;
  final String stageMessage;

  bool get showsText => !black && !logo && !clearText && text.trim().isNotEmpty;

  LiveState copyWith({
    String? text,
    String? footer,
    String? group,
    bool? clearText,
    bool? clearBackground,
    bool? logo,
    bool? black,
    int? background,
    String? font,
    double? scale,
    bool? showFooter,
    String? kind,
    String? itemTitle,
    String? nextText,
    String? nextGroup,
    String? stageMessage,
  }) =>
      LiveState(
        text: text ?? this.text,
        footer: footer ?? this.footer,
        group: group ?? this.group,
        clearText: clearText ?? this.clearText,
        clearBackground: clearBackground ?? this.clearBackground,
        logo: logo ?? this.logo,
        black: black ?? this.black,
        background: background ?? this.background,
        font: font ?? this.font,
        scale: scale ?? this.scale,
        showFooter: showFooter ?? this.showFooter,
        kind: kind ?? this.kind,
        itemTitle: itemTitle ?? this.itemTitle,
        nextText: nextText ?? this.nextText,
        nextGroup: nextGroup ?? this.nextGroup,
        stageMessage: stageMessage ?? this.stageMessage,
      );

  Map<String, dynamic> toJson() => {
        'text': text,
        'footer': footer,
        'group': group,
        'clearText': clearText,
        'clearBackground': clearBackground,
        'logo': logo,
        'black': black,
        'background': background,
        'font': font,
        'scale': scale,
        'showFooter': showFooter,
        'kind': kind,
        'itemTitle': itemTitle,
        'nextText': nextText,
        'nextGroup': nextGroup,
        'stageMessage': stageMessage,
      };

  factory LiveState.fromJson(Map<String, dynamic> j) => LiveState(
        text: j['text'] as String? ?? '',
        footer: j['footer'] as String? ?? '',
        group: j['group'] as String? ?? '',
        clearText: j['clearText'] == true,
        clearBackground: j['clearBackground'] == true,
        logo: j['logo'] == true,
        black: j['black'] == true,
        background: (j['background'] as num?)?.toInt() ?? 0,
        font: j['font'] as String? ?? 'Poppins',
        scale: (j['scale'] as num?)?.toDouble() ?? 1.0,
        showFooter: j['showFooter'] != false,
        kind: j['kind'] as String? ?? 'song',
        itemTitle: j['itemTitle'] as String? ?? '',
        nextText: j['nextText'] as String? ?? '',
        nextGroup: j['nextGroup'] as String? ?? '',
        stageMessage: j['stageMessage'] as String? ?? '',
      );
}
