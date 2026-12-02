# Business Logic & Stored Procedures Reference — Don Freddy Logistics

TOTAL ORIGINAL ESTIMADO [120]

## Estado de implementación de la base de datos

El diseño SQL ya fue separado en los tres archivos dashboard:

* `logistics/data/db/procedures/dashboard/dash_procedures.sql`: 97 procedimientos implementados y validados.
* `logistics/data/db/functions/dashboard/dash_functions.sql`: 28 funciones implementadas y validadas.
* `logistics/data/db/triggers/dashboard/dash_triggers.sql`: triggers genéricos de auditoría temporal, integridad, baja lógica y auditoría automática.

Django debe considerar esta arquitectura como la capa de acceso al motor SQL Server:

* Los procedimientos almacenados contienen las operaciones de negocio y las consultas de dashboard.
* Las funciones escalares/tabulares son reglas de cálculo reutilizables y no deben duplicarse innecesariamente en Python.
* Los triggers mantienen `updated_at`, integridad, bajas lógicas, puntos de fidelidad y auditoría; Django no debe repetir esas reglas.
* Las consultas de datos se ejecutan preferentemente con parámetros, no concatenando valores SQL.
* La respuesta de un procedimiento con varios result sets debe mapearse por orden en la capa Django.
* Los errores SQL con `THROW` deben convertirse en errores de negocio controlados por la vista/controlador correspondiente.

### Contrato de auditoría con Django

`audit_log` incluye `event_type`, `action_name`, `actor_name`, `actor_id`, `ip_address`, `result_status`, `is_critical`, `context_json`, `trigger_chain`, además de la operación, tabla, fila y snapshots OLD/NEW.

Antes de ejecutar un procedimiento iniciado por un usuario autenticado, Django puede establecer el contexto de la conexión con `SESSION_CONTEXT`:

* `actor_name`: nombre de usuario Django.
* `actor_id`: ID del usuario en `dbo.users`.
* `ip_address`: dirección IP registrada para la solicitud.

Si no existe contexto, los procedimientos registran `system_sp` y los triggers registran `system_trigger`. Django debe limpiar o reemplazar el contexto al reutilizar una conexión del pool.

Los métodos `sp_audit_log_record_event`, `sp_audit_log_list`, `sp_audit_log_get_by_id`, `sp_audit_log_export_data`, `sp_audit_log_get_users`, `sp_audit_log_get_kpis` y `sp_audit_log_purge` son la interfaz SQL del registro de auditoría.

## 1. Dashboard (Métricas Principales) [9]
**Objetivo:** Alimentar los cuadros de resumen, contadores y KPIs de la pantalla inicial.

* **`sp_dashboard_get_kpis`** [SP]  
  * **Propósito:** Devuelve los contadores principales en un solo dataset: total de servicios del mes, ingresos recaudados, conductores activos, vehículos disponibles y clientes registrados.
* **`sp_dashboard_get_recent_services`** [SP]  
  * **Propósito:** Retorna los últimos NNN servicios registrados con su cliente, chofer, ruta y estado actual.
* **`fn_get_monthly_revenue`** [UDF - Escalar]  
  * **Propósito:** Retorna el monto total recaudado en un mes y año específicos.
* **`fn_get_fleet_availability_ratio`** [UDF - Tabular]  
  * **Propósito:** Retorna una fila tabular con las columnas `en_ruta`, `total` y `porcentaje` de la flota de camiones; alimenta la tarjeta "Flota Operativa" (progress bar y subtexto "X de Y camiones en ruta").
* **`sp_dashboard_get_pending_balances`** [SP]  
  * **Propósito:** Agrega a nivel global el total adeudado (`SUM` de saldos pendientes) y la cantidad de servicios con saldo > 0; alimenta la tarjeta "Saldos por Cobrar".
* **`fn_get_monthly_collection_rate`** [UDF - Escalar]  
  * **Propósito:** Recibe `@month` y `@year` y retorna el porcentaje cobrado vs. acordado `(total_pagado / total_agreed_price) * 100` del período; alimenta el subtexto "X% cobrado" de la tarjeta de recaudación.
* **`fn_get_service_count_variation`** [UDF - Escalar]  
  * **Propósito:** Compara el conteo de servicios del mes actual vs. el mes anterior y retorna el `Δ%` de variación; alimenta el subtexto "X% más/menos que el mes anterior".
* **`sp_dashboard_get_revenue_by_month`** [SP]  
  * **Propósito:** Devuelve una tabla con `(mes, año, total_ingresos)` para los últimos N meses consecutivos; alimenta el gráfico de área "Ingresos por Servicios (Últimos 6 meses)".
