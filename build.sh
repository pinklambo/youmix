#!/bin/zsh
# Builds YouMix and wraps it in a signed .app bundle (Apple Development identity if present, else ad-hoc).
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/YouMix.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/YouMix "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | grep -v REVOKED | grep -m1 "Apple Development" | awk '{print $2}')}"
codesign --force --sign "${SIGN_ID:--}" --identifier local.youmix.app "$APP"
codesign -dvv "$APP" 2>&1 | grep -m1 "^Authority=" || true
echo "Built: $PWD/$APP"
