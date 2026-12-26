import Cocoa
import Quartz
import WebKit

@MainActor
class PreviewViewController: NSViewController, @preconcurrency QLPreviewingController, WKNavigationDelegate {

    private var previewView: PreviewView!

    override func loadView() {
        let bundle = Bundle(for: type(of: self))
        previewView = PreviewView(resources: bundle.resourceURL ?? bundle.bundleURL) { [weak self] webView in
            webView.navigationDelegate = self
        }
        view = previewView
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        loadViewIfNeeded()
        previewView.appearance = AppearancePreference.structured.nsAppearance
        do {
            let content = try FileUtilities.readFile(at: url)
            let html = Self.buildHTML(content: content, language: Self.language(for: url.pathExtension))
            previewView.load(html: html, plainText: content)
            handler(nil)
        } catch {
            handler(error)
        }
    }

    // MARK: - Language Detection

    nonisolated static func language(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "yml", "yaml": return "yaml"
        case "json": return "json"
        case "toml": return "toml"
        case "xml": return "xml"
        default: return "plaintext"
        }
    }

    // MARK: - HTML Builder

    nonisolated static func buildHTML(content: String, language: String) -> String {
        """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <link rel="stylesheet" href="\(PreviewURL.app("hljs-themes.css"))">
        <link rel="stylesheet" href="\(PreviewURL.app("structured-style.css"))">
        </head>
        <body>
        <pre><code class="language-\(language.htmlEscaped)">\(content.htmlEscaped)</code></pre>
        <script src="\(PreviewURL.app("highlight.min.js"))"></script>
        <script src="\(PreviewURL.app("structured-render.js"))"></script>
        </body>
        </html>
        """
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        // The page has no links, so nothing but the page itself should load
        let isAllowed = navigationAction.navigationType != .linkActivated
            && previewView.isPage(navigationAction.request.url)
        decisionHandler(isAllowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("QuickStructured: navigation failed: %@", error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("QuickStructured: provisional navigation failed: %@", error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("QuickStructured: WebContent process terminated")
        previewView.recoverFromCrash()
    }
}
