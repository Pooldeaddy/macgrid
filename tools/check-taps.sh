#!/bin/bash
# Shows which event taps macGrid currently has installed, and whether the
# keyboard is among them. Idle it must be mouse-only; the keyboard tap should
# appear only while a grid session is on screen.
#
# Usage: ./tools/check-taps.sh      (macGrid must be running AND have the
#                                    Accessibility permission granted)
set -euo pipefail
PID="$(pgrep -x macGrid | head -1 || true)"
[ -n "$PID" ] || { echo "macGrid no está en ejecución"; exit 1; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/t.swift" <<'SWIFT'
import Foundation
import CoreGraphics
let target = pid_t(CommandLine.arguments[1])!
var count: UInt32 = 0
CGGetEventTapList(0, nil, &count)
var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
CGGetEventTapList(count, &taps, &count)
let mine = taps.prefix(Int(count)).filter { $0.tappingProcess == target }
let keyDownBit: UInt64 = 1 << CGEventType.keyDown.rawValue
print("taps de macGrid: \(mine.count)")
for t in mine {
    print("  id \(t.eventTapID): keyDown=\((t.eventsOfInterest & keyDownBit) != 0 ? "SÍ" : "no") activo=\(t.enabled)")
}
if mine.isEmpty {
    print("⚠️  ninguno: la app no pudo crear el tap (¿falta el permiso de Accesibilidad?)")
} else if mine.contains(where: { ($0.eventsOfInterest & keyDownBit) != 0 }) {
    print("→ está en el camino del TECLADO (correcto SOLO si hay una rejilla en pantalla)")
} else {
    print("✅ fuera del camino del teclado (correcto en reposo)")
}
SWIFT
DEVELOPER_DIR=/Library/Developer/CommandLineTools swift "$TMP/t.swift" "$PID"
