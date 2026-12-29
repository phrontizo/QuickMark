import Foundation

enum MarkdownProcessor {

    // MARK: - Draw.io references

    /// Matches `![alt](path.drawio)`, with an optional `#fragment`, an optional
    /// "title", and optional `<…>` around the destination. A bare path or fragment may
    /// contain one level of balanced parentheses, as in `diagram (1).drawio`. Every
    /// class excludes its opening delimiter, and a run of spaces is only matched as a
    /// whole, so a failed match stops early.
    private static let drawioPattern = #/
        !\[ [^\[\]\n]* \]
        \( [\ \t]*+
        (?:
            < (?<anglePath> [^<>\#\n]+ \.(?i:drawio) ) (?: \# (?<angleFragment> [^<>\n]* ) )? >
          |
            (?<barePath> (?: [^()\#\n] | \( [^()\n]* \) )+? \.(?i:drawio) ) (?: \# (?<bareFragment> (?: [^()\ \t\n] | [\ \t]++ | \( [^()\n]* \) )*? ) )?
        )
        (?: [\ \t]+ (?: "[^"\n]*" | '[^'\n]*' ) )?
        [\ \t]* \)
    /#

    /// Blockquote markers, list markers and indentation at the start of a line.
    private static let containerPattern = #/(?:[ \t]*(?:>|[-*+](?=[ \t])|[0-9]{1,9}[.)](?=[ \t])))*[ \t]*/#

    // Not written where they are used, because a regex literal is compiled each time it runs
    private static let linkEndPattern = #/\]\([^)\n]*\)/#
    private static let blockMarkerPattern = #/>|(?:-+|\++|\*+|\#+|=+)(?:[ \t]|$)/#
    private static let listNumberPattern = #/([0-9]{1,9})[.)](?:[ \t]|$)/#
    private static let backticksPattern = #/`+/#

    /// The most text that the diagrams may add to a document, because a short document
    /// can refer to the same large file many times. Later references stay as they are.
    private static let maximumEmbeddedSize = 20_000_000

    /// Replaces `![alt](path.drawio)` references with ```` ```drawio ```` fenced
    /// blocks holding the diagram's XML, read from disk.
    /// An optional fragment selects a page by name or 0-based index:
    ///   `![](arch.drawio#Key Derivation)` or `![](arch.drawio#2)`
    ///
    /// References inside code are left alone, and so are those in table rows,
    /// because a table cell can't hold a fenced block.
    static func resolveDrawioReferences(_ markdown: String, baseURL: URL) -> String {
        // Going through a very long document line by line takes seconds, and nothing can
        // interrupt it
        guard markdown.utf8.count <= 2_000_000,
              markdown.range(of: ".drawio", options: .caseInsensitive) != nil else { return markdown }

        var output: [String] = []
        var didReplace = false
        var remainingSize = maximumEmbeddedSize
        var openFence: CodeFence?
        var inList = false
        var previousWasBlank = true
        var previousWasIndentedCode = false
        var tableQuoteDepth: Int?

        // Swift treats CRLF as a single Character, so normalise before splitting.
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)

        for (index, line) in lines.enumerated() {
            let container = line.prefixMatch(of: containerPattern)?.output ?? ""
            let content = line[container.endIndex...]
            let quoteDepth = container.count { $0 == ">" }

            if let fence = openFence {
                // Leaving the blockquote that holds a fence also ends the fence.
                if quoteDepth >= fence.quoteDepth {
                    if fence.isClosed(by: content, indent: indentWidth(of: container)) { openFence = nil }
                    output.append(String(line))
                    previousWasBlank = false
                    continue
                }
                openFence = nil
            }

            let isBlank = content.isEmpty
            let hasListMarker = container.contains { !" \t>".contains($0) }
            if hasListMarker {
                inList = true
            } else if !isBlank && previousWasBlank && indentWidth(of: container) < 2 {
                inList = false
            }

            // A table begins with a header and a delimiter row. Its rows don't need a leading
            // pipe. A line without any pipe is taken for what follows the table.
            if isBlank || hasListMarker || quoteDepth != tableQuoteDepth { tableQuoteDepth = nil }
            if tableQuoteDepth == nil, index + 1 < lines.count, content.contains("|") {
                let next = lines[index + 1]
                let nextContainer = next.prefixMatch(of: containerPattern)?.output ?? ""
                if isTableDelimiter(next[nextContainer.endIndex...]) { tableQuoteDepth = quoteDepth }
            }

            let isIndentedCode = !isBlank && !inList && !hasListMarker
                && indentWidth(of: container) >= 4
                && (previousWasBlank || previousWasIndentedCode)
            defer {
                previousWasBlank = isBlank
                previousWasIndentedCode = isIndentedCode
            }

            if isBlank || isIndentedCode || content.hasPrefix("|") {
                output.append(String(line))
            } else if let fence = CodeFence(opening: content, indent: indentWidth(of: container), quoteDepth: quoteDepth) {
                openFence = fence
                tableQuoteDepth = nil
                output.append(String(line))
            } else if tableQuoteDepth != nil, content.contains("|") {
                output.append(String(line))
            } else if let expanded = expandReferences(
                in: content, container: container, baseURL: baseURL, remainingSize: &remainingSize
            ) {
                didReplace = true
                output.append(contentsOf: expanded)
            } else {
                output.append(String(line))
            }
        }

        return didReplace ? output.joined(separator: "\n") : markdown
    }

    /// Whether a line separates a table's header from its rows, as in `--- | :-:`.
    private static func isTableDelimiter(_ content: Substring) -> Bool {
        guard content.contains("|"), content.utf8.allSatisfy({ " \t|:-".utf8.contains($0) }) else { return false }
        var cells = content.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces)[...] }
        if cells.first?.isEmpty == true { cells.removeFirst() }
        if cells.last?.isEmpty == true { cells.removeLast() }
        return !cells.isEmpty && cells.allSatisfy { cell in
            var dashes = cell
            if dashes.hasPrefix(":") { dashes.removeFirst() }
            if dashes.hasSuffix(":") { dashes.removeLast() }
            return !dashes.isEmpty && dashes.allSatisfy { $0 == "-" }
        }
    }

    /// Expands the draw.io references in one line. A fenced block has to start on its
    /// own line, so any text around the reference moves to separate lines that stay in
    /// the same blockquote or list item. Returns nil if there is nothing to expand.
    private static func expandReferences(
        in content: Substring, container: Substring, baseURL: URL, remainingSize: inout Int
    ) -> [String]? {
        guard remainingSize >= 0, content.range(of: ".drawio", options: .caseInsensitive) != nil else { return nil }
        var codeSpans = codeSpanRanges(in: content)[...]
        // List markers must not repeat, or each line would start a new item.
        let continuation = String(container.map { " \t>".contains($0) ? $0 : " " })
        var output: [String] = []
        var cursor = content.startIndex

        func append(_ text: String) {
            output.append((output.isEmpty ? String(container) : continuation) + text)
        }

        for match in content.matches(of: drawioPattern) {
            codeSpans = codeSpans.drop { $0.upperBound <= match.range.lowerBound }
            guard match.range.lowerBound >= cursor,
                  codeSpans.first?.overlaps(match.range) != true,
                  !isEscaped(match.range.lowerBound, in: content),
                  let path = match.output.anglePath ?? match.output.barePath,
                  let xml = readDiagram(path: String(path), baseURL: baseURL, maximumSize: remainingSize) else {
                continue // Leave the reference as-is
            }

            // The container is repeated on each line of the diagram, on those of the
            // fence, and on that of the text before it. A line also has a cost of its own,
            // and so has reading the file, which allows for almost 10,000 small diagrams.
            let lineCount = xml.utf8.count { $0 == UInt8(ascii: "\n") } + 4
            remainingSize -= 2_000 + xml.utf8.count + lineCount * (container.utf8.count + 16)
            guard remainingSize >= 0 else { break }

            let range = includingEnclosingLink(match.range, in: content)
            let before = content[cursor..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            if !before.isEmpty {
                append(output.isEmpty ? before : escapingBlockMarker(before))
            }

            let rawFragment = String(match.output.angleFragment ?? match.output.bareFragment ?? "")
            let page = (rawFragment.removingPercentEncoding ?? rawFragment)
                .components(separatedBy: .newlines).joined(separator: " ")
            // The info string of a backtick fence can't contain backticks.
            let fence = fenceFor(content: xml, marker: page.unicodeScalars.contains("`") ? "~" : "`")
            append(page.isEmpty ? "\(fence)drawio" : "\(fence)drawio page=\(page)")
            for xmlLine in xml.split(separator: "\n", omittingEmptySubsequences: false) {
                append(String(xmlLine))
            }
            append(fence)
            cursor = range.upperBound
        }

        guard !output.isEmpty else { return nil }
        let rest = content[cursor...].trimmingCharacters(in: .whitespaces)
        if !rest.isEmpty { append(escapingBlockMarker(rest)) }
        return output
    }

    private static func readDiagram(path: String, baseURL: URL, maximumSize: Int) -> String? {
        let decoded = path.removingPercentEncoding ?? path
        let fileURL = decoded.hasPrefix("/")
            ? URL(fileURLWithPath: decoded)
            : baseURL.appendingPathComponent(decoded)
        return try? FileUtilities.readFile(at: fileURL, maximumSize: maximumSize)
            .replacingOccurrences(of: "\r\n", with: "\n")
    }

    /// Widens the range of an image that is the whole text of a link,
    /// `[![alt](a.drawio)](url)`, to cover the link: a link can't hold a block.
    private static func includingEnclosingLink(
        _ range: Range<Substring.Index>, in content: Substring
    ) -> Range<Substring.Index> {
        guard range.lowerBound > content.startIndex,
              content[content.index(before: range.lowerBound)] == "[",
              let suffix = content[range.upperBound...].prefixMatch(of: linkEndPattern) else { return range }
        return content.index(before: range.lowerBound)..<suffix.range.upperBound
    }

    /// Text moved onto its own line must not turn into a list, heading or quote.
    private static func escapingBlockMarker(_ text: String) -> String {
        if text.prefixMatch(of: blockMarkerPattern) != nil {
            return "\\" + text
        }
        if let number = text.prefixMatch(of: listNumberPattern) {
            return "\(number.output.1)\\\(text[number.output.1.endIndex...])"
        }
        return text
    }

    // MARK: - Code

    private struct CodeFence {
        let marker: Character
        let length: Int
        let indent: Int
        let quoteDepth: Int

        init?(opening content: Substring, indent: Int, quoteDepth: Int) {
            guard let first = content.first, first == "`" || first == "~" else { return nil }
            let length = content.prefix { $0 == first }.count
            guard length >= 3, first == "~" || !content.dropFirst(length).contains("`") else { return nil }
            self.marker = first
            self.length = length
            self.indent = indent
            self.quoteDepth = quoteDepth
        }

        func isClosed(by content: Substring, indent: Int) -> Bool {
            let run = content.prefix { $0 == marker }
            return run.count >= length
                && content[run.endIndex...].allSatisfy { $0 == " " || $0 == "\t" }
                && indent - self.indent < 4
        }
    }

    /// Ranges of the inline code spans in a line.
    private static func codeSpanRanges(in line: Substring) -> [Range<Substring.Index>] {
        var ranges: [Range<Substring.Index>] = []
        let runs = line.matches(of: backticksPattern).map(\.range)
        // For each run, the index of the next one of the same length
        var next = [Int?](repeating: nil, count: runs.count)
        var latest: [Int: Int] = [:]
        for index in runs.indices.reversed() {
            next[index] = latest.updateValue(index, forKey: line[runs[index]].count)
        }
        var i = 0
        while i < runs.count {
            if !isEscaped(runs[i].lowerBound, in: line), let close = next[i] {
                ranges.append(runs[i].lowerBound..<runs[close].upperBound)
                i = close
            }
            i += 1
        }
        return ranges
    }

    private static func isEscaped(_ index: Substring.Index, in line: Substring) -> Bool {
        line[..<index].reversed().prefix { $0 == "\\" }.count % 2 == 1
    }

    /// Width of the whitespace after the last blockquote or list marker.
    private static func indentWidth(of container: Substring) -> Int {
        container.reversed().prefix { $0 == " " || $0 == "\t" }
            .reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
    }

    /// Returns a fence long enough that it cannot appear in `content`.
    /// Uses 3 markers (the minimum) unless the content contains a run of 3+.
    static func fenceFor(content: String, marker: Character = "`") -> String {
        var maxRun = 0
        var current = 0
        for ch in content {
            if ch == marker {
                current += 1
                if current > maxRun { maxRun = current }
            } else {
                current = 0
            }
        }
        return String(repeating: marker, count: max(3, maxRun + 1))
    }

    // MARK: - Documents

    /// Entry point: preprocesses markdown before HTML rendering.
    static func process(_ markdown: String, baseURL: URL) -> String {
        return resolveDrawioReferences(markdown, baseURL: baseURL)
    }

    /// Returns the file that holds the markdown text for a previewed URL. That is the
    /// URL itself, except for a TextBundle: a directory holding `text.<extension>`.
    static func documentURL(for url: URL) -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
            return url
        }
        let textFiles = names.filter { ($0 as NSString).deletingPathExtension.lowercased() == "text" }.sorted()
        let markdownFile = textFiles.first {
            ["md", "markdown"].contains(($0 as NSString).pathExtension.lowercased())
        }
        guard let name = markdownFile ?? textFiles.first else { return url }
        return url.appendingPathComponent(name)
    }

    /// Reads a markdown file; see `FileUtilities.readFile` for how the encoding is chosen.
    static func readFile(at url: URL) throws -> String {
        try FileUtilities.readFile(at: url)
    }
}
