import Foundation

/// The addresses inside a preview. The page has no access to files: it can only ask for
/// these, and `PreviewSchemeHandler` answers.
///
/// - `quickmark://page/<id>`: the generated page
/// - `quickmark://app/<path>`: a script, style or picture from the extension's resources
/// - `quickmark://document/<path>`: a file at an absolute path. A document's relative
///   links and images become such addresses through the page's `<base>` element.
enum PreviewURL {

    static let scheme = "quickmark"

    static func page(id: UUID = UUID()) -> URL {
        url(host: "page", path: "/\(id.uuidString)")
    }

    static func app(_ path: String) -> URL {
        url(host: "app", path: "/\(path)")
    }

    /// `directory` is the folder of the document.
    static func document(in directory: URL) -> URL {
        let path = directory.path
        return url(host: "document", path: path.hasSuffix("/") ? path : path + "/")
    }

    /// The file that a document address stands for, with its fragment.
    static func documentFile(for url: URL) -> URL? {
        guard let components = components(of: url, host: "document") else { return nil }
        var file = URLComponents()
        file.scheme = "file"
        file.host = ""
        file.percentEncodedPath = components.percentEncodedPath
        file.percentEncodedFragment = components.percentEncodedFragment
        return file.url
    }

    /// The file in the resource folder that an app address stands for.
    static func appFile(for url: URL, in resources: URL) -> URL? {
        guard let components = components(of: url, host: "app"),
              !components.path.split(separator: "/").contains("..") else { return nil }
        return resources.appendingPathComponent(String(components.path.dropFirst()))
    }

    private static func components(of url: URL, host: String) -> URLComponents? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              components.scheme == scheme, components.host == host else { return nil }
        return components
    }

    private static func url(host: String, path: String) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = path
        guard let url = components.url else { preconditionFailure("No URL for path \(path)") }
        return url
    }
}
