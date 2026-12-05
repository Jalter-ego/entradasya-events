# events

Servicio de eventos, sectores y cupos de EntradasYa. Dueño: **P2**.

- Puerto por defecto: `3002` (escucha solo en `127.0.0.1`; el navegador entra por Nginx).
- Contrato: [`contracts/events.openapi.yaml`](https://github.com/Jalter-ego/entradasya-platform/blob/master/contracts/events.openapi.yaml) en el repo de la plataforma.
- Stack: Node.js ≥ 20 + TypeScript, Express 5, PostgreSQL (`pg`), migraciones con `node-pg-migrate`.

## Qué hace

| Quién | Qué puede hacer |
|---|---|
| Cualquiera | Ver la cartelera (`GET /api/events`) y el detalle de eventos publicados. |
| Organizador | Crear, editar, publicar y cancelar **sus** eventos; agregar, editar y borrar sectores; ver sus borradores (`/api/events/mine`). |
| orders (interno) | Reservar, consultar y liberar cupos por `orderId` (`/internal/reservations`). |

Las ventas e ingresos del organizador **no** están aquí: la web los pide al reporte de orders.

## Garantías

- **Sin sobreventa:** el cupo se descuenta con un `UPDATE` condicional (`capacity - reserved >= quantity`), y la base rechaza con un `CHECK` cualquier `reserved > capacity`.
- **Reserva idempotente:** `order_id` es único. Repetir la misma reserva devuelve `200` con la misma respuesta y no descuenta otra vez. Si llegan pedidos simultáneos de la misma orden, solo uno descuenta.
- **Liberación idempotente:** la fila se bloquea (`FOR UPDATE`). Repetir la liberación no suma cupos otra vez.
- **Capacidad:** no puede bajar del cupo ya comprometido (`CAPACITY_BELOW_COMMITTED`).
- **Precio:** lo decide events y queda fijado en la reserva. Si el organizador lo cambia después, las reservas existentes conservan su precio.

## Arranque local

```bash
# desde la raíz de este repo
pnpm install
cp .env.example .env        # completar DATABASE_URL, clave pública JWT e INTERNAL_TOKEN_ORDERS
pnpm run migrate             # crea/actualiza las tablas
pnpm run seed                # opcional: 3 eventos de demo (idempotente)
pnpm run dev                 # desarrollo con recarga
# o: pnpm run build && pnpm start
```

Comprobar: `curl http://127.0.0.1:3002/health` → `{"status":"ok","service":"events"}`.

### JWT de auth (P1)

Configura `JWT_PUBLIC_KEY_FILE` con el PEM público del [servicio auth](https://github.com/Jalter-ego/entradasya-platform/tree/master/services/auth) y usa su mismo emisor y audiencia. La cuenta sembrada `organizador@demo.bo` usa el UUID de `SEED_ORGANIZER_ID` por defecto y puede ver sus eventos desde la web.

### Base de datos local

Con el script de bases de P4, o a mano con `psql` como superusuario:

```sql
CREATE USER events_user WITH PASSWORD 'cambiar-esta-clave';
CREATE DATABASE events_db OWNER events_user;
```

### Usar Supabase en lugar de Postgres local

El código y las migraciones son los mismos; solo cambia el `.env`:

```env
DATABASE_URL=postgres://postgres.<ref>:<clave>@aws-0-<region>.pooler.supabase.com:5432/postgres
DATABASE_SSL=true
DATABASE_SSL_CA=./certs/supabase-ca.crt   # CA del proveedor; el certificado siempre se verifica
DB_SCHEMA=events
```

- Usa la cadena **Session pooler** (puerto 5432) o la conexión directa. **No uses el Transaction pooler (6543)**: este servicio depende de transacciones con bloqueos.
- `DB_SCHEMA=events` deja las tablas en un schema propio. Así los seis servicios pueden compartir un mismo proyecto de Supabase sin mezclarse, y las tablas no quedan expuestas por la Data API de Supabase, que publica el schema `public`.
- Si el pooler rechaza el parámetro de conexión `search_path`, crea un usuario propio para el servicio y fíjalo en la base: `ALTER ROLE events_user SET search_path = events;`.
- `pnpm run migrate` crea el schema si no existe.

## Variables de entorno

Ver [`.env.example`](.env.example). Las principales:

| Variable | Uso |
|---|---|
| `DATABASE_URL`, `DATABASE_SSL`, `DATABASE_SSL_CA`, `DB_SCHEMA` | Conexión a Postgres o Supabase. |
| `JWT_PUBLIC_KEY_FILE` o `JWT_PUBLIC_KEY`, `JWT_ALG`, `JWT_ISSUER`, `JWT_AUDIENCE` | Verificación local del JWT de auth (P1). |
| `INTERNAL_TOKEN_ORDERS` | Token compartido solo con orders para `/internal/*` (header `X-Internal-Token`). |
| `CURRENCY` | Moneda acordada (ISO 4217). |
| `SEED_ORGANIZER_ID` | Organizador dueño de los eventos de demo; debe coincidir con la semilla de auth. |

## Pruebas

Necesitan un Postgres real (las pruebas de concurrencia no se pueden simular). Usan su propio schema, `events_test`, que se borra y se recrea en cada ejecución:

```bash
TEST_DATABASE_URL=postgres://usuario:clave@localhost:5432/events_db pnpm test
```

Cubren: acceso por rol, ciclo borrador → publicado → cancelado, validaciones, capacidad mínima, reserva idempotente, **último cupo con 10 compras simultáneas**, 30 compras simultáneas sin superar la capacidad, la misma orden enviada en paralelo, y liberación repetida o simultánea.

## Pipeline (GitHub Actions)

El workflow está en [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

- **Cuándo corre:** en cada push a `develop` (incluido el merge de un PR) y a mano desde **Actions → CI events → Run workflow**. Si llegan dos pushes seguidos, cancela la ejecución anterior.
- **Entorno:** Ubuntu, Node 24, pnpm según `packageManager` en `package.json`, y un Postgres 16 de servicio para las pruebas.
- **Pasos:** checkout, instalación con lockfile congelado, typecheck, pruebas (con reporte JUnit) y build.
- **Seguridad:** el token de GitHub solo tiene `contents: read` y no queda guardado en el checkout. No usa secrets.

| Artifact | Contenido | Cuándo |
|---|---|---|
| `events-<sha>-<intento>` | `dist/`, migraciones, scripts, `package.json`, lockfile, `pnpm-workspace.yaml`, `.env.example` y este README. | Si pasan todos los pasos. |
| `events-tests-<sha>-<intento>` | `reports/junit.xml` con el resultado de las pruebas. | Siempre que exista, incluso si fallan pruebas. |

Se conservan 30 días. No incluyen `node_modules`, `.env`, claves ni portadas. Para generar el reporte en local: `pnpm test --reporter=default --reporter=junit --outputFile.junit=reports/junit.xml`.

## Migraciones

- Están en `migrations/`, como archivos `.sql` con secciones `-- Up Migration` / `-- Down Migration`.
- Crear una nueva: `pnpm run migrate:create -- nombre-descriptivo`.
- Revertir la última: `pnpm run migrate -- down`.
- No modifiques una migración ya compartida: crea una nueva.

## Pendiente de acordar con el equipo

- **P1:** nombres de roles (`customer`, `organizer`, `doorman`), claims (`sub` UUID, `role`, `email`), `iss`/`aud` y algoritmo de firma.
- **P3:** el contrato de `/internal/reservations` y cómo trata `SOLD_OUT`, `EVENT_NOT_AVAILABLE` y los timeouts.
- **Todos:** la moneda (`CURRENCY`; en desarrollo usamos `BOB`). Las listas de categorías y ciudades están en `src/catalog.ts` y en `apps/web/src/features/events/catalog.ts`: si se agrega una, va en los dos.
- **P6:** que Nginx conserve el prefijo `/api` y bloquee `/internal/*`.
- **Fuera de alcance por ahora:** reservas que vencen solas si orders nunca confirma ni libera, y qué pasa con las entradas ya vendidas al cancelar un evento.
