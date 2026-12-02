# Backend Django ↔ SQL Server — Don Freddy Logistics

## Alcance y convenciones

Este documento registra la capa backend de Django que consume la lógica ya implementada en SQL Server. Se organiza por los mismos bloques funcionales de `DB.md`; cada método indica los procedimientos almacenados (SP) o funciones (UDF) que invoca.

* Django ejecuta consultas parametrizadas y mapea cada result set a filas identificadas por nombre de columna.
* La lógica de negocio y los cálculos permanecen en SQL Server; el backend coordina llamadas y entrega sus resultados por API.
* Los endpoints del dashboard requieren autenticación.
* La conexión de las plantillas se implementa por bloques y se documenta en el estado de cada bloque.

## 1. Dashboard — Portada y métricas principales

**Estado:** capa de servicio, endpoints API y conexión de la plantilla del Dashboard implementados.

### Servicios SQL (`logistics/services/dashboard_service.py`)

* **`get_dashboard_kpis()`**
  * **SQL invocado:** `sp_dashboard_get_kpis`; `fn_get_monthly_collection_rate`; `fn_get_service_count_variation`.
  * **Dependencia SQL interna:** `sp_dashboard_get_kpis` invoca `fn_get_monthly_revenue` para calcular la recaudación del mes.
  * **Resultado:** un objeto con `kpis` (fila devuelta por el SP), `monthly_collection_rate` y `service_count_variation`.
  * **Destino visual previsto:** tarjeta “Servicios este mes” (`services_this_month`), tarjeta “Recaudación (Mes)” (`revenue_collected_this_month`), su subtexto de porcentaje cobrado y la variación respecto al mes anterior.
  * **Otros datos del objeto `kpis`:** `active_drivers`, `available_vehicles` y `registered_customers`. Se entregan en la API, aunque la portada actual no muestra tarjetas dedicadas para todos ellos.

* **`get_fleet_availability()`**
  * **SQL invocado:** función tabular `fn_get_fleet_availability_ratio`.
  * **Resultado:** una fila con `en_ruta`, `total` y `porcentaje`.
  * **Destino visual previsto:** tarjeta “Flota Operativa”, incluyendo barra de progreso y texto “X de Y camiones en ruta”.

* **`get_pending_balances()`**
  * **SQL invocado:** `sp_dashboard_get_pending_balances`.
  * **Resultado:** una fila con `total_pending` y `services_with_balance`.
  * **Destino visual previsto:** tarjeta “Saldos por Cobrar”, con monto total y cantidad de servicios con saldo.

* **`get_revenue_by_month(months=6)`**
  * **SQL invocado:** `sp_dashboard_get_revenue_by_month`, pasando `months` como parámetro SQL.
  * **Resultado:** filas con `mes`, `anio` y `total_ingresos`.
  * **Destino visual previsto:** gráfico de área “Ingresos por Servicios”; `months` determina cuántos meses solicita el endpoint.

* **`get_services_by_type()`**
  * **SQL invocado:** `sp_dashboard_get_services_by_type`.
  * **Resultado:** filas con `cargo_type_id`, `cargo_type`, `service_count` y `percentage`.
  * **Destino visual previsto:** gráfico de dona “Tipo de Carga” y sus etiquetas/porcentajes.

* **`get_recent_services(top_n=5)`**
  * **SQL invocado:** `sp_dashboard_get_recent_services`, pasando `top_n` como parámetro SQL.
  * **Resultado:** filas con `service_id`, `created_at`, `customer_name`, `origin`, `destination`, `driver_name`, `vehicle_plate`, `agreed_price` y `status_description`.
  * **Destino visual previsto:** tabla “Últimos Servicios de Carga Registrados”.

### Acceso SQL y mapeo de resultados

Los helpers compartidos se encuentran en `logistics/services/sql_result_service.py`:

* **`read_result_sets(cursor)`** lee y convierte todos los result sets disponibles en listas de diccionarios, usando los nombres de columna. Si el cursor no ofrece `nextset()`, consume el result set actual.
* **`execute_result_sets(sql, params=None)`** ejecuta SQL con parámetros y delega el consumo de resultados a `read_result_sets`.
* **`execute_single_result_set(sql, params=None)`** exige exactamente un result set; reporta un error de forma si el contrato no coincide.
* **`execute_single_row(sql, params=None)`** exige exactamente una fila dentro del result set.
* **`SqlResultShapeError`** señala respuestas SQL cuyo número de result sets o filas no coincide con lo esperado.
* **`dashboard_service._validate_positive_integer(value, parameter_name)`** valida los límites positivos de meses y servicios recientes.

Los procedimientos consumidos en este bloque devuelven un único result set. El lector conserva el soporte para múltiples result sets; los métodos que esperan uno validan ese contrato en vez de descartar resultados adicionales. `dashboard_service.py` importa estos helpers compartidos y expone `DashboardResultShapeError` como alias para su controlador API.

### Endpoints/controladores API (`logistics/views/dashboard_api_views.py`)

| Clase y método | Servicio invocado | Endpoint | Dataset entregado |
|---|---|---|---|
| `DashboardKpisApiView.get_data()` | `get_dashboard_kpis()` | `GET /api/dashboard/kpis/` | KPIs, porcentaje cobrado y variación mensual |
| `FleetAvailabilityApiView.get_data()` | `get_fleet_availability()` | `GET /api/dashboard/fleet-availability/` | Disponibilidad tabular de la flota |
| `PendingBalancesApiView.get_data()` | `get_pending_balances()` | `GET /api/dashboard/pending-balances/` | Monto pendiente y servicios con saldo |
| `RevenueByMonthApiView.get_data()` | `get_revenue_by_month(months)` | `GET /api/dashboard/revenue-by-month/?months=N` | Serie mensual de ingresos; `months` es opcional y por defecto vale 6 |
| `ServicesByTypeApiView.get_data()` | `get_services_by_type()` | `GET /api/dashboard/services-by-type/` | Conteos y porcentajes por tipo de carga |
| `RecentServicesApiView.get_data()` | `get_recent_services(top_n)` | `GET /api/dashboard/recent-services/?top_n=N` | Servicios recientes; `top_n` es opcional y por defecto vale 5 |

`DashboardApiView.dispatch()` exige que el usuario esté autenticado. `DashboardApiView.get()` serializa la respuesta y traduce parámetros inválidos a HTTP 400, errores de base de datos a HTTP 500 y discrepancias en la forma del resultado SQL a HTTP 500. `_positive_query_integer()` valida los parámetros de consulta antes de llamar al servicio.

### Registro de rutas (`config/urls.py`)

Las seis rutas anteriores se registran en `config/urls.py`. La plantilla `logistics/templates/logistics/admin/dashboard.html` consume estos endpoints desde `logistics/static/logistics/admin/js/dashboard.js`. La tarjeta de estado de rutas usa además `GET /api/graph/`, que entrega nodos, aristas y alertas desde `sp_map_get_graph_data`; muestra hasta dos aristas habilitadas y dos bloqueadas, sin inferir clima, tiempos ni otros estados no almacenados.

## 2. Menú Operaciones

### 2.1. Servicios de Transporte (`cargo_service`)

**Estado:** servicios, endpoints API y conexión de la plantilla (`cargo_services.html` + `cargo_services.js`) implementados; consultas de lectura verificadas contra SQL Server local. Las operaciones de escritura no se ejecutaron contra datos reales para evitar modificarlos.

#### Servicios SQL (`logistics/services/cargo_services_service.py`)

* **`list_cargo_services(...)`**
  * **SQL invocado:** `sp_cargo_service_list`.
  * **Parámetros SQL:** fechas, cliente, conductor, estado, número de página y tamaño de página; todos se envían parametrizados.
  * **Resultado:** `results` con cliente, contacto, servicio, ruta, vehículo y estado; además `page_number`, `page_size` y `total_rows`. El SP incluye `total_rows` solo cuando la página contiene resultados, por lo que la API entrega `null` si la página está vacía.
  * **Destino visual previsto:** tabla general de servicios, filtros y paginación.

* **`get_cargo_service(service_id)`**
  * **SQL invocado:** `sp_cargo_service_get_by_id`.
  * **Dependencias SQL internas:** `fn_cargo_service_total_paid`, `fn_cargo_service_balance` y `fn_is_service_fully_paid`.
  * **Resultado:** detalle del servicio, cliente, zona, tipo de carga, conductor, vehículo, pagos y saldo.
  * **Destino visual previsto:** modal de detalle del servicio.

* **`create_cargo_service(...)`**
  * **SQL invocado:** `sp_cargo_service_create`.
  * **Dependencia SQL interna:** `fn_is_driver_available` cuando se envía un conductor.
  * **Resultado:** `service_id` y `status_id` del servicio creado.
  * **Destino visual previsto:** formulario/modal “Nuevo Servicio”; el SP asigna el estado inicial y valida referencias, conductor y horario.

* **`update_cargo_service(...)`**
  * **SQL invocado:** `sp_cargo_service_update`.
  * **Dependencia SQL interna:** `fn_cargo_service_total_paid` para validar el precio frente a pagos existentes.
  * **Resultado:** `service_id` actualizado.
  * **Destino visual previsto:** acción de edición de la fila o del detalle.

* **`assign_cargo_service_driver(service_id, driver_id)`**
  * **SQL invocado:** `sp_cargo_service_assign_driver`.
  * **Dependencia SQL interna:** `fn_is_driver_available`.
  * **Resultado:** `service_id`, `driver_id` y `status_id`.
  * **Destino visual previsto:** asignación de conductor desde el servicio pendiente o desde la lista “Por Asignar”.

* **`change_cargo_service_status(service_id, new_status)`**
  * **SQL invocado:** `sp_cargo_service_change_status`.
  * **Resultado:** `service_id` y `status_id`; SQL Server valida las transiciones y reglas de cancelación.
  * **Destino visual previsto:** acciones para cambiar estado o cancelar desde la tabla/detalle.

* **`get_cargo_service_kpis()`**
  * **SQL invocado:** `sp_cargo_service_get_kpis`.
  * **Resultado:** `total_services`, `in_transit`, `pending_unassigned` y `delivered`.
  * **Destino visual previsto:** tarjetas de resumen de la vista de Operaciones.

* **`get_unassigned_cargo_services()`**
  * **SQL invocado:** `sp_cargo_service_get_unassigned`.
  * **Resultado:** servicios pendientes sin conductor, con datos del cliente.
  * **Destino visual previsto:** KPI/listado “Por Asignar” y selector de asignación rápida.

* **`list_customers_simple()`**
  * **SQL invocado:** `sp_customer_list_simple`.
  * **Resultado:** `customer_id`, `full_name`, `ci` y `primary_phone`.
  * **Destino visual previsto:** selector de cliente del formulario de servicio.

