#!/bin/bash
# Regenerates Resources/AppIcon.icns from tools/GenerateIcon.swift.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Library/Developer/CommandLineTools ]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

ICONSET="$ROOT/dist/AppIcon.iconset"
rm -rf "$ICONSET"
swift "$ROOT/tools/GenerateIcon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
echo "✅ Resources/AppIcon.icns updated"
