import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/file_chooser.dart';
import '../../services/media_store.dart';
import '../../services/screen_props.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/screen_props_layer.dart';
import '../../widgets/slide_view.dart';
import 'feature_kit.dart';
import 'projector_fit_dialog.dart';

/// Tools › Screens & overlays: the logo in the corner, the social line, the timer while words show,
/// and test patterns for lining up the projectors and TVs. The preview shows the main screen as it is now.
class ScreensDialog extends StatefulWidget {
  const ScreensDialog({super.key});

  static const color = Color(0xFF16A3C9);

  static Future<void> open(BuildContext context) async {
    if (!Presenter.to.may('screens.setup', 'setting up the screens')) return;
    await FeatureDialog.open(context, const ScreensDialog());
  }

  @override
  State<ScreensDialog> createState() => _ScreensDialogState();
}

class _ScreensDialogState extends State<ScreensDialog> {
  final s = ScreenProps.to;
  late final _social = TextEditingController(text: s.socialText.value);

  @override
  void dispose() {
    _social.dispose();
    super.dispose();
  }

  Future<void> _pickLogo() async {
    final p = Presenter.to;
    final k = Cockpit.of(context);
    final f = await showDialog<String>(
      context: context,
      builder: (d) {
        final pics = p.media.where((m) => !m.isVideo).toList();
        return AlertDialog(
          backgroundColor: k.panel,
          title: Text('Choose the logo', style: TextStyle(color: k.text)),
          content: SizedBox(
            width: 600,
            height: 380,
            child: pics.isEmpty
                ? Center(child: Text('Add the church logo to the media library (a PNG with a see-through background looks best).', textAlign: TextAlign.center, style: TextStyle(color: k.muted)))
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 140, mainAxisSpacing: 8, crossAxisSpacing: 8),
                    itemCount: pics.length,
                    itemBuilder: (_, i) => InkWell(
                      onTap: () => Navigator.pop(d, pics[i].file),
                      child: Container(
                        color: Colors.black26,
                        padding: const EdgeInsets.all(6),
                        child: Image.file(MediaStore.fileOf(pics[i].file), fit: BoxFit.contain, cacheWidth: 280, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                      ),
                    ),
                  ),
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('From this computer…'),
              onPressed: () async {
                final paths = await FileChooser.pickPaths(extensions: MediaStore.imageExtensions, prompt: 'Choose the church logo', multiple: false);
                if (paths.isEmpty) return;
                final added = await p.importMediaFiles(paths);
                if (added.isNotEmpty && d.mounted) Navigator.pop(d, added.first.file);
              },
            ),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          ],
        );
      },
    );
    if (f == null) return;
    s.bugImage.value = f;
    s.bugOn.value = true;
    s.changed();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: CLabel(t));
    Widget chips(Map<String, String> options, String value, ValueChanged<String> pick) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in options.entries)
            ChoiceChip(label: Text(e.value), selected: value == e.key, onSelected: (_) => pick(e.key)),
        ]);

    return FeatureDialog(
      icon: CupertinoIcons.rectangle_on_rectangle,
      title: 'Screens & overlays',
      subtitle: 'Logo in the corner, social line, the timer, and test patterns for the projectors',
      color: ScreensDialog.color,
      width: 820,
      child: Obx(() {
        p.version.value;
        final props = Presenter.snapshotExtras['props']?.call();
        return SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            // The main screen as it is now, with the overlays.
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(fit: StackFit.expand, children: [
                  SlideView(state: p.liveState, playVideo: false),
                  if (props is Map) ScreenPropsLayer(props: Map<String, dynamic>.from(props), hidden: p.black.value || p.logo.value),
                ]),
              ),
            ),
            head('Logo in the corner'),
            Row(children: [
              Switch(
                value: s.bugOn.value,
                onChanged: (v) {
                  if (v && s.bugImage.value.isEmpty) {
                    _pickLogo();
                    return;
                  }
                  s.bugOn.value = v;
                  s.changed();
                },
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(onPressed: _pickLogo, icon: const Icon(Icons.image_outlined, size: 18), label: Text(s.bugImage.value.isEmpty ? 'Choose the logo…' : 'Change the logo…')),
              const SizedBox(width: 12),
              Expanded(child: chips(ScreenProps.corners, s.bugCorner.value, (v) {
                s.bugCorner.value = v;
                s.changed();
              })),
            ]),
            Row(children: [
              SizedBox(width: 120, child: Text('Size', style: TextStyle(color: k.text, fontSize: 12))),
              Expanded(
                child: Slider(
                  value: s.bugSize.value,
                  min: 0.04,
                  max: 0.25,
                  onChanged: (v) => s.bugSize.value = v,
                  onChangeEnd: (_) => s.changed(),
                ),
              ),
            ]),
            Row(children: [
              SizedBox(width: 120, child: Text('See-through', style: TextStyle(color: k.text, fontSize: 12))),
              Expanded(
                child: Slider(
                  value: 1 - s.bugOpacity.value,
                  min: 0,
                  max: 0.9,
                  onChanged: (v) => s.bugOpacity.value = 1 - v,
                  onChangeEnd: (_) => s.changed(),
                ),
              ),
            ]),
            head('Social line'),
            Row(children: [
              Switch(
                value: s.socialOn.value,
                onChanged: (v) {
                  s.socialOn.value = v;
                  s.changed();
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _social,
                  decoration: const InputDecoration(isDense: true, hintText: '@expressionchurch · Facebook · YouTube · Instagram'),
                  onChanged: (v) => s.socialText.value = v,
                  onSubmitted: (_) => s.changed(),
                  onTapOutside: (_) => s.changed(),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: chips(ScreenProps.corners, s.socialCorner.value, (v) {
                s.socialCorner.value = v;
                s.changed();
              })),
              chips(const {'0': 'Dark', '1': 'Colourful', '2': 'Words only'}, '${s.socialStyle.value}', (v) {
                s.socialStyle.value = int.parse(v);
                s.changed();
              }),
            ]),
            head('Timer while words show'),
            chips(const {'corner': 'Small in the corner', 'hide': 'Out of the way until the words are cleared'}, s.timerWithWords.value, (v) {
              s.timerWithWords.value = v;
              s.changed();
            }),
            head('Projector fit'),
            Row(children: [
              Expanded(
                child: Text('Corner pin for a projector that is off to one side, soft edges where two projectors overlap, and flip for rear or ceiling projectors.',
                    style: TextStyle(color: k.muted, fontSize: 12)),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: () => ProjectorFitDialog.open(context),
                icon: const Icon(Icons.crop_free_rounded, size: 18),
                label: const Text('Projector fit…'),
              ),
            ]),
            head('Test pattern'),
            Text('To line up projectors and TVs before the service. It goes off by itself when SoleXpro restarts.',
                style: TextStyle(color: k.muted, fontSize: 12)),
            const SizedBox(height: 8),
            chips(const {'': 'Off', 'main': 'Audience screen', 'stage': 'Stage display', 'both': 'Both'}, s.testOn.value, (v) => s.setTest(v)),
            const SizedBox(height: 8),
            chips(ScreenProps.testKinds, s.testKind.value, (v) => s.setTest(s.testOn.value, kind: v)),
            if (s.testOn.value.isNotEmpty) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 140,
                child: AspectRatio(aspectRatio: 16 / 9, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: ScreenTestPattern(kind: s.testKind.value))),
              ),
            ],
            const SizedBox(height: 8),
          ]),
        );
      }),
    );
  }
}