* **`list_zones_for_cargo_service()`**
  * **SQL invocado:** `sp_zone_list` (definido en el bloque 5.1 de `DB.md`).
  * **Resultado:** `zone_id`, nombre, cobertura, descripción, tarifa base, coordenadas y servicios del mes.
  * **Destino visual previsto:** selector de zona del formulario; reutiliza la consulta SQL existente sin duplicar la lógica de geografía.

* **`list_service_statuses()`**
  * **SQL invocado:** `sp_service_status_list` (definido en el bloque 6.1 de `DB.md`).
  * **Resultado:** estados con `status_id`, `status_name` e indicador `is_active`.
  * **Destino visual previsto:** filtro de estado y selector de transiciones; el front debe considerar `is_active`.

* **`list_available_drivers(date_time)`**
  * **SQL invocado:** `sp_driver_list_available`.
  * **Dependencia SQL interna:** `fn_is_driver_available`.
  * **Resultado:** conductores disponibles para la fecha/hora, con licencia y datos del vehículo.
  * **Destino visual previsto:** selector de conductor y camión del formulario/asignación.

* **`get_suggested_cargo_service_price(origin_node, destination_node)`**
  * **SQL invocado:** `fn_cargo_service_suggest_price`.
  * **Resultado:** `suggested_price`; puede ser `null` si los nodos no son válidos o no están disponibles en el grafo.
  * **Destino visual previsto:** sugerencia de precio en el formulario. La UDF recibe IDs de nodos, no texto libre de direcciones.

* **`get_services_count_by_status(status_id, month=None, year=None)`**
  * **SQL invocado:** `fn_get_services_count_by_status`.
  * **Resultado:** `service_count` para el estado solicitado, global o para el mes/año especificados.
  * **Destino visual previsto:** contadores por estado cuando se necesiten de forma independiente a los KPIs agregados.

Los métodos de negocio usan los helpers compartidos de `logistics/services/sql_result_service.py`: `execute_result_sets`, `execute_single_result_set` y `execute_single_row`. Estos mapean columnas por nombre, recorren `nextset()` y validan la forma esperada antes de devolver resultados.

#### Controladores y endpoints API (`logistics/views/cargo_services_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `CargoServiceListCreateApiView.get()` | `list_cargo_services(...)` | `GET /api/operations/cargo-services/` |
| `CargoServiceListCreateApiView.post()` | `create_cargo_service(...)` | `POST /api/operations/cargo-services/` |
| `CargoServiceDetailApiView.get()` | `get_cargo_service(service_id)` | `GET /api/operations/cargo-services/{service_id}/` |
| `CargoServiceDetailApiView.put()` | `update_cargo_service(...)` | `PUT /api/operations/cargo-services/{service_id}/` |
| `CargoServiceAssignDriverApiView.post()` | `assign_cargo_service_driver(...)` | `POST /api/operations/cargo-services/{service_id}/assign-driver/` |
| `CargoServiceChangeStatusApiView.post()` | `change_cargo_service_status(...)` | `POST /api/operations/cargo-services/{service_id}/status/` |
| `CargoServiceKpisApiView.get()` | `get_cargo_service_kpis()` | `GET /api/operations/cargo-services/kpis/` |
| `UnassignedCargoServicesApiView.get()` | `get_unassigned_cargo_services()` | `GET /api/operations/cargo-services/unassigned/` |
| `SimpleCustomersApiView.get()` | `list_customers_simple()` | `GET /api/operations/cargo-services/customers/` |
| `CargoServiceZonesApiView.get()` | `list_zones_for_cargo_service()` | `GET /api/operations/cargo-services/zones/` |
| `CargoServiceStatusesApiView.get()` | `list_service_statuses()` | `GET /api/operations/cargo-services/statuses/` |
| `AvailableDriversApiView.get()` | `list_available_drivers(date_time)` | `GET /api/operations/cargo-services/drivers/available/?date_time=...` |
| `SuggestedCargoServicePriceApiView.get()` | `get_suggested_cargo_service_price(...)` | `GET /api/operations/cargo-services/suggest-price/?origin_node=...&destination_node=...` |
| `CargoServiceCountByStatusApiView.get()` | `get_services_count_by_status(...)` | `GET /api/operations/cargo-services/count-by-status/?status_id=...` |

Las rutas se registran en `config/urls.py`. Todos los endpoints requieren autenticación. Los parámetros inválidos se responden con HTTP 400; los `THROW` conocidos de SQL Server se traducen a errores de negocio HTTP 400/404/409, y los errores SQL no reconocidos se registran y devuelven HTTP 500.

Para poblar el selector de tipo de carga, se puede reutilizar `GET /api/dashboard/services-by-type/` del bloque 1, que devuelve `cargo_type_id` y `cargo_type`; no hay un procedimiento independiente de listado de tipos de carga en el esquema revisado.

**Validación realizada:** `manage.py test logistics` pasa con 40 pruebas y `manage.py check` no reporta problemas. En el SQL Server local, los endpoints de lectura de lista, KPIs, pendientes, clientes, zonas, estados, conductores disponibles, precio sugerido y conteo por estado respondieron correctamente; el detalle de un ID inexistente devolvió HTTP 404 como corresponde. La base actual devuelve listas vacías para servicios, clientes, zonas y conductores disponibles, y cinco estados. No se ejecutaron operaciones de alta, edición, asignación ni cambio de estado contra la base local.

**Notas de integración en el front:** la plantilla `logistics/templates/logistics/admin/operations/cargo_services.html` y `logistics/static/logistics/admin/js/cargo_services.js` consumen los endpoints de este bloque, obtienen `cargo_type_id` desde `GET /api/dashboard/services-by-type/` y usan `GET /api/graph/` para poblar los selectores de ciudades de referencia al solicitar la sugerencia de precio (`fn_cargo_service_suggest_price`).

### 2.2. Pagos (`payment_receipt`)

**Estado:** servicios, endpoints API y conexión de la plantilla (`payments.html` + `payments.js`) implementados; lecturas verificadas contra SQL Server local. La plantilla reutiliza `GET /api/dashboard/pending-balances/` (bloque 1) para la tarjeta de saldos pendientes y `GET /api/operations/cargo-services/customers/` (bloque 2.1) para el filtro de clientes; no se registrará un pago real durante las pruebas.

#### Servicios SQL (`logistics/services/payments_service.py`)

* **`list_payment_receipts(...)`**
  * **SQL invocado:** `sp_payment_receipt_list`.
  * **Parámetros SQL:** servicio, cliente, método de pago y rango de fechas; se envían parametrizados.
  * **Dependencias SQL internas:** `fn_cargo_service_total_paid`, `fn_cargo_service_balance` y `fn_is_service_fully_paid`.
  * **Resultado:** filas con número/fecha de recibo, servicio, cliente, método, monto y estado del saldo.
  * **Destino visual previsto:** historial/tabla de recibos emitidos; los filtros del procedimiento corresponden al historial por servicio, cliente, método y fecha.

* **`get_payment_receipt(receipt_number)`**
  * **SQL invocado:** `sp_payment_receipt_get_by_id`.
  * **Dependencias SQL internas:** `fn_cargo_service_total_paid`, `fn_cargo_service_balance` y `fn_is_service_fully_paid`.
  * **Resultado:** recibo, monto, método, cliente y servicio asociado, junto con saldo y estado de pago.
  * **Destino visual previsto:** modal de detalle e impresión del recibo digital.

* **`create_payment_receipt(...)`**
  * **SQL invocado:** `sp_payment_receipt_create`.
  * **Resultado:** `receipt_number` y `remaining_balance`.
  * **Destino visual previsto:** formulario “Registrar Pago”; SQL Server valida método, servicio, saldo disponible y monto. La API solo valida formato y rango decimal, sin duplicar la regla del saldo.

* **`get_payment_kpis_by_method()`**
  * **SQL invocado:** `sp_payment_get_kpis_by_method`.
  * **Resultado:** tres grupos con `payment_group`, `total_amount` y `percentage` (Efectivo, QR/Banco y Otros).
  * **Destino visual previsto:** KPIs de recaudación por método; la vista actual presenta efectivo y QR/Banco.

* **`list_cargo_services_with_balance()`**
  * **SQL invocado:** `sp_cargo_service_list_with_balance`.
  * **Resultado:** servicios elegibles con monto acordado, `total_paid` y `balance`.
  * **Destino visual previsto:** selector de “Servicio con Saldo Pendiente” en el modal de pago.

* **`get_payment_revenue_variation()`**
  * **SQL invocado:** `sp_payment_get_revenue_variation`.
  * **Dependencia SQL interna:** `fn_get_monthly_revenue` para mes actual y anterior.
  * **Resultado:** `current_revenue`, `previous_revenue`, `variation_amount`, `variation_percentage` y `direction`.
  * **Destino visual previsto:** tarjeta “Recaudación (Mes)” y subtexto de variación frente al mes anterior.

* **`list_payment_methods()`**
  * **SQL invocado:** `sp_payment_method_list` (definido en el bloque 6.2 de `DB.md`).
  * **Resultado:** métodos con `payment_method_id`, `method_name` e indicador `is_active`.
  * **Destino visual previsto:** selector de método del formulario; el front debe excluir métodos inactivos.

Los servicios de recibos reutilizan `execute_single_result_set` y `execute_single_row` de `logistics/services/sql_result_service.py`. Las funciones `fn_cargo_service_total_paid`, `fn_cargo_service_balance` y `fn_is_service_fully_paid` son consumidas internamente por los procedimientos de lista/detalle, no se vuelven a calcular en Python.

#### Controladores y endpoints API (`logistics/views/payments_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `PaymentReceiptListCreateApiView.get()` | `list_payment_receipts(...)` | `GET /api/operations/payments/` |
| `PaymentReceiptListCreateApiView.post()` | `create_payment_receipt(...)` | `POST /api/operations/payments/` |
| `PaymentReceiptDetailApiView.get()` | `get_payment_receipt(receipt_number)` | `GET /api/operations/payments/{receipt_number}/` |
| `PaymentKpisByMethodApiView.get()` | `get_payment_kpis_by_method()` | `GET /api/operations/payments/kpis-by-method/` |
| `CargoServicesWithBalanceApiView.get()` | `list_cargo_services_with_balance()` | `GET /api/operations/payments/services-with-balance/` |
| `PaymentRevenueVariationApiView.get()` | `get_payment_revenue_variation()` | `GET /api/operations/payments/revenue-variation/` |
| `PaymentMethodsForReceiptApiView.get()` | `list_payment_methods()` | `GET /api/operations/payments/methods/` |

