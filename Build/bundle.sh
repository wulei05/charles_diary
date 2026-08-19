#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="dist/CharlesDiary.app"
mkdir -p dist
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Build/Info.plist "$APP/Contents/Info.plist"
cp ".build/release/CharlesDiary" "$APP/Contents/MacOS/CharlesDiary"
# Ad-hoc sign so Accessibility/Automation grants stay stable and notifications work.
codesign --force --deep --sign - "$APP"
echo "Built $APP — output in dist/"
