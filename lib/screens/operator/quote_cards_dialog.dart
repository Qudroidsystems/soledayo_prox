import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/cockpit.dart';
import '../../core/os_open.dart';
import '../../services/card_painter.dart';
import '../../services/quote_cards.dart';
import '../../widgets/cockpit_widgets.dart';
import 'feature_kit.dart';

/// Tools › Quote cards: a line from today's sermon as a picture for social media, or for the screens.
class QuoteCardsDialog extends StatefulWidget {
  const QuoteCardsDialog({super.key, this.text = ''});

  final String text;

  static const color = Color(0xFFE85D9E);

  static Future<void> open(BuildContext context, {String text = ''}) => FeatureDialog.open(context, QuoteCardsDialog(text: text));

  @override
  State<QuoteCardsDialog> createState() => _QuoteCardsDialogState();
}

class _QuoteCardsDialogState extends State<QuoteCardsDialog> {
  late final _quote = TextEditingController(text: widget.text);
  late final _by = TextEditingController(text: QuoteCards.attribution);
  late final List<String> _ideas = QuoteCards.suggestions();
  QuoteFormat _format = QuoteFormat.square;
  int _scheme = 0;
  Uint8List? _preview;
  String _note = '';
  int _draw = 0;

  @override
  void initState() {
    super.initState();
    if (_quote.text.isEmpty && _ideas.isNotEmpty) _quote.text = _ideas.first;
    _redraw();
  }

  @override
  void dispose() {
    _quote.dispose();
    _by.dispose();
    super.dispose();
  }

  Future<void> _redraw() async {
    final n = ++_draw;
    if (_quote.text.trim().isEmpty) {
      setState(() => _preview = null);
      return;
    }
    final png = await QuoteCards.render(_quote.text, format: _format, scheme: _scheme, by: _by.text);
    if (mounted && n == _draw) setState(() => _preview = png);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const color = QuoteCardsDialog.color;
    return FeatureDialog(
      icon: CupertinoIcons.quote_bubble_fill,
      title: 'Quote cards',
      subtitle: 'A line from the sermon as a picture to share',
      color: color,
      width: 900,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 5,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _quote,
              maxLines: 4,
              minLines: 3,
              style: TextStyle(color: k.text, fontSize: 14),
              decoration: const InputDecoration(labelText: 'The quote'),
              onChanged: (_) => _redraw(),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _by,
              style: TextStyle(color: k.text, fontSize: 13),
              decoration: const InputDecoration(isDense: true, labelText: 'Under the quote', hintText: 'Pastor Ade · The Expression Church'),
              onChanged: (v) {
                QuoteCards.attribution = v;
                _redraw();
              },
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final f in QuoteFormat.values)
                ChoiceChip(
                  label: Text(f.label),
                  selected: _format == f,
                  onSelected: (_) {
                    setState(() => _format = f);
                    _redraw();
                  },
                ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < CardScheme.all.length; i++)
                Tooltip(
                  message: CardScheme.all[i].name,
                  child: InkWell(
                    onTap: () {
                      setState(() => _scheme = i);
                      _redraw();
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [CardScheme.all[i].from, CardScheme.all[i].to]),
                        border: Border.all(color: _scheme == i ? Colors.white : Colors.transparent, width: 2),
                      ),
                    ),
                  ),
                ),
            ]),
            FSection('From today’s sermon', color: color),
            if (_ideas.isEmpty)
              Text('Lines from the live transcript show here once the sermon has been transcribed (Live transcript panel). '
                  'You can also right-click any transcript line › Make a quote card.',
                  style: TextStyle(color: k.muted, fontSize: 12))
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView(shrinkWrap: true, children: [
                  for (final idea in _ideas)
                    InkWell(
                      onTap: () {
                        _quote.text = idea;
                        _redraw();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Icon(Icons.format_quote_rounded, size: 16, color: _quote.text == idea ? color : k.muted),
                          const SizedBox(width: 6),
                          Expanded(child: Text(idea, style: TextStyle(color: _quote.text == idea ? k.text : k.muted, fontSize: 12.5))),
                        ]),
                      ),
                    ),
                ]),
              ),
          ]),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 4,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: AspectRatio(
                aspectRatio: _format.w / _format.h,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _preview == null ? ColoredBox(color: k.chip) : Image.memory(_preview!, fit: BoxFit.contain, gaplessPlayback: true),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              CButton('Save picture', icon: CupertinoIcons.arrow_down_doc, height: 32, color: color, filled: true, onPressed: _preview == null
                  ? null
                  : () async {
                      final path = await QuoteCards.savePicture(_preview!, _quote.text, _format);
                      if (!mounted) return;
                      setState(() => _note = 'Saved in Pictures › SoleXpro › Quotes');
                      await OsOpen.revealFile(path);
                    }),
              CButton('Show on the screens', icon: CupertinoIcons.tv, height: 32, color: color, onPressed: _quote.text.trim().isEmpty
                  ? null
                  : () async {
                      await QuoteCards.showLive(_quote.text, scheme: _scheme, by: _by.text);
                      if (mounted) setState(() => _note = 'On the screens (16:9).');
                    }),
              CButton('Copy text', icon: CupertinoIcons.doc_on_doc, height: 32, color: k.muted, onPressed: () {
                Clipboard.setData(ClipboardData(text: '“${_quote.text.trim()}”${_by.text.trim().isEmpty ? '' : '\n— ${_by.text.trim()}'}'));
                setState(() => _note = 'Text copied, for the caption.');
              }),
            ]),
            if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_note, style: TextStyle(color: k.muted, fontSize: 12))),
          ]),
        ),
      ]),
    );
  }
}
