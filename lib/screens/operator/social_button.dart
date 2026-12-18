import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../services/social_link.dart';
import '../../widgets/animated_menu.dart';
import 'studio_panels.dart';

/// Beside the live controls: send to SoleXpro Social (what is on the screens, or the last thing the
/// preacher said), and whether graphics from Social join the announcements loop.
class SocialButton extends StatelessWidget {
  const SocialButton({super.key});

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final s = SocialLink.to;
    return Obx(() {
      final n = s.connected.value;
      return Builder(
        builder: (anchor) => StudioChip(
          label: n == 0 ? 'Social' : 'Social · $n',
          icon: Icons.ios_share_rounded,
          selected: n > 0,
          tooltip: n == 0
              ? 'SoleXpro Social is not connected (in Social: Moments › connect, with this laptop\'s PIN)'
              : 'Send what is on the screens to SoleXpro Social, to make a graphic',
          onTap: () => showAnimatedMenu<int>(
            anchor: anchor,
            width: 310,
            builder: (context, close) {
              var i = 0;
              void done(String m) {
                close(0);
                ScaffoldMessenger.maybeOf(anchor)?.showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
              }

              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                MenuHeading(n == 0 ? 'SoleXpro Social · not connected' : 'SoleXpro Social · $n connected'),
                MenuItemRow(
                  index: i++,
                  title: 'Send what is live',
                  subtitle: 'The verse, song lines or words on the screens',
                  leading: Icon(Icons.slideshow_rounded, size: 16, color: k.brand),
                  onTap: () => done(s.sendLive()),
                ),
                MenuItemRow(
                  index: i++,
                  title: 'Send the last thing the preacher said',
                  subtitle: s.currentSpeaker.isEmpty ? 'As a quote' : 'As a quote by ${s.currentSpeaker}',
                  leading: Icon(Icons.format_quote_rounded, size: 16, color: k.brand),
                  onTap: () => done(s.sendLastWords()),
                ),
                MenuItemRow(
                  index: i++,
                  title: 'Graphics from Social join the announcements loop',
                  subtitle: 'For a week, full screen, with the loop\'s transition',
                  checked: s.toLoop.value,
                  onTap: () {
                    s.setToLoop(!s.toLoop.value);
                    close(1);
                  },
                ),
                const SizedBox(height: 4),
              ]);
            },
          ),
        ),
      );
    });
  }
}
