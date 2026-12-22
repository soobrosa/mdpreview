#!/bin/bash
# Packages the native app for sharing: build/MD Preview.zip containing the app
# plus INSTALL.txt. If a "Developer ID Application" identity exists, the app is
# signed first, and notarized when NOTARY_PROFILE is set
# (xcrun notarytool store-credentials; see docs/SHARING.md).
set -euo pipefail
cd "$(dirname "$0")/.."

./build/build.sh >/dev/null

APP='build/MD Preview Mac.app'
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
DIR="$STAGE/MD Preview"
mkdir "$DIR"

# Sign with Developer ID when available (skipped for ad-hoc builds)
if security find-identity -v -p codesigning | grep -q 'Developer ID Application'; then
  ID=$(security find-identity -v -p codesigning | grep 'Developer ID Application' | awk '{print $2}' | head -1)
  echo "Signing with $ID"
  codesign --deep --force --options runtime --sign "$ID" "$APP"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "Notarizing (profile: $NOTARY_PROFILE)"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$STAGE/notarize.zip"
    xcrun notarytool submit "$STAGE/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
  else
    echo "NOTE: set NOTARY_PROFILE (xcrun notarytool store-credentials) to notarize."
  fi
else
  echo "No Developer ID identity; packaging ad-hoc (see docs/SHARING.md for the caveat)."
fi

cp -R "$APP" "$DIR/"
cp docs/SHARING.md "$DIR/INSTALL.txt"
rm -f 'build/MD Preview.zip'
ditto -c -k --sequesterRsrc --keepParent "$DIR" 'build/MD Preview.zip'
echo "Packaged build/MD Preview.zip"
ls -la 'build/MD Preview.zip'
