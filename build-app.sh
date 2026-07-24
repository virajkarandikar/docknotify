#!/bin/bash
# Builds DockNotify.app — a proper .app bundle so that Accessibility permission
# attaches to a stable identity and persists across launches.
set -euo pipefail
cd "$(dirname "$0")"

# Use `xcrun swift` so we get Apple's toolchain even if `swift` on PATH is
# shadowed (e.g. by a Python swiftclient shim in a venv).
SWIFT="xcrun swift"

# Sign with a stable self-signed identity if available (keeps the Accessibility
# grant valid across rebuilds); fall back to ad-hoc. Run ./setup-signing.sh once
# to create the identity.
IDENTITY="DockNotify Self-Signed"
if ! security find-identity -v -p codesigning | grep -q "$IDENTITY"; then
  echo "Note: signing identity \"$IDENTITY\" not found — falling back to ad-hoc."
  echo "      Run ./setup-signing.sh for a grant that survives rebuilds."
  IDENTITY="-"
fi

echo "Building release binary…"
$SWIFT build -c release

APP="DockNotify.app"
BIN="$($SWIFT build -c release --show-bin-path)/DockNotify"

echo "Assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DockNotify"
cp Info.plist "$APP/Contents/Info.plist"

# App icon (generate if missing).
[ -f AppIcon.icns ] || ./make-icon.sh
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "Code signing (identity: ${IDENTITY})…"
codesign --force --deep --sign "$IDENTITY" "$APP"

# Install into /Applications (the app's permanent home) if writable, so the
# Accessibility grant stays tied to one stable path across rebuilds.
DEST="/Applications/DockNotify.app"
if [ -w /Applications ]; then
  echo "Installing to ${DEST}…"
  pkill -f "DockNotify.app" || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  codesign --force --deep --sign "$IDENTITY" "$DEST"
  echo
  echo "Done. Launch with:  open ${DEST}"
else
  echo
  echo "Done. Launch with:  open ${APP}  (couldn't write to /Applications)"
fi
echo "First run will prompt for Accessibility access — grant it in"
echo "System Settings › Privacy & Security › Accessibility, then relaunch."
