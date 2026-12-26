import XCTest
import WebKit

/// Integration tests that load HTML in a real WKWebView to verify
/// markdown actually renders (catches CSP issues, broken scripts, etc.)
class RenderingTests: XCTestCase, WKNavigationDelegate {

    private var webView: WKWebView!
    private var window: NSWindow!
    private var navigationExpectation: XCTestExpectation?

    override func setUp() {
        super.setUp()
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        webView.navigationDelegate = self
        // WebKit suspends animations, including smooth scrolling, in a view that isn't on screen
        window = NSWindow(contentRect: webView.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.orderFrontRegardless()
    }

    override func tearDown() {
        window.close()
        window = nil
        webView.navigationDelegate = nil
        webView = nil
        super.tearDown()
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationExpectation?.fulfill()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        XCTFail("Navigation failed: \(error.localizedDescription)")
        navigationExpectation?.fulfill()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        XCTFail("Provisional navigation failed: \(error.localizedDescription)")
        navigationExpectation?.fulfill()
    }

    // MARK: - Helpers

    /// Builds HTML, loads it in WKWebView, waits for navigation to finish.
    private func loadMarkdown(_ markdown: String, baseHref: String? = nil, initialAnchor: String? = nil) throws {
        let bundle = Bundle(for: type(of: self))
        let html = HTMLBuilder.build(
            markdown: markdown, bundle: bundle, baseHref: baseHref, initialAnchor: initialAnchor)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-render-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        navigationExpectation = expectation(description: "Page loaded")
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navigationExpectation!], timeout: 10)
    }

    /// Evaluates JS and returns the result synchronously via an expectation.
    private func evaluateJS(_ script: String) -> Any? {
        var jsResult: Any?
        let exp = expectation(description: "JS evaluation")
        webView.evaluateJavaScript(script) { result, error in
            if let error = error { XCTFail("JS error: \(error.localizedDescription)") }
            jsResult = result
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5)
        return jsResult
    }

    /// What decides whether WebKit scrolls smoothly, for failure messages.
    private func pageState() -> String {
        evaluateJS("document.visibilityState + ', at ' + window.scrollY + ' of ' + document.documentElement.scrollHeight"
            ) as? String ?? "unknown"
    }

    // MARK: - Tests

    func testContentElementHasRenderedHTML() throws {
        try loadMarkdown("# Hello\n\nWorld")

        let length = evaluateJS("document.getElementById('content').innerHTML.length") as? Int
        XCTAssertNotNil(length, "Should be able to read content innerHTML length")
        XCTAssertGreaterThan(length ?? 0, 0, "Content element should not be empty — scripts must execute")
    }

    func testHeadingRendersAsH1() throws {
        try loadMarkdown("# Title")

        let tag = evaluateJS("document.querySelector('#content h1')?.tagName") as? String
        XCTAssertEqual(tag, "H1", "# heading should render as <h1>")
    }

    func testBoldRendersAsStrong() throws {
        try loadMarkdown("Some **bold** text")

        let text = evaluateJS("document.querySelector('#content strong')?.textContent") as? String
        XCTAssertEqual(text, "bold", "**bold** should render as <strong>")
    }

    func testCodeBlockRendersWithHighlighting() throws {
        try loadMarkdown("```swift\nlet x = 42\n```")

        let hasHljs = evaluateJS("document.querySelector('#content pre code .hljs-keyword') !== null") as? Bool
        XCTAssertEqual(hasHljs, true, "Code block should have syntax highlighting applied")
    }

    func testInlineHTMLIsNotRendered() throws {
        try loadMarkdown("before <script>alert(1)</script> after")

        let scripts = evaluateJS("document.querySelectorAll('#content script').length") as? Int
        XCTAssertEqual(scripts, 0, "html:false should prevent <script> tags from being rendered")
    }

    func testHeadingsHaveAnchorIds() throws {
        try loadMarkdown("# First\n\n## Second\n\n### Third")

        let id1 = evaluateJS("document.querySelector('#content h1')?.id") as? String
        let id2 = evaluateJS("document.querySelector('#content h2')?.id") as? String
        let id3 = evaluateJS("document.querySelector('#content h3')?.id") as? String

        XCTAssertEqual(id1, "heading-first", "H1 should have slugified anchor id")
        XCTAssertEqual(id2, "heading-second", "H2 should have slugified anchor id")
        XCTAssertEqual(id3, "heading-third", "H3 should have slugified anchor id")
    }

    // MARK: - Table of Contents Tests

    func testTocGeneratedForMultipleHeadings() throws {
        try loadMarkdown("# One\n\n## Two\n\n## Three")

        let tocLinks = evaluateJS("document.querySelectorAll('#toc a').length") as? Int
        XCTAssertEqual(tocLinks, 3, "ToC should have 3 links for 3 headings")

        let firstHref = evaluateJS("document.querySelector('#toc a')?.getAttribute('href')") as? String
        XCTAssertEqual(firstHref, "#heading-one", "First ToC link should point to heading anchor")
    }

    func testTocHiddenForSingleHeading() throws {
        try loadMarkdown("# Only One Heading\n\nSome text")

        let display = evaluateJS("getComputedStyle(document.getElementById('toc')).display") as? String
        XCTAssertEqual(display, "none", "ToC should be hidden when fewer than 2 headings")
    }

    // MARK: - GitHub Alerts Tests

    func testGitHubAlertRendersWithClass() throws {
        try loadMarkdown("> [!WARNING]\n> This is a warning message")

        let alertClass = evaluateJS(
            "document.querySelector('.markdown-alert-warning') !== null"
        ) as? Bool
        XCTAssertEqual(alertClass, true, "Warning alert should have .markdown-alert-warning class")

        let markerRemoved = evaluateJS(
            "document.querySelector('.markdown-alert-warning')?.textContent?.indexOf('[!WARNING]') === -1"
        ) as? Bool
        XCTAssertEqual(markerRemoved, true, "[!WARNING] marker should be stripped from rendered text")
    }

    // MARK: - Draw.io Tests

    func testDrawioSampleRenders() throws {
        let sampleURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // QuickMarkTests/
            .deletingLastPathComponent()  // project root
            .appendingPathComponent("TestFiles/sample.drawio")

        let xml = try String(contentsOf: sampleURL, encoding: .utf8)
        let bundle = Bundle(for: type(of: self))

        guard let viewerURL = bundle.url(forResource: "viewer-static.min", withExtension: "js") else {
            XCTFail("viewer-static.min.js not found in test bundle")
            return
        }

        let div = MxGraphHelper.drawioDiv(xml: xml)
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        </head>
        <body>
        \(div)
        <script src="\(viewerURL.absoluteString)"></script>
        <script>
        if (typeof GraphViewer !== "undefined") { GraphViewer.processElements(); }
        </script>
        </body>
        </html>
        """

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-drawio-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        navigationExpectation = expectation(description: "DrawIO page loaded")
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navigationExpectation!], timeout: 10)

        // The viewer replaces the .mxgraph div contents — poll briefly for rendering
        var rendered = false
        for _ in 0..<20 {
            let hasSVG = evaluateJS(
                "document.querySelector('.mxgraph svg') !== null || document.querySelector('svg') !== null"
            ) as? Bool
            if hasSVG == true { rendered = true; break }
            let waitExp = expectation(description: "poll wait")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitExp.fulfill() }
            wait(for: [waitExp], timeout: 1)
        }
        XCTAssertTrue(rendered, "Draw.io viewer should render an SVG from sample.drawio")
    }

    func testDrawioEmbeddedInMarkdownRenders() throws {
        let testFilesDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("TestFiles")

        let markdown = try String(contentsOf: testFilesDir.appendingPathComponent("drawio-test.md"), encoding: .utf8)
        let processed = MarkdownProcessor.process(markdown, baseURL: testFilesDir)

        // Verify the preprocessor produced a drawio fenced block
        XCTAssertTrue(processed.contains("```drawio\n"), "Preprocessor should create drawio fence block")

        let bundle = Bundle(for: type(of: self))
        let html = HTMLBuilder.build(markdown: processed, bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-drawio-md-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        navigationExpectation = expectation(description: "Drawio-in-markdown page loaded")
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navigationExpectation!], timeout: 10)

        // The drawio fence rule should produce a .mxgraph div, then GraphViewer renders it
        var rendered = false
        for _ in 0..<40 {
            let hasSVG = evaluateJS(
                "document.querySelector('.mxgraph svg') !== null || document.querySelector('svg') !== null"
            ) as? Bool
            if hasSVG == true { rendered = true; break }
            let waitExp = expectation(description: "poll wait")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitExp.fulfill() }
            wait(for: [waitExp], timeout: 1)
        }
        XCTAssertTrue(rendered, "Draw.io diagram embedded in markdown should render as SVG")
    }

    func testMultiPageDrawioTabsInMarkdown() throws {
        let markdown = "# Test\n\n```drawio\n\(Self.multiPageXML)\n```"
        let bundle = Bundle(for: type(of: self))
        let html = HTMLBuilder.build(markdown: markdown, bundle: bundle)

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-drawio-md-tabs-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        navigationExpectation = expectation(description: "Multi-page drawio in markdown loaded")
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navigationExpectation!], timeout: 10)

        var hasTabs = false
        for _ in 0..<40 {
            let result = evaluateJS(
                "document.querySelector('svg') !== null && " +
                "document.querySelectorAll('.drawio-tab').length === 3"
            ) as? Bool
            if result == true { hasTabs = true; break }
            let waitExp = expectation(description: "poll wait")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitExp.fulfill() }
            wait(for: [waitExp], timeout: 1)
        }
        XCTAssertTrue(hasTabs, "Multi-page draw.io in markdown should show 3 named tab buttons")

        let firstName = evaluateJS(
            "document.querySelector('.drawio-tab').textContent"
        ) as? String
        XCTAssertEqual(firstName, "Overview", "First tab should show the diagram name")
    }

    /// Minimal multi-page draw.io XML for tests (no gitignored fixtures needed).
    private static let multiPageXML = """
        <mxfile>
          <diagram name="Overview">
            <mxGraphModel><root>
              <mxCell id="0"/><mxCell id="1" parent="0"/>
              <mxCell id="2" value="A" style="rounded=1;" vertex="1" parent="1">
                <mxGeometry x="10" y="10" width="80" height="40" as="geometry"/>
              </mxCell>
            </root></mxGraphModel>
          </diagram>
          <diagram name="Details">
            <mxGraphModel><root>
              <mxCell id="0"/><mxCell id="1" parent="0"/>
              <mxCell id="2" value="B" style="rounded=1;" vertex="1" parent="1">
                <mxGeometry x="10" y="10" width="80" height="40" as="geometry"/>
              </mxCell>
            </root></mxGraphModel>
          </diagram>
          <diagram name="Notes">
            <mxGraphModel><root>
              <mxCell id="0"/><mxCell id="1" parent="0"/>
              <mxCell id="2" value="C" style="rounded=1;" vertex="1" parent="1">
                <mxGeometry x="10" y="10" width="80" height="40" as="geometry"/>
              </mxCell>
            </root></mxGraphModel>
          </diagram>
        </mxfile>
        """

    func testMultiPageDrawioShowsNamedTabs() throws {
        let bundle = Bundle(for: type(of: self))

        let viewerURLs = try Self.viewerURLs(in: bundle)

        let html = try MxGraphHelper.buildHTML(
            xml: Self.multiPageXML, viewerURLs: viewerURLs, assetsURL: Self.assetsURL(in: bundle))

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-drawio-multipage-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        navigationExpectation = expectation(description: "Multi-page DrawIO loaded")
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navigationExpectation!], timeout: 10)

        // Poll for the SVG to render and named tab buttons to appear
        var hasTabs = false
        for _ in 0..<40 {
            let result = evaluateJS(
                "document.querySelector('svg') !== null && " +
                "document.querySelectorAll('.drawio-tab').length === 3"
            ) as? Bool
            if result == true { hasTabs = true; break }
            let waitExp = expectation(description: "poll wait")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitExp.fulfill() }
            wait(for: [waitExp], timeout: 1)
        }
        XCTAssertTrue(hasTabs, "Multi-page draw.io file should show 3 named tab buttons")

        // Verify the first tab has the correct page name
        let firstName = evaluateJS(
            "document.querySelector('.drawio-tab').textContent"
        ) as? String
        XCTAssertEqual(firstName, "Overview", "First tab should show the diagram name")

        // Verify active tab styling
        let activeCount = evaluateJS(
            "document.querySelectorAll('.drawio-tab.active').length"
        ) as? Int
        XCTAssertEqual(activeCount, 1, "Exactly one tab should be active")
    }

    func testSinglePageDrawioHasNoTabs() throws {
        let sampleURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("TestFiles/sample.drawio")

        let xml = try String(contentsOf: sampleURL, encoding: .utf8)
        let bundle = Bundle(for: type(of: self))

        let viewerURLs = try Self.viewerURLs(in: bundle)

        let html = try MxGraphHelper.buildHTML(xml: xml, viewerURLs: viewerURLs, assetsURL: Self.assetsURL(in: bundle))

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-drawio-single-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        navigationExpectation = expectation(description: "Single-page DrawIO loaded")
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navigationExpectation!], timeout: 10)

        // Wait for render
        var rendered = false
        for _ in 0..<20 {
            let hasSVG = evaluateJS(
                "document.querySelector('svg') !== null"
            ) as? Bool
            if hasSVG == true { rendered = true; break }
            let waitExp = expectation(description: "poll wait")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { waitExp.fulfill() }
            wait(for: [waitExp], timeout: 1)
        }
        XCTAssertTrue(rendered, "Single-page draw.io should render")

        // Tab bar should be hidden for single-page diagrams
        let tabsVisible = evaluateJS(
            "getComputedStyle(document.getElementById('drawio-tabs')).display !== 'none'"
        ) as? Bool
        XCTAssertEqual(tabsVisible, false, "Tab bar should be hidden for single-page diagrams")
    }

    private static func viewerURLs(in bundle: Bundle) throws -> [URL] {
        try MxGraphHelper.viewerScriptNames.map {
            try XCTUnwrap(bundle.url(forResource: $0, withExtension: "js"), "\($0).js not found in test bundle")
        }
    }

    private static func assetsURL(in bundle: Bundle) throws -> URL {
        try XCTUnwrap(MxGraphHelper.assetsURL(in: bundle), "drawio-assets not found in test bundle")
    }

    func testDiagramThatUnpacksToHugeSizeShowsError() throws {
        let packed = try (Data(count: 51_000_000) as NSData).compressed(using: .zlib)
        try loadDrawio("<mxfile><diagram>\(packed.base64EncodedString())</diagram></mxfile>")

        let message = evaluateJS("document.body.innerText") as? String
        XCTAssertEqual(message?.contains("The diagram is too large"), true)
    }

    /// Loads the standalone draw.io page and waits for its result.
    private func loadDrawio(_ xml: String) throws {
        let bundle = Bundle(for: type(of: self))
        let viewerURLs = try Self.viewerURLs(in: bundle)
        let html = try MxGraphHelper.buildHTML(xml: xml, viewerURLs: viewerURLs, assetsURL: Self.assetsURL(in: bundle))

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-drawio-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        navigationExpectation = expectation(description: "DrawIO page loaded")
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navigationExpectation!], timeout: 10)
        XCTAssertTrue(waitForJS("document.querySelector('.mxgraph svg, .drawio-error') !== null"),
                      "The diagram or an error message should appear")
    }

    private static func diagramXML(pages: [(name: String, width: Int, height: Int)]) -> String {
        "<mxfile>" + pages.map { page in
            "<diagram name=\"\(page.name)\"><mxGraphModel><root><mxCell id=\"0\"/><mxCell id=\"1\" parent=\"0\"/>"
                + "<mxCell id=\"2\" value=\"\(page.name)\" vertex=\"1\" parent=\"1\">"
                + "<mxGeometry width=\"\(page.width)\" height=\"\(page.height)\" as=\"geometry\"/></mxCell>"
                + "</root></mxGraphModel></diagram>"
        }.joined() + "</mxfile>"
    }

    func testLargeDrawioPagesAreMeasuredUnscaledAndThenFitted() throws {
        try loadDrawio(Self.diagramXML(pages: [("Wide", 1200, 300), ("Tall", 300, 2000)]))
        let size = try XCTUnwrap(evaluateJS(MxGraphHelper.measureScript) as? [Double])
        XCTAssertGreaterThan(size[0], 1200, "The window should be sized for the unscaled diagram")

        let fits = "(r => r.width > 50 && r.right <= innerWidth && r.bottom <= innerHeight)"
            + "(document.querySelector('.mxgraph svg rect').getBoundingClientRect())"
        XCTAssertTrue(waitForJS(fits), "The first page should be scaled to the view")
        _ = evaluateJS("document.querySelectorAll('.drawio-tab')[1].click(); 0")
        XCTAssertTrue(waitForJS("document.querySelector('.mxgraph svg').textContent.includes('Tall') && " + fits),
                      "Another page should be scaled to the view by its own size")
    }

    func testTabFollowsPageLinks() throws {
        for load in [loadDrawio, { try self.loadMarkdown("```drawio\n\($0)\n```") }] {
            try load(Self.diagramXML(pages: [("One", 80, 40), ("Two", 80, 40)]))
            XCTAssertTrue(waitForJS("document.querySelector('.mxgraph svg') !== null"))
            // Shapes that link to a page end up in the same viewer method
            _ = evaluateJS("""
                (function() {
                    var viewer, select = GraphViewer.prototype.updateGraphXml;
                    GraphViewer.prototype.updateGraphXml = function() { viewer = this; return select.apply(this, arguments); };
                    document.querySelectorAll('.drawio-tab')[0].click();
                    viewer.selectPage(1);
                    return 0;
                })()
                """)
            XCTAssertTrue(waitForJS("document.querySelector('.drawio-tab.active').textContent === 'Two'"))
        }
    }

    func testPageStylesStayOutOfDiagramLabels() throws {
        let xml = "<mxGraphModel><root><mxCell id=\"0\"/><mxCell id=\"1\" parent=\"0\"/>"
            + "<mxCell id=\"2\" value=\"&lt;p&gt;Class&lt;/p&gt;&lt;hr&gt;method\" style=\"html=1;\" vertex=\"1\" parent=\"1\">"
            + "<mxGeometry width=\"160\" height=\"90\" as=\"geometry\"/></mxCell></root></mxGraphModel>"
        try loadMarkdown("---\n\n```drawio\n\(xml)\n```")
        XCTAssertTrue(waitForJS("document.querySelector('.mxgraph hr') !== null"))
        XCTAssertEqual(evaluateJS("getComputedStyle(document.querySelector('#content > hr')).marginTop") as? String, "24px")
        XCTAssertNotEqual(evaluateJS("getComputedStyle(document.querySelector('.mxgraph hr')).marginTop") as? String, "24px")
    }

    func testDrawioMeasurementFitsDiagramRatherThanViewport() throws {
        try loadDrawio(Self.diagramXML(pages: [("Small", 80, 40), ("Other", 80, 40)]))

        let size = try XCTUnwrap(evaluateJS(MxGraphHelper.measureScript) as? [Double])
        XCTAssertEqual(size.count, 2)
        XCTAssertLessThan(size[0], 400, "Width should be the diagram's, not the 800 pt viewport's")
        XCTAssertLessThan(size[1], 300, "Height should be the diagram's, not the 600 pt viewport's")

        let svgBottom = evaluateJS("document.querySelector('.mxgraph svg').getBoundingClientRect().bottom") as? Double
        let tabsHeight = evaluateJS("document.getElementById('drawio-tabs').offsetHeight") as? Double
        XCTAssertGreaterThan(tabsHeight ?? 0, 0, "Tab bar should be visible")
        XCTAssertGreaterThan(size[1], 40 + (tabsHeight ?? 0), "Height should include the tab bar")
        XCTAssertEqual(size[1], svgBottom ?? 0, accuracy: 2)
    }

    func testDrawioTabSwitchShowsPageAtItsOwnSize() throws {
        try loadDrawio(Self.diagramXML(pages: [("Small", 80, 40), ("Large", 600, 300)]))

        _ = evaluateJS("document.querySelectorAll('.drawio-tab')[1].click(); true")
        XCTAssertTrue(waitForJS("/Large/.test(document.querySelector('.mxgraph').textContent)"),
                      "Page 2 should be shown after clicking its tab")
        XCTAssertTrue(waitForJS("document.querySelector('.mxgraph svg').getBoundingClientRect().width > 500"),
                      "Page 2 should not be squeezed to the width of page 1")
        XCTAssertEqual(evaluateJS("document.querySelector('.drawio-tab.active').textContent") as? String, "Large")
    }

    func testViewerMakesNoRemoteRequests() throws {
        try loadDrawio(Self.diagramXML(pages: [("Page", 80, 40)]))
        let remoteScripts = "document.querySelectorAll('script[src^=\"http\"]').length"
        XCTAssertEqual(evaluateJS(remoteScripts) as? Int, 0, "The viewer should not load MathJax from its server")

        try loadMarkdown("```drawio\n\(Self.diagramXML(pages: [("Page", 80, 40)]))\n```")
        XCTAssertEqual(evaluateJS(remoteScripts) as? Int, 0, "Markdown previews use the viewer too")
    }

    func testDiagramLinksCannotReplaceThePreview() throws {
        try loadDrawio(Self.diagramXML(pages: [("Page", 80, 40)]))
        _ = evaluateJS("window.open('about:blank', '_self'); 0")
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(evaluateJS("typeof GraphViewer") as? String, "function", "The preview page should still be there")
    }

    func testStencilsAreDrawnFromTheBundle() throws {
        let xml = "<mxGraphModel><root><mxCell id=\"0\"/><mxCell id=\"1\" parent=\"0\"/>"
            + "<mxCell id=\"2\" style=\"shape=mxgraph.aws4.lambda_function;fillColor=#ED7100;\" vertex=\"1\" parent=\"1\">"
            + "<mxGeometry width=\"78\" height=\"78\" as=\"geometry\"/></mxCell></root></mxGraphModel>"
        try loadDrawio(xml)
        XCTAssertTrue(waitForJS("document.querySelector('.mxgraph svg path') !== null"),
                      "An unknown shape would be drawn as a plain rectangle")
    }

    func testPicturesAndFormulasComeFromTheBundle() throws {
        let picture = "img/lib/azure2/compute/Virtual_Machine.svg"
        let cells = [picture, "https://app.diagrams.net/" + picture].enumerated().map { index, url in
            "<mxCell id=\"p\(index)\" style=\"shape=image;image=\(url);\" vertex=\"1\" parent=\"1\">"
                + "<mxGeometry x=\"\(index * 100)\" width=\"60\" height=\"60\" as=\"geometry\"/></mxCell>"
        }.joined()
        let xml = "<mxGraphModel math=\"1\"><root><mxCell id=\"0\"/><mxCell id=\"1\" parent=\"0\"/>\(cells)"
            + "<mxCell id=\"f\" value=\"$$a^2$$\" style=\"html=1;\" vertex=\"1\" parent=\"1\">"
            + "<mxGeometry y=\"100\" width=\"100\" height=\"60\" as=\"geometry\"/></mxCell></root></mxGraphModel>"
        for load in [loadDrawio, { try self.loadMarkdown("```drawio\n\($0)\n```") }] {
            try load(xml)
            XCTAssertTrue(waitForJS("document.querySelector('.mxgraph mjx-container svg') !== null"),
                          "MathJax should replace the formula")
            let urls = evaluateJS("Array.from(document.querySelectorAll('.mxgraph image'))"
                + ".map(i => i.getAttributeNS('http://www.w3.org/1999/xlink', 'href') || i.getAttribute('href'))")
                as? [String]
            XCTAssertEqual(urls?.count, 2)
            for url in urls ?? [] {
                let file = try XCTUnwrap(URL(string: url), url)
                XCTAssertTrue(file.isFileURL && FileManager.default.fileExists(atPath: file.path), url)
            }
        }
    }

    func testPicturesInLabelsComeFromTheBundle() throws {
        let picture = "img/lib/azure2/compute/Virtual_Machine.svg"
        let urls = [picture, "https://app.diagrams.net/" + picture, "https://example.invalid/" + picture]
        let cells = urls.enumerated().map { index, url in
            "<mxCell id=\"p\(index)\" value=\"&lt;img src=&quot;\(url)&quot; width=&quot;30&quot;&gt;\" style=\"html=1;\""
                + " vertex=\"1\" parent=\"1\"><mxGeometry x=\"\(index * 100)\" width=\"60\" height=\"60\" as=\"geometry\"/></mxCell>"
        }.joined()
        let xml = "<mxGraphModel><root><mxCell id=\"0\"/><mxCell id=\"1\" parent=\"0\"/>\(cells)</root></mxGraphModel>"
        for load in [loadDrawio, { try self.loadMarkdown("```drawio\n\($0)\n```") }] {
            try load(xml)
            XCTAssertTrue(
                waitForJS("Array.from(document.querySelectorAll('.mxgraph img')).map(i => i.naturalWidth > 0).join() === 'true,true,false'"),
                "draw.io's own pictures should load, and no others")
        }
    }

    func testViewerIsOnlyLoadedForDocumentsThatNeedIt() throws {
        try loadMarkdown("# Hello")
        XCTAssertEqual(evaluateJS("typeof GraphViewer") as? String, "undefined")
    }

    // MARK: - RTL Detection Tests

    func testRTLContentSetsDirection() throws {
        try loadMarkdown("# \u{0645}\u{0631}\u{062D}\u{0628}\u{0627}\n\n\u{0647}\u{0630}\u{0627} \u{0646}\u{0635} \u{0639}\u{0631}\u{0628}\u{064A}")

        let dir = evaluateJS("document.documentElement.dir") as? String
        XCTAssertEqual(dir, "rtl", "Arabic content should set dir=rtl on <html>")
    }

    func testLTRContentDoesNotSetDirection() throws {
        try loadMarkdown("# Hello\n\nThis is English text")

        let dir = evaluateJS("document.documentElement.dir") as? String
        XCTAssertTrue(dir == nil || dir == "" || dir == "ltr",
                      "English content should not set dir=rtl")
    }

    // MARK: - GitHub Alerts (All Types)

    func testAllAlertTypesRender() throws {
        try loadMarkdown(
            "> [!NOTE]\n> A note\n\n" +
            "> [!TIP]\n> A tip\n\n" +
            "> [!IMPORTANT]\n> Important info\n\n" +
            "> [!WARNING]\n> A warning\n\n" +
            "> [!CAUTION]\n> Use caution"
        )

        for type in ["note", "tip", "important", "warning", "caution"] {
            let found = evaluateJS(
                "document.querySelector('.markdown-alert-\(type)') !== null"
            ) as? Bool
            XCTAssertEqual(found, true, "\(type) alert should render with .markdown-alert-\(type) class")
        }
    }

    func testRegularBlockquoteNotConvertedToAlert() throws {
        try loadMarkdown("> Just a normal blockquote\n> with no alert marker")

        let alertCount = evaluateJS("document.querySelectorAll('.markdown-alert').length") as? Int
        XCTAssertEqual(alertCount, 0, "Regular blockquote should not become an alert")
    }

    func testAlertTextColourNotMuted() throws {
        try loadMarkdown("> [!NOTE]\n> This text should not be muted")

        let colour = evaluateJS(
            "getComputedStyle(document.querySelector('.markdown-alert-note')).color"
        ) as? String
        let bodyColour = evaluateJS(
            "getComputedStyle(document.body).color"
        ) as? String
        XCTAssertEqual(colour, bodyColour, "Alert text should use normal text colour, not blockquote muted colour")
    }

    // MARK: - ToC with Test File

    func testTocFromTestFile() throws {
        let testFile = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("TestFiles/headings-toc.md")

        let markdown = try String(contentsOf: testFile, encoding: .utf8)
        try loadMarkdown(markdown)

        let tocLinks = evaluateJS("document.querySelectorAll('#toc a').length") as? Int
        XCTAssertNotNil(tocLinks)
        XCTAssertGreaterThanOrEqual(tocLinks ?? 0, 8, "headings-toc.md has 8+ headings, ToC should have links for each")

        // Verify nested indentation exists
        let hasLevel3 = evaluateJS("document.querySelector('#toc li[data-level=\"3\"]') !== null") as? Bool
        XCTAssertEqual(hasLevel3, true, "ToC should have level-3 entries for ### headings")
    }

    func testDuplicateHeadingsGetUniqueAnchors() throws {
        try loadMarkdown("# Same\n\n## Same\n\nText")

        let id1 = evaluateJS("document.querySelectorAll('#content h1')[0]?.id") as? String
        let id2 = evaluateJS("document.querySelectorAll('#content h2')[0]?.id") as? String
        XCTAssertNotNil(id1)
        XCTAssertNotNil(id2)
        XCTAssertNotEqual(id1, id2, "Duplicate headings should get disambiguated anchor IDs")
    }

    func testHeadingAnchorsAvoidTakenSlugs() throws {
        try loadMarkdown("# a\n\n# a-1\n\n# a\n\n# `b` **c**")

        let ids = evaluateJS("Array.from(document.querySelectorAll('#content h1'), h => h.id).join()") as? String
        XCTAssertEqual(ids, "heading-a,heading-a-1,heading-a-2,heading-b-c")
    }

    // MARK: - Input that used to take minutes

    func testManyEqualHeadingsRender() throws {
        try loadMarkdown(String(repeating: "# a\n", count: 12_500))

        let id = evaluateJS("Array.from(document.querySelectorAll('#content h1')).pop().id") as? String
        XCTAssertEqual(id, "heading-a-12499")
    }

    /// Text after such a line may get no links, because it uses up MAX_CHECKED in render.js.
    func testLongLineOfLinkPrefixesRenders() throws {
        try loadMarkdown("See www.example.com/a.\n\n" + String(repeating: "www.", count: 6_000))

        let links = evaluateJS("Array.from(document.querySelectorAll('#content a'), a => a.href).join()") as? String
        XCTAssertEqual(links, "http://www.example.com/a")
    }

    func testLongListKeepsItsMarkers() throws {
        try loadMarkdown("3. item\n" + String(repeating: "1. item\n", count: 6_000))

        let marker = evaluateJS(
            "getComputedStyle(document.querySelectorAll('#content li')[1], '::before').content") as? String
        XCTAssertEqual(marker, "\"4.\"")
    }

    func testHugeMacrosShowAnError() throws {
        let macros = "\\def\\a{" + String(repeating: "x", count: 1_000) + "}" + String(repeating: "\\a", count: 900)
        try loadMarkdown("$$\(macros)$$\n\n$$\\def\\b#1{#1^2}\\b{y}$$")

        let counts = evaluateJS(
            "['.katex-error', '.katex'].map(s => document.querySelectorAll(s).length).join()") as? String
        XCTAssertEqual(counts, "1,1", "Only the huge formula should fail")
    }

    func testBlockDiagramWithHugeGapStaysText() throws {
        try loadMarkdown("```mermaid\nblock-beta\nspace:100000000\na\n```\n\n```mermaid\ngraph TD\nA-->B\n```")

        XCTAssertTrue(waitForJS("document.querySelectorAll('.mermaid')[1].querySelector('svg') !== null"),
                      "The other diagram should be drawn")
        let text = evaluateJS("document.querySelector('.mermaid').textContent") as? String
        XCTAssertEqual(text?.contains("space:100000000"), true)
    }

    // MARK: - RTL with Test File

    func testRTLTestFileRendersCorrectly() throws {
        let testFile = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("TestFiles/rtl-test.md")

        let markdown = try String(contentsOf: testFile, encoding: .utf8)
        try loadMarkdown(markdown)

        let dir = evaluateJS("document.documentElement.dir") as? String
        XCTAssertEqual(dir, "rtl", "Arabic test file should trigger RTL")

        // Code block should remain LTR
        let codeDir = evaluateJS(
            "getComputedStyle(document.querySelector('#content pre')).direction"
        ) as? String
        XCTAssertEqual(codeDir, "ltr", "Code blocks should remain LTR in RTL documents")
    }

    func testRTLBlockquoteBorderOnCorrectSide() throws {
        try loadMarkdown("# \u{0645}\u{0631}\u{062D}\u{0628}\u{0627}\n\n> \u{0627}\u{0642}\u{062A}\u{0628}\u{0627}\u{0633}")

        let dir = evaluateJS("document.documentElement.dir") as? String
        XCTAssertEqual(dir, "rtl", "Should be RTL")

        // border-inline-start resolves to border-right in RTL
        let borderRight = evaluateJS(
            "parseFloat(getComputedStyle(document.querySelector('#content blockquote')).borderRightWidth)"
        ) as? Double
        XCTAssertGreaterThan(borderRight ?? 0, 0, "In RTL, blockquote border-inline-start should resolve to border-right")
    }

    // MARK: - Test File Rendering

    func testMultipleTestFilesRender() throws {
        let testFilesDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // QuickMarkTests/
            .deletingLastPathComponent()  // project root
            .appendingPathComponent("TestFiles")

        let mdFiles = try FileManager.default.contentsOfDirectory(at: testFilesDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }

        XCTAssertGreaterThan(mdFiles.count, 0, "Should find test .md files")

        for file in mdFiles {
            let markdown = try String(contentsOf: file, encoding: .utf8)
            let bundle = Bundle(for: type(of: self))
            let html = HTMLBuilder.build(markdown: markdown, bundle: bundle)

            let tempFile = FileManager.default.temporaryDirectory
                .appendingPathComponent("test-\(UUID().uuidString).html")
            try html.write(to: tempFile, atomically: true, encoding: .utf8)
            addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

            navigationExpectation = expectation(description: "Page loaded: \(file.lastPathComponent)")
            webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
            wait(for: [navigationExpectation!], timeout: 15)

            let length = evaluateJS("document.getElementById('content').innerHTML.length") as? Int
            XCTAssertGreaterThan(length ?? 0, 0, "\(file.lastPathComponent) should render non-empty content")
        }
    }

    // MARK: - Links

    private static let filler = String(repeating: "\n\npara", count: 100) + "\n\n"

    /// Polls until the JS expression is true, for up to 5 seconds.
    private func waitForJS(_ expression: String) -> Bool {
        for _ in 0..<50 {
            if evaluateJS(expression) as? Bool == true { return true }
            let exp = expectation(description: "poll wait")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { exp.fulfill() }
            wait(for: [exp], timeout: 1)
        }
        return false
    }

    func testInPageLinkScrollsDespiteBaseTag() throws {
        try loadMarkdown("[go](#my-section)" + Self.filler + "# My Section" + Self.filler, baseHref: "file:///tmp/")
        _ = evaluateJS("document.querySelector('#content a').click(); true")
        XCTAssertTrue(waitForJS("window.scrollY > 200"), "In-page link should scroll to the heading (\(pageState()))")
    }

    func testFootnoteLinkScrollsDespiteBaseTag() throws {
        try loadMarkdown("Text[^1]" + Self.filler + "[^1]: Note", baseHref: "file:///tmp/")
        _ = evaluateJS("document.querySelector('.footnote-ref a').click(); true")
        XCTAssertTrue(waitForJS("window.scrollY > 200"), "Footnote reference should scroll to the footnote (\(pageState()))")
    }

    func testInitialAnchorScrollsToHeading() throws {
        try loadMarkdown("# Top" + Self.filler + "# My Section" + Self.filler, initialAnchor: "my-section")
        XCTAssertTrue(waitForJS("window.scrollY > 200"), "Should open at the linked heading")
    }

    func testInitialAnchorStaysInPlaceWhenDiagramsAppearAboveIt() throws {
        let diagram = "\n\n```mermaid\nsequenceDiagram\nA->>B: one\nB->>A: two\nA->>B: three\n```\n\n"
        try loadMarkdown("# Top" + String(repeating: diagram, count: 4) + "# My Section" + Self.filler,
                         initialAnchor: "my-section")
        XCTAssertTrue(waitForJS("document.querySelectorAll('.mermaid svg').length === 4"), "Diagrams should render")
        XCTAssertTrue(
            waitForJS("Math.abs(document.getElementById('heading-my-section').getBoundingClientRect().top) < 2"),
            "The linked heading should stay at the top (\(pageState()))")
    }

    func testInPageLinksKeepCombiningMarks() throws {
        try loadMarkdown("[go](#परिचय)" + Self.filler + "# परिचय" + Self.filler)
        _ = evaluateJS("document.querySelector('#content a').click(); true")
        XCTAssertTrue(waitForJS("window.scrollY > 200"), "In-page link should scroll to the heading (\(pageState()))")
    }

    /// WebKit paints positioned elements in a foreignObject at the diagram's origin.
    func testFormulasInMermaidLabelsAreNotPositioned() throws {
        try loadMarkdown("```mermaid\nflowchart LR\nA[\"$$x^2$$\"] --> B\n```")
        XCTAssertTrue(waitForJS("document.querySelector('.mermaid .katex') !== null"), "Formula should render")
        XCTAssertEqual(evaluateJS("getComputedStyle(document.querySelector('.mermaid .katex')).position") as? String,
                       "static")
    }

    func testFrontMatterBecomesTable() throws {
        try loadMarkdown("---\r\ntitle: \"A: b\"\r\ntags: [x, y]\r\naliases:\r\n  - One\r\n  - Two\r\n---\r\n# Heading\r\n")
        XCTAssertEqual(
            evaluateJS("Array.from(document.querySelectorAll('.front-matter :is(th, td)')).map(c => c.textContent).join('|')")
                as? String,
            "title|tags|aliases|A: b|x, y|One, Two")
        XCTAssertEqual(evaluateJS("document.querySelectorAll('#content :is(h1, h2, hr)').length") as? Int, 1,
                       "Only the document's own heading should be left")
    }

    func testRuleAtStartIsNotFrontMatter() throws {
        for markdown in ["---\n\nNote: text\n\n---\n", "---\nJust words\n---\n", "---\ntitle: x\n\nNo end"] {
            try loadMarkdown(markdown)
            XCTAssertEqual(evaluateJS("document.querySelectorAll('.front-matter').length") as? Int, 0, markdown)
            XCTAssertNotEqual(evaluateJS("document.querySelectorAll('#content hr').length") as? Int, 0, markdown)
        }
    }

    func testFileNamesAreNotAutolinked() throws {
        try loadMarkdown("README.md and main.rs, but www.example.com and https://example.org")
        let links = evaluateJS(
            "Array.from(document.querySelectorAll('#content a')).map(a => a.textContent).join(' ')"
        ) as? String
        XCTAssertEqual(links, "www.example.com https://example.org")
    }

    func testRemoteImageBecomesLink() throws {
        try loadMarkdown("![Badge](https://example.invalid/a.png)\n\n![Local](a.png)")
        XCTAssertEqual(evaluateJS("document.querySelectorAll('#content img').length") as? Int, 1,
                       "Only the local image should produce an <img>")
        XCTAssertEqual(evaluateJS("document.querySelector('#content a').textContent") as? String, "Badge")
    }

    // MARK: - Interaction

    func testTaskListCheckboxesAreDisabled() throws {
        try loadMarkdown("- [ ] todo\n- [x] done")
        XCTAssertEqual(evaluateJS("document.querySelectorAll('#content input:disabled').length") as? Int, 2)
    }

    func testTocResizeHandleStaysInPlaceWhenListScrolls() throws {
        try loadMarkdown((1...100).map { "# Heading \($0)" }.joined(separator: "\n\n"))
        let top = evaluateJS(
            "document.querySelector('#toc ul').scrollTop = 300;" +
            "document.querySelector('.toc-resize-handle').getBoundingClientRect().top"
        ) as? Double
        XCTAssertEqual(top, 0, "Handle should not scroll away with the list")
    }

    // MARK: - Alert and Page Edge Cases

    func testAlertMarkerVariants() throws {
        try loadMarkdown("> [!note]\n> lower case\n\n> [!TIP]\n>\n> separate paragraph\n\n> - [!NOTE]\n>   in a list")
        XCTAssertEqual(evaluateJS("document.querySelectorAll('.markdown-alert').length") as? Int, 2,
                       "A marker inside a nested list should not turn the blockquote into an alert")
        XCTAssertEqual(evaluateJS("document.querySelectorAll('.markdown-alert-tip p').length") as? Int, 2,
                       "The title should replace the marker's own paragraph")
        XCTAssertEqual(evaluateJS("document.querySelector('.markdown-alert-title').textContent") as? String, "Note")
    }

    func testDrawioPageNameStartingWithDigit() throws {
        let xml = "<mxfile><diagram name=\"a\"/><diagram name=\"b\"/><diagram name=\"1st draft\"/></mxfile>"
        try loadMarkdown("```drawio page=1st draft\n\(xml)\n```")
        let page = evaluateJS("JSON.parse(document.querySelector('.mxgraph').getAttribute('data-mxgraph')).page") as? Int
        XCTAssertEqual(page, 2, "'1st draft' is a page name, not index 1")
    }

    func testRTLPresentationForms() throws {
        try loadMarkdown("\u{FB2A}\u{FE8D}\u{FEFB}")
        XCTAssertEqual(evaluateJS("document.documentElement.dir") as? String, "rtl")
    }

    // MARK: - Draw.io Errors and Dark Mode

    func testInvalidDiagramShowsMessageAndDoesNotStopLaterOnes() throws {
        let xml = Self.diagramXML(pages: [("Only", 100, 50)])
        try loadMarkdown("```drawio\n<mxfile></mxfile>\n```\n\n```drawio\n\(xml)\n```")
        XCTAssertTrue(waitForJS("document.querySelectorAll('.mxgraph')[1].querySelector('svg') !== null"),
                      "A diagram after an invalid one should render")
        let message = evaluateJS("document.querySelector('.mxgraph').textContent") as? String
        XCTAssertTrue(message?.contains("can't be displayed") == true)
    }

    func testInvalidDrawioFileShowsMeasurableMessage() throws {
        try loadDrawio("not a diagram")
        XCTAssertEqual(evaluateJS("document.querySelectorAll('.drawio-error').length") as? Int, 1)
        XCTAssertNotNil(evaluateJS(MxGraphHelper.measureScript) as? [Double],
                        "The preview waits for a size before it is shown")
    }

    func testDrawioLinesAreLightInDarkMode() throws {
        webView.appearance = NSAppearance(named: .darkAqua)
        try loadDrawio(Self.diagramXML(pages: [("Only", 100, 50)]))
        // The first shape's outline has no colour of its own, so it is black in light mode
        let stroke = evaluateJS("getComputedStyle(document.querySelector('.mxgraph svg rect')).stroke") as? String
        XCTAssertEqual(stroke, "rgb(255, 255, 255)")
    }

    // MARK: - Table of Contents Entries

    func testTocLabelsUseVisibleText() throws {
        try loadMarkdown("# ![Logo](a.png)\n\n## Mass $m$\n\n## Note[^1]\n\n##\n\n[^1]: text")
        let labels = evaluateJS(
            "Array.from(document.querySelectorAll('#toc a')).map(a => a.textContent).join('|')") as? String
        XCTAssertEqual(labels, "Logo|Mass m|Note")
    }

    func testTocHighlightsFirstHeadingThenClickedOne() throws {
        try loadMarkdown("# A\n\n## B" + Self.filler + "## C\n\n## D")
        let active = "Array.from(document.querySelectorAll('#toc a.active')).map(a => a.textContent).join('|')"
        XCTAssertEqual(evaluateJS(active) as? String, "A", "The top of the document belongs to the first heading")
        // C can't scroll up to the reading line because the document ends below it
        _ = evaluateJS("document.querySelector('#toc a[href=\"#heading-c\"]').click(); 0")
        XCTAssertTrue(waitForJS("window.scrollY > 200"), "ToC link should scroll to the heading (\(pageState()))")
        XCTAssertEqual(evaluateJS(active) as? String, "C")
    }

    // MARK: - Layout

    func testWideTableScrollsWithoutWideningPage() throws {
        let row = "|" + (1...30).map { "column_\($0)|" }.joined()
        try loadMarkdown("# A\n\n# B\n\n\(row)\n|" + String(repeating: "-|", count: 30) + "\n\(row)")
        XCTAssertEqual(evaluateJS("document.documentElement.scrollWidth <= window.innerWidth") as? Bool, true)
        XCTAssertEqual(evaluateJS(
            "(t => t.scrollWidth > t.clientWidth)(document.querySelector('.table-wrap'))") as? Bool, true)
    }

    func testFormulasAndCodeStayLTRInRTLDocument() throws {
        try loadMarkdown("\u{05E9}\u{05DC}\u{05D5}\u{05DD} $a+b$ `foo()`")
        XCTAssertEqual(evaluateJS("document.documentElement.dir") as? String, "rtl",
                       "The formula's own letters should not count")
        XCTAssertEqual(evaluateJS("getComputedStyle(document.querySelector('.katex')).direction") as? String, "ltr")
        XCTAssertEqual(evaluateJS("getComputedStyle(document.querySelector('code')).unicodeBidi") as? String, "isolate")
    }
}
