import AppKit
import ApplicationServices

/// Persisted user preferences (survive relaunch via `UserDefaults`).
enum Settings {
    private static let defaults = UserDefaults.standard

    /// Apps the user added in Preferences; only these appear in the menu bar.
    static var trackedApps: [TrackedApp] {
        get {
            guard let data = defaults.data(forKey: "trackedApps"),
                  let apps = try? JSONDecoder().decode([TrackedApp].self, from: data) else { return [] }
            return apps
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "trackedApps") }
    }

    /// Show added apps always (badged or not) vs. only while they have a badge.
    static var showAllApps: Bool {
        get { defaults.bool(forKey: "showAllApps") }
        set { defaults.set(newValue, forKey: "showAllApps") }
    }

    /// Hide the app's own bell icon (per-app items remain).
    static var hideMainIcon: Bool {
        get { defaults.bool(forKey: "hideMainIcon") }
        set { defaults.set(newValue, forKey: "hideMainIcon") }
    }

    /// How often to poll the Dock, in seconds.
    static var refreshInterval: Double {
        get { let v = defaults.double(forKey: "refreshInterval"); return v > 0 ? v : 3.0 }
        set { defaults.set(newValue, forKey: "refreshInterval") }
    }
    static let refreshChoices: [Double] = [1, 2, 3, 5, 10]

    /// Menu bar icon edge length, in points.
    static var iconSize: Double {
        get { let v = defaults.double(forKey: "iconSize"); return v > 0 ? v : 18.0 }
        set { defaults.set(newValue, forKey: "iconSize") }
    }
    static let iconChoices: [(name: String, size: Double)] = [
        ("Small", 16), ("Medium", 18), ("Large", 22)
    ]
}

/// One status-bar item per shown Dock app: shows the app icon + its notification count.
final class AppStatusItem {
    let statusItem: NSStatusItem
    private var url: URL?
    private var appName = "App"
    var onPreferences: (() -> Void)?

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(handleClick)
        // Receive both left- and right-click so we can react differently.
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// Left-click opens the app; right-click (or Control-click) shows a menu.
    @objc private func handleClick() {
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
        if isSecondary {
            showContextMenu()
        } else {
            openApp()
        }
    }

