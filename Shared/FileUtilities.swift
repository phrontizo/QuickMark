import Foundation

enum FileUtilities {

    /// Reads a text file. A byte order mark decides the encoding when there is one
    /// (and is dropped from the result); otherwise UTF-8 is tried first, falling
    /// back to ISO Latin 1.
    static func readFile(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        for (bom, encoding) in byteOrderMarks where data.starts(with: bom) {
            if let text = String(data: data.dropFirst(bom.count), encoding: encoding) {
                return text
            }
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        guard let latin1 = String(data: data, encoding: .isoLatin1) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return latin1
    }

    /// The UTF-32 marks come first: the little-endian one starts with the UTF-16 mark.
    private static let byteOrderMarks: [(bom: [UInt8], encoding: String.Encoding)] = [
        ([0xEF, 0xBB, 0xBF], .utf8),
        ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian),
        ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
        ([0xFF, 0xFE], .utf16LittleEndian),
        ([0xFE, 0xFF], .utf16BigEndian),
    ]

    /// Removes temp HTML files with the given prefix that are older than 5 minutes.
    static func cleanupStaleTempFiles(prefix: String) {
        let tempDir = FileManager.default.temporaryDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: tempDir, includingPropertiesForKeys: [.creationDateKey]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-300) // 5 minutes ago
        for file in files where file.lastPathComponent.hasPrefix(prefix) && file.pathExtension == "html" {
            guard let created = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  created < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
