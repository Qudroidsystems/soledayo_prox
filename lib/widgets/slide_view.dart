import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/fonts.dart';
import '../data/backgrounds.dart';
import '../data/models.dart';
import '../data/motion_templates.dart';
import '../data/slide_theme.dart';
import '../services/media_store.dart';
import '../services/video_tools.dart';
import 'animated_logo.dart';
import 'countdown_text.dart';
import 'motion.dart';
import 'camera_feed.dart';
import 'motion_background.dart';
import 'license_watermark.dart';
import 'name_tag.dart';
import 'screen_message.dart';
import 'verse_animation.dart';
import 'video_layer.dart';
import 'motion_template_view.dart';
import 'web_page_layer.dart';
import 'read_along_text.dart';
import '../services/emphasis.dart';
import 'word_study.dart';
import '../controllers/bible_style.dart';

/// Draws one slide exactly as the congregation sees it, in three layers:
///   1. background — the theme's gradient / colour / picture / video, or the operator's chosen background
///   2. media — a picture or video filling the slide (imported PowerPoint pages, media items)
///   3. words — styled by the theme (font, size, colour, position, capitals, shadow, band)
///
/// The words are laid out on a 1920×1080 page and scaled to the space available, so thumbnails,
/// the preview / live panes and the projector all match. Long text shrinks to fit.
class SlideView extends StatelessWidget {
  const SlideView({super.key, required this.state, this.animate = true, this.rounded = 0, this.thumbnail = false, this.playVideo = false, this.forceMute = false, this.onVideoDuration, this.canvas = const Size(1920, 1080)});

  final LiveState state;

  /// Cross-fade between slides (off for thumbnails).
  final bool animate;
  final double rounded;

  /// Small copies: pictures are decoded small, videos are not played.
  final bool thumbnail;

  /// Play videos (output windows and the operator's Live pane).
  final bool playVideo;

  /// The operator's Live pane plays videos silently (the sound comes from the output window).
  final bool forceMute;

  /// Told a video's real length when it opens (the operator's Live pane).
  final void Function(String file, int ms)? onVideoDuration;

  /// The page the words are laid out on. 1920 × 1080 for normal screens; LED zones pass their own
  /// shape (always 1080 high), so the words wrap to a wide or narrow zone instead of shrinking.
  final Size canvas;

  /// A LiveState for drawing [slide] on its own (thumbnails, preview).
  static LiveState stateFor(SlideData? slide, {required SlideTheme theme, String kind = 'song'}) => LiveState(
        text: slide?.text ?? '',
        footer: slide?.footer ?? '',
        group: slide?.group ?? '',
        theme: theme.toJson(),
        kind: kind,
        media: slide?.media ?? '',
        mediaType: slide?.mediaType ?? '',
      );

