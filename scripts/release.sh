#!/bin/bash
# Publishes a new version: bumps VERSION, builds, signs the update, uploads a GitHub Release
# with the zip + appcast.xml. Installed copies pick it up automatically via Sparkle.
#   ./scripts/release.sh            # bump patch (0.1.0 -> 0.1.1)
#   ./scripts/release.sh 0.2.0      # explicit version
#   ./scripts/release.sh --current  # release VERSION as-is (first release)
set -euo pipefail
cd "$(dirname "$0")/.."

REPO="PlasticPrimate/ai-browser"
KEY_FILE="${SPARKLE_KEY_FILE:-$HOME/.config/ai-browser/sparkle_ed25519.key}"
GH="$(command -v gh || echo "$HOME/.local/bin/gh")"
SIGN_UPDATE="Vendor/Sparkle/bin/sign_update"; ./scripts/fetch_sparkle.sh

[ -f "$KEY_FILE" ] || { echo "Missing Sparkle private key at $KEY_FILE"; exit 1; }
[ -x "$SIGN_UPDATE" ] || { echo "sign_update not found"; exit 1; }

if [ -n "$(git status --porcelain)" ]; then
  echo "Working tree has uncommitted changes. Commit or stash them before releasing." >&2
  git status --short >&2
  exit 1
fi

CUR="$(tr -d '[:space:]' < VERSION)"
case "${1:-}" in
  --current) NEW="$CUR" ;;
  "") IFS=. read -r MA MI PA <<< "$CUR"; NEW="$MA.$MI.$((PA + 1))" ;;
  *) NEW="$1" ;;
esac
echo "$NEW" > VERSION

./scripts/build.sh release

mkdir -p dist
ZIP="dist/AI-Browser-$NEW.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "build/AI Browser.app" "$ZIP"

SIG_ATTRS="$("$SIGN_UPDATE" --ed-key-file "$KEY_FILE" "$ZIP")"   # sparkle:edSignature="…" length="…"
URL="https://github.com/$REPO/releases/download/v$NEW/AI-Browser-$NEW.zip"
DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

cat > dist/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>AI Browser</title>
    <item>
      <title>Version $NEW</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$NEW</sparkle:version>
      <sparkle:shortVersionString>$NEW</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="$URL" type="application/octet-stream" $SIG_ATTRS />
    </item>
  </channel>
</rss>
XML

git add VERSION
if ! git diff --cached --quiet; then
  git commit -qm "Release $NEW"
fi
git tag -f "v$NEW"
git push -q origin HEAD
git push -qf origin "v$NEW"

NOTES="${RELEASE_NOTES:-AI Browser $NEW}"
"$GH" release create "v$NEW" "$ZIP" dist/appcast.xml --repo "$REPO" --title "AI Browser $NEW" --notes "$NOTES" --latest

echo "Released $NEW → https://github.com/$REPO/releases/tag/v$NEW"
