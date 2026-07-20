#!/bin/bash
# Build Purrcast into a signed .app (and optionally a notarized DMG).
#
#   Scripts/package.sh                      # release build → dist/Purrcast.app (ad-hoc signed)
#   SIGN_IDENTITY="Developer ID Application: …" Scripts/package.sh   # Developer ID signed
#   SIGN_IDENTITY=… NOTARY_PROFILE=… MAKE_DMG=1 Scripts/package.sh   # signed + notarized + stapled DMG
#
# NOTARY_PROFILE is a `notarytool` keychain profile created once with:
#   xcrun notarytool store-credentials NOTARY_PROFILE --apple-id you@example.com \
#         --team-id TEAMID --password <app-specific-password>
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Purrcast"
BUNDLE_ID="nono.today.purrcast"
VERSION="${VERSION:-0.3.0}"
BUILD_NUM="${BUILD_NUM:-1}"
CONFIG="${CONFIG:-release}"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"

echo "▸ building ($CONFIG, universal)…"
# Universal: macOS 15 and 26 still run on 2018+ Intel Macs, and an arm64-only
# bundle simply refuses to launch there. Set ARCHS="" for a host-only build.
ARCHS="${ARCHS---arch arm64 --arch x86_64}"
# shellcheck disable=SC2086
swift build -c "$CONFIG" $ARCHS --product "$APP_NAME"
# shellcheck disable=SC2086
BINDIR="$(swift build -c "$CONFIG" $ARCHS --product "$APP_NAME" --show-bin-path)"
BIN="$BINDIR/$APP_NAME"

echo "▸ assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>       <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>        <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>        <string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key>           <string>$BUILD_NUM</string>
    <key>LSMinimumSystemVersion</key>    <string>15.0</string>
    <key>CFBundleIconFile</key>          <string>AppIcon</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Purrcast records your microphone alongside the screen.</string>
    <key>NSCameraUsageDescription</key>
    <string>Purrcast can overlay your webcam on recordings.</string>
</dict>
</plist>
PLIST

# Resource bundle (menu bar cat icons) — SwiftPM emits it next to the binary as
# <Package>_<Target>.bundle (Purrcast_PurrcastCore.bundle). Bundle.module finds
# it under Contents/Resources.
RES_BUNDLE="$(cd "$BINDIR" && ls -d ./*.bundle 2>/dev/null | head -1 || true)"
if [ -n "$RES_BUNDLE" ] && [ -d "$BINDIR/$RES_BUNDLE" ]; then
    cp -R "$BINDIR/$RES_BUNDLE" "$APP/Contents/Resources/"
else
    echo "  ⚠︎ no resource bundle found — menu bar icons will fall back to drawn glyphs"
fi

echo "▸ icon…"
cp "$ROOT/Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

echo "▸ signing…"
# Sign the app bundle in ONE pass — NOT with --deep (Apple advises against --deep
# for distribution; it over-entitles/mis-signs nested items). There is no nested
# executable here: the SwiftPM resource bundle is pure PNGs (no Mach-O, and not a
# real bundle — codesign can't sign it directly), so a single app-bundle sign
# correctly seals it as a resource AND embeds Hardened Runtime in the main binary.
# Hardened Runtime gates microphone/camera behind resource-access entitlements —
# without Purrcast.entitlements the runtime denies them even after the user says
# yes to the TCC prompt.
ENTS="$ROOT/Scripts/Purrcast.entitlements"
if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp \
        --entitlements "$ENTS" --sign "$SIGN_IDENTITY" "$APP"
    codesign --verify --strict --verbose=2 "$APP"
    codesign -d --entitlements - --xml "$APP" 2>/dev/null \
        | grep -q audio-input || { echo "✗ ERROR: mic entitlement missing"; exit 1; }
    # guard: get-task-allow must be absent or notarization rejects the build
    if codesign -d --entitlements - --xml "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null | grep -q get-task-allow; then
        echo "✗ ERROR: get-task-allow present — would fail notarization"; exit 1
    fi
else
    echo "  no SIGN_IDENTITY → ad-hoc signing (runs locally; NOT notarizable)"
    codesign --force --sign - "$APP"
fi
echo "  → $APP"

if [ -n "${NOTARY_PROFILE:-}" ] && [ -n "${SIGN_IDENTITY:-}" ]; then
    echo "▸ notarizing…"
    ZIP="$DIST/$APP_NAME.zip"
    ditto -c -k --keepParent "$APP" "$ZIP"
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
    spctl -a -vvv --type exec "$APP"   # expect: accepted, source=Notarized Developer ID
    rm -f "$ZIP"
fi

if [ "${MAKE_DMG:-0}" = "1" ]; then
    echo "▸ styled dmg…"
    VERSION="$VERSION" VOL_NAME="$APP_NAME" SIGN_IDENTITY="${SIGN_IDENTITY:-}" \
        NOTARY_PROFILE="${NOTARY_PROFILE:-}" \
        "$ROOT/Scripts/make-dmg.sh"
fi

echo "✓ done"
