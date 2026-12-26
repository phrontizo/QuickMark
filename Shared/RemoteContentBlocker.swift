import WebKit

/// Stops previews from loading remote content, so that opening a file can't report
/// back to whoever wrote it.
enum RemoteContentBlocker {

    /// The one exception is pictures from draw.io's own servers. Some of its shape
    /// libraries (Azure, SAP...) consist of thousands of them, too many to bundle.
    ///
    /// WebKit's filters don't support alternatives such as `(app|viewer)`.
    /// "popup" and "document" are left out on purpose: links open through those, and
    /// the navigation delegates already decide about them.
    static let rules = """
    [
        {
            "trigger": {
                "url-filter": "^https?:",
                "resource-type": ["image", "style-sheet", "script", "font", "raw", "svg-document", "media", "ping"]
            },
            "action": { "type": "block" }
        },
        {
            "trigger": {
                "url-filter": "^wss?:",
                "resource-type": ["image", "style-sheet", "script", "font", "raw", "svg-document", "media", "ping"]
            },
            "action": { "type": "block" }
        },
        {
            "trigger": { "url-filter": "^https://app[.]diagrams[.]net/img/", "resource-type": ["image"] },
            "action": { "type": "ignore-previous-rules" }
        },
        {
            "trigger": { "url-filter": "^https://viewer[.]diagrams[.]net/img/", "resource-type": ["image"] },
            "action": { "type": "ignore-previous-rules" }
        }
    ]
    """

    /// Adds the rules to a web view's configuration. Load the page in `completion`:
    /// the rules don't apply to requests made before then.
    @MainActor
    static func install(in controller: WKUserContentController, completion: @escaping @MainActor () -> Void) {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "remote-content", encodedContentRuleList: rules
        ) { ruleList, error in
            if let ruleList {
                controller.removeAllContentRuleLists()
                controller.add(ruleList)
            } else {
                NSLog("QuickMark: can't block remote content: %@", error?.localizedDescription ?? "unknown error")
            }
            completion()
        }
    }
}
