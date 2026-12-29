#!/usr/bin/env bash
set -euo pipefail

# Installs a built app and uses it as Finder would: previews files with the sandboxed
# Quick Look extensions, and opens a diagram in the app. The unit tests run without the
# sandbox, so they can't tell whether an installed build works.
#
# This replaces /Applications/QuickMark.app and needs a logged-in user. It is for CI.
#
# Usage: ./scripts/smoke-test.sh path/to/QuickMark.app path/for/screenshots

APP="${1:?usage: smoke-test.sh path/to/QuickMark.app path/for/screenshots}"
SHOTS="${2:?usage: smoke-test.sh path/to/QuickMark.app path/for/screenshots}"
INSTALLED=/Applications/QuickMark.app
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
mkdir -p "$SHOTS"

rm -rf "$INSTALLED"
ditto "$APP" "$INSTALLED"
"$LSREGISTER" -f "$INSTALLED"
for extension in "$INSTALLED"/Contents/PlugIns/*.appex; do pluginkit -a "$extension"; done
sleep 3
pluginkit -m -v | grep -i phrontizo || true

# Counts the pixels of a colour, lists the windows, and shows the type of a file, without extra permissions
TOOL=$(mktemp -d)/inspect
cat >"$TOOL.swift" <<'SWIFT'
import AppKit
import UniformTypeIdentifiers
let arguments = CommandLine.arguments
if arguments[1] == "windows" {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    for window in windows as? [[String: Any]] ?? [] {
        let bounds = window[kCGWindowBounds as String] as? [String: Int] ?? [:]
        print(window[kCGWindowOwnerName as String] ?? "", bounds["Width"] ?? 0, "x", bounds["Height"] ?? 0)
    }
} else if arguments[1] == "type" {
    let url = URL(fileURLWithPath: arguments[2])
    let type = try url.resourceValues(forKeys: [.contentTypeKey]).contentType
    // More than one app can declare a type for the same extension
    let all = UTType.types(tag: url.pathExtension, tagClass: .filenameExtension, conformingTo: nil)
    print(url.lastPathComponent, "is", type?.identifier ?? "unknown", "of", all.map(\.identifier))
} else {
    let image = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: arguments[1])))!
    let wanted = Int(arguments[2], radix: 16)!, tolerance = 12
    var pixel = [Int](repeating: 0, count: 4), count = 0
    for y in 0..<image.pixelsHigh {
        for x in 0..<image.pixelsWide {
            image.getPixel(&pixel, atX: x, y: y)
            let isClose = zip(pixel, [wanted >> 16, wanted >> 8 & 255, wanted & 255]).allSatisfy { abs($0 - $1) <= tolerance }
            if isClose { count += 1 }
        }
    }
    print(count)
}
SWIFT
xcrun swiftc -o "$TOOL" "$TOOL.swift"

failed=0
# check <name> <minimum> <colour>...: looks for more than <minimum> pixels of each colour on the screen
check() {
  local name=$1 minimum=$2 colour count
  shift 2
  screencapture -x "$SHOTS/$name.png"
  "$TOOL" windows
  for colour in "$@"; do
    count=$("$TOOL" "$SHOTS/$name.png" "$colour")
    echo "$name: $count pixels of #$colour"
    [ "$count" -gt "$minimum" ] || failed=1
  done
}

# Shows what Quick Look and the extensions are doing, to find out which one is stuck
diagnose() {
  local id
  cat "$SHOTS/qlmanage.log"
  for id in $(pgrep "qlmanage|QuickMark|QuickLookUIService" || true); do
    echo "--- $(ps -o pid=,etime=,time=,command= -p "$id")"
    # The main thread comes first
    sudo -n sample "$id" 1 -mayDie 2>/dev/null | sed -n '/^Call graph/,$p' | head -45 || true
  done
  log show --last 40s --style compact --predicate 'process == "qlmanage" OR process BEGINSWITH "QuickMark" OR process == "QuickLookUIService"' \
    | grep -v " Db " | cut -c1-260 | tail -100 || true
}

# preview <file> <arguments of check>: also shows how long the preview took to appear
preview() {
  local file=$1 name=$2 minimum=$3 last=${!#}
  shift
  "$TOOL" type "$file"
  qlmanage -p "$file" >"$SHOTS/qlmanage.log" 2>&1 &
  local id=$!
  SECONDS=0
  local has_appeared=
  while [ -z "$has_appeared" ] && [ "$SECONDS" -lt 20 ]; do
    screencapture -x "$SHOTS/$name.png"
    if [ "$("$TOOL" "$SHOTS/$name.png" "$last")" -gt "$minimum" ]; then has_appeared=1; fi
  done
  echo "$name: took $SECONDS s"
  [ -n "$has_appeared" ] || diagnose
  sleep 1
  check "$@"
  pgrep -fl QuickMark || true
  # Its window would be taken for the next one
  kill "$id" || true
  wait "$id" || true
  sleep 1
}

# The colours of the shapes in sample.drawio, and of keys in structured data and tags in XML
SHAPES=(2000 dae8fc d5e8d4 fff2cc)
preview TestFiles/sample.drawio quicklook-drawio "${SHAPES[@]}"
preview TestFiles/drawio-test.md quicklook-markdown "${SHAPES[@]}"
# Temporary: how often does it not appear?
for i in 1 2 3 4 5 6 7 8 9 10; do preview TestFiles/drawio-test.md "quicklook-markdown-$i" "${SHAPES[@]}"; done
preview TestFiles/sample.json quicklook-json 200 005cc5
# An ordinary JSON file of 20 KB, with some lines that are wider than the window
python3 - >"$SHOTS/long.json" <<'PYTHON'
import json
items = [{"id": i, "url": "https://example.com/items/%d" % i, "tags": ["first", "second"],
          "filter": {"type": "text", "value": "word " * (90 if i % 20 == 0 else 5)}} for i in range(75)]
print(json.dumps(items, indent=2))
PYTHON
wc "$SHOTS/long.json"
preview "$SHOTS/long.json" quicklook-long-json 200 005cc5
preview TestFiles/sample.yml quicklook-yaml 200 005cc5
preview TestFiles/sample.toml quicklook-toml 200 005cc5
preview TestFiles/sample.xml quicklook-xml 200 22863a

# Editors can declare types of their own, which then replace the ones that QuickMark
# imports. This app has no code: it only declares the type that BBEdit uses for TOML.
# macOS decides which app wins for .toml, so the type gets an extension of its own here.
# Text without colours has nothing to look for in a screenshot, so this checks that Quick
# Look starts QuickMark's extension for the file.
EDITOR_APP="$HOME/Applications/SmokeTestEditor.app"
mkdir -p "$EDITOR_APP/Contents"
cat >"$EDITOR_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.phrontizo.SmokeTestEditor</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleName</key><string>SmokeTestEditor</string>
  <key>UTExportedTypeDeclarations</key><array><dict>
    <key>UTTypeIdentifier</key><string>com.barebones.bbedit.toml-source</string>
    <key>UTTypeConformsTo</key><array><string>public.source-code</string></array>
    <key>UTTypeTagSpecification</key><dict>
      <key>public.filename-extension</key><array><string>editortoml</string></array>
    </dict>
  </dict></array>
</dict></plist>
PLIST
"$LSREGISTER" -f "$EDITOR_APP"
sleep 3
cp TestFiles/sample.toml "$SHOTS/sample.editortoml"
"$TOOL" type "$SHOTS/sample.editortoml" | grep -F "is com.barebones.bbedit.toml-source" || failed=1
pkill -f QuickMarkStructured || true
sleep 1
if pgrep -fl QuickMarkStructured; then failed=1; fi
qlmanage -p "$SHOTS/sample.editortoml" >"$SHOTS/qlmanage.log" 2>&1 &
editor_preview=$!
sleep 10
screencapture -x "$SHOTS/quicklook-toml-of-editor.png"
pgrep -fl QuickMarkStructured || failed=1
kill "$editor_preview" || true
wait "$editor_preview" || true
"$LSREGISTER" -u "$EDITOR_APP" || true
rm -rf "$EDITOR_APP"

open -a "$INSTALLED" TestFiles/sample.drawio
sleep 8
check app-drawio "${SHAPES[@]}"
osascript -e 'quit app "QuickMark"' || true

# What QuickMark itself logged
log show --last 5m --style compact --predicate 'process BEGINSWITH "QuickMark" AND sender BEGINSWITH "QuickMark"' | tail -40 || true
echo "failed=$failed"
exit "$failed"
