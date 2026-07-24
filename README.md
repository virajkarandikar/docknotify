# DockNotify

<p align="center">
  <img src="docs/icon.png" width="160" alt="DockNotify app icon">
</p>

A macOS menu bar app that shows notification (badge) counts for the apps in your
Dock — each with the app's icon alongside its count.

- One menu bar item per app that currently has a badge: **icon + count**.
- A summary bell item showing the **total** count; its menu lists every badged
  app and lets you jump to one.
- **Left-click** an app's menu bar item to open it; **right-click** (or
  Control-click) for a menu with **Open** and **Quit** for that app.
- Only apps with a current badge are shown, so the menu bar stays uncluttered.
- Updates every 3 seconds (configurable).

## Preferences

Open the bell item's menu → **Preferences**. Choices persist across relaunches
(stored in `UserDefaults`):

- **Show All Dock Apps** — show every Dock app (icon only when unbadged) instead
  of just the badged ones.
- **Refresh Interval** — 1 / 2 / 3 / 5 / 10 seconds.
- **Icon Size** — Small (16) / Medium (18) / Large (22).

## How it reads badge counts

macOS has no public API to read another app's Dock badge. The Dock exposes each
item's badge text through the **Accessibility API** (`AXStatusLabel`), which this
app queries — so it needs Accessibility permission.

## Build & run

```bash
./build-app.sh
open DockNotify.app
```

On first launch you'll be prompted for Accessibility access. Grant it under
**System Settings › Privacy & Security › Accessibility**, then relaunch.

### Run without bundling (quick test)

```bash
swift run
```

(When run this way the permission attaches to your terminal rather than the app.)

## Notes

- The badge column only reflects what the Dock itself shows. Apps that show
  in-app unread counts but don't set a Dock badge won't appear.
- To launch at login, add `DockNotify.app` under
  System Settings › General › Login Items.

## License

[MIT](LICENSE) © 2026 Viraj Karandikar
