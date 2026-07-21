#!/bin/bash
# Issues a macGrid license for a customer and prints a ready-to-send email.
# Uses the private key stored (gitignored) at tools/.license-private-key.txt.
#
# Usage: ./tools/issue-license.sh "Nombre Cliente" "email@cliente.com"
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEYFILE="$ROOT/tools/.license-private-key.txt"

[ -f "$KEYFILE" ] || { echo "❌ Falta la clave privada en $KEYFILE"; exit 1; }
NAME="${1:?Uso: issue-license.sh \"Nombre\" \"email\"}"
EMAIL="${2:?Uso: issue-license.sh \"Nombre\" \"email\"}"

LICENSE="$(swift "$ROOT/tools/GenerateLicense.swift" "$(cat "$KEYFILE")" "$NAME" "$EMAIL" 2>/dev/null)"

cat <<EOF

===================  LICENCIA EMITIDA  ===================
Cliente: $NAME <$EMAIL>

$LICENSE

------------------  EMAIL SUGERIDO  ----------------------
Asunto: Tu licencia de macGrid

Hola $NAME,

¡Gracias por comprar macGrid! Aquí tienes tu clave de licencia:

$LICENSE

Para activarla: abre macGrid en la barra de menús (icono ▦) →
"Licencia…" → pega la clave → "Activar".

Un saludo.
==========================================================
EOF
