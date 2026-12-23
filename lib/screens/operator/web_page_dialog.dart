import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../controllers/presenter.dart';
import '../../core/cockpit.dart';
import '../../data/models.dart';
import '../../widgets/cockpit_widgets.dart';
import '../../widgets/web_page_layer.dart';
import 'feature_kit.dart';

/// Schedule ⋯ › Add a web page: a website, giving page or registration form shown live on the screens.
class WebPageDialog extends StatefulWidget {
  const WebPageDialog({super.key});

  static const color = Color(0xFF2F80ED);

  static Future<void> open(BuildContext context) => FeatureDialog.open(context, const WebPageDialog());

  @override
  State<WebPageDialog> createState() => _WebPageDialogState();
}

class _WebPageDialogState extends State<WebPageDialog> {
  final _url = TextEditingController();
  final _name = TextEditingController();
  double _zoom = 100;
  String _note = '';

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    super.dispose();
  }

  ScheduleItem? _item() {
    final url = WebSlide.normalise(_url.text);
    if (url == null) {
      setState(() => _note = 'Type a web address, like example.org/give');
      return null;
    }
    final slide = WebSlide(url, zoom: _zoom.round());
    final name = _name.text.trim().isEmpty ? slide.host : _name.text.trim();
    return ScheduleItem.web(name: name, url: slide.media);
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    const color = WebPageDialog.color;
    final url = WebSlide.normalise(_url.text);
    return FeatureDialog(
      icon: CupertinoIcons.globe,
      title: 'Web page',
      subtitle: 'A website, giving page or form on the screens',
      color: color,
      width: 620,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _url,
          autofocus: true,
          style: TextStyle(color: k.text, fontSize: 14),
          decoration: const InputDecoration(labelText: 'Web address', hintText: 'example.org/give'),
          onChanged: (_) => setState(() => _note = ''),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _name,
          style: TextStyle(color: k.text, fontSize: 13),
          decoration: InputDecoration(isDense: true, labelText: 'Name in the schedule', hintText: url == null ? 'Giving page' : WebSlide(url).host),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Text('Zoom', style: TextStyle(color: k.text, fontSize: 13)),
          Expanded(child: Slider(value: _zoom, min: 50, max: 250, divisions: 20, label: '${_zoom.round()}%', onChanged: (v) => setState(() => _zoom = v))),
          SizedBox(width: 48, child: Text('${_zoom.round()}%', style: TextStyle(color: k.muted, fontSize: 12))),
        ]),
        Text('Pages made for phones look small on a big screen: zoom them up so the back row can read them.',
            style: TextStyle(color: k.muted, fontSize: 12)),
        const SizedBox(height: 4),
        Text('The page opens on the output windows (it needs the internet there); the console shows a card. '
            'Pages that need a sign-in, or block being shown inside apps, may not open.',
            style: TextStyle(color: k.muted, fontSize: 12)),
        if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_note, style: TextStyle(color: k.amber, fontSize: 12.5))),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          CButton('Add to the schedule', icon: Icons.playlist_add_rounded, height: 34, color: k.green, onPressed: () {
            final item = _item();
            if (item == null) return;
            Presenter.to.addToSchedule(item);
            Navigator.of(context).maybePop();
          }),
          const SizedBox(width: 8),
          CButton('Live now', icon: Icons.play_arrow_rounded, height: 34, color: k.red, filled: true, onPressed: () {
            final item = _item();
            if (item == null) return;
            Presenter.to.goLive(item, 0);
            Navigator.of(context).maybePop();
          }),
        ]),
      ]),
    );
  }
}
