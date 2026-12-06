import 'dart:io';

import 'package:flutter/material.dart';

import '../core/fonts.dart';
import '../data/backgrounds.dart';
import '../data/models.dart';
import '../data/slide_theme.dart';
import '../services/media_store.dart';
import '../services/video_tools.dart';
import 'brand.dart';
import 'countdown_text.dart';
import 'motion.dart';
import 'video_layer.dart';

/// Draws one slide exactly as the congregation sees it, in three layers:
///   1. background — the theme's gradient / colour / picture / video, or the operator's chosen background
///   2. media — a picture or video filling the slide (imported PowerPoint pages, media items)
///   3. words — styled by the theme (font, size, colour, position, capitals, shadow, band)
///
/// The words are laid out on a 1920×1080 page and scaled to the space available, so thumbnails,
/// the preview / live panes and the projector all match. Long text shrinks to fit.
class SlideView extends StatelessWidget {
  const SlideView({super.key, required this.state, this.animate = true, this.rounded = 0, this.thumbnail = false, this.playVideo = false, this.forceMute = false, this.onVideoDuration});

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
    Widget switcher(Widget child) => AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (c, a) => Motion.slide(s.transition, c, a),
          layoutBuilder: Motion.stack,
          child: child,
        );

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
      words = const Center(key: ValueKey('logo'), child: FittedBox(child: Padding(padding: EdgeInsets.all(40), child: Wordmark(size: 90, onDark: true))));
    } else if (s.text.trim().isEmpty) {
      words = const SizedBox.shrink(key: ValueKey('empty'));
    } else {
      words = FittedBox(
        key: ValueKey('t${s.text}|${_themeKey(s.theme)}'),
        fit: BoxFit.contain,
        child: SizedBox(width: 1920, height: 1080, child: _page(s, theme)),
      );
    }

    final hideWords = !s.black && !s.logo && s.clearText;
    final mediaBg = _backgroundIsMedia(s, theme);
    final body = Stack(fit: StackFit.expand, children: [
      bgLayer,
      if (mediaBg && theme.dim > 0 && !s.black && s.text.trim().isNotEmpty && !hideWords)
        ColoredBox(color: Colors.black.withValues(alpha: theme.dim)),
      AnimatedOpacity(duration: duration, opacity: hideWords && s.hasMedia ? 0 : 1, child: animate ? switcher(mediaLayer) : mediaLayer),
      AnimatedOpacity(duration: duration, opacity: hideWords ? 0 : 1, child: animate ? switcher(words) : words),
      if (s.timerOnMain && s.hasTimer && !s.black && !thumbnail) _timer(s, big: hideWords || (s.text.trim().isEmpty && !s.hasMedia)),
    ]);
    // Its own layer: a slide changing does not make the rest of the window repaint.
    return RepaintBoundary(child: rounded > 0 ? ClipRRect(borderRadius: BorderRadius.circular(rounded), child: body) : ClipRect(child: body));
  }

  /// The same theme always gives the same key (a new map each time must not restart the fade).
  static int _themeKey(Map<String, dynamic> t) => Object.hashAll(t.entries.map((e) => '${e.key}=${e.value}'));

  /// The countdown on the main screen: large in the middle when nothing else shows
  /// ("Service starts in 4:59"), otherwise small in the corner.
  Widget _timer(LiveState s, {required bool big}) => FittedBox(
        fit: BoxFit.contain,
        child: SizedBox(
          width: 1920,
          height: 1080,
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
      s.bgMedia.isNotEmpty || t.bgKind == BackgroundKind.image || t.bgKind == BackgroundKind.video;

  Widget _background(LiveState s, SlideTheme t) {
    if (s.black || s.clearBackground) return const ColoredBox(key: ValueKey('bg-black'), color: Colors.black);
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
      case BackgroundKind.preset:
        final p = SlideBackgrounds.at(t.bgPreset);
        return DecoratedBox(key: ValueKey('bg-p${t.bgPreset}'), decoration: BoxDecoration(gradient: p.gradient));
    }
  }

  /// A picture or video from the media folder.
  Widget _media(String rel, String type, {required BoxFit fit, required bool foreground}) {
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

  Widget _page(LiveState s, SlideTheme t) {
    final scripture = s.kind == 'scripture';
    final lower = t.align == ThemeAlign.lowerThird;
    final left = t.align == ThemeAlign.left;
    final text = t.uppercase ? s.text.toUpperCase() : s.text;
    final baseSize = (lower ? 64.0 : (scripture ? 72.0 : 84.0)) * t.size;
    final color = Color(t.color);
    final style = AppFonts.style(
      t.font,
      TextStyle(
        color: color,
        fontSize: baseSize,
        height: 1.38,
        fontWeight: t.bold ? FontWeight.w700 : FontWeight.w500,
        shadows: t.shadow ? const [Shadow(color: Color(0x8C000000), blurRadius: 18, offset: Offset(0, 4))] : null,
      ),
    );

    Widget block = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: lower ? 1760 : 1660),
      child: Text(text, textAlign: left ? TextAlign.left : TextAlign.center, style: style),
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
    final padding = lower ? const EdgeInsets.fromLTRB(80, 0, 80, 70) : const EdgeInsets.fromLTRB(130, 90, 130, 130);
    final showFooter = t.footer && s.footer.isNotEmpty && !lower;

    return Stack(children: [
      Positioned.fill(
        top: lower ? 1080 * 0.62 : 0,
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
                color: scripture ? const Color(0xFFFFC14D) : color.withValues(alpha: 0.7),
                fontSize: scripture ? 40 : 30,
                fontWeight: FontWeight.w600,
                shadows: t.shadow ? const [Shadow(color: Color(0x8C000000), blurRadius: 10)] : null,
              ),
            ),
          ),
        ),
    ]);
  }
}