* **`sp_dashboard_get_services_by_type`** [SP]  
  * **Propósito:** Retorna el conteo (y porcentaje) de servicios agrupados por tipo de carga (Mudanza, Flete Urbano, Interdepartamental); alimenta el gráfico de dona "Tipo de Carga".

---

## 2. Menú: Operaciones [22]

### 2.1. Servicios de Transporte (cargo_service) [13]
* **`sp_cargo_service_list`** [SP]  
  * **Propósito:** Listado paginado y filtrado de servicios (por rango de fechas, cliente, chofer o estado).
* **`sp_cargo_service_get_by_id`** [SP]  
  * **Propósito:** Retorna la información completa de un servicio específico (cliente, zona, conductor, vehículo asignado, montos y estado).
* **`sp_cargo_service_create`** [SP]  
  * **Propósito:** Registra un nuevo servicio de carga validando existencia de cliente y zona, asignando estado inicial 'Pendiente' y precio acordado.
* **`sp_cargo_service_update`** [SP]  
  * **Propósito:** Actualiza datos del servicio (detalle de carga, fecha/hora programada, precio acordado).
* **`sp_cargo_service_assign_driver`** [SP]  
  * **Propósito:** Asigna un chofer disponible a un servicio programado, verificando disponibilidad antes de la asignación.
* **`sp_cargo_service_change_status`** [SP]  
  * **Propósito:** Cambia el estado del servicio (ej. Pendiente → En tránsito → Completado → Cancelado).
* **`fn_is_driver_available`** [UDF - Escalar]  
  * **Propósito:** Recibe `@driver_id` y `@date_time` y retorna 1 si el chofer no tiene otro servicio en ese horario, o 0 si está ocupado.
* **`fn_cargo_service_suggest_price`** [UDF - Escalar]  
  * **Propósito:** Calcula un precio sugerido en base a la distancia/costos de la ruta y tipo de carga.
* **`sp_cargo_service_get_kpis`** [SP]  
  * **Propósito:** Retorna los contadores de estado del mes para la vista de Operaciones: total servicios, en tránsito (activos), pendientes sin chofer asignado, y completados/entregados con éxito. Reutilizable en cualquier vista que requiera estos indicadores operacionales.
* **`sp_cargo_service_get_unassigned`** [SP]  
  * **Propósito:** Retorna la lista de servicios en estado 'Pendiente' que no tienen chofer asignado (`driver_id IS NULL`); alimenta el KPI "Por Asignar" y el dropdown del modal de asignación rápida.
* **`fn_get_services_count_by_status`** [UDF - Escalar]  
  * **Propósito:** Recibe `@status_id` y opcionalmente `@month`/`@year`; retorna el conteo de servicios en ese estado para el período indicado. Permite calcular los KPIs de "En Tránsito", "Completados" y "Cancelados" de forma independiente.
* **`sp_customer_list_simple`** [SP]  
  * **Propósito:** Versión liviana de listado de clientes (`customer_id`, nombre completo, CI, teléfono principal) pensada para poblar dropdowns/selects en formularios (modal Nuevo Servicio). Sin paginación ni joins pesados.
* **`sp_driver_list_available`** [SP]  
  * **Propósito:** Retorna los conductores que tienen camión asignado y no están ocupados en un `@date_time` dado, combinando `sp_driver_list` con `fn_is_driver_available`; alimenta el select "Conductor & Camión Asignado" del modal de nuevo servicio y de asignación.

### 2.2. Pagos (payment_receipt) [9]
* **`sp_payment_receipt_list`** [SP]  
  * **Propósito:** Listado de recibos de pago emitidos, con filtros por servicio, cliente, método de pago y fechas.
* **`sp_payment_receipt_get_by_id`** [SP]  
  * **Propósito:** Retorna el detalle completo de un recibo específico para emisión/impresión (recibo digital modal).
* **`sp_payment_receipt_create`** [SP]  
  * **Propósito:** Registra un pago asociado a un servicio, validando que el monto no supere el saldo pendiente.
* **`fn_cargo_service_total_paid`** [UDF - Escalar]  
  * **Propósito:** Calcula la suma total de pagos realizados a un servicio (`@cargo_service_id`).
* **`fn_cargo_service_balance`** [UDF - Escalar]  
  * **Propósito:** Retorna el saldo adeudado (`agreed_price` - total_pagado) de un servicio de carga.
