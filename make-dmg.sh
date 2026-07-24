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

# Best-effort Finder layout (skipped if Automation access is denied). Guarded
# so it can't hang the build.
arrange_layout() {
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
  local osa=$!
  ( sleep 25; kill "$osa" 2>/dev/null ) & local watchdog=$!
  wait "$osa" 2>/dev/null || true
  kill "$watchdog" 2>/dev/null || true
}

# Build a styled DMG: read-write image -> lay out window -> compress. Returns
# non-zero on any failure so the caller can fall back.
build_styled() {
  local rw dev
  rw="$(mktemp -u).dmg"
  hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$rw" >/dev/null || return 1

  # Attach and capture the device node so we can detach it reliably.
  dev="$(hdiutil attach "$rw" -noautoopen | grep -E '^/dev/' | head -1 | awk '{print $1}')"
  [ -n "$dev" ] || { rm -f "$rw"; return 1; }

  arrange_layout
  sync

  # Detach by device node, with retries (the volume can stay busy briefly).
  local i
  for i in 1 2 3 4 5; do
    hdiutil detach "$dev" >/dev/null 2>&1 && break
    [ "$i" = 5 ] && hdiutil detach "$dev" -force >/dev/null 2>&1 || true
    sleep 2
  done

  # Compress, retrying if the image is momentarily still in use.
  rm -f "$DMG"
  for i in 1 2 3 4 5; do
    if hdiutil convert "$rw" -format UDZO -o "$DMG" >/dev/null 2>&1; then
      rm -f "$rw"; return 0
    fi
    sleep 2
  done
  rm -f "$rw"; return 1
}

# Simple fallback: compressed image straight from the staging folder (no custom
# window layout, but always works).
build_simple() {
  rm -f "$DMG"
  hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
}

echo "Building disk image…"
if build_styled; then
  echo "Created styled DMG."
else
  echo "Styled layout failed — falling back to a plain layout."
  build_simple
fi

echo
echo "Done: $(pwd)/$DMG"
echo "Share this file. Recipients open it and drag DockNotify to Applications."
