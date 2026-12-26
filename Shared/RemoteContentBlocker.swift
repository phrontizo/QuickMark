import WebKit

/// Stops previews from loading remote content, so that opening a file can't report
/// back to whoever wrote it.
enum RemoteContentBlocker {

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
