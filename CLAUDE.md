# CLAUDE.md — macGrid

Guía para agentes. Mantener corto y actualizado. Léelo antes de explorar el repo.

## Qué es
Utilidad macOS de **barra de menús** (Swift + AppKit, sin dependencias) para redimensionar
ventanas con una **rejilla** + **snap a bordes** (Aero) + **licencia** (prueba + Ed25519).
Web de ventas/licencias en repo aparte: `../macGrid-web` (Next.js + Postgres).

## Comandos (usar exactamente así)
- **Compilar/chequear errores (rápido):** `DEVELOPER_DIR=/Library/Developer/CommandLineTools swift build -c debug`
- **Construir el .app:** `./build.sh release` → `dist/macGrid.app` (firma ad-hoc)
- **Relanzar para probar:** `pkill -x macGrid; open dist/macGrid.app`
- **Regenerar icono:** `./tools/make-icon.sh` (edita `tools/GenerateIcon.swift`)
- **Release firmado/notarizado:** `./release.sh` (requiere Developer ID + Xcode)

## Entorno / gotchas
- Hay **Xcode completo con licencia aceptada**, pero para builds normales usa `DEVELOPER_DIR=CLT`
  (build.sh ya lo hace) para no depender de la licencia. El **build universal**
  (`swift build --arch arm64 --arch x86_64`) SÍ necesita Xcode.
- **Firma ad-hoc** cambia cada build → macOS puede **re-pedir permiso de Accesibilidad** tras reconstruir.
- App **LSUIElement** (sin icono en Dock). Necesita **permiso de Accesibilidad** (AXUIElement) para mover ventanas.
- Swift tools 5.9, **language mode v5**. No usar API de PackageDescription 6.

## Arquitectura (no re-explorar)
```
Sources/macGrid/
  main.swift, AppDelegate.swift   Bootstrap, permiso, revalida licencia al arrancar
  Settings/                       Settings (UserDefaults) + NSColor+Hex
  Model/                          CoordinateSpace (Cocoa↔Quartz), GridGeometry (celdas)
  Overlay/                        Ventanas overlay por pantalla + dibujo de la rejilla
  Accessibility/                  AXUIElement: ventana bajo cursor/enfocada, setFrame coalesced (off-main)
  Input/                          MouseTapController (CGEventTap), HotkeyManager (Carbon)
  Session/                        GridSessionController: orquesta gestos, snap y live-resize
  Snap/                           SnapZone + SnapPreviewController (arrastre a bordes)
  MenuBar/                        StatusItem, SettingsWindow, KeyRecorder
  Licensing/                      LicenseManager (trial+Ed25519+online), DeviceIdentity, LicenseWindow
  Updating/                       UpdateManager: feed firmado Ed25519 + aviso de nueva versión
  Autostart/                      LoginItem (SMAppService en 13+, LaunchAgent per-user en 11–12)
tools/                            Generadores de icono y de licencias
```

## Coordenadas (crítico)
**Cocoa** = origen abajo-izquierda (NSScreen/NSWindow). **Quartz/AX** = origen arriba-izquierda
(CGEvent, AXUIElement). Conversión centralizada en `Model/CoordinateSpace.swift`. Se dibuja en
coords locales del overlay; las ventanas se posicionan en Quartz.

## Interacción (resumen)
- Gestos ratón: **izq + ⌥** o **mantener izq + tocar der** (der re-ancla). Solo el izq confirma.
- Snap: arrastrar barra de título a borde/esquina → mitades/cuartos/maximizar/centrar.
- `liveResize` (ajuste) aplica en vivo (coalesced, off-main) o solo al soltar.

## Licencia — PENDIENTES de producción
- Prueba 14 días + claves **Ed25519 offline**; activación **online** opcional (límite dispositivos + revocación) contra la web.
- En `Licensing/LicenseManager.swift` sustituir: `publicKeyBase64` (tu clave pública real),
  `apiBaseURL` y `storeURL`. Mientras `apiBaseURL` contenga `TU-`, la app va en **modo offline**.
