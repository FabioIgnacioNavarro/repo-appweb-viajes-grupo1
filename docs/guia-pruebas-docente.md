# Guía para levantar y probar Viapp

Esta guía está pensada para clonar el repositorio, iniciar la aplicación y comprobar sus funciones principales. Presenta primero el recorrido normal y después las pruebas específicas de seguridad, fallas y observabilidad. No hace falta configurar Grafana Cloud para probar la aplicación.

## 1. Qué se necesita

- Docker Desktop iniciado.
- Git para clonar el repositorio.
- Visual Studio Code y la extensión **REST Client** solo si se quieren repetir las peticiones HTTP incluidas.

Los comandos siguientes se ejecutan en PowerShell, desde la carpeta raíz `repo-appweb-viajes-grupo1`.

## 2. Clonar y levantar la aplicación

```powershell
git clone https://github.com/FabioIgnacioNavarro/repo-appweb-viajes-grupo1.git
cd repo-appweb-viajes-grupo1
Copy-Item .env.example .env
docker compose config --quiet
docker compose up --build -d
docker compose ps
```

Si ya existe un `.env`, no hace falta volver a copiarlo. Compose construye la aplicación, inicia PostgreSQL, el emulador de identidad, los tres servicios de negocio y Nginx. En una base nueva carga automáticamente los esquemas y los datos de demostración.

Esperar a que los servicios estén activos y comprobar el gateway y las sondas de cada servicio:

```powershell
Invoke-RestMethod http://localhost:8080/health
Invoke-RestMethod http://localhost:8080/ready/viajes
Invoke-RestMethod http://localhost:8080/ready/tarifas
Invoke-RestMethod http://localhost:8080/ready/flota
```

Cada solicitud debe responder con HTTP `200`. Abrir la aplicación en <http://localhost:8080/>. La interfaz local de trazas Jaeger está en <http://localhost:16686/>.

> La base de datos conserva sus datos en un volumen de Docker. No usar `docker compose down -v` para reiniciar la demo: ese comando borra la base y obliga a inicializarla otra vez. Si ya existía el volumen y todavía está activa la regla inicial antigua, aplicar una vez la migración segura: `Get-Content -Raw .\src\ms-tarifas\migraciones\001-regla-inicial.sql | docker compose exec -T postgres psql -U viajes -d viajes`. La migración conserva la regla anterior como historial y no reemplaza reglas posteriores creadas desde Administración.

## 3. Elegir cómo iniciar sesión

El proyecto incluye un emulador local con cuentas ficticias. No es un proveedor de identidad de producción.

| Usuario | Rol | Contraseña de demo |
|---|---|---|
| `ana` | Pasajera | `ViajesDemo2026!` |
| `carlos` | Chofer | `ViajesDemo2026!` |
| `lucia` | Soporte | `ViajesDemo2026!` |
| `martin` | Administrador | `ViajesDemo2026!` |

Hay dos formas de autenticarse; elegir una según la prueba:

### Para la demo rápida y los archivos `.http`

Dejar `JWT_MODO=falso` como viene en `.env.example`. En el login, abrir **Opciones de acceso para demo y desarrollo**, elegir **Desarrollo (JWT falso)** y seleccionar el perfil. Los archivos `requests/flujo-e2e.http` y `requests/fallas.http` también usan credenciales de desarrollo.

### Para probar usuario, contraseña y JWT firmado

En `.env`, cambiar `JWT_MODO=falso` por `JWT_MODO=real`. Luego recrear los tres servicios que validan los tokens:

```powershell
docker compose up -d --force-recreate ms-viajes ms-tarifas ms-flota
```

En el login se pueden ingresar el usuario y la contraseña de la tabla. El emulador firma el token con RS256 y los servicios lo verifican usando su clave pública JWKS. Para repetir las peticiones de `requests/seguridad-rbac.http`, mantener `JWT_MODO=real`.