* **`fn_is_service_fully_paid`** [UDF - Escalar]  
  * **Propósito:** Retorna 1 si el servicio está cancelado en su totalidad, 0 si tiene saldo pendiente.
* **`sp_payment_get_kpis_by_method`** [SP]  
  * **Propósito:** Retorna el monto total recaudado y su porcentaje sobre el total del mes, desglosado por método de pago (Efectivo, QR, Transferencia); alimenta las tarjetas KPI "Cobros vía QR/Banco" y "Cobros en Efectivo" de la vista de Pagos.
* **`sp_cargo_service_list_with_balance`** [SP]  
  * **Propósito:** Retorna únicamente los servicios que tienen saldo pendiente mayor a cero (`balance > 0`), incluyendo el monto acordado, lo pagado y lo que resta; alimenta el dropdown "Servicio con Saldo Pendiente" del modal Registrar Pago.
* **`sp_payment_get_revenue_variation`** [SP]  
  * **Propósito:** Compara la recaudación total del mes actual vs. el mes anterior y retorna el monto, el porcentaje de variación (Δ%) y la etiqueta direccional (sube/baja); alimenta el subtexto "+X% vs mes previo" de la tarjeta Recaudación. Reutiliza internamente `fn_get_monthly_revenue`.

---

## 3. Menú: Personas [40]

### 3.1. Teléfonos y Direcciones Multivalor (Común para Personas) [4]
* **`sp_user_mobiles_get`** [SP / TVF]  
  * **Propósito:** Obtiene la lista de teléfonos de un usuario (`user_id`). Alimenta la columna "Teléfonos" en todas las tablas de personas y la ficha de detalle de cualquier actor del sistema.
* **`sp_user_mobile_add`** [SP] / **`sp_user_mobile_delete`** [SP]  
  * **Propósito:** Agrega o elimina un número de teléfono de un usuario.
* **`sp_user_addresses_get`** [SP / TVF]  
  * **Propósito:** Obtiene la lista de direcciones de residencia de un usuario. Alimenta el campo "Dirección Principal" en tablas y fichas de detalle.
* **`sp_user_address_add`** [SP] / **`sp_user_address_delete`** [SP]  
  * **Propósito:** Agrega o elimina una dirección de residencia de un usuario.

### 3.2. Clientes (customer y users) [10]
* **`sp_customer_list`** [SP]  
  * **Propósito:** Lista todos los clientes con sus datos personales, puntos de fidelidad, teléfonos y conteo de servicios contratados; alimenta la tabla principal "Directorio de Clientes".
* **`sp_customer_get_by_id`** [SP]  
  * **Propósito:** Obtiene el perfil completo de un cliente, sus direcciones, teléfonos y servicios; alimenta el modal "Ficha del Cliente".
* **`sp_customer_create`** [SP]  
  * **Propósito:** Inserta en `users` y en `customer` (transacción atómica), junto a su teléfono y dirección inicial; respaldado por el modal "Registrar Nuevo Cliente".
* **`sp_customer_update`** [SP]  
  * **Propósito:** Actualiza datos del cliente (nombre, email, CI).
* **`sp_customer_delete`** [SP]  
  * **Propósito:** Da de baja un cliente (controlando integridad referencial).
* **`sp_customer_get_kpis`** [SP]  
  * **Propósito:** Retorna los contadores para las 4 tarjetas KPI de la vista: total clientes, total puntos de fidelidad acumulados, clientes con servicios en curso (estado activo), y clientes frecuentes (con más de N servicios completados).
* **`fn_customer_total_services`** [UDF - Escalar]  
  * **Propósito:** Recibe `@customer_id` y retorna el conteo total de servicios contratados por ese cliente; alimenta la columna "Servicios" en la tabla de clientes y el campo "Servicios contratados" en la ficha modal.
* **`fn_customer_is_frequent`** [UDF - Escalar]  
  * **Propósito:** Recibe `@customer_id` y un umbral `@min_services`; retorna 1 si el cliente supera ese número de servicios completados (es "frecuente/VIP"), 0 si no. Reutilizable para clasificación y filtros.
* **`fn_customer_total_loyalty_points`** [UDF - Escalar]  
  * **Propósito:** Retorna la suma total de `loyalty_points` de todos los clientes activos; alimenta el KPI "Puntos de Fidelidad" global en la vista.
* **`fn_customer_active_services_count`** [UDF - Escalar]  
  * **Propósito:** Retorna el conteo de clientes distintos que tienen al menos un servicio en estado activo (En Tránsito o Asignado); alimenta el KPI "Con Servicios en Curso".

