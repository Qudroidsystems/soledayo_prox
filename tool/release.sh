#!/usr/bin/env bash
# SOLEDAYO ProX — build the Mac app for use on other laptops, and a .dmg to copy it with.
# Run from the project folder:   bash tool/release.sh
set -e
cd "$(dirname "$0")/.."

NAME="SOLEDAYO ProX"
VERSION=$(grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')

echo "▶ Building $NAME $VERSION (release)…"
flutter build macos --release

APP="build/macos/Build/Products/Release/$NAME.app"
if [ ! -d "$APP" ]; then
  echo "Could not find $APP"; exit 1
fi

OUT="dist"
mkdir -p "$OUT"
DMG="$OUT/SOLEDAYO-ProX-$VERSION.dmg"
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

echo "▶ Making $DMG…"
rm -f "$DMG"
hdiutil create -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

echo
echo "Done: $DMG"
echo "On another Mac: open the .dmg and drag $NAME to Applications."
echo "The app is not signed with an Apple Developer ID yet, so the first time: right-click it › Open › Open."
echo "(To remove that step, sign and notarise it with an Apple Developer account — about \$99 a year.)"
