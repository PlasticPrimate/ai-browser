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
BUILD_NUM="${BUILD_NUMBER:-$VERSION}"
sed -e "s|__SPARKLE_PUBLIC_KEY__|${PUBKEY}|" Resources/Info.plist > "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $BUILD_NUM" "$APP/Contents/Info.plist"

# Resolve signing identity:
#   1. Explicit CODESIGN_IDENTITY env var
#   2. Installed Apple "Developer ID Application" certificate (future upgrade path)
#   3. Persistent local self-signed certificate in ~/.config/ai-browser/codesign.keychain-db
#   4. Ad-hoc (-) fallback
SIGN_ARGS=()
SIGN_ID="${CODESIGN_IDENTITY:-}"
SIGN_LABEL=""

if [ -z "$SIGN_ID" ]; then
  DEV_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F\" '/Developer ID Application:/ {print $2; exit}' || true)"
  if [ -n "$DEV_ID" ]; then
    SIGN_ID="$DEV_ID"
    SIGN_ARGS+=(--options runtime --timestamp)
    SIGN_LABEL="Developer ID ($DEV_ID)"
  fi
fi

if [ -z "$SIGN_ID" ]; then
  LOCAL_KC="${CODESIGN_KEYCHAIN:-$HOME/.config/ai-browser/codesign.keychain-db}"
  LOCAL_PW="${CODESIGN_PASS_FILE:-$HOME/.config/ai-browser/ai_browser_local_signer.pass}"
  if [ -f "$LOCAL_KC" ] && [ -f "$LOCAL_PW" ]; then
    security unlock-keychain -p "$(tr -d '\r\n' < "$LOCAL_PW")" "$LOCAL_KC"
    LOCAL_HASH="$(security find-identity -p codesigning "$LOCAL_KC" 2>/dev/null | awk '/AI Browser Local Signer/ {print $2; exit}' || true)"
    if [ -n "$LOCAL_HASH" ]; then
      SIGN_ID="$LOCAL_HASH"
      SIGN_ARGS+=(--keychain "$LOCAL_KC")
      SIGN_LABEL="local persistent cert (AI Browser Local Signer)"
    fi
  fi
fi

if [ -z "$SIGN_ID" ]; then
  SIGN_ID="-"
  SIGN_LABEL="ad-hoc"
elif [ -z "$SIGN_LABEL" ]; then
  SIGN_LABEL="$SIGN_ID"
  if [[ "$SIGN_ID" == *"Developer ID Application"* ]]; then
    SIGN_ARGS+=(--options runtime --timestamp)
  fi
fi

# Sign inside-out (avoiding deprecated --deep; preserving Sparkle XPC entitlements)
SP="$APP/Contents/Frameworks/Sparkle.framework/Versions/Current"
for item in \
  "$SP/XPCServices/Installer.xpc" \
  "$SP/XPCServices/Downloader.xpc" \
  "$SP/Autoupdate" \
  "$SP/Updater.app" \
  "$APP/Contents/Frameworks/Sparkle.framework" \
  "$APP"; do
  [ -e "$item" ] && codesign --force --preserve-metadata=entitlements ${SIGN_ARGS[@]+"${SIGN_ARGS[@]}"} --sign "$SIGN_ID" "$item" >/dev/null
done

echo "Built $VERSION ($SIGN_LABEL): $(pwd)/$APP"
