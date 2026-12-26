#!/usr/bin/env bash
set -euo pipefail

# ─── Pinned versions ───────────────────────────────────────────────────
# scripts/libs.sha256 holds the expected SHA-256 of every bundled file, except for
# the draw.io pictures, which are in scripts/drawio-assets.sha256. CI checks the
# committed files against both. To upgrade a library, bump its version here,
# then run:
#   ./scripts/download-libs.sh --rehash
# This downloads everything and rewrites both lists. Check their diff: only the
# files of the library you bumped should change.
# ───────────────────────────────────────────────────────────────────────

MARKDOWN_IT_VER="14.4.0"
TASK_LISTS_VER="2.1.1"
FOOTNOTE_VER="4.0.0"
ANCHOR_VER="9.2.0"
TEXMATH_VER="1.0.0"
HLJS_VER="11.11.1"
KATEX_VER="0.18.11"
MERMAID_VER="11.17.2"
DRAWIO_VER="32.8.8"

# ──────────────────────────────────────────────────────────────────────

cd "$(dirname "${BASH_SOURCE[0]}")/.."

CHECKSUMS="$PWD/scripts/libs.sha256"
ASSET_CHECKSUMS="$PWD/scripts/drawio-assets.sha256"
MARKDOWN_DIR="Markdown/Resources"
SHARED_DIR="SharedResources"
ASSETS_DIR="$SHARED_DIR/drawio-assets"

# Everything is downloaded to a staging directory with the same layout as the
# repository, and only copied over once all the checksums match.
TEMP_DIR=$(mktemp -d)
trap 'rm -rf "$TEMP_DIR"' EXIT
STAGE="$TEMP_DIR/stage"
mkdir -p "$STAGE/$MARKDOWN_DIR" "$STAGE/$ASSETS_DIR"

REHASH=false
if [[ "${1:-}" == "--rehash" ]]; then
  REHASH=true
fi

NPM="https://cdn.jsdelivr.net/npm"

# download <url> <destination>
download() {
  echo "  $1"
  curl -sSfL -o "$2" "$1"
}

echo "Downloading JS/CSS libraries..."

# --- markdown-it and plugins ---
download "$NPM/markdown-it@$MARKDOWN_IT_VER/dist/markdown-it.min.js" "$STAGE/$MARKDOWN_DIR/markdown-it.min.js"
download "$NPM/markdown-it-task-lists@$TASK_LISTS_VER/dist/markdown-it-task-lists.min.js" "$STAGE/$MARKDOWN_DIR/markdown-it-task-lists.min.js"
download "$NPM/markdown-it-footnote@$FOOTNOTE_VER/dist/markdown-it-footnote.min.js" "$STAGE/$MARKDOWN_DIR/markdown-it-footnote.min.js"
download "$NPM/markdown-it-anchor@$ANCHOR_VER/dist/markdownItAnchor.umd.js" "$STAGE/$MARKDOWN_DIR/markdownItAnchor.umd.js"

# The package has no minified files. Don't request texmath.min.js: jsDelivr would
# generate it on the fly, so its hash could change.
download "$NPM/markdown-it-texmath@$TEXMATH_VER/texmath.js" "$STAGE/$MARKDOWN_DIR/texmath.min.js"
download "$NPM/markdown-it-texmath@$TEXMATH_VER/css/texmath.css" "$STAGE/$MARKDOWN_DIR/texmath.min.css"

# --- highlight.js (shared between Markdown and Structured extensions) ---
HLJS_BASE="$NPM/@highlightjs/cdn-assets@$HLJS_VER"
download "$HLJS_BASE/highlight.min.js" "$STAGE/$SHARED_DIR/highlight.min.js"
download "$HLJS_BASE/styles/github.min.css" "$TEMP_DIR/github.min.css"
download "$HLJS_BASE/styles/github-dark.min.css" "$TEMP_DIR/github-dark.min.css"

# Combine hljs themes into media-query-wrapped stylesheet
{
  echo "@media (prefers-color-scheme: light) {"
  cat "$TEMP_DIR/github.min.css"
  echo "}"
  echo "@media (prefers-color-scheme: dark) {"
  cat "$TEMP_DIR/github-dark.min.css"
  echo "}"
} > "$STAGE/$SHARED_DIR/hljs-themes.css"

# --- KaTeX ---
KATEX_BASE="$NPM/katex@$KATEX_VER/dist"
download "$KATEX_BASE/katex.min.js" "$STAGE/$MARKDOWN_DIR/katex.min.js"
download "$KATEX_BASE/katex.min.css" "$TEMP_DIR/katex.min.css"

# Download all fonts referenced in the CSS
mkdir -p "$TEMP_DIR/fonts"
grep -oE 'url\([^)]*fonts/[^)]+\)' "$TEMP_DIR/katex.min.css" | \
  sed 's/url(//;s/)//;s/"//g;s/'"'"'//g' | sort -u | while read -r font_path; do
    download "$KATEX_BASE/$font_path" "$TEMP_DIR/$font_path"
done

# Inline fonts as base64 data URIs
python3 scripts/inline-katex-fonts.py "$TEMP_DIR/katex.min.css" \
  > "$STAGE/$MARKDOWN_DIR/katex-inlined.min.css"

# --- mermaid ---
download "$NPM/mermaid@$MERMAID_VER/dist/mermaid.min.js" "$STAGE/$MARKDOWN_DIR/mermaid.min.js"

# --- draw.io viewer and stencils (shared between Markdown and DrawIO extensions) ---
DRAWIO_BASE="https://raw.githubusercontent.com/jgraph/drawio/v$DRAWIO_VER/src/main/webapp/js"
download "$DRAWIO_BASE/viewer-static.min.js" "$STAGE/$SHARED_DIR/viewer-static.min.js"
download "$DRAWIO_BASE/stencils.min.js" "$STAGE/$SHARED_DIR/stencils.min.js"

# The pictures of the shape libraries (Azure, SAP...) and MathJax for formulas
download "https://github.com/jgraph/drawio/releases/download/v$DRAWIO_VER/draw.war" "$TEMP_DIR/draw.war"
unzip -q "$TEMP_DIR/draw.war" "img/*" "math4/es5/drawio-mathjax.min.js" -d "$TEMP_DIR/drawio"
mv "$TEMP_DIR/drawio/img" "$TEMP_DIR/drawio/math4/es5/drawio-mathjax.min.js" "$STAGE/$ASSETS_DIR/"

echo ""
if $REHASH; then
  (cd "$STAGE" && shasum -a 256 "$MARKDOWN_DIR"/* "$SHARED_DIR"/*.*) > "$CHECKSUMS"
  (cd "$STAGE" && find "$ASSETS_DIR" -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256) > "$ASSET_CHECKSUMS"
  echo "Updated scripts/libs.sha256 and scripts/drawio-assets.sha256"
elif ! (cd "$STAGE" && shasum -a 256 -c "$CHECKSUMS" && shasum -a 256 -c --quiet "$ASSET_CHECKSUMS"); then
  echo "ERROR: checksum mismatch; no files were changed." >&2
  echo "If you changed a version, run './scripts/download-libs.sh --rehash'." >&2
  exit 1
fi

cp "$STAGE/$MARKDOWN_DIR"/* "$MARKDOWN_DIR/"
cp "$STAGE/$SHARED_DIR"/*.* "$SHARED_DIR/"
rm -rf "$ASSETS_DIR"
mv "$STAGE/$ASSETS_DIR" "$ASSETS_DIR"
echo "Libraries installed in $MARKDOWN_DIR/ and $SHARED_DIR/"
