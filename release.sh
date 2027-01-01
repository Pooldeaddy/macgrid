#!/bin/bash
# Builds a signed, notarized, stapled, universal macGrid.app and a DMG ready to
# distribute to any Mac (Apple Silicon + Intel).
#
# PREREQUISITES (one-time):
#   1. Apple Developer Program membership (99 USD/year).
#   2. A "Developer ID Application" certificate installed in your login keychain
#      (create it in Xcode › Settings › Accounts, or on developer.apple.com).
#   3. Full Xcode installed and its license accepted, for the universal build:
#          sudo xcodebuild -license accept
#   4. Notary credentials stored once in a keychain profile:
#          xcrun notarytool store-credentials macGrid-notary \
#              --apple-id "you@example.com" \
#              --team-id "TEAMID" \
#              --password "app-specific-password"   # appleid.apple.com › App-Specific Passwords
#
# USAGE:
#   DEV_ID_APP="Developer ID Application: Your Name (TEAMID)" \
#   NOTARY_PROFILE="macGrid-notary" \
#   ./release.sh
set -euo pipefail

APP_NAME="macGrid"
BUNDLE_ID="es.codingvibe.macGrid"
ROOT="$(cd "$(dirname "$0")" && pwd)"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/$APP_NAME.dmg"
ENTITLEMENTS="$ROOT/Resources/macGrid.entitlements"

: "${DEV_ID_APP:?Set DEV_ID_APP to your 'Developer ID Application: Name (TEAMID)' identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to the notarytool keychain profile name}"

echo "▶ 1/6  Universal build (arm64 + x86_64)"
# Requires full Xcode (swift --arch uses xcbuild). If you only have Command Line
# Tools this step fails; install Xcode and accept its licence.
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"

echo "▶ 2/6  Assemble bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# Localized resources (<lang>.lproj). Must be inside the bundle *before* signing.
for lproj in "$ROOT"/Resources/*.lproj; do
    [ -d "$lproj" ] && cp -R "$lproj" "$APP/Contents/Resources/"
done
lipo -info "$APP/Contents/MacOS/$APP_NAME"

# The entitlements file is an EMPTY dict on purpose, and must stay free of XML
# comments: codesign parses it with AMFI, whose parser is stricter than plutil
# and fails with "AMFIUnserializeXML: syntax error" on any comment.
#   - macGrid drives other apps through the Accessibility API, which is gated by
#     the TCC permission the user grants, NOT by entitlements.
#   - It must NOT be sandboxed: the App Sandbox forbids controlling other apps,
#     which is the whole point of macGrid.
# The Hardened Runtime (--options runtime) is what notarization requires.
echo "▶ 3/6  Sign with Developer ID + Hardened Runtime"
codesign --force --options runtime --timestamp \
    --entitlements "$ENTITLEMENTS" \
    --sign "$DEV_ID_APP" --identifier "$BUNDLE_ID" \
    "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "▶ 4/6  Package DMG"
rm -f "$DMG"
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"   # drag-to-install target
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"

echo "▶ 5/6  Notarize (uploads to Apple, waits for result)"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait

echo "▶ 6/6  Staple"
xcrun stapler staple "$APP"
xcrun stapler staple "$DMG"

echo "✅ Done. Verifying Gatekeeper acceptance:"
spctl --assess --type execute --verbose=4 "$APP" || true
echo "   Distribute: $DMG"
