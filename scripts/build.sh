#!/bin/bash
# Build build/HandMap.app (universal: Apple silicon + Intel), build/handmap.html (open in any browser)
# and build/HandMap-macOS.zip (for GitHub releases).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build
APP="$OUT/HandMap.app"
rm -rf "$APP" "$OUT/HandMap-macOS.zip"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web"

# 1. the page: editor fragment + example outline, wrapped in a full HTML document
python3 scripts/assemble.py web/editor.html examples/lab4.outline.txt "$OUT/handmap.html" --full
python3 scripts/assemble.py web/editor.html examples/lab4.outline.txt "$OUT/handmap-artifact.html"
cp "$OUT/handmap.html" "$APP/Contents/Resources/web/index.html"

# 2. the native shell
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos12.0" -o "$OUT/HandMap-$arch" macos/main.swift
done
lipo -create -output "$APP/Contents/MacOS/HandMap" "$OUT/HandMap-arm64" "$OUT/HandMap-x86_64"
rm "$OUT/HandMap-arm64" "$OUT/HandMap-x86_64"
cp macos/Info.plist "$APP/Contents/Info.plist"
cp macos/icon/HandMap.icns "$APP/Contents/Resources/HandMap.icns"

# 3. ad-hoc signature (no Apple Developer ID) and a zip for releases
codesign --force --deep --sign - "$APP"
ditto -c -k --keepParent "$APP" "$OUT/HandMap-macOS.zip"
echo "built $APP"
