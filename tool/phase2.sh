#!/usr/bin/env bash
# SOLEDAYO ProX — phase 2 setup: video playback (media_kit) and PDF pages (printing).
# Run from the project folder:   bash tool/phase2.sh
set -e
cd "$(dirname "$0")/.."

echo "▶ Adding packages (latest compatible versions)…"
flutter pub add media_kit media_kit_video media_kit_libs_video printing

echo "▶ Getting packages…"
flutter pub get

echo "▶ macOS pods…"
if [ -d macos ]; then (cd macos && pod install >/dev/null 2>&1 || true); fi

echo "▶ Checking the code…"
flutter analyze || true

echo "▶ Running the tests…"
flutter test || true

echo
echo "Done. Start the app with:   flutter run -d macos"
echo "To import PowerPoint files you need Keynote (free), Microsoft PowerPoint or LibreOffice on this Mac."
