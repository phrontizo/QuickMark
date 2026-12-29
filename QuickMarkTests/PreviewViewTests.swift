import AppKit
import WebKit
import XCTest

/// Runs pages that hang in a real web view. `@MainActor` because `PreviewView` is.
@MainActor
final class PreviewViewTests: XCTestCase {

    private static let hangingPage = "<p>Page</p><script>while (true) {}</script>"
    private var window: NSWindow!

    override func setUp() async throws {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
    }

    override func tearDown() async throws {
        window.close()
        window = nil
    }

    func testHangingPageIsReplacedByPlainText() async throws {
        let view = makeView(responseTimeout: 3)
        let hungWebView = view.webView
        try await loadAndWaitForFallback(view, page: Self.hangingPage, plainText: "# <Title>")

        XCTAssertFalse(view.webView === hungWebView)
        XCTAssertNil(hungWebView.superview)
        let text = try await waitForText("# <Title>", in: view)
        XCTAssertTrue(text.contains("can't be drawn"), text)
    }

    func testNewPageLoadsAfterAHang() async throws {
        let view = makeView(responseTimeout: 3)
        try await loadAndWaitForFallback(view, page: Self.hangingPage, plainText: "Text")

        view.load(html: "<p>Another file</p>", plainText: "")
        _ = try await waitForText("Another file", in: view)
    }

    func testNewPageLoadsBeforeAHangIsNoticed() async throws {
        let view = makeView(responseTimeout: 10)
        view.onFallback = { XCTFail("The new page responds") }
        view.load(html: Self.hangingPage, plainText: "Text")
        try await Task.sleep(for: .seconds(1))
        view.load(html: "<p>Another file</p>", plainText: "")
        _ = try await waitForText("Another file", in: view)
    }

    func testPageThatHangsLaterIsReplaced() async throws {
        let view = makeView(responseTimeout: 3)
        let page = "<p>Page</p><script>setTimeout(() => { while (true) {} }, 1500)</script>"
        try await loadAndWaitForFallback(view, page: page, plainText: "Text")
        _ = try await waitForText("can't be drawn", in: view)
    }

    func testCrashedPageIsReloadedOnceThenReplaced() async throws {
        let view = makeView(responseTimeout: 10)
        view.onFallback = { XCTFail("The first crash should reload the page") }
        view.load(html: "<p>Page</p>", plainText: "Text")
        _ = try await waitForText("Page", in: view)

        _ = try await view.webView.evaluateJavaScript("document.body.innerText = 'Changed'")
        view.recoverFromCrash()
        _ = try await waitForText("Page", in: view)

        let replaced = expectation(description: "Page replaced")
        view.onFallback = { replaced.fulfill() }
        view.recoverFromCrash()
        await fulfillment(of: [replaced], timeout: 5)
        _ = try await waitForText("Text", in: view)
    }

    func testRespondingPageIsKept() async throws {
        let view = makeView(responseTimeout: 5)
        view.onFallback = { XCTFail("The page responds") }
        view.load(html: "<p>Page</p>", plainText: "Text")
        try await Task.sleep(for: .seconds(7))
        _ = try await waitForText("Page", in: view)
    }

    func testOnlyTheCurrentPageIsRecognized() async throws {
        let view = makeView(responseTimeout: 5)
        XCTAssertFalse(view.isPage(nil))
        view.load(html: "<p>First</p>", plainText: "")
        _ = try await waitForText("First", in: view)
        let first = try XCTUnwrap(view.webView.url)
        XCTAssertTrue(view.isPage(first))
        XCTAssertTrue(view.isPage(URL(string: first.absoluteString + "#top")))

        view.load(html: "<p>Second</p>", plainText: "")
        for other in [first.absoluteString, "file:///etc/passwd", "https://example.com/", "about:blank"] {
            XCTAssertFalse(view.isPage(URL(string: other)), other)
        }
    }

    // MARK: - Helpers

    private func makeView(responseTimeout: TimeInterval) -> PreviewView {
        let bundle = Bundle(for: PreviewViewTests.self)
        let view = PreviewView(resources: bundle.resourceURL ?? bundle.bundleURL, responseTimeout: responseTimeout) { _ in }
        window.contentView = view
        return view
    }

    private func loadAndWaitForFallback(_ view: PreviewView, page: String, plainText: String) async throws {
        let replaced = expectation(description: "Page replaced")
        view.onFallback = { replaced.fulfill() }
        view.load(html: page, plainText: plainText)
        await fulfillment(of: [replaced], timeout: 20)
    }

    /// Polls the page's text for up to 10 seconds, and returns it once it contains `expected`.
    private func waitForText(_ expected: String, in view: PreviewView) async throws -> String {
        var text = ""
        for _ in 0..<100 {
            let result = try? await view.webView.evaluateJavaScript("document.body ? document.body.innerText : ''")
            text = result as? String ?? ""
            if text.contains(expected) { return text }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("The page should contain \(expected), but has: \(text)")
        return text
    }
}