Todas las rutas requieren autenticación. Los datos se validan y parametrizan; los errores SQL conocidos `51029–51036` se traducen a HTTP 400, 404 o 409 según el caso. Errores SQL inesperados y contratos de result set inválidos se reportan como HTTP 500 y se registran en el log. La creación exitosa responde HTTP 201.

**Validación realizada:** `manage.py test logistics` pasa con 46 pruebas y `manage.py check` no reporta problemas. Contra el SQL Server local, los endpoints devolvieron HTTP 200: 5 recibos, 3 grupos de método de pago, 2 servicios con saldo y 5 métodos de pago; también se consultó correctamente el detalle de un recibo existente. Para verificar la protección del saldo se intentó registrar un monto superior al saldo del servicio de muestra: SQL Server rechazó la operación con la regla `51036`, la API respondió HTTP 409 y el conteo de recibos permaneció igual. No se creó ningún pago durante la prueba.

**Pendiente para el front:** la vista de pagos es aún estática. Al integrarla, el selector debe usar métodos con `is_active = true`; las métricas y valores de liquidación deben reflejar `payment_group`, `percentage`, `service_balance` y `service_fully_paid` según el contrato de SQL.

## 3. Menú Personas

### 3.1. Teléfonos y direcciones multivalor

**Estado:** servicios, endpoints API, parcial reutilizable (`_user_contacts_modal.html`) y módulo compartido (`user_contacts.js`) implementados; lecturas y reglas de duplicados verificadas contra SQL Server local. No se realizaron altas ni bajas reales de contactos.

#### Servicios SQL (`logistics/services/user_contacts_service.py`)

* **`get_user_mobiles(user_id)`**
  * **SQL invocado:** `sp_user_mobiles_get`.
  * **Resultado:** lista de contactos con `mobile` e `is_primary`.
  * **Destino visual previsto:** columna de teléfonos y ficha del usuario en tablas/modales de Personas.

* **`add_user_mobile(user_id, mobile, is_primary=False)`**
  * **SQL invocado:** `sp_user_mobile_add`.
  * **Resultado:** `user_id`, `mobile` e `is_primary` efectivo.
  * **Destino visual previsto:** acción para agregar un teléfono desde formularios/fichas de personas. SQL Server aplica la regla del teléfono principal y permite reactivar contactos dados de baja.

* **`delete_user_mobile(user_id, mobile)`**
  * **SQL invocado:** `sp_user_mobile_delete`.
  * **Resultado:** `user_id` y `deleted_mobile`.
  * **Destino visual previsto:** acción para retirar un teléfono; el SP selecciona automáticamente otro teléfono principal si corresponde.

* **`get_user_addresses(user_id)`**
  * **SQL invocado:** `sp_user_addresses_get`.
  * **Resultado:** lista de contactos con `address` e `is_primary`.
  * **Destino visual previsto:** dirección principal en tablas y lista de direcciones en la ficha del usuario.

* **`add_user_address(user_id, address, is_primary=False)`**
  * **SQL invocado:** `sp_user_address_add`.
  * **Resultado:** `user_id`, `address` e `is_primary` efectivo.
  * **Destino visual previsto:** acción para agregar dirección desde formularios/fichas; SQL conserva la regla de unicidad activa y promoción a principal.

* **`delete_user_address(user_id, address)`**
  * **SQL invocado:** `sp_user_address_delete`.
  * **Resultado:** `user_id` y `deleted_address`.
  * **Destino visual previsto:** acción para retirar una dirección; el SP promueve otra dirección activa a principal si la eliminada lo era.

Los seis métodos validan IDs y límites de longitud y delegan el mapeo de resultados a `execute_single_result_set`/`execute_single_row` en `logistics/services/sql_result_service.py`. No duplican en Python la lógica de bajas ni la selección del contacto principal.

#### Controladores y endpoints API (`logistics/views/user_contacts_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `UserMobilesApiView.get()` | `get_user_mobiles(user_id)` | `GET /api/people/users/{user_id}/mobiles/` |
| `UserMobilesApiView.post()` | `add_user_mobile(...)` | `POST /api/people/users/{user_id}/mobiles/` |
| `UserMobilesApiView.delete()` | `delete_user_mobile(...)` | `DELETE /api/people/users/{user_id}/mobiles/` |
| `UserAddressesApiView.get()` | `get_user_addresses(user_id)` | `GET /api/people/users/{user_id}/addresses/` |
| `UserAddressesApiView.post()` | `add_user_address(...)` | `POST /api/people/users/{user_id}/addresses/` |
| `UserAddressesApiView.delete()` | `delete_user_address(...)` | `DELETE /api/people/users/{user_id}/addresses/` |

Las operaciones `POST` y `DELETE` reciben JSON: `{ "mobile": "...", "is_primary": true }` para teléfonos y `{ "address": "...", "is_primary": true }` para direcciones; `is_primary` es opcional en altas y por defecto `false`. Las bajas reciben el valor de contacto en el cuerpo JSON. Se requiere usuario autenticado con `is_staff`, porque estos endpoints administran contactos de cualquier usuario. Los errores SQL `52001–52008` se traducen a HTTP 400, 404 o 409; los errores no reconocidos se registran y responden HTTP 500.

Las rutas están registradas en `config/urls.py`. El parcial `_user_contacts_modal.html` y `logistics/static/logistics/admin/js/user_contacts.js` están incluidos en las cuatro plantillas de `people/` (`customers.html`, `drivers.html`, `car_owners.html` y `staff.html`) para gestionar teléfonos y direcciones mediante `window.UserContactsModal.open(userId, displayName, onChange)`.

**Validación realizada:** los seis procedimientos `sp_user_mobiles_get`, `sp_user_mobile_add`, `sp_user_mobile_delete`, `sp_user_addresses_get`, `sp_user_address_add` y `sp_user_address_delete` están instalados en el SQL Server local. `manage.py test logistics` pasa con 53 pruebas y `manage.py check` no reporta problemas. Los GET devolvieron contactos reales de muestra. Se intentó agregar teléfonos y direcciones duplicados; SQL Server respondió con las reglas `52003`/`52007`, la API devolvió HTTP 409 y los conteos de contactos se mantuvieron sin cambios. También se probó la baja de un contacto inexistente: SQL Server respondió con `52004` y la API con HTTP 404. No se ejecutaron altas ni bajas exitosas.

### 3.2. Clientes (`customer` y `users`)

**Estado:** servicios, endpoints API y conexión de la plantilla (`customers.html` + `customers.js`) implementados; lecturas y reglas de negocio verificadas contra SQL Server local. No se crearon, actualizaron ni dieron de baja clientes reales durante las pruebas.

#### Servicios SQL (`logistics/services/customers_service.py`)

* **`list_customers()`**
  * **SQL invocado:** `sp_customer_list`.
  * **Dependencia SQL interna:** `fn_customer_total_services`.
  * **Resultado:** filas con ID, CI, nombres, correo, puntos, teléfono(s), dirección principal y número de servicios.
  * **Destino visual previsto:** tabla “Directorio de Clientes”.

* **`get_customer(customer_id)`**
  * **SQL invocado:** `sp_customer_get_by_id`.
  * **Dependencias SQL internas:** `fn_customer_total_services`, `fn_customer_is_frequent`, `sp_user_mobiles_get` y `sp_user_addresses_get`.
  * **Result sets:** exige cuatro, mapeados explícitamente en orden como `customer`, `mobiles`, `addresses` y `services`.
  * **Destino visual previsto:** modal “Ficha del Cliente” con perfil, contactos y servicios contratados.

* **`create_customer(...)`**
  * **SQL invocado:** `sp_customer_create`.
  * **Resultado:** `customer_id`.
  * **Destino visual previsto:** formulario “Registrar Nuevo Cliente”; el procedimiento registra usuario, rol, contacto primario/secundario y dirección dentro de su transacción.

* **`update_customer(customer_id, ...)`**
  * **SQL invocado:** `sp_customer_update`.
  * **Resultado:** `customer_id`.
  * **Destino visual previsto:** acción de edición del cliente; SQL aplica las validaciones de CI y rol.

* **`delete_customer(customer_id)`**
  * **SQL invocado:** `sp_customer_delete`.
  * **Resultado:** `customer_id` y `result`.
  * **Destino visual previsto:** acción de baja del cliente. El procedimiento aplica baja lógica y rechaza clientes con servicios en curso; Python no implementa esas reglas.

* **`get_customer_kpis()`**
  * **SQL invocado:** `sp_customer_get_kpis`.
  * **Dependencias SQL internas:** `fn_customer_active_services_count` y `fn_customer_is_frequent`.
  * **Resultado:** `total_customers`, `total_loyalty_points`, `customers_with_active_services` y `frequent_customers`.
  * **Destino visual previsto:** las cuatro tarjetas KPI de la página de Clientes.

Los métodos usan `execute_single_result_set`, `execute_single_row` y `execute_result_sets` de `logistics/services/sql_result_service.py`. El detalle del cliente utiliza el helper multip-result set porque `sp_customer_get_by_id` devuelve cuatro conjuntos. El SP de KPIs calcula los puntos mediante `SUM(loyalty_points)`; aunque `fn_customer_total_loyalty_points` existe en SQL, ese procedimiento no la invoca, por lo que el servicio no añade una consulta duplicada.

#### Controladores y endpoints API (`logistics/views/customers_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `CustomersApiView.get()` | `list_customers()` | `GET /api/people/customers/` |
| `CustomersApiView.post()` | `create_customer(...)` | `POST /api/people/customers/` |
| `CustomersApiView.get()` | `get_customer(customer_id)` | `GET /api/people/customers/{customer_id}/` |
| `CustomersApiView.put()` | `update_customer(...)` | `PUT /api/people/customers/{customer_id}/` |
| `CustomersApiView.delete()` | `delete_customer(customer_id)` | `DELETE /api/people/customers/{customer_id}/` |
| `CustomerKpisApiView.get()` | `get_customer_kpis()` | `GET /api/people/customers/kpis/` |

Se requiere autenticación y `is_staff`. Las entradas usan `first_name`, `last_name`, `ci`, `email`, `primary_mobile`, `secondary_mobile` y `address`, de acuerdo con los parámetros reales del SP. Los errores SQL `52009–52018` se traducen a HTTP 400, 404 o 409. `sp_customer_get_by_id` devuelve los contactos y los servicios como result sets separados, no como una única fila agregada.

Las rutas están registradas en `config/urls.py` y consumidas por `logistics/templates/logistics/admin/people/customers.html` y `logistics/static/logistics/admin/js/customers.js`, integrando además `window.UserContactsModal` del bloque 3.1 para gestionar teléfonos y direcciones multivalor.

