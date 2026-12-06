#!/bin/bash
# Builds "build/AI Browser.app" with only the Command Line Tools (no Xcode needed).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
VERSION="$(tr -d '[:space:]' < VERSION)"
./scripts/fetch_sparkle.sh
swift build -c "$CONFIG"

# App icon (generated once)
if [ ! -f Resources/AppIcon.icns ]; then
  TMP="$(mktemp -d)"
  swift scripts/make_icon.swift "$TMP/icon_1024.png"
  SET="$TMP/AppIcon.iconset"; mkdir -p "$SET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon_1024.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon_1024.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$SET" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi

APP="build/AI Browser.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp ".build/$CONFIG/AIBrowser" "$APP/Contents/MacOS/AIBrowser"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sparkle.framework
FW="Vendor/Sparkle/Sparkle.framework"
ditto "$FW" "$APP/Contents/Frameworks/Sparkle.framework"

# Info.plist with version + Sparkle public key
PUBKEY="$(cat Resources/sparkle_public_key.txt 2>/dev/null || true)"
sed -e "s|__SPARKLE_PUBLIC_KEY__|${PUBKEY}|" Resources/Info.plist > "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"

# Ad-hoc sign, inside-out
codesign --force --deep --sign - "$APP/Contents/Frameworks/Sparkle.framework" >/dev/null
codesign --force --sign - "$APP" >/dev/null

echo "Built $VERSION: $(pwd)/$APP"
