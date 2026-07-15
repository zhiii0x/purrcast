#!/bin/bash
# Builds ScreenMac and wraps the binary in a proper .app bundle so macOS can
# attribute Screen Recording / Microphone permissions to it. Ad-hoc signs it
# for local development.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "${ROOT}"

APP="build/ScreenMac.app"
BIN_NAME="ScreenMac"
BUNDLE_ID="tw.legacy.screenmac"
VERSION="0.1.0"

echo ">> Building (release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${BIN_NAME}"

echo ">> Assembling ${APP} ..."
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN_PATH}" "${APP}/Contents/MacOS/${BIN_NAME}"

cat > "${APP}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>              <string>ScreenMac</string>
    <key>CFBundleDisplayName</key>       <string>ScreenMac</string>
    <key>CFBundleExecutable</key>        <string>${BIN_NAME}</string>
    <key>CFBundleIdentifier</key>        <string>${BUNDLE_ID}</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key>           <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>    <string>15.0</string>
    <key>LSUIElement</key>               <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>ScreenMac records your microphone alongside the screen.</string>
    <key>NSCameraUsageDescription</key>
    <string>ScreenMac can overlay your webcam on recordings.</string>
</dict>
</plist>
PLIST

# Prefer a stable code-signing identity so macOS TCC grants (Screen Recording,
# Microphone) survive rebuilds. Ad-hoc signatures change cdhash every build and
# silently invalidate the grant. Override with SCREENMAC_SIGN_ID=<sha|name>.
SIGN_ID="${SCREENMAC_SIGN_ID:-7494702DC0F96C55601CBBA540AE6F683F64428B}"  # Apple Development: Chih Han Lin
if security find-identity -v -p codesigning 2>/dev/null | grep -q "${SIGN_ID}"; then
    echo ">> Signing with stable identity ${SIGN_ID}"
    codesign --force --deep --sign "${SIGN_ID}" "${APP}"
else
    echo ">> Stable identity not found — falling back to ad-hoc (grant will not persist across rebuilds)"
    codesign --force --deep --sign - "${APP}"
fi

echo "OK: built ${APP}"
echo "    Launch with: open \"${ROOT}/${APP}\"  (or ./Scripts/run.sh)"
