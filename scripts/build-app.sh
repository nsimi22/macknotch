#!/bin/bash
# Builds build/Perch.app. Needs macOS 14 or later with Xcode or its command line tools.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Perch"
BUNDLE_ID="${BUNDLE_ID:-local.perch.app}"
VERSION="${VERSION:-0.1.0}"
# "-" signs for this Mac only. Set SIGN_IDENTITY to a certificate name to keep macOS
# permissions between rebuilds.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

# STRINGS_DIR makes the compiler list the app's text there, for check-translations.py.
FLAGS=()
# UNIVERSAL=1 also builds for Intel Macs, which needs all of Xcode.
if [ -n "${UNIVERSAL:-}" ]; then FLAGS+=(--arch arm64 --arch x86_64); fi
if [ -n "${STRINGS_DIR:-}" ]; then
    mkdir -p "$STRINGS_DIR"
    FLAGS+=(-Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$STRINGS_DIR")
fi
swift build -c release --product "$NAME" ${FLAGS[@]+"${FLAGS[@]}"}

APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release ${FLAGS[@]+"${FLAGS[@]}"} --show-bin-path)/$NAME" "$APP/Contents/MacOS/$NAME"
if [ -d Languages ]; then cp -R Languages/ "$APP/Contents/Resources/"; fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleExecutable</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>$NAME controls Spotify and Music, and switches dark mode.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>$NAME shows your upcoming events in the notch.</string>
    <key>NSRemindersFullAccessUsageDescription</key>
    <string>$NAME shows, adds, and completes your reminders in the notch.</string>
    <key>NSCameraUsageDescription</key>
    <string>$NAME shows your camera as a mirror when you turn it on.</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
    </dict>
</dict>
</plist>
PLIST

codesign --force --sign "$SIGN_IDENTITY" "$APP"
echo "Built $APP"
