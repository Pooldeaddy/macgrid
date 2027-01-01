# Publicar versiones de macGrid

Todo se ejecuta **en tu Mac** y termina en una release de GitHub con dos ficheros:

| Fichero | Para qué |
|---|---|
| `macGrid-<versión>.dmg` | Lo que descarga la gente (firmado y notarizado). |
| `update.json` | Lo que consultan las apps instaladas para saber si hay versión nueva. |

La app lee siempre `releases/latest/download/update.json`, es decir, la última release
**publicada** (los borradores y las *pre-releases* no cuentan).

> **No crees releases a mano desde la web de GitHub.** Sin `update.json`, las apps instaladas no
> podrían comprobar actualizaciones. Usa el script.

---

## Cómo se comparan las versiones

El actualizador (`UpdateManager.isNewer`) parte por puntos y compara **tramo a tramo como
números**, rellenando con ceros los que falten:

| Instalada | Publicada | ¿Avisa? | Por qué |
|---|---|---|---|
| `1.1` | `1.2` | sí | `2 > 1` en el segundo tramo |
| `1.9` | `1.10` | sí | compara `10 > 9` como números, no como texto |
| `1.1` | `1.1.1` | sí | el tramo ausente cuenta como `0` |
| `1.1` | `1.1` | no | iguales |
| `1.2` | `1.1` | no | nunca "actualiza hacia atrás" |

Usa solo dígitos y puntos: `v1.2` o `1.2-beta` **no** se comparan bien.

Además la app ignora una versión cuyo `minSystem` sea **mayor que el macOS del usuario**:
quien tenga Big Sur no verá una versión que exija Ventura (no le serviría de nada).

---

## 0. Preparación (una sola vez por Mac)

- **Xcode** completo, para compilar en universal.
- Certificado **Developer ID Application** en el llavero.
- Credenciales de notarización. La contraseña es una **específica de app** (appleid.apple.com),
  no la de tu Apple ID; el comando la pide sin mostrarla:

  ```bash
  xcrun notarytool store-credentials macGrid-notary --apple-id "tu@correo" --team-id 39A739K44P
  ```

- [GitHub CLI](https://cli.github.com) con sesión iniciada (`gh auth login`).
- El repositorio tiene que ser **público**.

## 1. Subir el número de versión

```bash
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.3.1' Resources/Info.plist
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 7' Resources/Info.plist
git commit -am "Versión 1.3.1" && git push origin main
```

- `CFBundleShortVersionString` → la versión que ve el usuario; es la que se compara.
- `CFBundleVersion` → entero que sube en cada versión publicada.

## 2. Publicar

```bash
NOTARY_PROFILE=macGrid-notary ./tools/publish-release.sh "Notas de la versión"
```

Comprueba que todo está commiteado y subido, compila universal, firma, notariza, genera
`update.json` a partir del propio bundle y crea la release con su tag (`v1.3.1`). Las notas salen
en GitHub y en el aviso de actualización de la app.

## 3. Comprobar

```bash
curl -sL https://github.com/Pooldeaddy/macgrid/releases/latest/download/update.json
```

En la app: menú ▦ › **Buscar actualizaciones…**. El aviso automático está limitado a uno cada
24 h; la opción del menú ignora ese límite y también "omitir esta versión".

## Volver atrás

La app nunca instala una versión menor. Para retirar una versión con problemas, publica otra con
número **mayor** que contenga el código bueno.

## Si algo falla

| Síntoma | Causa y arreglo |
|---|---|
| "No se pudo comprobar" en la app | La última release no tiene `update.json`, o el repositorio es privado. |
| La app no avisa nunca | El límite de 24 h; `minSystem` mayor que el macOS del equipo; u "omitir versión". |
| "No compatible" al abrir en un Mac Intel | Se compiló sin `universal`. El script lo impide. |
| "macGrid está dañado y no se puede abrir" | DMG sin notarizar (cuarentena de Gatekeeper). Publica con el script. |
