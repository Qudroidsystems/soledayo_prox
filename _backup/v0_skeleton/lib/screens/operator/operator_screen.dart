import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/cockpit.dart';
import '../../core/config.dart';
import '../../core/fonts.dart';
import '../../core/storage.dart';
import '../../services/output_service.dart';
import '../../widgets/brand.dart';
import '../../widgets/cockpit_widgets.dart';

/// The operator's console: library (songs, Bible, media) · schedule · preview · live.
/// This is the starting frame; each pane gets its real content in the next phases.
class OperatorScreen extends StatefulWidget {
  const OperatorScreen({super.key});

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen> {
  String _libraryTab = 'Songs';
  Worker? _notices;

  @override
  void initState() {
    super.initState();
    _notices = ever<String?>(OutputService.to.notice, (m) {
      if (m == null || !mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));
    });
  }

  @override
  void dispose() {
    _notices?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = Cockpit.of(context);
    return Scaffold(
      backgroundColor: k.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _topBar(k),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 300, child: _library(k)),
                const SizedBox(width: 12),
                SizedBox(width: 280, child: _schedule(k)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: _screenPane(k, 'Preview', 'Select a slide to preview it here', k.cyan)),
                    Expanded(child: _screenPane(k, 'Live', 'What the congregation sees', k.red)),
                  ]),
                ),
              ]),
            ),
            const Padding(padding: EdgeInsets.only(top: 4), child: Center(child: BrandFooter())),
          ]),
        ),
      ),
    );
  }

  Widget _topBar(Cockpit k) {
    final out = OutputService.to;
    return CPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        const Wordmark(size: 14),
        const SizedBox(width: 20),
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const CLabel('Service'),
          Text('Sunday Service', style: TextStyle(color: k.text, fontWeight: FontWeight.w600, fontSize: 14)),
        ]),
        const Spacer(),
        Obx(() {
          final s = out.status.value;
          final sec = out.secondary;
          return switch (s) {
            OutputStatus.running => Annunciator('Output · ${sec?.name ?? 'on'}', color: k.green),
            OutputStatus.starting => Annunciator('Output starting', color: k.amber, blink: true),
            OutputStatus.failed => Annunciator('Output failed', color: k.red, blink: true),
            OutputStatus.off => sec != null
                ? Annunciator('Screen 2 · ${sec.name}', color: k.cyan)
                : Annunciator('No second screen', color: k.muted, dim: true),
          };
        }),
        const SizedBox(width: 10),
        Obx(() => out.status.value == OutputStatus.off || out.status.value == OutputStatus.failed
            ? CButton('Show output', icon: Icons.connected_tv_rounded, color: k.amber, filled: true, onPressed: () => out.openOutput())
            : CButton('Close output', icon: Icons.desktop_access_disabled_rounded, onPressed: out.closeOutput)),
        const SizedBox(width: 6),
        PopupMenuButton<String>(
          tooltip: 'Theme',
          icon: Icon(Icons.palette_outlined, color: k.text),
          color: k.panel,
          onSelected: (name) {
            Store.setThemeName(name);
            Get.changeTheme(Cockpit.themeNamed(name));
          },
          itemBuilder: (_) => [
            for (final e in Cockpit.themeNames.entries)
              PopupMenuItem(
                value: e.key,
                child: Row(children: [
                  Expanded(child: Text(e.value, style: TextStyle(color: k.text))),
                  if (Store.themeName == e.key) Icon(Icons.check_rounded, size: 18, color: k.green),
                ]),
              ),
          ],
        ),
      ]),
    );
  }

  Widget _library(Cockpit k) {
    const tabs = {'Songs': Icons.music_note_outlined, 'Bible': Icons.menu_book_outlined, 'Media': Icons.perm_media_outlined, 'Slides': Icons.slideshow_outlined};
    return CPanel(
      title: 'Library',
      child: Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in tabs.entries)
              CButton(t.key, icon: t.value, height: 36, color: _libraryTab == t.key ? k.amber : null, onPressed: () => setState(() => _libraryTab = t.key)),
          ]),
          const SizedBox(height: 10),
          TextField(
            style: TextStyle(color: k.text),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              hintText: _libraryTab == 'Bible' ? 'e.g. John 3:16' : 'Search $_libraryTab',
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Center(
              child: Text('$_libraryTab library — Phase 1', textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _schedule(Cockpit k) => CPanel(
        title: 'Service schedule',
        child: Expanded(
          child: Center(
            child: Text('Drag songs, scriptures and media here — Phase 1', textAlign: TextAlign.center, style: TextStyle(color: k.muted)),
          ),
        ),
      );

  Widget _screenPane(Cockpit k, String title, String hint, Color accent) => CPanel(
        title: title,
        trailing: CTag(title.toUpperCase(), color: accent),
        child: Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8), border: Border.all(color: k.line)),
                alignment: Alignment.center,
                child: Text(hint, style: AppFonts.label(Colors.white54, size: 14)),
              ),
            ),
          ),
        ),
      );
}

/// Shown on the projector by the output window until live slides arrive (next phase).
class OutputPlaceholder extends StatelessWidget {
  const OutputPlaceholder({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Wordmark(size: 26, onDark: true),
            SizedBox(height: 12),
            Text('${AppConfig.appName} · output ready', style: TextStyle(color: Colors.white54, fontSize: 16)),
          ]),
        ),
      );
}
