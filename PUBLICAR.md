# Publicar una nueva versión de macGrid

Guía paso a paso para sacar una versión y que llegue a los usuarios. Todo se ejecuta
**en tu Mac** (hace falta el código y Xcode); lo único que viaja al servidor es el DMG ya
compilado, por HTTPS.

> ## ⚠️ Regla de oro
> La versión del **bundle** (`CFBundleShortVersionString` en `Resources/Info.plist`) y la
> etiqueta con la que se publica la release en la web **tienen que ser idénticas**.
>
> Si la web anuncia una versión mayor que la que declara el binario, cada usuario —incluido
> quien acabe de instalar ese mismo DMG— vería el aviso *"hay una nueva versión"* **para
> siempre**, porque la app se compara consigo misma y siempre pierde.
>
> Usando `publish-release.sh` esto no puede pasar: la versión se lee del propio bundle.

---

## 1. Subir el número de versión

Edita `Resources/Info.plist`:

```bash
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.2' Resources/Info.plist
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 3' Resources/Info.plist
```

- `CFBundleShortVersionString` → la versión que ve el usuario (`1.2`). Es la que compara el
  actualizador, con orden numérico por tramos (`1.10` es posterior a `1.9`).
- `CFBundleVersion` → entero que sube en cada build publicada.

Commitea el cambio antes de publicar, para que el tag y el binario cuadren.

## 2. Publicar

### Opción A — script (recomendado)

```bash
cd /Users/JoseManuel/DEV/GitHub/macgrid-app
export MACGRID_ADMIN_USER=tu_usuario          # el del panel /admin
./tools/publish-release.sh "Notas de la versión"
```

Pide la contraseña por consola (no queda en el historial). Hace, en orden: compila
**universal** (arm64 + x86_64, y aborta si no lo consigue) → lee versión y macOS mínimo del
bundle → empaqueta el DMG → hace login → lo sube como release **actual**.

Las credenciales son las mismas con las que entras a `https://macgrid.codingvibe.es/admin`
(usuarios de la tabla `admin_users`, creados con `npm run create-admin`). No están en el
repo a propósito: se pasan por entorno.

Variables opcionales: `MACGRID_ADMIN_PASS` (para no teclearla) y `MACGRID_WEB` (otro entorno).

### Opción B — a mano por el panel

1. `./build.sh release universal` y empaqueta el DMG con `hdiutil`.
2. Panel `/admin` → subir el `.dmg`, **escribiendo la versión exacta del bundle** (`1.2`, no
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
copia antes: `pg_dump "$DATABASE_URL" > backup-$(date +%F).sql`.

## 4. Comprobar

```bash
curl -s https://macgrid.codingvibe.es/api/appcast | head -c 80   # sobre firmado
curl -sI https://macgrid.codingvibe.es/api/download | head -3    # sirve el DMG nuevo
```

En la app: menú ▦ › **Buscar actualizaciones…**. Con la última instalada debe decir
"Estás al día".

## 5. Etiquetar el repo

```bash
git tag v1.2 && git push origin v1.2
```

---

## Avisos

- **Firma.** Mientras las builds sean **ad-hoc y sin notarizar**, quien descargue verá el
  aviso de Gatekeeper (a veces con el texto engañoso *"está dañado"*, que en realidad es la
  cuarentena). Workaround para el usuario:
  `xattr -dr com.apple.quarantine /Applications/macGrid.app`.
  La solución real es Developer ID + notarización → [`PENDIENTES.md`](PENDIENTES.md).
- **Universal siempre.** `./build.sh release` (sin `universal`) compila **solo tu
  arquitectura**; un DMG solo-arm64 da "no compatible" en Macs Intel.
- **Integridad.** El `sha256` lo calcula el servidor sobre los bytes que guarda; nunca se
  acepta del cliente. Las releases anteriores a esa columna se rellenan solas la primera vez
  que se pide el feed.
