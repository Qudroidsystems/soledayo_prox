import 'dart:convert';

import 'package:flutter/material.dart';

/// How a motion template moves behind its words.
enum MotionStyle { glow, particles, rays, confetti, stars, waves, rings, countdown }

/// How the title comes in.
enum TitleFx { rise, letters, zoom, type }

/// A colour scheme for motion templates: two background colours, the accent (lines, sparkles) and the text.
class MotionPalette {
  const MotionPalette(this.name, this.a, this.b, this.accent, {this.text = Colors.white});

  final String name;
  final Color a, b, accent, text;

  static const all = [
    MotionPalette('Royal', Color(0xFF2A0E5C), Color(0xFF0B0620), Color(0xFFF5C451)),
    MotionPalette('Ocean', Color(0xFF0A4D8C), Color(0xFF031428), Color(0xFF5CE1E6)),
    MotionPalette('Sunset', Color(0xFFE2512B), Color(0xFF3A0B3F), Color(0xFFFFD27A)),
    MotionPalette('Emerald', Color(0xFF0B6B4F), Color(0xFF021A14), Color(0xFFB6F09C)),
    MotionPalette('Crimson', Color(0xFF8E0E2E), Color(0xFF1A0208), Color(0xFFFFC46B)),
    MotionPalette('Midnight', Color(0xFF15213F), Color(0xFF02040C), Color(0xFFE8C77A)),
    MotionPalette('Rose', Color(0xFFD9467E), Color(0xFF2B0A2E), Color(0xFFFFE0F0)),
    MotionPalette('Sky', Color(0xFF7FC8F8), Color(0xFF2B5FAF), Color(0xFFFFFFFF)),
  ];

  static MotionPalette at(int i) => all[i.clamp(0, all.length - 1)];
}

/// A ready-made animated screen: "Welcome to church", "Offering time", "Let us pray"…
class MotionTemplate {
  const MotionTemplate({
    required this.id,
    required this.name,
    required this.group,
    required this.style,
    this.fx = TitleFx.rise,
    this.kicker = '',
    required this.title,
    this.subtitle = '',
    this.line = '',
    this.palette = 0,
    this.font = 'Poppins',
    this.lineHint = '',
  });

  final String id;
  final String name;

  /// Welcome · Service · Giving · Celebrations · Seasons
  final String group;
  final MotionStyle style;
  final TitleFx fx;
  final String kicker, title, subtitle, line;
  final int palette;

  /// Poppins, Coolvetica or Playfair Display.
  final String font;

  /// What the extra line is for ("Account number, bank", "Starts at").
  final String lineHint;

  static const groups = ['Welcome', 'Service', 'Giving', 'Celebrations', 'Seasons'];

