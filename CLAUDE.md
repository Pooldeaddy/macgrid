# CLAUDE.md — macGrid

Guía para agentes. Mantener corto y actualizado. Léelo antes de explorar el repo.
Tareas abiertas / lo que falta para producción: [`PENDIENTES.md`](PENDIENTES.md).

## Qué es
Utilidad macOS de **barra de menús** (Swift + AppKit, sin dependencias) para redimensionar
ventanas con una **rejilla** + **snap a bordes** (Aero). **Gratuita** desde la 1.3.0: sin
licencias, sin web y sin servidor propio; se distribuye y actualiza por GitHub Releases.

## Comandos (usar exactamente así)
- **Compilar/chequear errores (rápido):** `DEVELOPER_DIR=/Library/Developer/CommandLineTools swift build -c debug`
- **Construir el .app:** `./build.sh release` → `dist/macGrid.app` (firma ad-hoc, **solo arch nativa**)
- **Construir universal (Intel + Apple Silicon):** `./build.sh release universal` (necesita Xcode).
  Un `.app` solo-arm64 da **"no compatible"** en Macs Intel: para repartir, siempre universal.
- **Relanzar para probar:** `pkill -x macGrid; open dist/macGrid.app`
- **Regenerar icono:** `./tools/make-icon.sh` (edita `tools/GenerateIcon.swift`)
- **Release firmado/notarizado:** `./release.sh` (requiere Developer ID + Xcode)
- **Publicar versión:** `./tools/publish-release.sh "notas"` → firma, notariza y crea la release
  de GitHub con el DMG y `update.json`. Necesita `NOTARY_PROFILE` y `gh` con sesión iniciada.
  Proceso completo (subir versión, publicar, comprobar): [`UPDATE_RELEASE.md`](UPDATE_RELEASE.md).
  **Regla de oro:** la versión del bundle y la de `update.json` deben coincidir, o la app
  avisará de una actualización que nunca podrá instalar. El script lo garantiza.

## Entorno / gotchas
- Hay **Xcode completo con licencia aceptada**, pero para builds normales usa `DEVELOPER_DIR=CLT`
  (build.sh ya lo hace) para no depender de la licencia. El **build universal**
  (`./build.sh release universal`) SÍ necesita Xcode y no usa el atajo de CLT.
- **Firma ad-hoc** cambia cada build → macOS puede **re-pedir permiso de Accesibilidad** tras reconstruir.
- App **LSUIElement** (sin icono en Dock). Necesita **permiso de Accesibilidad** (AXUIElement) para mover ventanas.
- **Bundle ID** = `es.codingvibe.macGrid` (era `com.mosaico.macGrid` hasta la 1.1.1). Es la clave
  del dominio de UserDefaults, del label del LaunchAgent y de la identidad TCC: **no cambiarlo**
  sin una migración. `Settings/LegacyMigration.swift` arrastra los ajustes del dominio
  antiguo y borra los datos de las versiones de pago, ≤ 1.2.1 (`license.*`, `trial.json`). Se
  ejecuta desde `main.swift`, antes de que nada lea preferencias.
- Swift tools 5.9, **language mode v5**. No usar API de PackageDescription 6.

## Arquitectura (no re-explorar)
```
Sources/macGrid/
  main.swift, AppDelegate.swift   Bootstrap, permiso, avisos de actualización
  Settings/                       Settings (UserDefaults) + NSColor+Hex + LegacyMigration
  Model/                          CoordinateSpace (Cocoa↔Quartz), GridGeometry (celdas)
  Overlay/                        Ventanas overlay por pantalla + dibujo de la rejilla
  Accessibility/                  AXUIElement: ventana bajo cursor/enfocada, setFrame coalesced (off-main)
  Input/                          MouseTapController (CGEventTap), HotkeyManager (Carbon)
  Session/                        GridSessionController: orquesta gestos, snap y live-resize
  Snap/                           SnapZone + SnapPreviewController (arrastre a bordes)
  MenuBar/                        StatusItem, SettingsWindow, KeyRecorder
  Updating/                       UpdateManager (update.json de GitHub) + UpdateInstaller
                                  (descarga, verifica sha256+firma, swap atómico) + progreso
  Autostart/                      LoginItem (SMAppService en 13+, LaunchAgent per-user en 11–12)
tools/                            Icono, check-taps.sh y publish-release.sh (publicar)
```

## Event tap — seguridad (CRÍTICO)
La app instala un `CGEventTap` **activo** (`.defaultTap`) en el camino de entrada de **todo el
sistema**. Un fallo aquí deja al usuario sin ratón ni teclado. Reglas:
- **`stop()` DEBE invalidar el `CFMachPort`** (`CFMachPortInvalidate`), no solo quitar el run
  loop source. Si no, el puerto sigue registrado en el servidor de ventanas sin nadie que lo
  atienda y **cada evento se bloquea** hasta agotar su timeout: congelación total de la entrada.
- **Nunca llamar a `AXIsProcessTrusted()` (ni a nada que haga IPC) dentro del callback**: es una
  llamada a tccd que puede tardar. El estado de confianza va cacheado (`setTrusted`), empujado
  desde el monitor de permisos.
