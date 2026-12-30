import XCTest

class FileUtilitiesTests: XCTestCase {

    func testReadFileHonoursByteOrderMark() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("test-bom-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let text = "# Tïtle\n"

        let cases: [([UInt8], String.Encoding)] = [
            ([0xEF, 0xBB, 0xBF], .utf8),
            ([0xFF, 0xFE], .utf16LittleEndian),
            ([0xFE, 0xFF], .utf16BigEndian),
            ([0xFF, 0xFE, 0x00, 0x00], .utf32LittleEndian),
            ([0x00, 0x00, 0xFE, 0xFF], .utf32BigEndian),
        ]
        for (bom, encoding) in cases {
            try (Data(bom) + text.data(using: encoding)!).write(to: file)
            XCTAssertEqual(try FileUtilities.readFile(at: file), text, "\(encoding)")
        }
    }

    func testReadFileDecodesWindows1252Punctuation() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("test-cp1252-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        try Data([0x93, 0x68, 0x69, 0x94, 0x20, 0x80, 0x35, 0x20, 0x97, 0x20, 0xE9]).write(to: file)
        XCTAssertEqual(try FileUtilities.readFile(at: file), "\u{201C}hi\u{201D} \u{20AC}5 \u{2014} \u{E9}")
    }

    func testReadFileUsesTheEncodingOfAnXMLFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("test-xml-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let cases: [(String, [UInt8], String)] = [
            ("<?xml version=\"1.0\" encoding=\"windows-1251\"?>", [0xCF, 0xF0, 0xE8], "\u{41F}\u{440}\u{438}"),
            ("<?xml version='1.0' encoding='ISO-8859-1'?>", [0x93, 0xE9, 0x94], "\u{201C}\u{E9}\u{201D}"),
            ("<?xml version=\"1.0\" encoding=\"UTF-16\"?>", [0xE9], "\u{E9}"),
            ("<?xml version=\"1.0\" encoding=\"unknown\"?>", [0xE9], "\u{E9}"),
        ]
        for (declaration, bytes, text) in cases {
            try (Data(declaration.utf8) + Data(bytes)).write(to: file)
            XCTAssertEqual(try FileUtilities.readFile(at: file), declaration + text)
        }
    }

    func testReadFileRefusesPipesAndLargeFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }

        // Opening a pipe that nobody writes to would block for ever
        let pipe = folder.appendingPathComponent("pipe")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        let link = folder.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: pipe)
        for url in [pipe, link, folder, URL(fileURLWithPath: "/dev/zero")] {
            XCTAssertThrowsError(try FileUtilities.readFile(at: url), url.path)
        }

        let file = folder.appendingPathComponent("file")
        try "12345".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(try FileUtilities.readFile(at: file, maximumSize: 5), "12345")
        XCTAssertThrowsError(try FileUtilities.readFile(at: file, maximumSize: 4))
    }
}
