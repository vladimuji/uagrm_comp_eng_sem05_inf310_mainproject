DESARROLLO COMPLETO DESDE LA ENTREVISTA HASTA EL DISEÑO FÍSICO DE LA BASE DE DATOS
==============================================
PRIMERA PARTE: TOMA DE DATOS Y DISEÑO CONCEPTUAL
==============================================

# Proyecto de Curso: Sistema de Gestión de Fletes y Mudanzas "Los Camioncitos"

Este proyecto surge como caso de estudio para la materia **Bases de Datos 1** de la carrera de **Ingeniería Informática** en la **Universidad Autónoma Gabriel René Moreno (UAGRM)**. El objetivo principal es realizar el diseño conceptual, lógico y físico de una base de datos que resuelva los problemas logísticos, de tarificación y de registro de una asociación informal de transportistas en Santa Cruz de la Sierra.

## 📋 Transcripción de la Entrevista de Levantamiento de Requerimientos

*   **Entrevistador:** Estudiante de Ingeniería Informática (UAGRM)
*   **Entrevistado:** Don Freddy (Líder del grupo de transportistas)

---

## Transporte de Carga — "Camioncitos de Don Freddy"

**Narración del cliente:**  
> "Soy Don Freddy y dirijo un grupo informal de transporte de carga e itinerante de mudanzas en Santa Cruz. Necesitamos un sistema para gestionar choferes, vehículos, clientes, ubicaciones y la asignación de servicios de flete. Cada chofer es dueño de su propio camión (relación 1:1) y se registra con su nombre completo, carnet de identidad, celular y licencia de conducir. De cada vehículo almacenamos placa, marca, modelo, color y capacidad de carga. Los clientes nos contactan para solicitar servicios detallando el tipo de carga, la fecha/hora requerida, la ubicación de origen y de destino (definidas por Zona y Anillo); cada servicio se asigna a un único chofer con su vehículo y se le registra un precio final acordado. Además, el sistema debe registrar los pagos asociados a cada servicio (monto, fecha y método de pago como efectivo o QR)."

![Diagrama de Clases UML - Los Camioncitos](logistics/static/logistics/admin/img/003-for-conceptual-design.png)

**Suposiciones:**

* Se identifica al cliente de manera única mediante su número de teléfono o documento de identidad.
* Un cliente puede registrar múltiples solicitudes de servicio a lo largo del tiempo, pero cada servicio específico es atendido por un único chofer y un único camión. Si una carga requiere dos camiones, se registran dos servicios independientes.
* Un viaje o servicio tiene exactamente una ubicación de origen y una de destino, las cuales se estructuran en base a catálogos de Zonas y Anillos para el cálculo y estandarización de la tarifa base.

---

## 📐 Diseño Conceptual (UML)

A continuación se presenta el diagrama de clases generado en **StarUML** que modela los requerimientos descritos en la entrevista:

![Diagrama de Clases UML - Los Camioncitos](logistics/static/logistics/admin/img/002-logistica-conceptual-design.png)

==============================================
SEGUNDA PARTE: DISEÑO LÓGICO
==============================================

## 🗄️ Logical Design (UML)

Since we already designed the conceptual idea, so we can go through the logical design, same in **StarUML**, signing the data types, the PK, FK too.

![Diagrama de Clases UML - Los Camioncitos](logistics/static/logistics/admin/img/002-logistica-logical-design.png)

==============================================
TERCERA PARTE: ACTUALIZACIÓN Y NORMALIZACIÓN
==============================================

# Actualización del diseño de la base de datos y normalización

A solicitud del señor Freddy, se ampliaron los requisitos del sistema para que la base de datos contemple el crecimiento de la empresa y la operación del servicio de transporte de carga en distintas ciudades. La actualización funcional se resume en la primera imagen:

![Requisitos solicitados para la actualización del sistema](logistics/static/logistics/admin/img/004-for-conceptual-design.png)

