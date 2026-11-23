#!/bin/zsh
# Installs build/NBar.app into ~/Applications and launches it.
#
# Only one copy of NBar should be registered with Launch Services. When two
# copies share the bundle identifier, System Settings may grant Accessibility
# to the wrong one, so the build copy is unregistered after installing.
set -euo pipefail

ROOT="${0:A:h:h}"
SOURCE="$ROOT/build/NBar.app"
DEST_DIR="${INSTALL_DIR:-$HOME/Applications}"
DEST="$DEST_DIR/NBar.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

[[ -d "$SOURCE" ]] || { echo "Run scripts/build-app.sh first" >&2; exit 1; }

if pgrep -x NBar >/dev/null; then
  echo "==> Quitting running NBar"
  pkill -x NBar || true
  sleep 1
fi

echo "==> Installing to $DEST"
mkdir -p "$DEST_DIR"
rm -rf "$DEST"
ditto "$SOURCE" "$DEST"

# Spotlight re-registers any .app it finds, so unregistering the build copy
# is not enough. Remove it; `make app` recreates it.
"$LSREGISTER" -u "$SOURCE" 2>/dev/null || true
rm -rf "$SOURCE"
"$LSREGISTER" -f "$DEST"

echo "==> Launching"
open "$DEST"
