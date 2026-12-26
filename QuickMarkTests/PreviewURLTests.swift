import XCTest

final class PreviewURLTests: XCTestCase {

    func testDocumentFile() throws {
        let base = PreviewURL.document(in: URL(fileURLWithPath: "/Users/me/my docs #1", isDirectory: true))
        func file(_ link: String) throws -> String? {
            PreviewURL.documentFile(for: try XCTUnwrap(URL(string: link, relativeTo: base)).absoluteURL)?.path
        }
        XCTAssertEqual(try file("a.png"), "/Users/me/my docs #1/a.png")
        XCTAssertEqual(try file("../img/b%20c.png?raw=true"), "/Users/me/img/b c.png")
        XCTAssertEqual(try file("/abs/%C3%BC.png"), "/abs/ü.png")
        XCTAssertNil(try file("https://example.com/a.png"))
        XCTAssertNil(try file("quickmark://app/a.png"))
    }

    func testAppFile() throws {
        let resources = URL(fileURLWithPath: "/App/Resources", isDirectory: true)
        XCTAssertEqual(PreviewURL.appFile(for: PreviewURL.app("drawio-assets/img/a b.svg"), in: resources)?.path,
                       "/App/Resources/drawio-assets/img/a b.svg")
        for url in ["quickmark://app/%2e%2e/secret", "quickmark://app/a/..%2F..%2Fsecret", "quickmark://document/a", "file:///a"] {
            XCTAssertNil(PreviewURL.appFile(for: try XCTUnwrap(URL(string: url)), in: resources), url)
        }
    }

    func testPagesDiffer() {
        XCTAssertNotEqual(PreviewURL.page(), PreviewURL.page())
    }
}
