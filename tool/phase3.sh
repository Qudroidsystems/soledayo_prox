#!/usr/bin/env bash
# SOLEDAYO ProX — phase 3 setup: speech recognition for verse detection (microphone permission).
# Run from the project folder:   bash tool/phase3.sh
set -e
cd "$(dirname "$0")/.."

echo "▶ Adding speech recognition…"
flutter pub add speech_to_text

PLIST=macos/Runner/Info.plist
if [ -f "$PLIST" ]; then
  echo "▶ Microphone and speech permissions (macOS)…"
  /usr/libexec/PlistBuddy -c "Delete :NSMicrophoneUsageDescription" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :NSMicrophoneUsageDescription string 'SOLEDAYO ProX listens to the preacher to suggest the Bible verses being read.'" "$PLIST"
  /usr/libexec/PlistBuddy -c "Delete :NSSpeechRecognitionUsageDescription" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :NSSpeechRecognitionUsageDescription string 'Speech recognition turns the sermon into words so the Bible verses can be found.'" "$PLIST"
fi
for ENT in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
  if [ -f "$ENT" ]; then
    /usr/libexec/PlistBuddy -c "Delete :com.apple.security.device.audio-input" "$ENT" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :com.apple.security.device.audio-input bool true" "$ENT"
  fi
done

flutter pub get
if [ -d macos ]; then (cd macos && pod install >/dev/null 2>&1 || true); fi

echo "▶ Checking the code…"
flutter analyze || true
echo "▶ Running the tests…"
flutter test || true

echo
echo "Done. Start the app with:   flutter run -d macos"
echo "The first time you press Listen, macOS asks to allow the microphone and speech recognition."
