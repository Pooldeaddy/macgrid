#!/bin/bash
# Builds macGrid signed + notarized and publishes it as a GitHub release, which
# is where people download it and where installed copies look for updates.
#
# Every release carries two assets:
#   macGrid-<version>.dmg   what people download
#   update.json             what the app reads (UpdateManager.feedURL)
#
# The version and the minimum macOS are read from the built bundle, so they can
# never drift from what actually shipped.
#
# USAGE
#   export NOTARY_PROFILE=macGrid-notary
#   ./tools/publish-release.sh "Notas de la versión"
#
# NEEDS
#   - A Developer ID Application certificate in the keychain (auto-detected;
#     set DEV_ID_APP if you have more than one) and the notary profile.
#   - GitHub CLI, logged in: gh auth login
#   - Everything committed and pushed: the tag is created on the current commit.
set -euo pipefail

REPO="Pooldeaddy/macgrid"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/macGrid.app"
NOTES="${1:?Uso: publish-release.sh \"Notas de la versión\"}"
: "${NOTARY_PROFILE:?Define NOTARY_PROFILE (p. ej. macGrid-notary)}"
cd "$ROOT"

fail() { echo "❌ $1" >&2; exit 1; }

# ── 1. Check everything that could fail before spending time building ────────
echo "▶ 1/4  Comprobaciones"
if [ -z "${DEV_ID_APP:-}" ]; then
    DEV_ID_APP="$(security find-identity -v -p codesigning 2>/dev/null \
        | grep "Developer ID Application" | head -1 | sed -E 's/.*"(.*)"/\1/' || true)"
fi
[ -n "$DEV_ID_APP" ] || fail "No hay certificado Developer ID Application en el llavero."
command -v gh >/dev/null || fail "Falta GitHub CLI (https://cli.github.com)."
gh auth status >/dev/null 2>&1 || fail "GitHub CLI sin sesión: ejecuta 'gh auth login'."
[ -z "$(git status --porcelain)" ] || fail "Hay cambios sin commitear."
COMMIT="$(git rev-parse HEAD)"
git fetch -q origin main
git merge-base --is-ancestor "$COMMIT" origin/main || fail "El commit actual no está en origin/main: haz push."
# Assets of a private repo need a login: neither people nor the app could download them.
[ "$(gh repo view "$REPO" --json visibility -q .visibility)" = "PUBLIC" ] \
    || fail "El repositorio $REPO no es público: nadie podría descargar la release."
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
TAG="v$VERSION"
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    fail "La release $TAG ya existe: sube la versión en Resources/Info.plist."
fi
echo "   $TAG · $DEV_ID_APP"

# ── 2. Build, sign, notarize ─────────────────────────────────────────────────
echo "▶ 2/4  Build universal + firma + notarización"
DEV_ID_APP="$DEV_ID_APP" NOTARY_PROFILE="$NOTARY_PROFILE" "$ROOT/release.sh"

ARCHS="$(lipo -archs "$APP/Contents/MacOS/macGrid")"
case "$ARCHS" in
    *arm64*x86_64*|*x86_64*arm64*) ;;
    *) fail "El binario no es universal (archs: $ARCHS)" ;;
esac
xcrun stapler validate "$ROOT/dist/macGrid.dmg" >/dev/null 2>&1 \
    || fail "El DMG no tiene grapado el ticket de notarización."

# ── 3. Assets ────────────────────────────────────────────────────────────────
echo "▶ 3/4  DMG + update.json"
BUILT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
[ "$BUILT" = "$VERSION" ] || fail "El bundle dice $BUILT y se esperaba $VERSION."
MIN_SYSTEM="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
DMG="$ROOT/dist/macGrid-$VERSION.dmg"
FEED="$ROOT/dist/update.json"
cp "$ROOT/dist/macGrid.dmg" "$DMG"
SHA="$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
python3 - "$FEED" "$VERSION" "$MIN_SYSTEM" "$SHA" "$NOTES" \
    "https://github.com/$REPO/releases/download/$TAG/macGrid-$VERSION.dmg" <<'PY'
import json, sys
out, version, min_system, sha, notes, url = sys.argv[1:]
with open(out, "w", encoding="utf-8") as f:
    json.dump({"product": "macGrid", "version": version, "minSystem": min_system,
               "url": url, "sha256": sha, "notes": notes,
               "filename": f"macGrid-{version}.dmg"}, f, ensure_ascii=False, indent=2)
PY
echo "   $(du -h "$DMG" | cut -f1 | tr -d ' ')  sha256 $SHA"

# ── 4. Publish ───────────────────────────────────────────────────────────────
echo "▶ 4/4  Publicar $TAG en GitHub"
gh release create "$TAG" "$DMG" "$FEED" --repo "$REPO" --target "$COMMIT" \
    --title "macGrid $VERSION" --notes "$NOTES"

echo "✅ Publicada: https://github.com/$REPO/releases/tag/$TAG"