  static const all = [
    // ---- Welcome
    MotionTemplate(id: 'welcome', name: 'Welcome to church', group: 'Welcome', style: MotionStyle.glow, fx: TitleFx.letters,
        kicker: 'WELCOME', title: 'Welcome to Church', subtitle: 'We are glad you are here', palette: 0),
    MotionTemplate(id: 'welcome-home', name: 'Welcome home', group: 'Welcome', style: MotionStyle.particles, fx: TitleFx.zoom,
        kicker: 'YOU BELONG HERE', title: 'Welcome Home', subtitle: 'Take a seat, the service will begin shortly', palette: 5, font: 'Playfair Display'),
    MotionTemplate(id: 'first-time', name: 'First-time guests', group: 'Welcome', style: MotionStyle.waves, fx: TitleFx.rise,
        kicker: 'FIRST TIME HERE?', title: 'We would love to meet you', subtitle: 'Please stay after the service for a warm welcome', palette: 1),
    MotionTemplate(id: 'starts-soon', name: 'Service starts soon (countdown)', group: 'Welcome', style: MotionStyle.countdown, fx: TitleFx.rise,
        kicker: 'THE SERVICE BEGINS IN', title: 'Starting soon', subtitle: 'Please find a seat', line: '10:00', lineHint: 'Starts at (HH:MM)', palette: 0),
    MotionTemplate(id: 'phones', name: 'Silence your phones', group: 'Welcome', style: MotionStyle.rings, fx: TitleFx.zoom,
        kicker: 'A GENTLE REMINDER', title: 'Please silence your phones', subtitle: 'Let us give God our full attention', palette: 5),
    // ---- Service
    MotionTemplate(id: 'worship', name: 'Praise & worship', group: 'Service', style: MotionStyle.rays, fx: TitleFx.letters,
        kicker: 'LIFT YOUR VOICE', title: 'Praise & Worship', subtitle: 'Come, let us worship and bow down', palette: 2),
    MotionTemplate(id: 'pray', name: 'Let us pray', group: 'Service', style: MotionStyle.rays, fx: TitleFx.zoom,
        kicker: 'PRAYER', title: 'Let Us Pray', subtitle: 'Pray without ceasing · 1 Thessalonians 5:17', palette: 5, font: 'Playfair Display'),
    MotionTemplate(id: 'word', name: 'The Word', group: 'Service', style: MotionStyle.rings, fx: TitleFx.rise,
        kicker: 'TODAY\'S MESSAGE', title: 'Sermon Title', subtitle: 'Speaker name', line: 'Scripture reading', lineHint: 'Scripture', palette: 1),
    MotionTemplate(id: 'testimony', name: 'Testimony time', group: 'Service', style: MotionStyle.particles, fx: TitleFx.letters,
        kicker: 'WHAT GOD HAS DONE', title: 'Testimony Time', subtitle: 'They overcame by the word of their testimony', palette: 4),
    MotionTemplate(id: 'announcements', name: 'Announcements', group: 'Service', style: MotionStyle.waves, fx: TitleFx.type,
        kicker: 'STAY CONNECTED', title: 'Announcements', subtitle: 'What is happening in our church family', palette: 1),
    MotionTemplate(id: 'altar', name: 'Altar call', group: 'Service', style: MotionStyle.rays, fx: TitleFx.zoom,
        kicker: 'COME AS YOU ARE', title: 'Altar Call', subtitle: 'Jesus is calling you home', palette: 5, font: 'Playfair Display'),
    MotionTemplate(id: 'communion', name: 'Holy Communion', group: 'Service', style: MotionStyle.glow, fx: TitleFx.zoom,
        kicker: 'DO THIS IN REMEMBRANCE OF ME', title: 'Holy Communion', subtitle: '1 Corinthians 11:24', palette: 4, font: 'Playfair Display'),
    MotionTemplate(id: 'children', name: 'Children\'s church', group: 'Service', style: MotionStyle.confetti, fx: TitleFx.letters,
        kicker: 'KIDS, IT\'S YOUR TIME!', title: 'Children\'s Church', subtitle: 'Children, please follow your teachers', palette: 7, font: 'Coolvetica'),
    MotionTemplate(id: 'thank-you', name: 'Thank you for worshipping', group: 'Service', style: MotionStyle.glow, fx: TitleFx.rise,
        kicker: 'GOD BLESS YOU', title: 'Thank you for worshipping with us', subtitle: 'See you next Sunday', palette: 0),
    // ---- Giving
    MotionTemplate(id: 'offering', name: 'Offering time', group: 'Giving', style: MotionStyle.particles, fx: TitleFx.letters,
        kicker: 'GIVE CHEERFULLY', title: 'Offering Time', subtitle: 'God loves a cheerful giver · 2 Corinthians 9:7', palette: 0),
    MotionTemplate(id: 'tithes', name: 'Tithes & offerings (with account)', group: 'Giving', style: MotionStyle.particles, fx: TitleFx.rise,
        kicker: 'HONOUR THE LORD', title: 'Tithes & Offerings', subtitle: 'Bring the whole tithe into the storehouse · Malachi 3:10',
        line: 'Bank name · 0123456789 · Account name', lineHint: 'Bank · account number · name', palette: 5),
    MotionTemplate(id: 'seed', name: 'Thanksgiving offering', group: 'Giving', style: MotionStyle.rays, fx: TitleFx.zoom,
        kicker: 'WITH A GRATEFUL HEART', title: 'Thanksgiving', subtitle: 'Enter His gates with thanksgiving · Psalm 100:4', palette: 3),
    // ---- Celebrations
    MotionTemplate(id: 'birthday', name: 'Happy birthday', group: 'Celebrations', style: MotionStyle.confetti, fx: TitleFx.letters,
        kicker: 'CELEBRATING YOU', title: 'Happy Birthday!', subtitle: 'May the Lord bless you and keep you', line: 'Names of celebrants', lineHint: 'Names', palette: 6, font: 'Coolvetica'),
    MotionTemplate(id: 'new-month', name: 'Happy new month', group: 'Celebrations', style: MotionStyle.confetti, fx: TitleFx.zoom,
        kicker: 'WELCOME TO A NEW MONTH', title: 'Happy New Month', subtitle: 'This is the month the Lord has made', palette: 2),
    MotionTemplate(id: 'wedding', name: 'Wedding / dedication', group: 'Celebrations', style: MotionStyle.glow, fx: TitleFx.letters,
        kicker: 'A CELEBRATION OF LOVE', title: 'Names Here', subtitle: 'What God has joined together', line: 'Date', lineHint: 'Date', palette: 6, font: 'Playfair Display'),
    MotionTemplate(id: 'baptism', name: 'Baptism', group: 'Celebrations', style: MotionStyle.waves, fx: TitleFx.zoom,
        kicker: 'NEW LIFE IN CHRIST', title: 'Baptism Sunday', subtitle: 'Buried with Him, raised to walk in new life', palette: 1),
    // ---- Seasons
    MotionTemplate(id: 'christmas', name: 'Merry Christmas', group: 'Seasons', style: MotionStyle.stars, fx: TitleFx.letters,
        kicker: 'UNTO US A CHILD IS BORN', title: 'Merry Christmas', subtitle: 'Isaiah 9:6', palette: 4, font: 'Playfair Display'),
    MotionTemplate(id: 'new-year', name: 'Happy New Year', group: 'Seasons', style: MotionStyle.confetti, fx: TitleFx.zoom,
        kicker: 'A NEW BEGINNING', title: 'Happy New Year', subtitle: 'Behold, I make all things new', palette: 5),
    MotionTemplate(id: 'easter', name: 'Easter: He is risen', group: 'Seasons', style: MotionStyle.rays, fx: TitleFx.letters,
        kicker: 'HAPPY EASTER', title: 'He Is Risen', subtitle: 'He is not here; He has risen · Matthew 28:6', palette: 2, font: 'Playfair Display'),
    MotionTemplate(id: 'good-friday', name: 'Good Friday', group: 'Seasons', style: MotionStyle.glow, fx: TitleFx.zoom,
        kicker: 'IT IS FINISHED', title: 'Good Friday', subtitle: 'By His wounds we are healed · Isaiah 53:5', palette: 4, font: 'Playfair Display'),
    MotionTemplate(id: 'watch-night', name: 'Watch night / crossover', group: 'Seasons', style: MotionStyle.stars, fx: TitleFx.rise,
        kicker: 'CROSSOVER SERVICE', title: 'Watch Night', subtitle: 'Crossing over with God', palette: 5),
  ];

