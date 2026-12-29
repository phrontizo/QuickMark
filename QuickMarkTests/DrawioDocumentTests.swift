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
            viewController.webView.alphaValue == 1 && viewController.measuredSize != nil
        }
        let hasDiagram = try await viewController.webView.evaluateJavaScript(
            "document.querySelectorAll('.mxgraph svg').length") as? Int
        XCTAssertEqual(hasDiagram, 1)
        XCTAssertEqual(window.contentLayoutRect.width, try XCTUnwrap(viewController.measuredSize).width, accuracy: 1)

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
        try await waitUntil("The diagram should be measured") { viewController.measuredSize != nil }
        XCTAssertEqual(window.contentLayoutRect.width, try XCTUnwrap(viewController.measuredSize).width, accuracy: 1)
    }

    func testWindowsOfTheSameSizeDoNotCoverEachOther() async throws {
        var origins: [NSPoint] = []
        for _ in 0..<2 {
            let (document, window, viewController) = try openSample()
            addTeardownBlock { @MainActor in document.close() }
            try await waitUntil("The diagram should be measured") { viewController.measuredSize != nil }
            origins.append(window.frame.origin)
        }
        XCTAssertNotEqual(origins[0], origins[1])
    }

    func testMovedWindowKeepsItsFrame() async throws {
        let (document, window, viewController) = try openSample()
        defer { document.close() }
        window.setFrame(window.frame.offsetBy(dx: 30, dy: -20).insetBy(dx: 40, dy: 40), display: true)
        let frame = window.frame
        try await waitUntil("The diagram should appear") {
            viewController.webView.alphaValue == 1 && viewController.measuredSize != nil
        }
        XCTAssertEqual(window.frame, frame)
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

    private func openSample() throws -> (DrawioDocument, NSWindow, DiagramViewController) {
        let document = DrawioDocument()
        try document.read(
            from: PageTestCase.testFiles.appendingPathComponent("sample.drawio"), ofType: "com.jgraph.drawio")
        document.makeWindowControllers()
        document.showWindows()
        let window = try XCTUnwrap(document.windowControllers.first?.window)
        return (document, window, try XCTUnwrap(window.contentViewController as? DiagramViewController))
    }

    private func waitUntil(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail(message)
    }
}
