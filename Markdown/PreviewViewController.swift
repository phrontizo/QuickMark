import Cocoa
import Quartz
import WebKit

@MainActor
class PreviewViewController: NSViewController, @preconcurrency QLPreviewingController {

    private var previewView: PreviewView!

    override func loadView() {
        let bundle = Bundle(for: type(of: self))
        previewView = PreviewView(resources: bundle.resourceURL ?? bundle.bundleURL) { [weak self] webView in
            webView.navigationDelegate = self
            webView.uiDelegate = self
        }
        view = previewView
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        loadViewIfNeeded()
        previewView.appearance = AppearancePreference.markdown.nsAppearance
        preferredContentSize = NSSize(width: 1100, height: 800)
        do {
            try renderMarkdown(at: url)
            handler(nil)
        } catch {
            handler(error)
        }
    }

    private func renderMarkdown(at url: URL, isLinked: Bool = false) throws {
        // A link to another document can carry a fragment, which isn't part of its path
        let documentURL = MarkdownProcessor.documentURL(for: URL(fileURLWithPath: url.path))
        let markdown = try MarkdownProcessor.readFile(at: documentURL)
        let baseURL = documentURL.deletingLastPathComponent()
        let processed = MarkdownProcessor.process(markdown, baseURL: baseURL)
        let html = HTMLBuilder.build(markdown: processed, directory: baseURL, initialAnchor: url.fragment)
        previewView.load(html: html, plainText: markdown, keepsWebView: isLinked)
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
            decisionHandler(previewView.isPage(navigationAction.request.url) ? .allow : .cancel)
            return
        }

        decisionHandler(.cancel)
        openLink(url)
    }

    private func openLink(_ url: URL) {
        switch LinkPolicy.action(for: url) {
        case .renderMarkdown(let fileURL):
            do {
                try renderMarkdown(at: fileURL, isLinked: true)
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