### 3.3. Conductores (driver y users) [11]
* **`sp_driver_list`** [SP]  
  * **Propósito:** Lista choferes con su número de licencia, vehículo asignado (si tiene), teléfonos y estado operativo (En Ruta / Disponible / En Reserva); alimenta la tabla "Nómina de Conductores".
* **`sp_driver_get_by_id`** [SP]  
  * **Propósito:** Obtiene el detalle de un conductor: CI, teléfono, vehículo vinculado (placa y modelo), propietario del camión y conteo de servicios completados; alimenta el modal "Ficha del Conductor".
* **`sp_driver_create`** [SP]  
  * **Propósito:** Inserta usuario y conductor asignando número de licencia y, opcionalmente, camión (respetando regla 1:1); respaldado por el modal "Registrar Nuevo Conductor".
* **`sp_driver_update`** [SP]  
  * **Propósito:** Actualiza datos del conductor y su licencia.
* **`sp_driver_delete`** [SP]  
  * **Propósito:** Elimina o inhabilita un conductor y desvincula sus asignaciones.
* **`fn_get_driver_assigned_car`** [UDF - Escalar]  
  * **Propósito:** Retorna la placa del camión actualmente asignado al conductor (o `NULL`); se usa en el listado de la tabla (columna "Vehículo Asignado") y en el modal de ficha.
* **`sp_driver_get_kpis`** [SP]  
  * **Propósito:** Retorna los 4 contadores KPI de la vista: total conductores registrados, con camión asignado (operativos 1:1), en ruta actualmente (con servicio en estado "En Tránsito"), y sin camión asignado (en reserva).
* **`fn_driver_completed_services_count`** [UDF - Escalar]  
  * **Propósito:** Recibe `@driver_id` y retorna el número de servicios completados por ese conductor; alimenta el campo "Servicios completados" en la ficha modal.
* **`fn_driver_operational_status`** [UDF - Escalar]  
  * **Propósito:** Recibe `@driver_id` y retorna su estado operativo como texto: 'En Ruta' (si tiene servicio activo), 'Disponible' (tiene camión pero sin servicio activo) o 'En Reserva' (sin camión asignado); alimenta la columna "Estado Operativo" de la tabla.
* **`sp_car_list_unassigned`** [SP]  
  * **Propósito:** Retorna los camiones que no tienen `driver_id` asignado; alimenta el select "Asignar Camión (Regla 1:1)" en el modal de nuevo conductor.
* **`fn_driver_get_car_owner`** [UDF - Escalar]  
  * **Propósito:** Recibe `@driver_id` y retorna el nombre del propietario del camión que conduce; alimenta el campo "Propietario del camión" en la ficha modal del conductor.

### 3.4. Propietarios de Camión (car_owner y users) [10]
* **`sp_car_owner_list`** [SP]  
  * **Propósito:** Lista propietarios con su CRPVA, teléfonos, camiones que posee (placas) y conteo total; alimenta la tabla "Listado de Propietarios".
* **`sp_car_owner_get_by_id`** [SP]  
  * **Propósito:** Obtiene datos del propietario y la lista de sus camiones registrados; alimenta el modal "Flota Perteneciente a...".
* **`sp_car_owner_create`** [SP]  
  * **Propósito:** Registra un nuevo propietario con su CRPVA, datos de contacto, teléfono y dirección; respaldado por el modal "Registrar Propietario de Camión".
* **`sp_car_owner_update`** [SP]  
  * **Propósito:** Actualiza datos de contacto o CRPVA del propietario.
* **`sp_car_owner_delete`** [SP]  
  * **Propósito:** Elimina un propietario (validando si tiene camiones activos asociados).
* **`fn_owner_get_cars`** [TVF - Tabla]  
  * **Propósito:** Devuelve la lista de vehículos pertenecientes a un `car_owner_id`, con placa, marca/modelo, color, capacidad y chofer asignado; alimenta la tabla del modal "Flota del Propietario".
* **`sp_car_owner_get_kpis`** [SP]  
  * **Propósito:** Retorna los 4 contadores KPI de la vista: total propietarios registrados, total camiones de la flota, camiones con chofer asignado (operativos), y propietarios con 2 o más vehículos (multi-vehículo).
* **`fn_owner_car_count`** [UDF - Escalar]  
  * **Propósito:** Recibe `@car_owner_id` y retorna el número de camiones registrados a su nombre; alimenta la columna "Total Camiones" en la tabla de propietarios.