  @override
  Widget build(BuildContext context) {
    final s = state;
    final theme = s.theme.isEmpty ? SlideTheme.builtIn.first : SlideTheme.fromJson(s.theme);
    // The operator's chosen transition (cut = instant).
    final duration = animate && s.transition != 'cut' ? Duration(milliseconds: s.transitionMs.clamp(0, 3000)) : Duration.zero;
    Widget switcher(Widget child, {String? kind, Duration? time}) => AnimatedSwitcher(
          duration: time ?? duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (c, a) => Motion.slide(kind ?? s.transition, c, a),
          layoutBuilder: Motion.stack,
          child: child,
        );
    // A theme can bring its own entrance for the words (the box of a template arrives with them).
    final themed = animate && theme.entrance.isNotEmpty && s.transition != 'cut';
    final wordsKind = themed ? theme.entrance : s.transition;
    final wordsTime = themed ? Duration(milliseconds: s.transitionMs.clamp(450, 3000)) : duration;

    // ---- 1. background
    final bgLayer = AnimatedSwitcher(duration: duration, layoutBuilder: Motion.stack, child: _background(s, theme));

    // ---- 2. picture / video filling the slide
    Widget mediaLayer = const SizedBox.shrink(key: ValueKey('nomedia'));
    if (!s.black && !s.logo && s.hasMedia) {
      mediaLayer = KeyedSubtree(key: ValueKey('m${s.media}'), child: _media(s.media, s.mediaType, fit: BoxFit.contain, foreground: true));
    }

    // ---- 3. words (or the logo)
    Widget words;
    if (s.black) {
      words = const SizedBox.shrink(key: ValueKey('black'));
    } else if (s.logo) {
      words = Center(
        key: const ValueKey('logo'),
        child: FittedBox(child: Padding(padding: const EdgeInsets.all(40), child: AnimatedLogo(size: 90, play: animate && !thumbnail, loop: !thumbnail))),
      );
    } else if (s.text.trim().isEmpty) {
      words = const SizedBox.shrink(key: ValueKey('empty'));
    } else if (WordStudy.decode(s.text) case final entry?) {
      words = FittedBox(
        key: ValueKey('ws${entry.id}'),
        fit: BoxFit.contain,
        child: SizedBox(width: canvas.width, height: canvas.height, child: WordStudySlide(entry: entry, accent: Color(theme.accent))),
      );
    } else {
      words = FittedBox(
        key: ValueKey('t${s.text}|${_themeKey(s.theme)}'),
        fit: BoxFit.contain,
        child: SizedBox(width: canvas.width, height: canvas.height, child: _page(s, theme)),
      );
    }

    final hideWords = !s.black && !s.logo && s.clearText;
    final mediaBg = _backgroundIsMedia(s, theme);
    final body = Stack(fit: StackFit.expand, children: [
      bgLayer,
      // Templates in a box keep the picture behind clear (the preacher stays bright); full-screen words darken it.
      if (mediaBg && theme.dim > 0 && theme.layout == TextLayout.full && !s.black && s.text.trim().isNotEmpty && !hideWords)
        ColoredBox(color: Colors.black.withValues(alpha: theme.dim)),
      AnimatedOpacity(duration: duration, opacity: hideWords && s.hasMedia ? 0 : 1, child: animate ? switcher(mediaLayer) : mediaLayer),
      AnimatedOpacity(duration: duration, opacity: hideWords ? 0 : 1, child: animate ? switcher(words, kind: wordsKind, time: wordsTime) : words),
      if (!s.black)
        FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: canvas.width,
            height: canvas.height,
            child: Stack(fit: StackFit.expand, children: [
              NameTagLayer(name: s.nameTag, title: s.nameTitle, style: s.nameStyle, animate: animate && !thumbnail),
              ScreenMessageLayer(
                text: s.screenMessage,
                style: s.messageStyle,
                color: s.messageColor,
                label: s.messageLabel,
                speed: s.messageSpeed,
                id: s.messageId,
                animate: animate && !thumbnail,
              ),
            ]),
          ),
        ),
      if (s.timerOnMain && s.hasTimer && !s.black && !thumbnail) _timer(s, big: hideWords || (s.text.trim().isEmpty && !s.hasMedia)),
      if (s.watermark.isNotEmpty && !thumbnail)
        FittedBox(fit: BoxFit.contain, child: SizedBox(width: canvas.width, height: canvas.height, child: LicenseWatermark(kind: s.watermark))),
    ]);
    // Its own layer: a slide changing does not make the rest of the window repaint.
    return RepaintBoundary(child: rounded > 0 ? ClipRRect(borderRadius: BorderRadius.circular(rounded), child: body) : ClipRect(child: body));
  }

  /// Verse words, animated when the Bible toolbar's fx asks for it (not in thumbnails).
  Widget _verseText(String text, TextStyle style, TextAlign align, SlideTheme t) {
    // Following the reader: the words already read light up. Marked words are bold or underlined.
    final marks = Emphasis.wordStyles(text, state.marks);
    if ((state.readTo > 0 || marks.isNotEmpty) && !thumbnail) {
      return ReadAlongText(
        text: text,
        style: style,
        textAlign: align,
        readTo: state.readTo,
        marks: marks,
        color: state.readColor == 0 ? Color(t.accent) : Color(state.readColor),
      );
    }
    final a = t.extra['anim'];
    if (a is! Map || !animate || thumbnail) return Text(text, textAlign: align, style: style);
    final anim = TextAnimation.fromJson(Map<String, dynamic>.from(a));
    if (!anim.on) return Text(text, textAlign: align, style: style);
    return AnimatedVerseText(text: text, style: style, kind: anim.kind, speed: anim.speed, textAlign: align);
  }

  /// The same theme always gives the same key (a new map each time must not restart the fade).
  static int _themeKey(Map<String, dynamic> t) => Object.hashAll(t.entries.map((e) => '${e.key}=${e.value}'));

  /// The countdown on the main screen: large in the middle when nothing else shows
  /// ("Service starts in 4:59"), otherwise small in the corner.
  Widget _timer(LiveState s, {required bool big}) => FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: canvas.width,
          height: canvas.height,
          child: big
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (s.timerLabel.isNotEmpty)
                      Text(s.timerLabel, style: const TextStyle(color: Colors.white70, fontSize: 64, fontWeight: FontWeight.w500)),
                    CountdownText(state: s, style: const TextStyle(fontSize: 260, fontWeight: FontWeight.w700, height: 1.1)),
                  ]),
                )
              : Align(
                  alignment: Alignment.topRight,
                  child: Container(
                    margin: const EdgeInsets.all(36),
                    padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 10),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(18)),
                    child: CountdownText(state: s, style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w700)),
                  ),
                ),
        ),
      );

  bool _backgroundIsMedia(LiveState s, SlideTheme t) =>
      (s.bgMedia.isNotEmpty && !s.bgMedia.startsWith('motion:')) || t.bgKind == BackgroundKind.image || t.bgKind == BackgroundKind.video;

  Widget _background(LiveState s, SlideTheme t) {
    if (s.black || s.clearBackground) return const ColoredBox(key: ValueKey('bg-black'), color: Colors.black);
    if (s.bgMedia.startsWith('camera:')) {
      return CameraFeed(key: ValueKey('bg-${s.bgMedia}'), device: s.bgMedia.substring(7), name: 'Live camera', thumbnail: thumbnail);
    }
    // The Bible toolbar's background (solid, gradient, picture or video), unless the operator chose one.
    final bb = t.extra['bg'];
    if (s.bgMedia.isEmpty && bb is Map) {
      final b = BibleBackground.fromJson(Map<String, dynamic>.from(bb));
      Widget fill = switch (b.kind) {
        'solid' => ColoredBox(color: Color(b.color1)),
        'gradient' => DecoratedBox(decoration: BoxDecoration(gradient: b.gradient)),
        'image' || 'video' when b.media.isNotEmpty => _media(b.media, b.kind, fit: b.boxFit, foreground: false),
        _ => const SizedBox.shrink(),
      };
      return ColoredBox(
        key: ValueKey('bg-x${jsonEncodeSafe(b.toJson())}'),
        color: Colors.black,
        child: Opacity(opacity: b.opacity, child: SizedBox.expand(child: fill)),
      );
    }
    final motion = MotionBackgrounds.indexOf(s.bgMedia);
    if (motion != null) return MotionBackground(key: ValueKey('bg-${s.bgMedia}'), index: motion, still: thumbnail);
    if (s.bgMedia.isNotEmpty) {
      return KeyedSubtree(key: ValueKey('bg-${s.bgMedia}'), child: _media(s.bgMedia, s.bgMediaType, fit: BoxFit.cover, foreground: false));
    }
    switch (t.bgKind) {
      case BackgroundKind.color:
        return ColoredBox(key: ValueKey('bg-c${t.bgColor}'), color: Color(t.bgColor));
      case BackgroundKind.image:
      case BackgroundKind.video:
        if (t.bgMedia.isNotEmpty) {
          return KeyedSubtree(
            key: ValueKey('bg-${t.bgMedia}'),
            child: _media(t.bgMedia, t.bgKind == BackgroundKind.video ? 'video' : 'image', fit: BoxFit.cover, foreground: false),
          );
        }
        return const ColoredBox(key: ValueKey('bg-none'), color: Colors.black);
      case BackgroundKind.motion:
        return MotionBackground(key: ValueKey('bg-m${t.bgPreset}'), index: t.bgPreset, still: thumbnail);
      case BackgroundKind.preset:
        final p = SlideBackgrounds.at(t.bgPreset);
        return DecoratedBox(key: ValueKey('bg-p${t.bgPreset}'), decoration: BoxDecoration(gradient: p.gradient));
    }
  }

  /// A picture or video from the media folder.
  Widget _media(String rel, String type, {required BoxFit fit, required bool foreground}) {
    // A motion template: playing on the output windows, a still frame everywhere else.
    if (type == 'mtpl') {
      final m = MotionSpec.parse(rel);
      if (m == null) return const ColoredBox(color: Colors.black);
      return MotionTemplateView(key: ValueKey(rel), spec: m, still: thumbnail || !playVideo);
    }
    // A web page: opened on the output windows, a card everywhere else.
    if (type == 'web') {
      final w = WebSlide.parse(rel);
      if (thumbnail || !playVideo) return WebPageCard(slide: w);
      return WebPageLayer(key: ValueKey('web${w.url}'), slide: w);
    }
    final path = MediaStore.pathOf(rel);
    if (path.isEmpty) return const ColoredBox(color: Colors.black);
    if (type == 'video') {
      if (thumbnail || !playVideo) return _videoCard(rel);
      final s = state;
      return VideoLayer(
        path: path,
        fit: fit,
        // Background videos loop silently; slide videos follow the operator's play / pause.
        playing: foreground ? s.videoPlaying : true,
        anchorMs: foreground ? s.videoAnchorMs : 0,
        posMs: foreground ? s.videoPosMs : 0,
        loop: foreground ? s.videoLoop : true,
        muted: foreground ? forceMute : true,
        volume: foreground ? s.videoVolume : 0,
        startMs: foreground ? s.videoStartMs : 0,
        endMs: foreground ? s.videoEndMs : 0,
        onDuration: foreground && onVideoDuration != null ? (ms) => onVideoDuration!(rel, ms) : null,
      );
    }
    return Image.file(
      File(path),
      fit: fit,
      cacheWidth: thumbnail ? 480 : null,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black),
    );
  }

  /// What a video looks like where it is not played (thumbnails, preview).
  Widget _videoCard(String rel) {
    final name = rel.split('/').last.replaceFirst(RegExp(r'^\d{10,}_'), '');
    // A frame from the video when its thumbnail has been made; otherwise a play symbol and the name.
    final thumb = MediaStore.pathOf(VideoTools.thumbnailOf(rel));
    if (thumb.isNotEmpty && File(thumb).existsSync()) {
      return Stack(fit: StackFit.expand, children: [
        Image.file(File(thumb), fit: BoxFit.cover, cacheWidth: 480, gaplessPlayback: true, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF101418))),
        const Center(child: FittedBox(child: Padding(padding: EdgeInsets.all(30), child: Icon(Icons.play_circle_fill_rounded, color: Colors.white70, size: 90)))),
      ]);
    }
    return ColoredBox(
      color: const Color(0xFF101418),
      child: FittedBox(
        child: SizedBox(
          width: 480,
          height: 270,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.play_circle_outline_rounded, color: Colors.white70, size: 90),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 26)),
            ),
          ]),
        ),
      ),
    );
  }

  /// Two or more Bible versions on one slide: side by side in columns, or one under another,
  /// each with its abbreviation above it (taken from the footer "John 3:16 · KJV · YCB").
  Widget _parallel(String text, String footer, TextStyle style, {required bool left, required double maxWidth}) {
    final parts = ParallelText.parts(text).map((p) => p.trim()).toList();
    final n = parts.length;
    final names = footer.split(' · ').skip(1).toList();
    final hasNames = names.length == n;
    final columns = ParallelText.isColumns(text);
    final base = style.fontSize ?? 72;
    final scale = columns ? (n == 2 ? 0.78 : (n == 3 ? 0.62 : 0.52)) : (n == 2 ? 0.86 : (n == 3 ? 0.74 : 0.64));
    final body = style.copyWith(fontSize: base * scale);
    final tag = style.copyWith(fontSize: base * 0.34, color: const Color(0xFFFFC14D), fontWeight: FontWeight.w700, letterSpacing: 2, height: 1.2);
    final align = left ? TextAlign.left : TextAlign.center;
    final cross = left ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    final line = (style.color ?? Colors.white).withValues(alpha: 0.3);

    Widget one(int i) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: cross, children: [
          if (hasNames) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(names[i].toUpperCase(), style: tag)),
          Text(parts[i], textAlign: align, style: body),
        ]);

    if (columns) {
      const gap = 60.0;
      final w = (maxWidth - gap * (n - 1)) / n;
      return IntrinsicHeight(
        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < n; i++) ...[
            if (i > 0) Container(width: 2, margin: const EdgeInsets.symmetric(horizontal: (gap - 2) / 2), color: line),
            SizedBox(width: w, child: one(i)),
          ],
        ]),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: cross, children: [
      for (var i = 0; i < n; i++) ...[
        if (i > 0) Container(width: 240, height: 3, margin: const EdgeInsets.symmetric(vertical: 28), color: line),
        one(i),
      ],
    ]);
  }

  Widget _page(LiveState s, SlideTheme t) {
    final scripture = s.kind == 'scripture';
    final lower = t.align == ThemeAlign.lowerThird;
    final left = t.align == ThemeAlign.left;
    final text = t.uppercase ? s.text.toUpperCase() : s.text;
    final st = ThemeStyle.of(t);
    final baseSize = (lower ? 64.0 : (scripture ? 72.0 : 84.0)) * st.size(t);
    final color = st.color(t);
    final style = AppFonts.style(
      t.font,
      TextStyle(
        color: color,
        fontSize: baseSize,
        height: st.lineHeight(1.38),
        fontWeight: st.weight(t),
        shadows: st.shadows(t),
      ),
    );

    if (t.layout != TextLayout.full) return _template(s, t, text, scripture);

    final mx = st.marginX(lower ? 80 : 130);
    final maxWidth = (canvas.width - mx * 2) * st.width;
    Widget block = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: scripture && ParallelText.isParallel(text)
          ? _parallel(text, s.footer, style, left: left, maxWidth: maxWidth)
          : _verseText(text, style, left ? TextAlign.left : TextAlign.center, t),
    );
    if (t.band || lower) {
      block = Container(
        padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 26),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: t.band ? 0.62 : 0.0), borderRadius: BorderRadius.circular(18)),
        child: block,
      );
    }

    final alignment = switch (t.align) {
      ThemeAlign.top => Alignment.topCenter,
      ThemeAlign.bottom => Alignment.bottomCenter,
      ThemeAlign.lowerThird => Alignment.bottomCenter,
      ThemeAlign.left => Alignment.centerLeft,
      ThemeAlign.center => Alignment.center,
    };
    final padding = lower
        ? EdgeInsets.fromLTRB(mx, 0, mx, st.marginBottom(70))
        : EdgeInsets.fromLTRB(mx, st.marginTop(90), mx, st.marginBottom(130));
    final showFooter = t.footer && s.footer.isNotEmpty && !lower;

    return Stack(children: [
      Positioned.fill(
        top: lower ? canvas.height * 0.62 : 0,
        child: Padding(
          padding: padding,
          child: Align(
            alignment: alignment,
            child: FittedBox(fit: BoxFit.scaleDown, alignment: alignment, child: block),
          ),
        ),
      ),
      if (showFooter)
        Positioned(
          left: 60,
          right: 60,
          bottom: 40,
          child: Text(
            s.footer,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppFonts.style(
              t.font,
              TextStyle(
                color: st.refColor(t, scripture ? const Color(0xFFFFC14D) : color.withValues(alpha: 0.7)),
                fontSize: (scripture ? 40 : 30) * st.refSize,
                fontWeight: FontWeight.w600,
                shadows: st.shadows(t, blur: 10, dy: 0),
              ),
            ),
          ),
        ),
    ]);
  }

  // =================================================================== templates

  /// Words in a designed box over the background: lower third, side panel, centre card, split screen,
  /// top banner. The reference (or song title) sits in the accent colour above the words.
  Widget _template(LiveState s, SlideTheme t, String text, bool scripture) {
    final w = canvas.width, h = canvas.height;
    final st = ThemeStyle.of(t);
    final accent = st.refColor(t, Color(t.accent));
    final onAccent = accent.computeLuminance() > 0.45 ? const Color(0xFF111111) : Colors.white;
    final fg = st.color(t);
    final tag = t.footer ? s.footer : '';
    final opaque = t.layout == TextLayout.split ? t.panelOpacity.clamp(0.9, 1.0) : t.panelOpacity;
    final panel = Color(t.panelColor).withValues(alpha: opaque);

    TextStyle words(double size, {bool left = true}) => AppFonts.style(
          t.font,
          TextStyle(
            color: fg,
            fontSize: size * st.size(t),
            height: st.lineHeight(1.36),
            fontWeight: st.weight(t),
            shadows: st.shadows(t, blur: 14, dy: 3),
          ),
        );

    // Long passages shrink to fit the box instead of running out of it.
    Widget fitted(double width, double size, {TextAlign align = TextAlign.left, Alignment at = Alignment.centerLeft}) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: at,
          child: SizedBox(width: width, child: _verseText(text, words(size), align, t)),
        );

    Widget pill(double size0) {
      final size = size0 * st.refSize;
      return Container(
          padding: EdgeInsets.symmetric(horizontal: size * 0.75, vertical: size * 0.32),
          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(size * 0.45)),
          child: Text(tag.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
              style: AppFonts.style(t.font, TextStyle(color: onAccent, fontSize: size, fontWeight: FontWeight.w800, letterSpacing: size * 0.06))),
      );
    }

    Widget label(double size0) {
      final size = size0 * st.refSize;
      return Text(tag.toUpperCase(), maxLines: 2, overflow: TextOverflow.ellipsis,
          style: AppFonts.style(t.font, TextStyle(color: accent, fontSize: size, fontWeight: FontWeight.w800, letterSpacing: size * 0.08)));
    }

    Widget rule(double width) => Container(width: width, height: 6, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3)));

    // The box itself: a colour, or frosted glass that lets the picture behind show through.
    Widget box({required Widget child, required EdgeInsets padding, double radius = 0, bool outline = false}) {
      Widget inner = Container(
        padding: padding,
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(radius),
          border: outline ? Border.all(color: Colors.white.withValues(alpha: 0.14), width: 2) : null,
        ),
        child: child,
      );
      if (t.glass && !thumbnail) {
        inner = BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28), child: inner);
      }
      return ClipRRect(borderRadius: BorderRadius.circular(radius), child: inner);
    }

    final hasText = text.trim().isNotEmpty;
    switch (t.layout) {
      case TextLayout.lowerThird:
        return Stack(children: [
          Positioned(
            left: 90,
            right: 90,
            bottom: 64,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (tag.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 14), child: pill(30)),
              if (hasText)
                box(
                  radius: 18,
                  padding: const EdgeInsets.fromLTRB(46, 30, 46, 32),
                  child: ConstrainedBox(constraints: BoxConstraints(maxHeight: h * 0.3), child: fitted(w - 272, 56)),
                ),
            ]),
          ),
        ]);
      case TextLayout.sidePanel:
      case TextLayout.split:
        final split = t.layout == TextLayout.split;
        final pw = w * (split ? 0.46 : 0.4);
        return Stack(children: [
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: pw,
            child: box(
              padding: EdgeInsets.fromLTRB(70, 90, 70, 90),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (tag.isNotEmpty) ...[label(split ? 36 : 32), const SizedBox(height: 22), rule(110), const SizedBox(height: 36)],
                Flexible(child: fitted(pw - 140, split ? 64 : 58)),
              ]),
            ),
          ),
        ]);
      case TextLayout.card:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(90),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: w * 0.74, maxHeight: h * 0.8),
              child: box(
                radius: 30,
                outline: true,
                padding: const EdgeInsets.fromLTRB(70, 56, 70, 60),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (tag.isNotEmpty) ...[pill(28), const SizedBox(height: 30)],
                  Flexible(child: fitted(w * 0.74 - 140, 64, align: TextAlign.center, at: Alignment.center)),
                ]),
              ),
            ),
          ),
        );
      case TextLayout.banner:
        return Stack(children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: h * 0.3,
            child: box(
              padding: const EdgeInsets.fromLTRB(120, 40, 120, 40),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (tag.isNotEmpty) ...[label(28), const SizedBox(height: 14)],
                Flexible(child: fitted(w - 240, 60, align: TextAlign.center, at: Alignment.center)),
              ]),
            ),
          ),
        ]);
      case TextLayout.full:
        return const SizedBox.shrink();
    }
  }
}

/// A stable text for a small map (used in widget keys).
String jsonEncodeSafe(Map<String, dynamic> m) => m.entries.map((e) => '${e.key}=${e.value}').join('|');
