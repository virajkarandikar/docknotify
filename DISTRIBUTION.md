# Distributing DockNotify

## Personal / small-scale (current setup)

```bash
./release.sh      # builds, signs, installs, and produces DockNotify.dmg
```

The app is signed with a **self-signed** certificate (see `setup-signing.sh`).
This is fine for your own machine, but anyone else who opens the DMG will hit
Gatekeeper: *"DockNotify can't be opened because Apple cannot check it for
malicious software."*

They can bypass it once per install with either:

- **Right-click the app → Open → Open**, or
- ```bash
  xattr -dr com.apple.quarantine /Applications/DockNotify.app
  ```

Each user must also grant **Accessibility** access themselves (the app guides
them through it).

## Distributing without Gatekeeper warnings (Developer ID + notarization)

To ship to people who shouldn't have to bypass Gatekeeper, you need a paid
**Apple Developer Program** membership ($99/yr) and a **Developer ID
Application** certificate. Then:

1. **Sign** the app with your Developer ID and a hardened runtime:
   ```bash
   codesign --force --deep --options runtime --timestamp \
     --sign "Developer ID Application: Your Name (TEAMID)" DockNotify.app
   ```
   (Point `IDENTITY` in `build-app.sh` at this instead of the self-signed one.)

2. **Package** the `.dmg` (`./make-dmg.sh`), then **notarize** it with Apple:
   ```bash
   # One-time: store credentials in the keychain
   xcrun notarytool store-credentials DockNotifyNotary \
     --apple-id you@example.com --team-id TEAMID

   xcrun notarytool submit DockNotify.dmg \
     --keychain-profile DockNotifyNotary --wait
   ```

3. **Staple** the notarization ticket so it validates offline:
   ```bash
   xcrun stapler staple DockNotify.dmg
   ```

After stapling, recipients can open the DMG and app normally — no warnings.

## Notes

- `LSUIElement` keeps DockNotify out of the Dock; it lives only in the menu bar.
- The app needs the **Accessibility** permission on every machine to read Dock
  badges — there is no way to pre-grant this for other users.
