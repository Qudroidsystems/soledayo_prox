import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../services/emphasis.dart';
import '../../services/read_along.dart';
import '../../services/verse_listener.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/motion.dart';

/// Bold or underline words on the screens: tap the first and last word of the live slide (or type
/// them), then Bold, Underline or both. The marks stay until another item goes live.
class MarkWordsDialog extends StatefulWidget {
  const MarkWordsDialog({super.key});

  static Future<void> open(BuildContext context) => showSmoothDialog<void>(context: context, builder: (_) => const MarkWordsDialog());

  @override
  State<MarkWordsDialog> createState() => _MarkWordsDialogState();
}

class _MarkWordsDialogState extends State<MarkWordsDialog> {
  final _typed = TextEditingController();
  int? _from, _to;
  String _note = '';

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _tap(int i) => setState(() {
        if (_from == null || _to != null) {
          _from = i;
          _to = null;
        } else {
          _to = i;
          if (_to! < _from!) {
            final a = _from;
            _from = _to;
            _to = a;
          }
        }
      });

  void _apply(String style, String text) {
    final e = Emphasis.to;
    if (_typed.text.trim().isNotEmpty) {
      final done = e.mark(_typed.text, style, text);
      setState(() => _note = done == null ? 'Those words are not on the live slide' : '“$done” · ${Emphasis.styles[style]}');
      if (done != null) _typed.clear();
      return;
    }
    if (_from == null) {
      setState(() => _note = 'Tap a word, or the first and last word of a phrase');
      return;
    }
    e.markWords(text, _from!, _to ?? _from!, style);
    setState(() {
      _note = '';
      _from = _to = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    final p = Presenter.to;
    final e = Emphasis.to;
    return AlertDialog(
      backgroundColor: k.panel,
      title: Row(children: [
        Icon(Icons.format_bold_rounded, color: k.brand),
        const SizedBox(width: 10),
        Text('Bold or underline words', style: TextStyle(color: k.text)),
      ]),
      content: SizedBox(
        width: 620,
        child: Obx(() {
          p.version.value;
          final text = p.currentSlide?.text ?? '';
          final words = ReadAlong.tokens(text);
          final styles = Emphasis.wordStyles(text, e.marks);
          final lo = _from, hi = _to ?? _from;
          return SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(words.isEmpty ? 'Nothing with words is live. Put a verse or song on the screens first.' : 'Tap a word, or the first and last word of a phrase, on the live slide:',
                  style: TextStyle(color: k.muted, fontSize: 12.5)),
              const SizedBox(height: 10),
              if (words.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(maxHeight: 260),
                  decoration: BoxDecoration(color: k.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: k.edge)),
                  child: SingleChildScrollView(
                    child: Wrap(spacing: 3, runSpacing: 4, children: [
                      for (var i = 0; i < words.length; i++)
                        _Word(
                          word: words[i],
                          selected: lo != null && i >= lo && i <= hi!,
                          style: styles[i],
                          onTap: () => _tap(i),
                        ),
                    ]),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _typed,
                decoration: const InputDecoration(labelText: 'Or type the words', hintText: 'love one another', isDense: true),
                onSubmitted: (_) => _apply('b', text),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: CButton('Bold', icon: Icons.format_bold_rounded, height: 36, color: k.brand, onPressed: () => _apply('b', text))),
                const SizedBox(width: 8),
                Expanded(child: CButton('Underline', icon: Icons.format_underlined_rounded, height: 36, color: k.brand, onPressed: () => _apply('u', text))),
                const SizedBox(width: 8),
                Expanded(child: CButton('Both', icon: Icons.text_format_rounded, height: 36, color: k.accent, filled: true, onPressed: () => _apply('bu', text))),
              ]),
              if (_note.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_note, style: TextStyle(color: k.amber, fontSize: 12)),
              ],
              const SizedBox(height: 14),
              Row(children: [
                Text('On the screens', style: TextStyle(color: k.text, fontWeight: FontWeight.w700, fontSize: 13)),
                const Spacer(),
                if (e.marks.isNotEmpty) TextButton(onPressed: e.clear, child: const Text('Clear all')),
              ]),
              if (e.marks.isEmpty) Text('No words marked', style: TextStyle(color: k.muted, fontSize: 12)),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in e.marks)
                  InputChip(
                    label: Text(Emphasis.phraseOf(m),
                        style: TextStyle(
                          color: k.text,
                          fontWeight: Emphasis.styleOf(m).contains('b') ? FontWeight.w800 : FontWeight.w400,
                          decoration: Emphasis.styleOf(m).contains('u') ? TextDecoration.underline : null,
                        )),
                    onDeleted: () => e.remove(m),
                  ),
              ]),
              if (Get.isRegistered<VerseListener>()) ...[
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: VerseListener.to.voiceMarks.value,
                  onChanged: VerseListener.to.setVoiceMarks,
                  title: Text('By voice while transcribing', style: TextStyle(color: k.text, fontSize: 13)),
                  subtitle: Text('“Underline the word grace” · “Make love one another bold” · “Bold and underline faith” · “Clear the underlines”',
                      style: TextStyle(color: k.muted, fontSize: 11.5)),
                ),
              ],
            ]),
          );
        }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}

class _Word extends StatelessWidget {
  const _Word({required this.word, required this.selected, required this.style, required this.onTap});

  final String word;
  final bool selected;
  final String? style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(color: selected ? k.brand.withValues(alpha: 0.28) : Colors.transparent, borderRadius: BorderRadius.circular(5)),
          child: Text(word,
              style: TextStyle(
                color: k.text,
                fontSize: 15,
                fontWeight: (style ?? '').contains('b') ? FontWeight.w800 : FontWeight.w400,
                decoration: (style ?? '').contains('u') ? TextDecoration.underline : null,
                decorationColor: k.accent,
                decorationThickness: 2,
              )),
        ),
      ),
    );
  }
}