## Cambios reflejados en el diseño conceptual

El nuevo diseño conceptual incorpora las necesidades solicitadas y diferencia conceptos que antes podían confundirse:

- **Usuario y perfiles:** `user` concentra los datos comunes de identificación y acceso. `driver`, `car_owner`, `customer` y `staff` representan perfiles especializados vinculados al usuario. Así, ser conductor no implica necesariamente ser propietario del vehículo; además, un propietario puede asociarse con varios vehículos.
- **Vehículos y conductores:** `car` representa los automóviles o camiones, mientras que las relaciones con conductor y propietario se modelan por separado, de acuerdo con las cardinalidades planteadas.
- **Ciudades, zonas y rutas:** `nodes` registra las ciudades y permite indicar si están habilitadas para recibir solicitudes. `geographic_zone` organiza zonas geográficas asociadas a nodos, y `edges` representa las rutas entre ciudades, con datos como distancia, estado de la vía, costos y duración estimada.
- **Servicios y estados:** `cargo_service` registra cada solicitud de transporte y se relaciona con el cliente, el conductor, la zona correspondiente y un estado. Los vehículos se vinculan por separado con el conductor y el propietario. Los estados se mantienen en `service_status`, en lugar de repetir su descripción en cada servicio.
- **Pagos:** `payment_receipt` registra los pagos asociados al cliente y al servicio, y `payment_method` mantiene por separado el catálogo de métodos de pago.
- **Datos de contacto:** se contemplan varios teléfonos y varias direcciones por usuario.
- **Personal de apoyo:** `staff` permite representar al personal administrativo como un perfil de usuario.

El resultado conceptual actualizado se muestra a continuación:

![Nuevo diseño conceptual de logística](logistics/static/logistics/admin/img/003-logistica-conceptual-design_3.png)

## Aplicación de la normalización en el diseño lógico

La normalización guía la organización de estos datos para reducir duplicaciones y evitar anomalías al insertar, actualizar o eliminar información:

1. **Primera forma normal (1FN):** cada atributo almacena un valor individual. Como un usuario puede registrar varios teléfonos y domicilios, estos datos se trasladan a `user_mobiles` y `user_addresses`, en vez de guardarse como listas o valores repetidos en una columna de `user`.
2. **Segunda forma normal (2FN):** en las tablas con claves compuestas, los atributos no clave dependen de la clave completa, no solo de una parte. En `edges`, por ejemplo, los datos de una ruta se asocian con el par formado por el nodo de origen y el nodo de destino. En `user_mobiles` y `user_addresses`, la clave compuesta identifica cada teléfono o dirección en el contexto del usuario al que pertenece.
3. **Tercera forma normal (3FN):** se separan datos que describen entidades o catálogos independientes. Los datos comunes del usuario no se repiten en las tablas de cada perfil; los estados y métodos de pago se referencian mediante sus propias tablas; y ciudades, zonas, rutas, vehículos, servicios y comprobantes se representan como entidades relacionadas mediante claves.

Con esta descomposición, los cambios en un estado, método de pago, ciudad o usuario se realizan en un único lugar, y las relaciones entre entidades se expresan mediante claves primarias y foráneas. Esto facilita mantener la consistencia de la información a medida que se agregan conductores, propietarios, clientes, personal, ciudades y servicios.

El diseño lógico actualizado, donde se detallan tablas, atributos, claves y referencias, es el siguiente:

![Nuevo diseño lógico de logística](logistics/static/logistics/admin/img/003-logistica-logical-design_3.png)

==============================================
CUARTA PARTE: DISEÑO FÍSICO
==============================================

# Implementación del diseño físico en SQL Server

El diseño físico lleva a SQL Server la estructura definida para el sistema de gestión de fletes y mudanzas **Los Camioncitos**. En esta etapa se especifican las tablas, los tipos de datos, las claves y las relaciones que permiten almacenar la información y mantener su integridad.

