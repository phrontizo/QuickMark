(function() {
    "use strict";

    // Detect dark mode for mermaid theme
    var isDark = window.matchMedia("(prefers-color-scheme: dark)").matches;

    // Most highlight.js grammars take quadratic time on a long run of plain words or one
    // long name, such as hex data or a word list. There is nothing to highlight in those.
    var MAX_RUN = 2000;
    function hasLongRun(code) {
        return [/[\w\s$]+/g, /[\w.-]+/g].some(function(pattern) {
            return (code.match(pattern) || []).some(function(run) { return run.length > MAX_RUN; });
        });
    }

    // Initialize markdown-it with plugins
    var md = markdownit({
        html: false,
        linkify: true,
        typographer: false,
        highlight: function(str, lang) {
            if (lang && typeof hljs !== "undefined" && hljs.getLanguage(lang) && !hasLongRun(str)) {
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
    // linkify-it checks every "www." and "http:", even inside a link that it has already
    // found, and a check can read up to the next space. On long lines without spaces that
    // takes quadratic time, and WebKit gives up on very long links. So a link has a
    // maximum length, and all checks together may read a few times what an ordinary
    // document of 1 MB needs.
    var MAX_LINK_LENGTH = 50000, MAX_CHECKED = 2000000;
    var checked = 0, last = { text: null, pos: 0, length: 0 };
    function limited(validate) {
        return function(text, pos, self) {
            // markdown-it relies on finding the same link again
            if (text === last.text && pos === last.pos) return last.length;
            if (checked > MAX_CHECKED) return 0;
            var part = text.slice(0, pos + MAX_LINK_LENGTH);
            var space = /[ \t\n]|$/g;
            space.lastIndex = pos;
            checked += space.exec(part).index - pos;
            var length = validate(part, pos, self);
            if (length) last = { text: text, pos: pos, length: length };
            return length;
        };
    }
    md.linkify.add("http:", { validate: limited(md.linkify.__schemas__["http:"].validate) });
    md.linkify.add("//", null);
    md.linkify.set({ fuzzyLink: false }).add("www.", {
        validate: limited(function(text, pos, self) {
            // Anchored, or each invalid "www." would search the rest of the text
            self.re.www = self.re.www || new RegExp("^(?:" + self.re.link_no_ip_fuzzy.source + ")", "i");
            var match = text.slice(pos - 4).match(self.re.www);
            return match ? match[0].length - 4 : 0;
        }),
        normalize: function(match) { match.url = "http://" + match.url; }
    });

    // "//host/path" takes the scheme of the page, which is https on GitHub
    var normalizeLink = md.normalizeLink;
    md.normalizeLink = function(url) { return normalizeLink(url.replace(/^\/\//, "https://")); };

    // Task lists: "- [ ] open" and "- [x] done". The checkboxes are disabled: toggling
    // one can't change the file.
    md.core.ruler.after("inline", "github-task-lists", function(state) {
        var lists = [];
        state.tokens.forEach(function(token, i, tokens) {
            if (/_list_open$/.test(token.type)) lists.push(token);
            else if (/_list_close$/.test(token.type)) lists.pop();
            if (token.type !== "inline" || i < 2 || !/^\[[ xX]\] /.test(token.content)
                || tokens[i - 1].type !== "paragraph_open" || tokens[i - 2].type !== "list_item_open") return;
            var checkbox = new state.Token("html_inline", "", 0);
            checkbox.content = '<input class="task-list-item-checkbox"' +
                (token.content[1] === " " ? "" : ' checked=""') + ' disabled="" type="checkbox">';
            token.children[0].content = token.children[0].content.slice(3);
            token.children.unshift(checkbox);
            token.content = token.content.slice(3);
            tokens[i - 2].attrSet("class", "task-list-item");
            lists[lists.length - 1].attrSet("class", "contains-task-list");
        });
    });

    if (typeof markdownitFootnote !== "undefined") {
        md.use(markdownitFootnote);

        // Each "[^" makes the plugin look for the "]", so rule out the ones without a
        // label first. All the "[^" before the next space or "]" share one search.
        md.inline.ruler.before("footnote_ref", "footnote_ref_guard", function(state, silent) {
            var pos = state.pos;
            if (state.src.charCodeAt(pos) !== 0x5B || state.src.charCodeAt(pos + 1) !== 0x5E) return false;
            if (!(state.labelFrom <= pos && state.labelEnd >= pos + 2)) {
                state.labelFrom = pos;
                var labelEnd = /[\] \n]/g;
                labelEnd.lastIndex = pos + 2;
                var end = labelEnd.exec(state.src);
                state.labelEnd = end ? end.index : Infinity;
            }
            // CommonMark allows 999 characters in a link label
            if (state.src[state.labelEnd] === "]" && state.labelEnd - pos - 2 <= 999) return false;
            if (!silent) state.pending += "[";
            state.pos++;
            return true;
        });

        // The plugin appends each footnote with concat(), which copies all the tokens
        class TokenList extends Array {
            concat(items) {
                for (var i = 0; i < items.length; i++) this.push(items[i]);
                return this;
            }
        }
        md.core.ruler.before("footnote_tail", "footnote_tokens", function(state) {
            if (state.env.footnotes) state.tokens = TokenList.from(state.tokens);
        });
    }

    if (typeof texmath !== "undefined" && typeof katex !== "undefined") {
        // texmath drops what follows a closing "$$" on the same line. A formula in one line
        // isn't a block then: as part of a paragraph, it keeps its text next to it. One with
        // several lines stays a block, because its lines can look like a list or have a blank
        // line between them. The text after it is parsed below.
        texmath.rules.dollars.block.forEach(function(rule) {
            rule.post = function(text, outerSpace, end) {
                var rest = /[ \t]*(?:\n|$)/y;
                rest.lastIndex = end + 1;
                if (rest.test(text)) return true;
                return rule.name === "math_block" && text.slice(text.lastIndexOf("$$", end - 2), end).includes("\n");
            };
        });

        // Each "$" makes texmath search the rest of the line for the closing one, so
        // rule out the ones that have none first. All the "$" before it share one search.
        var closing = { text: null, from: 0, index: -1 };

        // The code spans of each text, in order, as [start, end]. Footnotes in a line are texts of
        // their own, so the parser goes back and forth between texts. The next run of backticks
        // of the same length closes a span.
        var codeSpans = new Map();
        function isInCode(text, index) {
            var ranges = codeSpans.get(text);
            if (!ranges) {
                var runs = Array.from(text.matchAll(/`+/g), function(match) {
                    var before = match.index;
                    while (text[before - 1] === "\\") before--;
                    return { start: match.index, length: match[0].length, isEscaped: (match.index - before) % 2 === 1 };
                });
                var latest = {}, next = [];
                for (var i = runs.length - 1; i >= 0; i--) {
                    next[i] = latest[runs[i].length];
                    latest[runs[i].length] = i;
                }
                codeSpans.set(text, ranges = []);
                for (i = 0; i < runs.length; i++) {
                    if (runs[i].isEscaped || next[i] === undefined) continue;
                    ranges.push([runs[i].start, runs[next[i]].start]);
                    i = next[i];
                }
            }
            var low = 0, high = ranges.length;
            while (low < high) {
                var middle = (low + high) >> 1;
                if (ranges[middle][1] < index) low = middle + 1; else high = middle;
            }
            return low < ranges.length && ranges[low][0] < index;
        }

        texmath.rules.dollars.inline.forEach(function(rule) {
            if (rule.name !== "math_inline") return;
            rule.pre = function(text, outerSpace, start) {
                if (!texmath.$_pre(text, outerSpace, start)) return false;
                var from = start + 1;
                if (text !== closing.text || from < closing.from || from > closing.index) {
                    var pattern = /[^\s\\]\$|[\n\r\u2028\u2029]/g;
                    pattern.lastIndex = from;
                    var match = pattern.exec(text);
                    closing = { text: text, from: from, index: match ? match.index : Infinity,
                        isDollar: !!match && match[0].length === 2 && !isInCode(text, match.index + 1) };
                }
                return closing.isDollar && texmath.$_post(text, outerSpace, closing.index + 1);
            };
        });

        // KaTeX limits how many macros a formula expands, but not how long they get: a few
        // KB can fill gigabytes. So the macros that a document defines can add up to ten
        // times the length of its formulas, plus some. A macro that is a function receives
        // the expander, which is the only way to reach its class.
        var macroAllowance = 20000;
        katex.renderToString("\\limit", { macros: { "\\limit": function(expander) {
            var prototype = Object.getPrototypeOf(expander), expandOnce = prototype.expandOnce;
            prototype.expandOnce = function(expandableOnly) {
                var isOwn = Object.prototype.hasOwnProperty.call(this.macros.current, this.future().text);
                var length = expandOnce.call(this, expandableOnly);
                if (isOwn && (macroAllowance -= length) < 0) throw new katex.ParseError("Macros are too long");
                return length;
            };
            return "";
        } } });
        var engine = { renderToString: function(tex, options) {
            // GitHub's other notation for a formula in a line: $`x`$
            tex = tex.replace(/^`([^]+)`$/, "$1");
            macroAllowance = Math.max(macroAllowance, 0) + 10 * tex.length;
            // Each "#1" is filled in before the result can be checked
            if ((tex.match(/#[1-9]/g) || []).length * tex.length > 5000000) throw new Error("Macros are too long");
            return katex.renderToString(tex, options);
        } };
        md.use(texmath, { engine: engine, delimiters: "dollars", katexOptions: { throwOnError: false } });
        texmath.rules.dollars.block.forEach(function(rule) {
            var parse = texmath.block(rule);
            md.block.ruler.at(rule.name, function(state, startLine, endLine, silent) {
                if (!parse(state, startLine, endLine, silent)) return false;
                var line = state.line - 1, end = rule.rex.lastIndex;
                if (silent || !state.src.slice(end, state.eMarks[line]).trim()) return true;
                // Go on with the text after the closing "$$"
                state.bMarks[line] = end;
                state.tShift[line] = state.src.slice(end, state.eMarks[line]).search(/[^ \t]/);
                state.sCount[line] = state.blkIndent;
                state.line = line;
                return true;
            });
        });
    }

    // Heading anchors, with "-1", "-2"... after a slug that is already taken
    md.core.ruler.push("heading-anchors", function(state) {
        var taken = Object.create(null), nextSuffix = Object.create(null);
        state.tokens.forEach(function(token, i, tokens) {
            if (token.type !== "heading_open") return;
            var text = tokens[i + 1].children.map(function(child) {
                return child.type === "text" || child.type === "code_inline" ? child.content : "";
            }).join("");
            var slug = "heading-" + text.trim().toLowerCase()
                .replace(/\s+/g, "-")
                .replace(/[^\p{L}\p{M}\p{N}_-]/gu, "");
            var id = slug, suffix = nextSuffix[slug] || 1;
            while (taken[id]) id = slug + "-" + suffix++;
            nextSuffix[slug] = suffix;
            taken[id] = true;
            token.attrSet("id", id);
            token.attrSet("tabindex", "-1");
        });
    });

    // For the style sheet, which can't tell whether there is text before a block
    md.core.ruler.after("block", "leading-blocks", function(state) {
        state.tokens.forEach(function(token, i, tokens) {
            if (token.type === "list_item_open" && /^(fence|code_block|table_open)$/.test(tokens[i + 1].type)) {
                token.attrJoin("class", "starts-with-block");
            }
        });
    });

    // GitHub-style alerts: [!NOTE], [!TIP], [!IMPORTANT], [!WARNING], [!CAUTION]
    md.core.ruler.after("block", "github-alerts", function(state) {
        var tokens = state.tokens, output = [];
        for (var i = 0; i < tokens.length; i++) {
            output.push(tokens[i]);
            if (tokens[i].type !== "blockquote_open") continue;

            // The marker has to open the blockquote's first paragraph
            if (!tokens[i + 1] || tokens[i + 1].type !== "paragraph_open") continue;
            var inlineToken = tokens[i + 2];
            var match = inlineToken.content.match(/^\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\][ \t]*(?:\n|$)?/i);
            if (!match) continue;

            var alertType = match[1].toLowerCase();
            tokens[i].attrJoin("class", "markdown-alert markdown-alert-" + alertType);

            var title = new state.Token("inline", "", 0);
            title.content = alertType.charAt(0).toUpperCase() + alertType.slice(1);
            title.children = [];
            var titleOpen = new state.Token("paragraph_open", "p", 1);
            titleOpen.block = true;
            titleOpen.attrSet("class", "markdown-alert-title");
            var titleClose = new state.Token("paragraph_close", "p", -1);
            titleClose.block = true;
            output.push(titleOpen, title, titleClose);

            // Strip the marker. This runs before the "inline" rule, so the token's
            // content hasn't been parsed into children yet.
            inlineToken.content = inlineToken.content.slice(match[0].length);
            if (!inlineToken.content) i += 3;
        }
        state.tokens = output;
    });

    // Previews make no network requests, so a remote image becomes a link to it
    var defaultImage = md.renderer.rules.image;
    var linkScan = { tokens: null, index: 0, depth: 0 };
    md.renderer.rules.image = function(tokens, idx, options, env, self) {
        var token = tokens[idx];
        var src = token.attrGet("src");
        if (!/^https?:\/\//i.test(src)) return defaultImage(tokens, idx, options, env, self);
        var label = md.utils.escapeHtml(self.renderInlineAsText(token.children, options, env) || src);
        // An image that is already inside a link can't hold another link
        if (linkScan.tokens !== tokens || linkScan.index > idx) linkScan = { tokens: tokens, index: 0, depth: 0 };
        for (; linkScan.index < idx; linkScan.index++) {
            if (tokens[linkScan.index].type === "link_open") linkScan.depth++;
            else if (tokens[linkScan.index].type === "link_close") linkScan.depth--;
        }
        if (linkScan.depth > 0) return '<span class="remote-image">' + label + "</span>";
        return '<a class="remote-image" href="' + md.utils.escapeHtml(src) + '">' + label + "</a>";
    };

    // Custom fence rules: render mermaid and drawio blocks as divs instead of <pre><code>
    var defaultFence = md.renderer.rules.fence.bind(md.renderer.rules);
    md.renderer.rules.fence = function(tokens, idx, options, env, self) {
        var token = tokens[idx];
        var info = token.info.trim();

        // Other tools write attributes after the language
        var language = info.split(/\s+/)[0].toLowerCase();

        if (language === "math" && typeof texmath !== "undefined" && typeof katex !== "undefined") {
            return "<section><eqn>" + texmath.render(token.content, true, { throwOnError: false }) + "</eqn></section>\n";
        }

        if (language === "mermaid") {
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
            // An item that starts with a quote ends with one, any other at the next comma
            return (list[1].match(/"(?:[^"\\]|\\.)*"[^,]*|'(?:[^']|'')*'[^,]*|[^,\s][^,]*/g) || [])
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

    // WebKit takes quadratic time to number the items of one list (6 s for 40,000), so
    // very long lists, footnotes included, get their markers from the style sheet.
    var MAX_LIST_ITEMS = 5000;
    contentEl.querySelectorAll("ul, ol").forEach(function(list) {
        if (list.childElementCount <= MAX_LIST_ITEMS) return;
        list.classList.add("long-list");
        var number = list.start;
        for (var item = list.firstElementChild; item; item = item.nextElementSibling) {
            item.setAttribute("data-marker", list.tagName === "OL" ? number++ + "." : "\u2022");
        }
    });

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

    // Mermaid limits a diagram's text and edges, but these two layouts can take minutes
    // well within those limits: a mindmap with many nodes, and a block diagram with many
    // gaps, which "space:1000000" writes in a few characters. They stay plain text.
    function isHugeLayout(source) {
        var type;
        try { type = mermaid.detectType(source); } catch (e) { return false; }
        if (type === "mindmap") return source.split("\n").length > 250;
        if (type !== "block") return false;
        var gaps = 0;
        (source.match(/space(:\d+)?/g) || []).forEach(function(gap) { gaps += Number(gap.slice(6)) || 1; });
        return gaps > 500;
    }

    // Initialize mermaid (if loaded)
    if (typeof mermaid !== "undefined") {
        try {
            mermaid.initialize({
                startOnLoad: false,
                theme: isDark ? "dark" : "default",
                securityLevel: "strict"
            });
            // One at a time, so that a document with many diagrams stays responsive
            var diagrams = Array.prototype.filter.call(document.querySelectorAll(".mermaid"), function(el) {
                return !isHugeLayout(el.textContent);
            });
            (function renderNext() {
                if (!diagrams.length) return;
                mermaid.run({ nodes: [diagrams.shift()] }).catch(function(e) {
                    console.error("Mermaid rendering failed:", e);
                    // Or the settings of this diagram would make all later ones fail too
                    mermaid.mermaidAPI.reset();
                }).then(function() { setTimeout(renderNext, 0); });
            })();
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
