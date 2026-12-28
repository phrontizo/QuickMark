import XCTest
import WebKit

class StructuredTests: XCTestCase {

    // MARK: - Language Detection

    func testYmlExtension() {
        XCTAssertEqual(PreviewViewController.language(for: "yml"), "yaml")
    }

    func testYamlExtension() {
        XCTAssertEqual(PreviewViewController.language(for: "yaml"), "yaml")
    }

    func testJsonExtension() {
        XCTAssertEqual(PreviewViewController.language(for: "json"), "json")
    }

    func testTomlExtension() {
        XCTAssertEqual(PreviewViewController.language(for: "toml"), "toml")
    }

    func testUnknownExtension() {
        XCTAssertEqual(PreviewViewController.language(for: "txt"), "plaintext")
    }

    func testCaseInsensitiveExtension() {
        XCTAssertEqual(PreviewViewController.language(for: "YML"), "yaml")
        XCTAssertEqual(PreviewViewController.language(for: "JSON"), "json")
        XCTAssertEqual(PreviewViewController.language(for: "TOML"), "toml")
    }

    func testXmlExtension() {
        XCTAssertEqual(PreviewViewController.language(for: "xml"), "xml")
    }

    func testXmlCaseInsensitive() {
        XCTAssertEqual(PreviewViewController.language(for: "XML"), "xml")
    }

    // MARK: - HTML Escaping

    func testBuildHTMLEscapesContent() {
        let content = "<script>alert(\"xss\")</script> & more"
        let html = PreviewViewController.buildHTML(
            content: content, language: "yaml", bundle: Bundle(for: type(of: self)))

        XCTAssertTrue(html.contains("&lt;script&gt;"), "Angle brackets should be escaped")
        XCTAssertTrue(html.contains("&amp; more"), "Ampersands should be escaped")
        XCTAssertTrue(html.contains("&quot;xss&quot;"), "Quotes should be escaped")
        XCTAssertFalse(html.contains("<script>alert"), "Raw script tags must not appear")
    }

    func testBuildHTMLSetsLanguageClass() {
        let html = PreviewViewController.buildHTML(
            content: "key: value", language: "yaml", bundle: Bundle(for: type(of: self)))
        XCTAssertTrue(html.contains("language-yaml"), "Should set language class for highlight.js")
    }

    func testBuildHTMLIncludesHighlightJS() {
        let html = PreviewViewController.buildHTML(
            content: "test", language: "json", bundle: Bundle(for: type(of: self)))
        XCTAssertTrue(html.contains("highlight.min.js"), "Should reference highlight.js")
    }

    func testBuildHTMLIncludesRenderScript() {
        let html = PreviewViewController.buildHTML(
            content: "test", language: "json", bundle: Bundle(for: type(of: self)))
        XCTAssertTrue(html.contains("structured-render.js"), "Should reference structured-render.js")
    }

    // MARK: - Line Spacing

