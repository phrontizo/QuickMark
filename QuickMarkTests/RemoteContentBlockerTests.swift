import Network
import WebKit
import XCTest

final class RemoteContentBlockerTests: PageTestCase {

    private final class Counter: @unchecked Sendable {
        var count = 0
    }

    /// The page asks a server on this Mac for an image. The TLS handshake would fail, but it
    /// needs a connection first.
    func testPagesCannotContactAServer() throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let ready = expectation(description: "Server ready")
        let connections = Counter()
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.newConnectionHandler = { connection in
            connections.count += 1
            connection.cancel()
        }
        listener.start(queue: .main)
        defer { listener.cancel() }
        wait(for: [ready], timeout: 5)
        let server = "https://127.0.0.1:\(try XCTUnwrap(listener.port).rawValue)"

        // The page finishes loading once the image has failed
        load("<img src=\"\(server)/a.png\">")
        XCTAssertEqual(connections.count, 0)

        // Only the rules can have stopped the request, because without them it gets there
        webView.configuration.userContentController.removeAllContentRuleLists()
        _ = evaluateJS("""
            window.hasFailed = false;
            const image = new Image();
            image.onerror = () => { hasFailed = true; };
            image.src = "\(server)/b.png";
            0
            """)
        XCTAssertTrue(waitForJS("hasFailed"))
        XCTAssertGreaterThan(connections.count, 0)
    }
}
