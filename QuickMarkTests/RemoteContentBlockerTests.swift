import Network
import WebKit
import XCTest

final class RemoteContentBlockerTests: XCTestCase, WKNavigationDelegate {

    private var pageLoaded: XCTestExpectation?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded?.fulfill()
    }

    func testRulesStopRequests() throws {
        XCTAssertTrue(try serverIsContacted(blocking: false), "Without the rules the page should reach the server")
        XCTAssertFalse(try serverIsContacted(blocking: true))
    }

    func testDrawioServersAreOnlyAllowedForShapeLibraries() throws {
        let rules = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(RemoteContentBlocker.rules.utf8)) as? [[String: [String: Any]]])
        let allowed = rules.filter { $0["action"]?["type"] as? String == "ignore-previous-rules" }
        XCTAssertEqual(allowed.count, 3)
        for rule in allowed {
            let filter = try XCTUnwrap(rule["trigger"]?["url-filter"] as? String)
            XCTAssertNotNil(filter.range(of: #"^\^https://(app|viewer)\[\.\]diagrams\[\.\]net/(img|stencils)/$"#,
                                         options: .regularExpression), filter)
            let types = try XCTUnwrap(rule["trigger"]?["resource-type"] as? [String])
            XCTAssertTrue(Set(types).isSubset(of: ["image", "raw"]), "Scripts must stay blocked")
        }
    }

    /// Loads a page with an image from a server on this Mac, and returns whether the
    /// server was contacted. The TLS handshake fails, but it needs a connection first.
    private func serverIsContacted(blocking: Bool) throws -> Bool {
        let listener = try NWListener(using: .tcp, on: .any)
        let ready = expectation(description: "Server ready")
        var connectionCount = 0
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.newConnectionHandler = { connection in
            connectionCount += 1
            connection.cancel()
        }
        listener.start(queue: .main)
        defer { listener.cancel() }
        wait(for: [ready], timeout: 5)
        let port = try XCTUnwrap(listener.port).rawValue

        let page = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-remote-\(UUID().uuidString).html")
        try "<img src=\"https://127.0.0.1:\(port)/a.png\">".write(to: page, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: page) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        webView.navigationDelegate = self
        if blocking {
            let installed = expectation(description: "Rules installed")
            RemoteContentBlocker.install(in: webView.configuration.userContentController) { installed.fulfill() }
            wait(for: [installed], timeout: 10)
        }

        // The page finishes loading once the image has failed
        pageLoaded = expectation(description: "Page loaded")
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        wait(for: [pageLoaded!], timeout: 10)
        return connectionCount > 0
    }
}