El modelado del diseño físico se encuentra en el script [`db_ddl.sql`](logistics/data/db/db_ddl.sql).
El llenado de datos se encuentra en el script [`db_dml.sql`](logistics/data/db/db_dml.sql).
Datos de muestra a fines de ejemplo se encuentra en el script [`demo_data.sql`](logistics/data/db/demo_data.sql).

## Creación de la base de datos y las tablas

El script crea la base de datos `logistics` y, a continuación, la selecciona con `USE` para ejecutar en ella las instrucciones de definición del esquema. Las instrucciones `GO` separan lotes para que SQL Server procese en el orden requerido la creación y configuración de los objetos.

El modelo organiza la información en tablas relacionadas por claves primarias y foráneas:

- **Usuarios y perfiles:** `users` guarda los datos generales; `customer`, `staff`, `driver` y `car_owner` representan los distintos perfiles asociados al usuario. Los identificadores de perfil también son claves foráneas a `users`.
- **Vehículos:** `car` registra placa, marca, modelo, color y capacidad, y se relaciona con conductores y propietarios.
- **Servicios y pagos:** `cargo_service` registra los detalles del flete, sus ubicaciones, fecha, precio, estado, cliente y conductor. `service_status` mantiene el catálogo de estados. `payment_receipt` almacena los comprobantes y se relaciona con `payment_method`, `cargo_service` y `customer`.
- **Datos de contacto:** `users_mobiles` y `users_addresses` permiten asociar varios teléfonos y domicilios a un usuario. Cada tabla emplea una clave primaria compuesta por el usuario y el dato correspondiente.
- **Información geográfica y rutas:** `nodes` contiene ciudades, departamento, coordenadas y un indicador de disponibilidad. `edges` representa rutas entre ciudades con distancia, costos, duración, estado de la vía y datos de rutas de Google en formato JSON.
- **Auditoría:** `audit_log` define una estructura para registrar operaciones y cambios. Su creación está protegida con `IF OBJECT_ID`, de modo que no se intenta crear nuevamente si ya existe.

Se emplean tipos propios de SQL Server de acuerdo con los datos, como `INT`, `VARCHAR`, `FLOAT`, `BIT`, `DATETIME`, `TIME`, `NVARCHAR(MAX)` y `DATETIME2`. Las claves primarias identifican los registros; las restricciones `UNIQUE` evitan duplicar ciertos valores, como el correo o el CI; y las claves foráneas expresan las dependencias entre entidades. También se especifican acciones `CASCADE` y `NO ACTION` para definir cómo se comportan las relaciones ante actualizaciones o eliminaciones.

## Inserción de datos

Después de crear las tablas, el script carga datos geográficos de referencia:

- Inserta **120 ciudades o localidades** en `nodes`, incluyendo su nombre, departamento, latitud, longitud y si están listadas como disponibles.
- Inserta rutas en `edges` con origen y destino, kilómetros, costos estimados, duración y la respuesta de rutas de Google serializada como JSON. La clave primaria compuesta por `origin_node` y `destination_node` identifica cada recorrido dirigido.

Los comentarios del script indican que los registros geográficos fueron generados a partir de `nodes.json` y `edges.json` (con rutas consolidadas desde `edges_merged.json`). Para las inserciones de rutas se usa `SET NOCOUNT ON` y cada registro se ejecuta en un lote separado mediante `GO`.

Esta carga inicial prepara catálogos geográficos para consultas y operaciones posteriores. En este archivo, las inserciones de datos se concentran en `nodes` y `edges`; aunque también se crean las tablas de usuarios, perfiles, vehículos, servicios y pagos, el script no incluye datos de ejemplo para esas tablas.

## Ejecución

Se puede ejecutar el archivo completo desde SQL Server Management Studio o una herramienta compatible con scripts de SQL Server, usando una cuenta con permisos para crear bases de datos y tablas. Una vez finalizada la ejecución, la base `logistics` contiene el esquema físico y los datos geográficos incluidos en el script.