import Cocoa
import Quartz
import WebKit

@MainActor
class PreviewViewController: NSViewController, @preconcurrency QLPreviewingController {

    private var previewView: PreviewView!
    nonisolated(unsafe) private var tempFileURL: URL?
    private static let tempFilePrefix = "quickmark-"

    deinit {
        if let temp = tempFileURL { try? FileManager.default.removeItem(at: temp) }
    }

    override func loadView() {
        FileUtilities.cleanupStaleTempFiles(prefix: Self.tempFilePrefix)
        previewView = PreviewView { [weak self] in
            let config = WKWebViewConfiguration()
            config.preferences.javaScriptCanOpenWindowsAutomatically = false
            #if DEBUG
            config.preferences.setValue(true, forKey: "developerExtrasEnabled")
            #endif
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
            webView.navigationDelegate = self
            webView.uiDelegate = self
            return webView
        }
        self.view = previewView
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        previewView.appearance = AppearancePreference.markdown.nsAppearance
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
        previewView.load(page: tempFile, plainText: markdown)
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
        openLink(url)
    }

    private func openLink(_ url: URL) {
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
        previewView.recoverFromCrash()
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
        if let url = navigationAction.request.url { openLink(url) }
        return nil
    }
}
