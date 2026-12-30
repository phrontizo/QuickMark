# QuickMark Development Notes

## Git

Commit automatically after every fix. Pushing and releasing are separate steps — only do them when explicitly instructed.

## Before Merging to main

The app only runs on macOS, and it is developed partly on machines without Xcode, so changes are tested on a Mac in two steps before they are merged:

1. Open a **draft pull request** into `main`. `ci.yml` builds the app and runs the whole test suite on a Mac for every push to it. Fix every failure there first.
2. Once CI is green, push a **release candidate tag** (`v1.2.0-rc.1`) on the branch. The release workflow signs and notarises it like any release, and publishes the DMG as a GitHub pre-release. Install it and go through [docs/testing-on-a-mac.md](docs/testing-on-a-mac.md).

Merge and push the final tag after that. Tags are releases, so only push one when explicitly instructed. Add a check to the list in that document when a change affects something the test suite can't see.

## WKWebView in Sandboxed Extensions

- **`ENABLE_OUTGOING_NETWORK_CONNECTIONS: YES` is required** for WKWebView to function in a sandboxed QuickLook extension. The WebContent process uses IPC that the sandbox classifies as network activity. Removing this entitlement causes blank/white previews.

- **The page has no file access.** `PreviewView` loads it as `quickmark://page/<id>`, and `PreviewSchemeHandler` answers every request: `quickmark://app/…` for the extension's resources, `quickmark://document/<absolute path>` for images next to a document (images and PDFs only, recognized by extension or else by content; regular files only, up to 100 MB each and 1 GB per document). `PreviewURL` builds and reads these addresses. Don't go back to `loadFileURL`, which would give the page read access to files again, and don't write pages to temporary files.

- **Don't add Content Security Policy (CSP) meta tags.** They were unreliable with `file:` pages, and the scheme handler and `RemoteContentBlocker` already decide what a page can load.

- **Only the Markdown extension can read files outside its container** (`files.absolute-path.read-only: /`), because a document can refer to images, diagrams and other documents anywhere. Quick Look gives the extensions access to the previewed file itself, so the other two only have an exception for the app's settings file. `scripts/check-entitlements.sh` checks this.

## Security Model

Security relies on:
1. `html: false` in markdown-it — prevents `<script>`, `<img onerror>`, etc. in crafted .md files
2. `LinkPolicy` — a clicked http/https link opens in the browser, a local `.md`/`.markdown` link renders inline, in-page links scroll, and everything else is blocked. Navigation without a click is only allowed to the generated page
3. `RemoteContentBlocker` — a content rule list that blocks every remote request. This does what CSP can't do here
4. Pinned library versions with SHA-256 verification — supply chain protection
5. Fenced code blocks for draw.io embedding — avoids raw HTML injection

Do NOT re-add CSP or remove the network entitlement — both have broken WKWebView rendering.

## The App

The app isn't sandboxed. It is an AppKit application whose settings window hosts the SwiftUI `ContentView`; the SwiftUI lifecycle can't open a diagram without also showing the settings.

- `DrawioDocument` opens `.drawio` files in windows of their own. It shares `DrawioViewController` with the Quick Look extension, and reads the viewer from the embedded `QuickMarkDrawio.appex`, so don't add the draw.io resources to the app target.
- `PreviewExtension` switches the extensions on and off with `pluginkit -e use|ignore`, which makes the same choice as System Settings.
- `MainMenu` builds the menu bar in code. Add menu items there.

## Table of Contents Sidebar

`render.js` generates a sticky ToC sidebar from h1–h6 headings (their `id` attributes come from its `heading-anchors` rule). The sidebar uses `body.has-toc` flex layout, scroll tracking, and a draggable resize handle with localStorage persistence (best-effort in sandbox). Auto-hidden when fewer than 2 headings or viewport < 500px. The ToC CSS uses `align-self: flex-start` to make `position: sticky` work inside the flex parent.

## GitHub Alerts

`[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`, and `[!CAUTION]` blockquote syntax is handled by a custom markdown-it core ruler plugin in `render.js` (not an external library — the npm package is ESM-only). The plugin adds classes to the `<blockquote>` element and replaces the `[!TYPE]` marker with a title such as "Note".

## Hanging Pages

`Shared/PreviewView.swift` owns the web view in all three extensions. It asks the page for a sign of life every second, and after 10 seconds without an answer (or a second crash) it replaces the web view with the file's plain text, because nothing can interrupt a running script. This can't help against slow Swift code, which runs on the extension's main thread, so `MarkdownProcessor` has to stay fast for any input. Load pages through `PreviewView.load`, which also installs `RemoteContentBlocker`, and shows the plain text if its rules can't be installed.

`render.js`, `structured-render.js` and `MxGraphHelper.viewerPatchScript` also limit input that is slow in the libraries or in WebKit: long runs of links or words, lists over 5,000 items, KaTeX macros, two Mermaid layouts and the unpacked size of a diagram. WebKit is often far slower than Chromium with such input, so measure in WebKit. What isn't covered, such as draw.io's sketch style with invalid settings, is left to the 10 seconds.

