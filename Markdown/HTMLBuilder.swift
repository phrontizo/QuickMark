import Foundation

enum HTMLBuilder {

    /// Pure function: assembles a complete HTML document referencing resources by URL.
    /// Scripts and styles are loaded by the browser via file:// URLs rather than
    /// inlined, avoiding holding multi-megabyte JS libraries in memory.
    /// `initialAnchor` is the link fragment that render.js scrolls to after rendering.
    static func assembleHTML(
        markdownBase64: String,
        scriptURLs: [URL],
        styleURLs: [URL],
        baseHref: String? = nil,
        initialAnchor: String? = nil
    ) -> String {
        var html = "<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n"
        html += "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"

        if let href = baseHref {
            html += "<base href=\"\(href.htmlEscaped)\">\n"
        }

        for url in styleURLs {
            html += "<link rel=\"stylesheet\" href=\"\(url.absoluteString.htmlEscaped)\">\n"
        }

        html += "</head>\n<body>\n"
        html += "<nav id=\"toc\"></nav>\n"
        let anchorAttribute = initialAnchor.map { " data-initial-anchor=\"\($0.htmlEscaped)\"" } ?? ""
        html += "<article id=\"content\"\(anchorAttribute)></article>\n"
        html += "<script id=\"markdown-source\" type=\"text/plain\">\(markdownBase64)</script>\n"

        html += MxGraphHelper.viewerSetupScript + "\n"
        for url in scriptURLs {
            html += "<script src=\"\(url.absoluteString.htmlEscaped)\"></script>\n"
        }

        html += "</body>\n</html>"
        return html
    }

    /// Resource names in the order they must be loaded. render.js comes last, after the
    /// draw.io viewer if the document needs it.
    private static let scriptResources: [(name: String, ext: String)] = [
        ("markdown-it.min", "js"),
        ("markdown-it-task-lists.min", "js"),
        ("markdown-it-footnote.min", "js"),
        ("markdownItAnchor.umd", "js"),
        ("katex.min", "js"),
        ("texmath.min", "js"),
        ("highlight.min", "js"),
        ("mermaid.min", "js"),
    ]

    private static let styleResources: [(name: String, ext: String)] = [
        ("style", "css"),
        ("hljs-themes", "css"),
        ("katex-inlined.min", "css"),
        ("texmath.min", "css"),
    ]

    /// Builds a complete HTML document from markdown and bundled resources.
    static func build(markdown: String, bundle: Bundle, baseHref: String? = nil, initialAnchor: String? = nil) -> String {
        let markdownBase64 = Data(markdown.utf8).base64EncodedString()

        // The viewer is by far the largest script, so leave it out where it can't be used
        let drawioResources = markdown.contains("drawio") ? MxGraphHelper.viewerScriptNames.map { ($0, "js") } : []
        let scripts = scriptResources + drawioResources + [("render", "js")]
        let scriptURLs = scripts.compactMap { res -> URL? in
            guard let url = bundle.url(forResource: res.name, withExtension: res.ext) else {
                NSLog("QuickMarkPreview: resource not found: %@.%@", res.name, res.ext)
                return nil
            }
            return url
        }

        let styleURLs = styleResources.compactMap { res -> URL? in
            guard let url = bundle.url(forResource: res.name, withExtension: res.ext) else {
                NSLog("QuickMarkPreview: resource not found: %@.%@", res.name, res.ext)
                return nil
            }
            return url
        }

        return assembleHTML(
            markdownBase64: markdownBase64, scriptURLs: scriptURLs, styleURLs: styleURLs,
            baseHref: baseHref, initialAnchor: initialAnchor)
    }
}
