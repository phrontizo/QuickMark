import Foundation

/// The app's Quick Look extensions, and whether macOS uses them.
enum PreviewExtension: String, CaseIterable, Identifiable {
    case markdown = "com.phrontizo.QuickMark.QuickMarkPreview"
    case drawio = "com.phrontizo.QuickMark.QuickMarkDrawio"
    case structured = "com.phrontizo.QuickMark.QuickMarkStructured"

    enum Status: Equatable {
        case enabled, disabled
        /// macOS doesn't know the extension (yet).
        case missing
    }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .markdown: return "Markdown previews"
        case .drawio: return "Draw.io previews"
        case .structured: return "Structured data previews"
        }
    }

    /// Asks macOS. This takes a moment, so don't call it on the main thread.
    func status() -> Status {
        Self.status(of: rawValue, in: Self.pluginkit("-m", "-i", rawValue))
    }

    /// Makes the same choice as the switch in System Settings. While an extension is
    /// disabled, another app's extension can provide the preview.
    func setEnabled(_ isEnabled: Bool) {
        _ = Self.pluginkit("-e", isEnabled ? "use" : "ignore", "-i", rawValue)
    }

    /// `output` has one line per installed copy, starting with "-" if the user disabled
    /// it. Without a match pluginkit can print a message instead.
    static func status(of bundleID: String, in output: String) -> Status {
        let copies = output.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.contains(bundleID) }
        if copies.isEmpty { return .missing }
        return copies.contains { !$0.hasPrefix("-") } ? .enabled : .disabled
    }

    private static func pluginkit(_ arguments: String...) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            NSLog("QuickMark: pluginkit failed: %@", error.localizedDescription)
            return ""
        }
    }
}
