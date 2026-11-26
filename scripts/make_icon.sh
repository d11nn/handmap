#!/bin/bash
# Rebuild macos/icon/Handmap.icns from macos/icon/icon.svg (needs Google Chrome; run only when the icon changes).
set -euo pipefail
cd "$(dirname "$0")/.."
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
TMP=$(mktemp -d)
printf '<!doctype html><html><body style="margin:0;background:transparent">%s</body></html>' "$(cat macos/icon/icon.svg)" > "$TMP/icon.html"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
  --window-size=1024,1024 --screenshot="$TMP/icon.png" "file://$TMP/icon.html" >/dev/null 2>&1
mkdir -p "$TMP/Handmap.iconset"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$TMP/Handmap.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/Handmap.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$TMP/Handmap.iconset" -o macos/icon/Handmap.icns
cp "$TMP/icon.png" macos/icon/icon.png
rm -rf "$TMP"
echo "macos/icon/Handmap.icns"
