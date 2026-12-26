import AppKit

/// A diagram in a window of its own, for reading only.
@objc(DrawioDocument)
final class DrawioDocument: NSDocument {

    nonisolated(unsafe) private var xml = ""

    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        xml = try FileUtilities.readFile(at: url)
    }

    override func makeWindowControllers() {
        let viewController = DiagramViewController()
        let window = NSWindow(contentViewController: viewController)
        window.setContentSize(NSSize(width: 800, height: 600))
        window.contentMinSize = NSSize(width: 300, height: 200)
        window.center()
        addWindowController(NSWindowController(window: window))

        viewController.show(xml: xml) { [weak viewController, weak window] error in
            if let error { NSLog("QuickMark: can't show the diagram: %@", error.localizedDescription) }
            guard let viewController, let window, viewController.preferredContentSize != .zero else { return }
            window.setContentSize(viewController.preferredContentSize)
            window.center()
        }
    }
}

final class DiagramViewController: DrawioViewController {

    /// The app shares the viewer inside the draw.io extension.
    override var resources: URL {
        let shared = Bundle.main.builtInPlugInsURL?
            .appendingPathComponent("QuickMarkDrawio.appex/Contents/Resources", isDirectory: true)
        guard let shared, FileManager.default.fileExists(atPath: shared.path) else { return super.resources }
        return shared
    }

    @objc func zoomIn(_ sender: Any?) { zoom(to: webView.magnification * 1.25) }
    @objc func zoomOut(_ sender: Any?) { zoom(to: webView.magnification / 1.25) }
    @objc func fitToWindow(_ sender: Any?) { zoom(to: 1) }

    private func zoom(to magnification: CGFloat) {
        let bounds = webView.bounds
        webView.setMagnification(min(max(magnification, 1), 8), centeredAt: CGPoint(x: bounds.midX, y: bounds.midY))
    }
}
