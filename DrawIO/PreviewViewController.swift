import Cocoa
import Quartz
import WebKit

@MainActor
class PreviewViewController: NSViewController, @preconcurrency QLPreviewingController, WKNavigationDelegate, WKUIDelegate {

    private var webView: WKWebView!
    private var contentSize: CGSize = .zero
    /// The view size and magnification of the last automatic fit.
    private var fittedViewSize: CGSize = .zero
    private var fittedMagnification: CGFloat = 1
    /// Identifies the current file, so that callbacks for an earlier one are ignored.
    private var loadID = 0
    private var hasReloadedAfterCrash = false
    nonisolated(unsafe) private var completionHandler: ((Error?) -> Void)?
    nonisolated(unsafe) private var tempFileURL: URL?
    private static let tempFilePrefix = "quickdrawio-"
    /// How long to wait for the diagram before showing whatever there is.
    private static let renderTimeout: TimeInterval = 5

    deinit {
        // Complete any pending handler so QuickLook doesn't hang if dismissed mid-load.
        // Capture and nil out before dispatching to avoid any ambiguity about ownership.
        let pendingHandler = completionHandler
        completionHandler = nil
        if let pendingHandler {
            DispatchQueue.main.async { pendingHandler(nil) }
        }
        if let temp = tempFileURL { try? FileManager.default.removeItem(at: temp) }
    }

    override func loadView() {
        FileUtilities.cleanupStaleTempFiles(prefix: Self.tempFilePrefix)
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        #if DEBUG
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        #endif
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsMagnification = true
        // Hidden until content is measured and scaled to prevent flash
        webView.alphaValue = 0
        self.view = webView
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        // QuickLook can reuse the controller: complete the request this one replaces
        completionHandler?(nil)
        completionHandler = nil
        loadID += 1
        contentSize = .zero
        hasReloadedAfterCrash = false
        webView.magnification = 1
        webView.alphaValue = 0
        webView.appearance = AppearancePreference.drawio.nsAppearance

        do {
            let xml = try FileUtilities.readFile(at: url)
            let bundle = Bundle(for: type(of: self))

            let viewerURLs = MxGraphHelper.viewerScriptNames.compactMap { bundle.url(forResource: $0, withExtension: "js") }
            guard viewerURLs.count == MxGraphHelper.viewerScriptNames.count else {
                let error = NSError(domain: "com.phrontizo.QuickMark.QuickMarkDrawio", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "The draw.io viewer is missing from the bundle"])
                handler(error)
                return
            }

            let html = MxGraphHelper.buildHTML(xml: xml, viewerURLs: viewerURLs)

            if let old = tempFileURL { try? FileManager.default.removeItem(at: old) }
            let tempFile = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(Self.tempFilePrefix)\(UUID().uuidString).html")
            try html.write(to: tempFile, atomically: true, encoding: .utf8)
            tempFileURL = tempFile
            // Defer completion until diagram is measured so QuickLook
            // gets the right preferredContentSize before showing the window.
            self.completionHandler = handler
            let currentLoad = loadID
            RemoteContentBlocker.install(in: webView.configuration.userContentController) { [weak self] in
                guard let self, self.loadID == currentLoad else { return }
                self.webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
            }

            // The page may never answer, for example if a script in it hangs
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.renderTimeout) { [weak self] in
                guard let self, self.loadID == currentLoad, self.completionHandler != nil else { return }
                NSLog("QuickDrawio: timed out waiting for the diagram")
                self.finish()
            }
        } catch {
            handler(error)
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
            let isAllowed = LinkPolicy.isPreviewPage(navigationAction.request.url, tempFile: tempFileURL)
            decisionHandler(isAllowed ? .allow : .cancel)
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
        guard completionHandler != nil else { return }
        pollForDiagram(load: loadID)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    private func navigationFailed(_ error: Error) {
        // Loading another file cancels the previous load; that is not a failure of the new one
        if (error as? URLError)?.code == .cancelled { return }
        NSLog("QuickDrawio: navigation failed: %@", error.localizedDescription)
        finish(error: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("QuickDrawio: WebContent process terminated")
        // Complete any pending handler so QuickLook doesn't hang waiting
        finish()
        // Reload once: a diagram that crashes the process every time would loop forever
        if let temp = tempFileURL, !hasReloadedAfterCrash {
            hasReloadedAfterCrash = true
            webView.loadFileURL(temp, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        }
    }

    // MARK: - Sizing

    /// Checks every 50ms for the rendered diagram, until it has a size or
    /// `renderTimeout` completes the request.
    private func pollForDiagram(load: Int) {
        webView.evaluateJavaScript(MxGraphHelper.measureScript) { [weak self] result, error in
            guard let self, self.loadID == load, self.completionHandler != nil else { return }
            #if DEBUG
            if let error = error {
                NSLog("QuickDrawio: JS evaluation error: %@", error.localizedDescription)
            }
            #endif
            if let size = result as? [Double], size.count == 2 {
                self.applyDiagramSize(width: size[0], height: size[1])
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.pollForDiagram(load: load)
                }
            }
        }
    }

    private func applyDiagramSize(width: CGFloat, height: CGFloat) {
        contentSize = CGSize(width: width, height: height)

        // Tell QuickLook the ideal window size: not too small to be useful,
        // and capped at screen bounds
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1200, height: 900)
        preferredContentSize = CGSize(
            width: min(max(width + 20, 400), screen.width * 0.8),
            height: min(max(height + 20, 300), screen.height * 0.8))

        // Scale once QuickLook has had a chance to resize the view, then show it
        let currentLoad = loadID
        DispatchQueue.main.async { [weak self] in
            guard let self, self.loadID == currentLoad else { return }
            self.fitDiagram()
            self.webView.alphaValue = 1
        }

        // Signal QuickLook that the preview is ready (with correct size set)
        let pendingHandler = completionHandler
        completionHandler = nil
        pendingHandler?(nil)
    }

    /// Shrinks the diagram to fit the view.
    private func fitDiagram() {
        let viewSize = view.bounds.size
        guard contentSize.width > 0, contentSize.height > 0,
              viewSize.width > 0, viewSize.height > 0 else { return }
        fittedViewSize = viewSize
        fittedMagnification = min(viewSize.width / contentSize.width, viewSize.height / contentSize.height, 1)
        webView.magnification = fittedMagnification
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // Re-fit on window resize, unless the user has zoomed
        guard view.bounds.size != fittedViewSize,
              abs(webView.magnification - fittedMagnification) < 0.01 else { return }
        fitDiagram()
    }

}
