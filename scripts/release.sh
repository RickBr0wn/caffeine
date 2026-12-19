#!/usr/bin/env bash
# Builds a signed, notarised Caffeine.dmg ready to attach to a GitHub release.
#
# One-off setup (needs a paid Apple Developer account):
#   1. In Xcode > Settings > Accounts, add a "Developer ID Application" certificate.
#   2. Store notarisation credentials in your keychain (uses an app-specific password
#      from appleid.apple.com):
#        xcrun notarytool store-credentials caffeine-notary \
#          --apple-id you@example.com --team-id C6DQVPTV2K
#
# Usage:
#   scripts/release.sh                  full release: Developer ID signing + notarisation
#   scripts/release.sh --skip-notarize  local test build, signed for development only
#
# Output: build/release/Caffeine-<version>.dmg

set -euo pipefail

NOTARY_PROFILE="${NOTARY_PROFILE:-caffeine-notary}"
SKIP_NOTARIZE=false
[[ "${1:-}" == "--skip-notarize" ]] && SKIP_NOTARIZE=true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/release"
ARCHIVE="$OUT/Caffeine.xcarchive"
EXPORT="$OUT/export"
STAGING="$OUT/dmg"

cd "$ROOT"
rm -rf "$OUT"
mkdir -p "$OUT"

VERSION="$(xcodebuild -project Caffeine.xcodeproj -target Caffeine -configuration Release \
  -showBuildSettings 2>/dev/null | awk '/ MARKETING_VERSION =/ { print $3 }')"
DMG="$OUT/Caffeine-$VERSION.dmg"
echo "==> Building Caffeine $VERSION"

echo "==> Running tests"
xcodebuild test -project Caffeine.xcodeproj -scheme Caffeine -destination 'platform=macOS' -quiet

echo "==> Archiving"
xcodebuild archive -project Caffeine.xcodeproj -scheme Caffeine -configuration Release \
  -archivePath "$ARCHIVE" -quiet

if $SKIP_NOTARIZE; then
  echo "==> Skipping Developer ID export (test build)"
  mkdir -p "$EXPORT"
  cp -R "$ARCHIVE/Products/Applications/Caffeine.app" "$EXPORT/"
else
  echo "==> Exporting with Developer ID"
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
    -exportOptionsPlist scripts/ExportOptions.plist -quiet
fi

echo "==> Creating disk image"
mkdir -p "$STAGING"
cp -R "$EXPORT/Caffeine.app" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Caffeine" -srcfolder "$STAGING" -ov -format UDZO "$DMG" -quiet
rm -rf "$STAGING"

if $SKIP_NOTARIZE; then
  echo "==> Done (not notarised, will only open on this Mac): $DMG"
  exit 0
fi

echo "==> Signing disk image"
IDENTITY="$(codesign -dvv "$EXPORT/Caffeine.app" 2>&1 | awk -F= '/^Authority=Developer ID Application/ { print $2; exit }')"
[[ -n "$IDENTITY" ]] || { echo "Export wasn't signed with Developer ID" >&2; exit 1; }
codesign --sign "$IDENTITY" --timestamp "$DMG"

echo "==> Notarising (usually a few minutes)"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait

echo "==> Stapling"
xcrun stapler staple "$DMG"

echo "==> Verifying"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

echo "==> Done: $DMG"
echo "    Attach it to a release with: gh release create v$VERSION \"$DMG\""
