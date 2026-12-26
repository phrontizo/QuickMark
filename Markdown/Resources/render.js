(function() {
    "use strict";

    // Detect dark mode for mermaid theme
    var isDark = window.matchMedia("(prefers-color-scheme: dark)").matches;

    // Initialize markdown-it with plugins
    var md = markdownit({
        html: false,
        linkify: true,
        typographer: false,
        highlight: function(str, lang) {
            if (lang && typeof hljs !== "undefined" && hljs.getLanguage(lang)) {
                try {
                    return hljs.highlight(str, { language: lang }).value;
                } catch (_) {}
            }
            return "";
        }
    });

    // Only autolink what GitHub does: explicit URLs, "www." and email addresses.
    // Fuzzy links would turn file names such as README.md or main.rs into web links,
    // because .md and .rs are top-level domains.
    md.linkify.set({ fuzzyLink: false }).add("www.", {
        validate: function(text, pos, self) {
            // Anchored, or each invalid "www." would search the rest of the text
            self.re.www = self.re.www || new RegExp("^(?:" + self.re.link_no_ip_fuzzy.source + ")", "i");
            var match = text.slice(pos - 4).match(self.re.www);
            return match ? match[0].length - 4 : 0;
        },
        normalize: function(match) { match.url = "http://" + match.url; }
    });

    // Register plugins
    // Note: the global name may be markdownItTaskLists (capital I) depending on
    // the version downloaded. Verify against the actual .min.js file and adjust.
    // Checkboxes are disabled: toggling one can't change the file.
    var taskListPlugin = window.markdownitTaskLists || window.markdownItTaskLists;
    if (taskListPlugin) md.use(taskListPlugin, { enabled: false });
    if (typeof markdownitFootnote !== "undefined") md.use(markdownitFootnote);

    if (typeof texmath !== "undefined" && typeof katex !== "undefined") {
        md.use(texmath, { engine: katex, delimiters: "dollars", katexOptions: { throwOnError: false } });
    }

    // Heading anchors
    if (typeof markdownItAnchor !== "undefined") {
        md.use(markdownItAnchor, {
            slugify: function(s) {
                return "heading-" + s.trim().toLowerCase()
                    .replace(/\s+/g, "-")
                    .replace(/[^\p{L}\p{M}\p{N}_-]/gu, "");
            },
            permalink: false
        });
    }

    // GitHub-style alerts: [!NOTE], [!TIP], [!IMPORTANT], [!WARNING], [!CAUTION]
    md.core.ruler.after("block", "github-alerts", function(state) {
        var tokens = state.tokens;
        for (var i = 0; i < tokens.length; i++) {
            if (tokens[i].type !== "blockquote_open") continue;

            // The marker has to open the blockquote's first paragraph
            if (!tokens[i + 1] || tokens[i + 1].type !== "paragraph_open") continue;
            var inlineToken = tokens[i + 2];
            var match = inlineToken.content.match(/^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*(?:\n|$)?/i);
            if (!match) continue;

            var alertType = match[1].toLowerCase();

            // Strip the marker. This runs before the "inline" rule, so the token's
            // content hasn't been parsed into children yet.
            inlineToken.content = inlineToken.content.slice(match[0].length);
            if (!inlineToken.content) tokens.splice(i + 1, 3);

            var title = new state.Token("inline", "", 0);
            title.content = alertType.charAt(0).toUpperCase() + alertType.slice(1);
            title.children = [];
            var titleOpen = new state.Token("paragraph_open", "p", 1);
            titleOpen.block = true;
            titleOpen.attrSet("class", "markdown-alert-title");
            var titleClose = new state.Token("paragraph_close", "p", -1);
            titleClose.block = true;
            tokens.splice(i + 1, 0, titleOpen, title, titleClose);

            // Add alert classes to the blockquote_open token
            tokens[i].attrJoin("class", "markdown-alert markdown-alert-" + alertType);
        }
    });

    // Previews make no network requests, so a remote image becomes a link to it
    var defaultImage = md.renderer.rules.image;
    md.renderer.rules.image = function(tokens, idx, options, env, self) {
        var token = tokens[idx];
        var src = token.attrGet("src");
        if (!/^(https?:)?\/\//i.test(src)) return defaultImage(tokens, idx, options, env, self);
        var label = md.utils.escapeHtml(self.renderInlineAsText(token.children, options, env) || src);
        // An image that is already inside a link can't hold another link
        for (var depth = 0, i = idx - 1; i >= 0; i--) {
            if (tokens[i].type === "link_close") depth--;
            else if (tokens[i].type === "link_open" && ++depth > 0) {
                return '<span class="remote-image">' + label + "</span>";
            }
        }
        return '<a class="remote-image" href="' + md.utils.escapeHtml(src.replace(/^\/\//, "https://")) + '">' + label + "</a>";
    };

    // Custom fence rules: render mermaid and drawio blocks as divs instead of <pre><code>
    var defaultFence = md.renderer.rules.fence.bind(md.renderer.rules);
    md.renderer.rules.fence = function(tokens, idx, options, env, self) {
        var token = tokens[idx];
        var info = token.info.trim();

        if (info === "mermaid") {
            // HTML-escape the content to prevent injection; mermaid reads textContent
            // so it sees the original unescaped text (arrows like --> work correctly).
            return '<div class="mermaid">' + md.utils.escapeHtml(token.content) + "</div>\n";
        }

        if (info === "drawio" || info.lastIndexOf("drawio ", 0) === 0) {
            // Parse optional page selector: "drawio page=Name" or "drawio page=2"
            var pageParam = null;
            var pageMatch = info.match(/^drawio\s+page=(.+)$/);
            if (pageMatch) pageParam = pageMatch[1];

            var xml = token.content.replace(/\n$/, "");
            var tabsHtml = "";
            var selectedPage = null;
            var doc = new DOMParser().parseFromString(xml, "text/xml");
            var diagrams = doc.querySelectorAll("diagram");
            if (pageParam !== null && diagrams.length > 1) {
                // Resolve page param to 0-based index. Only an all-digit value is an
                // index: "2nd draft" is a page name.
                var initialPage = 0;
                if (/^\d+$/.test(pageParam) && Number(pageParam) < diagrams.length) {
                    initialPage = Number(pageParam);
                } else {
                    for (var p = 0; p < diagrams.length; p++) {
                        if (diagrams[p].getAttribute("name") === pageParam) { initialPage = p; break; }
                    }
                }
                selectedPage = initialPage;
            } else if (diagrams.length > 1) {
                // No page selected — show tab bar for all pages
                tabsHtml = '<div class="drawio-tabs">';
                for (var k = 0; k < diagrams.length; k++) {
                    var name = diagrams[k].getAttribute("name") || "Page " + (k + 1);
                    tabsHtml += '<button class="drawio-tab' + (k === 0 ? ' active' : '') + '" data-page="' + k + '">'
                        + md.utils.escapeHtml(name) + '</button>';
                }
                tabsHtml += '</div>';
            }
            var config = {highlight: "#0000ff", nav: true, resize: true, "dark-mode": "auto", xml: xml};
            if (selectedPage !== null) config.page = selectedPage;
            var data = JSON.stringify(config);
            var escaped = data.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#x27;");
            return tabsHtml + '<div class="mxgraph" data-mxgraph="' + escaped + '"></div>\n';
        }

        return defaultFence(tokens, idx, options, env, self);
    };

    // Wide tables scroll on their own instead of widening the page
    md.renderer.rules.table_open = function(tokens, idx, options, env, self) {
        return '<div class="table-wrap">' + self.renderToken(tokens, idx, options);
    };
    md.renderer.rules.table_close = function() { return "</table></div>\n"; };

    // --- YAML front matter ---

    // Splits the metadata block at the start of a document into [key, value] pairs.
    // Returns null unless the document starts with one: "---" can also be a rule.
    function splitFrontMatter(source) {
        var lines = source.split("\n");
        if (!/^---[ \t]*$/.test(lines[0]) || !lines[1] || !lines[1].trim()) return null;
        var end = 1;
        while (end < lines.length && !/^(---|\.\.\.)[ \t]*$/.test(lines[end])) end++;
        if (end === lines.length) return null;

        var entries = [];
        for (var i = 1; i < end; i++) {
            var line = lines[i];
            var key = line.match(/^("[^"]*"|'[^']*'|[^\s"'#:[\]{}-][^:]*):(?:[ \t]+(.*)|$)/);
            if (key) entries.push([unquote(key[1].trim()), [key[2] || ""]]);
            else if (entries.length && /^([ \t]|-([ \t]|$)|[\]}])/.test(line)) entries[entries.length - 1][1].push(line);
            else if (line.trim() && line.charAt(0) !== "#") return null;
        }
        if (!entries.length) return null;
        entries.forEach(function(entry) { entry[1] = frontMatterValue(entry[1]); });
        return { entries: entries, body: lines.slice(end + 1).join("\n") };
    }

    function unquote(text) {
        if (/^'.*'$/.test(text)) return text.slice(1, -1).replace(/''/g, "'");
        if (/^".*"$/.test(text)) { try { return JSON.parse(text); } catch (e) { return text.slice(1, -1); } }
        return text;
    }

    // Readable text for the common kinds of value. Anything else is shown as written.
    function frontMatterValue(lines) {
        var quoted = lines[0].match(/^("(?:[^"\\]|\\.)*"|'(?:[^']|'')*')[ \t]*(?:#.*)?$/);
        var first = quoted ? quoted[1] : lines[0].replace(/(^|[ \t])#.*/, "").trim();
        var rest = lines.slice(1).filter(function(line) { return line.trim(); });
        if (!rest.length) {
            var list = first.match(/^\[([^[\]{}]*)\]$/);
            if (!list) return unquote(first);
            return (list[1].match(/"[^"]*"|'[^']*'|[^,"']+/g) || [])
                .map(function(item) { return unquote(item.trim()); }).filter(Boolean).join(", ");
        }
        // A list of plain values
        if (!first && rest.every(function(line) { return /^[ \t]*- +[^\s[{&*!|>]/.test(line) && !/:(\s|$)/.test(line); })) {
            return rest.map(function(line) { return unquote(line.replace(/^[ \t]*- +/, "").trim()); }).join(", ");
        }
        // The marker of a block of text says nothing to a reader
        if (/^[|>][-+0-9]*$/.test(first)) first = "";
        var indent = rest.reduce(function(least, line) { return Math.min(least, line.search(/[^ \t]/)); }, Infinity);
        rest = rest.map(function(line) { return line.slice(indent); });
        return (first ? [first] : []).concat(rest).join("\n");
    }

    function frontMatterTable(entries) {
        var row = function(tag, column) {
            return "<tr>" + entries.map(function(entry) {
                return "<" + tag + ">" + md.utils.escapeHtml(entry[column]) + "</" + tag + ">";
            }).join("") + "</tr>";
        };
        return '<div class="table-wrap front-matter"><table><thead>' + row("th", 0)
            + "</thead><tbody>" + row("td", 1) + "</tbody></table></div>\n";
    }

    // Decode base64 markdown source (UTF-8 aware) and render
    var sourceEl = document.getElementById("markdown-source");
    var contentEl = document.getElementById("content");
    if (!sourceEl || !contentEl) { return; }
    try {
        var bytes = Uint8Array.from(atob(sourceEl.textContent.trim()), function(c) { return c.charCodeAt(0); });
        var source = new TextDecoder().decode(bytes);
        source = source.replace(/\r\n?/g, "\n");
        var frontMatter = splitFrontMatter(source);
        contentEl.innerHTML = frontMatter
            ? frontMatterTable(frontMatter.entries) + md.render(frontMatter.body)
            : md.render(source);
    } catch (e) {
        contentEl.textContent = "Failed to render markdown: " + e.message;
        return;
    }

    // --- In-page links ---
    // The <base> tag makes "#section" resolve against the document's directory, so
    // following these links natively would leave the page.

    function scrollToTarget(target, onSettled) {
        target.scrollIntoView({ behavior: "smooth" });
        // Delay highlight until scroll finishes (no scrollend in WebKit,
        // so poll until scroll position stabilises, max 3 seconds)
        var lastY = -1;
        var pollCount = 0;
        var poll = setInterval(function() {
            var curY = window.scrollY;
            if (curY === lastY || ++pollCount >= 60) {
                clearInterval(poll);
                if (onSettled) onSettled();
                target.classList.remove("targeted");
                void target.offsetWidth;
                target.classList.add("targeted");
                target.addEventListener("animationend", function() {
                    target.classList.remove("targeted");
                }, { once: true });
            }
            lastY = curY;
        }, 50);
    }

    // Finds the element for a link fragment: a footnote id, or a heading by its
    // GitHub-style slug (ours carry a "heading-" prefix).
    function findAnchor(fragment) {
        try { fragment = decodeURIComponent(fragment); } catch (e) {}
        var ids = [fragment, "heading-" + fragment, "heading-" + fragment.toLowerCase()];
        for (var i = 0; i < ids.length; i++) {
            var el = document.getElementById(ids[i]);
            if (el && el !== contentEl && contentEl.contains(el)) return el;
        }
        return null;
    }

    contentEl.addEventListener("click", function(e) {
        var link = e.target.closest("a[href^='#']");
        if (!link) return;
        e.preventDefault();
        var fragment = link.getAttribute("href").slice(1);
        var target = findAnchor(fragment);
        if (target) scrollToTarget(target);
        else if (!fragment || fragment.toLowerCase() === "top") window.scrollTo({ top: 0, behavior: "smooth" });
    });

    // --- Table of Contents ---
    (function() {
        var tocEl = document.getElementById("toc");
        if (!tocEl) return;

        var headings = contentEl.querySelectorAll("h1, h2, h3, h4, h5, h6");
        if (headings.length < 2) return;

        // The heading's visible text: KaTeX also emits its formula as MathML and TeX
        function headingLabel(heading) {
            var clone = heading.cloneNode(true);
            clone.querySelectorAll(".katex-mathml, .footnote-ref").forEach(function(el) { el.remove(); });
            clone.querySelectorAll("img").forEach(function(img) { img.replaceWith(img.alt); });
            return clone.textContent.trim();
        }

        // Build ToC list
        var ul = document.createElement("ul");
        for (var i = 0; i < headings.length; i++) {
            var h = headings[i];
            var label = headingLabel(h);
            if (!h.id || !label) continue;
            var level = parseInt(h.tagName.charAt(1), 10);
            var li = document.createElement("li");
            li.setAttribute("data-level", level);
            var a = document.createElement("a");
            a.href = "#" + h.id;
            a.textContent = label;
            li.appendChild(a);
            ul.appendChild(li);
        }

        if (ul.children.length < 2) return;

        // Resize handle
        var handle = document.createElement("div");
        handle.className = "toc-resize-handle";
        tocEl.appendChild(handle);

        tocEl.appendChild(ul);
        tocEl.style.display = "";
        document.body.classList.add("has-toc");

        // Restore saved width (best-effort — localStorage may not persist in sandbox)
        try {
            var saved = localStorage.getItem("quickmark-toc-width");
            if (saved) tocEl.style.width = saved;
        } catch (e) {}

        // Scroll tracking
        var tocLinks = tocEl.querySelectorAll("a");
        var tracked = Array.prototype.map.call(tocLinks, function(link) {
            return document.getElementById(link.getAttribute("href").slice(1));
        });
        var activeIndex = -1;
        // A section near the end may not reach the reading line, so a clicked entry
        // stays active until the document scrolls away from where the click led.
        var clickedIndex = -1, clickedY = null;

        function setActive(index) {
            if (index === activeIndex) return;
            if (activeIndex >= 0) tocLinks[activeIndex].classList.remove("active");
            activeIndex = index;
            var link = tocLinks[index];
            link.classList.add("active");
            // Not scrollIntoView, which can interrupt the document's own smooth scroll
            var above = link.getBoundingClientRect().top - ul.getBoundingClientRect().top;
            var below = link.getBoundingClientRect().bottom - ul.getBoundingClientRect().bottom;
            if (above < 0) ul.scrollTop += above;
            else if (below > 0) ul.scrollTop += below;
        }

        function updateActive() {
            if (clickedY !== null && window.scrollY !== clickedY) clickedIndex = -1;
            if (clickedIndex >= 0) { setActive(clickedIndex); return; }
            // The last heading above the reading line, or the first one at the top
            var low = 0, high = window.scrollY <= 0 ? 0 : tracked.length - 1;
            var readingLine = window.innerHeight * 0.3;
            while (low < high) {
                var middle = Math.ceil((low + high) / 2);
                if (tracked[middle].getBoundingClientRect().top <= readingLine) low = middle;
                else high = middle - 1;
            }
            setActive(low);
        }

        var isUpdateQueued = false;
        function queueUpdate() {
            if (isUpdateQueued) return;
            isUpdateQueued = true;
            requestAnimationFrame(function() { isUpdateQueued = false; updateActive(); });
        }
        window.addEventListener("scroll", queueUpdate, { passive: true });
        window.addEventListener("resize", queueUpdate);
        ["wheel", "keydown", "mousedown"].forEach(function(type) {
            window.addEventListener(type, function() { clickedIndex = -1; }, { passive: true, capture: true });
        });
        updateActive();

        // ToC link click — smooth scroll
        tocEl.addEventListener("click", function(e) {
            var link = e.target.closest("a");
            if (!link) return;
            e.preventDefault();
            var target = document.getElementById(link.getAttribute("href").slice(1));
            if (!target) return;
            clickedIndex = tracked.indexOf(target);
            clickedY = null;
            setActive(clickedIndex);
            scrollToTarget(target, function() { clickedY = window.scrollY; });
        });

        // Resize drag
        var isResizing = false;
        handle.addEventListener("mousedown", function(e) {
            isResizing = true;
            e.preventDefault();
        });
        document.addEventListener("mousemove", function(e) {
            if (!isResizing) return;
            var isRTL = document.documentElement.dir === "rtl";
            var newWidth = isRTL
                ? (document.documentElement.clientWidth - e.clientX)
                : e.clientX;
            newWidth = Math.max(140, Math.min(newWidth, window.innerWidth * 0.4));
            tocEl.style.width = newWidth + "px";
        });
        document.addEventListener("mouseup", function() {
            if (!isResizing) return;
            isResizing = false;
            try { localStorage.setItem("quickmark-toc-width", tocEl.style.width); } catch (e) {}
        });
    })();

    // --- RTL detection ---
    (function() {
        // Hebrew to Arabic Extended-A, then the Hebrew and Arabic presentation forms
        var rtlPattern = /[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]/;
        // Sample the first meaningful text content
        var walker = document.createTreeWalker(contentEl, NodeFilter.SHOW_TEXT, null, false);
        var rtlCount = 0, ltrCount = 0, sampled = 0;
        while (sampled < 200) {
            var node = walker.nextNode();
            if (!node) break;
            // Code, formulas, alert titles and metadata are Latin text in any language
            if (node.parentElement.closest(
                "pre, code, .katex, .mermaid, .mxgraph, .drawio-tabs, .markdown-alert-title, .front-matter")) continue;
            var text = node.textContent.trim();
            if (!text) continue;
            for (var ci = 0; ci < text.length && sampled < 200; ci++) {
                var ch = text.charAt(ci);
                if (rtlPattern.test(ch)) rtlCount++;
                else if (/[a-zA-Z]/.test(ch)) ltrCount++;
                sampled++;
            }
        }
        if (rtlCount > ltrCount) {
            document.documentElement.dir = "rtl";
        }
    })();

    // Initialize mermaid (if loaded)
    if (typeof mermaid !== "undefined") {
        try {
            mermaid.initialize({
                startOnLoad: false,
                theme: isDark ? "dark" : "default",
                securityLevel: "strict"
            });
            mermaid.run().catch(function(e) {
                console.error("Mermaid rendering failed:", e);
            });
        } catch (e) {
            console.error("Mermaid initialization failed:", e);
        }
    }

    // Initialize draw.io viewer (if any .mxgraph elements exist)
    if (typeof GraphViewer !== "undefined") {
        // Without CSS light-dark() (before Safari 17.5) the viewer needs to be told
        if (!mxUtils.lightDarkColorSupported) mxUtils.preferDarkColor = isDark;
        document.querySelectorAll(".mxgraph").forEach(function(el) {
            var tabBar = el.previousElementSibling;
            var hasTabs = tabBar && tabBar.classList.contains("drawio-tabs");
            el.innerText = "";
            try {
                GraphViewer.createViewerForElement(el, function(viewer) {
                    refitOnResize(viewer);
                    if (!hasTabs) return;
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
                // One unreadable diagram must not stop the others
                console.error("Draw.io viewer initialization failed:", e);
                el.textContent = "This draw.io diagram can't be displayed: " + (e.message || e);
            }
        });
    }

    // The viewer scales a diagram to the column width only when it draws a page, so
    // draw the page again when the window or the ToC changes that width.
    function refitOnResize(viewer) {
        var column = viewer.graph.container.parentElement;
        var width = column.clientWidth;
        var timer;
        new ResizeObserver(function() {
            if (column.clientWidth === width) return;
            width = column.clientWidth;
            clearTimeout(timer);
            timer = setTimeout(function() {
                var pages = viewer.diagrams;
                viewer.setGraphXml(pages.length ? Editor.parseDiagramNode(pages[viewer.currentPage]) : viewer.xmlNode);
            }, 100);
        }).observe(column);
    }

    // Opened through a link such as "other.md#section"
    var initialAnchor = contentEl.getAttribute("data-initial-anchor");
    var initialTarget = initialAnchor && findAnchor(initialAnchor);
    if (initialTarget) {
        // Diagrams and images above the target still have to get their height, so stay
        // with it until the page has settled or the user takes over.
        var follow = new ResizeObserver(function() { initialTarget.scrollIntoView(); });
        var stopFollowing = function() { follow.disconnect(); };
        initialTarget.scrollIntoView();
        follow.observe(contentEl);
        ["wheel", "keydown", "mousedown"].forEach(function(type) {
            window.addEventListener(type, stopFollowing, { once: true, passive: true });
        });
        window.addEventListener("load", function() { setTimeout(stopFollowing, 3000); });
    }
})();