Para volver a la demo rápida, poner `JWT_MODO=falso` y recrear los mismos tres servicios. El modo falso es únicamente para desarrollo y pruebas locales.

## 4. Recorrido principal en la aplicación web

Para ver al pasajero y al chofer al mismo tiempo, usar dos ventanas de navegador separadas. En ambas, iniciar sesión con el mismo modo JWT.

### Pasajero

1. Iniciar sesión como `ana`.
2. Ingresar un origen y un destino dentro de Resistencia o elegirlos desde el mapa. La pantalla debe mostrar el recorrido y calcular distancia, duración y precio estimado.
3. Confirmar el viaje. Comprobar que el precio aceptado queda congelado y que el viaje aparece como solicitado.
4. Seguir los cambios del viaje cuando el chofer acepte la oferta, llegue, lo inicie y lo finalice.
5. Abrir el recibo del viaje y comprobar el estado final del cobro.
6. Consultar el historial y, cuando corresponda, cancelar un viaje todavía cancelable.

En **Modo desarrollador** se pueden cambiar factores de prueba como hora, lluvia y demanda para comprobar su efecto en una estimación nueva. Esto no modifica el precio de un viaje ya confirmado. En una base nueva, la regla inicial usa madrugada `1.3`, factor de lluvia `2.0` cuando llueve y un multiplicador total máximo de `5.0`; Administración puede crear otras versiones de esa regla.

### Chofer

1. En la segunda ventana, iniciar sesión como `carlos` y conectarse para recibir ofertas.
2. Comprobar que una oferta muestra origen, destino, precio confirmado y tiempo disponible para responder. Aceptarla o rechazarla desde la ventana de oferta.
3. Si se acepta, avanzar por **Chofer en camino**, **Iniciar viaje** y **Finalizar y cobrar**.
4. Comprobar el estado del viaje y el cobro desde la ventana del pasajero. El historial de viajes/ofertas del chofer se consulta en su sección correspondiente.

### Soporte y administración

- Iniciar sesión como `lucia` para consultar viajes y su auditoría de tarifa.
- Iniciar sesión como `martin` para consultar y editar reglas de demanda versionadas y gestionar choferes/vehículos.
- Intentar una operación de otro rol permite comprobar que la interfaz y, sobre todo, el backend aplican permisos.

## 5. Ejecutar el flujo con REST Client o Playwright

Con REST Client se puede ejecutar el flujo HTTP paso a paso y ver directamente cada respuesta. Con `JWT_MODO=falso`, abrir [`requests/flujo-e2e.http`](../requests/flujo-e2e.http) en VS Code y usar **Send Request** en orden. El propio archivo señala cuándo copiar los identificadores de las respuestas anteriores.

Antes de repetir el flujo sobre una base que ya se usó, terminar o cancelar el viaje activo del pasajero y cambiar `Clave-Idempotencia` por una clave nueva. El historial se conserva entre ejecuciones.

Comprobar estos resultados:

1. El chofer informa su ubicación y activa disponibilidad.
2. La estimación del pasajero responde `201` e incluye el precio y sus factores.
3. La confirmación crea el viaje con el precio de esa estimación.
4. El chofer ve y acepta la oferta; luego registra llegada, inicio y finalización.
5. El pasajero consulta el recibo y verifica el estado del cobro.
6. Las sondas `/ready/viajes`, `/ready/tarifas` y `/ready/flota` responden `200`. El gateway responde `404` si se intenta acceder desde fuera a las rutas internas listadas en el archivo.


### Demo E2E de navegador con Playwright

E2E significa “de extremo a extremo”: Playwright abre un navegador y recorre la aplicación funcionando, como lo harían el pasajero y el chofer. Esta demo muestra una sola prueba completa en pantalla, no toda la suite automatizada.

