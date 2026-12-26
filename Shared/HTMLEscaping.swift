import Foundation

extension String {
    /// Escapes the string for safe embedding in HTML (attributes or element content).
    /// Handles the five characters recommended by OWASP: & < > " '
    ///
    /// Works on Unicode scalars because an HTML parser does. Comparing Characters (or
    /// using `replacingOccurrences`) would miss a quote followed by a combining mark.
    var htmlEscaped: String {
        var result = String.UnicodeScalarView()
        result.reserveCapacity(unicodeScalars.count)
        for scalar in unicodeScalars {
            switch scalar {
            case "&": result.append(contentsOf: "&amp;".unicodeScalars)
            case "<": result.append(contentsOf: "&lt;".unicodeScalars)
            case ">": result.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": result.append(contentsOf: "&quot;".unicodeScalars)
            case "'": result.append(contentsOf: "&#x27;".unicodeScalars)
            default: result.append(scalar)
            }
        }
        return String(result)
    }
}
