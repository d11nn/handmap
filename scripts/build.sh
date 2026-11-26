#!/bin/bash
# Build build/Handmap.app (universal: Apple silicon + Intel), build/handmap.html (open in any browser)
# and build/Handmap-macOS.zip (for GitHub releases).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build
APP="$OUT/Handmap.app"
rm -rf "$APP" "$OUT/Handmap-macOS.zip"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web"

# 1. the page: editor fragment + example outline, wrapped in a full HTML document
python3 scripts/assemble.py web/editor.html examples/lab4.outline.txt "$OUT/handmap.html" --full
python3 scripts/assemble.py web/editor.html examples/lab4.outline.txt "$OUT/handmap-artifact.html"
cp "$OUT/handmap.html" "$APP/Contents/Resources/web/index.html"

# 2. the native shell
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos12.0" -o "$OUT/Handmap-$arch" macos/main.swift
done
lipo -create -output "$APP/Contents/MacOS/Handmap" "$OUT/Handmap-arm64" "$OUT/Handmap-x86_64"
rm "$OUT/Handmap-arm64" "$OUT/Handmap-x86_64"
cp macos/Info.plist "$APP/Contents/Info.plist"
cp macos/icon/Handmap.icns "$APP/Contents/Resources/Handmap.icns"

# 3. ad-hoc signature (no Apple Developer ID) and a zip for releases
codesign --force --deep --sign - "$APP"
ditto -c -k --keepParent "$APP" "$OUT/Handmap-macOS.zip"
echo "built $APP"
