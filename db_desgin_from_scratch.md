# Diseño de base de datos: Los Camioncitos

Este documento presenta la evolución del diseño de la base de datos para el sistema de gestión de fletes y mudanzas **Los Camioncitos**, desarrollado para la materia **Bases de Datos 1** de Ingeniería Informática en la **Universidad Autónoma Gabriel René Moreno (UAGRM)**.

El diseño se documenta en cuatro etapas: levantamiento inicial, diseño lógico inicial, actualización de requisitos y diseño físico. Los primeros diagramas representan el alcance de la entrevista inicial; los diseños actualizados muestran cómo el modelo evolucionó después de nuevas conversaciones con Don Freddy.

---

## 1. Levantamiento inicial y diseño conceptual

### Entrevista inicial

- **Entrevistador:** Estudiante de Ingeniería Informática (UAGRM)
- **Entrevistado:** Don Freddy, líder del grupo de transportistas

> Don Freddy dirige un grupo de transporte de carga y mudanzas en Santa Cruz. En la primera conversación, solicitó registrar choferes, vehículos, clientes, solicitudes de servicio, ubicaciones y pagos. Cada servicio debía tener un origen, un destino, un chofer, un vehículo y un precio acordado. También se requería almacenar los datos de la carga, la fecha y hora solicitadas, y los pagos realizados.

![Material de la entrevista inicial para el diseño conceptual](logistics/static/logistics/admin/img/003-for-conceptual-design.png)

**Criterios asumidos para esta primera versión:**

- Identificar a cada cliente mediante su teléfono o documento de identidad.
- Asignar un solo chofer y un solo vehículo a cada servicio. Si una carga requiere más de un vehículo, registrarla como servicios independientes.
- Definir el origen y el destino mediante zonas y anillos.

El siguiente diagrama conceptual representa este alcance inicial:

![Diseño conceptual inicial de Los Camioncitos](logistics/static/logistics/admin/img/002-logistica-conceptual-design.png)

---

## 2. Diseño lógico inicial

El diseño lógico inicial tradujo el primer modelo conceptual a tablas, atributos, tipos de datos y claves primarias y foráneas. Al igual que el diagrama conceptual anterior, representa los requisitos de la primera conversación, no el modelo final del proyecto.

![Diseño lógico inicial de Los Camioncitos](logistics/static/logistics/admin/img/002-logistica-logical-design.png)

---

## 3. Evolución del modelo y normalización

En conversaciones posteriores, Don Freddy amplió el alcance: el sistema debía contemplar la operación en distintas ciudades, separar los perfiles de usuario y permitir que conductores y propietarios de vehículos fueran personas distintas. Los nuevos requisitos se resumen aquí:

![Requisitos incorporados después de la entrevista inicial](logistics/static/logistics/admin/img/004-for-conceptual-design.png)

### Cambios en el diseño conceptual

- **Usuarios y perfiles:** `users` concentra los datos comunes; `customer`, `driver`, `car_owner` y `staff` representan perfiles relacionados con cada usuario.
- **Vehículos:** los vehículos se modelan por separado de sus conductores y propietarios, permitiendo que un propietario tenga varios vehículos.
- **Cobertura y rutas:** `nodes` representa ciudades, `geographic_zone` organiza zonas y `edges` registra rutas entre ciudades.
- **Servicios y pagos:** `cargo_service` conserva los datos de cada solicitud; los estados y métodos de pago se mantienen en catálogos separados.
- **Contactos:** teléfonos y direcciones se almacenan en tablas propias para admitir varios datos de contacto por usuario.

El modelo conceptual actualizado refleja esta ampliación:

![Diseño conceptual actualizado de logística](logistics/static/logistics/admin/img/003-logistica-conceptual-design_3.png)

### Normalización del diseño lógico

La normalización ayuda a reducir duplicaciones y anomalías en los datos:

1. **1FN:** cada campo almacena un valor individual; por eso los teléfonos y las direcciones se separan de los datos generales del usuario.
2. **2FN:** en tablas con claves compuestas, cada atributo no clave depende de la clave completa. Esto aplica, por ejemplo, a las rutas de `edges` y a los datos de contacto asociados a un usuario.
3. **3FN:** los datos de perfiles y catálogos —como estados y métodos de pago— se mantienen en sus entidades correspondientes, en lugar de repetirse en cada servicio o usuario.

El diseño lógico actualizado, con sus tablas, atributos y relaciones, es el siguiente:

![Diseño lógico actualizado de logística](logistics/static/logistics/admin/img/003-logistica-logical-design_3.png)

---

## 4. Diseño físico e implementación

El diseño físico lleva el modelo actualizado a **SQL Server**. Los scripts se encuentran en `logistics/data/db/`:

- [`db_ddl.sql`](logistics/data/db/db_ddl.sql) crea la base de datos y define el esquema, sus tablas y restricciones.
- [`db_dml.sql`](logistics/data/db/db_dml.sql) carga datos iniciales, incluidos usuarios, catálogos y datos geográficos.
- [`demo_data.sql`](logistics/data/db/demo_data.sql) agrega datos de ejemplo para las vistas administrativas.

El esquema utiliza claves primarias y foráneas, restricciones de unicidad y tipos de datos de SQL Server. También define el comportamiento de algunas relaciones ante actualizaciones o eliminaciones. El script de definición incluye las tablas propias del sistema y las necesarias para su integración con Django.

En el modelo geográfico, `nodes` representa las ciudades y `edges` relaciona un nodo de origen con uno de destino, junto con datos como distancia, costos, duración y rutas de Google Maps en formato JSON.

Para ejecutar los scripts, se puede utilizar SQL Server Management Studio o una herramienta compatible con SQL Server. La ejecución de `db_ddl.sql` requiere permisos para crear bases de datos y tablas.