    func testNoDoubleSpacingBetweenLines() throws {
        let bundle = Bundle(for: type(of: self))
        let content = "line1\nline2\nline3"
        let html = PreviewViewController.buildHTML(content: content, language: "yaml", bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-structured-spacing-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationHelper { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        // Block-level .line spans inside <pre> must not be separated by newline
        // characters, otherwise <pre> renders each \n as an extra blank line.
        let jsExp = expectation(description: "JS check")
        var hasNewlineBetweenSpans = true
        webView.evaluateJavaScript(
            "document.querySelectorAll('code > .line').length === 3 && " +
            "document.querySelector('code').innerHTML.indexOf('</span>\\n<span class=\"line\">') === -1"
        ) { result, _ in
            hasNewlineBetweenSpans = !(result as? Bool ?? false)
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        XCTAssertFalse(hasNewlineBetweenSpans,
                       "Line spans must not be separated by newlines inside <pre> — causes double spacing")
    }

    func testMultiLineTokensKeepOneSpanPerLine() throws {
        let bundle = Bundle(for: type(of: self))
        let content = "<a>\n<!-- one\ntwo\nthree -->\n<b/>\n</a>"
        let html = PreviewViewController.buildHTML(content: content, language: "xml", bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-multiline-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationHelper { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        let jsExp = expectation(description: "JS check")
        var counts: String?
        webView.evaluateJavaScript(
            "['code > .line', '.line .line', '.hljs-comment']"
            + ".map(s => document.querySelectorAll(s).length).join()"
        ) { result, _ in
            counts = result as? String
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        XCTAssertEqual(counts, "6,0,3", "Each line should be a direct child, with the comment span reopened per line")
    }

    /// The renderer repeats open highlight spans on every line, so nesting multiplies them.
    func testUnclosedTagsDoNotMultiply() throws {
        let content = String(repeating: "<style>", count: 300) + String(repeating: "\n", count: 5_000) + "end"
        let webView = try load(content, language: "xml")

        let spans = evaluateJS("document.querySelectorAll('span').length", in: webView) as? Int
        XCTAssertLessThan(spans ?? .max, 100_000)
    }

    func testLongLinesWrap() throws {
        let webView = try load(
            "{\"text\": \"" + String(repeating: "word ", count: 200) + "\",\n"
            + "\"data\": \"" + String(repeating: "x", count: 3_000) + "\"}", language: "json")

        let isWithinWindow = evaluateJS(
            "[document.documentElement, document.querySelector('code')].every(e => e.scrollWidth <= innerWidth)",
            in: webView) as? Bool
        XCTAssertEqual(isWithinWindow, true, "Nothing should need horizontal scrolling")
        let numbers = evaluateJS(
            "Array.from(document.querySelectorAll('.line-number'), n => n.textContent).join()", in: webView) as? String
        XCTAssertEqual(numbers, "1,2", "Wrapped rows should not be numbered")
    }

    /// A large file shows its first lines at once and adds the rest later.
    func testLargeFileIsComplete() throws {
        let lines = (1...6_000).map { "  \"key\($0)\": \"value\"," }
        let webView = try load("{\n" + lines.joined(separator: "\n") + "\n}", language: "json")

        let first = evaluateJS("document.querySelector('.line .hljs-attr')?.textContent", in: webView) as? String
        XCTAssertEqual(first, "\"key1\"")
        var isComplete = false
        for _ in 0..<50 where !isComplete {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            isComplete = evaluateJS(
                "document.querySelector('code').dataset.highlighted === 'yes'", in: webView) as? Bool == true
        }
        let result = evaluateJS(
            "[document.querySelectorAll('.line').length, document.querySelectorAll('.hljs-attr').length].join()",
            in: webView) as? String
        XCTAssertEqual(result, "6002,6000")
    }

    private func load(_ content: String, language: String) throws -> WKWebView {
        let html = PreviewViewController.buildHTML(
            content: content, language: language, bundle: Bundle(for: type(of: self)))
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-structured-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let loaded = expectation(description: "Page loaded")
        let delegate = NavigationHelper { loaded.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [loaded], timeout: 10)
        webView.navigationDelegate = nil
        return webView
    }

    private func evaluateJS(_ script: String, in webView: WKWebView) -> Any? {
        let evaluated = expectation(description: "JS evaluation")
        var value: Any?
        webView.evaluateJavaScript(script) { result, _ in
            value = result
            evaluated.fulfill()
        }
        wait(for: [evaluated], timeout: 5)
        return value
    }

    // MARK: - XML Rendering

    func testXmlHighlightingProducesOutput() throws {
        let bundle = Bundle(for: type(of: self))
        let content = "<?xml version=\"1.0\"?>\n<root>\n  <item name=\"test\">value</item>\n</root>"
        let html = PreviewViewController.buildHTML(content: content, language: "xml", bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-xml-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationHelper { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        let jsExp = expectation(description: "JS check")
        var hasHighlighting = false
        webView.evaluateJavaScript(
            "document.querySelector('.hljs-tag') !== null || document.querySelector('.hljs-attr') !== null"
        ) { result, _ in
            hasHighlighting = result as? Bool ?? false
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        XCTAssertTrue(hasHighlighting, "XML content should get syntax highlighting from highlight.js")
    }

    func testXmlLineNumbersPresent() throws {
        let bundle = Bundle(for: type(of: self))
        let content = "<root>\n  <child/>\n</root>"
        let html = PreviewViewController.buildHTML(content: content, language: "xml", bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-xml-lines-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationHelper { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        let jsExp = expectation(description: "JS check")
        var lineCount = 0
        webView.evaluateJavaScript("document.querySelectorAll('.line-number').length") { result, _ in
            lineCount = result as? Int ?? 0
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        XCTAssertEqual(lineCount, 3, "XML with 3 lines should have 3 line numbers")
    }

    // MARK: - WKWebView Rendering

    func testHighlightJSProducesOutput() throws {
        let bundle = Bundle(for: type(of: self))
        let content = "name: CI\non:\n  push:\n    branches: [main]"
        let html = PreviewViewController.buildHTML(content: content, language: "yaml", bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-structured-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationHelper { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        let jsExp = expectation(description: "JS check")
        var hasHighlighting = false
        webView.evaluateJavaScript(
            "document.querySelector('.hljs-attr') !== null || document.querySelector('.hljs-string') !== null"
        ) { result, _ in
            hasHighlighting = result as? Bool ?? false
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        XCTAssertTrue(hasHighlighting, "highlight.js should produce syntax-highlighted elements")
    }

    func testLineNumbersArePresent() throws {
        let bundle = Bundle(for: type(of: self))
        let content = "line1\nline2\nline3"
        let html = PreviewViewController.buildHTML(content: content, language: "yaml", bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-structured-lines-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationHelper { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        let jsExp = expectation(description: "JS check")
        var lineCount = 0
        webView.evaluateJavaScript("document.querySelectorAll('.line-number').length") { result, _ in
            lineCount = result as? Int ?? 0
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        XCTAssertEqual(lineCount, 3, "Should have 3 line numbers")
    }

    func testCopiedTextKeepsBlankLines() throws {
        let html = PreviewViewController.buildHTML(
            content: "a: 1\n\n\nb: 2", language: "yaml", bundle: Bundle(for: type(of: self)))
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-structured-copy-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationHelper { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        let jsExp = expectation(description: "JS check")
        var text: String?
        webView.evaluateJavaScript(
            "getSelection().selectAllChildren(document.querySelector('code')); getSelection().toString()"
        ) { result, _ in
            text = result as? String
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        XCTAssertEqual(text?.trimmingCharacters(in: .newlines), "a: 1\n\n\nb: 2")
    }
}

private class NavigationHelper: NSObject, WKNavigationDelegate {
    private let onFinish: () -> Void
    init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onFinish() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { onFinish() }
}
