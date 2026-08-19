# PENDIENTES — macGrid

Lo que falta para producción, centralizado. Marcas: ✅ hecho · 🟡 parcial/en curso ·
⛔ bloqueado (depende de otra cosa) · ⬜ por hacer.

Guía técnica del proyecto: [`CLAUDE.md`](CLAUDE.md). Distribución detallada: [`README.md`](README.md).

---

## 1. Firma y distribución del DMG
- ✅ **Cuenta Apple Developer + certificado.** *Developer ID Application: JOSE MANUEL MONTES
  MENDIA (39A739K44P)* instalado en el llavero. **Exporta un `.p12` de respaldo**: sin la clave
  privada no se puede volver a firmar con esa identidad.
- 🟡 **Credenciales de notarización** (una vez, no se pueden automatizar desde aquí):
  `xcrun notarytool store-credentials macGrid-notary --apple-id "tu@correo" --team-id "39A739K44P"`
  (usa una **contraseña específica de app** de appleid.apple.com).
- ⬜ **Publicar la 1.1 firmada y notarizada:** con `NOTARY_PROFILE=macGrid-notary`,
  `./tools/publish-release.sh` ya delega en `release.sh` y verifica el ticket antes de subir.
  Runbook: [`UPDATE_RELEASE.md`](UPDATE_RELEASE.md).
  - Hasta entonces el DMG sale **ad-hoc** → Gatekeeper avisa en otros Macs (workaround manual:
    `xattr -dr com.apple.quarantine /ruta/macGrid.app`). Sirve para pruebas, no para vender.
  - ⚠️ **Arquitectura:** `./build.sh release` compila **solo la arch nativa** (arm64 aquí), y un
    binario arm64 da **"no compatible"** en Macs Intel. Para repartir usa
    `./build.sh release universal` (arm64 + x86_64, necesita Xcode) o `./release.sh`.
  - `release.sh` hace la cadena completa (universal arm64+x86_64, firma con Hardened Runtime,
    DMG, notariza, staplea) y ya copia los `.lproj`. `publish-release.sh` lo invoca solo.

## 2. Autoactualización
- ✅ **Fase 1 (comprobar + avisar).** `Updating/UpdateManager.swift` descarga un feed firmado
  Ed25519, compara versión y `minSystem`, avisa de nueva versión y abre el DMG para instalación
  manual. Menú "Buscar actualizaciones…" + chequeo silencioso al arrancar (throttle 24 h) +
  "omitir esta versión" persistente.
- ✅ **Feed activo.** `UpdateManager.feedURL` = `apiBaseURL + "/api/appcast"`.
- ✅ **Endpoint en la web** (`../macGrid-web`): `/api/appcast` firma la release actual con el
  mismo sobre Ed25519 que las licencias. `sha256` calculado en el servidor; `min_system` leído
  del bundle al publicar. Contrato verificado extremo a extremo (firma, decodificación,
  comparación de versiones y rechazo de payload manipulado).
- ✅ **Publicación:** `./tools/publish-release.sh "notas"` compila universal, empaqueta y sube.
- ⬜ **Desplegar la web** con estos cambios: `git pull && npm ci && npm run db:init && npm run build`
  y reiniciar. **`db:init` es imprescindible** (crea `releases.sha256` y `releases.min_system`).
- ⬜ **Decisión de clave.** Hoy el feed usa la **misma** clave pública que las licencias
  (`LicenseManager.publicKeyBase64`). Valorar una clave separada para el feed, para poder rotar
  una sin invalidar la otra (y sin dejar tirados a clientes con la pública antigua).
- ⬜ **Fase 2 (descarga + verificar `sha256` + auto-reemplazo + relanzado).** Ya **desbloqueada**:
  con Developer ID + notarización, una build firmada sí puede reemplazarse en marcha. Implementar
  cuando la 1.1 firmada esté publicada y verificada.

## 3. Licencias
- ✅ Clave pública **real** embebida (`OOOG…`) y activación **online** contra
  `https://macgrid.codingvibe.es` (`apiBaseURL`, `storeURL` ya configuradas).
- 🟡 **Clave privada de firma.** `tools/.license-private-key.txt` **no está en esta máquina**
  (gitignored, nunca se commitea). Para emitir a mano con `./tools/issue-license.sh "Nombre" "email"`
  hay que tenerla aquí; en producción lo normal es firmar en el backend (la web) al confirmarse
  el pago. Generar par: `swift tools/GenerateKeys.swift`.
- ⬜ Confirmar que **app y web comparten el mismo par Ed25519** (1:1) para que las licencias
  validen en ambos lados.

## 4. Versionado / release
- ✅ **1.1** publicada en la web (subida a mano, ad-hoc): multiidioma + auto-update + macOS 11
  + universal.
- ✅ Versión **1.1.1** en `Info.plist`: añade el arreglo del grabador de atajos y será la
  primera **firmada y notarizada**.
- ⬜ **Publicar la 1.1.1** y crear el tag `v1.1.1`. Runbook: [`UPDATE_RELEASE.md`](UPDATE_RELEASE.md).
- Recordatorio: la versión del bundle y la etiqueta de la release deben **coincidir**, o la app
  avisará de una actualización disponible permanentemente.

## 5. i18n (mantenimiento continuo)
- Al añadir **cualquier** texto de UI: añadir la clave a los **7** `.strings`
  (es, en, fr, de, zh-Hans, ja, ar) y usar `L()`/`Lf()`/`Lplural()`. Nunca hardcodear.
  Detalle en [`CLAUDE.md` › Idiomas](CLAUDE.md).

---

## Ideas / mejoras futuras (no bloqueantes)
- Presets de disposición por teclado (mitades/tercios), historial de deshacer, temas guardables,
  ajuste fino al soltar.
