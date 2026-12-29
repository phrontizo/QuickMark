import ImageIO
import UniformTypeIdentifiers
import WebKit

/// Answers a preview's requests for `PreviewURL` addresses. Of the files outside the
/// extension it only hands out images, whatever the document asks for.
@MainActor
final class PreviewSchemeHandler: NSObject, WKURLSchemeHandler {

    /// The page that can be loaded, and its HTML.
    var page: (url: URL, html: String)?

    /// A small document can refer to a huge file, and to the same one many times.
    static let maximumImageSize = 100_000_000
    private static let maximumTotalImageSize = 1_000_000_000
    private var imageBytes = 0

    private let resources: URL
    private var runningTasks = Set<ObjectIdentifier>()

    init(resources: URL) {
        self.resources = resources
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        if let page, page.url == url {
            // The page is loaded again after a crash
            imageBytes = 0
            answer(task, url: url, data: Data(page.html.utf8), mimeType: "text/html")
            return
        }
        let appFile = PreviewURL.appFile(for: url, in: resources)
        guard let file = appFile ?? PreviewURL.documentFile(for: url) else {
            task.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }

        let id = ObjectIdentifier(task)
        runningTasks.insert(id)
        Task {
            let content = await content(of: file, isFromDocument: appFile == nil)
            // WebKit raises an exception if a stopped task gets an answer
            guard runningTasks.remove(id) != nil else { return }
            if let content {
                answer(task, url: url, data: content.data, mimeType: content.type?.preferredMIMEType ?? "application/octet-stream")
            } else {
                task.didFailWithError(URLError(.fileDoesNotExist))
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        runningTasks.remove(ObjectIdentifier(task))
    }

    private func answer(_ task: any WKURLSchemeTask, url: URL, data: Data, mimeType: String) {
        let isText = mimeType.hasPrefix("text/")
        task.didReceive(URLResponse(url: url, mimeType: mimeType, expectedContentLength: data.count,
                                    textEncodingName: isText ? "utf-8" : nil))
        task.didReceive(data)
        task.didFinish()
    }

    private func content(of url: URL, isFromDocument: Bool) async -> (data: Data, type: UTType?)? {
        guard let file = await Self.regularFile(at: url) else { return nil }
        if isFromDocument {
            guard file.size <= Self.maximumImageSize,
                  imageBytes + file.size <= Self.maximumTotalImageSize else { return nil }
            imageBytes += file.size
        }
        return await Self.read(file.url, imagesOnly: isFromDocument)
    }

    /// Only regular files: reading others may never end.
    private nonisolated static func regularFile(at url: URL) async -> (url: URL, size: Int)? {
        // By path, because a document's address can carry a fragment
        let file = URL(fileURLWithPath: url.path).resolvingSymlinksInPath()
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize else { return nil }
        return (file, size)
    }

    /// Reads a file in the background.
    private nonisolated static func read(_ file: URL, imagesOnly: Bool) async -> (data: Data, type: UTType?)? {
        var type = UTType(filenameExtension: file.pathExtension)
        if imagesOnly, !isImage(type) {
            // The name may lack an extension, or have an unknown one
            type = CGImageSourceCreateWithURL(file as CFURL, nil)
                .flatMap(CGImageSourceGetType)
                .flatMap { UTType($0 as String) }
            guard isImage(type) else { return nil }
        }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return (data, type)
    }

    private nonisolated static func isImage(_ type: UTType?) -> Bool {
        guard let type else { return false }
        return type.conforms(to: .image) || type.conforms(to: .pdf)
    }
}
