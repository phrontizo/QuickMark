import XCTest

final class PreviewExtensionTests: XCTestCase {

    private let id = PreviewExtension.markdown.rawValue

    func testStatus() {
        XCTAssertEqual(PreviewExtension.status(of: id, in: "+    \(id)(1.2.0)\n"), .enabled)
        XCTAssertEqual(PreviewExtension.status(of: id, in: "     \(id)(1.2.0)\n"), .enabled, "Not chosen either way")
        XCTAssertEqual(PreviewExtension.status(of: id, in: "-    \(id)(1.2.0)\n"), .disabled)
        XCTAssertEqual(PreviewExtension.status(of: id, in: ""), .missing)
        XCTAssertEqual(PreviewExtension.status(of: id, in: "match: No plugins found\n"), .missing)
    }

    func testSeveralCopies() {
        XCTAssertEqual(PreviewExtension.status(of: id, in: "-    \(id)(1.1.0)\n-    \(id)(1.2.0)\n"), .disabled)
        XCTAssertEqual(PreviewExtension.status(of: id, in: "-    \(id)(1.1.0)\n+    \(id)(1.2.0)\n"), .enabled)
    }
}
