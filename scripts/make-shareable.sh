#!/bin/bash
# Sign and notarize Mac Tidy so friends can open it with no security warning.
#
# Needs: a Mac with Xcode Command Line Tools (xcode-select --install) and a paid
# Apple Developer account ($99/year) with a "Developer ID Application" certificate
# installed in your Keychain.
#
# One-time: store your notarization login in the Keychain (use an app-specific
# password from appleid.apple.com):
#   xcrun notarytool store-credentials "MacTidyNotary" \
#       --apple-id you@example.com --team-id ABCDE12345 --password xxxx-xxxx-xxxx-xxxx
#
# Then run:   ./make-shareable.sh "/Applications/Mac Tidy.app"
# Output:     ~/Desktop/MacTidy.dmg — signed, notarized and stapled, ready to share.

set -euo pipefail
APP="${1:-/Applications/Mac Tidy.app}"
PROFILE="${NOTARY_PROFILE:-MacTidyNotary}"
OUT="$HOME/Desktop/MacTidy.dmg"

IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/{print $2; exit}')
[ -n "$IDENTITY" ] || { echo "No 'Developer ID Application' certificate found in your Keychain."; exit 1; }
echo "Signing with: $IDENTITY"

xattr -cr "$APP"
codesign --force --timestamp --options runtime --sign "$IDENTITY" "$APP/Contents/MacOS/MacTidy"
codesign --force --timestamp --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

# Build a drag-to-Applications disk image
STAGE=$(mktemp -d)
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
[ -f "$(dirname "$0")/Read Me First.txt" ] && cp "$(dirname "$0")/Read Me First.txt" "$STAGE/"
rm -f "$OUT"
hdiutil create -volname "Mac Tidy" -srcfolder "$STAGE" -ov -format UDZO "$OUT"
rm -rf "$STAGE"
codesign --force --timestamp --sign "$IDENTITY" "$OUT"

echo "Submitting to Apple for notarization (usually a few minutes)…"
xcrun notarytool submit "$OUT" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$OUT"
spctl --assess --type open --context context:primary-signature -v "$OUT" || true

echo "Done: $OUT — share it by AirDrop, Messages or an iCloud Drive link."