* **`fn_owner_is_multi_vehicle`** [UDF - Escalar]  
  * **Propósito:** Recibe `@car_owner_id` y retorna 1 si posee 2 o más camiones (es propietario "multi-vehículo"), 0 si tiene uno solo; usado para el KPI "Dueños Multi-Vehículo" y para filtros.
* **`fn_fleet_cars_with_driver_count`** [UDF - Escalar]  
  * **Propósito:** Retorna el conteo global de camiones que tienen `driver_id` asignado (no NULL); alimenta el KPI "Vehículos con Chofer / Operativos" en la vista de propietarios. Reutilizable también en Dashboard y Flete.

### 3.5. Staff (staff y users) [5]
* **`sp_staff_list`** [SP]  
  * **Propósito:** Lista todo el personal administrativo con su CI, correo, teléfono, rol (`is_admin`), ciudad/nodo asignado y estado activo; alimenta la tabla "Directorio de Personal Staff".
* **`sp_staff_create`** [SP]  
  * **Propósito:** Registra un nuevo miembro del equipo de apoyo con email (usuario de acceso), contraseña provisional, rol y ciudad asignada; respaldado por el modal "Registrar Miembro del Staff".
* **`sp_staff_update`** [SP]  
  * **Propósito:** Actualiza datos personales y bandera `is_admin`.
* **`sp_staff_delete`** [SP]  
  * **Propósito:** Elimina o retira acceso a un miembro del staff.
* **`sp_staff_get_kpis`** [SP]  
  * **Propósito:** Retorna los 4 contadores KPI de la vista: total personal staff, administradores generales (`is_admin = 1`), encargados regionales (`is_admin = 0`) y ciudades/nodos distintos con al menos un miembro asignado.

---

## 4. Menú: Flete [12]

### 4.1. Vehículos (car) [12]
* **`sp_car_list`** [SP]  
  * **Propósito:** Lista los camiones con su marca, modelo, capacidad, chofer asignado (nombre + teléfono), propietario (nombre + CRPVA) y estado operativo; alimenta la tabla "Listado de Vehículos Registrados".
* **`sp_car_get_by_plate`** [SP]  
  * **Propósito:** Retorna el detalle completo de un vehículo por su placa (capacidad, color, propietario, CRPVA, conductor titular, estado); alimenta el modal "Ficha Técnica del Camión".
* **`sp_car_create`** [SP]  
  * **Propósito:** Registra un vehículo asociándolo a un propietario (`car_owner_id`) y opcionalmente a un conductor; respaldado por el modal "Registrar Nuevo Vehículo en Flota".
* **`sp_car_update`** [SP]  
  * **Propósito:** Actualiza datos mecánicos/físicos del vehículo (color, capacidad, etc.).
* **`sp_car_assign_driver`** [SP]  
  * **Propósito:** Asigna un chofer a un camión asegurando la regla 1:1 (un chofer solo en un camión a la vez); respaldado por el modal "Asignar / Cambiar Conductor".
* **`sp_car_unassign_driver`** [SP]  
  * **Propósito:** Desvincula el chofer del vehículo (`driver_id = NULL`); opción "Desvincular conductor" del modal de asignación.
* **`sp_car_delete`** [SP]  
  * **Propósito:** Da de baja un vehículo.
* **`sp_car_get_kpis`** [SP]  
  * **Propósito:** Retorna los 4 contadores KPI de la vista: total camiones en flota, operativos con chofer asignado (+ porcentaje para la progress bar), disponibles sin chofer, y en mantenimiento. Reutiliza internamente `fn_fleet_cars_with_driver_count`.
* **`fn_car_operational_status`** [UDF - Escalar]  
  * **Propósito:** Recibe `@plate` y retorna el estado operativo del vehículo como texto: 'En Ruta' (con servicio activo), 'En Operación' (con chofer, sin servicio en curso), 'Disponible' (sin chofer), 'En Mantenimiento' (campo `in_maintenance = 1`); alimenta la columna "Estado" de la tabla y la ficha modal.
* **`fn_car_assigned_driver_name`** [UDF - Escalar]  
  * **Propósito:** Recibe `@plate` y retorna el nombre completo del conductor actualmente asignado (o `NULL`); permite obtener el dato sin un JOIN completo en listados simples.
* **`sp_car_owner_list_simple`** [SP]  
  * **Propósito:** Versión liviana de listado de propietarios (`car_owner_id`, nombre, CRPVA) para poblar el select "Propietario del Camión" en el modal de registro de vehículo. Reutilizable en cualquier formulario que requiera seleccionar un dueño.
