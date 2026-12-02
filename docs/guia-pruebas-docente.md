# Guía Completa de Emulación y Pruebas — Viapp (TP Final Programación IV)

Esta guía está diseñada para que cualquier evaluador pueda clonar el repositorio, emular todo el entorno localmente con un solo comando y probar **cada funcionalidad de la aplicación** (interfaz web por rol, API HTTP, WebSockets, seguridad, concurrencia, resiliencia, observabilidad y carga), alineada al **Trabajo Práctico Final Integrador de Programación IV (UTN FRRe, Ciclo 2026)**:

- **Comisión 1:** Plataforma de viajes (`ms-viajes`, `ms-tarifas`, `ms-flota`, gateway Nginx y emulador OIDC/JWKS).
- **Grupo 1:** Echeverría Maximiliano Joel, Borchichi Valentino y Navarro Fabio Ignacio.
- **Variante obligatoria asignada:** **A — Precio dinámico por demanda**.

> Todas las reglas de negocio, validaciones, cálculo tarifario, concurrencia y controles de acceso residen en los microservicios del backend. La interfaz web ([`web/`](../web/)) consume directamente el gateway Nginx en `http://localhost:8080`.

---

## 1. Arquitectura emulada y secuencia de clon limpio

### Qué emula el stack local al levantar Docker Compose

Al ejecutar `docker compose up --build -d --wait` se levantan **7 contenedores** en una red privada:

| Contenedor | Puerto en host | Rol en la emulación |
|---|---|---|
| `nginx` | **`8080`** | Único punto de entrada público: sirve la SPA React/Tailwind compilada (`/`), enruta los endpoints hacia los 3 microservicios, proxea WebSockets (`/tiempo-real`, `/ws`), aplica CSP/rate limit y bloquea rutas internas (`/interno/*`, `/estimaciones/*`). |
| `auth-emulator` | **`9099`** | Emulador local de identidad OIDC/JWKS: expone claves públicas RSA (`/.well-known/jwks.json`), login real usuario/contraseña (`POST /auth/login`), registro (`POST /auth/registro`) y emisión directa de tokens RS256 para pruebas. |
| `jaeger` | **`16686`** | Interfaz web y colector OTLP para inspeccionar trazas distribuidas entre microservicios. |
| `postgres` | *Solo interno (`5432`)* | Base relacional con esquemas separados (`flota`, `tarifa`, `viajes`). No se expone al host para mantener cerrados los servicios internos; los comandos de pruebas contra DB se ejecutan dentro de la misma red Docker. |
| `ms-viajes` | *Interno (`3000`)* | Ciclo de vida de viajes, ofertas, vencimientos automáticos, asignación atómica, cobros, idempotencia y WebSocket. |
| `ms-tarifas` | *Interno (`3001`)* | Reglas dinámicas versionadas, estimación con multiplicadores, geocodificación, rutas y clima. |
| `ms-flota` | *Interno (`3002`)* | Choferes, habilitación, vehículos, disponibilidad, ubicación GPS en tiempo real y búsqueda cercana. |

### Requisitos en la máquina evaluadora

