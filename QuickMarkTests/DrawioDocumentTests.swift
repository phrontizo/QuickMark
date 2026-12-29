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
        try await waitUntil("The diagram should appear") {
            viewController.webView.alphaValue == 1 && viewController.preferredContentSize != .zero
        }
        let hasDiagram = try await viewController.webView.evaluateJavaScript(
            "document.querySelectorAll('.mxgraph svg').length") as? Int
        XCTAssertEqual(hasDiagram, 1)
        XCTAssertEqual(window.contentLayoutRect.width, viewController.preferredContentSize.width, accuracy: 1)

        // The menu items have to reach the diagram without a click in it first
        var responder = window.firstResponder
        while let current = responder, current !== viewController { responder = current.nextResponder }
        XCTAssertNotNil(responder, "\(String(describing: window.firstResponder)) should lead to the view controller")

        viewController.zoomIn(nil)
        try await waitUntil("Zooming in should enlarge the diagram") { viewController.webView.magnification > 1.2 }
        viewController.fitToWindow(nil)
        try await waitUntil("The diagram should fit again") { viewController.webView.magnification == 1 }
    }

    /// On a busy Mac the diagram can take longer than the preview waits for it.
    func testLateDiagramStillGetsItsSize() async throws {
        let renderTimeout = DrawioViewController.renderTimeout
        DrawioViewController.renderTimeout = 0
        defer { DrawioViewController.renderTimeout = renderTimeout }

        let document = DrawioDocument()
        try document.read(
            from: PageTestCase.testFiles.appendingPathComponent("sample.drawio"), ofType: "com.jgraph.drawio")
        document.makeWindowControllers()
        document.showWindows()
        defer { document.close() }

        let window = try XCTUnwrap(document.windowControllers.first?.window)
        let viewController = try XCTUnwrap(window.contentViewController as? DiagramViewController)
        try await waitUntil("The page should be shown without waiting") { viewController.webView.alphaValue == 1 }
        try await waitUntil("The diagram should be measured") { viewController.preferredContentSize != .zero }
        XCTAssertEqual(window.contentLayoutRect.width, viewController.preferredContentSize.width, accuracy: 1)
    }

    func testOpeningAFileAgainShowsItsNewContents() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString).drawio")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let xml = try String(contentsOf: PageTestCase.testFiles.appendingPathComponent("sample.drawio"), encoding: .utf8)
        try xml.write(to: file, atomically: true, encoding: .utf8)

        let document = DrawioDocument()
        try document.read(from: file, ofType: "com.jgraph.drawio")
        document.fileURL = file
        document.makeWindowControllers()
        document.showWindows()
        defer { document.close() }
        let viewController = try XCTUnwrap(
            document.windowControllers.first?.window?.contentViewController as? DiagramViewController)
        try await waitUntil("The diagram should appear") { viewController.webView.alphaValue == 1 }

        try xml.replacingOccurrences(of: "QuickMark", with: "Changed").write(to: file, atomically: true, encoding: .utf8)
        document.showWindows()
        try await waitUntil("The new diagram should be hidden until it is ready") { viewController.webView.alphaValue == 0 }
        try await waitUntil("The new diagram should appear") { viewController.webView.alphaValue == 1 }
        let text = try await viewController.webView.evaluateJavaScript("document.querySelector('.mxgraph').textContent") as? String
        XCTAssertTrue(text?.contains("Changed") ?? false, text ?? "")
    }

    private func waitUntil(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail(message)
    }
}
