import WebKit
import XCTest

/// Loads generated pages the way the extensions do, in a window on screen.
@MainActor
class PageTestCase: XCTestCase, WKNavigationDelegate {

    var previewView: PreviewView!
    var webView: WKWebView { previewView.webView }
    private var window: NSWindow!
    private var pageLoaded: XCTestExpectation?

    static let testFiles = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // QuickMarkTests/
        .deletingLastPathComponent()  // project root
        .appendingPathComponent("TestFiles", isDirectory: true)

    override func setUp() {
        super.setUp()
        let bundle = Bundle(for: PageTestCase.self)
        previewView = PreviewView(resources: bundle.resourceURL ?? bundle.bundleURL, responseTimeout: 30) { [weak self] in
            $0.navigationDelegate = self
        }
        // WebKit suspends animations, including smooth scrolling, in a view that isn't on screen
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = previewView
        window.orderFrontRegardless()
    }

    override func tearDown() {
        window.close()
        window = nil
        previewView = nil
        super.tearDown()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded?.fulfill()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        XCTFail("Navigation failed: \(error.localizedDescription)")
        pageLoaded?.fulfill()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        XCTFail("Provisional navigation failed: \(error.localizedDescription)")
        pageLoaded?.fulfill()
    }

    /// Loads a page and waits until it and its images have loaded.
    func load(_ html: String) {
        let loaded = expectation(description: "Page loaded")
        pageLoaded = loaded
        previewView.load(html: html, plainText: "")
        wait(for: [loaded], timeout: 15)
    }

    /// Evaluates JS and returns the result synchronously via an expectation.
    func evaluateJS(_ script: String) -> Any? {
        var jsResult: Any?
        let exp = expectation(description: "JS evaluation")
        webView.evaluateJavaScript(script) { result, error in
            if let error = error { XCTFail("JS error: \(error.localizedDescription)") }
            jsResult = result
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5)
        return jsResult
    }

    /// Polls until the JS expression is true, for up to 5 seconds.
    func waitForJS(_ expression: String) -> Bool {
        for _ in 0..<50 {
            if evaluateJS(expression) as? Bool == true { return true }
            let exp = expectation(description: "poll wait")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { exp.fulfill() }
            wait(for: [exp], timeout: 1)
        }
        return false
    }
}