* **`fn_car_fleet_ratio`** [UDF - Escalar]  
  * **Propósito:** Retorna el porcentaje de camiones operativos sobre el total de la flota `(con_chofer / total) * 100`; alimenta el valor numérico y el `width` de la progress bar del KPI "Operativos 75% Flota activa". Reutilizable en Dashboard.

---

## 5. Menú: Geografía [17]

### 5.1. Zonas (geographic_zone) [3]
* **`sp_zone_list`** [SP]  
  * **Propósito:** Lista zonas con ID/código, nombre, etiqueta de cobertura, descripción, coordenadas y tarifa base sugerida. Incluye el volumen de servicios del mes por zona para la tabla y la ficha de detalle.
* **`sp_zone_create`** / **`sp_zone_update`** / **`sp_zone_delete`** [SP]  
  * **Propósito:** CRUD completo de zonas; crear y actualizar incluyen nombre, etiqueta de cobertura, descripción, coordenadas y tarifa base sugerida.
* **`sp_zone_get_kpis`** [SP]  
  * **Propósito:** Retorna los cuatro indicadores de la vista: zonas registradas, distritos/anillos de Santa Cruz, municipios satélites y zona con mayor demanda con su porcentaje de servicios. Reutilizable en otras vistas que requieran métricas de cobertura.

### 5.2. Ciudades / Nodos (nodes) [5]
*(Nota: Ya existen `sp_get_all_nodes`, `sp_insert_node`, `sp_delete_node`, `fn_node_exists`. Reutilizar `fn_nodes_get_listed` para selects que deban mostrar solo ciudades habilitadas.)*
* **`sp_node_update`** [SP]  
  * **Propósito:** Actualiza nombre, departamento o coordenadas de una ciudad.
* **`sp_node_toggle_listed`** [SP]  
  * **Propósito:** Activa/desactiva si una ciudad está habilitada (`listed = 1/0`) para solicitar envíos.
* **`fn_nodes_get_listed`** [TVF - Tabla]  
  * **Propósito:** Retorna únicamente las ciudades habilitadas para operar envíos de carga; reutilizable en formularios de rutas y servicios.
* **`sp_node_get_kpis`** [SP]  
  * **Propósito:** Retorna el total de nodos, ciudades habilitadas, ciudades sin habilitar y departamentos cubiertos; alimenta las cuatro tarjetas KPI de Ciudades.
* **`sp_get_all_nodes`** [SP existente, ampliar resultado]  
  * **Propósito:** Además de ID, ciudad, departamento, coordenadas y `listed`, incluye la cantidad de rutas conectadas por nodo para la tabla. `sp_insert_node` debe permitir indicar `listed` al registrar una ciudad.

### 5.3. Rutas y Aristas (edges) [8]
* **`sp_edge_list`** [SP]  
  * **Propósito:** Lista los tramos dirigidos con origen/destino (ID y nombre), distancia, tiempo estimado, costo de combustible (`gas_cost`), otros costos agrupados (`cash_cost`), costo directo de ida y del tramo inverso de retorno, y estado vial. No calcula una ruta alternativa entre esos nodos.
* **`sp_edge_get`** [SP]  
  * **Propósito:** Obtiene el detalle de un tramo dirigido entre origen y destino, incluyendo el desglose disponible de combustible y otros costos, y los datos del tramo directo de ida y retorno.
* **`sp_edge_create`** / **`sp_edge_update`** / **`sp_edge_delete`** [SP]  
  * **Propósito:** CRUD de tramos dirigidos; registra o actualiza nodos de origen/destino, distancia, tiempo estimado, combustible (`gas_cost`), otros costos agrupados (`cash_cost`) y estado vial.
* **`sp_edge_toggle_locked`** [SP]  
  * **Propósito:** Bloquea o desbloquea una carretera (`locked_road = 1/0`) ante derrumbes, bloqueos u otras restricciones.
* **`fn_calculate_route_costs`** [TVF - Tabla]  
  * **Propósito:** Devuelve los costos de los tramos directos dirigidos de ida y retorno entre dos nodos, desglosados en combustible (`gas_cost`) y otros costos agrupados (`cash_cost`). No busca una ruta alternativa ni separa peajes y viáticos.
* **`sp_edge_get_kpis`** [SP]  
  * **Propósito:** Retorna tramos registrados, distancia total de la red, cantidad de carreteras bloqueadas y costo promedio de combustible por tramo; alimenta las cuatro tarjetas KPI de Rutas.
