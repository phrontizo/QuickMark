import XCTest

class HTMLBuilderTests: XCTestCase {

    private func build(_ markdown: String = "# Hello", in path: String = "/docs", anchor: String? = nil) -> String {
        HTMLBuilder.build(markdown: markdown, directory: URL(fileURLWithPath: path, isDirectory: true), initialAnchor: anchor)
    }

    func testDocumentIsComplete() {
        let html = build()
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"))
        XCTAssertTrue(html.hasSuffix("</html>"))
        XCTAssertFalse(html.contains("data-initial-anchor"))
    }

    func testMarkdownIsEmbeddedAsBase64() {
        let markdown = "</script>\n# Ünïcode"
        let encoded = Data(markdown.utf8).base64EncodedString()
        XCTAssertTrue(build(markdown).contains(
            "<script id=\"markdown-source\" type=\"text/plain\">\(encoded)</script>"))
    }

    func testBaseIsTheDocumentFolder() {
        XCTAssertTrue(build(in: "/docs/a b").contains("<base href=\"quickmark://document/docs/a%20b/\">"))
        XCTAssertTrue(build(in: "/").contains("<base href=\"quickmark://document/\">"))
        XCTAssertTrue(build(in: "/a&b\"c<d>").contains("<base href=\"quickmark://document/a&amp;b%22c%3Cd%3E/\">"))
    }

    func testInitialAnchorIsEscaped() {
        XCTAssertTrue(build(anchor: "a\"b").contains("<article id=\"content\" data-initial-anchor=\"a&quot;b\">"))
    }

    func testLoadOrder() throws {
        let html = build("```drawio\n```")
        let names = ["style.css", "viewer-static.min.js", "markdown-it.min.js", "texmath.min.js", "render.js"]
        let positions = try names.map { try XCTUnwrap(html.range(of: "quickmark://app/\($0)\""), $0).lowerBound }
        XCTAssertEqual(positions, positions.sorted())
    }

    func testViewerIsLeftOutWithoutDiagrams() {
        XCTAssertFalse(build().contains("viewer-static"))
    }
}
