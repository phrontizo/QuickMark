import XCTest

final class PlainTextPageTests: XCTestCase {

    func testTextIsEscaped() {
        let html = PlainTextPage.html(for: "<script>a && b</script>")
        XCTAssertTrue(html.contains("<pre>\n&lt;script&gt;a &amp;&amp; b&lt;/script&gt;</pre>"), html)
        XCTAssertFalse(html.contains("beginning"), "The whole text is shown")
    }

    func testLongTextIsCutOff() {
        // One character with many scalars counts by its scalars
        let text = "e" + String(repeating: "\u{301}", count: PlainTextPage.maximumLength)
        let html = PlainTextPage.html(for: text)
        XCTAssertTrue(html.contains("Only the beginning is shown."))
        XCTAssertLessThan(html.unicodeScalars.count, PlainTextPage.maximumLength + 2_000)
    }

    func testNoticeWithoutText() {
        let html = PlainTextPage.html(for: nil)
        XCTAssertTrue(html.contains("can't be previewed"))
        XCTAssertFalse(html.contains("<pre>"))
    }
}
