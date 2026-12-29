import Foundation

/// Shared utilities for draw.io diagram embedding.
enum MxGraphHelper {

    /// Script element that has to come before viewer-static.min.js.
    ///
    /// - `onDrawioViewerLoad` replaces the viewer's own pass over the page, which would
    ///   render each diagram before our code renders it again. On that second pass the
    ///   viewer takes the first page's width for a fixed width, and squeezes larger
    ///   pages into it.
    /// - `DRAWIO_BASE_URL` and `DRAW_MATH_URL` make the viewer load the pictures of its shape
    ///   libraries, and MathJax for formulas, from `assetsURL`. By default they come from
    ///   diagrams.net, and some files contain the full address of a picture there.
    /// - `window.open` always asks for a new window, so that `LinkPolicy` decides about
    ///   links whose target is `_self` or `_top` too. The viewer opens local files that way.
    static func viewerSetupScript(assetsURL: URL) -> String {
        // Percent-encoding leaves no quotes or angle brackets in the URL
        var assets = assetsURL.absoluteString
        if assets.hasSuffix("/") { assets.removeLast() }
        return """
        <script>
        window.DRAWIO_BASE_URL = window.DRAW_MATH_URL = "\(assets)";
        window.onDrawioViewerLoad = function() {};
        (function() {
            var open = window.open;
            window.open = function(url, target, features) { return open.call(window, url, "_blank", features); };
        })();
        </script>
        """
    }

    /// Script element that has to come after the viewer.
    ///
    /// Makes draw.io's own pictures load from the bundle where a file contains their full
    /// address, and where they are images in the HTML of a label. The viewer leaves those
    /// to WebKit, but passes all labels through DOMPurify.
    ///
    /// Also limits how large a compressed diagram can get. The viewer shows the error.
    static let viewerPatchScript = """
    <script>
    if (typeof GraphViewer !== "undefined") (function() {
        var ownPicture = /^((https?:)?\\/\\/([a-z]+\\.)?(diagrams\\.net|draw\\.io))?\\/?(?=img\\/)/i;
        var getImageUrl = GraphViewer.prototype.getImageUrl;
        GraphViewer.prototype.getImageUrl = function(url) {
            return getImageUrl.call(this, url && url.replace(ownPicture, ""));
        };
        DOMPurify.addHook("afterSanitizeAttributes", function(node) {
            var url = node.nodeName === "IMG" && node.getAttribute("src");
            if (url && ownPicture.test(url)) {
                node.setAttribute("src", url.replace(ownPicture, window.DRAWIO_BASE_URL + "/"));
            }
        });
        // A compressed diagram of a few kilobytes can unpack to gigabytes
        pako.inflateRaw = function(data, options) {
            var inflator = new pako.Inflate(Object.assign({}, options, {raw: true}));
            var onData = inflator.onData, size = 0;
            inflator.onData = function(chunk) {
                size += chunk.length;
                if (size > 50000000) throw new Error("The diagram is too large");
                onData.call(this, chunk);
            };
            inflator.push(data, true);
            if (inflator.err) throw inflator.msg || inflator.err;
            return inflator.result;
        };
    })();
    </script>
    """

    /// Evaluates to the `[width, height]` that the page needs to show the diagram (or its
    /// error message) and the tab bar without scaling, or null if it isn't rendered yet.
    static let measureScript = "window.quickMarkSize || null"

    /// Scales the diagram to the current size of the web view. The page also does this
    /// itself when its size changes, after a short delay.
    static let fitScript = "window.quickMarkFit && window.quickMarkFit(); null"

    /// Creates an HTML div that the draw.io viewer will render.
    ///
    /// Escaping strategy:
    /// 1. JSON-encode the config object using JSONSerialization (handles all
    ///    control characters, backslashes, quotes, etc.)
    /// 2. HTML-attribute-escape the JSON string (escape &, <, >, and ")
    static func drawioDiv(xml: String) -> String {
        let config: [String: Any] = [
            // Render at natural size first, to measure it
            "allow-zoom-out": false,
            "dark-mode": "auto",
            "highlight": "#0000ff",
            // Would open the same diagram on top of itself
            "lightbox": false,
            "nav": true,
            "resize": true,
            "xml": xml
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: config, options: [.sortedKeys]),
              let json = String(data: jsonData, encoding: .utf8) else {
            return "<div class=\"mxgraph\" data-mxgraph=\"{}\"></div>"
        }

        let htmlEscaped = json.htmlEscaped

        return "<div class=\"mxgraph\" data-mxgraph=\"\(htmlEscaped)\"></div>"
    }

    /// Scripts to load for draw.io diagrams, in order. The second one holds the stencils
    /// (AWS, Cisco, Kubernetes...), which the viewer would otherwise download.
    static let viewerScriptNames = ["viewer-static.min", "stencils.min"]

    /// The folder with the viewer's pictures and MathJax.
    static func assetsURL(in bundle: Bundle) -> URL? {
        bundle.url(forResource: "drawio-assets", withExtension: nil)
    }

