# macGrid

Un gestor de ventanas para macOS inspirado en [WindowGrid](http://windowgrid.net/): dibuja
una rejilla de fondo y te deja **redimensionar y recolocar** cualquier ventana "pintando"
un rectángulo sobre las celdas.

App de barra de menús (sin icono en el Dock), escrita en **Swift + AppKit** nativo, sin
dependencias externas. Usa la **Accessibility API** para mover ventanas de otras apps
(igual que Rectangle o Magnet).

## Cómo funciona

Dos formas de invocar la rejilla — ambas activas a la vez:

### 1. Gesto de ratón (estilo WindowGrid)
1. Sitúa el cursor sobre la ventana que quieras colocar.
2. Mantén **⌥ + botón derecho** y arrastra: aparece la rejilla.
3. Arrastra de una celda a otra para definir el rectángulo (esquina inicial → esquina final).
4. Suelta: la ventana ocupa exactamente ese rango de celdas.

> El modificador (⌥ por defecto) evita pisar el menú contextual normal del botón derecho.
> Puedes cambiar el botón (derecho/central) y los modificadores en Ajustes; si quitas todos
> los modificadores tendrás el comportamiento puro de WindowGrid (pero el clic derecho
> normal dejará de mostrar el menú contextual).

### 2. Atajo de teclado
1. Pulsa **⌃⌥⌘G** (configurable): la rejilla aparece para la ventana activa.
2. Pinta el rectángulo con el **botón izquierdo** del ratón.
3. Suelta para aplicar. **Esc** cancela.

## Ajustes

Desde el icono de la barra de menús → **Ajustes…**:

- **Rejilla**: columnas, filas, separación entre ventanas (gutter), margen exterior.
- **Apariencia**: opacidad de fondo, color de línea, degradado inicio/fin, color de
  selección, números de celda, excluir barra de menús y Dock.
- **Activación con ratón**: activar/desactivar, botón, modificadores.
- **Atajo de teclado**: activar/desactivar, grabar combinación.
- **Sistema**: arrancar al iniciar sesión.

Presets rápidos de rejilla (4×3 … 16×10) directamente en el menú de la barra.

## Permiso de Accesibilidad

macGrid necesita **Ajustes del Sistema › Privacidad y seguridad › Accesibilidad** para
mover ventanas de otras apps. La primera vez lo pedirá automáticamente y empezará a
funcionar en cuanto lo concedas (sin reiniciar).

## Compilar y ejecutar

Requiere Swift 5.9+ (Command Line Tools de Xcode bastan).

```bash
./build.sh release          # compila y genera dist/macGrid.app (firmado ad-hoc)
open dist/macGrid.app       # arranca (aparece en la barra de menús)
```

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
  Autostart/                    Arranque al inicio (SMAppService)
```

**Sistemas de coordenadas**: macOS mezcla Cocoa (origen abajo-izquierda) y Quartz/AX
(origen arriba-izquierda). `Model/CoordinateSpace.swift` centraliza las conversiones; el
dibujado se hace en coordenadas locales de cada overlay y la manipulación de ventanas en
coordenadas Quartz.

## Estado

Versión 0.1.0 — funcional. Ideas para siguientes iteraciones: presets de disposición por
teclado (mitades/tercios), historial de deshacer, temas guardables, ajuste fino al soltar.
