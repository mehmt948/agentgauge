#!/bin/zsh
# Builds "build/AgentGauge.app" (release, ad-hoc signed).
#   VERSION=1.2.0     CFBundleShortVersionString (default 1.0)
#   BUILD_NUMBER=42   CFBundleVersion (default 1)
#   UNIVERSAL=1       build for both arm64 and x86_64
set -euo pipefail
cd "$(dirname "$0")"

VERSION=${VERSION:-1.0}
BUILD_NUMBER=${BUILD_NUMBER:-1}
SWIFT_ARGS=(-c release)
[[ "${UNIVERSAL:-0}" == 1 ]] && SWIFT_ARGS+=(--arch arm64 --arch x86_64)

swift build "${SWIFT_ARGS[@]}"
BIN_DIR=$(swift build "${SWIFT_ARGS[@]}" --show-bin-path)
APP="build/AgentGauge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/AgentGauge" "$APP/Contents/MacOS/AgentGauge"
strip -S "$APP/Contents/MacOS/AgentGauge" # drop debug info: it contains the paths of the build machine
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleName</key><string>AgentGauge</string>
  <key>CFBundleDisplayName</key><string>AgentGauge</string>
  <key>CFBundleIdentifier</key><string>io.github.mehmt948.agentgauge</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>AgentGauge</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built: $PWD/$APP ($VERSION, build $BUILD_NUMBER)"
echo "Install: cp -R \"$APP\" /Applications/"