    /// Builds a complete HTML document for rendering a draw.io diagram.
    static func buildHTML(xml: String, viewerURLs: [URL], assetsURL: URL) -> String {
        let div = drawioDiv(xml: xml)
        let viewerScripts = viewerURLs
            .map { "<script src=\"\($0.absoluteString.htmlEscaped)\"></script>" }
            .joined(separator: "\n")

        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
        html, body { margin: 0; padding: 0; }
        .drawio-tabs {
            display: none; margin: 0; padding: 0;
            border-bottom: 1px solid #d0d0d0;
            background: #f5f5f5;
            overflow-x: auto;
            font-family: -apple-system, system-ui, sans-serif;
        }
        .drawio-tab {
            padding: 5px 14px; cursor: pointer; border: none;
            background: transparent; border-bottom: 2px solid transparent;
            white-space: nowrap; color: #666; font-size: 12px;
        }
        .drawio-tab.active { color: #1a1a1a; border-bottom-color: #0969da; font-weight: 600; }
        .drawio-error { margin: 0; padding: 20px; color: #656d76; font: 13px -apple-system, system-ui, sans-serif; }
        @media (prefers-color-scheme: dark) {
            body { background: #0d1117; }
            .drawio-error { color: #8b949e; }
            .drawio-tabs { background: #161b22; border-color: #30363d; }
            .drawio-tab { color: #8b949e; }
            .drawio-tab.active { color: #e6edf3; border-bottom-color: #58a6ff; }
        }
        </style>
        </head>
        <body>
        <div id="drawio-tabs" class="drawio-tabs"></div>
        \(div)
        \(viewerSetupScript(assetsURL: assetsURL))
        \(viewerScripts)
        \(viewerPatchScript)
        <script>
        (function() {
            var el = document.querySelector(".mxgraph");
            if (!el || typeof GraphViewer === "undefined") return;
            var cfg = JSON.parse(el.getAttribute("data-mxgraph"));
            var doc = new DOMParser().parseFromString(cfg.xml, "text/xml");
            var diagrams = doc.querySelectorAll("diagram");
            var tabBar = document.getElementById("drawio-tabs");
            if (diagrams.length > 1) {
                tabBar.style.display = "flex";
                for (var i = 0; i < diagrams.length; i++) {
                    var btn = document.createElement("button");
                    btn.className = "drawio-tab" + (i === 0 ? " active" : "");
                    btn.textContent = diagrams[i].getAttribute("name") || "Page " + (i + 1);
                    btn.setAttribute("data-page", i);
                    tabBar.appendChild(btn);
                }
            }
            el.innerText = "";
            // Without CSS light-dark() (before Safari 17.5) the viewer needs to be told
            if (!mxUtils.lightDarkColorSupported) {
                mxUtils.preferDarkColor = window.matchMedia("(prefers-color-scheme: dark)").matches;
            }
            try {
                GraphViewer.createViewerForElement(el, function(viewer) {
                    measure();
                    scaleToFit(viewer);
                    if (diagrams.length <= 1) return;
                    tabBar.addEventListener("click", function(e) {
                        var tab = e.target.closest(".drawio-tab");
                        if (!tab) return;
                        viewer.selectPage(parseInt(tab.getAttribute("data-page"), 10));
                    });
                    // Shapes can link to other pages too
                    viewer.addListener("graphChanged", function() {
                        var tabs = tabBar.querySelectorAll(".drawio-tab");
                        for (var j = 0; j < tabs.length; j++)
                            tabs[j].classList.toggle("active", j === viewer.currentPage);
                    });
                });
            } catch (e) {
                console.error("Draw.io viewer initialization failed:", e);
                var message = document.createElement("p");
                message.className = "drawio-error";
                message.textContent = "This draw.io diagram can't be displayed: " + (e.message || e);
                el.replaceChildren(message);
                measure();
            }

            // Measures the elements, because the document is never smaller than the viewport
            function measure() {
                var box = el.getBoundingClientRect();
                var lastTab = tabBar.lastElementChild;
                var tabsRight = lastTab ? Math.min(lastTab.getBoundingClientRect().right, window.innerWidth) : 0;
                window.quickMarkSize = [Math.ceil(Math.max(box.right, tabsRight)), Math.ceil(box.bottom)];
            }

            // From here on the viewer shrinks each page it draws to the space below the tabs
            function scaleToFit(viewer) {
                var fittedWidth, fittedHeight, timer;
                viewer.allowZoomOut = true;
                window.quickMarkFit = function() {
                    clearTimeout(timer);
                    var root = document.documentElement;
                    if (root.clientWidth === fittedWidth && root.clientHeight === fittedHeight) return;
                    fittedWidth = root.clientWidth;
                    fittedHeight = root.clientHeight;
                    viewer.graphConfig["max-height"] = Math.max(1, fittedHeight - tabBar.offsetHeight);
                    var pages = viewer.diagrams;
                    viewer.setGraphXml(
                        pages.length ? Editor.parseDiagramNode(pages[viewer.currentPage]) : viewer.xmlNode);
                };
                window.addEventListener("resize", function() {
                    clearTimeout(timer);
                    timer = setTimeout(window.quickMarkFit, 50);
                });
                window.quickMarkFit();
            }
        })();
        </script>
        </body>
        </html>
        """
    }
}
