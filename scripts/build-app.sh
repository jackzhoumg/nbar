#!/bin/zsh
# Builds build/NBar.app.
#
# Environment:
#   SIGN_IDENTITY  Code-signing identity. Defaults to "-" (ad-hoc).
#                  With a "Developer ID Application: …" identity the hardened
#                  runtime and a secure timestamp are added, as notarization
#                  requires.
#   VERSION        Overrides CFBundleShortVersionString, e.g. 1.2.0.
#   BUILD_NUMBER   Overrides CFBundleVersion.
#   UNIVERSAL=1    Builds for Apple silicon and Intel.
set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

BUNDLE_ID="io.github.jackzhoumg.nbar"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
APP="$ROOT/build/NBar.app"
CONTENTS="$APP/Contents"

build_arch() {
  swift build -c release --product NBar --arch "$1" --build-system native 2>&1 \
    | grep -v "build-system native' has been deprecated" || true
  local binary="$ROOT/.build/$1-apple-macosx/release/NBar"
  [[ -x "$binary" ]] || { echo "Build for $1 failed" >&2; exit 1; }
}

echo "==> Compiling"
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  build_arch arm64
  build_arch x86_64
  mkdir -p "$ROOT/.build/universal"
  lipo -create \
    "$ROOT/.build/arm64-apple-macosx/release/NBar" \
    "$ROOT/.build/x86_64-apple-macosx/release/NBar" \
    -output "$ROOT/.build/universal/NBar"
  BINARY="$ROOT/.build/universal/NBar"
else
  ARCH=$(uname -m)
  build_arch "$ARCH"
  BINARY="$ROOT/.build/$ARCH-apple-macosx/release/NBar"
fi

echo "==> Rendering icon"
mkdir -p "$ROOT/.build/icon"
xcrun swiftc -O "$ROOT/Sources/NBar/BrandMark.swift" "$ROOT/scripts/icontool/main.swift" \
  -o "$ROOT/.build/icon/icontool"
"$ROOT/.build/icon/icontool" iconset "$ROOT/.build/icon/AppIcon.iconset" >/dev/null
iconutil -c icns "$ROOT/.build/icon/AppIcon.iconset" -o "$ROOT/.build/icon/AppIcon.icns"

echo "==> Assembling bundle"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BINARY" "$CONTENTS/MacOS/NBar"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/.build/icon/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
PLIST="$CONTENTS/Info.plist"
[[ -n "${VERSION:-}" ]] && /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
[[ -n "${BUILD_NUMBER:-}" ]] && /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$PLIST"

SELF_SIGNED_DIR="$HOME/Library/Application Support/NBar Signing"
SELF_SIGNED_KEYCHAIN="$SELF_SIGNED_DIR/nbar-signing.keychain-db"
if [[ "$SIGN_IDENTITY" == "-" && -f "$SELF_SIGNED_KEYCHAIN" ]]; then
  # A stable identity from scripts/setup-signing.sh keeps the Accessibility
  # permission across rebuilds.
  security unlock-keychain -p "$(cat "$SELF_SIGNED_DIR/keychain-password")" "$SELF_SIGNED_KEYCHAIN"
  # Look the identity up by its SHA-1 hash: a self-signed certificate is not
  # trusted, and some codesign versions refuse to match it by name.
  IDENTITY_HASH=$(security find-identity -p codesigning "$SELF_SIGNED_KEYCHAIN" \
    | awk '/NBar Self-Signed/ { print $2; exit }')
  [[ -n "$IDENTITY_HASH" ]] || { security find-identity "$SELF_SIGNED_KEYCHAIN" >&2; echo "No NBar Self-Signed identity" >&2; exit 1; }
  echo "==> Signing (NBar Self-Signed, $IDENTITY_HASH)"
  codesign --force --sign "$IDENTITY_HASH" --keychain "$SELF_SIGNED_KEYCHAIN" \
    --identifier "$BUNDLE_ID" "$APP"
  codesign --verify --strict "$APP"
  echo "$APP"
  exit 0
fi

echo "==> Signing ($SIGN_IDENTITY)"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
else
  codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp \
    --identifier "$BUNDLE_ID" "$APP"
fi
codesign --verify --strict "$APP"

echo "$APP"
