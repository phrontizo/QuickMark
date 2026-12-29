import Foundation

enum FileUtilities {

    /// Reads a text file. A byte order mark decides the encoding when there is one
    /// (and is dropped from the result); otherwise UTF-8 is tried first, then the
    /// encoding that an XML file declares, and finally Windows-1252.
    ///
    /// Fails for a file larger than `maximumSize`, because a page takes many times the
    /// memory of the file it shows.
    static func readFile(at url: URL, maximumSize: Int = 50_000_000) throws -> String {
        // Reading a named pipe or a device may never end. stat() follows symbolic links.
        var info = stat()
        if stat(url.path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadUnknown) }
            guard info.st_size <= maximumSize else { throw CocoaError(.fileReadTooLarge) }
        }
        let data = try Data(contentsOf: url)
        for (bom, encoding) in byteOrderMarks where data.starts(with: bom) {
            if let text = String(data: data.dropFirst(bom.count), encoding: encoding) {
                return text
            }
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let encoding = declaredXMLEncoding(of: data), let text = String(data: data, encoding: encoding) {
            return text
        }
        return decodeWindows1252(data)
    }

    /// The encoding in an XML declaration, such as `<?xml version="1.0" encoding="koi8-r"?>`.
    private static func declaredXMLEncoding(of data: Data) -> String.Encoding? {
        guard data.starts(with: Array("<?xml".utf8)),
              let start = String(data: data.prefix(200), encoding: .isoLatin1),
              let name = start.prefixMatch(of: #/<\?xml[^>]*?\sencoding\s*=\s*["']([\w.:-]+)["']/#)?.output.1 else { return nil }
        let encoding = CFStringConvertIANACharSetNameToEncoding(String(name) as CFString)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        let result = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
        // Text with a readable declaration isn't UTF-16 or UTF-32. Like browsers, read
        // ISO Latin 1 and ASCII as Windows-1252, which has more characters.
        let isWrong = [.isoLatin1, .ascii, .utf16, .utf16BigEndian, .utf16LittleEndian,
                       .utf32, .utf32BigEndian, .utf32LittleEndian].contains(result)
        return isWrong ? nil : result
    }

    /// Windows-1252 is ISO Latin 1 with punctuation such as curly quotes, dashes and
    /// the euro sign in place of the control characters 0x80-0x9F. Decoding by hand
    /// can't fail, unlike `String.Encoding.windowsCP1252`, which rejects the five
    /// undefined bytes.
    private static func decodeWindows1252(_ data: Data) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(data.count)
        for byte in data {
            let isRemapped = (0x80...0x9F).contains(byte)
            scalars.append(isRemapped ? windows1252Punctuation[Int(byte) - 0x80] : Unicode.Scalar(byte))
        }
        return String(scalars)
    }

    /// What bytes 0x80-0x9F stand for. The undefined ones map to themselves.
    private static let windows1252Punctuation: [Unicode.Scalar] = [
        "\u{20AC}", "\u{81}", "\u{201A}", "\u{0192}", "\u{201E}", "\u{2026}", "\u{2020}", "\u{2021}",
        "\u{02C6}", "\u{2030}", "\u{0160}", "\u{2039}", "\u{0152}", "\u{8D}", "\u{017D}", "\u{8F}",
        "\u{90}", "\u{2018}", "\u{2019}", "\u{201C}", "\u{201D}", "\u{2022}", "\u{2013}", "\u{2014}",
        "\u{02DC}", "\u{2122}", "\u{0161}", "\u{203A}", "\u{0153}", "\u{9D}", "\u{017E}", "\u{0178}",
    ]

    /// The UTF-32 marks come first: the little-endian one starts with the UTF-16 mark.
    private static let byteOrderMarks: [(bom: [UInt8], encoding: String.Encoding)] = [
        ([0xEF, 0xBB, 0xBF], .utf8),
        ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian),
        ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
        ([0xFF, 0xFE], .utf16LittleEndian),
        ([0xFE, 0xFF], .utf16BigEndian),
    ]
}