- **Docker Desktop** iniciado (con `docker compose`).
- **Node.js 22 LTS** (`engines.node: ">=22"` en [`package.json`](../package.json#L38-L40)) y `npm`.
- **Git** (y opcionalmente **VS Code + extensión REST Client** para `requests/*.http` y **Google Chrome** para la demo visual de Playwright).

Todos los comandos siguientes se ejecutan en **PowerShell** desde la raíz `repo-appweb-viajes-grupo1`.

### Paso 1: Clonar, copiar `.env` y elegir modo de autenticación

```powershell
git clone https://github.com/FabioIgnacioNavarro/repo-appweb-viajes-grupo1.git
cd repo-appweb-viajes-grupo1
Copy-Item .env.example .env
```

> **Regla clave sobre `JWT_MODO` en `.env`:**
> - **`JWT_MODO=falso`** (valor por defecto en `.env.example`): pensado para pruebas rápidas de desarrollo, `npm.cmd run test:e2e`, [`requests/flujo-e2e.http`](../requests/flujo-e2e.http) y [`requests/fallas.http`](../requests/fallas.http) (usan tokens `falso.*`).
> - **`JWT_MODO=real`**: obligatorio para **probar la app web completa con login real/registro**, tokens RS256 de `auth-emulator`, [`requests/seguridad-rbac.http`](../requests/seguridad-rbac.http), `npm.cmd run test:pw:demo` y ataque cruzado.
> - Si cambiás `JWT_MODO` en `.env`, recreá los microservicios con:
>   ```powershell
>   docker compose up -d --force-recreate --wait ms-viajes ms-tarifas ms-flota
>   ```

### Paso 2: Validar, compilar y levantar los 7 servicios

```powershell
docker compose config --quiet
docker compose up --build -d --wait
docker compose ps
```

Al crearse el volumen `postgres_data` por primera vez, PostgreSQL aplica automáticamente `src/ms-flota/schema.sql`, `src/ms-tarifas/schema.sql` y `src/ms-viajes/schema.sql` junto con los datos iniciales (`carlos` habilitado con vehículo `AA123BB`, zona `resistencia` y regla tarifaria v1).

Comprobar salud y disponibilidad pública:

```powershell
Invoke-RestMethod http://localhost:8080/health
Invoke-RestMethod http://localhost:8080/ready/viajes
Invoke-RestMethod http://localhost:8080/ready/tarifas
Invoke-RestMethod http://localhost:8080/ready/flota
```

Las cuatro consultas deben devolver HTTP `200`.

### Paso 3: Instalar dependencias y correr las suites automatizadas

```powershell
npm.cmd ci
npm.cmd run lint
npm.cmd test
npm.cmd run test:carga
npm.cmd run test:pw
```

- `npm.cmd run lint`: ESLint, verificación de fronteras hexagonales (`scripts/verificar-arquitectura.mjs`) y chequeo de tipos TypeScript (`server`, `tests`, `web`).
- `npm.cmd test`: compila todo y ejecuta la suite unitaria, dominio, seguridad, concurrencia e integración en memoria.
- `npm.cmd run test:carga`: valida las utilidades del simulador de carga.
- `npm.cmd run test:pw`: ejecuta los escenarios Playwright de UI, roles, viewports responsive, WebSocket, accesibilidad y CSP (levanta Vite y servidor demo en memoria automáticamente).

#### Suites contra el PostgreSQL real y el Gateway de Docker Compose

Como `postgres` solo escucha en la red interna de Docker (`postgres:5432`), ejecutá los tests reales de PostgreSQL usando un contenedor Node transitorio sobre la misma red:

```powershell
# 1. Integración real contra PostgreSQL de Compose (concurrencia 50x, idempotencia, invariantes SQL, flota y tarifas)
docker run --rm --network repo-appweb-viajes-grupo1_default -v "${PWD}:/work" -w /work `
  -e DATABASE_URL=postgresql://viajes:viajes_dev_only@postgres:5432/viajes `
  node:22-bookworm-slim node --test --test-concurrency=1 `
  dist-tests/tests/ms-flota/postgres.test.js `
  dist-tests/tests/ms-tarifas/postgres.test.js `
  dist-tests/tests/ms-viajes/postgres.test.js `
  dist-tests/tests/ms-viajes/schema.test.js

# 2. E2E HTTP/WS contra el Gateway Nginx (requiere JWT_MODO=falso activo en Compose)
$env:E2E_BASE_URL = "http://localhost:8080"
npm.cmd run test:e2e
Remove-Item Env:E2E_BASE_URL
```

> **Nota si reutilizás un volumen Docker antiguo:** `docker compose down -v` reinicia la base limpia; si preferís conservar datos existentes y asegurar migraciones recientes, ejecutá:
> ```powershell
> Get-Content -Raw .\src\ms-tarifas\migraciones\001-regla-inicial.sql | docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U viajes -d viajes
> ```
> y la migración de `viajes.cobro` indicada en el [`README.md`](../README.md#L90-L104).

---

## 2. Cuentas de prueba y modos de acceso

El emulador local (`auth-emulator` en [`src/emulador-auth/servidor.ts`](../src/emulador-auth/servidor.ts)) incluye cuatro cuentas semilla reproducibles (deshabilitadas automáticamente si `NODE_ENV=production`). Contraseña predeterminada: `ViajesDemo2026!`.

| Usuario | Email | Rol | UUID (`sub` / `id_usuario`) | Qué permite probar |
|---|---|---|---|---|
| `ana` | `ana@viajes.local` | `PASAJERO` | `22222222-2222-4222-8222-222222222222` | Autocompletar direcciones, cotizar, confirmar viaje, cancelar según estado, seguir recorrido WS y ver recibo. |
| `carlos` | `carlos@viajes.local` | `CHOFER` | `11111111-1111-4111-8111-111111111111` | Habilitado con vehículo `AA123BB`; reportar ubicación, conectarse, aceptar/rechazar ofertas, avanzar etapas y cobrar. |
| `lucia` | `lucia@viajes.local` | `SOPORTE` | `44444444-4444-4444-8444-444444444444` | Supervisar viajes globales con filtros/paginación y abrir auditoría inmutable de tarifa. |
| `martin` | `martin@viajes.local` | `ADMINISTRADOR` | `99999999-9999-4999-8999-999999999999` | Navegar todas las vistas, publicar reglas versionadas de demanda, registrar/habilitar choferes y registrar/asignar vehículos. |

---

## 3. Catálogo completo de pruebas funcionales en la App Web ("Todo lo que hace Viapp")

Antes de comenzar las pruebas visuales en navegador, configurá `JWT_MODO=real` en `.env` y recreá los microservicios:

```powershell
# En .env cambiar JWT_MODO=falso por JWT_MODO=real
docker compose up -d --force-recreate --wait ms-viajes ms-tarifas ms-flota
```

Abrí <http://localhost:8080/> en tu navegador.

### 3.1 Login, registro público, controles globales y guardas RBAC (`#/login`)

1. **Login real RS256:** iniciá sesión con `ana` / `ViajesDemo2026!` → redirige a `#/pasajero` y el badge superior muestra `PASAJERO` y el estado WebSocket `En vivo`.
2. **Registro de nuevo usuario (`POST /auth/registro`):**
   - Cerrá sesión (botón **Salir**).
   - Desplegá **¿No tenés cuenta? Registrar pasajero o chofer**, completá usuario (ej. `laura`), nombre, contraseña (mínimo 6 caracteres) y elegí rol **Pasajero** o **Chofer**.
   - Pulsá **Crear cuenta**: si es `Chofer`, el sistema crea la cuenta y muestra el aviso de que requiere habilitación de un administrador.
   - Si intentás pulsar **Iniciar y conectarse** con ese chofer nuevo sin habilitarlo ni asignarle vehículo, `ms-flota` lo rechaza (`CHOFER_NO_HABILITADO` / `CHOFER_SIN_VEHICULO_ACTIVO`).
3. **Tema claro/oscuro y Modo dev:**
   - En la barra superior, alterná el ícono de luna/sol (**Cambiar a modo oscuro / claro**) y comprobá que persiste.
   - El botón **Modo dev** habilita herramientas de prueba solo cuando `MODO_DESARROLLADOR=true` (en login muestra los accesos rápidos con tarjetas por rol y el campo **Ingresar con Token JWT propio (OIDC)**; en Pasajero habilita el simulador de tarifa). En `NODE_ENV=production` todo esto queda bloqueado.
4. **Guardas RBAC en el frontend:** iniciando sesión como `ana` (`PASAJERO`) y navegando manualmente a `http://localhost:8080/#/admin` o `#/operador`, la app bloquea el acceso y muestra la pantalla de acceso no autorizado (`#/no_autorizado`).

### 3.2 Funcionalidades del Pasajero (`ana`, `#/pasajero`)

1. **Autocompletado y mapa interactivo:**
   - En **Tu recorrido**, escribí en **Origen** y **Destino** (ej. `"Plaza 25 de Mayo, Resistencia"` y `"Campus UNNE, Resistencia"`) y seleccioná una sugerencia del desplegable (`/tarifas/autocompletar`), o hacé clic / arrastrá los pines en el mapa (`Leaflet`, `/tarifas/geocodificacion-inversa`).
   - Probá el botón **Centrar mapa** sobre el visor del mapa.
2. **Estimación de tarifa dinámica (`POST /viajes/estimacion`):**
   - Al completar origen y destino, el mapa dibuja la polilínea de ruta y muestra **Distancia**, **Duración aprox.**, **Precio estimado** (ARS sin centavos) y la cuenta regresiva **`Este precio vence en 3:00`**.
   - Activando **Modo dev** en el header aparecen la etiqueta de zona/versión de regla, el multiplicador (`×...`), **Factores del precio** y el panel desplegable **Modo Desarrollador** (**Mostrar controles**) donde podés cambiar hora del día, activar lluvia (`llueve`), cantidad de choferes disponibles y solicitudes activas para ver cómo recalcula el servidor.
3. **Confirmación con precio congelado (`POST /viajes`):**
   - Pulsá **Confirmar viaje**. El viaje pasa a estado confirmado y muestra: *"El precio y sus factores se mantienen congelados desde la confirmación."*
   - Si volvés a cambiar el simulador de lluvia o el admin publica una nueva regla después de confirmar, este viaje **no modifica su precio**.
4. **Cancelación antes de iniciar (`POST /viajes/:idViaje/cancelacion`):**
   - Mientras el viaje esté en estado `solicitado`, `asignado` o `chofer_en_camino`, el botón **Cancelar viaje** está habilitado y permite cancelarlo.
   - Una vez que el chofer inicia el viaje (`en_curso`), el botón pasa a estar deshabilitado (un pasajero no puede cancelar un viaje ya en curso).
5. **Seguimiento en tiempo real, recibo y nuevo viaje:**
   - Con un chofer conectado moviéndose o avanzando etapas, observá el pin `C` del chofer actualizarse en el mapa y las transiciones de estado sin recargar la página (WebSocket `/tiempo-real`).
   - Al finalizar el chofer, aparece **Viaje finalizado** junto con el bloque **Recibo del viaje** (`Pago confirmado`) y el botón **Pedir nuevo viaje**, que limpia la vista para cotizar otro recorrido.

### 3.3 Funcionalidades del Chofer (`carlos`, `#/chofer`)

1. **Ubicación GPS automática o por dirección:**
   - Al ingresar como `carlos`, la vista intenta detectar GPS por navegador (`navigator.geolocation`) y resuelve la dirección por geocodificación inversa (`/tarifas/geocodificacion-inversa`), o permite escribir una dirección manual en **Dirección actual** con autocompletado y enviarla.
2. **Disponibilidad en vivo (`PATCH /choferes/yo/disponibilidad`):**
   - Pulsá **Iniciar y conectarse** (cambia a **Conectado (Desconectarse)**). Mientras está conectado o en viaje, envía su posición periódicamente a `POST /choferes/yo/ubicacion`.
3. **Recepción de ofertas y decisión atómica (`Aceptar` / `Rechazar`):**
   - Cuando `ana` confirma un viaje cercano, aparece una ventana emergente con los datos de origen/destino, importe estimado y cuenta regresiva de vigencia:
     - **Aceptar:** asigna el viaje atómicamente al chofer (`asignado`).
     - **Rechazar:** registra rechazo (`POST /choferes/yo/ofertas/:idOferta/rechazo`) y el viaje continúa al siguiente chofer disponible (o pasa a `sin_choferes_disponibles` si no hay más candidatos).
4. **Avance secuencial del viaje y cobro:**
   - Seguí los botones habilitados en orden estricto: **`1. Chofer en Camino`** → **`2. Iniciar Viaje`** → **`3. Finalizar y confirmar pago`**.
   - Al finalizar, muestra el bloque **Recibo de Cobro Generado** con el estado e importe exacto congelado.
   - En el **Historial de viajes** del chofer podés consultar recorridos cerrados y usar **"Ver o completar recibo"** para verificar o recuperar el recibo si hubiera quedado pendiente.

### 3.4 Panel de Soporte / Operador (`lucia`, `#/operador`)

1. **KPIs y listado global (`GET /viajes`):** al entrar como `lucia`, visualizás los contadores (**Total filtrado**, **En página actual**, **Activos visibles**) y la tabla global de viajes de toda la plataforma.
2. **Filtros y paginación:** filtrá por **Estado del viaje**, rango de fechas (**Desde (UTC)** / **Hasta (inclusive)**), cantidad por página (`10`, `20`, `50`) y recorré páginas con **Anterior** / **Siguiente**.
3. **Auditoría inmutable de tarifa (`GET /viajes/:idViaje/auditoria-tarifa`):** en cualquier fila, pulsá **Auditar tarifa** para abrir el modal con el precio confirmado congelado, versión de regla (`Regla vX · Inmutable`), multiplicador exacto, ID de estimación y los valores exactos de **Zona**, **Franja horaria**, **Solicitudes / Choferes**, **Clima** y los 4 factores aplicados.

### 3.5 Panel de Administrador (`martin`, `#/admin`)

1. **Navegación global y salud de microservicios:** en el header aparecen los accesos directos (`Pasajero`, `Chofer`, `Operador`, `Admin`) y en el panel superior la salud en tiempo real de `ms-viajes`, `ms-tarifas` y `ms-flota` (`/ready/*`).
2. **Reglas versionadas de precio dinámico (`GET` / `PUT /reglas/demanda`):**
   - Modificá **Multiplicador mínimo/máximo**, **Factor con/sin lluvia**, los 5 **Multiplicadores por franja horaria**, los tramos de **Curva de demanda por zona** (con `+ Agregar tramo` / `Quitar`) y la **Curva por disponibilidad**.
   - Pulsá **Publicar nueva versión**: crea una nueva versión inmutable en PostgreSQL con el autor del JWT y actualiza la tabla **Historial de versiones de la regla** sin alterar estimaciones o viajes ya creados.
3. **Gestión completa de Flota (`ms-flota`):**
   - **Registrar chofer (`POST /choferes`):** ingresá el UUID de usuario de un chofer nuevo y pulsá **Registrar chofer**.
   - **Registrar vehículo (`POST /vehiculos`):** cargá patente, tipo, marca, modelo, año, color y capacidad, y pulsá **Registrar vehículo**.
   - **Asignar vehículo (`PUT /choferes/:id/vehiculo`) y Habilitar/Inhabilitar (`PATCH /choferes/:id/habilitacion`):** en la lista **Choferes registrados**, seleccioná el vehículo en el desplegable, pulsá **Asignar vehículo** y luego **Habilitar chofer**. A partir de ese instante ese chofer ya puede conectarse y recibir ofertas en `#/chofer`.

---

## 4. Las 7 demostraciones obligatorias de la Comisión 1 (Sección 6.8 del enunciado)

Además del recorrido manual anterior, cada escenario exigido para Plataforma de Viajes se comprueba de forma reproducible así:

### 4.1 Ciclo completo de un viaje con seguimiento en tiempo real y cobro

- **Opción A — Demo visual automatizada en Chrome (Playwright, requiere `JWT_MODO=real` y sin viaje activo previo en `ana` ni `carlos`):**
  ```powershell
  npm.cmd run test:pw:demo
  ```
  Abre dos ventanas maximizadas con sesiones RS256 reales (`carlos` y `ana`), conecta a `carlos` por GPS, cotiza de Plaza 25 de Mayo al Campus UNNE, confirma congelando el precio, entrega la oferta por WebSocket, mueve en vivo el pin `C` sobre la polilínea calculada y cierra con cobro confirmado.
- **Opción B — Flujo HTTP paso a paso (con `JWT_MODO=falso`, incluye primer cobro fallido + reintento idempotente):**
  Ejecutar en orden las solicitudes de [`requests/flujo-e2e.http`](../requests/flujo-e2e.http) en VS Code con **REST Client**, copiando `id_estimacion`, `id_oferta` e `id_viaje` donde indica el archivo.

### 4.2 Test de 50 aceptaciones simultáneas sobre el mismo viaje (Sección 6.3 y Bloque 6)

- **Regla:** `AsignadorAtomicoPostgres` ([`src/ms-viajes/postgres.ts`](../src/ms-viajes/postgres.ts)) bloquea en orden fijo primero el viaje (`SELECT ... FOR UPDATE`), luego la oferta y aplica un índice único parcial en PostgreSQL garantizando 1 solo ganador y que un chofer no pueda tener dos viajes activos ([ADR 0033](adr/0033-asignacion-concurrente-postgresql.md)).
- **Comprobación automatizada:**
  - En memoria: `npm.cmd test` → `"cincuenta aceptaciones dejan un unico ganador"` ([`tests/ms-viajes/dominio.test.ts`](../tests/ms-viajes/dominio.test.ts#L87)).
  - En PostgreSQL real (usando el comando Docker de red interna de la Sección 1): `"50 aceptaciones concurrentes dejan exactamente un ganador y 49 perdedores..."` ([`tests/ms-viajes/postgres.test.ts`](../tests/ms-viajes/postgres.test.ts#L216)).

### 4.3 Caso de cancelación simultánea a la aceptación (Sección 6.3)

- **Regla:** Si pasajero cancela y chofer acepta en el mismo instante, solo puede prevalecer un resultado consistente (`CANCELADO_PASAJERO` con chofer libre, o `ASIGNADO` al chofer), sin estados partidos.
- **Comprobación:**
  - En memoria: `"la cancelacion y la aceptacion simultaneas dejan un resultado valido"` ([`tests/ms-viajes/dominio.test.ts`](../tests/ms-viajes/dominio.test.ts#L158)).
  - En PostgreSQL real: `"cancelación y aceptación simultáneas terminan en un estado determinista y consistente"` ([`tests/ms-viajes/postgres.test.ts`](../tests/ms-viajes/postgres.test.ts#L357)).

### 4.4 Oferta que vence y pasa al siguiente chofer con la app cerrada (Sección 6.5)

- **Regla:** `ProcesarVencimientoOfertas` en [`src/ms-viajes/servidor.ts`](../src/ms-viajes/servidor.ts#L164-L173) barre ofertas expiradas cada intervalo aunque ningún chofer consulte ni esté conectado, vence la oferta y ofrece automáticamente el viaje al siguiente candidato disponible (o pasa el viaje a `SIN_CHOFERES_DISPONIBLES`).
- **Comprobación:**
  - Automatizada: `"vencimiento automático en servidor vence la oferta aunque el chofer no consulte..."` en [`tests/ms-viajes/integracion.test.ts`](../tests/ms-viajes/integracion.test.ts#L46-L75).
  - En vivo: conectar a `carlos`, confirmar un viaje como `ana`, cerrar la ventana de `carlos` inmediatamente y esperar `VIGENCIA_OFERTA_MS` (`30s` por defecto): el viaje pasa al siguiente chofer o a `sin_choferes_disponibles` sin acción del cliente.

### 4.5 Intento de ver la ubicación de un viaje ajeno, rechazado `403` (Sección 6.4 y Bloque 5)

- **Regla:** Solo el pasajero titular o el chofer asignado pueden consultar el viaje o la ubicación aproximada; cualquier actor ajeno recibe `403`.
- **Comprobación:**
  - Automatizada: [`tests/ms-flota/http.test.ts`](../tests/ms-flota/http.test.ts#L53), [`tests/ms-viajes/http.test.ts`](../tests/ms-viajes/http.test.ts#L261), [`tests/ms-viajes/seguridad-rbac.test.ts`](../tests/ms-viajes/seguridad-rbac.test.ts#L304) y [`tests/e2e/e2e.test.ts`](../tests/e2e/e2e.test.ts#L76).
  - Manual con HTTP (`JWT_MODO=real`): ejecutar [`requests/seguridad-rbac.http`](../requests/seguridad-rbac.http) (Sección 3).

### 4.6 Carga de 500 choferes, comparación ingenua vs. optimizada y Grafana + k6 (Sección 6.6 y Bloque 7)

- **Tarea pesada:** 500 choferes enviando ubicación cada 2s (`250 req/s`) en paralelo con búsquedas, sondas y flujo integrado de solicitud hasta asignación ([ADR 0005](adr/0005-tarea-pesada.md), [ADR 0041](adr/0041-mantener-busqueda-haversine-postgresql.md)).
  - **Ingenua (`FLOTA_BUSQUEDA_MODO=ingenua`, bloqueada en producción):** lee toda `ubicacion_actual` y calcula Haversine/ordenamiento en Node.js.
  - **Optimizada (`FLOTA_BUSQUEDA_MODO=optimizada`):** prefiltra con *bounding box* indexado B-Tree en PostgreSQL, calcula distancia en SQL y aplica `LIMIT 100`.
- **Cómo reproducir la comparativa (`ingenua` vs `optimizada` + asignación):**
  ```powershell
  $env:FLOTA_BUSQUEDA_MODO = "ingenua"
  docker compose -f docker-compose.yml -f carga/docker-compose.k6.yml -f carga/docker-compose.mediciones.yml up -d --build --wait
  node carga/simulador.mjs --duracion-segundos 60 --incluir-asignacion --etiqueta "ingenua-60s"

  $env:FLOTA_BUSQUEDA_MODO = "optimizada"
  docker compose -f docker-compose.yml -f carga/docker-compose.k6.yml -f carga/docker-compose.mediciones.yml up -d --force-recreate --wait
  node carga/simulador.mjs --duracion-segundos 60 --incluir-asignacion --etiqueta "optimizada-60s"
  Remove-Item Env:FLOTA_BUSQUEDA_MODO
  npm.cmd run carga:grafana:down
  ```
- **Cómo ejecutar la prueba de estrés `k6` de 100 usuarios viendo métricas en vivo en Grafana:**
  ```powershell
  npm.cmd run carga:k6:demo
  ```
  Levanta Prometheus + Grafana, abre <http://localhost:3300> con el tablero provisionado, ejecuta `k6` (`carga/k6/carga-100-usuarios.js`) y restaura automáticamente Nginx y `ms-tarifas` al presionar Enter. Tablas y resultados en [`docs/mediciones.md`](mediciones.md).

### 4.7 Variante obligatoria A (Precio dinámico) y su condición de carrera (Sección 6.7.A)

- **Reglas:** Disponibilidad, demanda por zona, lluvia (caché 15 min) y franja horaria, acotados por `[multiplicador_minimo, multiplicador_maximo]`, con estimación válida por 3 minutos (`409 ESTIMACION_VENCIDA` si expira) y congelamiento al confirmar (`POST /viajes`).
- **Condición de carrera propia:** Si cambia el clima, la demanda o la versión de regla entre la estimación y la confirmación (o después), el viaje confirmado conserva exactamente el precio y snapshot aceptados ([`tests/ms-tarifas/dominio.test.ts`](../tests/ms-tarifas/dominio.test.ts), [`tests/ms-viajes/integracion.test.ts`](../tests/ms-viajes/integracion.test.ts#L10)).

---

## 5. Verificación de los 8 bloques comunes obligatorios (Sección 4 del enunciado)

| Bloque | Qué exige el enunciado | Implementación en Viapp | Cómo verificarlo |
|---|---|---|---|
| **1. Proyecto, dependencias y arranque** | Node.js 22, Express, `package-lock.json`, Docker Compose y scripts `npm` reproducibles. | [`package.json`](../package.json), [`package-lock.json`](../package-lock.json), [`docker-compose.yml`](../docker-compose.yml), [`scripts/setup.mjs`](../scripts/setup.mjs), [`scripts/seed.mjs`](../scripts/seed.mjs). | Seguir la Sección 1 (clon limpio + `docker compose up --build -d --wait`) y validar los scripts en `package.json`. |
| **2. Arquitectura hexagonal** | Dominio libre de Express/`pg`; puertos con adaptador real y en memoria; composición aislada. | `src/ms-*/dominio.ts` sin imports de infraestructura; puertos `*Postgres` y `*Memoria`; composición en `src/ms-*/servidor.ts`. | Ejecutar `npm.cmd run lint:arquitectura` y `npm.cmd test` (dominio corre sin levantar DB ni HTTP). |
| **3. Configuración y ciclo de vida** | Variables obligatorias validadas al iniciar, `/health` separado de `/ready`, apagado limpio `SIGTERM`. | Validación de arranque en `src/ms-*/servidor.ts` y [`jwt-falso.ts`](../src/compartido/jwt-falso.ts#L28-L46); `/ready` ejecuta `SELECT 1`; `process.once("SIGTERM", cerrar)`. | 1) Arrancar sin variable obligatoria (comando abajo).<br>2) Detener `postgres` y comparar `/health` (`200`) vs `/ready/*` (`503`).<br>3) `docker compose stop ms-viajes` y revisar logs de cierre. |
| **4. Manejo de errores y observabilidad** | Formato único sin stack traces ni SQL; logs JSON; correlación asíncrona sin pasar IDs a mano. | [`errorHttp`](../src/ms-viajes/http.ts#L56-L74), [`seguridad-http.ts`](../src/compartido/seguridad-http.ts), [`observabilidad.ts`](../src/compartido/observabilidad.ts) (`X-Trace-Id`, W3C `traceparent`, OTel y logs JSON). | Ejecutar [`requests/fallas.http`](../requests/fallas.http) deteniendo `ms-flota` y comprobar `503` limpio + logs JSON + traza roja en Jaeger (`http://localhost:16686/`). |
| **5. Seguridad** | Auth JWT, RBAC (≥3 roles), autorización por recurso (`403`/`404`), validación estricta, SQL parametrizado, rate limit `429`, headers/CORS, `npm audit`. | `ValidadorJwtJwks` RS256 + `auth-emulator`, 4 roles RBAC, límites `10kb`/`20kb`, rechazo de campos extra, SQL `$1..$n`, `nginx.conf` (`limit_req`, CSP estricta, bloqueo `/interno/*`). | Correr [`requests/seguridad-rbac.http`](../requests/seguridad-rbac.http) (`JWT_MODO=real`), [`seguridad-rbac.test.ts`](../tests/ms-viajes/seguridad-rbac.test.ts), [`seguridad-hardening.spec.ts`](../tests/playwright/seguridad-hardening.spec.ts) y `npm.cmd audit --omit=dev`. |
| **6. Concurrencia e idempotencia** | ADR de carreras, test ≥50 pedidos concurrentes, idempotencia (`Clave-Idempotencia`) en creación y cobro. | [ADR 0033](adr/0033-asignacion-concurrente-postgresql.md), [ADR 0035](adr/0035-cobro-simulado-recuperable.md), `AsignadorAtomicoPostgres`, `EjecutorIdempotentePostgres` (`pg_advisory_xact_lock`). | Correr [`tests/ms-viajes/dominio.test.ts`](../tests/ms-viajes/dominio.test.ts) y el comando PostgreSQL de la Sección 1 sobre [`tests/ms-viajes/postgres.test.ts`](../tests/ms-viajes/postgres.test.ts). |
| **7. Event loop y tareas pesadas** | Versión ingenua vs final medida con carga sostenida, `p50`/`p95`/`p99`, req/s, `monitorEventLoopDelay` y memoria. | `FLOTA_BUSQUEDA_MODO`, `src/ms-flota/mediciones.ts`, `carga/simulador.mjs`, `carga/k6/`, [`docs/mediciones.md`](mediciones.md). | Ejecutar los pasos de la Sección 4.6 y verificar las tablas comparativas en [`docs/mediciones.md`](mediciones.md). |
| **8. Tests (3 niveles)** | Comando único con tests de dominio, integración real PostgreSQL y seguridad/concurrencia. | `npm.cmd test` + ejecución de `postgres.test.js` contra Compose PostgreSQL + `test:e2e` + `test:pw`. | Seguir el Paso 3 de la Sección 1. |

### Comprobaciones rápidas de Bloque 3 y Bloque 4

**1. Falla explícita al faltar variable obligatoria (Bloque 3):**
```powershell
node -e "const { spawnSync } = require('node:child_process'); const r = spawnSync('node', ['dist/ms-tarifas/servidor.js'], { env: { PATH: process.env.PATH, JWT_MODO: 'real' }, encoding: 'utf8' }); console.log('exit:', r.status); console.error(r.stderr);"
```

**2. Apagado ordenado `SIGTERM` (Bloque 3):**
```powershell
docker compose stop ms-viajes
docker compose logs ms-viajes --tail 20
docker compose start ms-viajes
```

**3. Caída controlada de dependencia (`503`) y traza roja en Jaeger (Bloque 4, con `JWT_MODO=falso`):**
1. Abrir [`requests/fallas.http`](../requests/fallas.http) en VS Code y ejecutar **1.3** (`201 Created`).
2. Detener Flota: `docker compose stop ms-flota`.
3. Comprobar `GET http://localhost:8080/ready/flota` (`502`, mientras `/ready/viajes` y `/ready/tarifas` siguen `200`) y ejecutar **2.2** → responde **`503 DEPENDENCIA_NO_DISPONIBLE`** sin stack traces ni SQL.
4. Copiar el `X-Trace-Id` de la respuesta y buscarlo en <http://localhost:16686/> (`Service: ms-tarifas`) + `docker compose logs ms-tarifas --tail 20`.
5. Restaurar: `docker compose start ms-flota`.

---

## 6. Documentación del repositorio y entorno para ataque cruzado

| Requisito | Archivo | Contenido |
|---|---|---|
| Guía principal | [`README.md`](../README.md) | Clon limpio, scripts, topología, cuentas de prueba e índice general. |
| Modelo y API | [`docs/modelo.md`](modelo.md) · [`docs/api.md`](api.md) | Entidades, máquinas de estado, invariantes y contrato HTTP/WS consolidado. |
| ADRs (mín. 6) | [`docs/adr/`](adr/README.md) | Módulos (`0001`), persistencia (`0002`), autorización (`0003`), asignación (`0004`/`0033`), tarea pesada (`0005`/`0041`), Variante A (`0006`/`0021`), WebSocket (`0042`), etc. |
| Mediciones | [`docs/mediciones.md`](mediciones.md) | Hipótesis, entorno, comparativa ingenua vs. optimizada, asignación bajo carga y stress `k6`. |
| Temas especiales | [`docs/temas-catedra.md`](temas-catedra.md) · [`docs/demo-microservicios.md`](demo-microservicios.md) · [`docs/demo-observabilidad.md`](demo-observabilidad.md) | Temas 4 (microservicios), 18 (OTel/Jaeger), 19 (JWKS/RBAC) y 20 (WebSocket). |
| Seguridad | [`docs/ataque.md`](ataque.md) | Alcance de ataque cruzado y registro estructurado de hallazgos/defensas. |

Para pruebas de caja negra / ataque cruzado: configurar `JWT_MODO=real` en `.env`, levantar `docker compose up -d --build --wait`, y exponer únicamente `http://localhost:8080` (y `http://localhost:9099` si corresponde emitir tokens de prueba), manteniendo PostgreSQL y los microservicios internos cerrados.

---

## 7. Diagnóstico rápido si algo falla

- **`docker compose ps`:** comprobar que los 7 servicios estén `Up (healthy)`.
- **Error `401 TOKEN_INVALIDO`:** verificar que `JWT_MODO` en `.env` coincida con la prueba elegida (`real` para navegador/login RS256, `test:pw:demo` y `seguridad-rbac.http`; `falso` para `test:e2e`, `flujo-e2e.http` y `fallas.http`) y recrear `ms-viajes`, `ms-tarifas` y `ms-flota`.
- **Error `No hay chofer disponible` o `test:pw:demo` falla por viaje previo:** iniciar sesión como `carlos`, verificar su ubicación/disponibilidad, o limpiar viajes activos de prueba recreando el volumen con `docker compose down -v && docker compose up -d --build --wait`.
- **Pruebas de PostgreSQL con `ECONNREFUSED localhost:5434`:** `docker-compose.yml` no expone el puerto `5434` al host por seguridad; ejecutá el comando `docker run --rm --network repo-appweb-viajes-grupo1_default ...` detallado en la Sección 1 Paso 3.
