import XCTest

class LinkPolicyTests: XCTestCase {

    // MARK: - HTTP/HTTPS → openExternal

    func testHttpURLOpensExternally() {
        let url = URL(string: "http://example.com")!
        guard case .openExternal(let result) = LinkPolicy.action(for: url) else {
            XCTFail("http URL should return .openExternal")
            return
        }
        XCTAssertEqual(result, url)
    }

    func testHttpsURLOpensExternally() {
        let url = URL(string: "https://example.com/page")!
        guard case .openExternal(let result) = LinkPolicy.action(for: url) else {
            XCTFail("https URL should return .openExternal")
            return
        }
        XCTAssertEqual(result, url)
    }

    // MARK: - Local Markdown → renderMarkdown

    func testLocalMdFileRendersInline() throws {
        let url = try documentURL("readme.md")
        guard case .renderMarkdown(let result) = LinkPolicy.action(for: url) else {
            XCTFail("Local .md file should return .renderMarkdown")
            return
        }
        XCTAssertEqual(result, URL(fileURLWithPath: "/tmp/readme.md"))
    }

    func testLocalMarkdownExtensionRendersInline() throws {
        let url = try documentURL("notes.markdown")
        guard case .renderMarkdown(let result) = LinkPolicy.action(for: url) else {
            XCTFail("Local .markdown file should return .renderMarkdown")
            return
        }
        XCTAssertEqual(result, URL(fileURLWithPath: "/tmp/notes.markdown"))
    }

    func testFragmentIsKept() throws {
        guard case .renderMarkdown(let result) = LinkPolicy.action(for: try documentURL("a%20b.md#part-2")) else {
            XCTFail("Link with a fragment should return .renderMarkdown")
            return
        }
        XCTAssertEqual(result.path, "/tmp/a b.md")
        XCTAssertEqual(result.fragment, "part-2")
    }

    func testLocalMdCaseInsensitive() throws {
        let url = try documentURL("README.MD")
        guard case .renderMarkdown = LinkPolicy.action(for: url) else {
            XCTFail("Local .MD file (uppercase) should return .renderMarkdown")
            return
        }
    }

    // MARK: - Custom Schemes → block

    func testCustomSchemeIsBlocked() {
        let url = URL(string: "myapp://callback")!
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("Custom scheme should return .block")
            return
        }
    }

    func testJavascriptSchemeIsBlocked() {
        let url = URL(string: "javascript:alert(1)")!
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("javascript: URL should return .block")
            return
        }
    }

    func testDataSchemeIsBlocked() {
        let url = URL(string: "data:text/html,<h1>Hi</h1>")!
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("data: URL should return .block")
            return
        }
    }

    // MARK: - Non-Markdown Local Files → block

    func testLocalNonMdFileIsBlocked() throws {
        let url = try documentURL("image.png")
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("Local non-md file should return .block")
            return
        }
    }

    func testLocalSwiftFileIsBlocked() throws {
        let url = try documentURL("main.swift")
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("Local .swift file should return .block")
            return
        }
    }

    func testLocalDrawioFileIsBlocked() throws {
        let url = try documentURL("diagram.drawio")
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("Local .drawio file should return .block")
            return
        }
    }

    // MARK: - FTP → block

    func testFtpSchemeIsBlocked() {
        let url = URL(string: "ftp://files.example.com/doc.md")!
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("ftp: URL should return .block (even with .md extension)")
            return
        }
    }

    // MARK: - File URLs → block

    func testFileURLIsBlocked() {
        // Documents reach other files through document addresses only
        let url = URL(fileURLWithPath: "/tmp/readme.md")
        guard case .block = LinkPolicy.action(for: url) else {
            XCTFail("file: URL should return .block")
            return
        }
    }

    /// The address that a relative link in a document leads to.
    private func documentURL(_ link: String) throws -> URL {
        let base = PreviewURL.document(in: URL(fileURLWithPath: "/tmp", isDirectory: true))
        return try XCTUnwrap(URL(string: link, relativeTo: base)).absoluteURL
    }
}
