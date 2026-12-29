import AppKit
import WebKit

/// Holds the web view of a preview, which only gets what `PreviewSchemeHandler` gives it.
///
/// Shows the file's plain text instead if the page stops responding or keeps crashing, or
/// if remote content can't be blocked.
/// Nothing can interrupt a script from outside, so a page that hangs is given up together
/// with its web view and that view's process.
@MainActor
final class PreviewView: NSView, WKNavigationDelegate {

    private(set) var webView: WKWebView
    /// The load of the current page, to tell its events from those of an earlier one.
    private(set) var currentNavigation: WKNavigation?
    /// Called when the plain text has replaced the page.
    var onFallback: (() -> Void)?

    private enum Stage { case page, reloadedPage, plainText, noticeOnly }

    private let handler: PreviewSchemeHandler
    private let configure: (WKWebView) -> Void
    private let responseTimeout: TimeInterval
    private var stage = Stage.page
    private var plainText = ""
    /// Identifies what the web view is showing, so that late callbacks are ignored.
    private var loadID = 0
    /// When the page was last asked for a sign of life, until it answers.
    private var unansweredSince: Date?

    /// `resources` is the folder with the page's scripts and styles. `configure` sets up
    /// the web view, and the one that takes its place when a page is loaded after a hang.
    init(resources: URL, responseTimeout: TimeInterval = 10, configure: @escaping (WKWebView) -> Void) {
        handler = PreviewSchemeHandler(resources: resources)
        self.responseTimeout = responseTimeout
        self.configure = configure
        webView = Self.makeWebView(handler: handler)
        super.init(frame: webView.frame)
        configure(webView)
        addWebView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private static func makeWebView(handler: PreviewSchemeHandler) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(handler, forURLScheme: PreviewURL.scheme)
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        #if DEBUG
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        #endif
        return WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
    }

    /// Loads a generated page. `plainText` is what to show if the page can't be.
    ///
    /// Every page gets a web view of its own, because the previous one may hang without
    /// anyone having noticed yet. `keepsWebView` avoids the flash of a new one, for a page
    /// that has just reacted to a click.
    func load(html: String, plainText: String, keepsWebView: Bool = false) {
        let hasPage = stage == .page || stage == .reloadedPage
        if handler.page != nil, !(keepsWebView && hasPage) {
            replaceWebView(with: Self.makeWebView(handler: handler))
            configure(webView)
        }
        stage = .page
        handler.page = (PreviewURL.page(), html)
        self.plainText = plainText
        currentNavigation = nil
        startWatching()
        let currentLoad = loadID
        RemoteContentBlocker.install(in: webView.configuration.userContentController) { [weak self] isBlocking in
            guard let self, self.loadID == currentLoad else { return }
            if isBlocking { self.loadPage() } else { self.showPlainText() }
        }
    }

    /// Call this when the web view's process has terminated. Reloads the page once:
    /// a file that crashes the process every time would loop forever.
    func recoverFromCrash() {
        if stage == .page {
            stage = .reloadedPage
            loadPage()
        } else {
            showPlainText()
        }
    }

    /// Whether a navigation leads to the current page, or to a place in it. No other may
    /// load, so that a script can't replace the page.
    func isPage(_ url: URL?) -> Bool {
        guard let url, let pageURL = handler.page?.url,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return false }
        components.fragment = nil
        return components.url == pageURL
    }

    private func loadPage() {
        guard let pageURL = handler.page?.url else { return }
        currentNavigation = webView.load(URLRequest(url: pageURL))
    }

    // MARK: - Plain text

    private func showPlainText() {
        // Even plain text can be too much. Then only the notice is left.
        let isTextUsable = stage != .plainText
        stage = isTextUsable ? .plainText : .noticeOnly
        NSLog("QuickMark: the page can't be shown, showing %@", isTextUsable ? "plain text" : "a notice")

        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let fallback = WKWebView(frame: bounds, configuration: config)
        fallback.navigationDelegate = self
        replaceWebView(with: fallback)
        currentNavigation = nil
        fallback.loadHTMLString(PlainTextPage.html(for: isTextUsable ? plainText : nil), baseURL: nil)
        startWatching()
        onFallback?()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if stage == .plainText { showPlainText() }
    }

    private func replaceWebView(with newWebView: WKWebView) {
        let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: webView) ?? false
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
        webView = newWebView
        addWebView()
        if hadFocus { window?.makeFirstResponder(newWebView) }
    }

    private func addWebView() {
        webView.frame = bounds
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
    }

    // MARK: - Watching

    private func startWatching() {
        loadID += 1
        unansweredSince = nil
        if stage != .noticeOnly { askForSignOfLife(load: loadID) }
    }

    /// Scripts run one after another, so an answer shows that none of them is stuck.
    /// Keeps asking for as long as the page is shown: switching to another page of a
    /// diagram can hang as well.
    private func askForSignOfLife(load: Int) {
        guard loadID == load else { return }
        let askedAt = Date()
        unansweredSince = askedAt
        webView.evaluateJavaScript("1") { [weak self] _, _ in
            guard let self, self.loadID == load else { return }
            self.unansweredSince = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.askForSignOfLife(load: load)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + responseTimeout) { [weak self] in
            guard let self, self.loadID == load, self.unansweredSince == askedAt else { return }
            self.showPlainText()
        }
    }
}
