import AppKit

/// A diagram in a window of its own, for reading only.
@objc(DrawioDocument)
final class DrawioDocument: NSDocument {

    /// Where the next window goes, so that windows of the same size don't hide each other.
    private static var cascadePoint = NSPoint.zero

    nonisolated(unsafe) private var xml = ""
    private var shownXML = ""
    private weak var viewController: DiagramViewController?

    override nonisolated func read(from url: URL, ofType typeName: String) throws {
        xml = try FileUtilities.readFile(at: url)
    }

    override func makeWindowControllers() {
        let viewController = DiagramViewController()
        self.viewController = viewController
        let window = NSWindow(contentViewController: viewController)
        window.setContentSize(NSSize(width: 800, height: 600))
        window.contentMinSize = NSSize(width: 300, height: 200)
        window.initialFirstResponder = viewController.webView
        window.center()
        let windowController = NSWindowController(window: window)
        windowController.shouldCascadeWindows = false
        addWindowController(windowController)

        let initialFrame = window.frame
        shownXML = xml
        viewController.onMeasured = { [weak viewController, weak window] size in
            guard let viewController, let window else { return }
            viewController.onMeasured = nil
            // Leave a window alone that was moved, or that is a tab or in full screen
            guard window.frame == initialFrame, !window.styleMask.contains(.fullScreen),
                  (window.tabbedWindows?.count ?? 1) < 2 else { return }
            window.setContentSize(size)
            window.center()
            Self.cascadePoint = window.cascadeTopLeft(from: Self.cascadePoint)
        }
        viewController.show(xml: xml) { error in
            if let error { NSLog("QuickMark: can't show the diagram: %@", error.localizedDescription) }
        }
    }

    /// Also called when the file is opened again, perhaps because it has changed.
    override func showWindows() {
        super.showWindows()
        guard let fileURL, let current = try? FileUtilities.readFile(at: fileURL), current != shownXML else { return }
        xml = current
        shownXML = current
        viewController?.show(xml: current) { _ in }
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

    /// The window size that fits the current diagram.
    private(set) var measuredSize: CGSize?
    var onMeasured: ((CGSize) -> Void)?

    /// The document decides about its window. The preferred size stays unset, because AppKit
    /// may resize a window to it, even one that the user has moved.
    override func makeRoom(for size: CGSize) {
        measuredSize = size
        onMeasured?(size)
    }

    @objc func zoomIn(_ sender: Any?) { zoom(to: webView.magnification * 1.25) }
    @objc func zoomOut(_ sender: Any?) { zoom(to: webView.magnification / 1.25) }
    @objc func fitToWindow(_ sender: Any?) { zoom(to: 1) }

    private func zoom(to magnification: CGFloat) {
        let bounds = webView.bounds
        webView.setMagnification(min(max(magnification, 1), 8), centeredAt: CGPoint(x: bounds.midX, y: bounds.midY))
    }
}