    private func showContextMenu() {
        guard let button = statusItem.button else { return }
        let menu = NSMenu()

        let open = NSMenuItem(title: "Open \(appName)", action: #selector(openApp), keyEquivalent: "")
        open.target = self
        menu.addItem(open)

        let prefs = NSMenuItem(title: "Preferences…", action: #selector(openPreferences), keyEquivalent: "")
        prefs.target = self
        menu.addItem(prefs)

        let quit = NSMenuItem(title: "Quit \(appName)", action: #selector(quitApp), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func openPreferences() {
        onPreferences?()
    }

    @objc private func openApp() {
        if let url = url {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        guard let url = url, let bundleID = Bundle(url: url)?.bundleIdentifier else { return }
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            app.terminate()
        }
    }

    func update(icon: NSImage?, badge: String, url: URL?, name: String, iconSize: Double) {
        self.url = url
        self.appName = name
        guard let button = statusItem.button else { return }
        if let icon = icon {
            button.image = icon.resized(to: NSSize(width: iconSize, height: iconSize))
        }
        button.imagePosition = badge.isEmpty ? .imageOnly : .imageLeading
        button.title = badge.isEmpty ? "" : " " + badge
    }

    func remove() {
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainItem: NSStatusItem!
    private var appItems: [String: AppStatusItem] = [:]
    private var timer: Timer?
    private var mainMenu: NSMenu?
    private lazy var preferences: PreferencesWindowController = {
        let controller = PreferencesWindowController()
        controller.onChange = { [weak self] in self?.refresh() }
        return controller
    }()
    /// True once we've shown the "needs permission" state, so we can detect the
    /// moment access is granted and relaunch into a process that has live AX access.
    private var sawUnauthorized = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        mainItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        mainItem.button?.image = Self.menuBarIcon()
        mainItem.button?.target = self
        mainItem.button?.action = #selector(mainItemClicked)
        mainItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // React the instant the user changes Accessibility settings, rather than
        // waiting for the next refresh tick.
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(accessibilitySettingsChanged),
            name: NSNotification.Name("com.apple.accessibility.api"),
            object: nil)

        // Prompt for Accessibility access (required to read Dock badges).
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)

        refresh()
        restartTimer()
    }

    /// Fired when Accessibility settings change. TCC updates slightly after the
    /// notification, so re-check on a short delay.
    @objc private func accessibilitySettingsChanged() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refresh()
        }
    }

    /// Launch a fresh instance of ourselves and quit. Used right after access is
    /// granted so the new process starts with working AX API access.
    private func relaunchSelf() {
        timer?.invalidate()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    /// A monochrome *template* menu bar glyph: a filled bell with a notification
    /// badge dot (matching the app icon). Being a template, macOS tints it
    /// automatically for light/dark menu bars.
    private static func menuBarIcon() -> NSImage {
        let side: CGFloat = 18
        let image = NSImage(size: NSSize(width: side, height: side))
        image.lockFocus()

        // Filled bell, centered (same glyph as the app icon).
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        if let bell = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            let bh: CGFloat = 13
            let bw = bh * (bell.size.width / bell.size.height)
            bell.draw(in: NSRect(x: (side - bw) / 2, y: (side - bh) / 2 - 1, width: bw, height: bh))
        }

        // Notification badge at the upper right: punch a transparent ring so the
        // dot reads as separate, then fill the dot.
        let ctx = NSGraphicsContext.current
        let dot = NSRect(x: side - 6.5, y: side - 6.5, width: 6, height: 6)
        let ring = dot.insetBy(dx: -1.5, dy: -1.5)
        ctx?.compositingOperation = .clear
        NSBezierPath(ovalIn: ring).fill()
        ctx?.compositingOperation = .sourceOver
        NSColor.black.setFill()
        NSBezierPath(ovalIn: dot).fill()

        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Settings.refreshInterval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    @objc private func refresh() {
        guard AXIsProcessTrusted() else {
            sawUnauthorized = true
            showNeedsPermission()
            return
        }

        // Access was just granted while we were running — relaunch so this AX
        // access actually takes effect (macOS caches it per-process).
        if sawUnauthorized {
            relaunchSelf()
            return
        }

        let iconSize = Settings.iconSize
        let showAll = Settings.showAllApps

        // Decide which apps to show and their badge text ("" when unbadged).
        let tracked = Set(Settings.trackedApps.map(\.bundleID))
        let shown: [(app: DockApp, badge: String)] = DockReader.dockApps().compactMap { app in
            guard let id = app.bundleID, tracked.contains(id) else { return nil }
            var badge = app.badge?.trimmingCharacters(in: .whitespaces) ?? ""
            // Some apps report a bare dot, which isn't a real notification.
            if !badge.isEmpty, badge.allSatisfy({ "•●·∙⚫︎".contains($0) }) { badge = "" }
            if showAll { return (app, badge) }
            return badge.isEmpty ? nil : (app, badge)
        }

        var seen = Set<String>()
        var total = 0
        for entry in shown {
            seen.insert(entry.app.title)
            let item = appItems[entry.app.title] ?? {
                let created = AppStatusItem()
                created.onPreferences = { [weak self] in self?.preferences.show() }
                appItems[entry.app.title] = created
                return created
            }()
            item.update(icon: entry.app.icon, badge: entry.badge, url: entry.app.url,
                        name: entry.app.title, iconSize: iconSize)
            total += leadingInt(entry.badge)
        }

        // Remove status items for apps that should no longer be shown.
        for (title, item) in appItems where !seen.contains(title) {
            item.remove()
            appItems.removeValue(forKey: title)
        }

        mainItem.isVisible = !Settings.hideMainIcon
        updateMainMenu(total: total, shown: shown)
    }

    /// Re-opening the app (Finder/Spotlight) shows Preferences — the way back in
    /// when the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        preferences.show()
        return true
    }

    private func leadingInt(_ s: String) -> Int {
        Int(s.prefix { $0.isNumber }) ?? 0
    }

    private func updateMainMenu(total: Int, shown: [(app: DockApp, badge: String)]) {
        mainItem.button?.title = total > 0 ? " \(total)" : ""

        let menu = NSMenu()
        let badged = shown.filter { !$0.badge.isEmpty }
        if badged.isEmpty {
            menu.addItem(withTitle: Settings.trackedApps.isEmpty ? "No apps added — see Preferences" : "No notifications",
                         action: nil, keyEquivalent: "")
        } else {
            for entry in badged {
                let mi = NSMenuItem(title: "\(entry.app.title) — \(entry.badge)",
                                    action: #selector(openApp(_:)),
                                    keyEquivalent: "")
                mi.target = self
                mi.representedObject = entry.app.url
                mi.image = entry.app.icon?.resized(to: NSSize(width: 16, height: 16))
                menu.addItem(mi)
            }
        }
        menu.addItem(.separator())

        let prefsItem = NSMenuItem(title: "Preferences…", action: #selector(showPreferences), keyEquivalent: ",")
        prefsItem.target = self
        menu.addItem(prefsItem)
        menu.addItem(preferencesMenuItem(title: "Display"))
        let refreshItem = NSMenuItem(title: "Refresh Now", action: #selector(refresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)
        menu.addItem(NSMenuItem(title: "Quit",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        mainMenu = menu
    }

    /// Left-click shows the menu; right-click (or Control-click) opens Preferences.
    @objc private func mainItemClicked() {
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
        if isSecondary {
            preferences.show()
        } else if let menu = mainMenu {
            // Attach the menu just for this click so right-click can be intercepted.
            mainItem.menu = menu
            mainItem.button?.performClick(nil)
            mainItem.menu = nil
        }
    }

    @objc private func showPreferences() {
        preferences.show()
    }

    // MARK: - Preferences submenu

    private func preferencesMenuItem(title: String) -> NSMenuItem {
        let prefs = NSMenu()

        let showAll = NSMenuItem(title: "Always Show Added Apps",
                                 action: #selector(toggleShowAll),
                                 keyEquivalent: "")
        showAll.target = self
        showAll.state = Settings.showAllApps ? .on : .off
        prefs.addItem(showAll)

        prefs.addItem(.separator())
        prefs.addItem(sectionHeader("Refresh Interval"))
        for seconds in Settings.refreshChoices {
            let title = seconds == 1 ? "1 second" : "\(Int(seconds)) seconds"
            let item = NSMenuItem(title: title, action: #selector(setInterval(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = seconds
            item.state = (seconds == Settings.refreshInterval) ? .on : .off
            prefs.addItem(item)
        }

        prefs.addItem(.separator())
        prefs.addItem(sectionHeader("Icon Size"))
        for choice in Settings.iconChoices {
            let item = NSMenuItem(title: choice.name, action: #selector(setIconSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = choice.size
            item.state = (choice.size == Settings.iconSize) ? .on : .off
            prefs.addItem(item)
        }

        let root = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        root.submenu = prefs
        return root
    }

    private func sectionHeader(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func toggleShowAll() {
        Settings.showAllApps.toggle()
        refresh()
    }

    @objc private func setInterval(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? Double else { return }
        Settings.refreshInterval = seconds
        restartTimer()
        refresh()
    }

    @objc private func setIconSize(_ sender: NSMenuItem) {
        guard let size = sender.representedObject as? Double else { return }
        Settings.iconSize = size
        refresh()
    }

    @objc private func openApp(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Permission state

    private func showNeedsPermission() {
        appItems.values.forEach { $0.remove() }
        appItems.removeAll()

        mainItem.isVisible = true
        mainItem.button?.title = " Enable Accessibility"

        let menu = NSMenu()
        let info = NSMenuItem(title: "Grant Accessibility access in System Settings…",
                              action: #selector(openAccessibilitySettings),
                              keyEquivalent: "")
        info.target = self
        menu.addItem(info)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        mainMenu = menu
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

private extension NSImage {
    func resized(to size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        draw(in: NSRect(origin: .zero, size: size))
        image.unlockFocus()
        return image
    }
}
