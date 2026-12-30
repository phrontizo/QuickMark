import XCTest

class MarkdownProcessorTests: XCTestCase {

    func testDrawioDivMissingFileReturnsUnchanged() {
        let markdown = "![diagram](nonexistent.drawio)"
        let baseURL = URL(fileURLWithPath: "/tmp/empty")
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: baseURL)

        XCTAssertEqual(result, markdown, "Missing file should leave reference unchanged")
    }

    func testResolveDrawioReferencesReplacesImageRef() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let drawioContent = "<mxfile><diagram>test</diagram></mxfile>"
        let drawioFile = tempDir.appendingPathComponent("diagram.drawio")
        try drawioContent.write(to: drawioFile, atomically: true, encoding: .utf8)

        let markdown = "Check this out:\n\n![My Diagram](diagram.drawio)\n\nEnd."
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertFalse(result.contains("![My Diagram](diagram.drawio)"), "Image ref should be replaced")
        XCTAssertTrue(result.contains("```drawio\n"), "Should contain drawio fenced block")
        XCTAssertTrue(result.contains(drawioContent), "Should contain the XML content")
        XCTAssertTrue(result.contains("End."), "Other content should be preserved")
    }

    func testProcessReturnsUnchangedMarkdownWithoutDrawio() {
        let markdown = "# Hello\n\nSome text with ![photo](cat.png) and **bold**."
        let baseURL = URL(fileURLWithPath: "/tmp")
        let result = MarkdownProcessor.process(markdown, baseURL: baseURL)

        XCTAssertEqual(result, markdown, "Markdown without .drawio refs should be unchanged")
    }

    func testProcessResolvesDrawioReferences() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xml = "<mxfile><diagram>test</diagram></mxfile>"
        try xml.write(to: tempDir.appendingPathComponent("arch.drawio"), atomically: true, encoding: .utf8)

        let markdown = "# Architecture\n\n![Diagram](arch.drawio)\n\nDone."
        let result = MarkdownProcessor.process(markdown, baseURL: tempDir)

        XCTAssertTrue(result.contains("```drawio\n"), "process() should resolve drawio refs as fenced blocks")
        XCTAssertTrue(result.contains("# Architecture"), "Other content should be preserved")
        XCTAssertFalse(result.contains("![Diagram]"), "Drawio ref should be replaced")
    }

    func testResolveDrawioReferencesIgnoresNonDrawioImages() {
        let markdown = "![photo](cat.png)"
        let baseURL = URL(fileURLWithPath: "/tmp")
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: baseURL)

        XCTAssertEqual(result, markdown, "Non-drawio images should be unchanged")
    }

    // MARK: - readFile Encoding

    func testReadFileWithUTF8() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let content = "# Héllo Wörld"
        let file = tempDir.appendingPathComponent("test.md")
        try content.write(to: file, atomically: true, encoding: .utf8)

        let result = try MarkdownProcessor.readFile(at: file)
        XCTAssertEqual(result, content, "UTF-8 content should be read correctly")
    }

    func testReadFileWithLatin1Fallback() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let content = "café résumé naïve"
        let file = tempDir.appendingPathComponent("test.md")
        try content.write(to: file, atomically: true, encoding: .isoLatin1)

        let result = try MarkdownProcessor.readFile(at: file)
        XCTAssertEqual(result, content, "Latin1 content should be read via fallback")
    }

    func testReadFileThrowsForMissingFile() {
        let file = URL(fileURLWithPath: "/tmp/nonexistent-\(UUID().uuidString).md")
        XCTAssertThrowsError(try MarkdownProcessor.readFile(at: file),
                             "Should throw for missing file")
    }

    // MARK: - Malformed Draw.io XML

    func testResolveDrawioReferencesMalformedXMLPassesThrough() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Write malformed XML (unclosed tags, invalid structure)
        let malformedXML = "<mxfile><diagram><unclosed"
        try malformedXML.write(
            to: tempDir.appendingPathComponent("broken.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![Broken](broken.drawio)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        // Malformed XML should still be embedded — the viewer handles parse errors
        XCTAssertTrue(result.contains("```drawio\n"), "Malformed XML should still produce a fenced block")
        XCTAssertTrue(result.contains(malformedXML), "Malformed XML content should be embedded as-is")
        XCTAssertFalse(result.contains("![Broken]"), "Image ref should be replaced even for malformed XML")
    }

    func testResolveDrawioReferencesEmptyFilePassesThrough() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Write an empty file
        try "".write(
            to: tempDir.appendingPathComponent("empty.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![Empty](empty.drawio)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertTrue(result.contains("```drawio\n"), "Empty file should still produce a fenced block")
        XCTAssertFalse(result.contains("![Empty]"), "Image ref should be replaced")
    }

    // MARK: - Page Fragment

    func testResolveDrawioReferencesWithPageNameFragment() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xml = "<mxfile><diagram name=\"Overview\">a</diagram><diagram name=\"Details\">b</diagram></mxfile>"
        try xml.write(to: tempDir.appendingPathComponent("arch.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![](arch.drawio#Details)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertTrue(result.contains("```drawio page=Details\n"), "Fragment should produce page= in fence info")
        XCTAssertTrue(result.contains(xml), "XML content should be embedded")
    }

    func testResolveDrawioReferencesWithPageIndexFragment() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xml = "<mxfile><diagram name=\"A\">a</diagram><diagram name=\"B\">b</diagram></mxfile>"
        try xml.write(to: tempDir.appendingPathComponent("d.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![](d.drawio#1)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertTrue(result.contains("```drawio page=1\n"), "Numeric fragment should produce page= in fence info")
    }

    func testResolveDrawioReferencesWithoutFragment() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xml = "<mxfile><diagram>a</diagram></mxfile>"
        try xml.write(to: tempDir.appendingPathComponent("d.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![](d.drawio)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertTrue(result.contains("```drawio\n"), "No fragment should produce plain drawio fence")
        XCTAssertFalse(result.contains("page="), "No page param without fragment")
    }

    // MARK: - Percent-Encoded Fragments

    func testResolveDrawioReferencesWithPercentEncodedFragment() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xml = "<mxfile><diagram name=\"My Page\">a</diagram><diagram name=\"Other\">b</diagram></mxfile>"
        try xml.write(to: tempDir.appendingPathComponent("d.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![](d.drawio#My%20Page)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertTrue(result.contains("```drawio page=My Page\n"),
                      "Percent-encoded fragment should be decoded to match page names")
    }

    // MARK: - Percent-Encoded Paths

    func testResolveDrawioReferencesWithPercentEncodedPath() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let subDir = tempDir.appendingPathComponent("my diagrams")
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xml = "<mxfile><diagram>encoded</diagram></mxfile>"
        try xml.write(to: subDir.appendingPathComponent("arch.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![](my%20diagrams/arch.drawio)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertTrue(result.contains("```drawio\n"), "Percent-encoded path should resolve correctly")
        XCTAssertTrue(result.contains(xml), "XML content should be embedded")
        XCTAssertFalse(result.contains("![](my%20diagrams"), "Image ref should be replaced")
    }

    // MARK: - Fence Length

    func testFenceForContentWithoutBackticks() {
        XCTAssertEqual(MarkdownProcessor.fenceFor(content: "<xml>test</xml>"), "```")
    }

    func testFenceForContentWithTripleBackticks() {
        XCTAssertEqual(MarkdownProcessor.fenceFor(content: "before\n```\nafter"), "````")
    }

    func testFenceForContentWithLongBacktickRun() {
        XCTAssertEqual(MarkdownProcessor.fenceFor(content: "`````code`````"), "``````")
    }

    func testResolveDrawioReferencesEscapesBackticksInContent() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // XML that contains triple backticks (could break a 3-backtick fence)
        let xml = "<mxfile><diagram>label with ``` backticks</diagram></mxfile>"
        try xml.write(to: tempDir.appendingPathComponent("tricky.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![](tricky.drawio)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        // The fence must be longer than 3 backticks to avoid premature closure
        XCTAssertTrue(result.hasPrefix("````"), "Fence should be at least 4 backticks when content has ```")
        XCTAssertTrue(result.contains(xml), "XML content should be embedded intact")
        XCTAssertFalse(result.contains("![](tricky.drawio)"), "Image ref should be replaced")
    }

    // MARK: - Multiple Drawio Refs

    func testResolveDrawioReferencesHandlesMultipleRefs() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try "<mxfile>one</mxfile>".write(
            to: tempDir.appendingPathComponent("a.drawio"), atomically: true, encoding: .utf8)
        try "<mxfile>two</mxfile>".write(
            to: tempDir.appendingPathComponent("b.drawio"), atomically: true, encoding: .utf8)

        let markdown = "![A](a.drawio)\ntext\n![B](b.drawio)"
        let result = MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)

        XCTAssertFalse(result.contains("![A]"), "First ref should be replaced")
        XCTAssertFalse(result.contains("![B]"), "Second ref should be replaced")
        XCTAssertTrue(result.contains("text"), "Surrounding text should be preserved")
        let fenceCount = result.components(separatedBy: "```drawio\n").count - 1
        XCTAssertEqual(fenceCount, 2, "Should have two drawio fenced blocks")
    }

    // MARK: - Drawio Refs in Context

    /// Resolves references against a directory holding `a.drawio` (two lines of XML).
    private func resolve(_ markdown: String, files: [String: String] = ["a.drawio": "<mxfile>\n</mxfile>"]) throws -> String {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        for (name, content) in files {
            try content.write(to: tempDir.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return MarkdownProcessor.resolveDrawioReferences(markdown, baseURL: tempDir)
    }

    func testDrawioRefsInsideCodeAreUntouched() throws {
        for markdown in [
            "```markdown\n![A](a.drawio)\n```",
            "~~~\n```\n![A](a.drawio)\n~~~",
            "````\n```\n![A](a.drawio)\n````",
            "> ```\n> ![A](a.drawio)\n> ```",
            "- item\n\n  ```\n  ![A](a.drawio)\n  ```",
            "```markdown\r\n![A](a.drawio)\r\n```\r\n",
            "Write `![A](a.drawio)` to embed.",
            "Write `` ![A](a.drawio) ` `` to embed.",
            "Text\n\n    ![A](a.drawio)\n    ![A](a.drawio)",
        ] {
            XCTAssertEqual(try resolve(markdown), markdown)
        }
    }

    func testDrawioRefAfterClosedFenceIsReplaced() throws {
        XCTAssertEqual(try resolve("```\ncode\n```\n![A](a.drawio)"),
                       "```\ncode\n```\n```drawio\n<mxfile>\n</mxfile>\n```")
        XCTAssertEqual(try resolve("> ```\n> code\n\n![A](a.drawio)"),
                       "> ```\n> code\n\n```drawio\n<mxfile>\n</mxfile>\n```")
    }

    func testDrawioRefInParagraphMovesToItsOwnLines() throws {
        XCTAssertEqual(try resolve("See ![A](a.drawio) here"),
                       "See\n```drawio\n<mxfile>\n</mxfile>\n```\nhere")
        XCTAssertEqual(try resolve("![A](a.drawio) - caption"),
                       "```drawio\n<mxfile>\n</mxfile>\n```\n\\- caption")
        XCTAssertEqual(try resolve("![A](a.drawio) 1. caption"),
                       "```drawio\n<mxfile>\n</mxfile>\n```\n1\\. caption")
    }

    func testDrawioRefStaysInsideListAndBlockquote() throws {
        XCTAssertEqual(try resolve("- ![A](a.drawio)\n- next"),
                       "- ```drawio\n  <mxfile>\n  </mxfile>\n  ```\n- next")
        XCTAssertEqual(try resolve("1. Step ![A](a.drawio)"),
                       "1. Step\n   ```drawio\n   <mxfile>\n   </mxfile>\n   ```")
        XCTAssertEqual(try resolve("- item\n\n    ![A](a.drawio)"),
                       "- item\n\n    ```drawio\n    <mxfile>\n    </mxfile>\n    ```")
        XCTAssertEqual(try resolve("> ![A](a.drawio)"),
                       "> ```drawio\n> <mxfile>\n> </mxfile>\n> ```")
    }

    func testDrawioRefInTableOrEscapedIsUntouched() throws {
        for markdown in [
            "| a |\n|---|\n| ![A](a.drawio) |", "\\![A](a.drawio)",
            "a | b\n--- | :-:\nx | ![A](a.drawio)\n![A](a.drawio) | y",
            "a | ![A](a.drawio)\n:- | -:\nx | y",
            "> a | b\n> --- | ---\n> x | ![A](a.drawio)",
        ] {
            XCTAssertEqual(try resolve(markdown), markdown)
        }
    }

    func testDrawioRefAfterTableIsReplaced() throws {
        let diagram = "```drawio\n<mxfile>\n</mxfile>\n```"
        for table in ["a | b\n--- | ---\nx | y\n\n", "> a | b\n> --- | ---\n", "a | b\n--- | ---\n```\ncode\n```\n",
                      "a | b\n--- | x\n", "a | b\n--- | ---\n1 | 2\n## Next\n", "| a |\n|---|\n| x |\n"] {
            XCTAssertEqual(try resolve(table + "![A](a.drawio)"), table + diagram)
        }
    }

    func testDrawioRefInsideLinkReplacesTheLink() throws {
        XCTAssertEqual(try resolve("[![A](a.drawio)](https://example.com)"),
                       "```drawio\n<mxfile>\n</mxfile>\n```")
    }

    func testDrawioRefWithTitleAngleBracketsAndParentheses() throws {
        let block = "```drawio\n<x/>\n```"
        let files = ["a.drawio": "<x/>", "a b.drawio": "<x/>", "a (1).drawio": "<x/>", "C.DRAWIO": "<x/>"]
        XCTAssertEqual(try resolve("![A](a.drawio \"Title\")", files: files), block)
        XCTAssertEqual(try resolve("![A](<a b.drawio>)", files: files), block)
        XCTAssertEqual(try resolve("![A](a (1).drawio)", files: files), block)
        XCTAssertEqual(try resolve("![A](C.DRAWIO)", files: files), block)
        XCTAssertEqual(try resolve("![A](a.drawio#My Page 'Title')", files: files),
                       "```drawio page=My Page\n<x/>\n```")
        XCTAssertEqual(try resolve("![A](a.drawio#Page (1))", files: files),
                       "```drawio page=Page (1)\n<x/>\n```")
        XCTAssertEqual(try resolve("![A](<a b.drawio#My Page>)", files: files),
                       "```drawio page=My Page\n<x/>\n```")
    }

    func testDrawioPageNameCannotBreakTheFence() throws {
        XCTAssertEqual(try resolve("![A](a.drawio#a`b)", files: ["a.drawio": "<x/>"]),
                       "~~~drawio page=a`b\n<x/>\n~~~")
        XCTAssertEqual(try resolve("![A](a.drawio#a%0A```)", files: ["a.drawio": "<x/>"]),
                       "~~~drawio page=a ```\n<x/>\n~~~")
    }

    func testDrawioAbsolutePath() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).drawio")
        try "<x/>".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try resolve("![A](\(file.path))"), "```drawio\n<x/>\n```")
    }

    func testDrawioMatchingIsNotQuadratic() throws {
        for unit in ["![", "![](a ", "![](a.drawio", "`![](a.drawio) "] {
            let markdown = String(repeating: unit, count: 5_000) + ".drawio"
            let start = Date()
            _ = try resolve(markdown, files: [:])
            XCTAssertLessThan(Date().timeIntervalSince(start), 1.5, "\(unit)")
        }
    }

    // MARK: - TextBundle

    func testDocumentURLFindsTextInsideTextBundle() throws {
        let bundle = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).textbundle")
        try FileManager.default.createDirectory(
            at: bundle.appendingPathComponent("assets"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: bundle) }
        try "{}".write(to: bundle.appendingPathComponent("info.json"), atomically: true, encoding: .utf8)
        try "# Hi".write(to: bundle.appendingPathComponent("text.markdown"), atomically: true, encoding: .utf8)

        let document = MarkdownProcessor.documentURL(for: bundle)
        XCTAssertEqual(document.lastPathComponent, "text.markdown")
        XCTAssertEqual(try MarkdownProcessor.readFile(at: document), "# Hi")
    }

    func testDocumentURLReturnsPlainFilesUnchanged() {
        let url = URL(fileURLWithPath: "/tmp/nonexistent-\(UUID().uuidString).md")
        XCTAssertEqual(MarkdownProcessor.documentURL(for: url), url)
    }

    // MARK: - Crafted documents

    private func makeTempDir() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    /// These took minutes or longer before each part of the search was made linear.
    func testCraftedLinesAreProcessedQuickly() throws {
        let tempDir = try makeTempDir()
        let spaces = String(repeating: " ", count: 20_000)
        let runs = (3..<600).map { String(repeating: "`", count: $0) + "a" }.joined()
        let start = Date()
        for line in ["![](\(spaces)a.drawio#\(spaces)", "![](\(spaces)x.drawio", "![](a.drawio#\(spaces)",
                     runs + String(repeating: "`a", count: 100_000) + ".drawio"] {
            XCTAssertEqual(MarkdownProcessor.process(line, baseURL: tempDir), line)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testManySmallReferencesAreProcessedQuickly() throws {
        let start = Date()
        _ = try resolve(String(repeating: "[![](a.drawio)](x ", count: 10_000))
        _ = try resolve(String(repeating: "`![](a.drawio)\n", count: 10_000))
        _ = try resolve(String(repeating: "x ![](a.drawio)", count: 50_000))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testEmbeddedDiagramsHaveATotalLimit() throws {
        let tempDir = try makeTempDir()
        let xml = "<mxfile>" + String(repeating: "x", count: 4_000_000) + "</mxfile>"
        try xml.write(to: tempDir.appendingPathComponent("big.drawio"), atomically: true, encoding: .utf8)
        let result = MarkdownProcessor.process(String(repeating: "![](big.drawio)\n", count: 100), baseURL: tempDir)
        XCTAssertEqual(result.components(separatedBy: "```drawio").count - 1, 4)
        XCTAssertEqual(result.components(separatedBy: "![](big.drawio)").count - 1, 96)
    }

    func testNumberOfEmbeddedDiagramsIsLimited() throws {
        let result = try resolve(String(repeating: "![](a.drawio)\n", count: 11_000))
        let count = result.components(separatedBy: "```drawio").count - 1
        XCTAssertGreaterThan(count, 9_000)
        XCTAssertLessThan(count, 10_000)
        XCTAssertTrue(result.hasSuffix("![](a.drawio)\n"))
    }

    func testRepeatedQuotePrefixCountsTowardsTheLimit() throws {
        let tempDir = try makeTempDir()
        try String(repeating: "\n", count: 1000).write(
            to: tempDir.appendingPathComponent("lines.drawio"), atomically: true, encoding: .utf8)
        let markdown = String(repeating: "> ", count: 50_000) + "![](lines.drawio)"
        XCTAssertEqual(MarkdownProcessor.process(markdown, baseURL: tempDir), markdown)
    }

    func testFragmentWithSpacesBeforeTitle() throws {
        let tempDir = try makeTempDir()
        try "<mxfile/>".write(to: tempDir.appendingPathComponent("s.drawio"), atomically: true, encoding: .utf8)
        XCTAssertEqual(
            MarkdownProcessor.process("![](  s.drawio#Key  Page  \"title\" )", baseURL: tempDir),
            "```drawio page=Key  Page\n<mxfile/>\n```")
    }
}
