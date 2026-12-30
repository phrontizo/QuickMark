import AppKit
import WebKit

/// Shows a draw.io diagram. The base of the Quick Look preview and of QuickMark's own window.
@MainActor
class DrawioViewController: NSViewController, WKNavigationDelegate, WKUIDelegate {

    /// The folder with the draw.io viewer.
    var resources: URL {
        let bundle = Bundle(for: type(of: self))
        return bundle.resourceURL ?? bundle.bundleURL
    }

    private var previewView: PreviewView!
    var webView: WKWebView { previewView.webView }
    /// Identifies the current file, so that callbacks for an earlier one are ignored.
    private var loadID = 0
    nonisolated(unsafe) private var completionHandler: ((Error?) -> Void)?
    /// Until when to keep asking for the size of the diagram, while it has none.
    private var measuringDeadline: Date?
    /// How long to wait for the diagram before showing whatever there is.
    static var renderTimeout: TimeInterval = 5

    deinit {
        // Complete any pending handler so QuickLook doesn't hang if dismissed mid-load.
        // Capture and nil out before dispatching to avoid any ambiguity about ownership.
        let pendingHandler = completionHandler
        completionHandler = nil
        if let pendingHandler {
            DispatchQueue.main.async { pendingHandler(nil) }
        }
    }

    override func loadView() {
        previewView = PreviewView(resources: resources) { [weak self] webView in
            webView.navigationDelegate = self
            webView.uiDelegate = self
            webView.allowsMagnification = true
            // Hidden until content is measured and scaled to prevent flash
            webView.alphaValue = 0
        }
        previewView.onFallback = { [weak self] in
            self?.measuringDeadline = nil
            self?.finish()
        }
        view = previewView
    }

    /// Makes room for the diagram once its size is known, which can be after `completion`.
    /// Quick Look follows the preferred size.
    func makeRoom(for size: CGSize) {
        preferredContentSize = size
    }

    /// Shows a diagram. Calls `completion` once it has been measured, or after a few seconds
    /// without a result.
    func show(xml: String, completion: @escaping (Error?) -> Void) {
        loadViewIfNeeded()
        // QuickLook can reuse the controller: complete the request this one replaces
        completionHandler?(nil)
        completionHandler = completion
        loadID += 1
        measuringDeadline = nil
        previewView.appearance = AppearancePreference.drawio.nsAppearance
        previewView.load(html: MxGraphHelper.buildHTML(xml: xml), plainText: xml)

        // The page may never answer, for example if a script in it hangs
        let currentLoad = loadID
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.renderTimeout) { [weak self] in
            guard let self, self.loadID == currentLoad, self.completionHandler != nil else { return }
            NSLog("QuickDrawio: timed out waiting for the diagram")
            self.finish()
        }
    }

    /// Shows the web view and completes the pending QuickLook request, if any.
    private func finish(error: Error? = nil) {
        let pendingHandler = completionHandler
        completionHandler = nil
        pendingHandler?(error)
        webView.alphaValue = 1
    }

    // MARK: - Navigation

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard navigationAction.navigationType == .linkActivated,
              let url = navigationAction.request.url else {
            decisionHandler(previewView.isPage(navigationAction.request.url) ? .allow : .cancel)
            return
        }
        decisionHandler(.cancel)
        if case .openExternal(let externalURL) = LinkPolicy.action(for: url) {
            NSWorkspace.shared.open(externalURL)
        }
    }

    /// Links on shapes open through window.open, which needs a click because
    /// `javaScriptCanOpenWindowsAutomatically` is off.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url,
           case .openExternal(let externalURL) = LinkPolicy.action(for: url) {
            NSWorkspace.shared.open(externalURL)
        }
        return nil
    }

    /// Starts measuring here rather than in `didFinish`, which waits for every
    /// image in the page to load.
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard measuringDeadline == nil, navigation === previewView.currentNavigation else { return }
        measuringDeadline = Date().addingTimeInterval(60)
        pollForDiagram(load: loadID)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(navigation, error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(navigation, error)
    }

    private func navigationFailed(_ navigation: WKNavigation?, _ error: Error) {
        guard let currentNavigation = previewView.currentNavigation, navigation === currentNavigation else { return }
        if (error as? URLError)?.code == .cancelled { return }
        NSLog("QuickDrawio: navigation failed: %@", error.localizedDescription)
        measuringDeadline = nil
        finish(error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("QuickDrawio: WebContent process terminated")
        // Complete any pending handler so QuickLook doesn't hang waiting
        finish()
        previewView.recoverFromCrash()
    }

    // MARK: - Sizing

    /// Checks every 50ms for the rendered diagram until it has a size, and less often once
    /// `renderTimeout` has completed the request. A late diagram still has to be scaled.
    private func pollForDiagram(load: Int) {
        webView.evaluateJavaScript(MxGraphHelper.measureScript) { [weak self] result, error in
            guard let self, self.loadID == load, let deadline = self.measuringDeadline else { return }
            #if DEBUG
            if let error = error {
                NSLog("QuickDrawio: JS evaluation error: %@", error.localizedDescription)
            }
            #endif
            if let size = result as? [Double], size.count == 2 {
                self.applyDiagramSize(width: size[0], height: size[1])
            } else if Date() < deadline {
                let interval = self.completionHandler == nil ? 0.5 : 0.05
                DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [weak self] in
                    self?.pollForDiagram(load: load)
                }
            }
        }
    }

    private func applyDiagramSize(width: CGFloat, height: CGFloat) {
        measuringDeadline = nil
        // The ideal window size: not too small to be useful,
        // and capped at screen bounds
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 900)
        makeRoom(for: CGSize(
            width: min(max(width + 20, 400), screen.width * 0.8),
            height: min(max(height + 20, 300), screen.height * 0.8)))

        // Scale once QuickLook has had a chance to resize the view, then show it.
        // The page follows later size changes itself.
        let currentLoad = loadID
        DispatchQueue.main.async { [weak self] in
            guard let self, self.loadID == currentLoad else { return }
            self.webView.evaluateJavaScript(MxGraphHelper.fitScript) { [weak self] _, _ in
                guard let self, self.loadID == currentLoad else { return }
                self.webView.alphaValue = 1
            }
        }

        // Signal QuickLook that the preview is ready (with correct size set)
        let pendingHandler = completionHandler
        completionHandler = nil
        pendingHandler?(nil)
    }
}
