#!/usr/bin/env bash
# Build the Sparkle update artifacts for a release: a ZIP of the staged app
# plus an appcast.xml whose enclosure is EdDSA-signed. The private key comes
# from the SPARKLE_ED_PRIVATE_KEY environment variable (GitHub Actions secret)
# or, locally, from the login Keychain under the "myfan" account.
#
# Upload BOTH files as assets of the GitHub release. The app resolves the feed
# through the stable URL:
#   https://github.com/panda-z519/MyFan/releases/latest/download/appcast.xml
set -euo pipefail

cd "$(dirname "$0")/.."

APP_PATH="${APP_PATH:-dist/MyFan.app}"
OUTPUT_DIR="${OUTPUT_DIR:-dist}"
REPO_URL="https://github.com/panda-z519/MyFan"

if [[ ! -d "$APP_PATH" ]]; then
  echo "App bundle not found: $APP_PATH" >&2
  echo "Run 'make stage' first, or set APP_PATH." >&2
  exit 65
fi

SPARKLE_BIN="$(ls -d .build/artifacts/sparkle/Sparkle/bin 2>/dev/null | head -1)"
if [[ -z "$SPARKLE_BIN" ]]; then
  echo "Sparkle tools not found under .build/artifacts." >&2
  echo "Build the project once so SwiftPM downloads the Sparkle artifact." >&2
  exit 69
fi

INFO_PLIST="$APP_PATH/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO_PLIST")"
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$INFO_PLIST")"

ZIP_NAME="MyFan-v$VERSION.zip"
ZIP_PATH="$OUTPUT_DIR/$ZIP_NAME"
APPCAST_PATH="$OUTPUT_DIR/appcast.xml"

echo "==> Zipping $APP_PATH -> $ZIP_PATH"
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"

if [[ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]]; then
  echo "==> Signing update (EdDSA key from SPARKLE_ED_PRIVATE_KEY)"
  KEY_FILE="$(mktemp)"
  trap 'rm -f "$KEY_FILE"' EXIT
  printf '%s' "$SPARKLE_ED_PRIVATE_KEY" >"$KEY_FILE"
  SIGNATURE_ATTRS="$("$SPARKLE_BIN/sign_update" --ed-key-file "$KEY_FILE" "$ZIP_PATH")"
else
  echo "==> Signing update (EdDSA key from the login Keychain)"
  SIGNATURE_ATTRS="$("$SPARKLE_BIN/sign_update" --account myfan "$ZIP_PATH")"
fi
# sign_update prints: sparkle:edSignature="..." length="..."

PUB_DATE="$(LC_ALL=C date -u +"%a, %d %b %Y %H:%M:%S +0000")"

echo "==> Writing $APPCAST_PATH"
cat >"$APPCAST_PATH" <<APPCAST
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>MyFan</title>
    <item>
      <title>$VERSION</title>
      <link>$REPO_URL/releases/tag/v$VERSION</link>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <pubDate>$PUB_DATE</pubDate>
      <enclosure
        url="$REPO_URL/releases/download/v$VERSION/$ZIP_NAME"
        type="application/octet-stream"
        $SIGNATURE_ATTRS />
    </item>
  </channel>
</rss>
APPCAST

echo "==> Done"
echo "    $ZIP_PATH"
echo "    $APPCAST_PATH"
echo "Upload both as assets of the v$VERSION GitHub release."
