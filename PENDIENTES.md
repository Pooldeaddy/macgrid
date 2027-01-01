# PENDIENTES — macGrid

Marcas: ✅ hecho · ⬜ por hacer. Guía técnica: [`CLAUDE.md`](CLAUDE.md). Publicar:
[`UPDATE_RELEASE.md`](UPDATE_RELEASE.md).

## 1. Paso a gratuita (1.3.0)
- ✅ Sistema de licencias eliminado y actualizaciones servidas desde GitHub Releases.
- ⬜ Guardar las credenciales de notarización en este Mac (perfil `macGrid-notary`).
- ⬜ Hacer **público** el repositorio y decidir bajo qué licencia de uso se publica el código.
- ⬜ Publicar la **1.3.0** con `./tools/publish-release.sh`.
- ⬜ Subir ese mismo DMG como versión actual en la web antigua: las apps ≤ 1.2.1 solo buscan
  actualizaciones allí. Retirar la web cuando haya pasado un tiempo prudencial.

## 2. Por verificar en vivo
- ⬜ **Actualización de punta a punta**: de la 1.2.1 a la 1.3.0 (vía web antigua) y de la 1.3.0 a
  la siguiente (vía GitHub). El reemplazo y el relanzado solo se pueden validar así.
- ⬜ **Event tap** con `./tools/check-taps.sh`: en reposo debe decir "fuera del camino del
  teclado", y con una rejilla en pantalla debe aparecer el segundo tap.

## 3. Recordatorios
- **Certificado**: *Developer ID Application (39A739K44P)*. Exporta un `.p12` de respaldo: sin la
  clave privada no se puede volver a firmar con esa identidad, y la actualización automática
  rechaza cualquier otra.
- Los entitlements **no pueden llevar comentarios XML** (`AMFIUnserializeXML: syntax error`).
- El bundle ID `es.codingvibe.macGrid` **no se cambia**: ata los ajustes y el permiso de
  Accesibilidad.
- Cualquier texto de UI nuevo va a los **7** `.strings`.

## Ideas / mejoras futuras (no bloqueantes)
- Presets de disposición por teclado (mitades/tercios), historial de deshacer, temas guardables,
  ajuste fino al soltar.
