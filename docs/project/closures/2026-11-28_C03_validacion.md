# C03 — Validación dinámica y reversión · INFORME LOCAL (PARCIAL)

**Frente / bloque:** C | MATERIALES · C03 · sesión C-S02
**Fecha:** 2026-11-28
**Estado:** **PARCIAL. Dinámica y reversión NO EJECUTADAS. No es un cierre formal.**
**Rama:** `claude/demo-c-busqueda-texto` · base y HEAD `339f5d0328238b8c1bc47e0d4bead9f3f049cb92` · sin commit.

## 1. Viabilidad del entorno (precheck)

| Condición | Observado |
|---|---|
| Daemon de Docker | **No disponible.** Docker Desktop apagado; el servicio de Windows está detenido |
| Imágenes locales compatibles | **No verificables** sin daemon |
| `psql` en el host | No existe |
| RAM libre | ≈ 795 MB de 8140 MB |

Arrancar Docker Desktop (una máquina virtual WSL) con esa RAM podría interferir con el Frente A, y la imagen
de PostgreSQL ni siquiera se puede comprobar. Por la regla de parada temprana **no se arrancó nada**, no se
descargó ni se instaló nada. No se creó ningún contenedor ni recurso: no hay nada que limpiar.

**Alternativa mínima:** (a) el operador arranca Docker Desktop en una ventana sin pruebas de A y confirma que hay
una imagen `postgres` local (nombre y tag exactos); o (b) autorización separada de un entorno de PostgreSQL local
con nombre/tag, tamaño y RAM (≥ 1 GB libre) acordados. Con eso, ejecutar con `M1D_TEST_DB`, `M1D_REVERT=1` y
`M1C_ESTADO` (prerrequisito pendiente: el esqueleto de datos sintéticos de `m1c` **no existe en el repositorio**;
habría que prepararlo en el bloque de pruebas).

## 2. Archivos (11 rutas = 9 del reporte C02 + 2)

La discrepancia «10 vs 9» de C02: el fixture `tests/fixtures/c02_consumidor.json` estaba ignorado y no aparecía
en `git status`. Ahora son 11 rutas: los 9 de C02 más `.gitignore` y el fixture. `git add -N` solo marca
intención; no hay commit.

## 3. Cambios de C03

- `.gitignore`: una línea, `!tests/fixtures/c02_consumidor.json`. Comprobado: otro `.json` en la misma carpeta
  sigue ignorado.
- `tests/m1d_busqueda_texto.sh`: el nivel 2 pedía el error 22023 con una condición laxa; ahora exige `22023`
  literal (psql con `VERBOSITY=verbose`). **Más estricto, no más débil.** Sigue sin ejecutarse.
- `docs/contrato-elsa-v1.md` §11.4: añadido «prohibido seleccionar automáticamente por nivel».
- Esquema contractual: **sin cambios**. No hay delta para A/B.

## 4. Pendientes

Dinámica y reversión; gate de A (descriptor aditivo); revisión del diff y commit autorizado aparte;
HTTP 400 de PostgREST; PENDIENTE-021, `p_contract_version` sin uso del lookup legado y lookup antiguo no
determinista, heredados y sin tocar. Respaldo del diff: fuera de OneDrive, con huella SHA-256.

## 5. Continuidad C03 (sin Docker)

Añadidos: `tests/fixtures/c03_esqueleto_sintetico.sql` (esqueleto sintético, **nunca ejecutado, sintaxis sin validar**)
y `docs/project/closures/2026-11-28_C03_handoff_A_B.md` (handoff único C→A/B).

**Limitación del esqueleto:** `consultar_materiales` es un **sustituto** (misma firma y forma, no el ranking real).
Con él se pueden acreditar acceso, validación, forma, nulos, límites, ACL, descriptor y reversión. **No** se pueden
acreditar ranking, errata, referencia/medida ni sinónimos del motor real (PENDIENTE-022: `sql/` no reconstruye la
base). Esos casos quedan NO ACREDITADOS.

**Bloqueo adicional:** `m1c`/`m1d` exigen `python3` y `psql` en el mismo entorno y una conexión `host=/…`. La imagen
oficial de PostgreSQL no trae `python3` y el host no tiene `psql`. Solución mínima sin instalar nada: ejecutar los
guiones en el host (tiene Bash y Python) con un **shim temporal de `psql`**, fuera del repositorio, que reenvíe a
`docker exec`. Cambia el transporte, no las aserciones.

### Procedimiento (solo con ventana exclusiva autorizada, Docker iniciado por el operador e imagen `postgres` ya presente)

