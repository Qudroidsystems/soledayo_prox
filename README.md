# SOLEDAYO ProX

Church presentation software — songs, Bible, media and multi-screen output — in the spirit of ProPresenter,
EasyWorship and PewBeam. Developed by **Qudroid Systems**, owned by **THE EXPRESSION CHURCH**.
Sister app of **SOLEDAYO X** (the service timer), built on the same foundations.

## First-time setup (Mac)

```bash
cd ~/StudioProjects/soledayo_prox
bash tool/setup.sh
flutter run -d macos
```

Plug in the projector (Extend, not Mirror) and press **Show output**.

## Reused from SOLEDAYO X

- Cockpit and Apple themes (`lib/core/cockpit.dart`), console widgets and animations (`lib/widgets/`)
- Output window on the second screen, with the black-screen fix (`lib/services/display_window.dart`, `output_service.dart`)
- File chooser, fonts, branding and the memorial portrait

## Plan

1. **Phase 1** — song library (verse / chorus / bridge, arrangements), Bible (KJV built in, fast reference entry),
   service schedule, preview / live, main output and stage display, phone remote.
2. **Phase 2** — media and video backgrounds, slide themes, PowerPoint / PDF import, announcements loop.
3. **Phase 3** — NDI and livestream (alpha) output, AI verse detection during the sermon, SOLEDAYO X timer built in.

Licensing: the KJV is public domain. Most modern translations and song lyrics need permission/licences
(e.g. CCLI) — the app lets churches import their own licensed content rather than shipping it.
