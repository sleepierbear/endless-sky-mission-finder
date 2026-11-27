#!/bin/bash
# Build "Mission Finder.app" (and a zip of it) from the Swift package. No Xcode project needed.
#
#   scripts/build-app.sh                 # native architecture, version 0.0.0-dev
#   VERSION=1.2.0 UNIVERSAL=1 scripts/build-app.sh
#
# Environment:
#   VERSION     marketing version written into Info.plist (default 0.0.0-dev)
#   BUILD       build number (default: number of git commits, or 1)
#   UNIVERSAL   1 to build for both arm64 and x86_64
#   BUNDLE_ID   bundle identifier (default io.github.endless-sky-mission-finder)
#   SIGN_ID     codesign identity (default "-" = ad-hoc)
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.0.0-dev}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
BUNDLE_ID="${BUNDLE_ID:-io.github.endless-sky-mission-finder}"
SIGN_ID="${SIGN_ID:--}"

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release --product MissionFinder ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
swift build -c release --product es-missions ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

OUT="build"
APP="$OUT/Mission Finder.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/MissionFinder" "$APP/Contents/MacOS/MissionFinder"
cp "$BIN_DIR/es-missions" "$OUT/es-missions"

# App icon: generated from Icon/AppIcon.svg (needs rsvg-convert: brew install librsvg).
if [[ ! -f Icon/AppIcon.icns ]]; then
    python3 Icon/make_icon.py || true
fi
ICON_KEY=""
if [[ -f Icon/AppIcon.icns ]]; then
    cp Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
else
    echo "warning: no Icon/AppIcon.icns; building without an icon (brew install librsvg to fix)" >&2
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Mission Finder</string>
    <key>CFBundleDisplayName</key><string>Mission Finder</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key><string>MissionFinder</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
    <key>NSHighResolutionCapable</key><true/>
    ${ICON_KEY}
    <key>NSHumanReadableCopyright</key><string>GPL-3.0. Not affiliated with the Endless Sky project.</string>
</dict>
</plist>
PLIST

codesign --force --sign "$SIGN_ID" "$APP"
codesign --force --sign "$SIGN_ID" "$OUT/es-missions"

# ditto keeps the bundle's structure and signature intact inside the zip.
ZIP="$OUT/MissionFinder-${VERSION}-macOS.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
CLI_ZIP="$OUT/es-missions-${VERSION}-macOS.zip"
rm -f "$CLI_ZIP"
ditto -c -k "$OUT/es-missions" "$CLI_ZIP"

echo "App:  $APP"
echo "Zips: $ZIP, $CLI_ZIP"
lipo -info "$APP/Contents/MacOS/MissionFinder" || true