1. Precondiciones: RAM libre ≥ 1 GB, A sin pruebas pesadas, `docker image ls` muestra la imagen (nombre:tag exactos).
2. Contenedor exclusivo, sin red ni puertos, sin descarga, sin volúmenes ni mounts:
   `docker run -d --name c03-pg-<id único> --label c03=1 --pull=never --network none --memory 512m --cpus 1 -e POSTGRES_HOST_AUTH_METHOD=trust <imagen:tag>`.
3. `docker exec c03-pg-<id> createdb -U postgres c03_m1d`.
4. Shim `psql` (temporal, primero en el PATH): descarta el argumento que empieza por `host=/`, traduce `-f <ruta>` a
   entrada estándar y ejecuta `docker exec -i c03-pg-<id> psql -U postgres -d c03_m1d "$@"`. Verificar el destino
   antes de cada escritura.
5. Sembrar el esqueleto sintético y luego `sql/037_contrato_elsa_v1.sql`.
6. Baseline: `M1C_ESTADO=037 M1C_TEST_DB="host=/x dbname=c03_m1d user=postgres" tests/m1c_contrato_v1.sh`.
7. Aplicar `sql/038_contrato_elsa_v1_busqueda.sql`; luego `M1C_ESTADO=038` con el mismo script y
   `M1D_TEST_DB=… tests/m1d_busqueda_texto.sh`.
8. Reversión: `M1D_REVERT=1 M1D_TEST_DB=… tests/m1d_busqueda_texto.sh`, y repetir el paso 6.
9. Registrar RAM y duración. Limpieza: `docker rm -f` **solo** del contenedor creado y etiquetado `c03`.
10. Si algo falla: corregir defectos concretos de 038 y repetir (máx. dos ciclos). No marcar la reversión como
    verificada si alguna comprobación falla.

## 6. Resultado de la ejecución dinámica (2026-11-29, intento `20261129_174457`)

**Entorno:** PostgreSQL 16.15 en contenedor Docker propio y desechable (`postgres:16` ya presente, `--pull=never`,
sin red, sin puertos, sin volúmenes, 512 MB / 1 CPU), base `c03_m1d`, datos sintéticos. Contenedor eliminado al
terminar; contenedores ajenos intactos. **No es Supabase ni PostgREST.**

| Fase | Salida | Aserciones |
|---|---|---|
| m1c baseline 037 | 0 | 177 ok · 0 FALLO |
| m1c con 038 aplicada (`M1C_ESTADO=038`) | 0 | 177 ok · 0 FALLO |
| m1d dinámico + reversión | 0 | 148 ok · 0 FALLO |
| m1c repetido tras revertir (037) | 0 | 177 ok · 0 FALLO |

Tras revertir: RPC de búsqueda inexistente; definición, ACL y comentario del descriptor **idénticos** a los de 037
(comparación estricta de huella; la copia de los `.sql` se normalizó a LF porque el repo guarda LF y el worktree
de Windows tiene 037 en CRLF).

**Intentos previos fallidos (defectos del ejecutor, no de 038):** conversión de rutas de Git Bash, base consultada
antes de crearse, código de salida vacío, guarda de procesos con falsos positivos, verificación de destino
demasiado estricta y diferencia CRLF/LF en la comparación.

**Sigue NO ACREDITADO:** ranking, errata, referencia/medida y sinónimos del motor real (motor sustituto);
PostgREST, JWT y HTTP 400; ACL real de Supabase; gate de A. Pendientes heredados sin cambios (PENDIENTE-021, etc.).
**Veredicto:** PASS local con motor sustituto. Apto para revisión; **no apto para despliegue** sin gate de A y
autorizaciones remotas separadas.

## 7. Cierre de C03 y validaciones pendientes

C03 se da por cerrado a nivel local por decisión del operador (2026-11-29). El Frente C queda **en pausa**. Este
cierre es de la validación dinámica local; **no** autoriza despliegue, push ni PR.

**Evidencias conservadas** (fuera del repositorio, sin datos reales):
- Ejecutor y resultados: `C:\Users\juanp\elsa-c\c03_runner\` (`run_c03.ps1`, `out\<fecha>\`); intento válido
  `out\20261129_174457\`.
- Respaldo del diff previo: `C:\Users\juanp\elsa-c\backup\`.
- Commit local previo: `8f7c4b5`. Sin push.

**Validaciones PENDIENTES (no acreditadas):**
1. **PostgREST:** transporte real y HTTP 400 ante SQLSTATE 22023.
2. **JWT:** autenticación con el token real del usuario.
3. **ACL real de Supabase:** incluidos `pg_default_acl` y las deudas heredadas (PENDIENTE-021).
4. **Motor de búsqueda real:** ranking, errata, referencia/medida y sinónimos; la prueba usó un sustituto.
5. **Gate de A:** que el consumidor acepte el descriptor ampliado y confirme con el lookup exacto.
6. Aplicación remota de 038, rollback remoto, PR/merge y despliegue: bloques separados, no autorizados.
