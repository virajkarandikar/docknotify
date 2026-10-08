import AppKit
import ApplicationServices

/// A single application item in the Dock, along with its badge (notification) count.
struct DockApp {
    let title: String
    let badge: String?
    let url: URL?

    var bundleID: String? {
        url.flatMap { Bundle(url: $0)?.bundleIdentifier }
    }

    /// The app's icon, loaded from disk.
    var icon: NSImage? {
        guard let url = url else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

/// Reads the Dock's application items and their badge counts via the Accessibility API.
///
/// macOS provides no public API to read another application's Dock badge. The Dock,
/// however, exposes each item's badge text through the `AXStatusLabel` accessibility
/// attribute, which is what we query here.
enum DockReader {
    private static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
            return nil
        }
        return value
    }

    static func dockApps() -> [DockApp] {
        guard let dock = NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.apple.dock")
            .first
        else {
            return []
        }

        let axDock = AXUIElementCreateApplication(dock.processIdentifier)
        guard let topChildren = attribute(axDock, kAXChildrenAttribute as String) as? [AXUIElement] else {
            return []
        }

        // The Dock's app icons live inside an AXList child.
        var items: [AXUIElement] = []
        for child in topChildren {
            let role = attribute(child, kAXRoleAttribute as String) as? String
            if role == (kAXListRole as String),
               let listItems = attribute(child, kAXChildrenAttribute as String) as? [AXUIElement] {
                items.append(contentsOf: listItems)
            }
        }

        var result: [DockApp] = []
        for item in items {
            // Only real application items — skip folders, separators, Trash, etc.
            let subrole = attribute(item, kAXSubroleAttribute as String) as? String
            guard subrole == "AXApplicationDockItem" else { continue }

            let title = attribute(item, kAXTitleAttribute as String) as? String ?? "App"
            let badge = attribute(item, "AXStatusLabel") as? String
            let url = (attribute(item, "AXURL") as? NSURL) as URL?
            result.append(DockApp(title: title, badge: badge, url: url))
        }
        return result
    }
}
