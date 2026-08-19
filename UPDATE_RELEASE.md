# Actualizar y publicar versiones de macGrid

Proceso completo para sacar una versión nueva y que llegue a los usuarios instalados.
Todo se ejecuta **en tu Mac** (hace falta el código y Xcode); lo único que viaja al
servidor es el DMG ya compilado, por HTTPS.

```
Tu Mac                                     Servidor (macgrid.codingvibe.es)
──────────────────────                     ────────────────────────────────
1. subir versión (Info.plist)
2. compilar universal
3. empaquetar DMG          ── HTTPS ──▶    /api/admin/login     (autentica)
                           ── HTTPS ──▶    /api/admin/releases  (guarda y marca actual)
                                            │
   app instalada  ◀── feed firmado ────────┤ /api/appcast   (anuncia la versión)
                  ◀── DMG ────────────────-┘ /api/download  (sirve el fichero)
```

> ## ⚠️ Regla de oro
> La versión del **bundle** (`CFBundleShortVersionString` en `Resources/Info.plist`) y la
> etiqueta con la que se publica la release en la web **tienen que ser idénticas**.
>
> Si la web anuncia una versión mayor que la que declara el binario, cada usuario —incluido
> quien acabe de instalar ese mismo DMG— vería el aviso *"hay una nueva versión"* **para
> siempre**, porque la app se compara consigo misma y siempre pierde.
>
> Con `publish-release.sh` esto no puede pasar: la versión se lee del propio bundle.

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

## 1. Subir el número de versión

```bash
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.2' Resources/Info.plist
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 3' Resources/Info.plist
```

- `CFBundleShortVersionString` → la versión que ve el usuario (`1.2`); es la que se compara.
- `CFBundleVersion` → entero que sube en cada build publicada.

Commitea antes de publicar, para que el tag y el binario cuadren:

```bash
git commit -am "Versión 1.2" && git push origin main
```

## 2. Publicar

### Opción A — script (recomendado)

```bash
cd /Users/JoseManuel/DEV/GitHub/macgrid-app
export MACGRID_ADMIN_USER=tu_usuario          # el del panel /admin
export NOTARY_PROFILE=macGrid-notary          # publica firmado + notarizado
./tools/publish-release.sh "Notas de la versión"
```

Pide la contraseña por consola (no queda en el historial). Hace, en orden: compila
**universal** (arm64 + x86_64, y aborta si no lo consigue) → **firma y notariza** → lee
versión y macOS mínimo del bundle → comprueba el ticket → hace login → lo sube como release
**actual**.

**Con `NOTARY_PROFILE` definido** y un certificado *Developer ID Application* en el llavero
(se detecta solo; usa `DEV_ID_APP` para forzar otro), delega en `release.sh` y publica una
build **firmada y notarizada**: sin avisos de Gatekeeper. Antes de subir verifica que el
ticket está grapado, y aborta si no lo está.

**Sin `NOTARY_PROFILE`** hace una build ad-hoc y lo avisa por consola. Sirve para pruebas,
no para lo que publiques de cara al público.

Las credenciales son las mismas con las que entras a `https://macgrid.codingvibe.es/admin`
(usuarios de `admin_users`, creados con `npm run create-admin`). No están en el repo a
propósito: se pasan por entorno.

Variables opcionales: `MACGRID_ADMIN_PASS` (para no teclearla) y `MACGRID_WEB` (otro entorno).

### Opción B — a mano por el panel

1. `./build.sh release universal`
2. `hdiutil create -volname macGrid -srcfolder dist/macGrid.app -ov -format UDZO dist/macGrid.dmg`
3. Panel `/admin` → subir el `.dmg`, **escribiendo la versión exacta del bundle** (`1.2`, no
   `v1.2` ni `1.2.0`).

> El formulario del panel **no envía `minSystem`**, así que el servidor asume `11.0`. Si algún
> día subes la versión mínima de macOS, publica con el script o el feed mentirá.

**No hagas las dos.** `version` es UNIQUE en la BD: la segunda vez fallará con
`La versión 'X' ya existe` (HTTP 409).