**Validación realizada:** `manage.py test logistics` pasa con 60 pruebas y `manage.py check` no reporta problemas. Contra SQL Server local, la lista devolvió 6 clientes, los KPIs respondieron HTTP 200 y el detalle se mapeó en cuatro result sets (`customer`, `mobiles`, `addresses`, `services`), incluyendo el caso con servicios asociados. Se intentó dar de baja un cliente con servicios activos y actualizar otro usando un CI ya ocupado; SQL Server rechazó las operaciones con `52018`/`52016`, la API respondió HTTP 409 y los registros permanecieron sin cambios. No se crearon, actualizaron ni dieron de baja clientes reales.

### 3.3. Conductores (`driver` y `users`)

**Estado:** servicios, endpoints API y conexión de la plantilla (`drivers.html` + `drivers.js`) implementados.

#### Servicios SQL (`logistics/services/drivers_service.py`)

* **`list_drivers()`**
  * **SQL invocado:** `sp_driver_list`.
  * **Dependencia SQL interna:** `fn_driver_operational_status`, que consulta `fn_get_driver_assigned_car`.
  * **Resultado:** conductores con identificación, datos personales, licencia, teléfonos, vehículo asignado y estado operativo.
  * **Destino visual previsto:** tabla “Nómina de Conductores”.

* **`get_driver(driver_id)`**
  * **SQL invocado:** `sp_driver_get_by_id`.
  * **Dependencias SQL internas:** `fn_driver_completed_services_count`, `sp_user_mobiles_get` y `sp_user_addresses_get`.
  * **Result sets:** exige tres, mapeados explícitamente como `driver`, `mobiles` y `addresses`.
  * **Resultado:** perfil con camión y propietario, contactos y cantidad de servicios completados.
  * **Destino visual previsto:** modal “Ficha del Conductor”.

* **`create_driver(...)`**
  * **SQL invocado:** `sp_driver_create`, con entradas parametrizadas. `car_plate` es opcional.
  * **Resultado:** `driver_id`.
  * **Destino visual previsto:** formulario “Registrar Nuevo Conductor”, con opción de vincular un camión disponible.

* **`update_driver(driver_id, ...)`**
  * **SQL invocado:** `sp_driver_update`.
  * **Resultado:** `driver_id`.
  * **Destino visual previsto:** acción de edición del conductor.

* **`delete_driver(driver_id)`**
  * **SQL invocado:** `sp_driver_delete`.
  * **Resultado:** `driver_id` y `result`.
  * **Destino visual previsto:** acción de baja; SQL verifica servicios asignados/en tránsito, desvincula el camión y aplica baja lógica.

* **`get_driver_kpis()`**
  * **SQL invocado:** `sp_driver_get_kpis`.
  * **Resultado:** total de conductores, conductores con camión, en ruta y en reserva.
  * **Destino visual previsto:** tarjetas KPI de la página de Conductores.

* **`list_unassigned_cars()`**
  * **SQL invocado:** `sp_car_list_unassigned`.
  * **Resultado:** camiones disponibles sin conductor (`plate`, marca, modelo, color, capacidad y propietario).
  * **Destino visual previsto:** selector de camión del formulario de registro.

Los métodos delegan el mapeo de filas a `execute_single_result_set`, `execute_single_row` y `execute_result_sets` de `logistics/services/sql_result_service.py`. El detalle del conductor recorre y valida los tres result sets; no se consultan directamente UDF desde Python. `fn_driver_get_car_owner` existe en SQL, pero `sp_driver_get_by_id` obtiene el propietario con su propio `JOIN`.

#### Controladores y endpoints API (`logistics/views/drivers_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `DriversApiView.get()` | `list_drivers()` | `GET /api/people/drivers/` |
| `DriversApiView.post()` | `create_driver(...)` | `POST /api/people/drivers/` |
| `DriversApiView.get()` | `get_driver(driver_id)` | `GET /api/people/drivers/{driver_id}/` |
| `DriversApiView.put()` | `update_driver(...)` | `PUT /api/people/drivers/{driver_id}/` |
| `DriversApiView.delete()` | `delete_driver(driver_id)` | `DELETE /api/people/drivers/{driver_id}/` |
| `DriverKpisApiView.get()` | `get_driver_kpis()` | `GET /api/people/drivers/kpis/` |
| `UnassignedCarsApiView.get()` | `list_unassigned_cars()` | `GET /api/people/drivers/cars/unassigned/` |

Se requiere autenticación y `is_staff`. Las entradas usan `first_name`, `last_name`, `ci`, `email`, `license`, `primary_mobile`, `address` y, opcionalmente, `car_plate`. Los errores SQL `52019–52027` se traducen a HTTP 400, 404 o 409; los no reconocidos se registran y responden HTTP 500. Las rutas están registradas en `config/urls.py` y consumidas por `logistics/templates/logistics/admin/people/drivers.html` y `logistics/static/logistics/admin/js/drivers.js`, integrando `POST /api/fleet/cars/{plate}/assign-driver/` para asignar camiones y `window.UserContactsModal` del bloque 3.1.

**Validación realizada:** `manage.py test logistics` pasa con 66 pruebas y `manage.py check` no reporta problemas. En modo de solo lectura contra SQL Server local, `sp_driver_list` devolvió 5 conductores, `sp_driver_get_kpis` devolvió 5 totales (4 con camión, 1 en ruta y 1 en reserva), `sp_car_list_unassigned` devolvió 5 camiones disponibles y el detalle se mapeó en sus tres result sets. Las pruebas de API verifican autenticación, permisos de `is_staff` y el mapeo de la regla `52027` a HTTP 409. No se crearon, actualizaron ni dieron de baja conductores o camiones reales.

### 3.4. Propietarios de camión (`car_owner` y `users`)

**Estado:** servicios, endpoints y plantilla conectados.

La vista `logistics/templates/logistics/admin/people/car_owners.html` carga los KPI y el listado desde la API y permite consultar la flota, administrar contactos, registrar, editar y dar de baja propietarios. La lógica de integridad continúa en SQL Server. La tabla usa los campos devueltos por `sp_car_owner_list` y el detalle consume los cuatro result sets mapeados por el servicio; `car_owner_id` también identifica al usuario propietario según la clave primaria de `car_owner`.

La exportación Excel permanece indicada como no disponible porque no existe un endpoint para esa acción.

#### Servicios SQL (`logistics/services/car_owners_service.py`)

* **`list_car_owners()`**
  * **SQL invocado:** `sp_car_owner_list`.
  * **Dependencia SQL interna:** `fn_owner_car_count`.
  * **Resultado:** propietarios con identificación, datos personales, CRPVA, teléfonos, placas agregadas y cantidad de camiones.
  * **Destino visual previsto:** tabla “Listado de Propietarios”.

* **`get_car_owner(car_owner_id)`**
  * **SQL invocado:** `sp_car_owner_get_by_id`.
  * **Dependencias SQL internas:** `fn_owner_car_count`, `sp_user_mobiles_get`, `sp_user_addresses_get` y la función tabular `fn_owner_get_cars`.
  * **Result sets:** exige cuatro, mapeados explícitamente como `car_owner`, `mobiles`, `addresses` y `cars`.
  * **Resultado:** perfil, contactos y vehículos vinculados con sus datos y conductor asignado.
  * **Destino visual previsto:** modal “Flota Perteneciente a...” / ficha del propietario.

* **`create_car_owner(...)`**
  * **SQL invocado:** `sp_car_owner_create`.
  * **Resultado:** `car_owner_id`.
  * **Destino visual previsto:** formulario “Registrar Propietario de Camión”, incluidos CRPVA, contactos y dirección.

* **`update_car_owner(car_owner_id, ...)`**
  * **SQL invocado:** `sp_car_owner_update`.
  * **Resultado:** `car_owner_id`.
  * **Destino visual previsto:** acción de edición del propietario.

* **`delete_car_owner(car_owner_id)`**
  * **SQL invocado:** `sp_car_owner_delete`.
  * **Resultado:** `car_owner_id` y `result`.
  * **Destino visual previsto:** acción de baja; SQL rechaza propietarios con camiones activos y aplica baja lógica.

* **`get_car_owner_kpis()`**
  * **SQL invocado:** `sp_car_owner_get_kpis`.
  * **Dependencias SQL internas:** `fn_fleet_cars_with_driver_count` y `fn_owner_car_count`.
  * **Resultado:** `total_owners`, `total_cars`, `cars_with_active_driver` y `multi_vehicle_owners`.
  * **Destino visual previsto:** tarjetas KPI de Propietarios.

Los métodos usan los helpers de `logistics/services/sql_result_service.py`; el detalle itera y valida los cuatro result sets del procedimiento. Las funciones SQL se consumen internamente mediante los SP, sin duplicar la lógica en Python.

#### Controladores y endpoints API (`logistics/views/car_owners_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `CarOwnersApiView.get()` | `list_car_owners()` | `GET /api/people/car-owners/` |
| `CarOwnersApiView.post()` | `create_car_owner(...)` | `POST /api/people/car-owners/` |
| `CarOwnersApiView.get()` | `get_car_owner(car_owner_id)` | `GET /api/people/car-owners/{car_owner_id}/` |
| `CarOwnersApiView.put()` | `update_car_owner(...)` | `PUT /api/people/car-owners/{car_owner_id}/` |
| `CarOwnersApiView.delete()` | `delete_car_owner(car_owner_id)` | `DELETE /api/people/car-owners/{car_owner_id}/` |
| `CarOwnerKpisApiView.get()` | `get_car_owner_kpis()` | `GET /api/people/car-owners/kpis/` |

Se requiere autenticación y `is_staff`. Las entradas usan `first_name`, `last_name`, `ci`, `crpva`, `email`, `primary_mobile`, `secondary_mobile` y `address`. Los errores SQL `52028–52036` se traducen a HTTP 400, 404 o 409; los no reconocidos se registran y responden HTTP 500. Las rutas están registradas en `config/urls.py`; las plantillas todavía no consumen estos endpoints.

**Validación realizada:** `manage.py test logistics` pasa con 71 pruebas y `manage.py check` no reporta problemas. En modo de solo lectura contra SQL Server local, `sp_car_owner_list` devolvió 4 propietarios, `sp_car_owner_get_kpis` devolvió 4 propietarios, 9 vehículos, 4 con conductor y 3 propietarios multi-vehículo; el detalle se mapeó en sus cuatro result sets y mostró los vehículos asociados. Las pruebas de API verifican autenticación, permisos de `is_staff` y el mapeo de la regla `52036` (propietario con camiones activos) a HTTP 409. No se crearon, actualizaron ni dieron de baja propietarios o vehículos reales.

La conexión de interfaz se validó con `manage.py check`, las seis pruebas dirigidas de servicios/API/página de propietarios, `node --check` y una comprobación de que los selectores JavaScript existen en la plantilla. La consulta de contratos SQL utilizada para el mapeo fue de solo lectura; no se ejecutaron altas, actualizaciones ni bajas reales.

