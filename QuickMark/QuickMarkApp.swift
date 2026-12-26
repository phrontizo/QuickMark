import AppKit
import SwiftUI

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private lazy var settingsWindow: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: ContentView()))
        window.title = "QuickMark"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.center()
        return window
    }()

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.mainMenu = MainMenu.make()
        // The application doesn't keep its delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    @objc func showSettings(_ sender: Any?) {
        settingsWindow.makeKeyAndOrderFront(sender)
    }

    /// Called when QuickMark starts without a diagram, or is activated without a window.
    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        showSettings(nil)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
