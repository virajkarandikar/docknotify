#!/bin/bash
# Packages DockNotify.app into a distributable .dmg with a drag-to-Applications
# layout (app on the left, Applications alias on the right, large icons).
# Uses only built-in tools (hdiutil + Finder via osascript). Run ./build-app.sh
# first, or this will build it for you.
set -euo pipefail
cd "$(dirname "$0")"

APP="DockNotify.app"
VOLNAME="DockNotify"
DMG="DockNotify.dmg"

if [ ! -d "$APP" ]; then
  echo "No $APP found — building it…"
  ./build-app.sh
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/$APP"
ln -s /Applications "$STAGE/Applications"

# Create a read-write image we can style, then compress it at the end.
RW="$(mktemp -u).dmg"
echo "Building disk image…"
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" >/dev/null

MOUNT="/Volumes/$VOLNAME"
hdiutil attach "$RW" -noautoopen >/dev/null

# Arrange the Finder window. Best-effort: if Automation access is denied the
# layout is skipped but the DMG is still valid. Guarded so it can't hang.
echo "Arranging window layout (may ask for Finder automation access)…"
osascript <<EOF >/dev/null 2>&1 &
tell application "Finder"
  tell disk "$VOLNAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 720, 470}
    set vo to the icon view options of container window
    set arrangement of vo to not arranged
    set icon size of vo to 96
    set position of item "$APP" of container window to {140, 180}
    set position of item "Applications" of container window to {380, 180}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
OSA_PID=$!
( sleep 25; kill "$OSA_PID" 2>/dev/null ) &
WATCHDOG=$!
wait "$OSA_PID" 2>/dev/null || true
kill "$WATCHDOG" 2>/dev/null || true

sync
hdiutil detach "$MOUNT" >/dev/null 2>&1 || hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true

echo "Compressing…"
rm -f "$DMG"
hdiutil convert "$RW" -format UDZO -o "$DMG" >/dev/null
rm -f "$RW"

echo
echo "Done: $(pwd)/$DMG"
echo "Share this file. Recipients open it and drag DockNotify to Applications."
