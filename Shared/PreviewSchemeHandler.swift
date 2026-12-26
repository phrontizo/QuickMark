import UniformTypeIdentifiers
import WebKit

/// Answers a preview's requests for `PreviewURL` addresses. Of the files outside the
/// extension it only hands out images, whatever the document asks for.
@MainActor
final class PreviewSchemeHandler: NSObject, WKURLSchemeHandler {

    /// The page that can be loaded, and its HTML.
    var page: (url: URL, html: String)?

    private let resources: URL
    private var runningTasks = Set<ObjectIdentifier>()

    init(resources: URL) {
        self.resources = resources
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        if let page, page.url == url {
            answer(task, url: url, data: Data(page.html.utf8), mimeType: "text/html")
            return
        }
        guard let file = PreviewURL.appFile(for: url, in: resources) ?? imageFile(for: url) else {
            task.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }

        let id = ObjectIdentifier(task)
        runningTasks.insert(id)
        Task {
            let data = await Self.read(file)
            // WebKit raises an exception if a stopped task gets an answer
            guard runningTasks.remove(id) != nil else { return }
            if let data {
                let type = UTType(filenameExtension: file.pathExtension)
                answer(task, url: url, data: data, mimeType: type?.preferredMIMEType ?? "application/octet-stream")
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

    private func imageFile(for url: URL) -> URL? {
        guard let file = PreviewURL.documentFile(for: url),
              let type = UTType(filenameExtension: file.pathExtension),
              type.conforms(to: .image) || type.conforms(to: .pdf) else { return nil }
        return URL(fileURLWithPath: file.path)
    }

    /// Reads a file in the background. Only regular files: others may never end.
    private nonisolated static func read(_ file: URL) async -> Data? {
        let file = file.resolvingSymlinksInPath()
        guard (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { return nil }
        return try? Data(contentsOf: file)
    }
}
