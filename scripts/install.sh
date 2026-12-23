#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="IMEOverlay"
INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
TARGET_APP="$INSTALL_DIR/$APP_NAME.app"

"$ROOT_DIR/scripts/build-app.sh"

# Stop running instance if any
pkill -x "$APP_NAME" 2>/dev/null || true
sleep 0.3

mkdir -p "$INSTALL_DIR"
rm -rf "$TARGET_APP"
cp -R "$ROOT_DIR/build/$APP_NAME.app" "$TARGET_APP"

echo "Installed to: $TARGET_APP"
echo "Run: open \"$TARGET_APP\""
echo "Re-open \"$TARGET_APP\" while running to open Settings (or edit ~/.config/macos-ime-overlay/config.json)."
