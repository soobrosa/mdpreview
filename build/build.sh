#!/bin/bash
# Builds MD Preview.app from source: the AppleScript droplet (app/main.applescript)
# plus the bash helper (app/mdpreview-helper) and document-type registration
# (app/Info.plist fragment). Output: build/MD Preview.app
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/MD Preview.app"
rm -rf "$APP"

# 1. Compile the droplet (osacompile creates the bundle skeleton)
osacompile -o "$APP" app/main.applescript

# 2. Install the helper as a bundle resource (the script does
#    `path to resource "mdpreview-helper"`)
cp app/mdpreview-helper "$APP/Contents/Resources/mdpreview-helper"
chmod +x "$APP/Contents/Resources/mdpreview-helper"

# 3. Register the .md document type (osacompile seeds an empty array; replace it)
/usr/libexec/PlistBuddy -c 'Delete :CFBundleDocumentTypes' "$APP/Contents/Info.plist"
plutil -insert CFBundleDocumentTypes -json \
  '[{"CFBundleTypeName":"Markdown","CFBundleTypeRole":"Viewer","LSItemContentTypes":["net.daringfireball.markdown"]}]' \
  "$APP/Contents/Info.plist"

echo "Built $APP"
echo "Install with: cp -R 'build/MD Preview.app' ~/Applications/"

# --- Native WKWebView app (docs/mac-app-plan.md M1) -------------------------
MAC_APP="build/MD Preview Mac.app"
mkdir -p "$MAC_APP/Contents/MacOS" "$MAC_APP/Contents/Resources/editor"
swiftc mac/main.swift -o "$MAC_APP/Contents/MacOS/MD Preview" -O
cp editor/mde.html "$MAC_APP/Contents/Resources/editor/mde.html"
cp mac/Assets/AppIcon.icns "$MAC_APP/Contents/Resources/AppIcon.icns"
cp mac/Info.plist "$MAC_APP/Contents/Info.plist"
codesign --force -s - "$MAC_APP" 2>/dev/null
echo "Built $MAC_APP"
echo "Try: open '$MAC_APP' --args   # then: open -a 'MD Preview Mac' notes.md"