Antes de ejecutarla, levantá la aplicación con Docker Compose, dejá JWT_MODO=real (ver sección 3), y comprobá que ni Ana ni Carlos tengan un viaje activo. Se necesita Google Chrome instalado. Ejecutá el comando desde la raíz del repositorio:

    npm.cmd run test:pw:demo

La prueba abre Chrome maximizado con dos sesiones separadas. Inicia sesión como Carlos y Ana, pide un viaje desde Plaza 25 de Mayo hasta el Campus UNNE, espera que Carlos reciba y acepte la oferta, muestra el avance del chofer por el mapa, y finaliza el viaje con el cobro confirmado. Las pausas entre pasos permiten seguir la demostración en pantalla.

Al terminar, la consola de Playwright indica si el escenario pasó o falló y cierra las dos ventanas. El flujo crea un viaje y un cobro reales en la base local; el viaje queda finalizado en el historial. Para ejecutar la suite Playwright completa se usa npm.cmd run test:pw.

## 6. Pruebas de identidad, seguridad y permisos

Configurar `JWT_MODO=real` y abrir [`requests/seguridad-rbac.http`](../requests/seguridad-rbac.http). Enviar las peticiones **0.5, 0.6 y 0.7** para emitir tokens actuales, y luego ejecutar las solicitudes de las secciones 1 a 4 en orden. Si se reinicia `auth-emulator`, volver a emitir esos tres tokens antes de continuar.

La colección pone a Carlos fuera de línea y crea un viaje de prueba de Ana sin asignárselo. Ese viaje permite comprobar acceso por titularidad; queda en el historial con estado **Sin chofer disponible**.

| Acción | Respuesta esperada | Qué demuestra |
|---|---:|---|
| Iniciar sesión y consultar recursos propios | `200` | Una cuenta válida puede usar las operaciones de su rol. |
| Consultar sin token, con token mal formado, alterado o vencido | `401` | La petición no está autenticada correctamente. |
| Un pasajero intenta una operación de chofer | `403` | El rol no tiene permiso para esa operación. |
| Un chofer intenta consultar las reglas de tarifa reservadas al administrador | `403` | El servidor verifica el rol en una ruta pública del gateway. |
| Consultar un viaje que pertenece a otra persona | `403` | El servidor comprueba la titularidad del recurso. |
| Administrador consulta ese mismo viaje | `200` | El rol de administración puede auditar un viaje ajeno. |
| Consultar una ruta interna desde el gateway | `404` | Nginx no publica rutas destinadas a comunicación interna. |

En DevTools se puede mostrar que las solicitudes protegidas llevan el encabezado `Authorization: Bearer …`; mantener oculto el valor del token. La respuesta de `/health` también permite revisar los encabezados de seguridad, incluida la política CSP.

## 7. Demostrar una falla y su recuperación

Hacer esta prueba al final, con `JWT_MODO=falso`, y volver a iniciar Flota al terminar.

1. Abrir [`requests/fallas.http`](../requests/fallas.http) en VS Code y completar primero la sección 1 para comprobar que una estimación funciona.
2. En otra terminal, detener Flota:

   ```powershell
   docker compose stop ms-flota
   ```

3. Enviar la solicitud **2.2** del archivo. Debe responder `503 DEPENDENCIA_NO_DISPONIBLE`, porque Tarifas no puede consultar candidatos en Flota.
4. Iniciar Flota de nuevo y revisar su disponibilidad:

   ```powershell
   docker compose start ms-flota
   Invoke-RestMethod http://localhost:8080/ready/flota
   ```

5. La readiness debe responder `200`; enviar otra estimación para comprobar que el sistema se recuperó.

## 8. Trazas, métricas, logs y carga (opcionales)

