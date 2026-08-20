#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="dist/CharlesDiary.app"
mkdir -p dist
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Build/Info.plist "$APP/Contents/Info.plist"
cp Build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp ".build/release/CharlesDiary" "$APP/Contents/MacOS/CharlesDiary"
# Sign with a stable identity so Accessibility/Automation grants survive rebuilds.
# ad-hoc ("-") signatures change every build, which makes macOS re-prompt for
# permissions each time. Prefer a real code-signing cert; fall back to ad-hoc.
SIGN_ID="${CHARLES_SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null \
  | awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')}"
SIGN_ID="${SIGN_ID:--}"
codesign --force --deep --sign "$SIGN_ID" "$APP"
echo "Built $APP — output in dist/ (signed: $SIGN_ID)"