- Emitir a mano: `./tools/issue-license.sh "Nombre" "email"`. Generar par: `swift tools/GenerateKeys.swift`.
  La privada vive en `tools/.license-private-key.txt` (**gitignored, NUNCA commitear**).

## Versión mínima de macOS
- Objetivo: **macOS 11 (Big Sur)**. Declarado en `Package.swift` (`.macOS(.v11)`) e
  `Info.plist` (`LSMinimumSystemVersion` = 11.0). Solo dos APIs obligaban a 13/12 y tienen
  fallback: `LoginItem` usa `SMAppService` en 13+ y un **LaunchAgent per-user**
  (`~/Library/LaunchAgents`) en 11–12; `DeviceIdentity` usa `kIOMainPortDefault` (12+) con
  fallback a `kIOMasterPortDefault` en 11. El resto (CryptoKit/Ed25519, event tap, SF Symbols)
  ya era compatible con 11.

## Actualizaciones — PENDIENTES de producción
- `Updating/UpdateManager.swift`: descarga un **feed firmado** (mismo sobre Ed25519 que las
  licencias: `base64url(json).base64url(firma)`, verificado con `LicenseManager.publicKeyBase64`),
  compara versión y `minSystem`, y **avisa** de nueva versión (descarga manual del DMG). Throttle
  24 h + comprobación manual desde el menú; "omitir versión" persistente.
- Sustituir `UpdateManager.feedURL` (mientras contenga `TU-`, va desactivado, igual que la licencia).
  Payload a firmar en la web: `{product,version,build,minSystem,url,sha256,notes?}`.
- **Fase 2 (pendiente):** descarga automática + verificación `sha256` + auto-reemplazo + relanzado.
  Requiere build **firmada con Developer ID y notarizada** (Gatekeeper bloquea reemplazar una app
  ad-hoc en marcha). No implementar hasta tener esa firma.

## Web (repo aparte `../macGrid-web`)
Next.js + Postgres. Firma claves compatibles 1:1 con la app. Endpoints: `/api/contact`,
`/api/validate` (activar/check), `/api/admin/*` (Basic Auth). Ver su propio README.

## Idiomas (i18n)
- App **localizada** en: es (base), en, fr, de, zh-Hans, ja, ar. Sigue el idioma del sistema
  automáticamente (sin selector en la app).
- Cadenas en `Resources/<lang>.lproj/Localizable.strings` (+ `.stringsdict` para el plural de
  "días restantes", necesario p. ej. en árabe). `Info.plist` declara `CFBundleLocalizations`.
- En código usa los helpers de `Sources/macGrid/Localization.swift`: `L("clave")`,
  `Lf("clave", args…)` (formato con `%@`/`%d`), `Lplural("clave", n)` (plural stringsdict).
  **Nunca** dejes texto de UI hardcodeado: añade la clave a los 7 `.strings`.
- `build.sh` copia los `*.lproj` al bundle. `swift build` los ignora (están fuera de `Sources/`);
  al correr el binario pelado sin bundle verás las claves crudas — usa siempre `dist/macGrid.app`.
- Razones de bloqueo de licencia: se guarda un **código** en UserDefaults y se traduce al mostrar
  (ver `LicenseManager.localizedBlockReason()`), no la cadena ya traducida.

## Convenciones
- UI **localizada** vía `L()` (ver i18n); comentarios de código concisos en inglés (como el existente).
- Commits: mensaje claro en español + línea `Co-Authored-By: Claude ...`.
- Nunca commitear: `dist/`, `.build/`, claves privadas.

## Economía de tokens
- Para "¿compila?" usa `swift build -c debug` (rápido). No lances `./build.sh` ni relances la app salvo que vayas a **probar comportamiento** real.
- No re-leas archivos recién editados (Edit ya valida). No re-explores la arquitectura: está aquí.
- Tras cambios de **tooling/docs**, no reconstruyas la app.
