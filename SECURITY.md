# Security Policy

## Threat Model

QuickMark renders untrusted files (Markdown, draw.io diagrams, JSON, YAML, TOML, XML) in sandboxed QuickLook extensions via WKWebView. The app itself is not sandboxed, and shows draw.io diagrams in windows with the same page restrictions. The primary risk is a crafted file executing arbitrary code or exfiltrating data.

### Mitigations

- **No inline HTML** — markdown-it runs with `html: false`, blocking `<script>`, `<img onerror>`, and all raw HTML injection
- **Link allowlist** — `http://` and `https://` links open in the browser, links to local `.md`/`.markdown` files open in the preview, and links within the document scroll to their target. Everything else is blocked, including `javascript:`, `data:`, and custom schemes. Pages can only navigate when the user clicks a link
- **App Sandbox** — all extensions run with hardened runtime and can't write to other files. The draw.io and structured data extensions can only read the previewed file and QuickMark's own settings. The Markdown extension can read other files, because documents refer to images and diagrams anywhere on the disk
- **No file access for pages** — WebKit gets everything from QuickMark (`Shared/PreviewSchemeHandler.swift`), which only hands out its own resources and images. A script that made it into a page could not read any other file
- **Pinned dependencies** — all JS/CSS libraries are version-pinned with SHA-256 hash verification (`scripts/download-libs.sh`)
- **No endless previews** — a page that stops responding is replaced by the file's plain text after 10 seconds (`Shared/PreviewView.swift`)
- **No remote content** — a WebKit content rule list (`Shared/RemoteContentBlocker.swift`) blocks remote scripts, styles, fonts, images, and requests, so opening a file cannot contact its author. The `ENABLE_OUTGOING_NETWORK_CONNECTIONS` entitlement is needed for WKWebView's internal IPC in any case

## Reporting a Vulnerability

If you discover a security issue, please report it privately via [GitHub Security Advisories](https://github.com/phrontizo/QuickMark/security/advisories/new).

Please include:
- Description of the vulnerability
- Steps to reproduce (a crafted test file is ideal)
- Impact assessment

I aim to acknowledge reports within 48 hours and provide a fix or mitigation plan within 7 days.

## Supported Versions

Only the latest release is supported with security updates.
