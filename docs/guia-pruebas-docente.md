# Guía de Evaluación y Pruebas — Viapp (TP Final Programación IV)

Esta guía alinea la verificación completa del proyecto con el **Enunciado del Trabajo Práctico Final Integrador de Programación IV (UTN FRRe, Ciclo 2026)**:

- **Comisión 1:** Plataforma de viajes (`ms-viajes`, `ms-tarifas`, `ms-flota`, gateway Nginx y emulador OIDC/JWKS).
- **Grupo 1:** Echeverría Maximiliano Joel, Borchichi Valentino y Navarro Fabio Ignacio (grupo de tres integrantes; sin reducción de alcance).
- **Variante obligatoria asignada:** **A — Precio dinámico por demanda** (se suma al alcance común).

> La materia evalúa el sistema funcionando bajo condiciones adversas (concurrencia, fallas, carga y seguridad), la evidencia documental reproducible y la comprensión individual en la defensa oral. El frontend web ([`web/`](../web/)) facilita la demostración, pero todas las reglas de negocio, validaciones, concurrencia y controles de acceso residen en el backend.

---

## 1. Requisitos previos y secuencia de clon limpio (Sección 2.4 y Bloque 1)

### Requisitos en la máquina evaluadora

- **Docker Desktop** iniciado (con soporte para `docker compose`).
- **Node.js 22 LTS** (`engines.node: ">=22"` en [`package.json`](../package.json#L39-L41)) y `npm`, con [`package-lock.json`](../package-lock.json) versionado.
- **Git** para clonar el repositorio.
- **Opcional para demos:** Visual Studio Code con la extensión **REST Client** (para ejecutar `requests/*.http`) y **Google Chrome** (para la demo visual de Playwright).

Todos los comandos siguientes se ejecutan en **PowerShell**, desde la raíz `repo-appweb-viajes-grupo1`.

### Secuencia exacta de clon limpio (Sección 2.4 del enunciado)

#### Paso 1: Clonar el repositorio y preparar `.env`

```powershell
git clone https://github.com/FabioIgnacioNavarro/repo-appweb-viajes-grupo1.git
cd repo-appweb-viajes-grupo1
Copy-Item .env.example .env
```

> **Importante sobre `JWT_MODO`:**
> - [`docker-compose.yml`](../docker-compose.yml#L59) y [`.env.example`](../.env.example#L8) usan `JWT_MODO=falso` por defecto para desarrollo local y las colecciones `requests/flujo-e2e.http` / `requests/fallas.http`.
> - Para probar **autenticación real con usuario/contraseña, tokens RS256 firmados por `auth-emulator`, `requests/seguridad-rbac.http` o la demo Playwright (`npm.cmd run test:pw:demo`)**, cambiá `JWT_MODO=real` en `.env` antes de levantar o recreando los tres microservicios (ver sección 2).

#### Paso 2: Validar y levantar servicios con Docker Compose

```powershell
docker compose config --quiet
docker compose up --build -d --wait
docker compose ps
```

Esto levanta **7 contenedores** en un solo comando: `postgres` (`:5434` en host / `:5432` interno), `jaeger` (`:16686`), `auth-emulator` (`:9099`), `ms-viajes` (`:3000` interno), `ms-tarifas` (`:3001` interno), `ms-flota` (`:3002` interno) y `nginx` (`:8080`).

#### Paso 3: Preparación de esquema y datos de prueba

Al crearse un volumen `postgres_data` vacío en Docker Compose, PostgreSQL ejecuta automáticamente los scripts idempotentes montados en `/docker-entrypoint-initdb.d`:
- `src/ms-flota/schema.sql` (esquema `flota`, chofer semilla `carlos` y vehículo `AA123BB`)
- `src/ms-tarifas/schema.sql` (esquema `tarifa`, zona `resistencia` y regla tarifaria v1)
- `src/ms-viajes/schema.sql` (esquema `viajes`, tablas de viajes, ofertas, cobros e idempotencia)

Para preparar o verificar esquemas y datos directamente contra una base PostgreSQL accesible por `DATABASE_URL` (por ejemplo, `postgresql://viajes:viajes_dev_only@localhost:5434/viajes`):

```powershell
npm.cmd ci
$env:DATABASE_URL = "postgresql://viajes:viajes_dev_only@localhost:5434/viajes"
npm.cmd run setup
npm.cmd run seed
```

> **Nota si reutilizás un volumen Docker antiguo:** `docker compose down -v` borra los datos; si querés conservar el volumen y actualizar restricciones antiguas de cobro o la regla tarifaria inicial, ejecutá:
> ```powershell
> Get-Content -Raw .\src\ms-tarifas\migraciones\001-regla-inicial.sql | docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U viajes -d viajes
> ```
> Y la migración idempotente de `viajes.cobro` documentada en el [`README.md`](../README.md#L90-L104).

#### Paso 4: Ejecutar pruebas y controles estáticos con comando único

```powershell
# Suite única (compila backend, front Vite y tests; ejecuta dominio, integración, seguridad y concurrencia)
npm.cmd test

# Verificación estática (ESLint + fronteras hexagonales + TypeScript en server, tests y web)
npm.cmd run lint
```

Para incluir también los tests de integración contra la base PostgreSQL real levantada por Docker y las pruebas E2E contra el Gateway:

```powershell
$env:DATABASE_URL = "postgresql://viajes:viajes_dev_only@localhost:5434/viajes"
$env:E2E_BASE_URL = "http://localhost:8080"
npm.cmd test
npm.cmd run test:e2e
npm.cmd run test:pw
```

#### Paso 5: Comprobar salud, disponibilidad y ejecutar la demo

```powershell
Invoke-RestMethod http://localhost:8080/health
Invoke-RestMethod http://localhost:8080/ready/viajes
Invoke-RestMethod http://localhost:8080/ready/tarifas
Invoke-RestMethod http://localhost:8080/ready/flota
```

Las cuatro sondas deben responder HTTP `200`. Luego:
- Interfaz web unificada: <http://localhost:8080/>
- Trazas distribuidas en Jaeger: <http://localhost:16686/>
- Colecciones reproducibles: [`requests/flujo-e2e.http`](../requests/flujo-e2e.http), [`requests/seguridad-rbac.http`](../requests/seguridad-rbac.http) y [`requests/fallas.http`](../requests/fallas.http).

---

## 2. Roles, credenciales de prueba y modos de JWT

El emulador local (`auth-emulator` en [`src/emulador-auth/servidor.ts`](../src/emulador-auth/servidor.ts)) provee las cuentas semilla para pruebas locales (deshabilitadas en `NODE_ENV=production`). Contraseña predeterminada: `ViajesDemo2026!` (configurable vía `AUTH_DEMO_PASSWORD`).

| Usuario | Email | Rol | UUID (`sub` / `id_usuario`) | Permisos principales en el sistema |
|---|---|---|---|---|
| `ana` | `ana@viajes.local` | `PASAJERO` | `22222222-2222-4222-8222-222222222222` | Cotizar viajes, confirmar con `Clave-Idempotencia`, seguir viaje en vivo, cancelar según estado, consultar recibo y reintentar cobro fallido propio. |
| `carlos` | `carlos@viajes.local` | `CHOFER` | `11111111-1111-4111-8111-111111111111` | Habilitado con vehículo `AA123BB`; reporta ubicación GPS, alterna disponibilidad, recibe/acepta/rechaza ofertas, avanza estados del viaje y consulta su cobro. |
| `lucia` | `lucia@viajes.local` | `SOPORTE` | `44444444-4444-4444-8444-444444444444` | Listado global paginado/filtrado de viajes, consulta de auditoría inmutable de tarifas, cancelación operativa con motivo y reintento de cobro. |
| `martin` | `martin@viajes.local` | `ADMINISTRADOR` | `99999999-9999-4999-8999-999999999999` | Todo lo operativo más alta/habilitación de choferes, registro/asignación de vehículos (`ms-flota`) y creación de reglas versionadas de demanda (`ms-tarifas`). |

### Cómo alternar entre `JWT_MODO=falso` y `JWT_MODO=real`

1. **Modo real RS256 + JWKS (`JWT_MODO=real`):** requerido para login con usuario y contraseña (`POST /auth/login`), validación criptográfica contra `/.well-known/jwks.json`, `requests/seguridad-rbac.http`, `npm.cmd run test:pw:demo` y fase de ataque cruzado.
   ```powershell
   # En .env: JWT_MODO=real
   docker compose up -d --force-recreate --wait ms-viajes ms-tarifas ms-flota
   ```
2. **Modo desarrollo (`JWT_MODO=falso`):** bloqueado en `NODE_ENV=production`; pensado para desarrollo rápido, `requests/flujo-e2e.http`, `requests/fallas.http` y las opciones de desarrollo de `VistaLogin`.
   ```powershell
   # En .env: JWT_MODO=falso
   docker compose up -d --force-recreate --wait ms-viajes ms-tarifas ms-flota
   ```

---

## 3. Demostración obligatoria de la Comisión 1 (Sección 6.8 del enunciado)

La Sección 6.8 del enunciado define **siete demostraciones obligatorias** para todos los grupos de Plataforma de viajes y su variante. A continuación se detalla cómo mostrar cada una.

### 3.1 Ciclo completo de un viaje con seguimiento en tiempo real del pasajero

**Opción A — Demo visual automatizada en Chrome (Playwright, requiere `JWT_MODO=real`):**
Asegurate de que ni `ana` ni `carlos` tengan un viaje activo en la base y ejecutá:

```powershell
npm.cmd run test:pw:demo
```

El test ([`tests/playwright/flujo-completo-real.spec.ts`](../tests/playwright/flujo-completo-real.spec.ts)) abre dos ventanas maximizadas con sesiones RS256 reales (`carlos` y `ana`), conecta al chofer por GPS, cotiza de Plaza 25 de Mayo al Campus UNNE, congela el precio al confirmar, entrega la oferta al chofer por WebSocket, muestra el desplazamiento en tiempo real del pin del chofer sobre el mapa de la pasajera y finaliza con cobro confirmado.

**Opción B — Manual en dos ventanas del navegador (<http://localhost:8080/>):**
1. En una ventana, iniciar sesión como `carlos`, habilitar ubicación y pulsar **Iniciar y conectarse**.
2. En otra ventana (o incógnito), iniciar sesión como `ana`, ingresar origen/destino en Resistencia, verificar el multiplicador y precio estimado, y pulsar **Confirmar viaje**.
3. Aceptar la oferta en la ventana de `carlos`, avanzar por **Chofer en camino** → **Iniciar viaje** → **Finalizar y cobrar**.
4. Observar en la ventana de `ana` el cambio de estados en tiempo real vía WebSocket (`/tiempo-real`) y consultar el recibo final (primer intento simulado fallido + reintento idempotente).

**Opción C — Por HTTP paso a paso (con `JWT_MODO=falso`):**
Ejecutar en orden las solicitudes de [`requests/flujo-e2e.http`](../requests/flujo-e2e.http) en VS Code con **REST Client**, copiando `id_estimacion`, `id_oferta` e `id_viaje` donde indica el archivo.

### 3.2 Test de cincuenta aceptaciones simultáneas sobre el mismo viaje (Sección 6.3 y Bloque 6)

- **Regla demostrada:** Un viaje se asigna a un solo chofer y un chofer tiene un solo viaje activo ([ADR 0033](adr/0033-asignacion-concurrente-postgresql.md)). En PostgreSQL (`AsignadorAtomicoPostgres` en [`src/ms-viajes/postgres.ts`](../src/ms-viajes/postgres.ts)) la transacción bloquea en orden fijo primero la fila del viaje (`SELECT ... FOR UPDATE`), luego la oferta y verifica/actualiza atomicidad con un índice único parcial de viaje activo por chofer (evitando deadlocks entre transacciones concurrentes).
- **Cómo demostrarlo:**
  - En dominio sin base de datos: test `"cincuenta aceptaciones dejan un unico ganador"` en [`tests/ms-viajes/dominio.test.ts`](../tests/ms-viajes/dominio.test.ts#L87).
  - Contra PostgreSQL real (Docker): test `"50 aceptaciones concurrentes dejan exactamente un ganador y 49 perdedores..."` y `"un chofer no puede tener dos viajes activos (garantizado por índice único parcial)"` en [`tests/ms-viajes/postgres.test.ts`](../tests/ms-viajes/postgres.test.ts#L216-L355).
  ```powershell
  $env:DATABASE_URL = "postgresql://viajes:viajes_dev_only@localhost:5434/viajes"
  npm.cmd run build && npm.cmd run build:tests
  node --test dist-tests/tests/ms-viajes/postgres.test.js
  ```

### 3.3 Caso de cancelación simultánea a la aceptación (Sección 6.3)

- **Regla demostrada:** Si el pasajero cancela en el mismo instante en que un chofer acepta, solo son válidos dos resultados deterministas: o gana la cancelación (viaje `CANCELADO_PASAJERO`, ofertas liberadas, chofer disponible) o gana la aceptación (viaje `ASIGNADO` al chofer, y la cancelación posterior sigue las reglas de viaje asignado). Nunca queda un chofer ocupado sin viaje ni un viaje asignado sin pasajero.
- **Cómo demostrarlo:**
  - En memoria: `"la cancelacion y la aceptacion simultaneas dejan un resultado valido"` en [`tests/ms-viajes/dominio.test.ts`](../tests/ms-viajes/dominio.test.ts#L158).
  - En PostgreSQL real: `"cancelación y aceptación simultáneas terminan en un estado determinista y consistente"` en [`tests/ms-viajes/postgres.test.ts`](../tests/ms-viajes/postgres.test.ts#L357).

### 3.4 Oferta que vence y pasa al siguiente chofer con la aplicación del chofer cerrada (Sección 6.5)

- **Regla demostrada:** Cada oferta tiene una vigencia (`VIGENCIA_OFERTA_MS`, predeterminado `30000 ms`) controlada por el servidor. Un barrido periódico en [`src/ms-viajes/servidor.ts`](../src/ms-viajes/servidor.ts#L164-L173) (`ProcesarVencimientoOfertas`) marca la oferta vencida y emite la oferta al siguiente candidato aunque el chofer haya cerrado la app; si se agota la lista, el viaje pasa a `SIN_CHOFERES_DISPONIBLES`.
- **Cómo demostrarlo:**
  - Test automatizado: `"vencimiento automático en servidor vence la oferta aunque el chofer no consulte ni responda"` y `"si no hay candidatos, el viaje pasa a terminal..."` en [`tests/ms-viajes/integracion.test.ts`](../tests/ms-viajes/integracion.test.ts#L46-L75).
  - En vivo: conectar al chofer, confirmar un viaje como `ana`, cerrar inmediatamente la ventana de `carlos` y esperar a que venza `VIGENCIA_OFERTA_MS`: el viaje pasará al siguiente chofer conectado o a `SIN_CHOFERES_DISPONIBLES` sin intervención del cliente.

### 3.5 Intento de ver la ubicación de un viaje ajeno, rechazado (Sección 6.4 y Bloque 5)

- **Regla demostrada:** Solo el pasajero titular del viaje actual o el chofer asignado pueden acceder a la ubicación/seguimiento del viaje; cualquier otro pasajero o chofer recibe `403`.
- **Cómo demostrarlo:**
  - Tests automatizados:
    - [`tests/ms-flota/http.test.ts`](../tests/ms-flota/http.test.ts#L53) (`"ms-flota aplica autorizacion por recurso al consultar chofer y ubicacion"`)
    - [`tests/ms-viajes/http.test.ts`](../tests/ms-viajes/http.test.ts#L261) (`"la ubicación interna solo se publica de forma aproximada al pasajero del chofer..."`)
    - [`tests/ms-viajes/seguridad-rbac.test.ts`](../tests/ms-viajes/seguridad-rbac.test.ts#L304) (`Escenario 3 - RBAC y Usurpación de Recurso`)
    - [`tests/e2e/e2e.test.ts`](../tests/e2e/e2e.test.ts#L76) (`"E2E rechaza token ausente y viaje ajeno"`)
  - Manual con HTTP (`JWT_MODO=real`): ejecutar [`requests/seguridad-rbac.http`](../requests/seguridad-rbac.http) (Sección 3: otro pasajero consulta un viaje de Ana → `403`).

### 3.6 Carga de 500 choferes corriendo, con medición de latencia y lag antes y después (Sección 6.6 y Bloque 7)

- **Tarea pesada del proyecto:** Recepción sostenida de ubicaciones de **500 choferes cada 2 segundos (`250 req/s`)** en paralelo con búsquedas de cercanos y asignaciones de viaje.
- **Comparación implementada ([ADR 0005](adr/0005-tarea-pesada.md) y [ADR 0041](adr/0041-mantener-busqueda-haversine-postgresql.md)):**
  - **Versión ingenua (`FLOTA_BUSQUEDA_MODO=ingenua`, bloqueada en `NODE_ENV=production`):** lee toda la tabla `ubicacion_actual` sin *bounding box* SQL y filtra/calcula distancias en Node.js.
  - **Versión final optimizada (`FLOTA_BUSQUEDA_MODO=optimizada`):** prefiltra en PostgreSQL mediante *bounding box* indexado por B-Tree `(latitud, longitud)` (`idx_ubicacion_actual_estado_lat_lng`), calcula `distancia_metros` en SQL y recorta a `LIMIT 100`.
- **Instrumentación del event loop:** `monitorEventLoopDelay` de `node:perf_hooks` y uso de memoria (`rss`, `heapUsed`, `external`, `arrayBuffers`) en [`src/ms-flota/mediciones.ts`](../src/ms-flota/mediciones.ts), habilitados con [`carga/docker-compose.mediciones.yml`](../carga/docker-compose.mediciones.yml).
- **Cómo ejecutar la comparación en vivo:**

```powershell
# 1. Levantar con override de Nginx/proveedores locales + telemetría de ms-flota en modo INGENUA
$env:FLOTA_BUSQUEDA_MODO = "ingenua"
docker compose -f docker-compose.yml -f carga/docker-compose.k6.yml -f carga/docker-compose.mediciones.yml up -d --build --wait
node carga/simulador.mjs --duracion-segundos 60 --incluir-asignacion --etiqueta "ingenua-60s"

# 2. Repetir con la estrategia FINAL OPTIMIZADA
$env:FLOTA_BUSQUEDA_MODO = "optimizada"
docker compose -f docker-compose.yml -f carga/docker-compose.k6.yml -f carga/docker-compose.mediciones.yml up -d --force-recreate --wait
node carga/simulador.mjs --duracion-segundos 60 --incluir-asignacion --etiqueta "optimizada-60s"
Remove-Item Env:FLOTA_BUSQUEDA_MODO

# 3. Al terminar, restaurar el stack normal
npm.cmd run carga:grafana:down
```

Los resultados completos de 3 repeticiones, hipótesis, entorno, percentiles `p50`/`p95`/`p99`, `monitorEventLoopDelay`, RSS/heap y pruebas complementarias con `k6` están registrados en [`docs/mediciones.md`](mediciones.md).

### 3.7 Variante obligatoria A (Precio dinámico por demanda) y su condición de carrera (Sección 6.7.A)

- **Reglas implementadas:**
  - La tarifa sube según disponibilidad de choferes, solicitudes activas por zona, lluvia (con caché de 15 min) y franja horaria, aplicando límites configurables (`multiplicador_minimo` y `multiplicador_maximo`) en [`src/ms-tarifas/dominio.ts`](../src/ms-tarifas/dominio.ts).
  - La regla es configurable y versionada por `ADMINISTRADOR` mediante `GET /reglas/demanda` y `PUT /reglas/demanda`.
  - El pasajero ve el multiplicador y desglose antes de confirmar; la estimación tiene vigencia de 3 minutos y al confirmar (`POST /viajes`) el precio y el snapshot de factores quedan congelados y auditables vía `GET /viajes/:idViaje/auditoria-tarifa` (`SOPORTE` / `ADMINISTRADOR`).
- **Condición de carrera propia:** Si la demanda o la regla cambian mientras el pasajero confirma, el viaje conserva exactamente el precio y multiplicador de la estimación que vio (y nunca se recalcula al vuelo sobre viajes ya confirmados).
- **Cómo demostrarlo:**
  - Tests: [`tests/ms-tarifas/dominio.test.ts`](../tests/ms-tarifas/dominio.test.ts) (`"calcula y audita lluvia, disponibilidad, demanda y franja horaria"`, `"GestionarReglaDemanda versiona nuevas reglas sin alterar estimaciones previas..."`, `"DEV-001: CrearEstimacion aplica simulación..."`) y [`tests/ms-viajes/integracion.test.ts`](../tests/ms-viajes/integracion.test.ts#L10) (`"confirmación conserva exactamente precio e idempotencia..."`).
  - En la UI (con `MODO_DESARROLLADOR=true`, bloqueado en `NODE_ENV=production`): activar **Modo dev** en la vista de Pasajero, simular lluvia o alta demanda para observar el cambio del multiplicador en una estimación nueva, confirmar, cambiar los factores nuevamente y comprobar que el viaje confirmado mantiene el precio aceptado y su auditoría intacta.

---

## 4. Verificación de los 8 bloques comunes obligatorios (Sección 4 del enunciado)

| Bloque | Qué exige el enunciado | Implementación en Viapp | Cómo demostrarlo el día de la evaluación |
|---|---|---|---|
| **1. Proyecto, dependencias y arranque** | Node.js 22, Express, `package-lock.json`, Docker Compose y scripts `npm` reproducibles. | [`package.json`](../package.json), [`package-lock.json`](../package-lock.json), [`docker-compose.yml`](../docker-compose.yml), [`scripts/setup.mjs`](../scripts/setup.mjs), [`scripts/seed.mjs`](../scripts/seed.mjs). | Ejecutar la secuencia de clon limpio (Sección 1) y verificar scripts `setup`, `seed`, `build`, `test`, `lint`, `viajes`, `tarifas`, `flota`. |
| **2. Arquitectura hexagonal** | Dominio libre de Express/`pg`; dependencias detrás de puertos con adaptador real y en memoria; composición aislada. | `src/ms-*/dominio.ts` sin imports de infraestructura; puertos con adaptadores `*Postgres` y `*Memoria`; composición en `src/ms-*/servidor.ts`. | Ejecutar `npm.cmd run lint:arquitectura` ([`scripts/verificar-arquitectura.mjs`](../scripts/verificar-arquitectura.mjs)) y los tests unitarios de dominio sin levantar DB ni HTTP. |
| **3. Configuración y ciclo de vida** | Variables de entorno validadas al arrancar (fallo explícito), `/health` separado de `/ready`, apagado ordenado `SIGTERM`. | Validación al inicio en `src/ms-*/servidor.ts` y [`crearValidadorJwtDesdeEntorno`](../src/compartido/jwt-falso.ts#L28-L46); `/health` vs `/ready` (`SELECT 1`); `process.once("SIGTERM", cerrar)`. | 1) Arrancar sin variable obligatoria (ver comando abajo) y mostrar error claro + exit `!= 0`.<br>2) Comparar `/health` vs `/ready/*` (deteniendo `postgres`).<br>3) Enviar `SIGTERM` y revisar logs de cierre limpio. |
| **4. Manejo de errores y observabilidad** | Formato único de error sin stack traces ni SQL crudo; logs JSON; correlación asíncrona sin pasar IDs por parámetros. | [`errorHttp`](../src/ms-viajes/http.ts#L56-L74), [`manejarErrorCuerpoHttp`](../src/compartido/seguridad-http.ts), [`observabilidad.ts`](../src/compartido/observabilidad.ts) (`X-Trace-Id`, W3C `traceparent`, contexto asíncrono OTel y `registrarLogEstructurado`). | Provocar falla (`requests/fallas.http` con `docker compose stop ms-flota` o body inválido `400`/`413`) y mostrar respuesta JSON limpia + log JSON + traza en Jaeger (`http://localhost:16686/`) buscando por `X-Trace-Id` / `traceId`. |
| **5. Seguridad** | Auth JWT/sesiones, RBAC (≥3 roles), autorización por recurso (`403`/`404`), validación estricta de entrada, SQL parametrizado, rate limit `429`, encabezados/CORS, `npm audit`. | `ValidadorJwtJwks` RS256 + `auth-emulator` (`scrypt`), 4 roles RBAC, rechazo de campos extra y límites `10kb`/`20kb`, SQL parametrizado `$1..$n`, `nginx.conf` (`limit_req` `429`, CSP estricta, `X-Frame-Options`, bloqueo `/interno/*`), `cors` innecesario en mismo origen Nginx. | Ejecutar `requests/seguridad-rbac.http` (con `JWT_MODO=real`), [`tests/ms-viajes/seguridad-rbac.test.ts`](../tests/ms-viajes/seguridad-rbac.test.ts), [`tests/compartido/seguridad-http.test.ts`](../tests/compartido/seguridad-http.test.ts), [`tests/e2e/gateway-config.test.ts`](../tests/e2e/gateway-config.test.ts), [`tests/playwright/seguridad-hardening.spec.ts`](../tests/playwright/seguridad-hardening.spec.ts) y `npm.cmd audit --omit=dev`. |
| **6. Concurrencia e idempotencia** | ADR de carreras, test ≥50 pedidos concurrentes verificando estado final, idempotencia (`Clave-Idempotencia`) en creación y cobro. | [ADR 0033](adr/0033-asignacion-concurrente-postgresql.md), [ADR 0035](adr/0035-cobro-simulado-recuperable.md), `AsignadorAtomicoPostgres`, `EjecutorIdempotentePostgres` (`pg_advisory_xact_lock`). | Correr [`tests/ms-viajes/dominio.test.ts`](../tests/ms-viajes/dominio.test.ts) y [`tests/ms-viajes/postgres.test.ts`](../tests/ms-viajes/postgres.test.ts) (50 aceptaciones, cancelación concurrente, 10 confirmaciones idempotentes paralelas y cobro único). |
| **7. Event loop y tareas pesadas** | Versión ingenua vs final medida con carga sostenida, `p50`/`p95`/`p99`, req/s, `monitorEventLoopDelay` y memoria, con hipótesis y conclusión. | `FLOTA_BUSQUEDA_MODO=ingenua` vs `optimizada`, `src/ms-flota/mediciones.ts`, `carga/simulador.mjs`, `carga/k6/`, [`docs/mediciones.md`](mediciones.md). | Correr la comparativa de la sección 3.6 y mostrar las tablas y conclusiones reproducibles en [`docs/mediciones.md`](mediciones.md). |
| **8. Tests (3 niveles)** | Comando único con tests de dominio (sin DB/HTTP), integración contra PostgreSQL real y seguridad/concurrencia. | `npm.cmd test` ejecuta todos los niveles bajo `dist-tests/tests/**/*.test.js`. | Ejecutar `npm.cmd test` (y con `DATABASE_URL` + `E2E_BASE_URL` para activar PostgreSQL y Gateway), además de `npm.cmd run test:pw`. |

### Demostraciones rápidas de Bloque 3, Bloque 4 y Bloque 5

**1. Falla explícita al faltar una variable de entorno (Bloque 3):**
```powershell
# Debe fallar al instante indicando qué variable falta y salir con código != 0
node -e "const { spawnSync } = require('node:child_process'); const r = spawnSync('node', ['dist/ms-tarifas/servidor.js'], { env: { PATH: process.env.PATH, JWT_MODO: 'real' }, encoding: 'utf8' }); console.log('exit:', r.status); console.error(r.stderr);"
```

**2. Apagado ordenado ante `SIGTERM` (Bloque 3):**
```powershell
docker compose stop ms-viajes
docker compose logs ms-viajes --tail 20
docker compose start ms-viajes
```

**3. Caída controlada de dependencia, respuesta `503` y correlación en Jaeger (Bloque 4):**
Con `JWT_MODO=falso`, abrir [`requests/fallas.http`](../requests/fallas.http) en VS Code:
1. Enviar **1.3 Pasajero solicita cotización de viaje** (`201 Created`).
2. Detener `ms-flota`: `docker compose stop ms-flota`.
3. Verificar `GET http://localhost:8080/ready/flota` (`502` desde Nginx; mientras `/ready/viajes` y `/ready/tarifas` siguen en `200`) y enviar la solicitud **2.2** de `requests/fallas.http` → responde **`503 DEPENDENCIA_NO_DISPONIBLE`** sin exponer stack traces ni SQL.
4. Copiar el encabezado `X-Trace-Id` devuelto en la respuesta HTTP y comprobar la traza en rojo en <http://localhost:16686/> (`Service: ms-tarifas`, `Operation: POST /viajes/estimacion`) y los logs JSON en `docker compose logs ms-tarifas --tail 30`.
5. Recuperar Flota: `docker compose start ms-flota` y comprobar `Invoke-RestMethod http://localhost:8080/ready/flota`.

**4. Pruebas de seguridad, RBAC y rate limit (Bloque 5):**
Con `JWT_MODO=real`, abrir [`requests/seguridad-rbac.http`](../requests/seguridad-rbac.http) y ejecutar primero **0.5, 0.6 y 0.7** para emitir tokens RS256 actuales y luego las secciones **1 a 4**:
- `200 / 201`: acceso válido por rol.
- `401`: sin token, token adulterado (`0.8`) o expirado (`0.9`).
- `403`: rol incorrecto (ej. pasajero invocando operación de chofer o chofer consultando reglas de tarifa) o acceso a un viaje ajeno.
- `404`: rutas internas (`/interno/*`, `/estimaciones/*`) bloqueadas por Nginx.
- Encabezados de seguridad y CSP en `/health` (`X-Content-Type-Options`, `X-Frame-Options: DENY`, `Content-Security-Policy`) y verificación de dependencias con `npm.cmd audit --omit=dev`.

---

## 5. Artefactos de proceso, ataque cruzado y defensa oral (Secciones 7, 8, 9 y 10)

### 5.1 Mapa de documentación obligatoria (Secciones 2.5 y 7)

| Requisito del PDF | Archivo en el repositorio | Contenido cubierto |
|---|---|---|
| README principal | [`README.md`](../README.md) | Descripción en 5 líneas, clon limpio, comandos, roles/cuentas de prueba e índice. |
| Modelo de dominio | [`docs/modelo.md`](modelo.md) | Entidades, máquinas de estado, invariantes y diagrama. |
| Contrato de API | [`docs/api.md`](api.md) | Endpoints públicos e internos, códigos HTTP, respuestas y sobres de error. |
| ADRs (mínimo 6 con alternativas descartadas) | [`docs/adr/`](adr/README.md) | Incluye los 5 obligatorios ([0001](adr/0001-modulos.md) módulos, [0002](adr/0002-persistencia.md) persistencia, [0003](adr/0003-autorizacion.md) autorización, [0004](adr/0004-asignacion.md)/[0033](adr/0033-asignacion-concurrente-postgresql.md) asignación concurrente, [0005](adr/0005-tarea-pesada.md)/[0041](adr/0041-mantener-busqueda-haversine-postgresql.md) tarea pesada) + [0006](adr/0006-precio-dinamico.md)/[0021](adr/0021-regla-inicial-precio-dinamico.md) (Variante A), [0042](adr/0042-websocket-tiempo-real.md) (WebSocket) y decisiones complementarias. |
| Informe de medición | [`docs/mediciones.md`](mediciones.md) | Hipótesis previas con números, entorno, comandos reproducibles, tablas de 3 repeticiones (`p50`/`p95`/`p99`, event loop, RSS/heap) y conclusiones. |
| Bitácora de ataque cruzado | [`docs/ataque.md`](ataque.md) | Guía de entorno reproducible, alcance permitido/prohibido y registro estructurado de intentos y respuestas. |
| Historial de trabajo | Historial Git del repositorio | Commits distribuidos de los tres integrantes y pull requests revisados. |

### 5.2 Entorno para fase de ataque cruzado (Sección 8)

Cuando corresponda exponer el entorno para evaluación de caja negra:
1. Configurar `JWT_MODO=real` en `.env` y levantar con `docker compose up -d --build --wait`.
2. Exponer únicamente el gateway (`http://localhost:8080`) y, si se proveen tokens de prueba, el emulador (`http://localhost:9099` / `/auth/token`), manteniendo PostgreSQL y puertos internos cerrados.
3. Registrar tanto los ataques realizados como los hallazgos recibidos (causa raíz, commit de corrección y test automatizado de regresión) en [`docs/ataque.md`](ataque.md).

---

## 6. Diagnóstico rápido si algo falla

- `docker compose ps`: comprobar que los 7 contenedores figuren activos o `healthy`.
- `docker compose logs ms-viajes ms-tarifas ms-flota auth-emulator`: revisar errores de inicio, variables de entorno o logs JSON.
- Error `401 TOKEN_INVALIDO`: verificar que `JWT_MODO` en `.env` coincida con el tipo de token usado (`real` para `/auth/login`, `/auth/token` y `test:pw:demo`; `falso` para tokens `falso.*` de `flujo-e2e.http` y `fallas.http`) y recrear `ms-viajes`, `ms-tarifas` y `ms-flota`.
- Error `No hay chofer disponible`: iniciar sesión como `carlos`, habilitar ubicación y conectarlo, o comprobar que su ubicación sea reciente y no tenga un viaje activo previo.
- Más detalle técnico de contratos y arquitectura: [`docs/api.md`](api.md), [`docs/modelo.md`](modelo.md), [`docs/temas-catedra.md`](temas-catedra.md), [`docs/demo-microservicios.md`](demo-microservicios.md) y [`docs/demo-observabilidad.md`](demo-observabilidad.md).
