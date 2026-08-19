# PENDIENTES — macGrid

Lo que falta para producción, centralizado. Marcas: ✅ hecho · 🟡 parcial/en curso ·
⛔ bloqueado (depende de otra cosa) · ⬜ por hacer.

Guía técnica del proyecto: [`CLAUDE.md`](CLAUDE.md). Distribución detallada: [`README.md`](README.md).

---

## 1. Firma y distribución del DMG
- ✅ **Cuenta Apple Developer + certificado.** *Developer ID Application: JOSE MANUEL MONTES
  MENDIA (39A739K44P)* instalado en el llavero. **Exporta un `.p12` de respaldo**: sin la clave
  privada no se puede volver a firmar con esa identidad.
- ✅ **Credenciales de notarización** guardadas en el perfil `macGrid-notary`.
- ✅ **1.1.1 publicada firmada y notarizada** (19-08-2026), verificada sobre el DMG descargado
  de la web: ticket grapado, cadena Developer ID → Apple Root CA, Hardened Runtime, universal.
  Publica siempre con `NOTARY_PROFILE=macGrid-notary ./tools/publish-release.sh`.
  Runbook: [`UPDATE_RELEASE.md`](UPDATE_RELEASE.md).
  - ⚠️ Los entitlements **no pueden llevar comentarios XML**: codesign los parsea con AMFI y
    falla con `AMFIUnserializeXML: syntax error`. El fichero debe quedarse en un dict vacío.
  - ⚠️ **Arquitectura:** `./build.sh release` compila **solo la arch nativa** (arm64 aquí), y un
    binario arm64 da **"no compatible"** en Macs Intel. Para repartir usa
    `./build.sh release universal` (arm64 + x86_64, necesita Xcode) o `./release.sh`.
  - `release.sh` hace la cadena completa (universal arm64+x86_64, firma con Hardened Runtime,
    DMG, notariza, staplea) y ya copia los `.lproj`. `publish-release.sh` lo invoca solo.

## 2. Seguridad del event tap
- ✅ **Arreglada la congelación de ratón y teclado al revocar Accesibilidad en caliente.** `stop()`
  no invalidaba el `CFMachPort`: el puerto seguía registrado sin nadie atendiéndolo y cada evento
  del sistema se bloqueaba hasta su timeout. Verificado: tras `stop()` el puerto queda inválido.
- ✅ Defensa en profundidad: watchdog que expulsa el tap si un callback tarda > 0,3 s dos veces,
  estado de confianza cacheado (nada de IPC dentro del callback) y desmontaje al terminar.
- ✅ **Superficie reducida**: el tap de teclado se crea solo mientras hay una sesión de rejilla
  en pantalla y se desmonta al cerrarla. En reposo macGrid no está en el camino del teclado, así
  que un fallo futuro no puede dejar al usuario sin teclado mientras la app no hace nada.
- ⬜ **Verificar en vivo** con `./tools/check-taps.sh`: en reposo debe decir "fuera del camino del
  teclado", y con una rejilla en pantalla debe aparecer el segundo tap. No se pudo comprobar aquí
  porque la app se quedó sin permiso de Accesibilidad al cambiar el bundle ID.

## 3. Autoactualización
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
- ✅ **Web desplegada**: `/api/appcast` responde 200 con el sobre firmado y `/api/download`
  sirve el DMG actual; el `sha256` anunciado coincide con el fichero servido.
- ⬜ **Decisión de clave.** Hoy el feed usa la **misma** clave pública que las licencias
  (`LicenseManager.publicKeyBase64`). Valorar una clave separada para el feed, para poder rotar
  una sin invalidar la otra (y sin dejar tirados a clientes con la pública antigua).
- ✅ **Fase 2 implementada** (`Updating/UpdateInstaller.swift`): descarga, verifica el `sha256`
  del feed firmado, comprueba que la app descargada lleva **nuestro mismo Team ID** y hace un swap
  atómico; después ofrece reiniciar. Verificado: la puerta de firma acepta la app real y rechaza
  tanto una copia ad-hoc como otro Team ID; hash y montaje del DMG comprobados.
- ⬜ **Probarla de punta a punta en vivo**: publicar una versión de prueba y actualizar desde la
  anterior. El reemplazo y el relanzado solo se pueden validar así (no se simulan).

## 4. Licencias
- ✅ Clave pública **real** embebida (`OOOG…`) y activación **online** contra
  `https://macgrid.codingvibe.es` (`apiBaseURL`, `storeURL` ya configuradas).
- 🟡 **Clave privada de firma.** `tools/.license-private-key.txt` **no está en esta máquina**
  (gitignored, nunca se commitea). Para emitir a mano con `./tools/issue-license.sh "Nombre" "email"`
  hay que tenerla aquí; en producción lo normal es firmar en el backend (la web) al confirmarse
  el pago. Generar par: `swift tools/GenerateKeys.swift`.
- ✅ **App y web comparten el mismo par Ed25519**: la firma del feed de producción valida
  contra la clave pública incrustada en la app.

## 5. Identidad de la app
- ✅ Bundle ID **`es.codingvibe.macGrid`** desde la 1.2.0 (antes `com.mosaico.macGrid`), alineado
  con el dominio del producto. `LegacyMigration` arrastra ajustes y licencia del dominio anterior;
  verificado migrando 15 claves reales, licencia incluida.
- ⚠️ El permiso de **Accesibilidad NO se puede migrar** (TCC lo ata a la identidad de la app):
  quien actualice desde 1.1.1 tiene que volver a concederlo una vez, y conviene que borre la
  entrada antigua de la lista. Debe ir en las notas de la versión.
- ⚠️ En macOS 13+ puede quedar una entrada huérfana del arranque al inicio con el ID antiguo;
  se quita desde Ajustes del Sistema › Elementos de inicio.

## 6. Versionado / release
- ✅ **1.1** publicada en la web (subida a mano, ad-hoc): multiidioma + auto-update + macOS 11
  + universal.
- ✅ **1.1.1 publicada y etiquetada `v1.1.1`**: arreglo del grabador de atajos y primera
  versión **firmada y notarizada**.
- ✅ Versión **1.2.0** en `Info.plist`: auto-instalación de actualizaciones + nuevo bundle ID.
- ✅ **1.2.0 publicada** (auto-instalación + nuevo bundle ID).
- ✅ Versión **1.2.1** en `Info.plist`: arreglo de la congelación de entrada + tap de teclado
  bajo demanda.
- ⬜ **Publicar la 1.2.1** y etiquetar `v1.2.1`.
- Recordatorio: la versión del bundle y la etiqueta de la release deben **coincidir**, o la app
  avisará de una actualización disponible permanentemente.

## 7. i18n (mantenimiento continuo)
- Al añadir **cualquier** texto de UI: añadir la clave a los **7** `.strings`
  (es, en, fr, de, zh-Hans, ja, ar) y usar `L()`/`Lf()`/`Lplural()`. Nunca hardcodear.
  Detalle en [`CLAUDE.md` › Idiomas](CLAUDE.md).

---

## Ideas / mejoras futuras (no bloqueantes)
- Presets de disposición por teclado (mitades/tercios), historial de deshacer, temas guardables,
  ajuste fino al soltar.
