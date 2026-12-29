import SwiftUI
import XCTest

@MainActor
final class ContentViewTests: XCTestCase {

    func testSwitchesAreSideBySide() throws {
        // The view shows the application's icon
        _ = NSApplication.shared
        let window = NSWindow(contentViewController: NSHostingController(rootView: ContentView()))
        window.isReleasedWhenClosed = false
        window.orderFront(nil)
        defer { window.close() }
        let content = try XCTUnwrap(window.contentView)
        content.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        let frames = switches(in: content).map { $0.convert($0.bounds, to: nil) }.sorted { $0.minX < $1.minX }
        XCTAssertEqual(frames.count, PreviewExtension.allCases.count)
        for (left, right) in zip(frames, frames.dropFirst()) {
            XCTAssertLessThan(left.maxX, right.minX)
            XCTAssertEqual(left.midY, right.midY, accuracy: 1, "The switches should be in one row")
        }
        XCTAssertEqual(content.frame.width, 600, accuracy: 1)
    }

    private func switches(in view: NSView) -> [NSView] {
        view is NSSwitch ? [view] : view.subviews.flatMap { switches(in: $0) }
    }
}
