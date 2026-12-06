import 'package:flutter/material.dart';

import '../core/fonts.dart';
import '../data/backgrounds.dart';
import '../data/models.dart';
import 'brand.dart';

/// Draws one slide exactly as the congregation sees it.
///
/// The words are laid out on a 1920×1080 page and scaled to whatever size is available, so the
/// thumbnail, the preview / live panes and the projector all look the same. Long text shrinks to fit.
class SlideView extends StatelessWidget {
  const SlideView({super.key, required this.state, this.animate = true, this.rounded = 0});

  final LiveState state;

  /// Cross-fade between slides (off for thumbnails).
  final bool animate;
  final double rounded;

  /// A LiveState for drawing [slide] on its own (thumbnails, preview).
  static LiveState stateFor(SlideData? slide, {required int background, required String font, bool showFooter = true, bool scripture = false}) =>
      LiveState(
        text: slide?.text ?? '',
        footer: slide?.footer ?? '',
        group: slide?.group ?? '',
        background: background,
        font: font,
        showFooter: showFooter,
        kind: scripture ? 'scripture' : 'song',
      );

  @override
  Widget build(BuildContext context) {
    final s = state;
    final bg = SlideBackgrounds.at(s.background);
    final plainBlack = s.black || s.clearBackground;
    final duration = animate ? const Duration(milliseconds: 350) : Duration.zero;

    Widget content;
    if (s.black) {
      content = const SizedBox.shrink(key: ValueKey('black'));
    } else if (s.logo) {
      content = const Center(key: ValueKey('logo'), child: FittedBox(child: Padding(padding: EdgeInsets.all(40), child: Wordmark(size: 90, onDark: true))));
    } else {
      content = FittedBox(
        key: ValueKey('t${s.text}|${s.kind}|${s.font}'),
        fit: BoxFit.contain,
        child: SizedBox(width: 1920, height: 1080, child: _page(s)),
      );
    }

    final body = Stack(fit: StackFit.expand, children: [
      AnimatedContainer(
        duration: duration,
        decoration: BoxDecoration(gradient: plainBlack ? null : bg.gradient, color: plainBlack ? Colors.black : null),
      ),
      AnimatedOpacity(
        duration: duration,
        opacity: !s.black && !s.logo && s.clearText ? 0 : 1,
        child: animate ? AnimatedSwitcher(duration: duration, child: content) : content,
      ),
    ]);
    return rounded > 0 ? ClipRRect(borderRadius: BorderRadius.circular(rounded), child: body) : ClipRect(child: body);
  }

  Widget _page(LiveState s) {
    final scripture = s.kind == 'scripture';
    final style = AppFonts.style(
      s.font,
      TextStyle(
        color: Colors.white,
        fontSize: scripture ? 68 : 84,
        height: 1.42,
        fontWeight: scripture ? FontWeight.w500 : FontWeight.w700,
        shadows: const [Shadow(color: Color(0x8C000000), blurRadius: 18, offset: Offset(0, 4))],
      ),
    );
    return Stack(children: [
      Positioned.fill(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(130, 90, 130, 130),
          child: Align(
            alignment: scripture ? Alignment.centerLeft : Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: scripture ? Alignment.centerLeft : Alignment.center,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1660),
                child: Text(s.text, textAlign: scripture ? TextAlign.left : TextAlign.center, style: style),
              ),
            ),
          ),
        ),
      ),
      if (s.showFooter && s.footer.isNotEmpty)
        Positioned(
          left: 60,
          right: 60,
          bottom: 40,
          child: Text(
            s.footer,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: scripture ? TextAlign.left : TextAlign.left,
            style: AppFonts.style(
              s.font,
              TextStyle(
                color: scripture ? const Color(0xFFFFC14D) : const Color(0xB3FFFFFF),
                fontSize: scripture ? 40 : 30,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
    ]);
  }
}
