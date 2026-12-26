import XCTest
import WebKit

class AppearancePreferenceTests: XCTestCase {

    private static let keys = ["markdownAppearance", "drawioAppearance", "structuredAppearance"]
    private var originalPlistPath = ""

    override func setUp() {
        super.setUp()
        // Never touch the real preferences file: tests aren't sandboxed
        originalPlistPath = AppearancePreference.prefsPlistPath
        AppearancePreference.prefsPlistPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-prefs-\(UUID().uuidString).plist").path
        Self.keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: AppearancePreference.prefsPlistPath)
        AppearancePreference.prefsPlistPath = originalPlistPath
        Self.keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        super.tearDown()
    }

    // MARK: - Preference Storage

    func testDefaultIsSystem() {
        XCTAssertEqual(AppearancePreference.markdown, .system)
        XCTAssertEqual(AppearancePreference.drawio, .system)
        XCTAssertEqual(AppearancePreference.structured, .system)
    }

    func testMarkdownPreferencePersists() {
        AppearancePreference.markdown = .dark
        XCTAssertEqual(AppearancePreference.markdown, .dark)

        AppearancePreference.markdown = .light
        XCTAssertEqual(AppearancePreference.markdown, .light)

        AppearancePreference.markdown = .system
        XCTAssertEqual(AppearancePreference.markdown, .system)
    }

    func testDrawioPreferencePersists() {
        AppearancePreference.drawio = .light
        XCTAssertEqual(AppearancePreference.drawio, .light)

        AppearancePreference.drawio = .dark
        XCTAssertEqual(AppearancePreference.drawio, .dark)
    }

    func testMarkdownAndDrawioAreIndependent() {
        AppearancePreference.markdown = .dark
        AppearancePreference.drawio = .light

        XCTAssertEqual(AppearancePreference.markdown, .dark)
        XCTAssertEqual(AppearancePreference.drawio, .light)
    }

    // MARK: - NSAppearance Mapping

    func testSystemReturnsNil() {
        XCTAssertNil(AppearancePreference.system.nsAppearance)
    }

    func testLightReturnsAqua() {
        let appearance = AppearancePreference.light.nsAppearance
        XCTAssertNotNil(appearance)
        XCTAssertEqual(appearance?.name, .aqua)
    }

    func testDarkReturnsDarkAqua() {
        let appearance = AppearancePreference.dark.nsAppearance
        XCTAssertNotNil(appearance)
        XCTAssertEqual(appearance?.name, .darkAqua)
    }

    // MARK: - Plist Fallback

    /// The extensions have no value in their own UserDefaults and read the host app's plist.
    private func writePlist(_ value: String) {
        let dict: NSDictionary = ["markdownAppearance": value]
        XCTAssertTrue(dict.write(toFile: AppearancePreference.prefsPlistPath, atomically: true))
    }

    func testPlistFallbackWhenUserDefaultsMissing() {
        writePlist("dark")
        XCTAssertEqual(AppearancePreference.markdown, .dark, "Should read from plist when UserDefaults has no value")
    }

    func testPlistFallbackReturnsSystemForInvalidValue() {
        writePlist("invalid_value")
        XCTAssertEqual(AppearancePreference.markdown, .system, "Invalid plist value should fall back to .system")
    }

    // MARK: - WKWebView Appearance

    func testWebViewAppearanceAffectsMediaQuery() throws {
        // Both, because one of them matches the system's appearance anyway
        XCTAssertEqual(try colorScheme(for: .light), "light")
        XCTAssertEqual(try colorScheme(for: .dark), "dark")
    }

    private func colorScheme(for preference: AppearancePreference) throws -> String? {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))

        webView.appearance = preference.nsAppearance

        let html = """
        <!DOCTYPE html><html><head><meta charset="utf-8"></head>
        <body><script>
        document.title = window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
        </script></body></html>
        """

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-appearance-\(UUID().uuidString).html")
        try html.write(to: tempFile, atomically: true, encoding: .utf8)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let navExp = expectation(description: "Page loaded")
        let delegate = NavigationDelegate { navExp.fulfill() }
        webView.navigationDelegate = delegate
        webView.loadFileURL(tempFile, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        wait(for: [navExp], timeout: 10)

        let jsExp = expectation(description: "JS result")
        var result: String?
        webView.evaluateJavaScript("document.title") { value, _ in
            result = value as? String
            jsExp.fulfill()
        }
        wait(for: [jsExp], timeout: 5)

        return result
    }
}

/// Simple navigation delegate for tests.
private class NavigationDelegate: NSObject, WKNavigationDelegate {
    private let onFinish: () -> Void
    init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onFinish() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { onFinish() }
}
