import Foundation

extension String {
    /// Escapes the string for safe embedding in HTML (attributes or element content).
    /// Handles the five characters recommended by OWASP: & < > " '
    ///
    /// Works on bytes. Comparing Characters (or using `replacingOccurrences`) would miss a
    /// quote followed by a combining mark, which an HTML parser still sees as a quote.
    /// Appending to a `String.UnicodeScalarView` would take minutes for a large file.
    var htmlEscaped: String {
        var result: [UInt8] = []
        result.reserveCapacity(utf8.count)
        for byte in utf8 {
            switch byte {
            case UInt8(ascii: "&"): result.append(contentsOf: "&amp;".utf8)
            case UInt8(ascii: "<"): result.append(contentsOf: "&lt;".utf8)
            case UInt8(ascii: ">"): result.append(contentsOf: "&gt;".utf8)
            case UInt8(ascii: "\""): result.append(contentsOf: "&quot;".utf8)
            case UInt8(ascii: "'"): result.append(contentsOf: "&#x27;".utf8)
            default: result.append(byte)
            }
        }
        return String(decoding: result, as: UTF8.self)
    }
}
