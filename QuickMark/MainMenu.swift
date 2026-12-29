import AppKit

/// The menu bar. Actions without a target go to whichever object in the front window,
/// the document controller or the app delegate handles them.
@MainActor
enum MainMenu {

    static func make() -> NSMenu {
        let menu = NSMenu()
        menu.addSubmenu("QuickMark", [
            item("About QuickMark", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings\u{2026}", #selector(AppDelegate.showSettings(_:)), key: ","),
            .separator(),
            item("Hide QuickMark", #selector(NSApplication.hide(_:)), key: "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), key: "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit QuickMark", #selector(NSApplication.terminate(_:)), key: "q"),
        ])

        let recentItem = item("Open Recent", nil)
        recentItem.submenu = NSMenu(title: "Open Recent")
        recentItem.submenu?.delegate = RecentDocumentsMenu.shared
        menu.addSubmenu("File", [
            item("Open\u{2026}", #selector(NSDocumentController.openDocument(_:)), key: "o"),
            recentItem,
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), key: "w"),
        ])
        menu.addSubmenu("Edit", [
            item("Copy", #selector(NSText.copy(_:)), key: "c"),
            item("Select All", #selector(NSText.selectAll(_:)), key: "a"),
        ])
        // On many keyboards "+" needs Shift, but Command-= should zoom in as well
        let zoomInWithoutShift = item("Zoom In", #selector(DiagramViewController.zoomIn(_:)), key: "=")
        zoomInWithoutShift.isHidden = true
        zoomInWithoutShift.allowsKeyEquivalentWhenHidden = true
        menu.addSubmenu("View", [
            item("Zoom In", #selector(DiagramViewController.zoomIn(_:)), key: "+"),
            zoomInWithoutShift,
            item("Zoom Out", #selector(DiagramViewController.zoomOut(_:)), key: "-"),
            item("Fit to Window", #selector(DiagramViewController.fitToWindow(_:)), key: "0"),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), key: "f", [.command, .control]),
        ])
        let windowMenu = menu.addSubmenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApplication.shared.windowsMenu = windowMenu
        return menu
    }

    private static func item(
        _ title: String, _ action: Selector?, key: String = "", _ modifiers: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}

private extension NSMenu {
    @discardableResult
    func addSubmenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
        let submenu = NSMenu(title: title)
        submenu.items = items
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        addItem(item)
        return submenu
    }
}

/// Fills the Open Recent menu, which AppKit only does for menus from a nib file.
@MainActor
private final class RecentDocumentsMenu: NSObject, NSMenuDelegate {

    static let shared = RecentDocumentsMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs
        for url in urls {
            let item = NSMenuItem(title: FileManager.default.displayName(atPath: url.path),
                                  action: #selector(openRecent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            menu.addItem(item)
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        menu.addItem(NSMenuItem(title: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)),
                                keyEquivalent: ""))
    }

    @objc private func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApplication.shared.presentError(error) }
        }
    }
}
