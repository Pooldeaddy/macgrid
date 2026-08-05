#!/bin/bash
# Builds the universal DMG and publishes it to the web as the CURRENT release,
# which is what /api/download serves and what /api/appcast advertises to apps.
#
# The version and the minimum macOS are read from the built bundle, so they can
# never drift from what you actually shipped. The server hashes the upload
# itself; the digest printed here is only for you to eyeball.
#
# USAGE
#   ./tools/publish-release.sh                 # notes empty
#   ./tools/publish-release.sh "Notas de la versión"
#
# CREDENTIALS (admin panel user; never hardcode them)
#   export MACGRID_ADMIN_USER=tu_usuario
#   export MACGRID_ADMIN_PASS='tu_contraseña'     # omit to be prompted
#   export MACGRID_WEB=https://macgrid.codingvibe.es   # optional override
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/macGrid.app"
DMG="$ROOT/dist/macGrid.dmg"
WEB="${MACGRID_WEB:-https://macgrid.codingvibe.es}"
NOTES="${1:-}"

# ── 1. Build universal (arm64 + x86_64) so it also runs on Intel Macs ─────────
echo "▶ 1/5  Build universal"
"$ROOT/build.sh" release universal >/dev/null
ARCHS="$(lipo -archs "$APP/Contents/MacOS/macGrid")"
case "$ARCHS" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) echo "❌ El binario no es universal (archs: $ARCHS)"; exit 1 ;;
esac
echo "   archs: $ARCHS"

# ── 2. Read the metadata from the bundle itself ──────────────────────────────
PLIST="$APP/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
MIN_SYSTEM="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
echo "▶ 2/5  Versión $VERSION (macOS $MIN_SYSTEM+)"

# ── 3. Package the DMG ───────────────────────────────────────────────────────
echo "▶ 3/5  Empaquetar DMG"
rm -f "$DMG"
hdiutil create -volname "macGrid" -srcfolder "$APP" -ov -format UDZO "$DMG" >/dev/null
echo "   $(du -h "$DMG" | cut -f1)  sha256 $(shasum -a 256 "$DMG" | cut -c1-16)…"

# Warn (don't block): an unsigned build works, but users hit Gatekeeper.
if ! codesign -dv "$APP" 2>&1 | grep -q "Authority=Developer ID"; then
    echo "   ⚠️  Firma ad-hoc / sin notarizar: Gatekeeper avisará a quien lo descargue."
fi

# ── 4. Log in to the admin API ───────────────────────────────────────────────
: "${MACGRID_ADMIN_USER:?Define MACGRID_ADMIN_USER (usuario del panel admin)}"
if [ -z "${MACGRID_ADMIN_PASS:-}" ]; then
    read -rsp "Contraseña de $MACGRID_ADMIN_USER: " MACGRID_ADMIN_PASS; echo
fi
echo "▶ 4/5  Login en $WEB"
COOKIES="$(mktemp)"; trap 'rm -f "$COOKIES"' EXIT
# Build the JSON with python3 so any character in the password is escaped
# properly (and the password never appears in the process list).
LOGIN_JSON="$(MG_U="$MACGRID_ADMIN_USER" MG_P="$MACGRID_ADMIN_PASS" python3 -c \
    'import json,os;print(json.dumps({"username":os.environ["MG_U"],"password":os.environ["MG_P"]}))')"
LOGIN_CODE="$(curl -sS -o /dev/null -w '%{http_code}' -c "$COOKIES" \
    -H 'Content-Type: application/json' \
    --data-binary "$LOGIN_JSON" \
    "$WEB/api/admin/login")"
[ "$LOGIN_CODE" = "200" ] || { echo "❌ Login falló (HTTP $LOGIN_CODE)"; exit 1; }

# ── 5. Upload: becomes the current release, and the feed picks it up ─────────
echo "▶ 5/5  Subir release"
BODY="$(curl -sS -b "$COOKIES" \
    -F "version=$VERSION" \
    -F "minSystem=$MIN_SYSTEM" \
    -F "notes=$NOTES" \
    -F "file=@$DMG;type=application/x-apple-diskimage" \
    "$WEB/api/admin/releases")"

if printf '%s' "$BODY" | grep -q '"ok":true'; then
    echo "✅ Publicada $VERSION"
    echo "   Descarga: $WEB/api/download"
    echo "   Feed:     $WEB/api/appcast"
else
    echo "❌ La subida falló: $BODY"
    exit 1
fi
