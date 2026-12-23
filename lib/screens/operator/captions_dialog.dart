import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/live_captions.dart';
import '../../services/verse_listener.dart';
import '../../widgets/caption_bar.dart';
import '../../widgets/cockpit_widgets.dart';
import 'feature_kit.dart';

/// The laptop's address for a page on the church network ("http://192.168.1.20:4646/follow").
String hubUrl(String path) {
  final p = Presenter.to;
  final host = p.addresses.isEmpty ? 'localhost' : p.addresses.first;
  return 'http://$host:${p.hubPort}$path';
}

/// Live captions and translation: subtitles of the sermon on the main screen, a captions page for the
/// livestream, and translations for phones following along.
class CaptionsDialog extends StatelessWidget {
  const CaptionsDialog({super.key});

  static const color = Color(0xFF22C3A6);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const CaptionsDialog());

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final c = LiveCaptions.to;
    final l = VerseListener.to;
    return FeatureDialog(
      icon: CupertinoIcons.captions_bubble_fill,
      title: 'Live captions and translation',
      subtitle: 'What the preacher says, as subtitles on the screens and translated on phones',
      color: color,
      width: 680,
      child: Obx(() {
        final listening = l.listening.value;
        c.lines.length;
        c.partial.value;
        return SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            // Preview: the caption as the main screen draws it.
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(colors: [Color(0xFF1B2A4A), Color(0xFF2B2550), Color(0xFF3A2350)], begin: Alignment.topLeft, end: Alignment.bottomRight),
                  ),
                  child: Stack(fit: StackFit.expand, children: [
                    if (c.mainText.isEmpty)
                      Center(
                        child: Text(listening ? 'Listening… captions appear as the preacher speaks' : 'Start listening to see captions',
                            style: const TextStyle(color: Colors.white54, fontSize: 13)),
                      ),
                    CaptionBar(cap: {...c.state(), 'on': true}, preview: true),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: listening
                    ? Annunciator('Listening · ${switch (l.engine.value) { 'deepgram' => 'Deepgram', 'whisper' => 'Whisper', _ => 'this computer' }}', color: k.green)
                    : CButton('Start listening', icon: CupertinoIcons.mic_fill, color: color, filled: true, height: 38, onPressed: l.start),
              ),
              const SizedBox(width: 8),
              CButton('Clear', icon: CupertinoIcons.clear, height: 38, onPressed: c.clear),
            ]),
            FSection('Main screen', color: color),
            FSwitch('Show captions on the main screen', 'Subtitles over whatever is on the screen', c.onMain.value, c.setOnMain, color: color),
            FChoice<String>(label: 'Position', options: const [('bottom', 'Bottom'), ('top', 'Top')], value: c.position.value, onChanged: c.setPosition, color: color),
            FChoice<String>(
                label: 'Look',
                options: const [('band', 'Dark band'), ('brand', 'Colour bar'), ('outline', 'Words only')],
                value: c.look.value,
                onChanged: c.setLook,
                color: color),
            Row(children: [
              SizedBox(width: 130, child: Text('Size', style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 13))),
              Expanded(child: Slider(value: c.size.value.clamp(0.6, 1.8), min: 0.6, max: 1.8, divisions: 12, activeColor: color, onChanged: c.setSize)),
              Text('${(c.size.value * 100).round()}%', style: TextStyle(color: k.muted, fontSize: 12)),
            ]),
            FChoice<String>(
                label: 'Language',
                options: [('', 'As spoken'), for (final x in c.languages) (x, x)],
                value: c.mainLanguage.value,
                onChanged: c.setMainLanguage,
                color: color),
            FSection('Translations for phones and the livestream', color: k.accent, trailing: Text('${c.languages.length} of ${LiveCaptions.maxLanguages}', style: TextStyle(color: k.muted, fontSize: 11))),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final lang in LiveCaptions.choices)
                SoftChip(
                  label: lang,
                  selected: c.languages.contains(lang),
                  color: k.accent,
                  onTap: c.languages.contains(lang) || c.languages.length < LiveCaptions.maxLanguages ? () => c.toggleLanguage(lang) : null,
                ),
            ]),
            const SizedBox(height: 6),
            if (!c.canTranslate)
              Text('Translations use the AI help on your church server: sign in under Settings › Account. Captions in the spoken language work without it.',
                  style: TextStyle(color: k.amber, fontSize: 12))
            else if (c.translateError.value.isNotEmpty)
              Text(c.translateError.value, style: TextStyle(color: k.red, fontSize: 12))
            else if (c.languages.isNotEmpty)
              Text('Each sentence is translated a few seconds after it is said.', style: TextStyle(color: k.muted, fontSize: 12)),
            FSection('Pages on the church network', color: k.brand),
            LinkRow('Captions for OBS / vMix (see-through)', hubUrl('/captions'), color: color, hint: 'Add ?bg=green for a green screen, ?top for the top'),
            for (final lang in c.languages) LinkRow('Captions in $lang', hubUrl('/captions?lang=${Uri.encodeComponent(lang)}'), color: k.accent),
            LinkRow('Follow along on phones (with translations)', hubUrl('/follow'), color: k.brand),
            FSection('Said so far', color: k.muted),
            Container(
              height: 140,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: k.chip, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.edge)),
              child: c.lines.isEmpty
                  ? Center(child: Text('Nothing yet', style: TextStyle(color: k.muted)))
                  : ListView(reverse: true, children: [
                      for (final line in c.lines.reversed.take(20))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(line.text, style: TextStyle(color: k.text, fontSize: 12.5)),
                            for (final e in line.tr.entries)
                              Text('${e.key}: ${e.value}', style: TextStyle(color: k.accent, fontSize: 12)),
                          ]),
                        ),
                    ]),
            ),
          ]),
        );
      }),
    );
  }
}
