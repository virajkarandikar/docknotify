#!/bin/bash
# Renders AppIcon.png (via make-icon.swift) and builds AppIcon.icns from it.
set -euo pipefail
cd "$(dirname "$0")"

PNG="AppIcon.png"
echo "Rendering ${PNG}…"
xcrun swift make-icon.swift "$PNG" >/dev/null

ICONSET="AppIcon.iconset"
rm -rf "$ICONSET"; mkdir "$ICONSET"
gen() { sips -z "$1" "$1" "$PNG" --out "$ICONSET/$2" >/dev/null; }
gen 16   icon_16x16.png
gen 32   icon_16x16@2x.png
gen 32   icon_32x32.png
gen 64   icon_32x32@2x.png
gen 128  icon_128x128.png
gen 256  icon_128x128@2x.png
gen 256  icon_256x256.png
gen 512  icon_256x256@2x.png
gen 512  icon_512x512.png
gen 1024 icon_512x512@2x.png

iconutil -c icns "$ICONSET" -o AppIcon.icns
rm -rf "$ICONSET"
echo "Wrote $(pwd)/AppIcon.icns"
