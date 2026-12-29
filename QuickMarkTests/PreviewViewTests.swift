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
        XCTAssertTrue(text.contains("took too long"), text)
    }

    func testNewPageLoadsAfterAHang() async throws {
        let view = makeView(responseTimeout: 3)
        try await loadAndWaitForFallback(view, page: Self.hangingPage, plainText: "Text")

        view.load(page: try write("<p>Another file</p>"), plainText: "")
        _ = try await waitForText("Another file", in: view)
    }

    func testPageThatHangsLaterIsReplaced() async throws {
        let view = makeView(responseTimeout: 3)
        let page = "<p>Page</p><script>setTimeout(() => { while (true) {} }, 1500)</script>"
        try await loadAndWaitForFallback(view, page: page, plainText: "Text")
        _ = try await waitForText("took too long", in: view)
    }

    func testRespondingPageIsKept() async throws {
        let view = makeView(responseTimeout: 5)
        view.onFallback = { XCTFail("The page responds") }
        view.load(page: try write("<p>Page</p>"), plainText: "Text")
        try await Task.sleep(for: .seconds(7))
        _ = try await waitForText("Page", in: view)
    }

    // MARK: - Helpers

    private func makeView(responseTimeout: TimeInterval) -> PreviewView {
        let view = PreviewView(responseTimeout: responseTimeout) {
            WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: WKWebViewConfiguration())
        }
        window.contentView = view
        return view
    }

    private func write(_ html: String) throws -> URL {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-preview-\(UUID().uuidString).html")
        try html.write(to: file, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return file
    }

    private func loadAndWaitForFallback(_ view: PreviewView, page: String, plainText: String) async throws {
        let replaced = expectation(description: "Page replaced")
        view.onFallback = { replaced.fulfill() }
        view.load(page: try write(page), plainText: plainText)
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