### 3.5. Staff (`staff` y `users`)

**Estado:** servicios, endpoints y plantilla conectados (`staff.html` + `staff.js`).

La tabla, las tarjetas KPI y los selectores de nodo consumen los endpoints existentes. La ficha se construye a partir del registro del listado porque el contrato no ofrece GET de detalle individual; los teléfonos y direcciones usan el modal compartido. El formulario envía `is_admin` como booleano y `node_id` como entero o `NULL` según el rol. La contraseña provisional se valida y hashea en el controlador Django; el navegador solo envía el texto al endpoint por la petición autenticada y no lo conserva después del alta.

#### Servicios SQL (`logistics/services/staff_service.py`)

* **`list_staff()`**
  * **SQL invocado:** `sp_staff_list`.
  * **Resultado:** filas con datos personales, correo, teléfono principal, rol administrativo, nodo/ciudad asignada y estado activo.
  * **Destino visual previsto:** tabla “Directorio de Personal Staff”.

* **`list_staff_nodes()`**
  * **SQL invocado:** reutiliza `sp_get_all_nodes` mediante el servicio SQL de nodos ya existente.
  * **Resultado:** catálogo de nodos activos con ID y datos geográficos.
  * **Destino visual previsto:** selector de ciudad/nodo para el alta y edición del staff regional.

* **`create_staff(...)`**
  * **SQL invocado:** `sp_staff_create`, con parámetros enlazados.
  * **Preparación de contraseña:** la vista genera un hash Django con `make_password`; solo el hash se entrega al servicio/SP. Se ejecutan los validadores de contraseña configurados en Django.
  * **Resultado:** `staff_id`.
  * **Destino visual previsto:** formulario “Registrar Miembro del Staff”.

* **`update_staff(staff_id, ...)`**
  * **SQL invocado:** `sp_staff_update`.
  * **Resultado:** `staff_id`.
  * **Destino visual previsto:** edición de datos, rol y nodo. No cambia la contraseña.

* **`delete_staff(staff_id)`**
  * **SQL invocado:** `sp_staff_delete`.
  * **Resultado:** `staff_id` y `result`.
  * **Destino visual previsto:** acción para dar de baja al miembro y retirar el acceso según las reglas de SQL.

* **`get_staff_kpis()`**
  * **SQL invocado:** `sp_staff_get_kpis`.
  * **Resultado:** `total_staff`, `general_admins`, `regional_staff` y `covered_nodes`.
  * **Destino visual previsto:** las cuatro tarjetas KPI de Staff.

No existe un SP de detalle individual en el contrato 3.5; el SP de listado entrega los datos para la tabla. El SP de creación requiere correo, hash de contraseña, teléfono principal y rol. Para `is_admin = true`, `node_id` debe ser `NULL`; para staff regional, `node_id` es obligatorio. Estas reglas se validan en SQL y se comprueban también en la entrada de la API. El catálogo de nodos pertenece al bloque de Geografía y no se duplica aquí.

#### Controladores y endpoints API (`logistics/views/staff_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `StaffApiView.get()` | `list_staff()` | `GET /api/people/staff/` |
| `StaffApiView.post()` | `create_staff(...)` | `POST /api/people/staff/` |
| `StaffApiView.put()` | `update_staff(...)` | `PUT /api/people/staff/{staff_id}/` |
| `StaffApiView.delete()` | `delete_staff(staff_id)` | `DELETE /api/people/staff/{staff_id}/` |
| `StaffKpisApiView.get()` | `get_staff_kpis()` | `GET /api/people/staff/kpis/` |
| `StaffNodesApiView.get()` | `list_staff_nodes()` | `GET /api/people/staff/nodes/` |

Se requiere autenticación y `is_staff`. La entrada de alta recibe `first_name`, `last_name`, `ci`, `email`, `password`, `is_admin`, `node_id`, `primary_mobile` y opcionalmente `address`; edición recibe identidad, correo, rol y nodo, sin contraseña. La API no expone detalle individual, porque no hay SP equivalente en el contrato. Los errores SQL `52037–52048` se traducen a HTTP 400, 404 o 409. Las rutas están registradas en `config/urls.py`; la plantilla de Staff consume estos endpoints.

**Validación realizada:** `manage.py test logistics` pasa con 79 pruebas y `manage.py check` no reporta problemas. En modo de solo lectura contra SQL Server local, `sp_staff_list` devolvió 5 miembros, `sp_staff_get_kpis` devolvió 5 totales (2 administradores generales, 3 regionales y 4 nodos cubiertos), y `sp_get_all_nodes` devolvió 120 nodos activos para el selector. Las pruebas verifican que el alta envía un hash Django y no la contraseña original, la regla rol/nodo, autenticación, permisos de `is_staff` y errores SQL. Se observó que un registro preexistente está marcado como administrador general y tiene un nodo asignado, combinación que el SP de alta/edición rechaza; no se modificaron datos existentes ni se ejecutaron altas, ediciones o bajas reales.

La integración de interfaz se validó con nueve pruebas dirigidas de servicios/API/página en una base SQLite de pruebas, `manage.py check`, `node --check` y una comprobación de que los selectores JavaScript existen en la plantilla. No se ejecutaron escrituras de negocio contra SQL Server.

## 4. Menú Flete

### 4.1. Vehículos (`car`)

**Estado:** servicios, endpoints y pantalla de flota conectados.

#### Servicios SQL (`logistics/services/cars_service.py`)

* **`list_cars()`**
  * **SQL invocado:** `sp_car_list`.
  * **Dependencia SQL interna:** `fn_car_operational_status`.
  * **Resultado:** vehículos con características, conductor y teléfono, propietario/CRPVA, mantenimiento y estado operativo.
  * **Destino visual previsto:** tabla “Listado de Vehículos Registrados”.

* **`get_car(plate)`**
  * **SQL invocado:** `sp_car_get_by_plate`.
  * **Dependencia SQL interna:** `fn_car_operational_status`.
  * **Resultado:** ficha del vehículo, incluyendo conductor/licencia y datos de propietario/CRPVA.
  * **Destino visual previsto:** modal “Ficha Técnica del Camión”.

* **`create_car(...)`**
  * **SQL invocado:** `sp_car_create`.
  * **Resultado:** placa del vehículo.
  * **Destino visual previsto:** formulario de registro; permite propietario obligatorio, conductor opcional y estado de mantenimiento.

* **`update_car(plate, ...)`**
  * **SQL invocado:** `sp_car_update`.
  * **Resultado:** placa del vehículo.
  * **Destino visual previsto:** edición de marca, modelo, color, capacidad y mantenimiento.

* **`assign_car_driver(plate, driver_id)`**
  * **SQL invocado:** `sp_car_assign_driver`.
  * **Resultado:** placa y conductor asignado.
  * **Destino visual previsto:** acción para asignar/cambiar conductor. SQL valida la regla 1:1 y bloquea cambios si el conductor tiene servicios activos.

* **`unassign_car_driver(plate)`**
  * **SQL invocado:** `sp_car_unassign_driver`.
  * **Resultado:** placa y `unassigned_driver_id`.
  * **Destino visual previsto:** acción “Desvincular conductor”; SQL valida que no tenga servicios activos.

* **`delete_car(plate)`**
  * **SQL invocado:** `sp_car_delete`.
  * **Resultado:** placa y `result`.
  * **Destino visual previsto:** baja del vehículo; SQL impide la baja cuando el conductor asignado tiene servicios activos.

* **`get_car_kpis()`**
  * **SQL invocado:** `sp_car_get_kpis`.
  * **Dependencia SQL interna:** `fn_car_fleet_ratio`.
  * **Resultado:** `total_cars`, `operational_cars`, `available_without_driver`, `cars_in_maintenance` y `operational_percentage`.
  * **Destino visual previsto:** tarjetas KPI y barra de porcentaje operativo de la flota.

* **`list_car_owner_options()`**
  * **SQL invocado:** `sp_car_owner_list_simple`.
  * **Resultado:** `car_owner_id`, `owner_name` y `crpva`.
  * **Destino visual previsto:** selector de propietario en el formulario de vehículo.

El selector de conductores puede reutilizar `GET /api/people/drivers/`, cuyo listado entrega ID, vehículo asignado y estado operativo. No se repite lógica de disponibilidad en Python; las operaciones de alta/asignación delegan las restricciones a los procedimientos SQL. Todas las entradas se envían parametrizadas.

#### Controladores y endpoints API (`logistics/views/cars_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `CarsApiView.get()` | `list_cars()` | `GET /api/fleet/cars/` |
| `CarsApiView.post()` | `create_car(...)` | `POST /api/fleet/cars/` |
| `CarsApiView.get()` | `get_car(plate)` | `GET /api/fleet/cars/{plate}/` |
| `CarsApiView.put()` | `update_car(plate, ...)` | `PUT /api/fleet/cars/{plate}/` |
| `CarsApiView.delete()` | `delete_car(plate)` | `DELETE /api/fleet/cars/{plate}/` |
| `CarKpisApiView.get()` | `get_car_kpis()` | `GET /api/fleet/cars/kpis/` |
| `CarOwnerOptionsApiView.get()` | `list_car_owner_options()` | `GET /api/fleet/cars/owners/` |
| `CarDriverAssignmentApiView.post()` | `assign_car_driver(plate, driver_id)` | `POST /api/fleet/cars/{plate}/assign-driver/` |
| `CarDriverUnassignmentApiView.post()` | `unassign_car_driver(plate)` | `POST /api/fleet/cars/{plate}/unassign-driver/` |

Se requiere autenticación y `is_staff`. La entrada de alta recibe `plate`, `brand`, `model`, `color`, `capacity`, `car_owner_id` y opcionalmente `driver_id` e `in_maintenance`; la edición requiere los datos físicos y el indicador de mantenimiento. Los errores SQL `53002–53022` se traducen a HTTP 400, 404 o 409. Errores no reconocidos se registran y responden HTTP 500. Las rutas están registradas en `config/urls.py`.

La plantilla `logistics/templates/logistics/admin/fleet/vehicles.html` y `logistics/static/logistics/admin/js/vehicles.js` consumen estos endpoints para KPI, tabla, ficha, alta, edición, asignación/desvinculación y baja. El formulario de edición refleja el contrato actual: no cambia el propietario y permite modificar marca, modelo, color, capacidad y mantenimiento. El selector muestra conductores sin vehículo y el conductor actual de ese camión, filtrando por `vehicle_plate` solo para presentación; SQL Server mantiene la validación definitiva 1:1 y de servicios activos. Los atributos sin respaldo en el contrato (por ejemplo, año, carrocería, SOAT e inspección) no se presentan como datos reales.