* **`sp_edge_list_active_alerts`** [SP]  
  * **Propósito:** Lista los tramos activos con `locked_road = 1`. El esquema no almacena tipo de alerta, descripción ni fecha de inicio; `updated_at` solo indica la última actualización del tramo.
* **`sp_route_calculate_optimal`** [SP]  
  * **Propósito:** Recibe origen, destino y peso de carga; calcula con Dijkstra la ruta de menor costo total (`gas_cost + cash_cost`) sobre las aristas dirigidas. Retorna waypoints, estado de cada tramo, distancia, tiempo, combustible y otros costos agrupados, con totales ajustados por el factor de peso. Los tramos bloqueados se incluyen en el cálculo y se identifican en el resultado.

### 5.4. Mapa de Ruta [1]
* **`sp_map_get_graph_data`** [SP]  
  * **Propósito:** Retorna nodos habilitados y no habilitados con sus IDs, nombres, departamentos, coordenadas/posición de dibujo y `listed`; y aristas dirigidas con extremos, distancias, costos y estado vial. Alimenta el grafo, sus selectores y el contador de nodos/aristas. Incluye la lista de tramos bloqueados de `sp_edge_list_active_alerts`; el cálculo seleccionado se obtiene con `sp_route_calculate_optimal`.

> **Nota de alcance del esquema:** `geographic_zone.coverage_type_id` y `coverage_type` permiten clasificar las zonas; los datos semilla deben incluir las categorías usadas por la vista. En cambio, `edges` solo registra `locked_road`, no el tipo, la descripción ni la fecha de inicio de una alerta. Por ello, el panel puede mostrar tramos marcados como bloqueados, pero no un historial ni detalles de alertas viales. `cash_cost` agrupa los costos no relacionados con combustible y no permite separar peajes de viáticos.

---

## 6. Menú: Catálogos [8]

### 6.1. Estados de Servicio (service_status) [3]
* **`sp_service_status_list`** [SP]  
  * **Propósito:** Lista los estados fijos 1–5 con su ID, `description` y estado activo derivado de `deleted_at`, ordenados por ID. El esquema actual no almacena código, orden separado, color/ícono, reglas, notificaciones ni requisito de GPS; el catálogo no permite crear, renombrar ni desactivar estados.
* **`sp_service_status_get_kpis`** [SP]  
  * **Propósito:** Retorna la cantidad total y activa de estados y el estado operativo con mayor cantidad de servicios entre Pendiente, Asignado y En tránsito, con su porcentaje. El esquema no permite calcular una cantidad de estados que notifican al cliente.
* **`sp_service_status_get_flow`** [SP]  
  * **Propósito:** Retorna los estados ordenados por ID y las transiciones admitidas por `sp_cargo_service_change_status`: 1→2→3→4 y cancelación desde 1, 2 o 3 hacia 5. Indica los requisitos de conductor y ausencia de pagos para cancelar; no hay una tabla de transiciones ni disparadores configurables.

### 6.2. Métodos de Pago (payment_method) [4]
* **`sp_payment_method_list`** [SP]  
  * **Propósito:** Lista ID, nombre y estado activo/inactivo de cada método. El esquema actual solo almacena `method_name` y fechas de auditoría.
* **`sp_payment_method_create`** / **`sp_payment_method_update`** [SP]  
  * **Propósito:** Crea o actualiza el nombre del método; la creación lo deja activo por defecto. Los métodos pueden identificarse por ID en los comprobantes, pero cambiar el nombre también cambia cómo se muestra en consultas históricas.
* **`sp_payment_method_get_kpis`** [SP]  
  * **Propósito:** Retorna la cantidad de métodos activos, canales digitales activos (IDs semilla 2–5), método con mayor monto recaudado este mes y su porcentaje del monto recaudado este mes por métodos activos. No informa conciliación, ya que el esquema no almacena esa configuración.
* **`sp_payment_method_get_by_id`** [SP]  
  * **Propósito:** Obtiene ID, nombre, estado activo/inactivo y fechas de auditoría de un método. No devuelve titular de cuenta, NIT, comisión ni instrucciones, porque esos atributos no existen en el esquema. El registro de pagos se realiza mediante `sp_payment_receipt_create` de Operaciones.

