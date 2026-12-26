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
mkdir -p "$SHOTS"

rm -rf "$INSTALLED"
ditto "$APP" "$INSTALLED"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALLED"
for extension in "$INSTALLED"/Contents/PlugIns/*.appex; do pluginkit -a "$extension"; done
sleep 3
pluginkit -m -v | grep -i phrontizo || true

# Counts the pixels of a colour, and lists the windows, without extra permissions
TOOL=$(mktemp -d)/inspect
cat >"$TOOL.swift" <<'SWIFT'
import AppKit
let arguments = CommandLine.arguments
if arguments[1] == "windows" {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    for window in windows as? [[String: Any]] ?? [] {
        print(window[kCGWindowOwnerName as String] ?? "", window[kCGWindowBounds as String] ?? "")
    }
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
# check <name>: takes a screenshot and looks for the colours of the shapes in sample.drawio
check() {
  screencapture -x "$SHOTS/$1.png"
  "$TOOL" windows
  local colour count
  for colour in dae8fc d5e8d4 fff2cc; do
    count=$("$TOOL" "$SHOTS/$1.png" "$colour")
    echo "$1: $count pixels of #$colour"
    [ "$count" -gt 2000 ] || failed=1
  done
}

preview() {
  qlmanage -p "$1" >"$SHOTS/qlmanage.log" 2>&1 &
  local id=$!
  sleep 10
  check "$2"
  pgrep -fl QuickMark || true
  kill "$id" || true
}

preview TestFiles/sample.drawio quicklook-drawio
preview TestFiles/drawio-test.md quicklook-markdown
preview TestFiles/sample.json quicklook-structured
open -a "$INSTALLED" TestFiles/sample.drawio
sleep 8
check app-drawio
osascript -e 'quit app "QuickMark"' || true

log show --last 3m --style compact --predicate 'process BEGINSWITH "QuickMark"' | grep -iE "error|deny|QuickMark:|QuickDrawio" | tail -60 || true
echo "failed=$failed"
