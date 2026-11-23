#!/bin/zsh
# Packages build/NBar.app into build/NBar-<version>.dmg and build/NBar-<version>.zip.
#
# For a release that opens without Gatekeeper warnings, build with a
# Developer ID identity and notarize afterwards (the release workflow does
# this when the signing secrets are configured):
#   SIGN_IDENTITY="Developer ID Application: …" UNIVERSAL=1 scripts/build-app.sh
#   scripts/package-dmg.sh
#   xcrun notarytool submit build/NBar-<version>.dmg --keychain-profile <profile> --wait
#   xcrun stapler staple build/NBar-<version>.dmg
set -euo pipefail

ROOT="${0:A:h:h}"
APP="$ROOT/build/NBar.app"
[[ -d "$APP" ]] || { echo "Run scripts/build-app.sh first" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="$ROOT/build/NBar-$VERSION.dmg"
ZIP="$ROOT/build/NBar-$VERSION.zip"
STAGING=$(mktemp -d)
trap 'rm -rf "$STAGING"' EXIT

ditto "$APP" "$STAGING/NBar.app"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG" "$ZIP"
hdiutil create -volname "NBar $VERSION" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
ditto -c -k --keepParent "$APP" "$ZIP"

echo "$DMG"
echo "$ZIP"
