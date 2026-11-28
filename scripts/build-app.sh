#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
export CLANG_MODULE_CACHE_PATH="$PROJECT_ROOT/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PROJECT_ROOT/.build/ModuleCache"

SWIFT_FLAGS=(--disable-sandbox --cache-path "$PROJECT_ROOT/.build/cache" --config-path "$PROJECT_ROOT/.build/config" --security-path "$PROJECT_ROOT/.build/security")
swift build -c release "${SWIFT_FLAGS[@]}"
BIN_DIR="$(swift build -c release --show-bin-path "${SWIFT_FLAGS[@]}")"
APP_DIR="$PROJECT_ROOT/dist/MultiTimer.app"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/MultiTimer" "$APP_DIR/Contents/MacOS/MultiTimer"
cp Sources/MultiTimerApp/Resources/*.wav "$APP_DIR/Contents/Resources/"

swift scripts/generate_icon.swift "$PROJECT_ROOT/.build/MultiTimer.iconset"
iconutil -c icns "$PROJECT_ROOT/.build/MultiTimer.iconset" -o "$APP_DIR/Contents/Resources/MultiTimer.icns"
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleExecutable</key><string>MultiTimer</string>
    <key>CFBundleIdentifier</key><string>local.multitimer.desktop</string>
    <key>CFBundleName</key><string>MultiTimer</string>
    <key>CFBundleDisplayName</key><string>MultiTimer</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.1.0</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>CFBundleIconFile</key><string>MultiTimer</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHumanReadableCopyright</key><string>MultiTimer. Built for a little more focus.</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
printf 'Built %s\n' "$APP_DIR"
