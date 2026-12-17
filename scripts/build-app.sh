#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product TapHelm
bin="$(swift build -c release --show-bin-path)"
app="$PWD/.build/TapHelm.app"
mkdir -p "$app/Contents/MacOS"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
install -m 755 "$bin/TapHelm" "$app/Contents/MacOS/TapHelm"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "$app"
