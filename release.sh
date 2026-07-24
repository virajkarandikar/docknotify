#!/bin/bash
# One-step release: build + sign + install the app, then package a .dmg.
set -euo pipefail
cd "$(dirname "$0")"

./build-app.sh
echo
./make-dmg.sh
echo
echo "Release ready: $(pwd)/DockNotify.dmg"