**Validación realizada:** `manage.py test logistics` pasa con 85 pruebas y `manage.py check` no reporta problemas. En modo de solo lectura contra SQL Server local, `sp_car_list` devolvió 9 vehículos, `sp_car_get_by_plate` devolvió la ficha completa, `sp_car_get_kpis` devolvió 9 en total (4 operativos, 4 sin conductor y 1 en mantenimiento; 44.44 % operativos) y `sp_car_owner_list_simple` devolvió 4 opciones de propietario. Las pruebas verifican parámetros, validación, permisos y la regla `53016` (conductor asignado a otro vehículo) traducida a HTTP 409. No se crearon, actualizaron, asignaron, desvincularon ni dieron de baja vehículos reales.

Para conectar la pantalla se ejecutaron `manage.py test logistics.tests.CarsServiceTests logistics.tests.CarsApiTests` (7 pruebas), `manage.py check`, `node --check` sobre `vehicles.js`, comprobación de IDs JS/HTML y `git diff --check`. No se realizaron escrituras de negocio en SQL Server.

## 5. Menú Geografía

### 5.1. Zonas (`geographic_zone`)

**Estado:** servicios, endpoints y pantalla de zonas conectados.

#### Servicios SQL (`logistics/services/zones_service.py`)

* **`list_zones()`**
  * **SQL invocado:** `sp_zone_list`.
  * **Resultado:** zonas con código, tipo de cobertura, descripción, tarifa base, coordenadas y cantidad de servicios creados en el mes.
  * **Destino visual previsto:** tabla y ficha de detalle de Zonas.

* **`list_coverage_types()`**
  * **SQL invocado:** consulta fija de solo lectura a `dbo.coverage_type` para recuperar los tipos activos; no interpola valores externos.
  * **Resultado:** `coverage_type_id` y `coverage_type`.
  * **Destino visual previsto:** selector de cobertura de los formularios de alta/edición. El contrato 5.1 no define un SP para este catálogo.

* **`create_zone(...)`**
  * **SQL invocado:** `sp_zone_create`.
  * **Resultado:** `zone_id`.
  * **Destino visual previsto:** formulario de alta de zona.

* **`update_zone(zone_id, ...)`**
  * **SQL invocado:** `sp_zone_update`.
  * **Resultado:** `zone_id`.
  * **Destino visual previsto:** edición de datos, cobertura, tarifa y coordenadas.

* **`delete_zone(zone_id)`**
  * **SQL invocado:** `sp_zone_delete`.
  * **Resultado:** `zone_id` y `result`.
  * **Destino visual previsto:** baja lógica; SQL impide retirar zonas con servicios abiertos.

* **`get_zone_kpis()`**
  * **SQL invocado:** `sp_zone_get_kpis`.
  * **Resultado:** zonas totales, anillos, municipios satélite y zona de mayor demanda con sus servicios y porcentaje.
  * **Destino visual previsto:** tarjetas KPI de Zonas.

Las tarifas se envían como `Decimal` y se validan para `DECIMAL(12,2)`; los demás datos de alta/edición se enlazan como parámetros SQL. El SP de listado incluye los campos necesarios para la ficha, por lo que no se requiere un procedimiento adicional de detalle.

#### Controladores y endpoints API (`logistics/views/zones_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `ZonesApiView.get()` | `list_zones()` | `GET /api/geography/zones/` |
| `ZonesApiView.post()` | `create_zone(...)` | `POST /api/geography/zones/` |
| `ZonesApiView.put()` | `update_zone(zone_id, ...)` | `PUT /api/geography/zones/{zone_id}/` |
| `ZonesApiView.delete()` | `delete_zone(zone_id)` | `DELETE /api/geography/zones/{zone_id}/` |
| `ZoneKpisApiView.get()` | `get_zone_kpis()` | `GET /api/geography/zones/kpis/` |
| `ZoneCoverageTypesApiView.get()` | `list_coverage_types()` | `GET /api/geography/zones/coverage-types/` |

Se requiere autenticación y `is_staff`. Los errores SQL `54001–54007` se traducen a HTTP 400, 404 o 409. Las rutas están registradas en `config/urls.py`.

La plantilla `logistics/templates/logistics/admin/geography/zones.html` y `logistics/static/logistics/admin/js/zones.js` consumen los endpoints para KPI, tabla, tipos de cobertura, alta, edición y baja. El detalle se construye con la fila del listado porque no existe GET individual. La tabla y el detalle etiquetan el conteo como servicios creados durante el mes; no se presenta como cantidad de servicios activos. Los tipos se cargan del catálogo activo y las tarifas respetan hasta dos decimales. No se ofrece exportación Excel porque no existe ese endpoint.

**Validación realizada:** `manage.py test logistics` pasa con 91 pruebas y `manage.py check` no reporta problemas. En modo de solo lectura contra SQL Server local, `sp_zone_list` devolvió 5 zonas, el catálogo devolvió 3 tipos de cobertura y `sp_zone_get_kpis` devolvió 5 zonas (3 anillos y 2 municipios satélite); la zona de mayor demanda fue “Warnes Industrial”, con 2 servicios y 33.33 %. Las pruebas verifican validación de tarifa, parámetros SQL, permisos y la regla `54007` (zona con servicios abiertos) traducida a HTTP 409. No se crearon, actualizaron ni dieron de baja zonas reales.

Para conectar la pantalla se ejecutaron `manage.py test logistics.tests.ZonesServiceTests logistics.tests.ZonesApiTests` (7 pruebas), `manage.py check`, `node --check` sobre `zones.js`, comprobación de IDs JS/HTML y `git diff --check`. No se realizaron escrituras de negocio en SQL Server.

### 5.2. Ciudades / Nodos (`nodes`)

**Estado:** servicios, endpoints y pantalla de ciudades conectados.

#### Servicios SQL (`logistics/services/nodes_service.py`)

* **`list_nodes()`**
  * **SQL invocado:** `sp_get_all_nodes`, mediante `sql_node_service.sp_get_all_nodes()`.
  * **Resultado:** nodos activos con ID, ciudad, departamento, coordenadas, habilitación y cantidad de rutas conectadas.
  * **Destino visual previsto:** tabla de Ciudades/Nodos y mapa.

* **`get_node(node_id)`**
  * **SQL invocado:** `sp_get_all_nodes`; selecciona el nodo solicitado del resultado completo, ya que el contrato no define SP de detalle.
  * **Destino visual previsto:** carga de datos para editar una ciudad.

* **`list_listed_nodes()`**
  * **SQL invocado:** función tabular `fn_nodes_get_listed`.
  * **Resultado:** nodos habilitados para envíos.
  * **Destino visual previsto:** selectores de origen/destino que requieran ciudades habilitadas.

* **`create_node(...)`**
  * **SQL invocado:** `sp_insert_node`, mediante el wrapper `sql_node_service.sp_create_node`.
  * **Resultado:** `node_id` generado por SQL Server.
  * **Destino visual previsto:** formulario para registrar una ciudad; `listed` es opcional y por defecto `false`.

* **`update_node(node_id, ...)`**
  * **SQL invocado:** `sp_node_update`.
  * **Resultado:** `node_id`.
  * **Destino visual previsto:** edición de nombre, departamento y coordenadas.

* **`toggle_node_listed(node_id, listed)`**
  * **SQL invocado:** `sp_node_toggle_listed`.
  * **Resultado:** `node_id` y `listed`.
  * **Destino visual previsto:** acción para habilitar o deshabilitar la ciudad para solicitudes de envío.

* **`delete_node(node_id)`**
  * **SQL invocado:** `sp_delete_node`, mediante el wrapper existente `sql_node_service.sp_delete_node`.
  * **Resultado:** la API devuelve `node_id` y estado; el SP usa `0` para éxito y `2` para nodo inexistente.
  * **Destino visual previsto:** baja lógica de una ciudad.

* **`get_node_kpis()`**
  * **SQL invocado:** `sp_node_get_kpis`.
  * **Resultado:** total, habilitados, no habilitados y departamentos cubiertos.
  * **Destino visual previsto:** las cuatro tarjetas KPI de Ciudades.

El helper legado `sp_insert_node` de la API de árboles conserva su firma anterior. Para el CRUD geográfico, `sp_create_node` usa la firma actual del SP, que genera el ID automáticamente; así se evita cambiar el contrato de árboles en esta etapa. Las coordenadas se validan en los rangos geográficos y los parámetros de escritura se envían enlazados a SQL.

#### Controladores y endpoints API (`logistics/views/nodes_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `NodesApiView.get()` | `list_nodes()` | `GET /api/geography/nodes/` |
| `NodesApiView.get()` | `get_node(node_id)` | `GET /api/geography/nodes/{node_id}/` |
| `NodesApiView.post()` | `create_node(...)` | `POST /api/geography/nodes/` |
| `NodesApiView.put()` | `update_node(node_id, ...)` | `PUT /api/geography/nodes/{node_id}/` |
| `NodesApiView.delete()` | `delete_node(node_id)` | `DELETE /api/geography/nodes/{node_id}/` |
| `ListedNodesApiView.get()` | `list_listed_nodes()` | `GET /api/geography/nodes/listed/` |
| `NodeListedApiView.patch()` | `toggle_node_listed(node_id, listed)` | `PATCH /api/geography/nodes/{node_id}/listed/` |
| `NodeKpisApiView.get()` | `get_node_kpis()` | `GET /api/geography/nodes/kpis/` |

Se requiere autenticación y `is_staff`. Los errores SQL `54008–54013` se traducen a HTTP 400, 404 o 409; la baja convierte el estado `2` del SP en HTTP 404. Las rutas están registradas en `config/urls.py`.

La plantilla `logistics/templates/logistics/admin/geography/cities.html` y `logistics/static/logistics/admin/js/cities.js` consumen los endpoints para KPI, tabla, filtros por `listed`, detalle, alta, edición, habilitación/deshabilitación y baja. El detalle y el conteo de rutas conectadas se muestran desde los nodos ya cargados. La edición no cambia `listed`, porque el endpoint PUT no lo admite; ese estado se modifica por PATCH. La baja lógica oculta el nodo y lo deshabilita, pero no elimina ni valida las aristas conectadas: la confirmación advierte cuántas rutas activas están asociadas y no bloquea la operación en JavaScript. No existe endpoint de exportación Excel; la acción se presenta como no disponible.

