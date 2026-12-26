import Foundation

enum HTMLBuilder {

    /// The page's scripts in the order they must be loaded.
    private static let scripts = [
        "markdown-it.min.js",
        "markdown-it-task-lists.min.js",
        "markdown-it-footnote.min.js",
        "markdownItAnchor.umd.js",
        "katex.min.js",
        "texmath.min.js",
        "highlight.min.js",
        "mermaid.min.js",
        "render.js",
    ]

    private static let styles = [
        "style.css",
        "hljs-themes.css",
        "katex-inlined.min.css",
        "texmath.min.css",
    ]

    /// Builds the page that renders a markdown document in `directory`.
    /// `initialAnchor` is the link fragment that render.js scrolls to after rendering.
    static func build(markdown: String, directory: URL, initialAnchor: String? = nil) -> String {
        let anchorAttribute = initialAnchor.map { " data-initial-anchor=\"\($0.htmlEscaped)\"" } ?? ""
        // The viewer is by far the largest script, so leave it out where it can't be used
        let viewer = markdown.contains("drawio") ? MxGraphHelper.viewerScripts + "\n" : ""
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <base href="\(PreviewURL.document(in: directory).absoluteString.htmlEscaped)">
        \(styles.map(styleElement).joined(separator: "\n"))
        </head>
        <body>
        <nav id="toc"></nav>
        <article id="content"\(anchorAttribute)></article>
        <script id="markdown-source" type="text/plain">\(Data(markdown.utf8).base64EncodedString())</script>
        \(viewer)\(scripts.map(scriptElement).joined(separator: "\n"))
        </body>
        </html>
        """
    }

    private static func styleElement(_ name: String) -> String {
        "<link rel=\"stylesheet\" href=\"\(PreviewURL.app(name))\">"
    }

    private static func scriptElement(_ name: String) -> String {
        "<script src=\"\(PreviewURL.app(name))\"></script>"
    }
}
