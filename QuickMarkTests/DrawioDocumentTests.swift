import AppKit
import XCTest

/// Opens a diagram in its own window, as double-clicking a file does.
@MainActor
final class DrawioDocumentTests: XCTestCase {

    func testDiagramOpensInAWindowOfItsSize() async throws {
        let file = PageTestCase.testFiles.appendingPathComponent("sample.drawio")
        let document = DrawioDocument()
        try document.read(from: file, ofType: "com.jgraph.drawio")
        document.fileURL = file
        document.makeWindowControllers()
        document.showWindows()
        defer { document.close() }

        let window = try XCTUnwrap(document.windowControllers.first?.window)
        let viewController = try XCTUnwrap(window.contentViewController as? DiagramViewController)
        try await waitUntil("The diagram should appear") { viewController.webView.alphaValue == 1 }
        let hasDiagram = try await viewController.webView.evaluateJavaScript(
            "document.querySelectorAll('.mxgraph svg').length") as? Int
        XCTAssertEqual(hasDiagram, 1)
        XCTAssertNotEqual(viewController.preferredContentSize, .zero)
        XCTAssertEqual(window.contentLayoutRect.width, viewController.preferredContentSize.width, accuracy: 1)

        viewController.zoomIn(nil)
        try await waitUntil("Zooming in should enlarge the diagram") { viewController.webView.magnification > 1.2 }
        viewController.fitToWindow(nil)
        try await waitUntil("The diagram should fit again") { viewController.webView.magnification == 1 }
    }

    private func waitUntil(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail(message)
    }
}