## 3. Desplegar la web (solo si cambió su código)

En el servidor:

```bash
git pull origin main && npm ci && npm run db:init && npm run build
sudo systemctl restart macgrid-web
```

`db:init` es **idempotente y no destructivo** (solo `CREATE … IF NOT EXISTS` y
`ALTER … ADD COLUMN IF NOT EXISTS`): no borra clientes, licencias ni activaciones. Aun así,
copia antes:

```bash
pg_dump "$DATABASE_URL" > backup-$(date +%F).sql
```

## 4. Comprobar

```bash
curl -s https://macgrid.codingvibe.es/api/appcast | head -c 80   # sobre firmado
curl -sI https://macgrid.codingvibe.es/api/download | head -3    # sirve el DMG nuevo
```

En la app: menú ▦ › **Buscar actualizaciones…**. Con la última instalada debe decir
"Estás al día"; con una anterior, ofrecer la nueva.

> El aviso automático al arrancar está **limitado a una comprobación cada 24 h**. Para probar
> sin esperar: `defaults delete es.codingvibe.macGrid update.lastCheck`, o usa la opción del menú
> (que ignora el límite). Si probaste "omitir esta versión":
> `defaults delete es.codingvibe.macGrid update.skippedVersion`.

## 5. Etiquetar el repo

```bash
git tag v1.2 && git push origin v1.2
```

---

## Volver atrás (rollback)

La release que se sirve es la marcada como **actual**, no la más reciente: desde el panel
`/admin` puedes volver a marcar como actual una versión anterior y tanto `/api/download` como
`/api/appcast` la sirven al instante, sin resubir nada.

Ojo: quien ya tenga instalada una versión **superior** no recibirá aviso (el actualizador
nunca va hacia atrás). Para forzar una regresión hay que publicar una versión con número
**mayor** que contenga el código antiguo.

## Si algo falla

| Síntoma | Causa y arreglo |
|---|---|
| `La versión 'X' ya existe` (409) | Ya la subiste (script **y** panel). Usa otro número o borra esa release en el panel. |
| Aviso de actualización **permanente** | La etiqueta publicada no coincide con la del bundle → republica con la versión correcta. |
| `Feed no disponible` (500) en `/api/appcast` | Falta `LICENSE_PRIVATE_KEY` en el servidor, o no es la pareja de la clave pública de la app. |
| `No hay ninguna versión publicada` (404) | No hay ninguna release marcada como actual. |
| La app no avisa nunca | El throttle de 24 h; o `minSystem` mayor que el macOS del equipo; o "omitir versión" activo. |
| "No compatible" al abrir en un Mac Intel | Compilaste sin `universal`. Rehaz con `./build.sh release universal`. |
| "macGrid está dañado y no se puede abrir" | Es la cuarentena de Gatekeeper, no corrupción: `xattr -dr com.apple.quarantine /Applications/macGrid.app`. |

## Avisos

- **Firma.** Publica siempre con `NOTARY_PROFILE` definido. Una build ad-hoc funciona, pero
  quien la descargue verá el aviso de Gatekeeper (a veces con el texto engañoso *"está
  dañado"*, que en realidad es la cuarentena). Preparación única de las credenciales:
  `xcrun notarytool store-credentials macGrid-notary --apple-id "tu@correo" --team-id "TEAMID"`
  (la contraseña es una **específica de app**, no la de tu Apple ID).
- **Guarda el certificado.** Si pierdes la clave privada del *Developer ID Application* no
  puedes volver a firmar con esa identidad. Expórtala como `.p12` desde Acceso a Llaveros.
- **Universal siempre.** `./build.sh release` (sin `universal`) compila **solo tu
  arquitectura**; un DMG solo-arm64 da "no compatible" en Macs Intel.
- **Integridad.** El `sha256` lo calcula el servidor sobre los bytes que guarda; nunca se
  acepta del cliente. Las releases anteriores a esa columna se rellenan solas la primera vez
  que se pide el feed.
