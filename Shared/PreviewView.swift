import AppKit
import WebKit

/// Holds the web view of a preview, and shows the file's plain text instead if the page
/// stops responding or keeps crashing. Nothing can interrupt a script from outside, so a
/// page that hangs is given up together with its web view and that view's process.
@MainActor
final class PreviewView: NSView, WKNavigationDelegate {

    private(set) var webView: WKWebView
    /// The load of the current page, to tell its events from those of an earlier one.
    private(set) var currentNavigation: WKNavigation?
    /// Called when the plain text has replaced the page.
    var onFallback: (() -> Void)?

    private enum Stage { case page, reloadedPage, plainText, noticeOnly }

    private let makeWebView: () -> WKWebView
    private let responseTimeout: TimeInterval
    private var stage = Stage.page
    private var pageURL: URL?
    private var plainText = ""
    /// Identifies what the web view is showing, so that late callbacks are ignored.
    private var loadID = 0
    /// When the page was last asked for a sign of life, until it answers.
    private var unansweredSince: Date?

    /// `makeWebView` is called again when a new page is loaded after a hang.
    init(responseTimeout: TimeInterval = 10, makeWebView: @escaping () -> WKWebView) {
        self.responseTimeout = responseTimeout
        self.makeWebView = makeWebView
        webView = makeWebView()
        super.init(frame: webView.frame)
        addWebView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Loads a generated page. `plainText` is what to show if the page can't be.
    func load(page: URL, plainText: String) {
        let isStuck = unansweredSince.map { Date().timeIntervalSince($0) > 1 } ?? false
        if isStuck || stage == .plainText || stage == .noticeOnly {
            replaceWebView(with: makeWebView())
        }
        stage = .page
        pageURL = page
        self.plainText = plainText
        currentNavigation = nil
        startWatching()
        let currentLoad = loadID
        RemoteContentBlocker.install(in: webView.configuration.userContentController) { [weak self] in
            guard let self, self.loadID == currentLoad else { return }
            self.loadPage()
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

    private func loadPage() {
        guard let pageURL else { return }
        // Read access to "/" is for the document's images; the sandbox makes it read-only
        currentNavigation = webView.loadFileURL(pageURL, allowingReadAccessTo: URL(fileURLWithPath: "/"))
    }

    // MARK: - Plain text

    private func showPlainText() {
        // Even plain text can be too much. Then only the notice is left.
        let isTextUsable = stage != .plainText
        stage = isTextUsable ? .plainText : .noticeOnly
        NSLog("QuickMark: the page doesn't respond, showing %@", isTextUsable ? "plain text" : "a notice")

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
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
        webView = newWebView
        addWebView()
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
