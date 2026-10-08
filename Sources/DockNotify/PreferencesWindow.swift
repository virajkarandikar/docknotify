import AppKit
import ApplicationServices
import ServiceManagement

/// An app the user chose to show in the menu bar.
struct TrackedApp: Codable, Equatable {
    let bundleID: String
    let name: String
}

/// Preferences window: manage which Dock apps get their own menu bar item.
final class PreferencesWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let table = NSTableView()
    private let addButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let removeButton = NSButton(title: "Remove", target: nil, action: nil)
    private let alwaysShow = NSButton(checkboxWithTitle: "Show added apps even when they have no notifications",
                                      target: nil, action: nil)
    private let hideIcon = NSButton(checkboxWithTitle: "Hide DockNotify's own icon in the menu bar",
                                    target: nil, action: nil)
    private let launchAtLogin = NSButton(checkboxWithTitle: "Start DockNotify at login",
                                         target: nil, action: nil)
    private let intervalPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let iconSizePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var apps: [TrackedApp] = []

    /// Called after any change so the menu bar can update immediately.
    var onChange: (() -> Void)?

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 440),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "DockNotify Preferences"
        window.isReleasedWhenClosed = false
        self.init(window: window)
        buildUI()
        window.center()
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let label = NSTextField(labelWithString: "Apps shown in the menu bar:")

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 24
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        addButton.addItem(withTitle: "Add App")
        addButton.menu?.delegate = self
        removeButton.target = self
        removeButton.action = #selector(removeSelected)
        alwaysShow.target = self
        alwaysShow.action = #selector(toggleAlwaysShow)
        for seconds in Settings.refreshChoices {
            intervalPopup.addItem(withTitle: seconds == 1 ? "1 second" : "\(Int(seconds)) seconds")
        }
        intervalPopup.target = self
        intervalPopup.action = #selector(intervalChanged)
        for choice in Settings.iconChoices { iconSizePopup.addItem(withTitle: choice.name) }
        iconSizePopup.target = self
        iconSizePopup.action = #selector(iconSizeChanged)
        let intervalRow = NSStackView(views: [NSTextField(labelWithString: "Refresh interval:"), intervalPopup])
        let iconRow = NSStackView(views: [NSTextField(labelWithString: "Icon size:"), iconSizePopup])
        launchAtLogin.target = self
        launchAtLogin.action = #selector(toggleLaunchAtLogin)
        hideIcon.target = self
        hideIcon.action = #selector(toggleHideIcon)

        let hint = NSTextField(wrappingLabelWithString:
            "Only apps in your Dock can be tracked, since badges are read from the Dock. If the icon is hidden, reopen DockNotify or right-click an app's icon to get back here.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        let buttons = NSStackView(views: [addButton, removeButton])
        buttons.spacing = 8
        let stack = NSStackView(views: [label, scroll, buttons, alwaysShow, hideIcon, launchAtLogin, intervalRow, iconRow, hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hint.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    func show() {
        reload()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func reload() {
        apps = Settings.trackedApps
        alwaysShow.state = Settings.showAllApps ? .on : .off
        hideIcon.state = Settings.hideMainIcon ? .on : .off
        intervalPopup.selectItem(at: Settings.refreshChoices.firstIndex(of: Settings.refreshInterval) ?? 2)
        iconSizePopup.selectItem(at: Settings.iconChoices.firstIndex { $0.size == Settings.iconSize } ?? 1)
        launchAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
        table.reloadData()
        removeButton.isEnabled = table.selectedRow >= 0
    }

    // MARK: - Actions

    @objc private func removeSelected() {
        let row = table.selectedRow
        guard row >= 0, row < apps.count else { return }
        apps.remove(at: row)
        Settings.trackedApps = apps
        reload()
        onChange?()
    }

    @objc private func toggleAlwaysShow() {
        Settings.showAllApps = alwaysShow.state == .on
        onChange?()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if launchAtLogin.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
        // Reflect what actually happened (e.g. registration can fail or need approval).
        launchAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func intervalChanged() {
        let i = intervalPopup.indexOfSelectedItem
        guard Settings.refreshChoices.indices.contains(i) else { return }
        Settings.refreshInterval = Settings.refreshChoices[i]
        onChange?()
    }

    @objc private func iconSizeChanged() {
        let i = iconSizePopup.indexOfSelectedItem
        guard Settings.iconChoices.indices.contains(i) else { return }
        Settings.iconSize = Settings.iconChoices[i].size
        onChange?()
    }

    @objc private func toggleHideIcon() {
        Settings.hideMainIcon = hideIcon.state == .on
        onChange?()
    }

    @objc private func addApp(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? TrackedApp, !apps.contains(app) else { return }
        apps.append(app)
        Settings.trackedApps = apps
        reload()
        onChange?()
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { apps.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let text = NSTextField(labelWithString: apps[row].name)
        text.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(text)
        cell.textField = text
        var leading = text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4)
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: apps[row].bundleID) {
            let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: url.path))
            icon.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(icon)
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 18),
                icon.heightAnchor.constraint(equalToConstant: 18),
            ])
            leading = text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6)
        }
        NSLayoutConstraint.activate([leading, text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        removeButton.isEnabled = table.selectedRow >= 0
    }
}

// MARK: - Add-app menu (populated from the Dock each time it opens)

extension PreferencesWindowController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        // Keep item 0: the pull-down's title.
        while menu.numberOfItems > 1 { menu.removeItem(at: 1) }
        let candidates = DockReader.dockApps()
            .compactMap { app -> TrackedApp? in
                guard let id = app.bundleID else { return nil }
                return TrackedApp(bundleID: id, name: app.title)
            }
            .filter { !apps.contains($0) }
        if candidates.isEmpty {
            let none = NSMenuItem(title: AXIsProcessTrusted() ? "No more Dock apps" : "Grant Accessibility access first",
                                  action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
            return
        }
        for app in candidates {
            let item = NSMenuItem(title: app.name, action: #selector(addApp(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            menu.addItem(item)
        }
    }
}