  static MotionTemplate byId(String id) => all.firstWhere((t) => t.id == id, orElse: () => all.first);
}

/// One template as it will show: the template plus the church's own words and colours.
/// Travels in a slide's media field as "mtpl:<base64 JSON>", so it goes into schedules, packages,
/// joined laptops and output windows like any other slide.
class MotionSpec {
  const MotionSpec({
    required this.id,
    required this.kicker,
    required this.title,
    required this.subtitle,
    required this.line,
    required this.church,
    required this.palette,
  });

  final String id;
  final String kicker, title, subtitle, line, church;
  final int palette;

  MotionTemplate get template => MotionTemplate.byId(id);

  factory MotionSpec.of(MotionTemplate t, {String church = ''}) =>
      MotionSpec(id: t.id, kicker: t.kicker, title: t.title, subtitle: t.subtitle, line: t.line, church: church, palette: t.palette);

  MotionSpec copyWith({String? kicker, String? title, String? subtitle, String? line, String? church, int? palette}) => MotionSpec(
        id: id,
        kicker: kicker ?? this.kicker,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        line: line ?? this.line,
        church: church ?? this.church,
        palette: palette ?? this.palette,
      );

  static const prefix = 'mtpl:';

  String get media => '$prefix${base64Url.encode(utf8.encode(jsonEncode({
        'id': id,
        'k': kicker,
        't': title,
        's': subtitle,
        'l': line,
        'c': church,
        'p': palette,
      })))}';

  static MotionSpec? parse(String media) {
    if (!media.startsWith(prefix)) return null;
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(media.substring(prefix.length)))) as Map<String, dynamic>;
      return MotionSpec(
        id: '${j['id'] ?? 'welcome'}',
        kicker: '${j['k'] ?? ''}',
        title: '${j['t'] ?? ''}',
        subtitle: '${j['s'] ?? ''}',
        line: '${j['l'] ?? ''}',
        church: '${j['c'] ?? ''}',
        palette: (j['p'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}
