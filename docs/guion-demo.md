# Guion breve de presentación — Viapp

**Duración sugerida:** 5–7 minutos. La idea es mostrar un viaje de principio a fin y dejar las instrucciones para que el docente repita las pruebas desde el repositorio.

## Antes de presentar

1. Seguir los pasos de [`guia-pruebas-docente.md`](guia-pruebas-docente.md) y comprobar que Viapp abre en <http://localhost:8080/>.
2. Dejar listas dos ventanas de navegador: una para pasajero y otra para chofer.
3. Iniciar sesión en ambas con `JWT_MODO=falso` y el modo **Desarrollo (JWT falso)**, o configurar `JWT_MODO=real` si se quiere mostrar el login con usuario y contraseña.
4. Tener abierto el repositorio en la raíz y esta guía. No hace falta preparar Grafana Cloud para presentar el recorrido principal.

## Recorrido

| Tiempo | Qué mostrar | Qué explicar en palabras simples |
|---|---|---|
| 0:00–0:45 | La aplicación y sus perfiles | Viapp conecta pasajeros y choferes. También tiene perfiles de soporte y administración. |
| 0:45–2:00 | Vista del pasajero: origen, destino, mapa y precio | El pasajero elige el recorrido y recibe un precio estimado. El servidor calcula y guarda los factores; al confirmar, el precio queda congelado. |
| 2:00–3:45 | Vista del chofer: disponibilidad, oferta y estados del viaje | Al conectarse, el chofer recibe ofertas en vivo. Puede responder y avanzar el viaje por sus etapas. La ubicación se actualiza mientras está conectado. |
| 3:45–4:45 | Vista del pasajero: avance y recibo | El pasajero sigue los cambios del viaje y ve el recibo. La demo permite mostrar el fallo del primer cobro y su reintento idempotente. |
| 4:45–6:00 | Repositorio en Git: README y documentos | El docente puede repetir el recorrido con `docs/guia-pruebas-docente.md`; los contratos y detalles están en `docs/api.md`, las peticiones reproducibles en `requests/` y el estado del trabajo en `docs/backlog.md`. |
| 6:00–7:00 | Una evidencia técnica elegida | Si hay tiempo, mostrar una traza local en Jaeger o una comprobación de acceso por rol. Mantener esta parte breve y explicar solo qué evidencia aporta. |

## Frase de cierre

“Mostramos un viaje completo, desde la cotización hasta el recibo. El repositorio incluye una guía con las pruebas y resultados esperados para que se pueda repetir el flujo y revisar cada función.”

## Si queda tiempo o el docente pide más detalle

- Para autenticación, permisos y respuestas `401`/`403`, seguir el apartado de seguridad de [`guia-pruebas-docente.md`](guia-pruebas-docente.md) y `requests/seguridad-rbac.http`.
- Para la caída y recuperación de un microservicio, usar `requests/fallas.http`.
- Para trazas, métricas y logs, consultar [`demo-observabilidad.md`](demo-observabilidad.md).
- Para las pruebas de carga, consultar [`mediciones.md`](mediciones.md); la carga no hace falta para demostrar el viaje normal.
