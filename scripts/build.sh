#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="Antigravity Usage"
BUNDLE_ID="com.antigravity.usagewidget"
BUILD_DIR="$PROJECT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
STAGE_APP="$STAGE_DIR/$APP_NAME.app"
CONTENTS_DIR="$STAGE_APP/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "🔨 Building $APP_NAME..."
mkdir -p "$BUILD_DIR" "$MACOS_DIR" "$RESOURCES_DIR"

# 1. Compile Swift sources into native macOS binary
swiftc \
    -O \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework CoreGraphics \
    "$PROJECT_DIR/Sources/Models.swift" \
    "$PROJECT_DIR/Sources/LaunchAgentManager.swift" \
    "$PROJECT_DIR/Sources/UsageService.swift" \
    "$PROJECT_DIR/Sources/CodexLiveMonitorService.swift" \
    "$PROJECT_DIR/Sources/TokenHistoryService.swift" \
    "$PROJECT_DIR/Sources/WidgetView.swift" \
    "$PROJECT_DIR/Sources/TokenCalendarView.swift" \
    "$PROJECT_DIR/Sources/TokenCalendarPanelController.swift" \
    "$PROJECT_DIR/Sources/DesktopWidgetWindow.swift" \
    "$PROJECT_DIR/Sources/SettingsPanelController.swift" \
    "$PROJECT_DIR/Sources/MenuBarController.swift" \
    "$PROJECT_DIR/Sources/AppDelegate.swift" \
    "$PROJECT_DIR/Sources/main.swift" \
    -o "$MACOS_DIR/AntigravityUsage"

# 2. Generate .icns app icon
ICONSET_DIR="$STAGE_DIR/AppIcon.iconset"
BASE_PNG="$STAGE_DIR/icon_1024.png"
mkdir -p "$ICONSET_DIR"

swift "$SCRIPT_DIR/make_icon.swift" "$BASE_PNG"

for px in 16 32 128 256 512; do
    sips -z "$px" "$px" "$BASE_PNG" --out "$ICONSET_DIR/icon_${px}x${px}.png" >/dev/null
    px2=$((px * 2))
    sips -z "$px2" "$px2" "$BASE_PNG" --out "$ICONSET_DIR/icon_${px}x${px}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

# 3. Write Info.plist
cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>AntigravityUsage</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSRemovableVolumesUsageDescription</key>
    <string>用于通过移动硬盘在多台 Mac 之间自动离线同步 AI Token 用量统计账本。</string>
</dict>
</plist>
EOF

# 4. Ad-hoc sign on APFS staging directory (avoids ExFAT AppleDouble ._ issues)
xattr -cr "$STAGE_APP" 2>/dev/null || true
codesign --force --deep --sign - "$STAGE_APP"

# Copy built bundle into project build/ directory
rm -rf "$APP_BUNDLE"
COPYFILE_DISABLE=1 cp -R "$STAGE_APP" "$APP_BUNDLE"
echo "✅ Built: $APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    TARGET_APP="/Applications/$APP_NAME.app"
    echo "📦 Installing to $TARGET_APP..."
    pkill -x "AntigravityUsage" 2>/dev/null || true
    rm -rf "$TARGET_APP"
    cp -R "$STAGE_APP" "$TARGET_APP"
    codesign --force --deep --sign - "$TARGET_APP"
    echo "✅ Installed: $TARGET_APP"
    "$TARGET_APP/Contents/MacOS/AntigravityUsage" --sync-once || true
fi
