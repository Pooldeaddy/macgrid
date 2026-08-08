# macGrid

Un gestor de ventanas para macOS inspirado en [WindowGrid](http://windowgrid.net/): dibuja
una rejilla de fondo y te deja **redimensionar y recolocar** cualquier ventana "pintando"
un rectángulo sobre las celdas.

App de barra de menús (sin icono en el Dock), escrita en **Swift + AppKit** nativo, sin
dependencias externas. Usa la **Accessibility API** para mover ventanas de otras apps
(igual que Rectangle o Magnet). Requiere **macOS 11 (Big Sur) o superior**.

## Cómo funciona

Dos formas de invocar la rejilla — ambas activas a la vez:

### 1. Gestos de ratón (estilo WindowGrid)
Con el cursor **sobre la ventana** que quieras colocar, usa cualquiera de estos gestos:

- **Clic izquierdo + ⌥ Opción** (mantén ambos y arrastra), o
- **Mantén el clic izquierdo y da un toque con el derecho**: activa la rejilla. **No hace
  falta mantener pulsado el derecho**; el **izquierdo** es el que arrastra y redimensiona.

Aparece la rejilla; **arrastra** con el izquierdo de una celda a otra y verás **la ventana
redimensionándose en vivo** (con el rectángulo azul siguiendo el ratón). **Suelta el botón
izquierdo** para fijar el tamaño. **Esc** cancela y restaura la ventana.

> Con la rejilla activa, **volver a pulsar el clic derecho** reancla el **inicio** de la
> selección en la posición actual del ratón (útil para recolocar la esquina de partida).

Ambos gestos se pueden activar/desactivar por separado en Ajustes.

### 2. Atajo de teclado
1. Pulsa **⌃⌥⌘G** (configurable): la rejilla aparece para la ventana activa.
2. Pinta el rectángulo con el **botón izquierdo** del ratón (redimensión en vivo).
3. Suelta para aplicar. **Esc** cancela.

### 3. Acercar a los bordes (Aero Snap)
Arrastra una ventana **por su barra de título** hacia un borde o esquina de la pantalla:
aparece una previsualización y, al soltar, la ventana ocupa esa zona.

- **Borde superior** → pantalla completa.
- **Borde inferior** (junto al Dock) → **centrar la ventana** manteniendo su tamaño.
- **Borde izquierdo / derecho** → mitad izquierda / derecha.
- **Esquinas** → cuartos de pantalla (configurable).

El borde que centra (inferior o superior) es **intercambiable** en Ajustes; el otro borde
maximiza. Funciona en cualquier pantalla (multi-monitor). En Ajustes se puede desactivar,
ajustar la **sensibilidad de borde** (a qué distancia se activa) y activar/desactivar los cuartos.

## Ajustes

Desde el icono de la barra de menús → **Ajustes…**:

- **Rejilla**: columnas, filas (personalizables), separación entre ventanas (gutter),
  margen exterior. También hay presets rápidos y un **Tamaño personalizado…** en el menú
  de la barra (icono ▦ › Tamaño de rejilla › Personalizado…).
- **Apariencia**: opacidad de fondo, color de línea, degradado inicio/fin, color de
  selección, números de celda, excluir barra de menús y Dock.
- **Gestos de ratón**: activar/desactivar cada gesto (izq+⌥, izq+der).
- **Acercar a bordes**: activar/desactivar, sensibilidad de borde (px), esquinas → cuartos.
- **Atajo de teclado**: activar/desactivar, grabar combinación.
- **Sistema**: arrancar al iniciar sesión.

Presets rápidos de rejilla (4×3 … 16×10) directamente en el menú de la barra.

## Idiomas

macGrid está **localizada** en 7 idiomas: español, inglés, francés, alemán, chino
simplificado, japonés y árabe (con soporte RTL). **Sigue el idioma del sistema**
automáticamente; no hay selector en la app. Para forzar otro, usa Ajustes del Sistema ›
Idioma y región › (ajuste por app).

## Actualizaciones

Desde el menú de la barra → **Buscar actualizaciones…**. La app compara con un feed
firmado (Ed25519, misma clave que las licencias) y avisa si hay una versión nueva. La
descarga/instalación automática está en desarrollo (ver [`PENDIENTES.md`](PENDIENTES.md)).

Para **publicar** una versión nueva (subir el número, compilar universal y subirla a la
web), sigue el runbook: [`UPDATE_RELEASE.md`](UPDATE_RELEASE.md).

## Permiso de Accesibilidad

macGrid necesita **Ajustes del Sistema › Privacidad y seguridad › Accesibilidad** para
mover ventanas de otras apps. La primera vez lo pedirá automáticamente y empezará a
funcionar en cuanto lo concedas (sin reiniciar).

## Compilar y ejecutar

Requiere Swift 5.9+ (Command Line Tools de Xcode bastan).

```bash
./build.sh release            # compila dist/macGrid.app (ad-hoc, SOLO tu arquitectura)
./build.sh release universal  # arm64 + x86_64, para repartir (necesita Xcode completo)
open dist/macGrid.app         # arranca (aparece en la barra de menús)
```

> Un `.app` compilado solo para arm64 da **"no compatible"** en Macs Intel. Para cualquier
> cosa que vayas a repartir, usa `universal`.

Para ver logs en consola:

```bash
dist/macGrid.app/Contents/MacOS/macGrid
```

Desarrollo rápido sin empaquetar:

```bash
swift build && .build/debug/macGrid
```

> `build.sh` usa las Command Line Tools (`DEVELOPER_DIR`) para no depender de que se haya
> aceptado la licencia de Xcode. Si tienes Xcode con licencia aceptada puedes exportar tu
> propio `DEVELOPER_DIR` o borrar esa línea.

## Licencias (pago único, offline)

macGrid incluye una capa de licencia con **prueba de 14 días** y **claves perpetuas**
verificadas **sin servidor** con firma **Ed25519** (clave pública incrustada en la app).

- Durante la prueba y con licencia activa, todo funciona. Al caducar la prueba sin licencia,
  los gestos/snap se desactivan hasta activar una clave.
- Estado y activación: icono de la barra ▦ › **Licencia…** / **Comprar macGrid…**.

> **Ya configurado**: la clave pública de producción, `apiBaseURL` y `storeURL`
> (`macgrid.codingvibe.es`) están puestas en `LicenseManager`. Lo de abajo solo hace falta si
> algún día **rotas** el par de claves — y entonces habría que reemitir las licencias ya
> vendidas y actualizar la web a la vez (ver [`PENDIENTES.md`](PENDIENTES.md)).

Flujo de claves (herramientas en `tools/`):

```bash
# 1) Generar TU par de claves de producción (una vez). Guarda la privada en secreto.
swift tools/GenerateKeys.swift
#    → pega la PUBLIC_KEY_BASE64 en LicenseManager.publicKeyBase64
#    → la web usa la privada en LICENSE_PRIVATE_KEY (deben ser pareja 1:1)

# 2) Emitir una licencia (en producción esto lo hace tu servidor con el webhook de compra)
swift tools/GenerateLicense.swift "<privateKeyBase64>" "Nombre Cliente" "email@cliente.com"
#    → devuelve la clave de licencia que el cliente pega en la app
```

> La clave **privada nunca** se sube al repo (`tools/.license-private-key.txt` está en
> `.gitignore`). Lo habitual es firmar las licencias en tu backend/tienda
> (Lemon Squeezy/Paddle) al confirmarse el pago.

## Distribución (para que funcione en cualquier Mac)

El `build.sh` genera una app firmada **ad-hoc**: perfecta para desarrollo en tu propio
Mac, pero **otros Macs la bloquearán** (Gatekeeper) y solo incluye tu arquitectura.

Para repartirla a cualquier Mac (Apple Silicon **e** Intel) sin avisos hace falta:

1. **Apple Developer Program** (99 $/año) y un certificado **Developer ID Application**.
2. **Binario universal** (arm64 + x86_64) — requiere **Xcode completo** con su licencia
   aceptada (`sudo xcodebuild -license accept`); con solo las Command Line Tools no se
   puede compilar multi-arquitectura.
3. **Firmar** con Hardened Runtime, **notarizar** (Apple analiza la app) y **staplear** el
   ticket.

Todo eso está automatizado en [`release.sh`](release.sh). Preparación única:

```bash
# credenciales de notarización (una sola vez)
xcrun notarytool store-credentials macGrid-notary \
    --apple-id "tu@correo.com" --team-id "TEAMID" \
    --password "clave-específica-de-app"

# generar el DMG firmado + notarizado + stapleado
DEV_ID_APP="Developer ID Application: Tu Nombre (TEAMID)" \
NOTARY_PROFILE="macGrid-notary" \
./release.sh
```

> La **Mac App Store no es una opción** para esta app: el sandbox prohíbe controlar
> ventanas de otras aplicaciones, que es justo lo que hace macGrid. La vía correcta es
> **Developer ID + notarización** (distribución directa, p. ej. un DMG en tu web/GitHub).

### Nota sobre la firma y el permiso

El script firma la app en modo *ad-hoc* (`codesign --sign -`). Cada recompilación cambia la
firma, así que macOS puede volver a pedir el permiso de Accesibilidad tras reconstruir. Para
una identidad estable durante el desarrollo, firma con un certificado autofirmado en lugar
de `-`.

## Arquitectura

```
Sources/macGrid/
  main.swift                    Bootstrap NSApplication (.accessory)
  AppDelegate.swift             Arranque, permiso, observador de ajustes
  Settings/                     Preferencias (UserDefaults) + color hex
  Model/                        Conversión de coordenadas y matemáticas de rejilla
  Overlay/                      Ventanas overlay por pantalla y dibujado
  Accessibility/                AXUIElement: localizar y redimensionar ventanas
  Input/                        CGEventTap (ratón) + Carbon hotkey (teclado)
  Session/                      GridSessionController: orquesta ambos modos
  MenuBar/                      Barra de menús, ventana de Ajustes, grabador de atajo
  Licensing/                    Prueba + claves Ed25519 (offline) + activación online
  Updating/                     Comprobación de nuevas versiones (feed firmado)
  Autostart/                    Arranque al inicio (SMAppService 13+, LaunchAgent 11–12)
  Localization.swift            Helpers L()/Lf()/Lplural(); cadenas en Resources/*.lproj
```

Cadenas de UI localizadas en `Resources/<idioma>.lproj/Localizable.strings` (+ `.stringsdict`
para plurales). `build.sh`/`release.sh` copian los `.lproj` al bundle.

**Sistemas de coordenadas**: macOS mezcla Cocoa (origen abajo-izquierda) y Quartz/AX
(origen arriba-izquierda). `Model/CoordinateSpace.swift` centraliza las conversiones; el
dibujado se hace en coordenadas locales de cada overlay y la manipulación de ventanas en
coordenadas Quartz.

## Estado

Versión **1.1** — funcional. Incluye licencia (prueba + Ed25519 + activación online),
**7 idiomas**, soporte de **macOS 11 (Big Sur)+**, builds **universales** (Apple Silicon e
Intel) y **comprobación de actualizaciones** (avisa; la auto-instalación está en desarrollo).

Publicar una versión: [`UPDATE_RELEASE.md`](UPDATE_RELEASE.md). Tareas abiertas y pasos de
producción: [`PENDIENTES.md`](PENDIENTES.md).

Ideas para siguientes iteraciones: presets de disposición por teclado (mitades/tercios),
historial de deshacer, temas guardables, ajuste fino al soltar.
