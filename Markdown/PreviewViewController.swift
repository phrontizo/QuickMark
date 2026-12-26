import Cocoa
import Quartz
import WebKit

@MainActor
class PreviewViewController: NSViewController, @preconcurrency QLPreviewingController {

    private var webView: WKWebView!
    nonisolated(unsafe) private var tempFileURL: URL?
    private var hasReloadedAfterCrash = false
    private static let tempFilePrefix = "quickmark-"

    deinit {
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
        self.view = webView
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        webView.appearance = AppearancePreference.markdown.nsAppearance
        preferredContentSize = NSSize(width: 1100, height: 800)
        do {
            try renderMarkdown(at: url)
            handler(nil)
        } catch {
            handler(error)
        }
    }

    private func renderMarkdown(at url: URL) throws {
        // A link to another document can carry a fragment, which isn't part of its path
        let documentURL = MarkdownProcessor.documentURL(for: URL(fileURLWithPath: url.path))
        let markdown = try MarkdownProcessor.readFile(at: documentURL)
        let baseURL = documentURL.deletingLastPathComponent()
        let processed = MarkdownProcessor.process(markdown, baseURL: baseURL)
        let bundle = Bundle(for: type(of: self))
        let html = HTMLBuilder.build(
            markdown: processed, bundle: bundle, baseHref: baseURL.absoluteString, initialAnchor: url.fragment)

        // Write to temp file and use loadFileURL instead of loadHTMLString,
        // because loadHTMLString doesn't grant WKWebView access to local
        // file resources (images, SVGs) in a sandboxed extension.
        if let old = tempFileURL { try? FileManager.default.removeItem(at: old) }
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(Self.tempFilePrefix)\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        tempFileURL = tempFile
        hasReloadedAfterCrash = false
        RemoteContentBlocker.install(in: webView.configuration.userContentController) { [weak self] in
            // Another document may have replaced this one in the meantime
            guard let self, self.tempFileURL == tempFile else { return }
            self.webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        }
    }

}

extension PreviewViewController: WKNavigationDelegate {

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

        switch LinkPolicy.action(for: url) {
        case .renderMarkdown(let fileURL):
            do {
                try renderMarkdown(at: fileURL)
            } catch {
                NSLog("QuickMarkPreview: failed to render linked markdown: %@", error.localizedDescription)
            }
        case .openExternal(let externalURL):
            NSWorkspace.shared.open(externalURL)
        case .block:
            break
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("QuickMarkPreview: navigation failed: %@", error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("QuickMarkPreview: provisional navigation failed: %@", error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("QuickMarkPreview: WebContent process terminated")
        // Reload once: a document that crashes the process every time would loop forever
        if let temp = tempFileURL, !hasReloadedAfterCrash {
            hasReloadedAfterCrash = true
            webView.loadFileURL(temp, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        }
    }
}

extension PreviewViewController: WKUIDelegate {

    /// Shape links in draw.io diagrams open through window.open, which needs a click
    /// because `javaScriptCanOpenWindowsAutomatically` is off.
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
}
