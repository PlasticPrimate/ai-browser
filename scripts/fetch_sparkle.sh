#!/bin/bash
# Downloads Sparkle (framework + generate_keys/sign_update) into Vendor/Sparkle if missing.
set -euo pipefail
cd "$(dirname "$0")/.."
SPARKLE_VERSION="2.10.1"
[ -d Vendor/Sparkle/Sparkle.framework ] && exit 0
mkdir -p Vendor/Sparkle
curl -fsSL --max-time 300 "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz" \
  | tar -xJ -C Vendor/Sparkle
