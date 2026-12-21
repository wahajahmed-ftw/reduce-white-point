#!/bin/zsh
# Builds build/WhitePoint.app (menu bar app with the `whitepoint` CLI inside) and signs it ad hoc.
# Usage: scripts/build-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --arch x86_64
bin="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

app=build/WhitePoint.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$bin/WhitePointApp" "$app/Contents/MacOS/WhitePoint"
cp "$bin/whitepoint" "$app/Contents/MacOS/whitepoint"
codesign --force --sign - --options runtime "$app/Contents/MacOS/whitepoint"
codesign --force --sign - --options runtime "$app"

echo "Built $app"