**Validación realizada:** `manage.py test logistics` pasa con 100 pruebas y `manage.py check` no reporta problemas. En modo de solo lectura contra SQL Server local, `sp_get_all_nodes` devolvió 120 nodos, `fn_nodes_get_listed` devolvió 31 ciudades habilitadas y `sp_node_get_kpis` devolvió 120 totales, 31 habilitados, 89 no habilitados y 9 departamentos. También se verificó la lectura individual desde el listado completo. Las pruebas validan coordenadas, parámetros, permisos, el resultado del ID generado y la conversión del estado `2` de `sp_delete_node` a HTTP 404. No se crearon, actualizaron, habilitaron, deshabilitaron ni dieron de baja nodos reales.

Para conectar la pantalla se ejecutaron `manage.py test logistics.tests.NodesServiceTests logistics.tests.NodesApiTests` (10 pruebas), `manage.py check`, `node --check` sobre `cities.js`, comprobación de IDs JS/HTML y `git diff --check`. No se realizaron escrituras de negocio en SQL Server.

### 5.3. Rutas y Aristas (`edges`)

**Estado:** servicios/endpoints implementados y pantalla de administración conectada.

#### Servicios SQL (`logistics/services/routes_service.py`)

* **`list_edges()`**
  * **SQL invocado:** `sp_edge_list`.
  * **Dependencia SQL interna:** función tabular `fn_calculate_route_costs` para desglosar el costo del tramo inverso cuando exista.
  * **Resultado:** tramos dirigidos con origen/destino, distancia, tiempo, combustible, otros costos, total, bloqueo y datos del tramo de retorno.
  * **Destino visual previsto:** tabla de Rutas/Aristas.

* **`get_edge(origin_node, destination_node)`**
  * **SQL invocado:** `sp_edge_get`.
  * **Dependencia SQL interna:** `fn_calculate_route_costs`.
  * **Resultado:** respuesta agrupada en `edge` y `direct_route_costs` (ida/retorno), con desglose de costos y disponibilidad de la ruta directa.
  * **Destino visual previsto:** ficha/modal del tramo.

* **`create_edge(...)`**
  * **SQL invocado:** `sp_edge_create`.
  * **Resultado:** `origin_node` y `destination_node`.
  * **Destino visual previsto:** formulario de nuevo tramo dirigido, con distancia, duración, costos, bloqueo y `google_json` opcional.

* **`update_edge(old_origin_node, old_destination_node, ...)`**
  * **SQL invocado:** `sp_edge_update`.
  * **Resultado:** los nuevos IDs de origen/destino.
  * **Destino visual previsto:** edición de datos o extremos del tramo.

* **`delete_edge(origin_node, destination_node)`**
  * **SQL invocado:** `sp_edge_delete`.
  * **Resultado:** extremos del tramo y `result`; SQL aplica baja lógica.
  * **Destino visual previsto:** acción de baja de tramo.

* **`toggle_edge_locked(origin_node, destination_node, locked_road)`**
  * **SQL invocado:** `sp_edge_toggle_locked`.
  * **Resultado:** extremos y estado `locked_road`.
  * **Destino visual previsto:** acción de bloquear/desbloquear carretera.

* **`get_edge_kpis()`**
  * **SQL invocado:** `sp_edge_get_kpis`.
  * **Resultado:** cantidad de tramos, distancia total, bloqueados y costo promedio de combustible.
  * **Destino visual previsto:** tarjetas KPI de Rutas.

* **`list_active_edge_alerts()`**
  * **SQL invocado:** `sp_edge_list_active_alerts`.
  * **Resultado:** tramos bloqueados con `last_updated_at`; descripción se mantiene nula porque no hay esos atributos en el esquema.
  * **Destino visual previsto:** lista de alertas/restricciones activas.

* **`calculate_optimal_route(origin_node, destination_node, weight_grams)`**
  * **SQL invocado:** `sp_route_calculate_optimal`.
  * **Result sets:** exige dos; `summary` contiene los totales y ajustes por peso, `segments` contiene los tramos ordenados.
  * **Destino visual previsto:** resumen de ruta calculada y tabla/gráfico de waypoints.

Las tarifas, distancias y costos se validan como `DECIMAL(12,2)`; duración como hora ISO, coordenadas de nodos se referencian por ID, y `google_json` se valida/serializa como JSON. Las reglas de nodos activos, duplicados, costos, bloqueo y camino disponible permanecen en SQL Server. La ruta óptima incluye los tramos bloqueados en su cálculo y los señala en el resultado, de acuerdo con el SP.

#### Controladores y endpoints API (`logistics/views/routes_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `RoutesApiView.get()` | `list_edges()` | `GET /api/geography/routes/` |
| `RoutesApiView.post()` | `create_edge(...)` | `POST /api/geography/routes/` |
| `RoutesApiView.get()` | `get_edge(origin_node, destination_node)` | `GET /api/geography/routes/{origin_node}/{destination_node}/` |
| `RoutesApiView.put()` | `update_edge(...)` | `PUT /api/geography/routes/{origin_node}/{destination_node}/` |
| `RoutesApiView.delete()` | `delete_edge(origin_node, destination_node)` | `DELETE /api/geography/routes/{origin_node}/{destination_node}/` |
| `RouteKpisApiView.get()` | `get_edge_kpis()` | `GET /api/geography/routes/kpis/` |
| `ActiveRouteAlertsApiView.get()` | `list_active_edge_alerts()` | `GET /api/geography/routes/alerts/` |
| `EdgeLockApiView.patch()` | `toggle_edge_locked(...)` | `PATCH /api/geography/routes/{origin_node}/{destination_node}/locked/` |
| `OptimalRouteApiView.post()` | `calculate_optimal_route(...)` | `POST /api/geography/routes/calculate/` |

El cálculo recibe `{ "origin_node": 1, "destination_node": 2, "weight_grams": 1000 }`. Se requiere autenticación y `is_staff`. Los errores SQL `54014–54034` se traducen a HTTP 400, 404, 409 o 500. Las rutas están registradas en `config/urls.py`.

La pantalla `logistics/templates/logistics/admin/geography/routes.html` y su cliente `logistics/static/logistics/admin/js/routes.js` consumen los endpoints de nodos, tramos, KPIs y alertas para listar, consultar detalle, crear, editar, bloquear/desbloquear y dar de baja tramos. La edición conserva el `google_json` ya almacenado cuando no se ofrece un editor visual para ese atributo. La UI presenta `cash_cost` como otros costos agrupados, pues el esquema no separa peajes ni viáticos; muestra el tramo inverso solo si existe como arista dirigida independiente. El cálculo óptimo permanece fuera de esta pantalla para la etapa del mapa.

**Validación realizada:** `manage.py test logistics` pasa con 109 pruebas y `manage.py check` no reporta problemas. En modo de solo lectura contra SQL Server local, `sp_edge_list` devolvió 57 tramos, `sp_edge_get` devolvió detalle y costos de ida/retorno en un result set, `sp_edge_get_kpis` devolvió 11,448.28 km y 6 tramos bloqueados, y `sp_edge_list_active_alerts` devolvió 6 alertas/restricciones. `sp_route_calculate_optimal` se verificó con los nodos habilitados 21 → 8 y peso 1,000 g; mapeó correctamente el resumen y el tramo en sus dos result sets e identificó que el tramo está bloqueado. Las pruebas cubren validación de parámetros/JSON, contrato multip-result set, autenticación y traducción de `54026` a HTTP 404. No se crearon, actualizaron, bloquearon, desbloquearon ni dieron de baja aristas reales.

Para validar la integración visual se ejecutaron las pruebas focalizadas `RoutesServiceTests` y `RoutesApiTests`, `manage.py check`, `node --check` sobre `routes.js` y `git diff --check`. La prueba de renderizado verifica los endpoints expuestos y que los valores de ejemplo ya no aparezcan. No se realizaron escrituras de negocio en SQL Server.

### 5.4. Mapa de Ruta (`nodes`, `edges`)

#### Servicio (`logistics/services/graph_service.py`)

| Función | SQL invocado | Resultado |
|---|---|---|
| `get_map_data()` | `EXEC dbo.sp_map_get_graph_data` | Mapea estrictamente los tres result sets: nodos, aristas y alertas por bloqueo. |

El endpoint conserva el contrato de mapa `nodes`/`edges`, incluyendo `origin`, `destination`, `locked`, `time`, `polyline` y `two_way`; se añade `alerts` con las filas del tercer result set. La forma de la polilínea se extrae de `google_json`; JSON inválido o sin `directions.overview_polyline` produce una polilínea nula. Los otros consumidores de `graph_service` (grafo académico y demo en memoria) no se modifican.

#### Controlador

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `GraphDataView.get()` | `get_map_data()` | `GET /api/graph/` |

El endpoint `GET /api/graph/` permanece público y conserva su ruta. La página pública `logistics/templates/logistics/map_view.html` ya consume ese contrato para dibujar ciudades y polilíneas con Google Maps. La pantalla administrativa `logistics/templates/logistics/admin/geography/route_map.html` y `logistics/static/logistics/admin/js/route_map.js` también cargan el grafo, nodos, aristas y alertas desde este endpoint; los selectores de cálculo solo muestran nodos `listed`.

El cálculo de esa pantalla consume `POST /api/geography/routes/calculate/`; el algoritmo Dijkstra y el ajuste por peso permanecen en SQL Server. La UI representa `cash_cost` como otros costos agrupados y advierte si la ruta calculada incluye aristas bloqueadas, que el SP no excluye. El campo visible en kg se convierte a gramos para el contrato del API. La pantalla de mapa mantiene su `LoginRequiredMixin`, mientras que el endpoint de cálculo requiere `is_staff`; por ello, el cliente muestra el error 403 para usuarios autenticados sin ese permiso en lugar de simular un resultado. El gráfico de costos se dibuja en Canvas nativo, sin asumir una dependencia Chart.js que no está cargada en la plantilla base.

**Validación realizada:** las 3 pruebas focalizadas pasan; `manage.py check` y `git diff --check` pasan. En SQL Server local, `sp_map_get_graph_data` devolvió 120 nodos, 57 aristas y 6 alertas/bloqueos; `GET /api/graph/` respondió HTTP 200 con las mismas cantidades. Las pruebas cubren los tres result sets, normalización de aristas bidireccionales, extracción de polilínea, propagación de alertas y respuesta del controlador. Solo se hicieron lecturas.

Para validar la integración visual se añade `RouteMapPageTests.test_route_map_page_exposes_graph_and_calculation_apis`; también se ejecutan las pruebas existentes `MapGraphDataServiceTests`, `GraphDataApiTests`, `RoutesServiceTests` y `RoutesApiTests`, `manage.py check`, `node --check` sobre `route_map.js` y `git diff --check`. Estas pruebas no ejecutan escrituras de negocio en SQL Server.

## 6.1. Estados de Servicio (`service_status`)

#### Servicio (`logistics/services/cargo_services_service.py`)

