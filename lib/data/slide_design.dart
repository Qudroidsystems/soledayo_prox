import 'dart:convert';

/// One thing on a designed slide: words, a box, a circle or a picture, placed in slide pixels
/// (the slide is always 1920 × 1080).
class SlideLayer {
  SlideLayer({
    required this.id,
    required this.kind,
    this.x = 160,
    this.y = 140,
    this.w = 1600,
    this.h = 200,
    this.text = '',
    this.font = 'Poppins',
    this.size = 72,
    this.bold = false,
    this.italic = false,
    this.align = 'center',
    this.valign = 'middle',
    this.color = 0xFFFFFFFF,
    this.fill = 0,
    this.stroke = 0,
    this.strokeWidth = 0,
    this.radius = 0,
    this.opacity = 1,
    this.image = '',
    this.shadow = false,
    this.lineHeight = 1.2,
  });

  final String id;

  /// 'text' | 'rect' | 'ellipse' | 'image'
  final String kind;
  double x, y, w, h;

  // Words
  String text;
  String font;
  double size;
  bool bold;
  bool italic;

  /// 'left' | 'center' | 'right'
  String align;

  /// 'top' | 'middle' | 'bottom'
  String valign;
  int color;
  bool shadow;
  double lineHeight;

  // Shape (and the box behind words): colours as ARGB; 0 = none
  int fill;
  int stroke;
  double strokeWidth;
  double radius;

  double opacity;

  /// A picture from the media library (its media name).
  String image;

  bool get isText => kind == 'text';

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
        if (text.isNotEmpty) 'text': text,
        'font': font,
        'size': size,
        'bold': bold,
        'italic': italic,
        'align': align,
        'valign': valign,
        'color': color,
        'fill': fill,
        'stroke': stroke,
        'strokeWidth': strokeWidth,
        'radius': radius,
        'opacity': opacity,
        if (image.isNotEmpty) 'image': image,
        'shadow': shadow,
        'lineHeight': lineHeight,
      };

  static double _d(Object? v, double or) => (v as num?)?.toDouble() ?? or;
  static int _i(Object? v, int or) => (v as num?)?.toInt() ?? or;

  static SlideLayer fromJson(Map<String, dynamic> j) => SlideLayer(
        id: '${j['id'] ?? DeckDesign.newId()}',
        kind: '${j['kind'] ?? 'text'}',
        x: _d(j['x'], 160),
        y: _d(j['y'], 140),
        w: _d(j['w'], 1600),
        h: _d(j['h'], 200),
        text: '${j['text'] ?? ''}',
        font: '${j['font'] ?? 'Poppins'}',
        size: _d(j['size'], 72),
        bold: j['bold'] == true,
        italic: j['italic'] == true,
        align: '${j['align'] ?? 'center'}',
        valign: '${j['valign'] ?? 'middle'}',
        color: _i(j['color'], 0xFFFFFFFF),
        fill: _i(j['fill'], 0),
        stroke: _i(j['stroke'], 0),
        strokeWidth: _d(j['strokeWidth'], 0),
        radius: _d(j['radius'], 0),
        opacity: _d(j['opacity'], 1),
        image: '${j['image'] ?? ''}',
        shadow: j['shadow'] == true,
        lineHeight: _d(j['lineHeight'], 1.2),
      );

  SlideLayer copy({String? id}) {
    final j = toJson();
    if (id != null) j['id'] = id;
    return fromJson(j);
  }
}

/// One designed slide: a background, then layers from back to front.
class SlideDesign {
  SlideDesign({
    this.bg = 'gradient',
    this.c1 = 0xFF1B1F4B,
    this.c2 = 0xFF4B2C83,
    this.bgImage = '',
    this.dim = 0.35,
    this.advance = 0,
    this.notes = '',
    List<SlideLayer>? layers,
  }) : layers = layers ?? <SlideLayer>[];

  /// 'solid' | 'gradient' | 'image'
  String bg;
  int c1;
  int c2;
  String bgImage;

  /// How much darker a background picture is made, so words stay readable (0–0.8).
  double dim;

  /// Seconds before the next slide comes by itself (0 = the operator moves on).
  int advance;

  /// Notes for the operator (not shown on the screens).
  String notes;
  final List<SlideLayer> layers;

