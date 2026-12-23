#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="IMEOverlay"
BUNDLE_ID="com.yuzi.macos-ime-overlay"
APP_VERSION="${APP_VERSION:-1.0.0}"
APP_VERSION="${APP_VERSION#v}"
BUILD_UNIVERSAL="${BUILD_UNIVERSAL:-0}"

for arg in "$@"; do
    case "$arg" in
        --universal)
            BUILD_UNIVERSAL=1
            ;;
    esac
done

BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR/assets"

if [[ "$BUILD_UNIVERSAL" == "1" ]]; then
    echo "Compiling $APP_NAME $APP_VERSION (Universal: arm64 + x86_64)..."
    swiftc -O -target arm64-apple-macosx13.0 \
        "$ROOT_DIR/Sources/main.swift" \
        -o "$BUILD_DIR/${APP_NAME}-arm64"
    swiftc -O -target x86_64-apple-macosx13.0 \
        "$ROOT_DIR/Sources/main.swift" \
        -o "$BUILD_DIR/${APP_NAME}-x86_64"
    lipo -create \
        "$BUILD_DIR/${APP_NAME}-arm64" \
        "$BUILD_DIR/${APP_NAME}-x86_64" \
        -output "$MACOS_DIR/$APP_NAME"
    rm -f "$BUILD_DIR/${APP_NAME}-arm64" "$BUILD_DIR/${APP_NAME}-x86_64"
else
    echo "Compiling $APP_NAME $APP_VERSION..."
    swiftc -O \
        "$ROOT_DIR/Sources/main.swift" \
        -o "$MACOS_DIR/$APP_NAME"
fi

if [[ -d "$ROOT_DIR/assets" ]]; then
    for f in "$ROOT_DIR/assets/"*; do
        base="$(basename "$f")"
        [[ "$base" == AppIcon* ]] && continue
        cp "$f" "$RES_DIR/assets/" 2>/dev/null || true
    done
fi

if [[ -f "$ROOT_DIR/assets/AppIcon-source.png" ]]; then
    echo "Generating AppIcon.icns..."
    swift "$ROOT_DIR/scripts/make-icns.swift" \
        "$ROOT_DIR/assets/AppIcon-source.png" \
        "$RES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$APP_VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "Ad-hoc signing $APP_BUNDLE..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built: $APP_BUNDLE"