- **Trazas locales con Jaeger:** una traza es el registro de una solicitud y de las llamadas internas que esa solicitud provoca. Para verla, seguir estos pasos:
  1. Comprobar el destino de las trazas en el archivo local `.env`. En una instalación nueva, el destino general ya es Jaeger. Si ese archivo ya apunta a Grafana Cloud, dejarlo como está y agregar esta variable para enviar **solo las trazas** a Jaeger; métricas y logs pueden seguir yendo a Grafana: `OTEL_EXPORTER_OTLP_TRACES_ENDPOINT=http://jaeger:4318/v1/traces`. Después, recrear los servicios para que lean la configuración nueva:

     ```powershell
     docker compose up -d --force-recreate ms-viajes ms-tarifas ms-flota
     ```

  2. Generar una solicitud nueva desde VS Code con la extensión **REST Client**. Abrir `requests/seguridad-rbac.http` y enviar primero **0.5 Emitir token dinámico para pasajero legítimo** y después **1.5 Ana solicita una estimación**. En el paso 1.5, esperar `201 Created`. Si el proyecto usa `JWT_MODO=falso`, también se puede abrir `requests/fallas.http` y enviar **1.3 Pasajero solicita cotización de viaje**; debe responder `201 Created`.
  3. Abrir <http://localhost:16686/>. En la barra superior de Jaeger, entrar en **Search**. En el buscador, elegir **Service: `ms-tarifas`**. Cuando aparezca la lista de operaciones, elegir **Operation: `POST /viajes/estimacion`**. Dejar el período en **Last 1 hour** (o elegir **Last 15 minutes** si se acaba de enviar la solicitud) y hacer clic en **Find Traces**.
  4. Abrir el resultado más reciente. En la vista de detalle, el primer renglón es la solicitud recibida por Tarifas; debajo aparecen las llamadas que hizo a otros servicios. En una estimación se espera ver `ms-tarifas` como raíz, una llamada a Flota para buscar choferes (`dependencia.ms-flota.buscar_candidatos` y `GET /choferes/cercanos`) y consultas a Viajes relacionadas con demanda u ocupación. Cada barra horizontal representa cuánto tardó una parte; su posición muestra cuándo ocurrió dentro de la solicitud. Al seleccionar una barra se pueden leer el servicio, la operación, la duración y el estado.
  5. Para explicarlo en la presentación: seguir las barras desde la raíz hacia abajo y mostrar que Jaeger reúne las llamadas de varios servicios en una sola solicitud gracias al contexto de traza que se propaga entre ellos.

  Si **Find Traces** no devuelve resultados, primero enviar otra estimación válida y volver a buscar. Revisar también que Jaeger esté iniciado y que el destino OTLP sea el local indicado arriba; cambiar únicamente el período de búsqueda no crea trazas.
- **Grafana Cloud:** la guía [`docs/demo-observabilidad.md`](demo-observabilidad.md) explica la configuración externa. No es necesaria para iniciar ni probar la app; las credenciales del equipo no se incluyen en el repositorio.
- **Carga breve:** con el stack local iniciado, ejecutar `npm.cmd run carga:k6:smoke`. Los escenarios completos y las mediciones están en [`docs/mediciones.md`](mediciones.md). Ejecutarlos solo contra el entorno local.
- **Ataque cruzado:** el contexto y la bitácora están en [`docs/ataque.md`](ataque.md); esta actividad se coordina por separado y no es necesaria para recorrer el flujo normal.

## 9. Si algo falla

- `docker compose ps`: comprobar que los contenedores estén activos o saludables.
- `docker compose logs ms-viajes ms-tarifas ms-flota auth-emulator`: consultar los mensajes de inicio.
- Respuesta `401`: revisar que el tipo de token coincida con `JWT_MODO` (`falso` para tokens de desarrollo, `real` para tokens RS256 del emulador).
- No hay chofer disponible: iniciar sesión como `carlos`, conectarlo y comprobar que tenga ubicación reciente.
- Error de base de datos después de una actualización: seguir la migración indicada en el README; no borrar el volumen como primer intento.
- Más detalle de endpoints, estados y archivos: consultar [`docs/api.md`](api.md), [`docs/modelo.md`](modelo.md) y el [README principal](../README.md).