  Map<String, dynamic> toJson() => {
        'bg': bg,
        'c1': c1,
        'c2': c2,
        if (bgImage.isNotEmpty) 'bgImage': bgImage,
        'dim': dim,
        'advance': advance,
        if (notes.isNotEmpty) 'notes': notes,
        'layers': [for (final l in layers) l.toJson()],
      };

  static SlideDesign fromJson(Map<String, dynamic> j) => SlideDesign(
        bg: '${j['bg'] ?? 'gradient'}',
        c1: (j['c1'] as num?)?.toInt() ?? 0xFF1B1F4B,
        c2: (j['c2'] as num?)?.toInt() ?? 0xFF4B2C83,
        bgImage: '${j['bgImage'] ?? ''}',
        dim: (j['dim'] as num?)?.toDouble() ?? 0.35,
        advance: (j['advance'] as num?)?.toInt() ?? 0,
        notes: '${j['notes'] ?? ''}',
        layers: [for (final l in (j['layers'] as List? ?? const [])) SlideLayer.fromJson(Map<String, dynamic>.from(l as Map))],
      );

  SlideDesign copy() => fromJson(jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>);

  // ------------------------------------------------------------------ ready-made slides

  static SlideLayer _t(String text, {double y = 380, double h = 220, double size = 110, bool bold = true, String align = 'center', String valign = 'middle', double x = 160, double w = 1600}) =>
      SlideLayer(id: DeckDesign.newId(), kind: 'text', x: x, y: y, w: w, h: h, text: text, size: size, bold: bold, align: align, valign: valign);

  /// The layouts offered for a new slide: (name, slide).
  static List<(String, SlideDesign)> templates() => [
        ('Title', SlideDesign(layers: [_t('Title', y: 330), _t('Subtitle', y: 570, h: 120, size: 52, bold: false)])),
        (
          'Title and points',
          SlideDesign(c1: 0xFF0F172A, c2: 0xFF1E3A5F, layers: [
            _t('Heading', y: 110, h: 160, size: 84, align: 'left', x: 160, w: 1600),
            _t('• First point\n• Second point\n• Third point', y: 320, h: 620, size: 60, bold: false, align: 'left', valign: 'top'),
          ]),
        ),
        (
          'Scripture',
          SlideDesign(c1: 0xFF2B1B0E, c2: 0xFF5A3A1A, layers: [
            _t('“For God so loved the world, that he gave his only begotten Son…”', y: 260, h: 440, size: 72, bold: false),
            _t('John 3:16', y: 740, h: 110, size: 54)..color = 0xFFFFC14D,
          ]),
        ),
        (
          'Announcement',
          SlideDesign(c1: 0xFF3A0CA3, c2: 0xFFF72585, layers: [
            SlideLayer(id: DeckDesign.newId(), kind: 'rect', x: 160, y: 160, w: 1600, h: 760, fill: 0x59000000, radius: 40),
            _t('THIS WEEK', y: 230, h: 90, size: 40)..color = 0xFFFFD166,
            _t('Youth Night', y: 330, h: 200, size: 120),
            _t('Friday · 6 pm · Main hall', y: 560, h: 110, size: 54, bold: false),
          ]),
        ),
        ('Blank', SlideDesign()),
      ];
}

/// A deck of designed slides: what the slide editor makes. Saved beside the slide pictures as
/// design.json, so the deck can be opened and changed again.
class DeckDesign {
  DeckDesign({required this.title, List<SlideDesign>? slides, this.loop = false}) : slides = slides ?? <SlideDesign>[];

  String title;
  final List<SlideDesign> slides;

  /// With slides that move on by themselves: start again after the last one.
  bool loop;

  static int _n = 0;
  static String newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_n++}';

  Map<String, dynamic> toJson() => {'v': 1, 'title': title, 'loop': loop, 'slides': [for (final s in slides) s.toJson()]};

  static DeckDesign fromJson(Map<String, dynamic> j) => DeckDesign(
        title: '${j['title'] ?? 'Slides'}',
        loop: j['loop'] == true,
        slides: [for (final s in (j['slides'] as List? ?? const [])) SlideDesign.fromJson(Map<String, dynamic>.from(s as Map))],
      );

  DeckDesign copy() => fromJson(jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>);
}
