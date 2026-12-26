import Foundation

/// The page that replaces a preview which can't be drawn.
enum PlainTextPage {

    /// Laying out more text than this takes seconds itself.
    static let maximumLength = 500_000

    /// `text` is nil if not even that can be shown.
    static func html(for text: String?) -> String {
        var notice = "This file can't be previewed."
        var body = ""
        if let text {
            // Scalars rather than characters: one character can have any number of scalars
            let shown = String(text.unicodeScalars.prefix(maximumLength))
            notice = "This preview took too long to draw, so the file's text is shown instead."
            if shown.unicodeScalars.count < text.unicodeScalars.count { notice += " Only the beginning is shown." }
            body = "<pre>\n\(shown.htmlEscaped)</pre>\n"
        }
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <style>
        body { margin: 0; }
        p { margin: 0; padding: 10px 16px; font: 13px -apple-system, sans-serif; background: rgba(128, 128, 128, 0.15); }
        pre { margin: 0; padding: 16px; font: 12px ui-monospace, Menlo, monospace; white-space: pre-wrap; overflow-wrap: anywhere; }
        </style>
        </head>
        <body>
        <p>\(notice)</p>
        \(body)</body>
        </html>
        """
    }
}