## YAML Front Matter

`splitFrontMatter` in `render.js` recognises a `---` block of `key: value` lines at the start of a document and shows it as a table, as GitHub does. It is not a full YAML parser: scalars, lists of plain values and text blocks are formatted, anything else is shown as written.

## RTL Support

`render.js` auto-detects RTL content by sampling the first 200 characters (counting RTL and Latin letters separately) and sets `dir="rtl"` on `<html>` when RTL characters outnumber LTR. All layout CSS uses logical properties (`padding-inline-start`, `border-inline-start`, `margin-inline-start`, etc.) so the layout flips automatically. Code blocks force `direction: ltr` regardless of document direction. When adding new CSS, always use logical properties instead of physical ones (`left`/`right`).

## Draw.io in Markdown

Draw.io diagrams referenced as `![alt](file.drawio)` are converted to `` ```drawio `` fenced code blocks by `MarkdownProcessor`. An optional fragment selects a page by name or 0-based index: `![](file.drawio#Page Name)` or `![](file.drawio#2)`, producing `` ```drawio page=Page Name ``. The `render.js` fence rule creates a `<div class="mxgraph">` with a tab bar for multi-page diagrams, and uses `GraphViewer.createViewerForElement` with a callback to wire up page switching. This is necessary because `html: false` would escape raw HTML divs injected pre-rendering.

CSS rules for plain elements in `style.css` end in `:where(:not(.mxgraph *, .geDiagramContainer *))`, because labels in diagrams contain HTML of their own (a UML class is made of `<p>` and `<hr>`). Add it to new rules of that kind.

## Draw.io Sizing

The standalone page renders a diagram unscaled, stores the size it needs in `window.quickMarkSize`, and then has the viewer shrink each page to the window (`allow-zoom-out` and `max-height`), again whenever the window changes. The Swift side only reads the size for the window: as `preferredContentSize` in Quick Look, and with `setContentSize` in the app's own window. Don't scale with `WKWebView.magnification`: it would shrink the page tabs too, and it belongs to the user's pinch gesture.

## SharedResources

`SharedResources/` contains resources used by multiple extension targets (`viewer-static.min.js`, `stencils.min.js` and `drawio-assets/` for Markdown and DrawIO; `highlight.min.js` and `hljs-themes.css` for Markdown and Structured). Each target references the single copy in `project.yml` — Xcode bundles it into each extension at build time. Do NOT duplicate shared resources into individual extension `Resources/` directories.

`drawio-assets/` holds the pictures of draw.io's shape libraries and MathJax, which the viewer would otherwise load from diagrams.net. It is a folder reference, so it keeps its structure inside the bundle. `MxGraphHelper.viewerSetupScript` points the viewer at it.

## File Types

Quick Look passes a file to an extension only if its exact type is in the extension's `QLSupportedContentTypes`. For formats that macOS has no type for, an installed editor's own type wins over the one QuickMark imports: with BBEdit, a `.toml` file is `com.barebones.bbedit.toml-source`. So `project.yml` lists the types of common editors as well. When a preview works on one Mac and not on another, compare `mdls -name kMDItemContentType`.

## Versioning & Releases

Version is managed via `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` build settings in `project.yml`. Info.plist files reference `$(MARKETING_VERSION)` and `$(CURRENT_PROJECT_VERSION)` — do NOT hardcode version strings there. XcodeGen regenerates plists from `project.yml`, so version properties must be set in the `info.properties` section of each target.

Releases are tag-driven (`v1.2.0-rc.1` publishes a pre-release, see above): push a `v*` tag (e.g., `git tag v1.1.0 && git push origin v1.1.0`) and the release workflow builds, tests, creates a DMG, and publishes a GitHub release. CI injects the version from the tag at build time — no files are modified during the release.

## Testing

- Tests don't run in the App Sandbox: Xcode loads the test bundle into its own unsandboxed `xctest` process, whatever entitlements the bundle has. `scripts/check-entitlements.sh` checks the entitlements of the built extensions instead, in CI and in the release workflow. `scripts/smoke-test.sh` installs the built app in CI, previews files with the sandboxed extensions, opens a diagram in the app and looks for the expected colours on the screen. It replaces `/Applications/QuickMark.app`, so don't run it on a Mac in use
- `RenderingTests` load HTML in a real WKWebView and verify content renders — catches CSP and script-loading regressions
- After bumping a library version in `scripts/download-libs.sh`, run it with `--rehash`. It replaces the bundled files and updates `scripts/libs.sha256` and `scripts/drawio-assets.sha256`, which CI checks the committed files against. Check for security advisories when choosing a version
- When adding a new third-party dependency, add its licence to `THIRD-PARTY-NOTICES` following the existing format
