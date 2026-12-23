import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';
import '../../widgets/screen_message.dart';
import '../../widgets/slide_view.dart';

/// How messages on the main screen look: a scrolling ticker, a banner or an alert in the middle,
/// with a colour, a label, the speed and how long they stay; with a live preview and recent messages.
class MessageDialog extends StatefulWidget {
  const MessageDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const MessageDialog());

  @override
  State<MessageDialog> createState() => _MessageDialogState();
}

class _MessageDialogState extends State<MessageDialog> {
  final p = Presenter.to;
  late final _text = TextEditingController(text: p.screenMessage.value);
  int _previewId = 1;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _replay() => setState(() => _previewId++);

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: CLabel(t));
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.campaign_outlined, color: k.amber),
        const SizedBox(width: 10),
        Text('Messages on the screen', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 860,
        child: SingleChildScrollView(
          child: Obx(() {
            final words = _text.text.trim().isEmpty ? 'The owner of the black Toyota, ABC 123 XY, please come to the car park' : _text.text.trim();
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _text,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onSubmitted: (v) => p.showScreenMessage(v),
                decoration: const InputDecoration(labelText: 'Message', hintText: 'Parents of child number 12, please come to the children\'s church'),
              ),
              const SizedBox(height: 12),
              // Live preview: plays the entrance again with each change.
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SlideView(
                    state: p.liveState.copyWith(
                      screenMessage: words,
                      messageStyle: p.messageStyle.value,
                      messageColor: p.messageColor.value,
                      messageLabel: p.messageLabel.value,
                      messageSpeed: p.messageSpeed.value,
                      messageId: _previewId,
                    ),
                    playVideo: false,
                  ),
                ),
              ),
              Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: _replay, icon: const Icon(Icons.replay_rounded, size: 16), label: const Text('Play again'))),
              head('Look'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in ScreenMessages.styles.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: p.messageStyle.value == e.key,
                    onSelected: (_) {
                      p.setMessageLook(style: e.key);
                      _replay();
                    },
                  ),
              ]),
              head('Colour and label'),
              Row(children: [
                for (final e in ScreenMessages.colors.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Tooltip(
                      message: e.value.$2,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => p.setMessageLook(color: e.key),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: Color(e.value.$1),
                            shape: BoxShape.circle,
                            border: Border.all(color: p.messageColor.value == e.key ? k.text : k.line, width: p.messageColor.value == e.key ? 3 : 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 240,
                  child: TextFormField(
                    initialValue: p.messageLabel.value,
                    decoration: const InputDecoration(isDense: true, labelText: 'Label (empty = none)', hintText: 'Announcement · Parking · Notice'),
                    onChanged: (v) => p.setMessageLook(label: v),
                  ),
                ),
              ]),
              head('Speed and time'),
              Row(children: [
                Text('Scrolling', style: TextStyle(color: k.muted, fontSize: 12)),
                const SizedBox(width: 8),
                SegmentedButton<int>(
                  segments: const [ButtonSegment(value: 1, label: Text('Slow')), ButtonSegment(value: 2, label: Text('Normal')), ButtonSegment(value: 3, label: Text('Fast'))],
                  selected: {p.messageSpeed.value},
                  onSelectionChanged: (v) => p.setMessageLook(speed: v.first),
                ),
                const SizedBox(width: 24),
                Text('Stays', style: TextStyle(color: k.muted, fontSize: 12)),
                const SizedBox(width: 8),
                DropdownButton<int>(
                  value: p.messageSeconds.value,
                  dropdownColor: k.panel,
                  items: [
                    for (final s in const [0, 15, 30, 60, 120, 300])
                      DropdownMenuItem(value: s, child: Text(s == 0 ? 'until cleared' : (s < 60 ? '$s seconds' : '${s ~/ 60} minute${s == 60 ? '' : 's'}'), style: TextStyle(color: k.text))),
                  ],
                  onChanged: (v) => p.setMessageLook(seconds: v ?? 0),
                ),
              ]),
              if (p.recentMessages.isNotEmpty) ...[
                head('Recent'),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final m in p.recentMessages)
                    ActionChip(
                      label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: Text(m, overflow: TextOverflow.ellipsis)),
                      onPressed: () => setState(() => _text.text = m),
                    ),
                ]),
              ],
            ]);
          }),
        ),
      ),
      actions: [
        Obx(() => p.screenMessage.value.isEmpty ? const SizedBox.shrink() : TextButton(onPressed: p.clearScreenMessage, child: const Text('Clear from the screen'))),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        FilledButton.icon(
          onPressed: () => p.showScreenMessage(_text.text),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Show on the screen'),
        ),
      ],
    );
  }
}
