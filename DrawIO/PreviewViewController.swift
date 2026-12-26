import Cocoa
import Quartz

@MainActor
class PreviewViewController: DrawioViewController, @preconcurrency QLPreviewingController {

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        do {
            show(xml: try FileUtilities.readFile(at: url), completion: handler)
        } catch {
            handler(error)
        }
    }
}
