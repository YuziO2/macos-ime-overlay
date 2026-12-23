#!/usr/bin/env bash
set -euo pipefail

APP_NAME="IMEOverlay"
INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
PLIST="$HOME/Library/LaunchAgents/com.yuzi.macos-ime-overlay.plist"

pkill -x "$APP_NAME" 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$INSTALL_DIR/$APP_NAME.app"

echo "Uninstalled $APP_NAME.app and removed LaunchAgent."
echo "Config preserved at ~/.config/macos-ime-overlay (remove manually if desired)."