> **Nota de alcance:** `service_status` conserva los IDs fijos 1–5 usados por la lógica de Operaciones; la vista debe alinearse con esos estados (no incluye “En Carga” como estado separado). Las transiciones se documentan desde la regla existente en `sp_cargo_service_change_status`, no desde una configuración de catálogo. Los IDs semilla 2–5 de `payment_method` se cuentan como digitales según la decisión del proyecto; cualquier cambio en esa clasificación requiere actualizar el procedimiento. La conciliación, titular de cuenta, NIT, comisión, canal y datos de voucher no se pueden administrar ni mostrar como configuración real hasta ampliar el esquema.

---

## 7. Menú: Sistema & Triggers de Negocio [12]

### 7.1. Log Auditoría (audit_log) [7]
* **`sp_audit_log_list`** [SP]  
  * **Propósito:** Retorna dos result sets: el total filtrado y la página actual de eventos, ordenados por fecha. Filtra por rango de fechas, `event_type` y `actor_name`; incluye tipo, operación/SP/trigger, actor, tabla afectada y resultado.
* **`sp_audit_log_purge`** [SP]  
  * **Propósito:** Permite purgar registros antiguos anteriores a una fecha dada; es una tarea administrativa de retención, no una acción presente en esta vista.
* **`sp_audit_log_get_kpis`** [SP]  
  * **Propósito:** Retorna dos result sets: los KPI globales y la distribución de eventos por tipo del día actual. Los KPI incluyen eventos de hoy, comparación con ayer, críticas, triggers y sesiones Django vigentes.
* **`sp_audit_log_get_users`** [SP]  
  * **Propósito:** Retorna usuarios Django y actores observados en `audit_log`, con el estado activo y la cantidad de eventos, para poblar el filtro de usuario.
* **`sp_audit_log_get_by_id`** [SP]  
  * **Propósito:** Obtiene el detalle de un evento: fecha/hora, resultado, tipo, usuario, IP de origen, tabla, operación y ejecución asociada, snapshots OLD/NEW y cadena de triggers; alimenta el modal y su opción de exportar un evento como JSON.
* **`sp_audit_log_export_data`** [SP]  
  * **Propósito:** Retorna todos los eventos que cumplen el rango, tipo y actor indicados para exportación. Django convierte el resultado a XLSX, CSV, JSON o PDF.
* **`sp_audit_log_record_event`** [SP]  
  * **Propósito:** Registra eventos de ejecución de SP, autenticación y errores que no capturan los triggers. Puede recibir actor/IP explícitos o leerlos de `SESSION_CONTEXT`; nunca debe almacenar credenciales ni datos sensibles sin redacción.

### 7.2. Triggers de Negocio e Integridad (Esenciales) [5]
* **`trg_car_driver_unique_assignment`** [TRG]  
  * **Propósito:** Garantiza a nivel de base de datos que un chofer (`driver_id`) solo pueda estar asignado a un único vehículo a la vez (regla 1:1).
* **`trg_car_on_driver_delete`** [TRG]  
  * **Propósito:** Resuelve la restricción de SQL Server: al eliminar un chofer, pone en `NULL` su `driver_id` en la tabla `car`.
* **`trg_cargo_service_on_driver_delete`** [TRG]  
  * **Propósito:** Pone en `NULL` el chofer en servicios pendientes si el chofer es retirado.
* **`trg_payment_update_loyalty_points`** [TRG]  
  * **Propósito:** Suma al crear un comprobante activo el importe recibido y resta esa misma cantidad al eliminarlo o darlo de baja. Actualiza también la diferencia ante cambios de cliente o monto y evita puntos negativos.
* **`trg_audit_cargo_service`** / **`trg_audit_payment_receipt`** / **`trg_audit_nodes`** / **`trg_audit_edges`** / **`trg_audit_car`** / **`trg_audit_customer`** / **`trg_audit_driver`** / **`trg_audit_staff`** / **`trg_audit_car_owner`** [TRG]  
  * **Propósito:** Registran INSERT, UPDATE y DELETE en `audit_log`, con snapshots OLD/NEW, clave de fila, actor, IP y contexto disponible. Las entidades dinámicas usan su clave primaria real; `edges` usa `origin_node/destination_node`.
* **`trg_delete_edges_for_deleted_node`** [TRG]  
  * **Propósito:** Da de baja automáticamente las aristas conectadas cuando se da de baja un nodo.

> **Nota de integración:** Django es responsable de refrescar y presentar los datos; SQL Server no transmite “En Vivo” por sí solo. Las sesiones activas se calculan desde `django_session.expire_date`. Django debe establecer `SESSION_CONTEXT` en la conexión antes de las operaciones y limpiar/reemplazar esos valores al liberar o reutilizar la conexión.
```[cite: 1]