#!/bin/bash
# Publish a SIGNED Mac Tidy update so every installed copy offers it automatically.
#
# One-time setup (free):
#   1. Create a public GitHub repository, e.g. "mac-tidy".
#   2. Run this script once. It creates your signing key in ~/.mactidy-signing
#      (keep that folder private and backed up: lose it and you can't ship updates
#      to existing copies; leak it and someone else could). It also puts the
#      matching PUBLIC key and the update address inside the app.
#   3. Share the app only AFTER step 2, so friends' copies trust your key.
#
# Each new version:
#   1. Raise CFBundleShortVersionString in "Mac Tidy.app/Contents/Info.plist" (e.g. 2.4).
#   2. Run:  bash scripts/publish-release.sh "/path/to/Mac Tidy.app" YOUR-NAME/mac-tidy "What's new"
#   3. It builds MacTidy-<version>.zip, signs it, writes latest.json, and (if the GitHub
#      CLI "gh" is installed and signed in) creates the release. Otherwise upload both
#      files to a new GitHub Release named v<version>.
# Installed copies refuse any update whose signature doesn't match the key they carry.

set -euo pipefail
APP="${1:?Path to Mac Tidy.app}"
REPO="${2:?GitHub repo, e.g. you/mac-tidy}"
NOTES="${3:-Bug fixes and improvements.}"

KEYDIR="$HOME/.mactidy-signing"
PRIV="$KEYDIR/private.pem"; PUB="$KEYDIR/public.pem"
if [ ! -f "$PRIV" ]; then
  mkdir -p "$KEYDIR"; chmod 700 "$KEYDIR"
  openssl genrsa -out "$PRIV" 3072 2>/dev/null
  chmod 600 "$PRIV"
  openssl rsa -in "$PRIV" -pubout -out "$PUB" 2>/dev/null
  echo "Created your signing key in $KEYDIR (back this folder up; never share private.pem)."
fi

RES="$APP/Contents/Resources"
if ! cmp -s "$PUB" "$RES/update-pubkey.pem" 2>/dev/null; then
  if [ -s "$RES/update-pubkey.pem" ]; then
    echo "This app already trusts a DIFFERENT signing key. Installed copies would refuse this update."
    echo "Use the original key folder, or replace the key only in a brand-new install you hand out."
    exit 1
  fi
  cp "$PUB" "$RES/update-pubkey.pem"; echo "Added your public key to the app."
fi
WANT="https://github.com/$REPO/releases/latest/download/latest.json"
if [ "$(tr -d '[:space:]' < "$RES/update-url.txt" 2>/dev/null)" != "$WANT" ]; then
  echo "$WANT" > "$RES/update-url.txt"; echo "Set update address: $WANT"
fi

VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
OUT="$(pwd)/release-$VER"; mkdir -p "$OUT"
ZIP="$OUT/MacTidy-$VER.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

SHA=$(shasum -a 256 "$ZIP" | awk '{print $1}')
SIG=$(openssl dgst -sha256 -sign "$PRIV" "$ZIP" | openssl base64 -A)
# Self-check: the signature must verify with the key shipped in the app
printf '%s' "$SIG" | openssl base64 -d -A > "$OUT/check.sig"
openssl dgst -sha256 -verify "$RES/update-pubkey.pem" -signature "$OUT/check.sig" "$ZIP" >/dev/null
rm -f "$OUT/check.sig"

URL="https://github.com/$REPO/releases/download/v$VER/MacTidy-$VER.zip"
NOTES_JSON=$(printf '%s' "$NOTES" | sed 's/\\/\\\\/g; s/"/\\"/g')
cat > "$OUT/latest.json" <<EOF
{"version":"$VER","url":"$URL","sha256":"$SHA","sig":"$SIG","notes":"$NOTES_JSON"}
EOF
# Check the file is valid JSON and has every field the app needs (plutil can't read JSON)
osascript -l JavaScript - "$OUT/latest.json" <<'JS' >/dev/null
function run(a) {
  var o = JSON.parse($.NSString.stringWithContentsOfFileEncodingError(a[0], 4, null).js);
  ['version','url','sha256','sig'].forEach(function (k) { if (!o[k]) throw new Error('latest.json is missing ' + k); });
  return 'ok';
}
JS

echo "Built and signed $ZIP"
echo "                  $OUT/latest.json"
if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  gh release create "v$VER" "$ZIP" "$OUT/latest.json" --repo "$REPO" --title "Mac Tidy $VER" --notes "$NOTES"
  echo "Published. Installed copies will offer version $VER."
else
  echo "Now create a GitHub Release named v$VER in $REPO and upload both files."
fi
