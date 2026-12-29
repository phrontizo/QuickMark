#!/usr/bin/env bash
set -euo pipefail

# Checks that every extension in a built app has the entitlements that WKWebView
# previews need. The unit tests can't: they run in Xcode's own xctest process, so
# without this a missing entitlement would ship as a blank preview.
#
# Usage: ./scripts/check-entitlements.sh path/to/QuickMark.app

APP="${1:?usage: check-entitlements.sh path/to/QuickMark.app}"
REQUIRED=(
  com.apple.security.app-sandbox
  com.apple.security.network.client
  com.apple.security.temporary-exception.files.absolute-path.read-only
)
EXTENSIONS=(QuickMarkPreview QuickMarkDrawio QuickMarkStructured)

failed=0
for extension in "${EXTENSIONS[@]}"; do
  entitlements=$(codesign -d --entitlements - --xml "$APP/Contents/PlugIns/$extension.appex")
  for key in "${REQUIRED[@]}"; do
    if [[ "$entitlements" != *"<key>$key</key>"* ]]; then
      echo "ERROR: $extension lacks $key" >&2
      failed=1
    fi
  done
done

[ "$failed" -eq 0 ] && echo "All extensions have the required entitlements"
exit "$failed"
