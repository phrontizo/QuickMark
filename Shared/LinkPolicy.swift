import Foundation

enum LinkAction {
    case renderMarkdown(URL)
    case openExternal(URL)
    case block
}

enum LinkPolicy {

    /// Determines the action for a clicked link URL.
    /// - Local .md/.markdown files → render inline
    /// - http/https URLs → open externally
    /// - Everything else (custom schemes, javascript:, etc.) → block
    static func action(for url: URL) -> LinkAction {
        if url.isFileURL, ["md", "markdown"].contains(url.pathExtension.lowercased()) {
            return .renderMarkdown(url)
        }
        if let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            return .openExternal(url)
        }
        return .block
    }

    /// Whether a navigation that isn't a link click may go ahead in the main frame.
    /// Only the generated page may load (or reload) this way, so that a script can't
    /// replace the preview. Compares names, which contain a UUID, because the system
    /// may resolve /var to /private/var.
    static func isPreviewPage(_ url: URL?, tempFile: URL?) -> Bool {
        guard let url, let tempFile, url.isFileURL else { return false }
        return url.lastPathComponent == tempFile.lastPathComponent
    }
}