- **Watchdog**: si un callback tarda > 0,3 s dos veces seguidas, el tap se **auto-expulsa**
  (`eject`): desactiva síncronamente y desmonta en main. Preferimos perder los gestos a degradar
  la entrada de todo el sistema.
  Tras 30 s, el monitor de permisos lo vuelve a arrancar (`session.isRunning`).
- Si el tap se interrumpe o se desmonta, `tapInterrupted()` **cierra la sesión**: puede haberse
  perdido un evento de soltar botón y la rejilla se quedaría en pantalla.
- Al revocar el permiso en caliente hay que salir del camino **ya**, sin esperar al siguiente
  evento: `syncPermissionState` empuja `setTrusted(false)`.
- `applicationWillTerminate` desmonta el tap: no dejar puertos huérfanos al salir.
- **Superficie mínima**: el tap de ratón está siempre; el de **teclado se crea solo mientras hay
  una sesión de rejilla en pantalla** (para capturar ⎋) y se desmonta al cerrarla. En reposo
  macGrid no ve ni una pulsación. Enganchado en el `didSet` de `mode` (GridSessionController).
  Comprobarlo en vivo: `./tools/check-taps.sh` (con la app corriendo y permiso concedido).

## Coordenadas (crítico)
**Cocoa** = origen abajo-izquierda (NSScreen/NSWindow). **Quartz/AX** = origen arriba-izquierda
(CGEvent, AXUIElement). Conversión centralizada en `Model/CoordinateSpace.swift`. Se dibuja en
coords locales del overlay; las ventanas se posicionan en Quartz.

## Interacción (resumen)
- Gestos ratón: **izq + ⌥** o **mantener izq + tocar der** (der re-ancla). Solo el izq confirma.
- Snap: arrastrar barra de título a borde/esquina → mitades/cuartos/maximizar/centrar.
- `liveResize` (ajuste) aplica en vivo (coalesced, off-main) o solo al soltar.

## Versión mínima de macOS
- Objetivo: **macOS 11 (Big Sur)**. Declarado en `Package.swift` (`.macOS(.v11)`) e
  `Info.plist` (`LSMinimumSystemVersion` = 11.0). Solo una API obligaba a 13 y tiene
  fallback: `LoginItem` usa `SMAppService` en 13+ y un **LaunchAgent per-user**
  (`~/Library/LaunchAgents`) en 11–12.

## Actualizaciones
- `Updating/UpdateManager.swift` lee `update.json` de la última release
  (`github.com/Pooldeaddy/macgrid/releases/latest/download/update.json`), compara versión y
  `minSystem` y avisa. Throttle 24 h + comprobación manual desde el menú; "omitir versión"
  persistente. Payload: `{product,version,minSystem,url,sha256,notes?,filename?}`.
- El repo tiene que ser **público**: los assets de uno privado exigen sesión y la app daría error.
- `Updating/UpdateInstaller.swift` descarga el DMG, comprueba el `sha256`, lo monta, copia la app
  con `ditto`, **verifica identificador, Team ID y versión** y solo entonces hace el swap atómico
  (`replaceItemAt`); luego ofrece reiniciar. Cualquier fallo cae a la descarga manual.
  Requiere que el bundle sea escribible y que la app corra **firmada con Developer ID**
  (si no, `canInstallInPlace` es false y se ofrece la descarga manual).
- El feed **no va firmado**: la garantía de origen es la firma Developer ID. No relajar esa
  comprobación.
- **Permiso de Accesibilidad y actualizaciones**: TCC ata el permiso al *designated requirement*.
  Con Developer ID es `identifier + team`, **estable entre versiones**, así que el permiso
  sobrevive a la actualización. Con firma ad-hoc el requirement es el **cdhash** del binario, que
  cambia en cada build: de ahí que antes hubiera que quitar y volver a añadir la app a mano.

## Idiomas (i18n)
- App **localizada** en: es (base), en, fr, de, zh-Hans, ja, ar. Sigue el idioma del sistema
  automáticamente (sin selector en la app).
- Cadenas en `Resources/<lang>.lproj/Localizable.strings`. `Info.plist` declara `CFBundleLocalizations`.
- En código usa los helpers de `Sources/macGrid/Localization.swift`: `L("clave")` y
  `Lf("clave", args…)` (formato con `%@`/`%d`).
  **Nunca** dejes texto de UI hardcodeado: añade la clave a los 7 `.strings`.
- `build.sh` copia los `*.lproj` al bundle. `swift build` los ignora (están fuera de `Sources/`);
  al correr el binario pelado sin bundle verás las claves crudas — usa siempre `dist/macGrid.app`.

## Convenciones
- UI **localizada** vía `L()` (ver i18n); comentarios de código concisos en inglés (como el existente).
- Commits: mensaje claro en español + línea `Co-Authored-By: Claude ...`.
- Nunca commitear: `dist/`, `.build/`, claves privadas.

## Economía de tokens
- Para "¿compila?" usa `swift build -c debug` (rápido). No lances `./build.sh` ni relances la app salvo que vayas a **probar comportamiento** real.
- No re-leas archivos recién editados (Edit ya valida). No re-explores la arquitectura: está aquí.
- Tras cambios de **tooling/docs**, no reconstruyas la app.