| Función | SQL invocado | Resultado |
|---|---|---|
| `list_service_statuses()` | `EXEC dbo.sp_service_status_list` | Lista estados y su estado activo. Ya se usa en el formulario de Operaciones. |
| `get_service_status_kpis()` | `EXEC dbo.sp_service_status_get_kpis` | Un registro con total/activos y estado operativo con mayor volumen y porcentaje. |
| `get_service_status_flow()` | `EXEC dbo.sp_service_status_get_flow` | Exige dos result sets y los retorna como `statuses` y `transitions`. |

#### Controladores y endpoints

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `CargoServiceStatusesApiView.get()` | `list_service_statuses()` | `GET /api/catalogs/service-statuses/` |
| `ServiceStatusKpisApiView.get()` | `get_service_status_kpis()` | `GET /api/catalogs/service-statuses/kpis/` |
| `ServiceStatusFlowApiView.get()` | `get_service_status_flow()` | `GET /api/catalogs/service-statuses/flow/` |
| `CargoServiceStatusesApiView.get()` | `list_service_statuses()` | `GET /api/operations/cargo-services/statuses/` (ruta existente, conservada) |

El catálogo no ofrece operaciones de alta, edición ni activación: los IDs 1–5 y sus transiciones son fijos en la lógica de SQL Server. La plantilla no se modificó; sus textos/campos de muestra que no existen en el esquema deben alinearse en la futura fase de integración visual.

**Validación realizada:** las 15 pruebas de servicio y controlador de Operaciones pasan; `manage.py check` y `git diff --check` pasan. Contra SQL Server local, el catálogo devuelve cinco estados activos; los KPIs reportan cinco totales/activos y Pendiente como el estado con más servicios (1, 33.33%); el flujo retorna cinco estados y seis transiciones. Se verificaron los tres procedimientos en modo de solo lectura.

**Integración visual 6.1:** la plantilla `logistics/templates/logistics/admin/catalogs/service_statuses.html` y `logistics/static/logistics/admin/js/service_statuses.js` usan `GET /api/catalogs/service-statuses/`, `GET /api/catalogs/service-statuses/kpis/` y `GET /api/catalogs/service-statuses/flow/`. La pantalla muestra los cinco estados reales, los indicadores del SP, el flujo fijo y las seis transiciones admitidas. Se eliminaron acciones y campos ficticios de alta, edición, código, ícono, notificaciones y GPS, porque el catálogo SQL Server no ofrece esas operaciones ni esos datos.

## 6.2. Métodos de Pago (`payment_method`)

#### Servicio (`logistics/services/payments_service.py`)

| Función | SQL invocado | Resultado |
|---|---|---|
| `list_payment_methods()` | `EXEC dbo.sp_payment_method_list` | Lista métodos, estado activo y fechas; reutilizada por el selector de comprobantes. |
| `create_payment_method(method_name)` | `EXEC dbo.sp_payment_method_create` | Crea el método activo y retorna su ID y nombre. |
| `update_payment_method(payment_method_id, method_name)` | `EXEC dbo.sp_payment_method_update` | Actualiza el nombre por ID y retorna el registro. |
| `get_payment_method(payment_method_id)` | `EXEC dbo.sp_payment_method_get_by_id` | Retorna detalle, estado y auditoría; exige una fila. |
| `get_payment_method_kpis()` | `EXEC dbo.sp_payment_method_get_kpis` | Retorna métodos activos/digitales y recaudación mensual por método. |

Los nombres se recortan y validan con el límite de `VARCHAR(50)`; IDs se validan y todos los valores se envían como parámetros. Los errores SQL `54101–54106` se traducen a HTTP 400, 404 o 409. No se ofrece borrado ni administración de campos que no existen en el esquema.

#### Controladores y endpoints

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `PaymentMethodCatalogApiView.get()` | `list_payment_methods()` | `GET /api/catalogs/payment-methods/` |
| `PaymentMethodCatalogApiView.post()` | `create_payment_method(method_name)` | `POST /api/catalogs/payment-methods/` |
| `PaymentMethodKpisApiView.get()` | `get_payment_method_kpis()` | `GET /api/catalogs/payment-methods/kpis/` |
| `PaymentMethodDetailApiView.get()` | `get_payment_method(payment_method_id)` | `GET /api/catalogs/payment-methods/{payment_method_id}/` |
| `PaymentMethodDetailApiView.put()` | `update_payment_method(payment_method_id, method_name)` | `PUT /api/catalogs/payment-methods/{payment_method_id}/` |
| `PaymentMethodsForReceiptApiView.get()` | `list_payment_methods()` | `GET /api/operations/payments/methods/` (ruta existente, conservada) |

La creación deja el método activo por defecto. No se exponen titulares, NIT, comisiones, conciliación ni datos de voucher: el esquema no los almacena. La plantilla no se modificó; sus campos de muestra deben alinearse durante la integración visual.

**Validación realizada:** las 16 pruebas de servicio/controlador de Pagos pasan; `manage.py check`, `git diff --check` y las comprobaciones Pylance de sintaxis pasan. En SQL Server local, se verificaron cinco métodos activos, cuatro métodos digitales y el detalle de Efectivo. Los KPIs reportan Transferencia como mayor recaudación del mes: 950 de 2,500 (38%). Se consultaron únicamente procedimientos de lectura; no se crearon ni actualizaron métodos reales.

**Integración visual 6.2:** la plantilla `logistics/templates/logistics/admin/catalogs/payment_methods.html` y `logistics/static/logistics/admin/js/payment_methods.js` consumen el listado, KPIs, detalle, creación y actualización existentes. La pantalla muestra únicamente ID, nombre, estado y auditoría disponibles en SQL Server. Se eliminaron datos ficticios de canales, entidades, comisiones, vouchers, conciliación y titulares. Los POST/PUT mantienen la validación y los errores SQL de SQL Server; no existe borrado en el catálogo.

## 7.1. Log de Auditoría (`audit_log`)

**Estado:** servicios y endpoints de lectura/exportación implementados; la plantilla aún no consume estos endpoints.

#### Servicio (`logistics/services/audit_log_service.py`)

| Función | SQL invocado | Resultado |
|---|---|---|
| `list_audit_events(...)` | `EXEC dbo.sp_audit_log_list` | Mapea dos result sets: total de registros y página de eventos. |
| `get_audit_log_kpis()` | `EXEC dbo.sp_audit_log_get_kpis` | Mapea dos result sets: fila de KPIs y distribución por tipo de evento. |
| `list_audit_log_users()` | `EXEC dbo.sp_audit_log_get_users` | Lista actores, estado y cantidad de eventos. |
| `get_audit_event(audit_log_id)` | `EXEC dbo.sp_audit_log_get_by_id` | Devuelve el detalle de un evento o `None` si no existe. |
| `export_audit_events(...)` | `EXEC dbo.sp_audit_log_export_data` | Recupera filas filtradas para exportar. |
| `record_audit_event(...)` | `EXEC dbo.sp_audit_log_record_event` | Registra un evento explícito; no se invoca automáticamente desde todas las operaciones. |

Las fechas, filtros, IDs y paginación se validan antes de enviarse como parámetros. El helper de registro exige que los callers preparen y redacten los snapshots; no hay endpoint público para escribir eventos. No se expuso `sp_audit_log_purge`, que corresponde a una tarea de retención destructiva.

#### Controladores y endpoints (`logistics/views/audit_log_api_views.py`)

| Clase/método HTTP | Servicio invocado | Endpoint |
|---|---|---|
| `AuditLogListApiView.get()` | `list_audit_events(...)` | `GET /api/system/audit-log/` |
| `AuditLogKpisApiView.get()` | `get_audit_log_kpis()` | `GET /api/system/audit-log/kpis/` |
| `AuditLogUsersApiView.get()` | `list_audit_log_users()` | `GET /api/system/audit-log/users/` |
| `AuditLogDetailApiView.get()` | `get_audit_event(audit_log_id)` | `GET /api/system/audit-log/{audit_log_id}/` |
| `AuditLogExportApiView.get()` | `export_audit_events(...)` | `GET /api/system/audit-log/export/?format=csv\|xlsx\|json\|pdf` |

Todos los endpoints requieren autenticación y `is_staff`. La lista admite `from_date`, `to_date`, `event_type`, `actor_name`, `page_number` y `page_size`; la exportación acepta los mismos filtros y genera CSV, XLSX, JSON o PDF. Los errores SQL `57001–57006` se traducen a respuestas HTTP de validación o recurso no encontrado; errores no reconocidos se registran y responden HTTP 500.

**Validación realizada:** las 13 pruebas focalizadas de servicio/controlador pasan y `manage.py check` no reporta problemas. En SQL Server local se verificaron los result sets de lista y KPIs, 22 actores y el contrato de detalle; la consulta de exportación con filtro de fecha devolvió cero filas. Se probaron los formatos de exportación. No se ejecutó purga ni escritura real de eventos.

**Integración visual 7.1:** la plantilla `logistics/templates/logistics/admin/system/audit_log.html` y `logistics/static/logistics/admin/js/audit_log.js` consumen los endpoints staff de listado paginado, KPIs, usuarios, detalle y exportación. La UI reemplaza los datos de ejemplo por filtros reales, paginación, snapshots JSON y descarga CSV/XLSX/JSON/PDF usando los mismos filtros. No presenta ni invoca la purga ni el registro manual de eventos.

## 7.2. Triggers de Negocio e Integridad

Los triggers de integridad y auditoría permanecen en SQL Server y se disparan automáticamente al ejecutar las operaciones existentes; Django no duplica esas reglas ni publica endpoints para invocar triggers directamente.

`logistics.middleware.DatabaseAuditContextMiddleware`, registrado después de `AuthenticationMiddleware`, establece `SESSION_CONTEXT` (`actor_name`, `actor_id`, `ip_address`) durante las peticiones autenticadas. Los valores se envían como parámetros; la IP proviene de `REMOTE_ADDR`, no de cabeceras reenviadas por el cliente. Al terminar la petición, las tres claves se limpian con `NULL`; si la limpieza falla, la conexión se cierra para evitar reutilizar contexto residual. La middleware se omite en motores que no sean SQL Server.

Así, las operaciones de Django que actualizan vehículos, conductores, servicios, pagos, nodos y otras tablas auditadas permiten que sus triggers apliquen integridad, mantengan puntos de fidelidad y atribuyan los eventos al usuario autenticado. La lógica y sus errores siguen perteneciendo a la BD.

**Validación realizada:** pasan las tres pruebas de middleware; `manage.py check` y `git diff --check` pasan. En SQL Server se comprobó que el actor, ID e IP están disponibles durante la petición y que las claves quedan en `NULL` al salir. Esta verificación no ejecutó operaciones de negocio ni alteró filas.