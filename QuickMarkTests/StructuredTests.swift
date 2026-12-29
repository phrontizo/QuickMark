import XCTest
import WebKit

class StructuredTests: PageTestCase {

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
            content: content, language: "yaml")

        XCTAssertTrue(html.contains("&lt;script&gt;"), "Angle brackets should be escaped")
        XCTAssertTrue(html.contains("&amp; more"), "Ampersands should be escaped")
        XCTAssertTrue(html.contains("&quot;xss&quot;"), "Quotes should be escaped")
        XCTAssertFalse(html.contains("<script>alert"), "Raw script tags must not appear")
    }

    func testBuildHTMLSetsLanguageClass() {
        let html = PreviewViewController.buildHTML(
            content: "key: value", language: "yaml")
        XCTAssertTrue(html.contains("language-yaml"), "Should set language class for highlight.js")
    }

    func testBuildHTMLIncludesHighlightJS() {
        let html = PreviewViewController.buildHTML(
            content: "test", language: "json")
        XCTAssertTrue(html.contains("highlight.min.js"), "Should reference highlight.js")
    }

    func testBuildHTMLIncludesRenderScript() {
        let html = PreviewViewController.buildHTML(
            content: "test", language: "json")
        XCTAssertTrue(html.contains("structured-render.js"), "Should reference structured-render.js")
    }

    // MARK: - Line Spacing

    func testNoDoubleSpacingBetweenLines() throws {
        let content = "line1\nline2\nline3"
        let html = PreviewViewController.buildHTML(content: content, language: "yaml")
        load(html)

        // Block-level .line spans inside <pre> must not be separated by newline
        // characters, otherwise <pre> renders each \n as an extra blank line.
        let isSeparatedCorrectly = evaluateJS(
            "document.querySelectorAll('code > .line').length === 3 && " +
            "document.querySelector('code').innerHTML.indexOf('</span>\\n<span class=\"line\">') === -1"
        )

        XCTAssertEqual(isSeparatedCorrectly as? Bool, true,
                       "Line spans must not be separated by newlines inside <pre> — causes double spacing")
    }

    func testMultiLineTokensKeepOneSpanPerLine() throws {
        let content = "<a>\n<!-- one\ntwo\nthree -->\n<b/>\n</a>"
        let html = PreviewViewController.buildHTML(content: content, language: "xml")
        load(html)

        let counts = evaluateJS(
            "['code > .line', '.line .line', '.hljs-comment']"
            + ".map(s => document.querySelectorAll(s).length).join()"
        )

        XCTAssertEqual(counts as? String, "6,0,3", "Each line should be a direct child, with the comment span reopened per line")
    }

    /// The renderer repeats open highlight spans on every line, so nesting multiplies them.
    func testUnclosedTagsDoNotMultiply() throws {
        let content = String(repeating: "<style>", count: 300) + String(repeating: "\n", count: 5_000) + "end"
        load(PreviewViewController.buildHTML(content: content, language: "xml"))

        let spans = evaluateJS("document.querySelectorAll('span').length") as? Int
        XCTAssertLessThan(spans ?? .max, 100_000)
    }

    func testLongLinesWrap() throws {
        let content = "{\"text\": \"" + String(repeating: "word ", count: 200) + "\",\n"
            + "\"data\": \"" + String(repeating: "x", count: 3_000) + "\"}"
        load(PreviewViewController.buildHTML(content: content, language: "json"))

        let isWithinWindow = evaluateJS(
            "[document.documentElement, document.querySelector('code')].every(e => e.scrollWidth <= innerWidth)")
        XCTAssertEqual(isWithinWindow as? Bool, true, "Nothing should need horizontal scrolling")
        let numbers = evaluateJS(
            "Array.from(document.querySelectorAll('.line-number'), n => n.textContent).join()")
        XCTAssertEqual(numbers as? String, "1,2", "Wrapped rows should not be numbered")
    }

    /// WebKit needs quadratic time to wrap a word of this length without break points.
    func testLongWordsOfManyTokensCanBreak() throws {
        let numbers = "[" + (0..<40_000).map { String($0 % 1_000) }.joined(separator: ",") + "]"
        let escapedXML = "<a>" + String(repeating: "&lt;Item&gt;&lt;Id&gt;7&lt;/Id&gt;&lt;/Item&gt;", count: 2_000) + "</a>"
        for (content, language) in [(numbers, "json"), (escapedXML, "xml")] {
            load(PreviewViewController.buildHTML(content: content, language: language))
            XCTAssertTrue(waitForJS("document.querySelector('code').dataset.highlighted === 'yes'"), language)
            let longest = evaluateJS(
                "Math.max(...document.querySelector('.line').innerHTML.split('<wbr>')"
                + ".map(part => part.replace(/<[^>]*>|\\s/g, '').length))") as? Int
            XCTAssertLessThan(longest ?? .max, 1_500, language)
        }
    }

    /// highlight.js needs quadratic time for a long line of plain words in YAML.
    func testOnlyWordyYamlLinesTurnOffHighlighting() throws {
        let words = "a: 1\nbody: " + String(repeating: "word ", count: 40_000)
        let base64 = "a: 1\nbody: " + String(repeating: "QUJD", count: 10_000)
        for (content, keys) in [(words, 0), (base64, 2)] {
            load(PreviewViewController.buildHTML(content: content, language: "yaml"))
            XCTAssertTrue(waitForJS("document.querySelector('code').dataset.highlighted === 'yes'"))
            XCTAssertEqual(evaluateJS("document.querySelectorAll('.hljs-attr').length") as? Int, keys)
        }
    }

    func testBreaksDoNotSplitCharacters() throws {
        let content = "x" + String(repeating: "\u{1F600}", count: 1_300) + "\n"
            + String(repeating: "x", count: 999) + String(repeating: "e\u{301}", count: 500) + "\n"
            + "xx" + String(repeating: "\u{1F469}\u{200D}\u{1F4BB}", count: 500) + "\n"
            + "x" + String(repeating: "\u{1F1E9}\u{1F1EA}", count: 600)
        load(PreviewViewController.buildHTML(content: content, language: "plaintext"))

        let broken = evaluateJS("""
            Array.from(document.querySelectorAll('wbr'), e => e.nextSibling.data)
                .filter(text => /^(?:[\\udc00-\\udfff\\u0301]|\\ud83d\\udcbb|\\ud83c\\uddea)/.test(text)).length
            """)
        XCTAssertEqual(broken as? Int, 0)
        let linesWithBreaks = evaluateJS("Array.from(document.querySelectorAll('.line')).filter(e => e.querySelector('wbr')).length")
        XCTAssertEqual(linesWithBreaks as? Int, 4)
    }

    func testMinifiedObjectsBreakBetweenObjects() throws {
        let content = "[" + (1...200).map { "{\"id\":\($0),\"name\":\"item\($0)\"}" }.joined(separator: ",") + "]"
        load(PreviewViewController.buildHTML(content: content, language: "json"))
        XCTAssertEqual(evaluateJS("document.querySelectorAll('wbr').length") as? Int, 0)
    }

    /// A large file shows its first lines at once and adds the rest later.
    func testLargeFileIsComplete() throws {
        let lines = (1...6_000).map { "  \"key\($0)\": \"value\"," }
        let content = "{\n" + lines.joined(separator: "\n") + "\n}"
        load(PreviewViewController.buildHTML(content: content, language: "json"))

        let first = evaluateJS("document.querySelector('.line .hljs-attr')?.textContent")
        XCTAssertEqual(first as? String, "\"key1\"")
        XCTAssertEqual(evaluateJS("document.querySelector('code').style.getPropertyValue('--digits')") as? String, "4",
                       "The first part should leave room for the numbers of the whole file")
        XCTAssertTrue(waitForJS("document.querySelector('code').dataset.highlighted === 'yes'"))
        let result = evaluateJS(
            "[document.querySelectorAll('.line').length, document.querySelectorAll('.hljs-attr').length].join()")
        XCTAssertEqual(result as? String, "6002,6000")
    }

    // MARK: - XML Rendering

    func testXmlHighlightingProducesOutput() throws {
        let content = "<?xml version=\"1.0\"?>\n<root>\n  <item name=\"test\">value</item>\n</root>"
        let html = PreviewViewController.buildHTML(content: content, language: "xml")
        load(html)

        let hasHighlighting = evaluateJS(
            "document.querySelector('.hljs-tag') !== null || document.querySelector('.hljs-attr') !== null"
        )

        XCTAssertEqual(hasHighlighting as? Bool, true, "XML content should get syntax highlighting from highlight.js")
    }

    func testXmlLineNumbersPresent() throws {
        let content = "<root>\n  <child/>\n</root>"
        let html = PreviewViewController.buildHTML(content: content, language: "xml")
        load(html)

        let lineCount = evaluateJS("document.querySelectorAll('.line-number').length")

        XCTAssertEqual(lineCount as? Int, 3, "XML with 3 lines should have 3 line numbers")
    }

    // MARK: - WKWebView Rendering

    func testHighlightJSProducesOutput() throws {
        let content = "name: CI\non:\n  push:\n    branches: [main]"
        let html = PreviewViewController.buildHTML(content: content, language: "yaml")
        load(html)

        let hasHighlighting = evaluateJS(
            "document.querySelector('.hljs-attr') !== null || document.querySelector('.hljs-string') !== null"
        )

        XCTAssertEqual(hasHighlighting as? Bool, true, "highlight.js should produce syntax-highlighted elements")
    }

    func testLineNumbersArePresent() throws {
        let content = "line1\nline2\nline3"
        let html = PreviewViewController.buildHTML(content: content, language: "yaml")
        load(html)

        let lineCount = evaluateJS("document.querySelectorAll('.line-number').length")

        XCTAssertEqual(lineCount as? Int, 3, "Should have 3 line numbers")
    }

    func testCopiedTextKeepsBlankLines() throws {
        for content in ["a: 1\n\n\nb: 2", "run: |\n  one\n\n  two", "a: >-\n  one\n\n\nb: 1"] {
            load(PreviewViewController.buildHTML(content: content, language: "yaml"))
            let text = evaluateJS(
                "getSelection().selectAllChildren(document.querySelector('code')); getSelection().toString()"
            )
            XCTAssertEqual((text as? String)?.trimmingCharacters(in: .newlines), content)
        }
    }

    func testTabsLineUpInLongFiles() throws {
        let content = String(repeating: "\n", count: 10_000) + "\tx\na\tx\nabc\tx"
        load(PreviewViewController.buildHTML(content: content, language: "plaintext"))
        XCTAssertTrue(waitForJS("document.querySelector('code').dataset.highlighted === 'yes'"))

        let stops = evaluateJS("""
            document.querySelectorAll('.lines').forEach(e => e.style.contentVisibility = 'visible');
            new Set(Array.from(document.querySelectorAll('.line')).slice(-3).map(line => {
                const range = document.createRange();
                range.selectNodeContents(line.lastChild);
                range.setStart(line.lastChild, line.lastChild.length - 1);
                return Math.round(range.getBoundingClientRect().left);
            })).size
            """)
        XCTAssertEqual(stops as? Int, 1, "The text after the tab should start in the same column on each line")
    }

    /// highlight.js closes a block string or an unclosed comment after the last newline.
    func testOpenTokenAtTheEndAddsNoLine() throws {
        for (content, language) in [("a: |\n  line\n", "yaml"), ("<a/>\n<!-- open\n", "xml")] {
            load(PreviewViewController.buildHTML(content: content, language: language))
            XCTAssertEqual(evaluateJS("document.querySelectorAll('.line').length") as? Int, 2, language)
        }
    }

    // MARK: - Whole preview

    func testControllerShowsFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString).json")
        try "{\"key\": 1}".write(to: file, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }

        let controller = PreviewViewController()
        var isReady = false
        controller.preparePreviewOfFile(at: file) { error in
            XCTAssertNil(error)
            isReady = true
        }
        XCTAssertTrue(isReady)

        previewView = try XCTUnwrap(controller.view as? PreviewView)
        XCTAssertTrue(waitForJS("document.querySelector('.hljs-attr')?.textContent === '\"key\"'"))
    }
}
