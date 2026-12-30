#!/usr/bin/env bash
set -euo pipefail

# Checks that every extension in a built app has the entitlements that its previews
# need, and no wider access to files. The unit tests can't: they run in Xcode's own
# xctest process, so without this a missing entitlement would ship as a blank preview.
#
# Usage: ./scripts/check-entitlements.sh path/to/QuickMark.app

APP="${1:?usage: check-entitlements.sh path/to/QuickMark.app}"
EXCEPTION=com.apple.security.temporary-exception.files
SETTINGS=/Library/Preferences/com.phrontizo.QuickMark.plist
REQUIRED=(com.apple.security.app-sandbox com.apple.security.network.client)

failed=0
fail() {
  echo "ERROR: $1" >&2
  failed=1
}

for extension in QuickMarkPreview QuickMarkDrawio QuickMarkStructured; do
  entitlements=$(codesign -d --entitlements - --xml "$APP/Contents/PlugIns/$extension.appex")
  compact=$(tr -d '[:space:]' <<<"$entitlements")
  required=("${REQUIRED[@]}")
  [[ "$compact" != *".read-write</key>"* ]] || fail "$extension can write files"
  if [ "$extension" = QuickMarkPreview ]; then
    # For the images and diagrams next to a document
    required+=("$EXCEPTION.absolute-path.read-only")
  else
    [[ "$compact" == *"<key>$EXCEPTION.home-relative-path.read-only</key><array><string>$SETTINGS</string></array>"* ]] \
      || fail "$extension should only read the app's settings in the home folder"
    [[ "$entitlements" != *"<key>$EXCEPTION.absolute-path."* ]] || fail "$extension can read files anywhere"
  fi
  for key in "${required[@]}"; do
    [[ "$entitlements" == *"<key>$key</key>"* ]] || fail "$extension lacks $key"
  done
done

[ "$failed" -eq 0 ] && echo "All extensions have the expected entitlements"
exit "$failed"
