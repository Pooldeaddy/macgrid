#!/bin/bash
# Builds macGrid and assembles a macOS .app bundle, ad-hoc signed.
set -euo pipefail

CONFIG="${1:-release}"          # release | debug
ARCHMODE="${2:-native}"         # native | universal (universal needs full Xcode)
APP_NAME="macGrid"
BUNDLE_ID="es.codingvibe.macGrid"
ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT/.build/$CONFIG"
APP="$ROOT/dist/$APP_NAME.app"

if [ "$ARCHMODE" = "universal" ]; then
    # arm64 + x86_64 in one binary, so it also runs on Intel Macs. This path
    # goes through xcbuild, so it needs full Xcode (Command Line Tools alone
    # cannot build multi-arch) with its licence accepted.
    echo "▶ swift build -c $CONFIG --arch arm64 --arch x86_64"
    swift build -c "$CONFIG" --arch arm64 --arch x86_64
    BUILD_DIR="$(swift build -c "$CONFIG" --arch arm64 --arch x86_64 --show-bin-path)"
else
    # Prefer the Command Line Tools toolchain when available and no DEVELOPER_DIR is
    # set, so the build doesn't hit the "agree to the Xcode license" gate. Override
    # by exporting DEVELOPER_DIR yourself before running this script.
    if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Library/Developer/CommandLineTools ]; then
        export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    fi
    echo "▶ swift build -c $CONFIG"
    swift build -c "$CONFIG"
fi

echo "▶ assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"

cp "$BUILD_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Copy localized resources (<lang>.lproj with Localizable.strings/.stringsdict).
# macOS reads these from the bundle; the language is chosen from user prefs.
for lproj in "$ROOT"/Resources/*.lproj; do
    [ -d "$lproj" ] && cp -R "$lproj" "$APP/Contents/Resources/"
done

# Ad-hoc code signature so the Accessibility (TCC) permission can be granted.
# NOTE: ad-hoc signatures change on each rebuild, so macOS may ask to re-grant
# Accessibility after rebuilding. For a stable identity, sign with a self-signed
# certificate instead of "-".
echo "▶ codesign (ad-hoc)"
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP"

echo "✅ Built: $APP  ($(lipo -archs "$APP/Contents/MacOS/$APP_NAME"))"
echo "   Run:  open \"$APP\"    (or: \"$APP/Contents/MacOS/$APP_NAME\" for logs)"
