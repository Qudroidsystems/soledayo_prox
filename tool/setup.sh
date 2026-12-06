#!/usr/bin/env bash
# One-time setup on the Mac: platform folders, packages, app name, permissions.
# Run from the project folder:   bash tool/setup.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "1/5  Creating platform folders…"
flutter create --org com.qudroid --project-name soledayo_prox --platforms=macos,windows,linux,android,ios .
rm -f test/widget_test.dart

echo "2/5  Adding packages…"
flutter pub add window_manager screen_retriever wakelock_plus google_fonts file_picker path_provider sqflite sqflite_common_ffi

echo "3/5  App name: SOLEDAYO ProX…"
sed -i '' 's/^PRODUCT_NAME = .*/PRODUCT_NAME = SOLEDAYO ProX/' macos/Runner/Configs/AppInfo.xcconfig
sed -i '' 's/^PRODUCT_COPYRIGHT = .*/PRODUCT_COPYRIGHT = Copyright © 2026 THE EXPRESSION CHURCH. Developed by Qudroid Systems./' macos/Runner/Configs/AppInfo.xcconfig
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName SOLEDAYO ProX" ios/Runner/Info.plist 2>/dev/null || true
sed -i '' 's/android:label="soledayo_prox"/android:label="SOLEDAYO ProX"/' android/app/src/main/AndroidManifest.xml
sed -i '' 's/window.Create(L"soledayo_prox"/window.Create(L"SOLEDAYO ProX"/' windows/runner/main.cpp
sed -i '' 's/"soledayo_prox")/"SOLEDAYO ProX")/g' linux/runner/my_application.cc

echo "4/5  Permissions (macOS)…"
# No sandbox: the output window is a second copy of the app (a sandboxed app can't start one).
for f in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
  /usr/libexec/PlistBuddy -c "Set :com.apple.security.app-sandbox false" "$f" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.app-sandbox bool false" "$f"
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.network.server bool true" "$f" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.network.client bool true" "$f" 2>/dev/null || true
done
/usr/libexec/PlistBuddy -c "Add :NSLocalNetworkUsageDescription string 'SOLEDAYO ProX connects to the laptop running the presentation on your Wi-Fi.'" ios/Runner/Info.plist 2>/dev/null || true

echo "5/5  Checking…"
flutter pub get
flutter analyze --no-fatal-infos --no-fatal-warnings lib test || true

echo
echo "Done. Start it with:   flutter run -d macos"
