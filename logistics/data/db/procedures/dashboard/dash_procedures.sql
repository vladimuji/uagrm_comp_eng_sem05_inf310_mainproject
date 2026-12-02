
-- =========================================================
-- PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_dashboard_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME2(7) = SYSUTCDATETIME();
    DECLARE @month_start DATETIME2(7);
    DECLARE @next_month_start DATETIME2(7);

    SET @month_start =
        CONVERT(DATETIME2(7), DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    SET @next_month_start = DATEADD(MONTH, 1, @month_start);

    SELECT
        (
            SELECT COUNT_BIG(*)
            FROM dbo.cargo_service AS cs
            WHERE cs.deleted_at IS NULL
              AND cs.created_at >= @month_start
              AND cs.created_at < @next_month_start
        ) AS services_this_month,

        dbo.fn_get_monthly_revenue(
            MONTH(@month_start),
            YEAR(@month_start)
        ) AS revenue_collected_this_month,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.driver AS d
            INNER JOIN dbo.users AS u
                ON u.id = d.user_id
            WHERE d.deleted_at IS NULL
              AND u.deleted_at IS NULL
              AND u.is_active = 1
        ) AS active_drivers,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.car AS c
            INNER JOIN dbo.driver AS d
                ON d.user_id = c.driver_id
            INNER JOIN dbo.users AS u
                ON u.id = d.user_id
            WHERE c.deleted_at IS NULL
              AND d.deleted_at IS NULL
              AND u.deleted_at IS NULL
              AND u.is_active = 1
              AND NOT EXISTS
              (
                  SELECT 1
                  FROM dbo.cargo_service AS cs
                  WHERE cs.driver_id = d.user_id
                    AND cs.status IN (2, 3) -- Asignado o En tránsito
                    AND cs.deleted_at IS NULL
              )
        ) AS available_vehicles,

        (
            SELECT COUNT_BIG(*)
            FROM dbo.customer AS cu
            INNER JOIN dbo.users AS u
                ON u.id = cu.user_id
            WHERE cu.deleted_at IS NULL
              AND u.deleted_at IS NULL
        ) AS registered_customers;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_dashboard_get_recent_services
    @top_n INT = 5
AS
BEGIN
    SET NOCOUNT ON;

    IF @top_n IS NULL OR @top_n <= 0
    BEGIN
        ;THROW 50001, N'@top_n debe ser mayor que cero.', 1;
    END;

    SELECT TOP (@top_n)
        cs.id AS service_id,
        cs.created_at,
        NULLIF(LTRIM(RTRIM(CONCAT(customer_user.first_name, N' ',
                                  customer_user.last_name))), N'')
            AS customer_name,
        cs.origin,
        cs.destination,
        NULLIF(LTRIM(RTRIM(CONCAT(driver_user.first_name, N' ',
                                  driver_user.last_name))), N'')
            AS driver_name,
        c.plate AS vehicle_plate,
        cs.agreed_price,
        ss.description AS status_description
    FROM dbo.cargo_service AS cs
    LEFT JOIN dbo.customer AS cu
        ON cu.user_id = cs.customer_id
       AND cu.deleted_at IS NULL
    LEFT JOIN dbo.users AS customer_user
        ON customer_user.id = cu.user_id
       AND customer_user.deleted_at IS NULL
    LEFT JOIN dbo.driver AS d
        ON d.user_id = cs.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS driver_user
        ON driver_user.id = d.user_id
       AND driver_user.deleted_at IS NULL
    LEFT JOIN dbo.car AS c
        ON c.driver_id = cs.driver_id
       AND c.deleted_at IS NULL
    LEFT JOIN dbo.service_status AS ss
        ON ss.id = cs.status
    WHERE cs.deleted_at IS NULL
    ORDER BY cs.created_at DESC, cs.id DESC;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_dashboard_get_pending_balances
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH PaymentsByService AS
    (
        SELECT
            pr.cargo_service_id,
            SUM(CONVERT(DECIMAL(19, 4), COALESCE(pr.amount, 0))) AS total_paid
        FROM dbo.payment_receipt AS pr
        WHERE pr.deleted_at IS NULL
        GROUP BY pr.cargo_service_id
    ),
    ServiceBalances AS
    (
        SELECT
            cs.id,
            CONVERT(DECIMAL(19, 4), COALESCE(cs.agreed_price, 0))
                - COALESCE(p.total_paid, 0) AS balance
        FROM dbo.cargo_service AS cs
        LEFT JOIN PaymentsByService AS p
            ON p.cargo_service_id = cs.id
        WHERE cs.deleted_at IS NULL
        AND cs.status <> 5  -- Exclude Cancelled services
    )
    SELECT
        COALESCE(
            SUM(CASE WHEN balance > 0 THEN balance ELSE 0 END),
            CONVERT(DECIMAL(19, 4), 0)
        ) AS total_pending,
        COUNT_BIG(CASE WHEN balance > 0 THEN 1 END) AS services_with_balance
    FROM ServiceBalances;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_dashboard_get_revenue_by_month
    @months INT = 6
AS
BEGIN
    SET NOCOUNT ON;

    IF @months IS NULL OR @months <= 0
    BEGIN
        ;THROW 50002, N'@months debe ser mayor que cero.', 1;
    END;

    DECLARE @now DATETIME2(7) = SYSUTCDATETIME();
    DECLARE @current_month_start DATETIME2(7);
    DECLARE @first_month_start DATETIME2(7);
    DECLARE @next_month_start DATETIME2(7);

    SET @current_month_start =
        CONVERT(DATETIME2(7), DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    SET @first_month_start = DATEADD(MONTH, 1 - @months, @current_month_start);
    SET @next_month_start = DATEADD(MONTH, 1, @current_month_start);

    ;WITH MonthSeries AS
    (
        SELECT
            0 AS month_offset,
            @first_month_start AS month_start

        UNION ALL

        SELECT
            month_offset + 1,
            DATEADD(MONTH, 1, month_start)
        FROM MonthSeries
        WHERE month_offset + 1 < @months
    ),
    RevenueByMonth AS
    (
        SELECT
            CONVERT(DATE, DATEFROMPARTS(YEAR(pr.date_time), MONTH(pr.date_time), 1))
                AS month_start,
            SUM(CONVERT(DECIMAL(19, 4), COALESCE(pr.amount, 0))) AS total_revenue
        FROM dbo.payment_receipt AS pr
        INNER JOIN dbo.cargo_service AS cs
            ON cs.id = pr.cargo_service_id
           AND cs.deleted_at IS NULL
        WHERE pr.deleted_at IS NULL
          AND pr.date_time >= @first_month_start
          AND pr.date_time < @next_month_start
        GROUP BY YEAR(pr.date_time), MONTH(pr.date_time)
    )
    SELECT
        MONTH(ms.month_start) AS mes,
        YEAR(ms.month_start) AS anio,
        COALESCE(rb.total_revenue, CONVERT(DECIMAL(19, 4), 0))
            AS total_ingresos
    FROM MonthSeries AS ms
    LEFT JOIN RevenueByMonth AS rb
        ON rb.month_start = CONVERT(DATE, ms.month_start)
    ORDER BY ms.month_start
    OPTION (MAXRECURSION 0);
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_dashboard_get_services_by_type
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH TypeCounts AS
    (
        SELECT
            ct.id AS cargo_type_id,
            RTRIM(ct.description) AS cargo_type,
            COUNT_BIG(cs.id) AS service_count
        FROM dbo.cargo_type AS ct
        LEFT JOIN dbo.cargo_service AS cs
            ON cs.cargo_type_id = ct.id
           AND cs.deleted_at IS NULL
        WHERE ct.deleted_at IS NULL
        GROUP BY ct.id, ct.description
    ),
    Totals AS
    (
        SELECT COALESCE(SUM(service_count), 0) AS total_services
        FROM TypeCounts
    )
    SELECT
        tc.cargo_type_id,
        tc.cargo_type,
        tc.service_count,
        CONVERT(DECIMAL(5, 2),
            CASE
                WHEN totals.total_services = 0 THEN 0
                ELSE tc.service_count * 100.0 / totals.total_services
            END
        ) AS percentage
    FROM TypeCounts AS tc
    CROSS JOIN Totals AS totals
    ORDER BY tc.cargo_type;
END
GO

-- ---------------------------------------------------------
-- sp_delete_node
-- Status codes: 0 = OK, 2 = not found
-- (Cascade to edges is handled by the trigger below, not
-- here, so the delete logic stays in one place.)
-- ---------------------------------------------------------
-- CREATE OR ALTER PROCEDURE dbo.sp_delete_node
--     @id     INT
-- AS
-- BEGIN
--     SET NOCOUNT ON;
--     DECLARE @status INT;

--     IF dbo.fn_node_exists(@id) = 0
--     BEGIN
--         SET @status = 2;  -- not found
--         SELECT @status AS status;
--         RETURN;
--     END

--     DELETE FROM dbo.nodes WHERE id = @id;
--     SET @status = 0;  -- OK
--     SELECT @status AS status;
-- END
-- GO

-- Reemplaza la versión existente: la baja es lógica.
-- Mantiene el código de resultado existente: 0 = OK, 2 = no encontrado.
CREATE OR ALTER PROCEDURE dbo.sp_delete_node
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.nodes WITH (UPDLOCK, HOLDLOCK)
            WHERE id = @id
              AND deleted_at IS NULL
        )
        BEGIN
            COMMIT TRANSACTION;
            SELECT 2 AS status;
            RETURN;
        END;

        UPDATE dbo.nodes
        SET listed = 0,
            deleted_at = GETUTCDATE()
        WHERE id = @id
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT 0 AS status;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


-- ---------------------------------------------------------
-- sp_get_all_nodes  (table-valued result, replaces
-- Node.objects.order_by('id').values(...) at the DB layer)
-- ---------------------------------------------------------
-- CREATE OR ALTER PROCEDURE dbo.sp_get_all_nodes
-- AS
-- BEGIN
--     SET NOCOUNT ON;
--     SELECT id, city_name, state, latitude, longitude, listed
--     FROM dbo.nodes
--     ORDER BY id;
-- END
-- GO

-- Reemplaza la versión existente; incluye aristas activas conectadas al nodo.
CREATE OR ALTER PROCEDURE dbo.sp_get_all_nodes
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        n.id,
        n.city_name,
        n.state,
        n.latitude,
        n.longitude,
        n.listed,
        COALESCE(routes.connected_routes, 0) AS connected_routes
    FROM dbo.nodes AS n
    OUTER APPLY
    (
        SELECT COUNT_BIG(*) AS connected_routes
        FROM dbo.edges AS e
        WHERE e.deleted_at IS NULL
          AND (e.origin_node = n.id OR e.destination_node = n.id)
    ) AS routes
    WHERE n.deleted_at IS NULL
    ORDER BY n.id;
END
GO



-- ---------------------------------------------------------
-- sp_insert_node
-- Status codes: 0 = OK, 1 = already exists
-- Optional fields: pass NULL from Python and let the proc
-- apply the city_<id> / state_<id> / listed=0 defaults, so
-- the "default missing fields" rule lives in T-SQL too.
-- ---------------------------------------------------------
-- CREATE OR ALTER PROCEDURE dbo.sp_insert_node
--     @id         INT,
--     @city_name  VARCHAR(100) = NULL,
--     @state      VARCHAR(100) = NULL,
--     @latitude   FLOAT        = NULL,
--     @longitude  FLOAT        = NULL,
--     @listed     BIT          = NULL
-- AS
-- BEGIN
--     SET NOCOUNT ON;
--     DECLARE @status INT;

--     IF dbo.fn_node_exists(@id) = 1
--     BEGIN
--         SET @status = 1;  -- already exists
--         SELECT @status AS status;
--         RETURN;
--     END

--     SET @city_name = ISNULL(@city_name, CONCAT('city_', @id));
--     SET @state     = ISNULL(@state, CONCAT('state_', @id));
--     SET @latitude  = ISNULL(@latitude, 0.0);
--     SET @longitude = ISNULL(@longitude, 0.0);
--     SET @listed    = ISNULL(@listed, 0);

--     INSERT INTO dbo.nodes (id, city_name, state, latitude, longitude, listed)
--     VALUES (@id, @city_name, @state, @latitude, @longitude, @listed);

--     SET @status = 0;  -- OK
--     SELECT @status AS status;  -- easier to fetch from pyodbc than OUTPUT
-- END
-- GO

-- Reemplaza la versión existente; el ID ahora lo genera IDENTITY.
CREATE OR ALTER PROCEDURE dbo.sp_insert_node
    @city_name VARCHAR(50),
    @state VARCHAR(100),
    @latitude FLOAT,
    @longitude FLOAT,
    @listed BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    IF NULLIF(LTRIM(RTRIM(@city_name)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@state)), '') IS NULL
       OR @latitude IS NULL
       OR @longitude IS NULL
       OR @latitude < -90 OR @latitude > 90
       OR @longitude < -180 OR @longitude > 180
       OR @listed IS NULL
    BEGIN
        ;THROW 54012, N'Nombre, departamento, coordenadas y estado de habilitación son obligatorios.', 1;
    END;

    IF EXISTS
    (
        SELECT 1
        FROM dbo.nodes
        WHERE city_name = @city_name
          AND state = @state
          AND deleted_at IS NULL
    )
    BEGIN
        ;THROW 54013, N'La ciudad ya está registrada en ese departamento.', 1;
    END;

    INSERT INTO dbo.nodes (city_name, state, latitude, longitude, listed)
    VALUES (@city_name, @state, @latitude, @longitude, @listed);

    SELECT CONVERT(INT, SCOPE_IDENTITY()) AS node_id;
END
GO


-- =========================================================
-- 2.1 SERVICIOS: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_list
    @date_from DATE = NULL,
    @date_to DATE = NULL,
    @customer_id INT = NULL,
    @driver_id INT = NULL,
    @status_id INT = NULL,
    @page_number INT = 1,
    @page_size INT = 20
AS
BEGIN
    SET NOCOUNT ON;

    IF @page_number < 1 OR @page_size < 1
    BEGIN
        ;THROW 51001, N'La página y el tamaño de página deben ser mayores que cero.', 1;
    END;

    IF @date_from IS NOT NULL AND @date_to IS NOT NULL
       AND @date_from > @date_to
    BEGIN
        ;THROW 51002, N'La fecha inicial no puede ser posterior a la fecha final.', 1;
    END;

    SELECT
        cs.id AS service_id,
        cs.date_time_scheduled,
        cs.cargo_detail,
        cs.origin,
        cs.destination,
        cs.agreed_price,
        cs.status AS status_id,
        ss.description AS status_description,
        cs.customer_id,
        NULLIF(LTRIM(RTRIM(CONCAT(cu_user.first_name, ' ',
                                  cu_user.last_name))), '') AS customer_name,
        cu_user.ci AS customer_ci,
        customer_phone.mobile AS customer_phone,
        cs.driver_id,
        NULLIF(LTRIM(RTRIM(CONCAT(driver_user.first_name, ' ',
                                  driver_user.last_name))), '') AS driver_name,
        d.license AS driver_license,
        vehicle.plate AS vehicle_plate,
        vehicle.brand AS vehicle_brand,
        vehicle.model AS vehicle_model,
        gz.zone_name,
        ct.description AS cargo_type,
        COUNT_BIG(*) OVER () AS total_rows
    FROM dbo.cargo_service AS cs
    LEFT JOIN dbo.service_status AS ss
        ON ss.id = cs.status
       AND ss.deleted_at IS NULL
    LEFT JOIN dbo.customer AS cu
        ON cu.user_id = cs.customer_id
       AND cu.deleted_at IS NULL
    LEFT JOIN dbo.users AS cu_user
        ON cu_user.id = cu.user_id
       AND cu_user.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT TOP (1) um.mobile
        FROM dbo.users_mobiles AS um
        WHERE um.user_id = cu.user_id
          AND um.is_primary = 1
          AND um.deleted_at IS NULL
        ORDER BY um.mobile
    ) AS customer_phone
    LEFT JOIN dbo.driver AS d
        ON d.user_id = cs.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS driver_user
        ON driver_user.id = d.user_id
       AND driver_user.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT TOP (1) c.plate, c.brand, c.model
        FROM dbo.car AS c
        WHERE c.driver_id = cs.driver_id
          AND c.deleted_at IS NULL
        ORDER BY c.plate
    ) AS vehicle
    LEFT JOIN dbo.geographic_zone AS gz
        ON gz.id = cs.zone_id
       AND gz.deleted_at IS NULL
    LEFT JOIN dbo.cargo_type AS ct
        ON ct.id = cs.cargo_type_id
       AND ct.deleted_at IS NULL
    WHERE cs.deleted_at IS NULL
      AND (@customer_id IS NULL OR cs.customer_id = @customer_id)
      AND (@driver_id IS NULL OR cs.driver_id = @driver_id)
      AND (@status_id IS NULL OR cs.status = @status_id)
      AND (@date_from IS NULL OR cs.date_time_scheduled >= @date_from)
      AND
      (
          @date_to IS NULL
          OR cs.date_time_scheduled < DATEADD(DAY, 1, @date_to)
      )
    ORDER BY cs.date_time_scheduled DESC, cs.id DESC
    OFFSET (@page_number - 1) * @page_size ROWS
    FETCH NEXT @page_size ROWS ONLY;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_get_by_id
    @service_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.cargo_service
        WHERE id = @service_id
          AND deleted_at IS NULL
    )
    BEGIN
        ;THROW 51003, N'No se encontró el servicio solicitado.', 1;
    END;

    SELECT
        cs.id AS service_id,
        cs.created_at,
        cs.date_time_scheduled,
        cs.cargo_detail,
        cs.origin,
        cs.destination,
        cs.agreed_price,
        cs.status AS status_id,
        ss.description AS status_description,
        cs.customer_id,
        NULLIF(LTRIM(RTRIM(CONCAT(cu_user.first_name, ' ',
                                  cu_user.last_name))), '') AS customer_name,
        cu_user.ci AS customer_ci,
        customer_phone.mobile AS customer_phone,
        cs.zone_id,
        gz.zone_name,
        cs.cargo_type_id,
        ct.description AS cargo_type,
        cs.driver_id,
        NULLIF(LTRIM(RTRIM(CONCAT(driver_user.first_name, ' ',
                                  driver_user.last_name))), '') AS driver_name,
        d.license AS driver_license,
        vehicle.plate AS vehicle_plate,
        vehicle.brand AS vehicle_brand,
        vehicle.model AS vehicle_model,
        vehicle.capacity AS vehicle_capacity,
        dbo.fn_cargo_service_total_paid(cs.id) AS total_paid,
        dbo.fn_cargo_service_balance(cs.id) AS balance,
        dbo.fn_is_service_fully_paid(cs.id) AS is_fully_paid
    FROM dbo.cargo_service AS cs
    LEFT JOIN dbo.service_status AS ss
        ON ss.id = cs.status
       AND ss.deleted_at IS NULL
    LEFT JOIN dbo.customer AS cu
        ON cu.user_id = cs.customer_id
       AND cu.deleted_at IS NULL
    LEFT JOIN dbo.users AS cu_user
        ON cu_user.id = cu.user_id
       AND cu_user.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT TOP (1) um.mobile
        FROM dbo.users_mobiles AS um
        WHERE um.user_id = cu.user_id
          AND um.is_primary = 1
          AND um.deleted_at IS NULL
        ORDER BY um.mobile
    ) AS customer_phone
    LEFT JOIN dbo.geographic_zone AS gz
        ON gz.id = cs.zone_id
       AND gz.deleted_at IS NULL
    LEFT JOIN dbo.cargo_type AS ct
        ON ct.id = cs.cargo_type_id
       AND ct.deleted_at IS NULL
    LEFT JOIN dbo.driver AS d
        ON d.user_id = cs.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS driver_user
        ON driver_user.id = d.user_id
       AND driver_user.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT TOP (1) c.plate, c.brand, c.model, c.capacity
        FROM dbo.car AS c
        WHERE c.driver_id = cs.driver_id
          AND c.deleted_at IS NULL
        ORDER BY c.plate
    ) AS vehicle
    WHERE cs.id = @service_id
      AND cs.deleted_at IS NULL;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_create
    @customer_id INT,
    @zone_id INT,
    @cargo_type_id INT,
    @cargo_detail VARCHAR(200),
    @origin VARCHAR(100),
    @destination VARCHAR(100),
    @date_time_scheduled DATETIME,
    @agreed_price DECIMAL(12, 2),
    @driver_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @cargo_detail IS NULL OR LTRIM(RTRIM(@cargo_detail)) = ''
       OR @origin IS NULL OR LTRIM(RTRIM(@origin)) = ''
       OR @destination IS NULL OR LTRIM(RTRIM(@destination)) = ''
       OR @date_time_scheduled IS NULL
       OR @agreed_price IS NULL OR @agreed_price < 0
    BEGIN
        ;THROW 51004, N'Faltan datos requeridos o hay un precio inválido.', 1;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.customer AS c
            INNER JOIN dbo.users AS u ON u.id = c.user_id
            WHERE c.user_id = @customer_id
              AND c.deleted_at IS NULL
              AND u.deleted_at IS NULL
              AND u.is_active = 1
        )
        BEGIN
            ;THROW 51005, N'El cliente no existe o no está activo.', 1;
        END;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.geographic_zone
            WHERE id = @zone_id
              AND deleted_at IS NULL
        )
        BEGIN
            ;THROW 51006, N'La zona geográfica no existe o está inactiva.', 1;
        END;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.cargo_type
            WHERE id = @cargo_type_id
              AND deleted_at IS NULL
        )
        BEGIN
            ;THROW 51007, N'El tipo de carga no existe o está inactivo.', 1;
        END;

        IF @driver_id IS NOT NULL
        BEGIN
            DECLARE @driver_locked INT = NULL;

            SELECT @driver_locked = d.user_id
            FROM dbo.driver AS d WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN dbo.users AS u ON u.id = d.user_id
            WHERE d.user_id = @driver_id
              AND d.deleted_at IS NULL
              AND u.deleted_at IS NULL
              AND u.is_active = 1;

            IF @driver_locked IS NULL
            BEGIN
                ;THROW 51008, N'El conductor no existe o no está activo.', 1;
            END;

            IF NOT EXISTS
            (
                SELECT 1
                FROM dbo.car
                WHERE driver_id = @driver_id
                  AND deleted_at IS NULL
            )
            BEGIN
                ;THROW 51009, N'El conductor no tiene un camión activo asignado.', 1;
            END;

            IF dbo.fn_is_driver_available(@driver_id, @date_time_scheduled) = 0
            BEGIN
                ;THROW 51010, N'El conductor ya tiene un servicio en esa fecha y hora.', 1;
            END;
        END;

        DECLARE @initial_status INT =
            CASE WHEN @driver_id IS NULL THEN 1 ELSE 2 END;
        DECLARE @new_service_id INT;

        INSERT INTO dbo.cargo_service
        (
            cargo_detail, origin, destination, date_time_scheduled,
            agreed_price, status, driver_id, zone_id, customer_id,
            cargo_type_id
        )
        VALUES
        (
            @cargo_detail, @origin, @destination, @date_time_scheduled,
            @agreed_price, @initial_status, @driver_id, @zone_id, @customer_id,
            @cargo_type_id
        );

        SET @new_service_id = CONVERT(INT, SCOPE_IDENTITY());

        COMMIT TRANSACTION;

        SELECT @new_service_id AS service_id,
               @initial_status AS status_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_update
    @service_id INT,
    @cargo_detail VARCHAR(200),
    @date_time_scheduled DATETIME,
    @agreed_price DECIMAL(12, 2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @cargo_detail IS NULL OR LTRIM(RTRIM(@cargo_detail)) = ''
       OR @date_time_scheduled IS NULL
       OR @agreed_price IS NULL OR @agreed_price < 0
    BEGIN
        ;THROW 51011, N'Faltan datos requeridos o hay un precio inválido.', 1;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @current_status INT;
        DECLARE @driver_id INT;

        SELECT
            @current_status = cs.status,
            @driver_id = cs.driver_id
        FROM dbo.cargo_service AS cs WITH (UPDLOCK, HOLDLOCK)
        WHERE cs.id = @service_id
          AND cs.deleted_at IS NULL;

        IF @current_status IS NULL
        BEGIN
            ;THROW 51012, N'No se encontró el servicio solicitado.', 1;
        END;

        IF @current_status NOT IN (1, 2)
        BEGIN
            ;THROW 51013, N'Solo se pueden editar servicios Pendientes o Asignados.', 1;
        END;

        IF @agreed_price < dbo.fn_cargo_service_total_paid(@service_id)
        BEGIN
            ;THROW 51014, N'El nuevo precio no puede ser menor que el monto ya pagado.', 1;
        END;

        IF @driver_id IS NOT NULL
        BEGIN
            DECLARE @driver_locked INT = NULL;

            SELECT @driver_locked = d.user_id
            FROM dbo.driver AS d WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN dbo.users AS u ON u.id = d.user_id
            WHERE d.user_id = @driver_id
              AND d.deleted_at IS NULL
              AND u.deleted_at IS NULL
              AND u.is_active = 1;

            IF @driver_locked IS NULL
            BEGIN
                ;THROW 51015, N'El conductor asignado no existe o no está activo.', 1;
            END;

            IF EXISTS
            (
                SELECT 1
                FROM dbo.cargo_service AS other_service WITH (UPDLOCK, HOLDLOCK)
                WHERE other_service.id <> @service_id
                  AND other_service.driver_id = @driver_id
                  AND other_service.date_time_scheduled = @date_time_scheduled
                  AND other_service.status IN (2, 3)
                  AND other_service.deleted_at IS NULL
            )
            BEGIN
                ;THROW 51016, N'El conductor ya tiene otro servicio en esa fecha y hora.', 1;
            END;
        END;

        UPDATE dbo.cargo_service
        SET cargo_detail = @cargo_detail,
            date_time_scheduled = @date_time_scheduled,
            agreed_price = @agreed_price
        WHERE id = @service_id
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @service_id AS service_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_assign_driver
    @service_id INT,
    @driver_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @current_status INT;
        DECLARE @current_driver_id INT;
        DECLARE @scheduled DATETIME;

        SELECT
            @current_status = cs.status,
            @current_driver_id = cs.driver_id,
            @scheduled = cs.date_time_scheduled
        FROM dbo.cargo_service AS cs WITH (UPDLOCK, HOLDLOCK)
        WHERE cs.id = @service_id
          AND cs.deleted_at IS NULL;

        IF @current_status IS NULL
        BEGIN
            ;THROW 51017, N'No se encontró el servicio solicitado.', 1;
        END;

        IF @current_status <> 1 OR @current_driver_id IS NOT NULL
        BEGIN
            ;THROW 51018, N'Solo se puede asignar conductor a un servicio Pendiente sin conductor.', 1;
        END;

        IF @scheduled IS NULL
        BEGIN
            ;THROW 51019, N'El servicio no tiene fecha y hora programadas.', 1;
        END;

        DECLARE @driver_locked INT = NULL;

        SELECT @driver_locked = d.user_id
        FROM dbo.driver AS d WITH (UPDLOCK, HOLDLOCK)
        INNER JOIN dbo.users AS u ON u.id = d.user_id
        WHERE d.user_id = @driver_id
          AND d.deleted_at IS NULL
          AND u.deleted_at IS NULL
          AND u.is_active = 1;

        IF @driver_locked IS NULL
        BEGIN
            ;THROW 51020, N'El conductor no existe o no está activo.', 1;
        END;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.car
            WHERE driver_id = @driver_id
              AND deleted_at IS NULL
        )
        BEGIN
            ;THROW 51021, N'El conductor no tiene un camión activo asignado.', 1;
        END;

        IF dbo.fn_is_driver_available(@driver_id, @scheduled) = 0
        BEGIN
            ;THROW 51022, N'El conductor ya tiene un servicio en esa fecha y hora.', 1;
        END;

        UPDATE dbo.cargo_service
        SET driver_id = @driver_id,
            status = 2
        WHERE id = @service_id
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @service_id AS service_id,
               @driver_id AS driver_id,
               2 AS status_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_change_status
    @service_id INT,
    @new_status INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @current_status INT;
        DECLARE @driver_id INT;

        SELECT
            @current_status = cs.status,
            @driver_id = cs.driver_id
        FROM dbo.cargo_service AS cs WITH (UPDLOCK, HOLDLOCK)
        WHERE cs.id = @service_id
          AND cs.deleted_at IS NULL;

        IF @current_status IS NULL
        BEGIN
            ;THROW 51023, N'No se encontró el servicio solicitado.', 1;
        END;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.service_status
            WHERE id = @new_status
              AND deleted_at IS NULL
        )
        BEGIN
            ;THROW 51024, N'El estado solicitado no existe o está inactivo.', 1;
        END;

        IF @new_status = 5
        BEGIN
            IF @current_status NOT IN (1, 2, 3)
            BEGIN
                ;THROW 51025, N'Solo se puede cancelar un servicio antes de Entregado.', 1;
            END;

            IF EXISTS
            (
                SELECT 1
                FROM dbo.payment_receipt
                WHERE cargo_service_id = @service_id
                  AND deleted_at IS NULL
            )
            BEGIN
                ;THROW 51026, N'No se puede cancelar un servicio que ya recibió pagos.', 1;
            END;
        END
        ELSE IF NOT
        (
            (@current_status = 1 AND @new_status = 2 AND @driver_id IS NOT NULL)
            OR (@current_status = 2 AND @new_status = 3 AND @driver_id IS NOT NULL)
            OR (@current_status = 3 AND @new_status = 4 AND @driver_id IS NOT NULL)
        )
        BEGIN
            ;THROW 51027, N'Transición de estado no permitida.', 1;
        END;

        UPDATE dbo.cargo_service
        SET status = @new_status
        WHERE id = @service_id
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @service_id AS service_id,
               @new_status AS status_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME = GETUTCDATE();
    DECLARE @month_start DATETIME =
        CONVERT(DATETIME, DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    DECLARE @next_month_start DATETIME = DATEADD(MONTH, 1, @month_start);

    SELECT
        COUNT_BIG(*) AS total_services,
        COUNT_BIG(CASE WHEN cs.status = 3 THEN 1 END) AS in_transit,
        COUNT_BIG(CASE
            WHEN cs.status = 1 AND cs.driver_id IS NULL THEN 1
        END) AS pending_unassigned,
        COUNT_BIG(CASE WHEN cs.status = 4 THEN 1 END) AS delivered
    FROM dbo.cargo_service AS cs
    WHERE cs.deleted_at IS NULL
      AND cs.created_at >= @month_start
      AND cs.created_at < @next_month_start;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_get_unassigned
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        cs.id AS service_id,
        cs.date_time_scheduled,
        cs.cargo_detail,
        cs.origin,
        cs.destination,
        cs.agreed_price,
        cs.customer_id,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, ' ', u.last_name))), '')
            AS customer_name,
        u.ci AS customer_ci,
        phone.mobile AS customer_phone
    FROM dbo.cargo_service AS cs
    LEFT JOIN dbo.customer AS c
        ON c.user_id = cs.customer_id
       AND c.deleted_at IS NULL
    LEFT JOIN dbo.users AS u
        ON u.id = c.user_id
       AND u.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT TOP (1) um.mobile
        FROM dbo.users_mobiles AS um
        WHERE um.user_id = c.user_id
          AND um.is_primary = 1
          AND um.deleted_at IS NULL
        ORDER BY um.mobile
    ) AS phone
    WHERE cs.status = 1
      AND cs.driver_id IS NULL
      AND cs.deleted_at IS NULL
    ORDER BY cs.date_time_scheduled, cs.id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_customer_list_simple
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        c.user_id AS customer_id,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, ' ', u.last_name))), '')
            AS full_name,
        u.ci,
        phone.mobile AS primary_phone
    FROM dbo.customer AS c
    INNER JOIN dbo.users AS u
        ON u.id = c.user_id
    OUTER APPLY
    (
        SELECT TOP (1) um.mobile
        FROM dbo.users_mobiles AS um
        WHERE um.user_id = c.user_id
          AND um.is_primary = 1
          AND um.deleted_at IS NULL
        ORDER BY um.mobile
    ) AS phone
    WHERE c.deleted_at IS NULL
      AND u.deleted_at IS NULL
      AND u.is_active = 1
    ORDER BY full_name, c.user_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_driver_list_available
    @date_time DATETIME
AS
BEGIN
    SET NOCOUNT ON;

    IF @date_time IS NULL
    BEGIN
        ;THROW 51028, N'La fecha y hora de consulta son obligatorias.', 1;
    END;

    SELECT
        d.user_id AS driver_id,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, ' ', u.last_name))), '')
            AS driver_name,
        d.license,
        vehicle.plate,
        vehicle.brand,
        vehicle.model,
        vehicle.capacity
    FROM dbo.driver AS d
    INNER JOIN dbo.users AS u
        ON u.id = d.user_id
    CROSS APPLY
    (
        SELECT TOP (1) c.plate, c.brand, c.model, c.capacity
        FROM dbo.car AS c
        WHERE c.driver_id = d.user_id
          AND c.deleted_at IS NULL
        ORDER BY c.plate
    ) AS vehicle
    WHERE d.deleted_at IS NULL
      AND u.deleted_at IS NULL
      AND u.is_active = 1
      AND dbo.fn_is_driver_available(d.user_id, @date_time) = 1
    ORDER BY driver_name, d.user_id;
END
GO


-- =========================================================
-- 2.2 PAGOS: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_payment_receipt_list
    @cargo_service_id INT = NULL,
    @customer_id INT = NULL,
    @payment_method INT = NULL,
    @date_from DATE = NULL,
    @date_to DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @date_from IS NOT NULL AND @date_to IS NOT NULL
       AND @date_from > @date_to
    BEGIN
        ;THROW 51029, N'La fecha inicial no puede ser posterior a la fecha final.', 1;
    END;

    SELECT
        pr.number AS receipt_number,
        pr.date_time,
        cs.id AS cargo_service_id,
        cs.cargo_detail,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, ' ', u.last_name))), '')
            AS customer_name,
        u.ci AS customer_ci,
        pm.method_name,
        pr.amount,
        pr.voucher_details,
        dbo.fn_cargo_service_total_paid(cs.id) AS service_total_paid,
        dbo.fn_cargo_service_balance(cs.id) AS service_balance,
        dbo.fn_is_service_fully_paid(cs.id) AS service_fully_paid
    FROM dbo.payment_receipt AS pr
    INNER JOIN dbo.cargo_service AS cs
        ON cs.id = pr.cargo_service_id
       AND cs.deleted_at IS NULL
    LEFT JOIN dbo.customer AS c
        ON c.user_id = pr.customer_id
       AND c.deleted_at IS NULL
    LEFT JOIN dbo.users AS u
        ON u.id = c.user_id
       AND u.deleted_at IS NULL
    LEFT JOIN dbo.payment_method AS pm
        ON pm.id = pr.payment_method
    WHERE pr.deleted_at IS NULL
      AND (@cargo_service_id IS NULL OR pr.cargo_service_id = @cargo_service_id)
      AND (@customer_id IS NULL OR pr.customer_id = @customer_id)
      AND (@payment_method IS NULL OR pr.payment_method = @payment_method)
      AND (@date_from IS NULL OR pr.date_time >= @date_from)
      AND
      (
          @date_to IS NULL
          OR pr.date_time < DATEADD(DAY, 1, @date_to)
      )
    ORDER BY pr.date_time DESC, pr.number DESC;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_receipt_get_by_id
    @receipt_number INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.payment_receipt AS pr
        INNER JOIN dbo.cargo_service AS cs
            ON cs.id = pr.cargo_service_id
           AND cs.deleted_at IS NULL
        WHERE pr.number = @receipt_number
          AND pr.deleted_at IS NULL
    )
    BEGIN
        ;THROW 51030, N'No se encontró el recibo solicitado.', 1;
    END;

    SELECT
        pr.number AS receipt_number,
        pr.date_time,
        pr.amount,
        pr.voucher_details,
        pr.payment_method AS payment_method_id,
        pm.method_name,
        cs.id AS cargo_service_id,
        cs.cargo_detail,
        cs.agreed_price,
        cs.status AS service_status_id,
        ss.description AS service_status,
        pr.customer_id,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, ' ', u.last_name))), '')
            AS customer_name,
        u.ci AS customer_ci,
        dbo.fn_cargo_service_total_paid(cs.id) AS service_total_paid,
        dbo.fn_cargo_service_balance(cs.id) AS service_balance,
        dbo.fn_is_service_fully_paid(cs.id) AS service_fully_paid
    FROM dbo.payment_receipt AS pr
    INNER JOIN dbo.cargo_service AS cs
        ON cs.id = pr.cargo_service_id
       AND cs.deleted_at IS NULL
    LEFT JOIN dbo.payment_method AS pm
        ON pm.id = pr.payment_method
    LEFT JOIN dbo.service_status AS ss
        ON ss.id = cs.status
       AND ss.deleted_at IS NULL
    LEFT JOIN dbo.customer AS c
        ON c.user_id = pr.customer_id
       AND c.deleted_at IS NULL
    LEFT JOIN dbo.users AS u
        ON u.id = c.user_id
       AND u.deleted_at IS NULL
    WHERE pr.number = @receipt_number
      AND pr.deleted_at IS NULL;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_receipt_create
    @cargo_service_id INT,
    @payment_method INT,
    @amount DECIMAL(12, 2),
    @date_time DATETIME = NULL,
    @voucher_details VARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @amount IS NULL OR @amount <= 0
    BEGIN
        ;THROW 51031, N'El monto del pago debe ser mayor que cero.', 1;
    END;

    IF @date_time IS NULL
        SET @date_time = GETUTCDATE();

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.payment_method
            WHERE id = @payment_method
              AND deleted_at IS NULL
        )
        BEGIN
            ;THROW 51032, N'El método de pago no existe o está inactivo.', 1;
        END;

        DECLARE @service_status INT;
        DECLARE @customer_id INT;
        DECLARE @agreed_price DECIMAL(12, 2);
        DECLARE @already_paid DECIMAL(12, 2);
        DECLARE @balance DECIMAL(12, 2);

        SELECT
            @service_status = cs.status,
            @customer_id = cs.customer_id,
            @agreed_price = cs.agreed_price
        FROM dbo.cargo_service AS cs WITH (UPDLOCK, HOLDLOCK)
        WHERE cs.id = @cargo_service_id
          AND cs.deleted_at IS NULL;

        IF @service_status IS NULL
        BEGIN
            ;THROW 51033, N'El servicio no existe o está eliminado.', 1;
        END;

        IF @service_status = 5
        BEGIN
            ;THROW 51034, N'No se pueden registrar pagos para un servicio Cancelado.', 1;
        END;

        SELECT @already_paid = COALESCE(SUM(pr.amount), 0)
        FROM dbo.payment_receipt AS pr
        WHERE pr.cargo_service_id = @cargo_service_id
          AND pr.deleted_at IS NULL;

        SET @balance = @agreed_price - @already_paid;

        IF @balance <= 0
        BEGIN
            ;THROW 51035, N'El servicio no tiene saldo pendiente.', 1;
        END;

        IF @amount > @balance
        BEGIN
            ;THROW 51036, N'El monto supera el saldo pendiente del servicio.', 1;
        END;

        INSERT INTO dbo.payment_receipt
        (
            date_time, amount, payment_method, voucher_details,
            cargo_service_id, customer_id
        )
        VALUES
        (
            @date_time, @amount, @payment_method, @voucher_details,
            @cargo_service_id, @customer_id
        );

        DECLARE @new_receipt_number INT =
            CONVERT(INT, SCOPE_IDENTITY());

        COMMIT TRANSACTION;

        SELECT
            @new_receipt_number AS receipt_number,
            @balance - @amount AS remaining_balance;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_get_kpis_by_method
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME = GETUTCDATE();
    DECLARE @month_start DATETIME =
        CONVERT(DATETIME, DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    DECLARE @next_month_start DATETIME = DATEADD(MONTH, 1, @month_start);

    ;WITH PaymentGroups AS
    (
        SELECT
            CASE
                WHEN RTRIM(pm.method_name) = 'Efectivo'
                    THEN 'Efectivo'
                WHEN RTRIM(pm.method_name) IN ('QR', 'Transferencia')
                    THEN 'QR/Banco'
                ELSE 'Otros'
            END AS payment_group,
            SUM(pr.amount) AS total_amount
        FROM dbo.payment_receipt AS pr
        INNER JOIN dbo.cargo_service AS cs
            ON cs.id = pr.cargo_service_id
           AND cs.deleted_at IS NULL
        INNER JOIN dbo.payment_method AS pm
            ON pm.id = pr.payment_method
        WHERE pr.deleted_at IS NULL
          AND pr.date_time >= @month_start
          AND pr.date_time < @next_month_start
        GROUP BY
            CASE
                WHEN RTRIM(pm.method_name) = 'Efectivo'
                    THEN 'Efectivo'
                WHEN RTRIM(pm.method_name) IN ('QR', 'Transferencia')
                    THEN 'QR/Banco'
                ELSE 'Otros'
            END
    ),
    Groups AS
    (
        SELECT group_name
        FROM (VALUES ('Efectivo'), ('QR/Banco'), ('Otros')) AS v(group_name)
    ),
    TotalRevenue AS
    (
        SELECT COALESCE(SUM(total_amount), 0) AS total_amount
        FROM PaymentGroups
    )
    SELECT
        g.group_name AS payment_group,
        COALESCE(pg.total_amount, 0) AS total_amount,
        CONVERT(DECIMAL(7, 2),
            CASE
                WHEN tr.total_amount = 0 THEN 0
                ELSE COALESCE(pg.total_amount, 0) * 100.0 / tr.total_amount
            END
        ) AS percentage
    FROM Groups AS g
    LEFT JOIN PaymentGroups AS pg
        ON pg.payment_group = g.group_name
    CROSS JOIN TotalRevenue AS tr
    ORDER BY CASE g.group_name
        WHEN 'Efectivo' THEN 1
        WHEN 'QR/Banco' THEN 2
        ELSE 3
    END;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_cargo_service_list_with_balance
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        cs.id AS service_id,
        cs.date_time_scheduled,
        cs.cargo_detail,
        cs.origin,
        cs.destination,
        cs.agreed_price,
        cs.customer_id,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, ' ', u.last_name))), '')
            AS customer_name,
        paid.total_paid,
        cs.agreed_price - paid.total_paid AS balance
    FROM dbo.cargo_service AS cs
    LEFT JOIN dbo.customer AS c
        ON c.user_id = cs.customer_id
       AND c.deleted_at IS NULL
    LEFT JOIN dbo.users AS u
        ON u.id = c.user_id
       AND u.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT COALESCE(SUM(pr.amount), 0) AS total_paid
        FROM dbo.payment_receipt AS pr
        WHERE pr.cargo_service_id = cs.id
          AND pr.deleted_at IS NULL
    ) AS paid
    WHERE cs.deleted_at IS NULL
      AND cs.status <> 5
      AND cs.agreed_price - paid.total_paid > 0
    ORDER BY cs.date_time_scheduled, cs.id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_get_revenue_variation
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME = GETUTCDATE();
    DECLARE @current_month_start DATE =
        DATEFROMPARTS(YEAR(@now), MONTH(@now), 1);
    DECLARE @previous_month_start DATE =
        DATEADD(MONTH, -1, @current_month_start);
    DECLARE @current_revenue DECIMAL(19, 4);
    DECLARE @previous_revenue DECIMAL(19, 4);

    SET @current_revenue = dbo.fn_get_monthly_revenue(
        MONTH(@current_month_start), YEAR(@current_month_start)
    );

    SET @previous_revenue = dbo.fn_get_monthly_revenue(
        MONTH(@previous_month_start), YEAR(@previous_month_start)
    );

    SELECT
        @current_revenue AS current_revenue,
        @previous_revenue AS previous_revenue,
        @current_revenue - @previous_revenue AS variation_amount,
        CONVERT(DECIMAL(9, 2),
            CASE
                WHEN @previous_revenue = 0 THEN 0
                ELSE (@current_revenue - @previous_revenue) * 100.0
                     / @previous_revenue
            END
        ) AS variation_percentage,
        CASE
            WHEN @current_revenue > @previous_revenue THEN 'sube'
            WHEN @current_revenue < @previous_revenue THEN 'baja'
            ELSE 'sin_cambio'
        END AS direction;
END
GO

-- =========================================================
-- 3.1 CONTACTOS MULTIVALOR
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_user_mobiles_get
    @user_id INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT mobile, is_primary
    FROM dbo.users_mobiles
    WHERE user_id = @user_id
      AND deleted_at IS NULL
    ORDER BY is_primary DESC, created_at, mobile;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_user_mobile_add
    @user_id INT,
    @mobile VARCHAR(20),
    @is_primary BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @mobile IS NULL OR LTRIM(RTRIM(@mobile)) = ''
        THROW 52001, N'El teléfono no puede estar vacío.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.users WITH (UPDLOCK, HOLDLOCK)
            WHERE id = @user_id
        )
            THROW 52002, N'No existe el usuario indicado.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.users_mobiles
            WHERE user_id = @user_id
              AND mobile = @mobile
              AND deleted_at IS NULL
        )
            THROW 52003, N'El teléfono ya está registrado para este usuario.', 1;

        DECLARE @make_primary BIT =
            CASE WHEN @is_primary = 1 OR NOT EXISTS
            (
                SELECT 1
                FROM dbo.users_mobiles
                WHERE user_id = @user_id
                  AND is_primary = 1
                  AND deleted_at IS NULL
            )
            THEN 1 ELSE 0 END;

        IF @make_primary = 1
        BEGIN
            UPDATE dbo.users_mobiles
            SET is_primary = 0
            WHERE user_id = @user_id
              AND deleted_at IS NULL;
        END;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.users_mobiles
            WHERE user_id = @user_id
              AND mobile = @mobile
        )
        BEGIN
            UPDATE dbo.users_mobiles
            SET deleted_at = NULL,
                is_primary = @make_primary
            WHERE user_id = @user_id
              AND mobile = @mobile;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.users_mobiles (user_id, mobile, is_primary)
            VALUES (@user_id, @mobile, @make_primary);
        END;

        COMMIT TRANSACTION;
        SELECT @user_id AS user_id, @mobile AS mobile, @make_primary AS is_primary;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_user_mobile_delete
    @user_id INT,
    @mobile VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @was_primary BIT;

        SELECT @was_primary = is_primary
        FROM dbo.users_mobiles WITH (UPDLOCK, HOLDLOCK)
        WHERE user_id = @user_id
          AND mobile = @mobile
          AND deleted_at IS NULL;

        IF @was_primary IS NULL
            THROW 52004, N'No se encontró el teléfono activo indicado.', 1;

        UPDATE dbo.users_mobiles
        SET deleted_at = GETUTCDATE(),
            is_primary = 0
        WHERE user_id = @user_id
          AND mobile = @mobile
          AND deleted_at IS NULL;

        IF @was_primary = 1
        BEGIN
            DECLARE @next_mobile VARCHAR(20);

            SELECT TOP (1) @next_mobile = mobile
            FROM dbo.users_mobiles
            WHERE user_id = @user_id
              AND deleted_at IS NULL
            ORDER BY created_at, mobile;

            IF @next_mobile IS NOT NULL
            BEGIN
                UPDATE dbo.users_mobiles
                SET is_primary = 1
                WHERE user_id = @user_id
                  AND mobile = @next_mobile;
            END;
        END;

        COMMIT TRANSACTION;
        SELECT @user_id AS user_id, @mobile AS deleted_mobile;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_user_addresses_get
    @user_id INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT address, is_primary
    FROM dbo.users_addresses
    WHERE user_id = @user_id
      AND deleted_at IS NULL
    ORDER BY is_primary DESC, created_at, address;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_user_address_add
    @user_id INT,
    @address VARCHAR(200),
    @is_primary BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @address IS NULL OR LTRIM(RTRIM(@address)) = ''
        THROW 52005, N'La dirección no puede estar vacía.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.users WITH (UPDLOCK, HOLDLOCK)
            WHERE id = @user_id
        )
            THROW 52006, N'No existe el usuario indicado.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.users_addresses
            WHERE user_id = @user_id
              AND address = @address
              AND deleted_at IS NULL
        )
            THROW 52007, N'La dirección ya está registrada para este usuario.', 1;

        DECLARE @make_primary BIT =
            CASE WHEN @is_primary = 1 OR NOT EXISTS
            (
                SELECT 1
                FROM dbo.users_addresses
                WHERE user_id = @user_id
                  AND is_primary = 1
                  AND deleted_at IS NULL
            )
            THEN 1 ELSE 0 END;

        IF @make_primary = 1
        BEGIN
            UPDATE dbo.users_addresses
            SET is_primary = 0
            WHERE user_id = @user_id
              AND deleted_at IS NULL;
        END;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.users_addresses
            WHERE user_id = @user_id
              AND address = @address
        )
        BEGIN
            UPDATE dbo.users_addresses
            SET deleted_at = NULL,
                is_primary = @make_primary
            WHERE user_id = @user_id
              AND address = @address;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.users_addresses (user_id, address, is_primary)
            VALUES (@user_id, @address, @make_primary);
        END;

        COMMIT TRANSACTION;
        SELECT @user_id AS user_id, @address AS address, @make_primary AS is_primary;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_user_address_delete
    @user_id INT,
    @address VARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @was_primary BIT;

        SELECT @was_primary = is_primary
        FROM dbo.users_addresses WITH (UPDLOCK, HOLDLOCK)
        WHERE user_id = @user_id
          AND address = @address
          AND deleted_at IS NULL;

        IF @was_primary IS NULL
            THROW 52008, N'No se encontró la dirección activa indicada.', 1;

        UPDATE dbo.users_addresses
        SET deleted_at = GETUTCDATE(),
            is_primary = 0
        WHERE user_id = @user_id
          AND address = @address
          AND deleted_at IS NULL;

        IF @was_primary = 1
        BEGIN
            DECLARE @next_address VARCHAR(200);

            SELECT TOP (1) @next_address = address
            FROM dbo.users_addresses
            WHERE user_id = @user_id
              AND deleted_at IS NULL
            ORDER BY created_at, address;

            IF @next_address IS NOT NULL
            BEGIN
                UPDATE dbo.users_addresses
                SET is_primary = 1
                WHERE user_id = @user_id
                  AND address = @next_address;
            END;
        END;

        COMMIT TRANSACTION;
        SELECT @user_id AS user_id, @address AS deleted_address;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


-- =========================================================
-- 3.2 CLIENTES: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_customer_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        c.user_id AS customer_id,
        u.ci,
        u.first_name,
        u.last_name,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, N' ', u.last_name))), N'')
            AS full_name,
        u.email,
        c.loyalty_points,
        phones.phone_list,
        primary_address.address AS primary_address,
        dbo.fn_customer_total_services(c.user_id) AS service_count
    FROM dbo.customer AS c
    INNER JOIN dbo.users AS u ON u.id = c.user_id
    OUTER APPLY
    (
        SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), mobile), N', ') AS phone_list
        FROM dbo.users_mobiles
        WHERE user_id = c.user_id
          AND deleted_at IS NULL
    ) AS phones
    OUTER APPLY
    (
        SELECT TOP (1) address
        FROM dbo.users_addresses
        WHERE user_id = c.user_id
          AND deleted_at IS NULL
        ORDER BY is_primary DESC, created_at, address
    ) AS primary_address
    WHERE c.deleted_at IS NULL
      AND u.is_active = 1
    ORDER BY full_name, c.user_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_customer_get_by_id
    @customer_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.customer
        WHERE user_id = @customer_id
          AND deleted_at IS NULL
    )
        THROW 52009, N'No se encontró el cliente activo.', 1;

    SELECT
        c.user_id AS customer_id,
        u.ci,
        u.first_name,
        u.last_name,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, N' ', u.last_name))), N'')
            AS full_name,
        u.email,
        c.loyalty_points,
        dbo.fn_customer_total_services(c.user_id) AS service_count,
        dbo.fn_customer_is_frequent(c.user_id, 5) AS is_frequent
    FROM dbo.customer AS c
    INNER JOIN dbo.users AS u ON u.id = c.user_id
    WHERE c.user_id = @customer_id
      AND c.deleted_at IS NULL;

    EXEC dbo.sp_user_mobiles_get @user_id = @customer_id;
    EXEC dbo.sp_user_addresses_get @user_id = @customer_id;

    SELECT
        cs.id AS service_id,
        cs.created_at,
        cs.date_time_scheduled,
        cs.cargo_detail,
        cs.origin,
        cs.destination,
        cs.agreed_price,
        ss.description AS status_description
    FROM dbo.cargo_service AS cs
    LEFT JOIN dbo.service_status AS ss ON ss.id = cs.status
    WHERE cs.customer_id = @customer_id
      AND cs.deleted_at IS NULL
    ORDER BY cs.created_at DESC, cs.id DESC;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_customer_create
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @ci VARCHAR(20),
    @email NVARCHAR(254) = NULL,
    @primary_mobile VARCHAR(20),
    @secondary_mobile VARCHAR(20) = NULL,
    @address VARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NULLIF(LTRIM(RTRIM(@first_name)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@ci)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@primary_mobile)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@address)), '') IS NULL
        THROW 52010, N'Faltan datos obligatorios del cliente.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @user_id INT;

        SELECT @user_id = id
        FROM dbo.users WITH (UPDLOCK, HOLDLOCK)
        WHERE ci = @ci;

        IF @user_id IS NULL
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.users WHERE username = @ci)
                THROW 52011, N'El CI ya está usado como nombre de usuario.', 1;

            INSERT INTO dbo.users
            (
                password, is_superuser, username, first_name, last_name,
                email, is_staff, is_active, date_joined, ci
            )
            VALUES
            (
                N'!', 0, @ci, @first_name, COALESCE(@last_name, N''),
                COALESCE(@email, N''), 0, 1, GETUTCDATE(), @ci
            );

            SET @user_id = CONVERT(INT, SCOPE_IDENTITY());
        END
        ELSE
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.users WHERE id = @user_id AND is_active = 0)
                THROW 52012, N'El usuario está inactivo; debe reactivarse antes de agregarle otro rol.', 1;
        END;

        IF EXISTS
        (
            SELECT 1 FROM dbo.customer
            WHERE user_id = @user_id AND deleted_at IS NULL
        )
            THROW 52013, N'La identidad ya tiene el rol de cliente activo.', 1;

        IF EXISTS (SELECT 1 FROM dbo.customer WHERE user_id = @user_id)
            UPDATE dbo.customer SET deleted_at = NULL WHERE user_id = @user_id;
        ELSE
            INSERT INTO dbo.customer (user_id) VALUES (@user_id);

        UPDATE dbo.users_mobiles
        SET is_primary = 0
        WHERE user_id = @user_id AND deleted_at IS NULL;

        IF EXISTS
        (
            SELECT 1 FROM dbo.users_mobiles
            WHERE user_id = @user_id AND mobile = @primary_mobile
        )
            UPDATE dbo.users_mobiles
            SET deleted_at = NULL, is_primary = 1
            WHERE user_id = @user_id AND mobile = @primary_mobile;
        ELSE
            INSERT INTO dbo.users_mobiles (user_id, mobile, is_primary)
            VALUES (@user_id, @primary_mobile, 1);

        IF NULLIF(LTRIM(RTRIM(@secondary_mobile)), '') IS NOT NULL
           AND @secondary_mobile <> @primary_mobile
        BEGIN
            IF EXISTS
            (
                SELECT 1 FROM dbo.users_mobiles
                WHERE user_id = @user_id AND mobile = @secondary_mobile
            )
                UPDATE dbo.users_mobiles
                SET deleted_at = NULL, is_primary = 0
                WHERE user_id = @user_id AND mobile = @secondary_mobile;
            ELSE
                INSERT INTO dbo.users_mobiles (user_id, mobile, is_primary)
                VALUES (@user_id, @secondary_mobile, 0);
        END;

        UPDATE dbo.users_addresses
        SET is_primary = 0
        WHERE user_id = @user_id AND deleted_at IS NULL;

        IF EXISTS
        (
            SELECT 1 FROM dbo.users_addresses
            WHERE user_id = @user_id AND address = @address
        )
            UPDATE dbo.users_addresses
            SET deleted_at = NULL, is_primary = 1
            WHERE user_id = @user_id AND address = @address;
        ELSE
            INSERT INTO dbo.users_addresses (user_id, address, is_primary)
            VALUES (@user_id, @address, 1);

        COMMIT TRANSACTION;
        SELECT @user_id AS customer_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_customer_update
    @customer_id INT,
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @email NVARCHAR(254),
    @ci VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    IF NULLIF(LTRIM(RTRIM(@first_name)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@ci)), '') IS NULL
        THROW 52014, N'Nombre y CI son obligatorios.', 1;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.customer
        WHERE user_id = @customer_id AND deleted_at IS NULL
    )
        THROW 52015, N'No se encontró el cliente activo.', 1;

    IF EXISTS
    (
        SELECT 1 FROM dbo.users
        WHERE ci = @ci AND id <> @customer_id
    )
        THROW 52016, N'El CI ya pertenece a otra identidad.', 1;

    UPDATE dbo.users
    SET first_name = @first_name,
        last_name = COALESCE(@last_name, N''),
        email = COALESCE(@email, N''),
        ci = @ci
    WHERE id = @customer_id;

    SELECT @customer_id AS customer_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_customer_delete
    @customer_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1 FROM dbo.customer WITH (UPDLOCK, HOLDLOCK)
            WHERE user_id = @customer_id AND deleted_at IS NULL
        )
            THROW 52017, N'No se encontró el cliente activo.', 1;

        IF EXISTS
        (
            SELECT 1 FROM dbo.cargo_service
            WHERE customer_id = @customer_id
              AND status IN (2, 3)
              AND deleted_at IS NULL
        )
            THROW 52018, N'No se puede dar de baja un cliente con servicios en curso.', 1;

        UPDATE dbo.customer
        SET deleted_at = GETUTCDATE()
        WHERE user_id = @customer_id;

        UPDATE dbo.users
        SET is_active = CASE WHEN EXISTS
        (
            SELECT 1 FROM dbo.customer WHERE user_id = @customer_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.driver WHERE user_id = @customer_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.car_owner WHERE user_id = @customer_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.staff WHERE user_id = @customer_id AND deleted_at IS NULL
        ) THEN 1 ELSE 0 END
        WHERE id = @customer_id;

        COMMIT TRANSACTION;
        SELECT @customer_id AS customer_id, N'Cliente dado de baja.' AS result;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_customer_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        COUNT_BIG(*) AS total_customers,
        COALESCE(SUM(c.loyalty_points), 0) AS total_loyalty_points,
        dbo.fn_customer_active_services_count() AS customers_with_active_services,
        COUNT_BIG(CASE WHEN dbo.fn_customer_is_frequent(c.user_id, 5) = 1 THEN 1 END)
            AS frequent_customers
    FROM dbo.customer AS c
    INNER JOIN dbo.users AS u ON u.id = c.user_id
    WHERE c.deleted_at IS NULL
      AND u.is_active = 1;
END
GO


-- =========================================================
-- 3.3 CONDUCTORES: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_driver_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        d.user_id AS driver_id,
        u.ci,
        u.first_name,
        u.last_name,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, N' ', u.last_name))), N'')
            AS full_name,
        u.email,
        d.license,
        phones.phone_list,
        c.plate AS vehicle_plate,
        c.brand,
        c.model,
        dbo.fn_driver_operational_status(d.user_id) AS operational_status
    FROM dbo.driver AS d
    INNER JOIN dbo.users AS u ON u.id = d.user_id
    OUTER APPLY
    (
        SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), mobile), N', ') AS phone_list
        FROM dbo.users_mobiles
        WHERE user_id = d.user_id
          AND deleted_at IS NULL
    ) AS phones
    OUTER APPLY
    (
        SELECT TOP (1) plate, brand, model
        FROM dbo.car
        WHERE driver_id = d.user_id
          AND deleted_at IS NULL
        ORDER BY plate
    ) AS c
    WHERE d.deleted_at IS NULL
      AND u.is_active = 1
    ORDER BY full_name, d.user_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_driver_get_by_id
    @driver_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.driver
        WHERE user_id = @driver_id AND deleted_at IS NULL
    )
        THROW 52019, N'No se encontró el conductor activo.', 1;

    SELECT
        d.user_id AS driver_id,
        u.ci,
        u.first_name,
        u.last_name,
        u.email,
        d.license,
        c.plate,
        c.brand,
        c.model,
        c.color,
        c.capacity,
        owner_user.first_name AS owner_first_name,
        owner_user.last_name AS owner_last_name,
        dbo.fn_driver_completed_services_count(d.user_id) AS completed_services
    FROM dbo.driver AS d
    INNER JOIN dbo.users AS u ON u.id = d.user_id
    OUTER APPLY
    (
        SELECT TOP (1) *
        FROM dbo.car
        WHERE driver_id = d.user_id AND deleted_at IS NULL
        ORDER BY plate
    ) AS c
    LEFT JOIN dbo.car_owner AS co
        ON co.user_id = c.car_owner_id
       AND co.deleted_at IS NULL
    LEFT JOIN dbo.users AS owner_user
        ON owner_user.id = co.user_id
    WHERE d.user_id = @driver_id
      AND d.deleted_at IS NULL;

    EXEC dbo.sp_user_mobiles_get @user_id = @driver_id;
    EXEC dbo.sp_user_addresses_get @user_id = @driver_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_driver_create
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @ci VARCHAR(20),
    @email NVARCHAR(254) = NULL,
    @license VARCHAR(50),
    @primary_mobile VARCHAR(20),
    @address VARCHAR(200),
    @car_plate VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NULLIF(LTRIM(RTRIM(@first_name)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@ci)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@license)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@primary_mobile)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@address)), '') IS NULL
        THROW 52020, N'Faltan datos obligatorios del conductor.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @user_id INT;

        SELECT @user_id = id
        FROM dbo.users WITH (UPDLOCK, HOLDLOCK)
        WHERE ci = @ci;

        IF @user_id IS NULL
        BEGIN
            INSERT INTO dbo.users
            (
                password, is_superuser, username, first_name, last_name,
                email, is_staff, is_active, date_joined, ci
            )
            VALUES
            (
                N'!', 0, @ci, @first_name, COALESCE(@last_name, N''),
                COALESCE(@email, N''), 0, 1, GETUTCDATE(), @ci
            );

            SET @user_id = CONVERT(INT, SCOPE_IDENTITY());
        END
        ELSE IF EXISTS (SELECT 1 FROM dbo.users WHERE id = @user_id AND is_active = 0)
            THROW 52021, N'El usuario está inactivo; debe reactivarse antes de agregarle otro rol.', 1;

        IF EXISTS
        (
            SELECT 1 FROM dbo.driver
            WHERE user_id = @user_id AND deleted_at IS NULL
        )
            THROW 52022, N'La identidad ya tiene el rol de conductor activo.', 1;

        IF EXISTS (SELECT 1 FROM dbo.driver WHERE user_id = @user_id)
            UPDATE dbo.driver
            SET license = @license, deleted_at = NULL
            WHERE user_id = @user_id;
        ELSE
            INSERT INTO dbo.driver (user_id, license) VALUES (@user_id, @license);

        IF @car_plate IS NOT NULL
        BEGIN
            IF NOT EXISTS
            (
                SELECT 1 FROM dbo.car WITH (UPDLOCK, HOLDLOCK)
                WHERE plate = @car_plate
                  AND deleted_at IS NULL
                  AND (driver_id IS NULL OR driver_id = @user_id)
            )
                THROW 52023, N'El camión no existe, está inactivo o ya tiene otro conductor.', 1;

            UPDATE dbo.car SET driver_id = @user_id
            WHERE plate = @car_plate AND deleted_at IS NULL;
        END;

        UPDATE dbo.users_mobiles
        SET is_primary = 0
        WHERE user_id = @user_id AND deleted_at IS NULL;

        IF EXISTS (SELECT 1 FROM dbo.users_mobiles WHERE user_id = @user_id AND mobile = @primary_mobile)
            UPDATE dbo.users_mobiles SET deleted_at = NULL, is_primary = 1
            WHERE user_id = @user_id AND mobile = @primary_mobile;
        ELSE
            INSERT INTO dbo.users_mobiles (user_id, mobile, is_primary)
            VALUES (@user_id, @primary_mobile, 1);

        IF EXISTS (SELECT 1 FROM dbo.users_addresses WHERE user_id = @user_id AND address = @address)
            UPDATE dbo.users_addresses SET deleted_at = NULL, is_primary = 1
            WHERE user_id = @user_id AND address = @address;
        ELSE
            INSERT INTO dbo.users_addresses (user_id, address, is_primary)
            VALUES (@user_id, @address, 1);

        COMMIT TRANSACTION;
        SELECT @user_id AS driver_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_driver_update
    @driver_id INT,
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @ci VARCHAR(20),
    @email NVARCHAR(254),
    @license VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.driver
        WHERE user_id = @driver_id AND deleted_at IS NULL
    )
        THROW 52024, N'No se encontró el conductor activo.', 1;

    IF EXISTS (SELECT 1 FROM dbo.users WHERE ci = @ci AND id <> @driver_id)
        THROW 52025, N'El CI ya pertenece a otra identidad.', 1;

    UPDATE dbo.users
    SET first_name = @first_name,
        last_name = COALESCE(@last_name, N''),
        email = COALESCE(@email, N''),
        ci = @ci
    WHERE id = @driver_id;

    UPDATE dbo.driver
    SET license = @license
    WHERE user_id = @driver_id;

    SELECT @driver_id AS driver_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_driver_delete
    @driver_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1 FROM dbo.driver WITH (UPDLOCK, HOLDLOCK)
            WHERE user_id = @driver_id AND deleted_at IS NULL
        )
            THROW 52026, N'No se encontró el conductor activo.', 1;

        IF EXISTS
        (
            SELECT 1 FROM dbo.cargo_service
            WHERE driver_id = @driver_id
              AND status IN (2, 3)
              AND deleted_at IS NULL
        )
            THROW 52027, N'No se puede dar de baja un conductor con servicios asignados o en tránsito.', 1;

        UPDATE dbo.car
        SET driver_id = NULL
        WHERE driver_id = @driver_id
          AND deleted_at IS NULL;

        UPDATE dbo.driver
        SET deleted_at = GETUTCDATE()
        WHERE user_id = @driver_id;

        UPDATE dbo.users
        SET is_active = CASE WHEN EXISTS
        (
            SELECT 1 FROM dbo.customer WHERE user_id = @driver_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.driver WHERE user_id = @driver_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.car_owner WHERE user_id = @driver_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.staff WHERE user_id = @driver_id AND deleted_at IS NULL
        ) THEN 1 ELSE 0 END
        WHERE id = @driver_id;

        COMMIT TRANSACTION;
        SELECT @driver_id AS driver_id, N'Conductor dado de baja.' AS result;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


-- CREATE OR ALTER PROCEDURE dbo.sp_driver_get_kpis
-- AS
-- BEGIN
--     SET NOCOUNT ON;

--     SELECT
--         COUNT_BIG(*) AS total_drivers,
--         COUNT_BIG(CASE WHEN car.plate IS NOT NULL THEN 1 END) AS drivers_with_car,
--         COUNT_BIG(CASE WHEN EXISTS
--         (
--             SELECT 1 FROM dbo.cargo_service AS cs
--             WHERE cs.driver_id = d.user_id
--               AND cs.status = 3
--               AND cs.deleted_at IS NULL
--         ) THEN 1 END) AS drivers_in_transit,
--         COUNT_BIG(CASE WHEN car.plate IS NULL THEN 1 END) AS drivers_in_reserve
--     FROM dbo.driver AS d
--     INNER JOIN dbo.users AS u ON u.id = d.user_id AND u.is_active = 1
--     OUTER APPLY
--     (
--         SELECT TOP (1) c.plate
--         FROM dbo.car AS c
--         WHERE c.driver_id = d.user_id AND c.deleted_at IS NULL
--         ORDER BY c.plate
--     ) AS car
--     WHERE d.deleted_at IS NULL;
-- END
-- GO

CREATE OR ALTER PROCEDURE dbo.sp_driver_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        COUNT_BIG(*) AS total_drivers,
        COUNT_BIG(CASE WHEN car.plate IS NOT NULL THEN 1 END) AS drivers_with_car,
        COUNT_BIG(CASE WHEN transit.is_in_transit = 1 THEN 1 END)
            AS drivers_in_transit,
        COUNT_BIG(CASE WHEN car.plate IS NULL THEN 1 END) AS drivers_in_reserve
    FROM dbo.driver AS d
    INNER JOIN dbo.users AS u
        ON u.id = d.user_id
       AND u.is_active = 1
    OUTER APPLY
    (
        SELECT TOP (1) c.plate
        FROM dbo.car AS c
        WHERE c.driver_id = d.user_id
          AND c.deleted_at IS NULL
        ORDER BY c.plate
    ) AS car
    OUTER APPLY
    (
        SELECT CONVERT(BIT, CASE WHEN EXISTS
        (
            SELECT 1
            FROM dbo.cargo_service AS cs
            WHERE cs.driver_id = d.user_id
              AND cs.status = 3
              AND cs.deleted_at IS NULL
        ) THEN 1 ELSE 0 END) AS is_in_transit
    ) AS transit
    WHERE d.deleted_at IS NULL;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_list_unassigned
AS
BEGIN
    SET NOCOUNT ON;

    SELECT plate, brand, model, color, capacity, car_owner_id
    FROM dbo.car
    WHERE driver_id IS NULL
      AND deleted_at IS NULL
    ORDER BY plate;
END
GO


-- =========================================================
-- 3.4 PROPIETARIOS: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_car_owner_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        co.user_id AS car_owner_id,
        u.ci,
        u.first_name,
        u.last_name,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, N' ', u.last_name))), N'')
            AS full_name,
        u.email,
        co.crpva,
        phones.phone_list,
        cars.plate_list,
        dbo.fn_owner_car_count(co.user_id) AS car_count
    FROM dbo.car_owner AS co
    INNER JOIN dbo.users AS u ON u.id = co.user_id
    OUTER APPLY
    (
        SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), mobile), N', ') AS phone_list
        FROM dbo.users_mobiles
        WHERE user_id = co.user_id
          AND deleted_at IS NULL
    ) AS phones
    OUTER APPLY
    (
        SELECT STRING_AGG(CONVERT(NVARCHAR(MAX), plate), N', ') AS plate_list
        FROM dbo.car
        WHERE car_owner_id = co.user_id
          AND deleted_at IS NULL
    ) AS cars
    WHERE co.deleted_at IS NULL
      AND u.is_active = 1
    ORDER BY full_name, co.user_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_owner_get_by_id
    @car_owner_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.car_owner
        WHERE user_id = @car_owner_id AND deleted_at IS NULL
    )
        THROW 52028, N'No se encontró el propietario activo.', 1;

    SELECT
        co.user_id AS car_owner_id,
        u.ci,
        u.first_name,
        u.last_name,
        u.email,
        co.crpva,
        dbo.fn_owner_car_count(co.user_id) AS car_count
    FROM dbo.car_owner AS co
    INNER JOIN dbo.users AS u ON u.id = co.user_id
    WHERE co.user_id = @car_owner_id
      AND co.deleted_at IS NULL;

    EXEC dbo.sp_user_mobiles_get @user_id = @car_owner_id;
    EXEC dbo.sp_user_addresses_get @user_id = @car_owner_id;

    SELECT *
    FROM dbo.fn_owner_get_cars(@car_owner_id)
    ORDER BY plate;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_owner_create
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @ci VARCHAR(20),
    @crpva VARCHAR(50),
    @email NVARCHAR(254) = NULL,
    @primary_mobile VARCHAR(20),
    @secondary_mobile VARCHAR(20) = NULL,
    @address VARCHAR(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NULLIF(LTRIM(RTRIM(@first_name)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@ci)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@crpva)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@primary_mobile)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@address)), '') IS NULL
        THROW 52029, N'Faltan datos obligatorios del propietario.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @user_id INT;

        SELECT @user_id = id
        FROM dbo.users WITH (UPDLOCK, HOLDLOCK)
        WHERE ci = @ci;

        IF @user_id IS NULL
        BEGIN
            INSERT INTO dbo.users
            (
                password, is_superuser, username, first_name, last_name,
                email, is_staff, is_active, date_joined, ci
            )
            VALUES
            (
                N'!', 0, @ci, @first_name, COALESCE(@last_name, N''),
                COALESCE(@email, N''), 0, 1, GETUTCDATE(), @ci
            );

            SET @user_id = CONVERT(INT, SCOPE_IDENTITY());
        END
        ELSE IF EXISTS (SELECT 1 FROM dbo.users WHERE id = @user_id AND is_active = 0)
            THROW 52030, N'El usuario está inactivo; debe reactivarse antes de agregarle otro rol.', 1;

        IF EXISTS
        (
            SELECT 1 FROM dbo.car_owner
            WHERE user_id = @user_id AND deleted_at IS NULL
        )
            THROW 52031, N'La identidad ya tiene el rol de propietario activo.', 1;

        IF EXISTS (SELECT 1 FROM dbo.car_owner WHERE user_id = @user_id)
            UPDATE dbo.car_owner
            SET crpva = @crpva, deleted_at = NULL
            WHERE user_id = @user_id;
        ELSE
            INSERT INTO dbo.car_owner (user_id, crpva) VALUES (@user_id, @crpva);

        UPDATE dbo.users_mobiles
        SET is_primary = 0
        WHERE user_id = @user_id AND deleted_at IS NULL;

        IF EXISTS (SELECT 1 FROM dbo.users_mobiles WHERE user_id = @user_id AND mobile = @primary_mobile)
            UPDATE dbo.users_mobiles SET deleted_at = NULL, is_primary = 1
            WHERE user_id = @user_id AND mobile = @primary_mobile;
        ELSE
            INSERT INTO dbo.users_mobiles (user_id, mobile, is_primary)
            VALUES (@user_id, @primary_mobile, 1);

        IF NULLIF(LTRIM(RTRIM(@secondary_mobile)), '') IS NOT NULL
           AND @secondary_mobile <> @primary_mobile
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.users_mobiles WHERE user_id = @user_id AND mobile = @secondary_mobile)
                UPDATE dbo.users_mobiles SET deleted_at = NULL, is_primary = 0
                WHERE user_id = @user_id AND mobile = @secondary_mobile;
            ELSE
                INSERT INTO dbo.users_mobiles (user_id, mobile, is_primary)
                VALUES (@user_id, @secondary_mobile, 0);
        END;

        UPDATE dbo.users_addresses
        SET is_primary = 0
        WHERE user_id = @user_id AND deleted_at IS NULL;

        IF EXISTS (SELECT 1 FROM dbo.users_addresses WHERE user_id = @user_id AND address = @address)
            UPDATE dbo.users_addresses SET deleted_at = NULL, is_primary = 1
            WHERE user_id = @user_id AND address = @address;
        ELSE
            INSERT INTO dbo.users_addresses (user_id, address, is_primary)
            VALUES (@user_id, @address, 1);

        COMMIT TRANSACTION;
        SELECT @user_id AS car_owner_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_owner_update
    @car_owner_id INT,
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @ci VARCHAR(20),
    @crpva VARCHAR(50),
    @email NVARCHAR(254)
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.car_owner
        WHERE user_id = @car_owner_id AND deleted_at IS NULL
    )
        THROW 52032, N'No se encontró el propietario activo.', 1;

    IF EXISTS (SELECT 1 FROM dbo.users WHERE ci = @ci AND id <> @car_owner_id)
        THROW 52033, N'El CI ya pertenece a otra identidad.', 1;

    IF EXISTS (SELECT 1 FROM dbo.car_owner WHERE crpva = @crpva AND user_id <> @car_owner_id)
        THROW 52034, N'El CRPVA ya está registrado para otro propietario.', 1;

    UPDATE dbo.users
    SET first_name = @first_name,
        last_name = COALESCE(@last_name, N''),
        email = COALESCE(@email, N''),
        ci = @ci
    WHERE id = @car_owner_id;

    UPDATE dbo.car_owner
    SET crpva = @crpva
    WHERE user_id = @car_owner_id;

    SELECT @car_owner_id AS car_owner_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_owner_delete
    @car_owner_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1 FROM dbo.car_owner WITH (UPDLOCK, HOLDLOCK)
            WHERE user_id = @car_owner_id AND deleted_at IS NULL
        )
            THROW 52035, N'No se encontró el propietario activo.', 1;

        IF EXISTS
        (
            SELECT 1 FROM dbo.car
            WHERE car_owner_id = @car_owner_id
              AND deleted_at IS NULL
        )
            THROW 52036, N'No se puede dar de baja al propietario mientras tenga camiones activos asociados.', 1;

        UPDATE dbo.car_owner
        SET deleted_at = GETUTCDATE()
        WHERE user_id = @car_owner_id;

        UPDATE dbo.users
        SET is_active = CASE WHEN EXISTS
        (
            SELECT 1 FROM dbo.customer WHERE user_id = @car_owner_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.driver WHERE user_id = @car_owner_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.car_owner WHERE user_id = @car_owner_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.staff WHERE user_id = @car_owner_id AND deleted_at IS NULL
        ) THEN 1 ELSE 0 END
        WHERE id = @car_owner_id;

        COMMIT TRANSACTION;
        SELECT @car_owner_id AS car_owner_id, N'Propietario dado de baja.' AS result;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_owner_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        (SELECT COUNT_BIG(*)
         FROM dbo.car_owner AS co
         INNER JOIN dbo.users AS u ON u.id = co.user_id
         WHERE co.deleted_at IS NULL AND u.is_active = 1) AS total_owners,

        (SELECT COUNT_BIG(*)
         FROM dbo.car
         WHERE deleted_at IS NULL) AS total_cars,

        dbo.fn_fleet_cars_with_driver_count() AS cars_with_active_driver,

        (SELECT COUNT_BIG(*)
         FROM dbo.car_owner AS co
         INNER JOIN dbo.users AS u ON u.id = co.user_id
         WHERE co.deleted_at IS NULL
           AND u.is_active = 1
           AND dbo.fn_owner_car_count(co.user_id) >= 2) AS multi_vehicle_owners;
END
GO


-- =========================================================
-- 3.5 STAFF
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_staff_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        s.user_id AS staff_id,
        u.ci,
        u.first_name,
        u.last_name,
        NULLIF(LTRIM(RTRIM(CONCAT(u.first_name, N' ', u.last_name))), N'')
            AS full_name,
        u.email,
        phone.mobile AS primary_mobile,
        s.is_admin,
        s.node_id,
        n.city_name AS assigned_city,
        u.is_active
    FROM dbo.staff AS s
    INNER JOIN dbo.users AS u ON u.id = s.user_id
    LEFT JOIN dbo.nodes AS n
        ON n.id = s.node_id
       AND n.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT TOP (1) mobile
        FROM dbo.users_mobiles
        WHERE user_id = s.user_id
          AND is_primary = 1
          AND deleted_at IS NULL
        ORDER BY created_at, mobile
    ) AS phone
    WHERE s.deleted_at IS NULL
      AND u.is_staff = 1
    ORDER BY full_name, s.user_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_staff_create
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @ci VARCHAR(20),
    @email NVARCHAR(254),
    @password_hash NVARCHAR(128),
    @is_admin BIT,
    @node_id INT = NULL,
    @primary_mobile VARCHAR(20),
    @address VARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NULLIF(LTRIM(RTRIM(@first_name)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@ci)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@email)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@password_hash)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@primary_mobile)), '') IS NULL
        THROW 52037, N'Faltan datos obligatorios del staff.', 1;

    IF LEFT(@password_hash, 1) = N'!'
        THROW 52038, N'Django debe proporcionar un hash válido para una cuenta con acceso.', 1;

    IF (@is_admin = 1 AND @node_id IS NOT NULL)
       OR (@is_admin = 0 AND @node_id IS NULL)
        THROW 52039, N'El administrador general no lleva nodo; el staff regional requiere uno.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF @node_id IS NOT NULL
           AND NOT EXISTS
           (
               SELECT 1 FROM dbo.nodes
               WHERE id = @node_id AND deleted_at IS NULL
           )
            THROW 52040, N'El nodo asignado no existe o está inactivo.', 1;

        DECLARE @user_id INT;

        SELECT @user_id = id
        FROM dbo.users WITH (UPDLOCK, HOLDLOCK)
        WHERE ci = @ci;

        IF EXISTS
        (
            SELECT 1 FROM dbo.users
            WHERE username = @email AND (@user_id IS NULL OR id <> @user_id)
        )
            THROW 52041, N'El correo ya está usado como nombre de usuario.', 1;

        IF @user_id IS NULL
        BEGIN
            INSERT INTO dbo.users
            (
                password, is_superuser, username, first_name, last_name,
                email, is_staff, is_active, date_joined, ci
            )
            VALUES
            (
                @password_hash, 0, @email, @first_name, COALESCE(@last_name, N''),
                @email, 1, 1, GETUTCDATE(), @ci
            );

            SET @user_id = CONVERT(INT, SCOPE_IDENTITY());
        END
        ELSE
        BEGIN
            UPDATE dbo.users
            SET password = @password_hash,
                username = @email,
                first_name = @first_name,
                last_name = COALESCE(@last_name, N''),
                email = @email,
                is_staff = 1,
                is_active = 1
            WHERE id = @user_id;
        END;

        IF EXISTS
        (
            SELECT 1 FROM dbo.staff
            WHERE user_id = @user_id AND deleted_at IS NULL
        )
            THROW 52042, N'La identidad ya tiene el rol de staff activo.', 1;

        IF EXISTS (SELECT 1 FROM dbo.staff WHERE user_id = @user_id)
            UPDATE dbo.staff
            SET is_admin = @is_admin, node_id = @node_id, deleted_at = NULL
            WHERE user_id = @user_id;
        ELSE
            INSERT INTO dbo.staff (user_id, is_admin, node_id)
            VALUES (@user_id, @is_admin, @node_id);

        UPDATE dbo.users_mobiles
        SET is_primary = 0
        WHERE user_id = @user_id AND deleted_at IS NULL;

        IF EXISTS (SELECT 1 FROM dbo.users_mobiles WHERE user_id = @user_id AND mobile = @primary_mobile)
            UPDATE dbo.users_mobiles SET deleted_at = NULL, is_primary = 1
            WHERE user_id = @user_id AND mobile = @primary_mobile;
        ELSE
            INSERT INTO dbo.users_mobiles (user_id, mobile, is_primary)
            VALUES (@user_id, @primary_mobile, 1);

        IF NULLIF(LTRIM(RTRIM(@address)), '') IS NOT NULL
        BEGIN
            UPDATE dbo.users_addresses
            SET is_primary = 0
            WHERE user_id = @user_id AND deleted_at IS NULL;

            IF EXISTS (SELECT 1 FROM dbo.users_addresses WHERE user_id = @user_id AND address = @address)
                UPDATE dbo.users_addresses SET deleted_at = NULL, is_primary = 1
                WHERE user_id = @user_id AND address = @address;
            ELSE
                INSERT INTO dbo.users_addresses (user_id, address, is_primary)
                VALUES (@user_id, @address, 1);
        END;

        COMMIT TRANSACTION;
        SELECT @user_id AS staff_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_staff_update
    @staff_id INT,
    @first_name NVARCHAR(150),
    @last_name NVARCHAR(150),
    @ci VARCHAR(20),
    @email NVARCHAR(254),
    @is_admin BIT,
    @node_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.staff
        WHERE user_id = @staff_id AND deleted_at IS NULL
    )
        THROW 52043, N'No se encontró el miembro activo del staff.', 1;

    IF EXISTS (SELECT 1 FROM dbo.users WHERE ci = @ci AND id <> @staff_id)
        THROW 52044, N'El CI ya pertenece a otra identidad.', 1;

    IF EXISTS (SELECT 1 FROM dbo.users WHERE username = @email AND id <> @staff_id)
        THROW 52045, N'El correo ya está usado como nombre de usuario.', 1;

    IF (@is_admin = 1 AND @node_id IS NOT NULL)
       OR (@is_admin = 0 AND @node_id IS NULL)
        THROW 52046, N'El administrador general no lleva nodo; el staff regional requiere uno.', 1;

    IF @node_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM dbo.nodes WHERE id = @node_id AND deleted_at IS NULL)
        THROW 52047, N'El nodo asignado no existe o está inactivo.', 1;

    UPDATE dbo.users
    SET first_name = @first_name,
        last_name = COALESCE(@last_name, N''),
        ci = @ci,
        email = @email,
        username = @email
    WHERE id = @staff_id;

    UPDATE dbo.staff
    SET is_admin = @is_admin,
        node_id = @node_id
    WHERE user_id = @staff_id;

    SELECT @staff_id AS staff_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_staff_delete
    @staff_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1 FROM dbo.staff WITH (UPDLOCK, HOLDLOCK)
            WHERE user_id = @staff_id AND deleted_at IS NULL
        )
            THROW 52048, N'No se encontró el miembro activo del staff.', 1;

        UPDATE dbo.staff
        SET deleted_at = GETUTCDATE()
        WHERE user_id = @staff_id;

        UPDATE dbo.users
        SET is_staff = CASE WHEN EXISTS
        (
            SELECT 1 FROM dbo.staff WHERE user_id = @staff_id AND deleted_at IS NULL
        ) THEN 1 ELSE 0 END,
            is_active = CASE WHEN EXISTS
        (
            SELECT 1 FROM dbo.customer WHERE user_id = @staff_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.driver WHERE user_id = @staff_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.car_owner WHERE user_id = @staff_id AND deleted_at IS NULL
            UNION ALL
            SELECT 1 FROM dbo.staff WHERE user_id = @staff_id AND deleted_at IS NULL
        ) THEN 1 ELSE 0 END
        WHERE id = @staff_id;

        COMMIT TRANSACTION;
        SELECT @staff_id AS staff_id, N'Staff dado de baja.' AS result;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_staff_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        COUNT_BIG(*) AS total_staff,
        COUNT_BIG(CASE WHEN s.is_admin = 1 THEN 1 END) AS general_admins,
        COUNT_BIG(CASE WHEN s.is_admin = 0 THEN 1 END) AS regional_staff,
        COUNT_BIG(DISTINCT CASE WHEN s.node_id IS NOT NULL THEN s.node_id END)
            AS covered_nodes
    FROM dbo.staff AS s
    INNER JOIN dbo.users AS u
        ON u.id = s.user_id
       AND u.is_active = 1
       AND u.is_staff = 1
    WHERE s.deleted_at IS NULL;
END
GO


-- =========================================================
-- 4.1 VEHÍCULOS: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_car_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        c.plate,
        c.brand,
        c.model,
        c.color,
        c.capacity,
        c.driver_id,
        NULLIF(
            LTRIM(RTRIM(CONCAT(driver_user.first_name, N' ',
                               driver_user.last_name))),
            N''
        ) AS driver_name,
        driver_phone.mobile AS driver_phone,
        c.car_owner_id,
        NULLIF(
            LTRIM(RTRIM(CONCAT(owner_user.first_name, N' ',
                               owner_user.last_name))),
            N''
        ) AS owner_name,
        co.crpva,
        c.in_maintenance,
        dbo.fn_car_operational_status(c.plate) AS operational_status
    FROM dbo.car AS c
    INNER JOIN dbo.car_owner AS co
        ON co.user_id = c.car_owner_id
       AND co.deleted_at IS NULL
    INNER JOIN dbo.users AS owner_user
        ON owner_user.id = co.user_id
       AND owner_user.is_active = 1
    LEFT JOIN dbo.driver AS d
        ON d.user_id = c.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS driver_user
        ON driver_user.id = d.user_id
       AND driver_user.is_active = 1
    OUTER APPLY
    (
        SELECT TOP (1) um.mobile
        FROM dbo.users_mobiles AS um
        WHERE um.user_id = d.user_id
          AND um.is_primary = 1
          AND um.deleted_at IS NULL
        ORDER BY um.created_at, um.mobile
    ) AS driver_phone
    WHERE c.deleted_at IS NULL
    ORDER BY c.plate;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_get_by_plate
    @plate VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.car
        WHERE plate = @plate
          AND deleted_at IS NULL
    )
        THROW 53002, N'No se encontró el vehículo activo indicado.', 1;

    SELECT
        c.plate,
        c.brand,
        c.model,
        c.color,
        c.capacity,
        c.driver_id,
        NULLIF(
            LTRIM(RTRIM(CONCAT(driver_user.first_name, N' ',
                               driver_user.last_name))),
            N''
        ) AS driver_name,
        d.license AS driver_license,
        driver_phone.mobile AS driver_phone,
        c.car_owner_id,
        NULLIF(
            LTRIM(RTRIM(CONCAT(owner_user.first_name, N' ',
                               owner_user.last_name))),
            N''
        ) AS owner_name,
        owner_user.ci AS owner_ci,
        co.crpva,
        c.in_maintenance,
        dbo.fn_car_operational_status(c.plate) AS operational_status
    FROM dbo.car AS c
    INNER JOIN dbo.car_owner AS co
        ON co.user_id = c.car_owner_id
       AND co.deleted_at IS NULL
    INNER JOIN dbo.users AS owner_user
        ON owner_user.id = co.user_id
       AND owner_user.is_active = 1
    LEFT JOIN dbo.driver AS d
        ON d.user_id = c.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS driver_user
        ON driver_user.id = d.user_id
       AND driver_user.is_active = 1
    OUTER APPLY
    (
        SELECT TOP (1) um.mobile
        FROM dbo.users_mobiles AS um
        WHERE um.user_id = d.user_id
          AND um.is_primary = 1
          AND um.deleted_at IS NULL
        ORDER BY um.created_at, um.mobile
    ) AS driver_phone
    WHERE c.plate = @plate
      AND c.deleted_at IS NULL;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_create
    @plate VARCHAR(20),
    @brand VARCHAR(50),
    @model VARCHAR(50),
    @color VARCHAR(30),
    @capacity VARCHAR(30),
    @car_owner_id INT,
    @driver_id INT = NULL,
    @in_maintenance BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NULLIF(LTRIM(RTRIM(@plate)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@brand)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@model)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@color)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@capacity)), '') IS NULL
       OR @car_owner_id IS NULL
       OR @in_maintenance IS NULL
        THROW 53003, N'Faltan datos obligatorios del vehículo.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.car WITH (UPDLOCK, HOLDLOCK)
            WHERE plate = @plate
        )
            THROW 53004, N'La placa ya está registrada.', 1;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.car_owner AS co WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN dbo.users AS u ON u.id = co.user_id
            WHERE co.user_id = @car_owner_id
              AND co.deleted_at IS NULL
              AND u.is_active = 1
        )
            THROW 53005, N'El propietario no existe o no está activo.', 1;

        IF @driver_id IS NOT NULL
        BEGIN
            IF NOT EXISTS
            (
                SELECT 1
                FROM dbo.driver AS d WITH (UPDLOCK, HOLDLOCK)
                INNER JOIN dbo.users AS u ON u.id = d.user_id
                WHERE d.user_id = @driver_id
                  AND d.deleted_at IS NULL
                  AND u.is_active = 1
            )
                THROW 53006, N'El conductor no existe o no está activo.', 1;

            IF EXISTS
            (
                SELECT 1
                FROM dbo.car
                WHERE driver_id = @driver_id
                  AND deleted_at IS NULL
            )
                THROW 53007, N'El conductor ya está asignado a otro vehículo.', 1;

            IF EXISTS
            (
                SELECT 1
                FROM dbo.cargo_service
                WHERE driver_id = @driver_id
                  AND status IN (2, 3)
                  AND deleted_at IS NULL
            )
                THROW 53008, N'No se puede asignar un conductor con un servicio activo.', 1;
        END;

        INSERT INTO dbo.car
        (
            plate, brand, model, color, capacity,
            driver_id, car_owner_id, in_maintenance
        )
        VALUES
        (
            @plate, @brand, @model, @color, @capacity,
            @driver_id, @car_owner_id, @in_maintenance
        );

        COMMIT TRANSACTION;

        SELECT @plate AS plate;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_update
    @plate VARCHAR(20),
    @brand VARCHAR(50),
    @model VARCHAR(50),
    @color VARCHAR(30),
    @capacity VARCHAR(30),
    @in_maintenance BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NULLIF(LTRIM(RTRIM(@brand)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@model)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@color)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@capacity)), '') IS NULL
       OR @in_maintenance IS NULL
        THROW 53009, N'Faltan datos obligatorios del vehículo.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @current_driver_id INT;

        SELECT @current_driver_id = driver_id
        FROM dbo.car WITH (UPDLOCK, HOLDLOCK)
        WHERE plate = @plate
          AND deleted_at IS NULL;

        IF @@ROWCOUNT = 0
            THROW 53010, N'No se encontró el vehículo activo indicado.', 1;

        IF @in_maintenance = 1
           AND EXISTS
           (
               SELECT 1
               FROM dbo.cargo_service
               WHERE driver_id = @current_driver_id
                 AND status IN (2, 3)
                 AND deleted_at IS NULL
           )
            THROW 53011, N'No se puede marcar en mantenimiento un vehículo cuyo conductor tiene un servicio activo.', 1;

        UPDATE dbo.car
        SET brand = @brand,
            model = @model,
            color = @color,
            capacity = @capacity,
            in_maintenance = @in_maintenance
        WHERE plate = @plate
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @plate AS plate;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_assign_driver
    @plate VARCHAR(20),
    @driver_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @driver_id IS NULL
        THROW 53012, N'El conductor es obligatorio; usa sp_car_unassign_driver para desvincularlo.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @current_driver_id INT;

        SELECT @current_driver_id = driver_id
        FROM dbo.car WITH (UPDLOCK, HOLDLOCK)
        WHERE plate = @plate
          AND deleted_at IS NULL;

        IF @@ROWCOUNT = 0
            THROW 53013, N'No se encontró el vehículo activo indicado.', 1;

        IF @current_driver_id = @driver_id
        BEGIN
            COMMIT TRANSACTION;
            SELECT @plate AS plate, @driver_id AS driver_id;
            RETURN;
        END;

        IF @current_driver_id IS NOT NULL
           AND EXISTS
           (
               SELECT 1
               FROM dbo.cargo_service
               WHERE driver_id = @current_driver_id
                 AND status IN (2, 3)
                 AND deleted_at IS NULL
           )
            THROW 53014, N'No se puede cambiar el conductor mientras tenga un servicio activo.', 1;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.driver AS d WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN dbo.users AS u ON u.id = d.user_id
            WHERE d.user_id = @driver_id
              AND d.deleted_at IS NULL
              AND u.is_active = 1
        )
            THROW 53015, N'El conductor no existe o no está activo.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.car
            WHERE driver_id = @driver_id
              AND deleted_at IS NULL
        )
            THROW 53016, N'El conductor ya está asignado a otro vehículo.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.cargo_service
            WHERE driver_id = @driver_id
              AND status IN (2, 3)
              AND deleted_at IS NULL
        )
            THROW 53017, N'No se puede asignar un conductor con un servicio activo.', 1;

        UPDATE dbo.car
        SET driver_id = @driver_id
        WHERE plate = @plate
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @plate AS plate, @driver_id AS driver_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_unassign_driver
    @plate VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @driver_id INT;

        SELECT @driver_id = driver_id
        FROM dbo.car WITH (UPDLOCK, HOLDLOCK)
        WHERE plate = @plate
          AND deleted_at IS NULL;

        IF @@ROWCOUNT = 0
            THROW 53018, N'No se encontró el vehículo activo indicado.', 1;

        IF @driver_id IS NULL
            THROW 53019, N'El vehículo ya no tiene un conductor asignado.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.cargo_service
            WHERE driver_id = @driver_id
              AND status IN (2, 3)
              AND deleted_at IS NULL
        )
            THROW 53020, N'No se puede desvincular un conductor con un servicio activo.', 1;

        UPDATE dbo.car
        SET driver_id = NULL
        WHERE plate = @plate
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @plate AS plate, @driver_id AS unassigned_driver_id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_delete
    @plate VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @driver_id INT;

        SELECT @driver_id = driver_id
        FROM dbo.car WITH (UPDLOCK, HOLDLOCK)
        WHERE plate = @plate
          AND deleted_at IS NULL;

        IF @@ROWCOUNT = 0
            THROW 53021, N'No se encontró el vehículo activo indicado.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.cargo_service
            WHERE driver_id = @driver_id
              AND status IN (2, 3)
              AND deleted_at IS NULL
        )
            THROW 53022, N'No se puede dar de baja un vehículo cuyo conductor tiene un servicio activo.', 1;

        UPDATE dbo.car
        SET deleted_at = GETUTCDATE()
        WHERE plate = @plate
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @plate AS plate, N'Vehículo dado de baja.' AS result;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        COUNT_BIG(*) AS total_cars,
        COUNT_BIG(
            CASE WHEN c.driver_id IS NOT NULL
                       AND c.in_maintenance = 0
                       AND d.user_id IS NOT NULL
                 THEN 1 END
        ) AS operational_cars,
        COUNT_BIG(
            CASE WHEN c.driver_id IS NULL
                       AND c.in_maintenance = 0
                 THEN 1 END
        ) AS available_without_driver,
        COUNT_BIG(
            CASE WHEN c.in_maintenance = 1
                 THEN 1 END
        ) AS cars_in_maintenance,
        dbo.fn_car_fleet_ratio() AS operational_percentage
    FROM dbo.car AS c
    LEFT JOIN dbo.driver AS d
        ON d.user_id = c.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS u
        ON u.id = d.user_id
       AND u.is_active = 1
    WHERE c.deleted_at IS NULL
      AND (d.user_id IS NULL OR u.id IS NOT NULL);
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_car_owner_list_simple
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        co.user_id AS car_owner_id,
        NULLIF(
            LTRIM(RTRIM(CONCAT(u.first_name, N' ', u.last_name))),
            N''
        ) AS owner_name,
        co.crpva
    FROM dbo.car_owner AS co
    INNER JOIN dbo.users AS u
        ON u.id = co.user_id
       AND u.is_active = 1
    WHERE co.deleted_at IS NULL
    ORDER BY owner_name, co.user_id;
END
GO


-- =========================================================
-- 5.1 ZONAS: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_zone_list
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME = GETUTCDATE();
    DECLARE @month_start DATETIME =
        CONVERT(DATETIME, DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    DECLARE @next_month_start DATETIME = DATEADD(MONTH, 1, @month_start);

    SELECT
        z.id AS zone_id,
        z.zone_name,
        z.coverage_type_id,
        ct.description AS coverage_type,
        z.description,
        z.base_fare,
        z.latitude,
        z.longitude,
        COALESCE(monthly.service_count, 0) AS services_this_month
    FROM dbo.geographic_zone AS z
    INNER JOIN dbo.coverage_type AS ct
        ON ct.id = z.coverage_type_id
       AND ct.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT COUNT_BIG(*) AS service_count
        FROM dbo.cargo_service AS cs
        WHERE cs.zone_id = z.id
          AND cs.deleted_at IS NULL
          AND cs.created_at >= @month_start
          AND cs.created_at < @next_month_start
    ) AS monthly
    WHERE z.deleted_at IS NULL
    ORDER BY z.zone_name, z.id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_zone_create
    @zone_name VARCHAR(100),
    @coverage_type_id INT,
    @description VARCHAR(200),
    @base_fare DECIMAL(12, 2),
    @latitude VARCHAR(50) = NULL,
    @longitude VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF NULLIF(LTRIM(RTRIM(@zone_name)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@description)), '') IS NULL
       OR @base_fare IS NULL
       OR @base_fare < 0
    BEGIN
        ;THROW 54001, N'Nombre, descripción y tarifa válida son obligatorios.', 1;
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.coverage_type
        WHERE id = @coverage_type_id
          AND deleted_at IS NULL
    )
    BEGIN
        ;THROW 54002, N'El tipo de cobertura no existe o está inactivo.', 1;
    END;

    INSERT INTO dbo.geographic_zone
    (
        zone_name, coverage_type_id, description,
        base_fare, latitude, longitude
    )
    VALUES
    (
        @zone_name, @coverage_type_id, @description,
        @base_fare, @latitude, @longitude
    );

    SELECT CONVERT(INT, SCOPE_IDENTITY()) AS zone_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_zone_update
    @zone_id INT,
    @zone_name VARCHAR(100),
    @coverage_type_id INT,
    @description VARCHAR(200),
    @base_fare DECIMAL(12, 2),
    @latitude VARCHAR(50) = NULL,
    @longitude VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF NULLIF(LTRIM(RTRIM(@zone_name)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@description)), '') IS NULL
       OR @base_fare IS NULL
       OR @base_fare < 0
    BEGIN
        ;THROW 54003, N'Nombre, descripción y tarifa válida son obligatorios.', 1;
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.geographic_zone
        WHERE id = @zone_id
          AND deleted_at IS NULL
    )
    BEGIN
        ;THROW 54004, N'No se encontró la zona activa indicada.', 1;
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.coverage_type
        WHERE id = @coverage_type_id
          AND deleted_at IS NULL
    )
    BEGIN
        ;THROW 54005, N'El tipo de cobertura no existe o está inactivo.', 1;
    END;

    UPDATE dbo.geographic_zone
    SET zone_name = @zone_name,
        coverage_type_id = @coverage_type_id,
        description = @description,
        base_fare = @base_fare,
        latitude = @latitude,
        longitude = @longitude
    WHERE id = @zone_id
      AND deleted_at IS NULL;

    SELECT @zone_id AS zone_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_zone_delete
    @zone_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.geographic_zone WITH (UPDLOCK, HOLDLOCK)
            WHERE id = @zone_id
              AND deleted_at IS NULL
        )
        BEGIN
            ;THROW 54006, N'No se encontró la zona activa indicada.', 1;
        END;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.cargo_service
            WHERE zone_id = @zone_id
              AND status IN (1, 2, 3)
              AND deleted_at IS NULL
        )
        BEGIN
            ;THROW 54007, N'No se puede dar de baja una zona con servicios abiertos.', 1;
        END;

        UPDATE dbo.geographic_zone
        SET deleted_at = GETUTCDATE()
        WHERE id = @zone_id
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @zone_id AS zone_id, N'Zona dada de baja.' AS result;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_zone_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME = GETUTCDATE();
    DECLARE @month_start DATETIME =
        CONVERT(DATETIME, DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    DECLARE @next_month_start DATETIME = DATEADD(MONTH, 1, @month_start);
    DECLARE @total_month_services BIGINT;

    SELECT @total_month_services = COUNT_BIG(*)
    FROM dbo.cargo_service
    WHERE deleted_at IS NULL
      AND created_at >= @month_start
      AND created_at < @next_month_start;

    ;WITH MonthlyDemand AS
    (
        SELECT
            cs.zone_id,
            COUNT_BIG(*) AS service_count
        FROM dbo.cargo_service AS cs
        WHERE cs.deleted_at IS NULL
          AND cs.created_at >= @month_start
          AND cs.created_at < @next_month_start
        GROUP BY cs.zone_id
    )
    SELECT
        (
            SELECT COUNT_BIG(*)
            FROM dbo.geographic_zone
            WHERE deleted_at IS NULL
        ) AS total_zones,
        (
            SELECT COUNT_BIG(*)
            FROM dbo.geographic_zone AS z
            INNER JOIN dbo.coverage_type AS ct
                ON ct.id = z.coverage_type_id
               AND ct.deleted_at IS NULL
            WHERE z.deleted_at IS NULL
              AND LTRIM(RTRIM(ct.description)) = 'Anillo'
        ) AS ring_zones,
        (
            SELECT COUNT_BIG(*)
            FROM dbo.geographic_zone AS z
            INNER JOIN dbo.coverage_type AS ct
                ON ct.id = z.coverage_type_id
               AND ct.deleted_at IS NULL
            WHERE z.deleted_at IS NULL
              AND LTRIM(RTRIM(ct.description)) = 'Municipio Satélite'
        ) AS satellite_municipalities,
        top_zone.zone_id AS highest_demand_zone_id,
        top_zone.zone_name AS highest_demand_zone,
        COALESCE(top_zone.service_count, 0) AS highest_demand_services,
        CONVERT(DECIMAL(7, 2),
            CASE
                WHEN @total_month_services = 0 THEN 0
                ELSE COALESCE(top_zone.service_count, 0) * 100.0
                     / @total_month_services
            END
        ) AS highest_demand_percentage
    FROM (VALUES (1)) AS one_row(dummy)
    OUTER APPLY
    (
        SELECT TOP (1)
            z.id AS zone_id,
            z.zone_name,
            COALESCE(md.service_count, 0) AS service_count
        FROM dbo.geographic_zone AS z
        LEFT JOIN MonthlyDemand AS md
            ON md.zone_id = z.id
        WHERE z.deleted_at IS NULL
        ORDER BY COALESCE(md.service_count, 0) DESC, z.zone_name, z.id
    ) AS top_zone;
END
GO


-- =========================================================
-- 5.2 NODOS: PROCEDIMIENTOS
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_node_update
    @id INT,
    @city_name VARCHAR(50),
    @state VARCHAR(100),
    @latitude FLOAT,
    @longitude FLOAT
AS
BEGIN
    SET NOCOUNT ON;

    IF NULLIF(LTRIM(RTRIM(@city_name)), '') IS NULL
       OR NULLIF(LTRIM(RTRIM(@state)), '') IS NULL
       OR @latitude IS NULL
       OR @longitude IS NULL
       OR @latitude < -90 OR @latitude > 90
       OR @longitude < -180 OR @longitude > 180
    BEGIN
        ;THROW 54008, N'Nombre, departamento y coordenadas válidas son obligatorios.', 1;
    END;

    IF dbo.fn_node_exists(@id) = 0
    BEGIN
        ;THROW 54009, N'No se encontró la ciudad activa indicada.', 1;
    END;

    UPDATE dbo.nodes
    SET city_name = @city_name,
        state = @state,
        latitude = @latitude,
        longitude = @longitude
    WHERE id = @id
      AND deleted_at IS NULL;

    SELECT @id AS node_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_node_toggle_listed
    @id INT,
    @listed BIT
AS
BEGIN
    SET NOCOUNT ON;

    IF @listed IS NULL
        THROW 54010, N'El valor de listed debe ser 0 o 1.', 1;

    IF dbo.fn_node_exists(@id) = 0
        THROW 54011, N'No se encontró la ciudad activa indicada.', 1;

    UPDATE dbo.nodes
    SET listed = @listed
    WHERE id = @id
      AND deleted_at IS NULL;

    SELECT @id AS node_id, @listed AS listed;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_node_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        COUNT_BIG(*) AS total_nodes,
        COUNT_BIG(CASE WHEN listed = 1 THEN 1 END) AS listed_nodes,
        COUNT_BIG(CASE WHEN listed = 0 THEN 1 END) AS unlisted_nodes,
        COUNT(DISTINCT state) AS departments_covered
    FROM dbo.nodes
    WHERE deleted_at IS NULL;
END
GO


-- =========================================================
-- 5.3 RUTAS: PROCEDIMIENTOS DE CONSULTA
-- =========================================================

-- CREATE OR ALTER PROCEDURE dbo.sp_edge_list
-- AS
-- BEGIN
--     SET NOCOUNT ON;

--     SELECT
--         e.origin_node,
--         origin.city_name AS origin_city,
--         e.destination_node,
--         destination.city_name AS destination_city,
--         e.range_km,
--         e.time_lapse,
--         e.gas_cost,
--         e.cash_cost,
--         e.gas_cost + e.cash_cost AS total_cost,
--         e.locked_road,
--         costs.return_range_km,
--         costs.return_time_lapse,
--         costs.return_gas_cost,
--         costs.return_cash_cost,
--         costs.return_total_cost,
--         costs.return_locked_road
--     FROM dbo.edges AS e
--     INNER JOIN dbo.nodes AS origin
--         ON origin.id = e.origin_node
--        AND origin.deleted_at IS NULL
--     INNER JOIN dbo.nodes AS destination
--         ON destination.id = e.destination_node
--        AND destination.deleted_at IS NULL
--     OUTER APPLY
--     (
--         SELECT
--             MAX(CASE WHEN route.leg = 'Retorno' THEN route.range_km END)
--                 AS return_range_km,
--             MAX(CASE WHEN route.leg = 'Retorno' THEN route.time_lapse END)
--                 AS return_time_lapse,
--             MAX(CASE WHEN route.leg = 'Retorno' THEN route.gas_cost END)
--                 AS return_gas_cost,
--             MAX(CASE WHEN route.leg = 'Retorno' THEN route.cash_cost END)
--                 AS return_cash_cost,
--             MAX(CASE WHEN route.leg = 'Retorno' THEN route.total_cost END)
--                 AS return_total_cost,
--             MAX(CASE WHEN route.leg = 'Retorno' THEN route.locked_road END)
--                 AS return_locked_road
--         FROM dbo.fn_calculate_route_costs(e.origin_node, e.destination_node) AS route
--     ) AS costs
--     WHERE e.deleted_at IS NULL
--     ORDER BY origin.city_name, destination.city_name;
-- END
-- GO

CREATE OR ALTER PROCEDURE dbo.sp_edge_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        e.origin_node,
        origin.city_name AS origin_city,
        e.destination_node,
        destination.city_name AS destination_city,
        e.range_km,
        e.time_lapse,
        e.gas_cost,
        e.cash_cost,
        e.gas_cost + e.cash_cost AS total_cost,
        e.locked_road,
        costs.return_range_km,
        costs.return_time_lapse,
        costs.return_gas_cost,
        costs.return_cash_cost,
        costs.return_total_cost,
        costs.return_locked_road
    FROM dbo.edges AS e
    INNER JOIN dbo.nodes AS origin
        ON origin.id = e.origin_node
       AND origin.deleted_at IS NULL
    INNER JOIN dbo.nodes AS destination
        ON destination.id = e.destination_node
       AND destination.deleted_at IS NULL
    OUTER APPLY
    (
        SELECT
            MAX(CASE WHEN route.leg = 'Retorno' THEN route.range_km END)
                AS return_range_km,
            MAX(CASE WHEN route.leg = 'Retorno' THEN route.time_lapse END)
                AS return_time_lapse,
            MAX(CASE WHEN route.leg = 'Retorno' THEN route.gas_cost END)
                AS return_gas_cost,
            MAX(CASE WHEN route.leg = 'Retorno' THEN route.cash_cost END)
                AS return_cash_cost,
            MAX(CASE WHEN route.leg = 'Retorno' THEN route.total_cost END)
                AS return_total_cost,
            CONVERT(BIT, MAX(CASE
                WHEN route.leg = 'Retorno'
                    THEN CONVERT(TINYINT, route.locked_road)
            END)) AS return_locked_road
        FROM dbo.fn_calculate_route_costs(e.origin_node, e.destination_node) AS route
    ) AS costs
    WHERE e.deleted_at IS NULL
    ORDER BY origin.city_name, destination.city_name;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_edge_get
    @origin_node INT,
    @destination_node INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.edges
        WHERE origin_node = @origin_node
          AND destination_node = @destination_node
          AND deleted_at IS NULL
    )
        THROW 54014, N'No se encontró el tramo activo indicado.', 1;

    SELECT
        e.origin_node,
        origin.city_name AS origin_city,
        e.destination_node,
        destination.city_name AS destination_city,
        e.range_km,
        e.time_lapse,
        e.gas_cost,
        e.cash_cost,
        e.gas_cost + e.cash_cost AS total_cost,
        e.locked_road,
        e.google_json,
        route.leg,
        route.route_found,
        route.range_km AS leg_range_km,
        route.time_lapse AS leg_time_lapse,
        route.gas_cost AS leg_gas_cost,
        route.cash_cost AS leg_cash_cost,
        route.total_cost AS leg_total_cost,
        route.locked_road AS leg_locked_road
    FROM dbo.edges AS e
    INNER JOIN dbo.nodes AS origin
        ON origin.id = e.origin_node
       AND origin.deleted_at IS NULL
    INNER JOIN dbo.nodes AS destination
        ON destination.id = e.destination_node
       AND destination.deleted_at IS NULL
    CROSS APPLY dbo.fn_calculate_route_costs(e.origin_node, e.destination_node) AS route
    WHERE e.origin_node = @origin_node
      AND e.destination_node = @destination_node
      AND e.deleted_at IS NULL
    ORDER BY CASE route.leg WHEN 'Ida' THEN 1 ELSE 2 END;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_edge_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        COUNT_BIG(*) AS total_edges,
        COALESCE(SUM(e.range_km), 0) AS total_network_km,
        COUNT_BIG(CASE WHEN e.locked_road = 1 THEN 1 END) AS locked_edges,
        COALESCE(AVG(e.gas_cost), 0) AS average_fuel_cost_per_edge
    FROM dbo.edges AS e
    INNER JOIN dbo.nodes AS origin
        ON origin.id = e.origin_node
       AND origin.deleted_at IS NULL
    INNER JOIN dbo.nodes AS destination
        ON destination.id = e.destination_node
       AND destination.deleted_at IS NULL
    WHERE e.deleted_at IS NULL;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_edge_list_active_alerts
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        e.origin_node,
        origin.city_name AS origin_city,
        e.destination_node,
        destination.city_name AS destination_city,
        'Bloqueo/Restricción' AS alert_type,
        CAST(NULL AS VARCHAR(200)) AS description,
        e.locked_road,
        e.updated_at AS last_updated_at
    FROM dbo.edges AS e
    INNER JOIN dbo.nodes AS origin
        ON origin.id = e.origin_node
       AND origin.deleted_at IS NULL
    INNER JOIN dbo.nodes AS destination
        ON destination.id = e.destination_node
       AND destination.deleted_at IS NULL
    WHERE e.deleted_at IS NULL
      AND e.locked_road = 1
    ORDER BY e.updated_at DESC, origin.city_name, destination.city_name;
END
GO


-- =========================================================
-- 5.3 RUTAS: PROCEDIMIENTOS DE ESCRITURA
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_edge_create
    @origin_node INT,
    @destination_node INT,
    @range_km DECIMAL(12, 2),
    @time_lapse TIME,
    @gas_cost DECIMAL(12, 2),
    @cash_cost DECIMAL(12, 2),
    @locked_road BIT = 0,
    @google_json NVARCHAR(MAX) = N'{}'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @origin_node IS NULL
       OR @destination_node IS NULL
       OR @origin_node = @destination_node
       OR @range_km IS NULL OR @range_km < 0
       OR @time_lapse IS NULL
       OR @gas_cost IS NULL OR @gas_cost < 0
       OR @cash_cost IS NULL OR @cash_cost < 0
       OR @locked_road IS NULL
    BEGIN
        ;THROW 54015, N'Los nodos deben ser distintos y los costos/distancia válidos.', 1;
    END;

    SET @google_json = COALESCE(@google_json, N'{}');

    IF ISJSON(@google_json) <> 1
        THROW 54016, N'google_json debe contener JSON válido.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.nodes
            WHERE id = @origin_node
              AND deleted_at IS NULL
        )
            THROW 54017, N'El nodo de origen no existe o está inactivo.', 1;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.nodes
            WHERE id = @destination_node
              AND deleted_at IS NULL
        )
            THROW 54018, N'El nodo de destino no existe o está inactivo.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.edges WITH (UPDLOCK, HOLDLOCK)
            WHERE origin_node = @origin_node
              AND destination_node = @destination_node
              AND deleted_at IS NULL
        )
            THROW 54019, N'El tramo ya está registrado.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.edges WITH (UPDLOCK, HOLDLOCK)
            WHERE origin_node = @origin_node
              AND destination_node = @destination_node
        )
        BEGIN
            UPDATE dbo.edges
            SET range_km = @range_km,
                time_lapse = @time_lapse,
                gas_cost = @gas_cost,
                cash_cost = @cash_cost,
                locked_road = @locked_road,
                google_json = @google_json,
                deleted_at = NULL
            WHERE origin_node = @origin_node
              AND destination_node = @destination_node;
        END
        ELSE
        BEGIN
            INSERT INTO dbo.edges
            (
                origin_node, destination_node, range_km,
                time_lapse, gas_cost, cash_cost, locked_road, google_json
            )
            VALUES
            (
                @origin_node, @destination_node, @range_km,
                @time_lapse, @gas_cost, @cash_cost, @locked_road, @google_json
            );
        END;

        COMMIT TRANSACTION;

        SELECT @origin_node AS origin_node,
               @destination_node AS destination_node;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_edge_update
    @old_origin_node INT,
    @old_destination_node INT,
    @origin_node INT,
    @destination_node INT,
    @range_km DECIMAL(12, 2),
    @time_lapse TIME,
    @gas_cost DECIMAL(12, 2),
    @cash_cost DECIMAL(12, 2),
    @locked_road BIT,
    @google_json NVARCHAR(MAX) = N'{}'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @origin_node IS NULL
       OR @destination_node IS NULL
       OR @origin_node = @destination_node
       OR @range_km IS NULL OR @range_km < 0
       OR @time_lapse IS NULL
       OR @gas_cost IS NULL OR @gas_cost < 0
       OR @cash_cost IS NULL OR @cash_cost < 0
       OR @locked_road IS NULL
    BEGIN
        ;THROW 54020, N'Los nodos deben ser distintos y los costos/distancia válidos.', 1;
    END;

    SET @google_json = COALESCE(@google_json, N'{}');

    IF ISJSON(@google_json) <> 1
        THROW 54021, N'google_json debe contener JSON válido.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.edges WITH (UPDLOCK, HOLDLOCK)
            WHERE origin_node = @old_origin_node
              AND destination_node = @old_destination_node
              AND deleted_at IS NULL
        )
            THROW 54022, N'No se encontró el tramo activo que se quiere actualizar.', 1;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.nodes
            WHERE id = @origin_node
              AND deleted_at IS NULL
        )
            THROW 54023, N'El nuevo nodo de origen no existe o está inactivo.', 1;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.nodes
            WHERE id = @destination_node
              AND deleted_at IS NULL
        )
            THROW 54024, N'El nuevo nodo de destino no existe o está inactivo.', 1;

        IF (@origin_node <> @old_origin_node
            OR @destination_node <> @old_destination_node)
           AND EXISTS
           (
               SELECT 1
               FROM dbo.edges WITH (UPDLOCK, HOLDLOCK)
               WHERE origin_node = @origin_node
                 AND destination_node = @destination_node
           )
            THROW 54025, N'Ya existe un tramo con los nodos de origen y destino indicados.', 1;

        UPDATE dbo.edges
        SET origin_node = @origin_node,
            destination_node = @destination_node,
            range_km = @range_km,
            time_lapse = @time_lapse,
            gas_cost = @gas_cost,
            cash_cost = @cash_cost,
            locked_road = @locked_road,
            google_json = @google_json
        WHERE origin_node = @old_origin_node
          AND destination_node = @old_destination_node
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @origin_node AS origin_node,
               @destination_node AS destination_node;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_edge_delete
    @origin_node INT,
    @destination_node INT
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE dbo.edges
    SET deleted_at = GETUTCDATE()
    WHERE origin_node = @origin_node
      AND destination_node = @destination_node
      AND deleted_at IS NULL;

    IF @@ROWCOUNT = 0
        THROW 54026, N'No se encontró el tramo activo indicado.', 1;

    SELECT @origin_node AS origin_node,
           @destination_node AS destination_node,
           N'Tramo dado de baja.' AS result;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_edge_toggle_locked
    @origin_node INT,
    @destination_node INT,
    @locked_road BIT
AS
BEGIN
    SET NOCOUNT ON;

    IF @locked_road IS NULL
        THROW 54027, N'El valor de locked_road debe ser 0 o 1.', 1;

    UPDATE dbo.edges
    SET locked_road = @locked_road
    WHERE origin_node = @origin_node
      AND destination_node = @destination_node
      AND deleted_at IS NULL;

    IF @@ROWCOUNT = 0
        THROW 54028, N'No se encontró el tramo activo indicado.', 1;

    SELECT @origin_node AS origin_node,
           @destination_node AS destination_node,
           @locked_road AS locked_road;
END
GO


-- =========================================================
-- 5.3 RUTAS: CÁLCULO ÓPTIMO
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_route_calculate_optimal
    @origin_node INT,
    @destination_node INT,
    @weight_grams INT
AS
BEGIN
    SET NOCOUNT ON;

    IF @origin_node IS NULL
       OR @destination_node IS NULL
       OR @origin_node = @destination_node
        THROW 54029, N'Origen y destino deben ser distintos.', 1;

    IF @weight_grams IS NULL OR @weight_grams < 1 OR @weight_grams > 30000
        THROW 54030, N'El peso debe estar entre 1 y 30000 gramos.', 1;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.nodes
        WHERE id = @origin_node
          AND listed = 1
          AND deleted_at IS NULL
    )
        THROW 54031, N'El origen no existe o no está habilitado para envíos.', 1;

    IF NOT EXISTS
    (
        SELECT 1 FROM dbo.nodes
        WHERE id = @destination_node
          AND listed = 1
          AND deleted_at IS NULL
    )
        THROW 54032, N'El destino no existe o no está habilitado para envíos.', 1;

    DECLARE @distances TABLE
    (
        node_id INT NOT NULL PRIMARY KEY,
        total_cost DECIMAL(28, 2) NULL,
        previous_node INT NULL,
        visited BIT NOT NULL DEFAULT 0
    );

    INSERT INTO @distances (node_id)
    SELECT id
    FROM dbo.nodes
    WHERE deleted_at IS NULL;

    UPDATE @distances
    SET total_cost = 0
    WHERE node_id = @origin_node;

    DECLARE @current_node INT;
    DECLARE @current_cost DECIMAL(28, 2);

    WHILE 1 = 1
    BEGIN
        SET @current_node = NULL;
        SET @current_cost = NULL;

        SELECT TOP (1)
            @current_node = node_id,
            @current_cost = total_cost
        FROM @distances
        WHERE visited = 0
          AND total_cost IS NOT NULL
        ORDER BY total_cost, node_id;

        IF @current_node IS NULL
            BREAK;

        UPDATE @distances
        SET visited = 1
        WHERE node_id = @current_node;

        IF @current_node = @destination_node
            BREAK;

        UPDATE target_node
        SET total_cost = @current_cost + edge.gas_cost + edge.cash_cost,
            previous_node = @current_node
        FROM @distances AS target_node
        INNER JOIN dbo.edges AS edge
            ON edge.destination_node = target_node.node_id
        WHERE edge.origin_node = @current_node
          AND edge.deleted_at IS NULL
          AND edge.gas_cost + edge.cash_cost >= 0
          AND target_node.visited = 0
          AND
          (
              target_node.total_cost IS NULL
              OR target_node.total_cost
                    > @current_cost + edge.gas_cost + edge.cash_cost
          );
    END;

    IF NOT EXISTS
    (
        SELECT 1
        FROM @distances
        WHERE node_id = @destination_node
          AND total_cost IS NOT NULL
    )
        THROW 54033, N'No existe una ruta entre el origen y el destino.', 1;

    DECLARE @reverse_path TABLE
    (
        reverse_step INT IDENTITY(1,1) NOT NULL,
        origin_node INT NOT NULL,
        destination_node INT NOT NULL
    );

    DECLARE @walk_node INT = @destination_node;
    DECLARE @previous_node INT;
    DECLARE @segment_count INT;

    WHILE @walk_node <> @origin_node
    BEGIN
        SET @previous_node = NULL;

        SELECT @previous_node = previous_node
        FROM @distances
        WHERE node_id = @walk_node;

        IF @previous_node IS NULL
            THROW 54034, N'No se pudo reconstruir la ruta calculada.', 1;

        INSERT INTO @reverse_path (origin_node, destination_node)
        VALUES (@previous_node, @walk_node);

        SET @walk_node = @previous_node;
    END;

    SELECT @segment_count = COUNT(*)
    FROM @reverse_path;

    DECLARE @route TABLE
    (
        step INT NOT NULL PRIMARY KEY,
        origin_node INT NOT NULL,
        destination_node INT NOT NULL,
        range_km DECIMAL(12, 2) NOT NULL,
        time_lapse TIME NOT NULL,
        gas_cost DECIMAL(12, 2) NOT NULL,
        cash_cost DECIMAL(12, 2) NOT NULL,
        locked_road BIT NULL
    );

    INSERT INTO @route
    (
        step, origin_node, destination_node,
        range_km, time_lapse, gas_cost, cash_cost, locked_road
    )
    SELECT
        @segment_count - rp.reverse_step + 1,
        rp.origin_node,
        rp.destination_node,
        edge.range_km,
        edge.time_lapse,
        edge.gas_cost,
        edge.cash_cost,
        edge.locked_road
    FROM @reverse_path AS rp
    INNER JOIN dbo.edges AS edge
        ON edge.origin_node = rp.origin_node
       AND edge.destination_node = rp.destination_node
       AND edge.deleted_at IS NULL;

    DECLARE @total_distance DECIMAL(28, 2);
    DECLARE @total_seconds BIGINT;
    DECLARE @total_gas DECIMAL(28, 2);
    DECLARE @total_cash DECIMAL(28, 2);
    DECLARE @total_cost DECIMAL(28, 2);
    DECLARE @weight_factor DECIMAL(4, 2);
    DECLARE @has_locked_road BIT;

    SELECT
        @total_distance = COALESCE(SUM(range_km), 0),
        @total_seconds = COALESCE(
            SUM(CONVERT(BIGINT,
                DATEDIFF(SECOND, CONVERT(TIME, '00:00:00'), time_lapse))),
            0
        ),
        @total_gas = COALESCE(SUM(gas_cost), 0),
        @total_cash = COALESCE(SUM(cash_cost), 0),
        @has_locked_road = CONVERT(BIT,
            MAX(CASE WHEN locked_road = 1 THEN 1 ELSE 0 END))
    FROM @route;

    SET @total_cost = @total_gas + @total_cash;
    SET @weight_factor =
        CASE
            WHEN @weight_grams <= 1000 THEN 0.85
            WHEN @weight_grams <= 5000 THEN 1.00
            WHEN @weight_grams <= 10000 THEN 1.30
            ELSE 1.60
        END;

    -- Result set 1: summary for the route result cards.
    SELECT
        @origin_node AS origin_node,
        @destination_node AS destination_node,
        @weight_grams AS weight_grams,
        @weight_factor AS weight_factor,
        @total_distance AS total_distance_km,
        @total_seconds AS total_travel_seconds,
        CONVERT(DECIMAL(12, 2), @total_gas) AS gas_cost,
        CONVERT(DECIMAL(12, 2), @total_cash) AS other_costs,
        CONVERT(DECIMAL(12, 2), @total_cost) AS total_cost,
        CONVERT(DECIMAL(12, 2), ROUND(@total_gas * @weight_factor, 2))
            AS adjusted_gas_cost,
        CONVERT(DECIMAL(12, 2), ROUND(@total_cash * @weight_factor, 2))
            AS adjusted_other_costs,
        CONVERT(DECIMAL(12, 2), ROUND(@total_cost * @weight_factor, 2))
            AS adjusted_total_cost,
        CONVERT(DECIMAL(12, 2), ROUND(@total_gas * @weight_factor / 7.44, 2))
            AS estimated_liters,
        @has_locked_road AS has_locked_road;

    -- Result set 2: ordered waypoints/segments for the table and chart.
    SELECT
        route.step,
        route.origin_node,
        origin.city_name AS origin_city,
        route.destination_node,
        destination.city_name AS destination_city,
        route.range_km,
        route.time_lapse,
        route.gas_cost,
        route.cash_cost AS other_costs,
        route.gas_cost + route.cash_cost AS total_cost,
        route.locked_road,
        CASE WHEN route.locked_road = 1
             THEN 'Bloqueada/Restringida'
             ELSE 'Transitable'
        END AS road_status,
        CONVERT(DECIMAL(12, 2), ROUND(route.gas_cost * @weight_factor, 2))
            AS adjusted_gas_cost,
        CONVERT(DECIMAL(12, 2), ROUND(route.cash_cost * @weight_factor, 2))
            AS adjusted_other_costs
    FROM @route AS route
    INNER JOIN dbo.nodes AS origin
        ON origin.id = route.origin_node
    INNER JOIN dbo.nodes AS destination
        ON destination.id = route.destination_node
    ORDER BY route.step;
END
GO


-- =========================================================
-- 5.4 MAPA
-- Devuelve tres result sets: nodos, aristas y alertas por bloqueo.
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_map_get_graph_data
AS
BEGIN
    SET NOCOUNT ON;

    -- Result set 1: nodos activos, habilitados o no.
    SELECT
        id,
        city_name,
        state,
        latitude,
        longitude,
        listed
    FROM dbo.nodes
    WHERE deleted_at IS NULL
    ORDER BY id;

    -- Result set 2: aristas activas cuyos dos nodos siguen activos.
    SELECT
        e.origin_node,
        e.destination_node,
        origin.city_name AS origin_city,
        destination.city_name AS destination_city,
        e.range_km,
        e.time_lapse,
        e.gas_cost,
        e.cash_cost,
        e.gas_cost + e.cash_cost AS total_cost,
        e.locked_road,
        e.google_json
    FROM dbo.edges AS e
    INNER JOIN dbo.nodes AS origin
        ON origin.id = e.origin_node
       AND origin.deleted_at IS NULL
    INNER JOIN dbo.nodes AS destination
        ON destination.id = e.destination_node
       AND destination.deleted_at IS NULL
    WHERE e.deleted_at IS NULL
    ORDER BY e.origin_node, e.destination_node;

    -- Result set 3: el esquema solo permite identificar tramos bloqueados.
    EXEC dbo.sp_edge_list_active_alerts;
END
GO


-- =========================================================
-- 6.1 ESTADOS DE SERVICIO: CONSULTA, KPI Y FLUJO
-- Estados fijos: 1 Pendiente, 2 Asignado, 3 En tránsito,
-- 4 Entregado, 5 Cancelado.
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_service_status_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        id AS status_id,
        description AS status_name,
        CONVERT(BIT, CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS is_active,
        created_at,
        updated_at
    FROM dbo.service_status
    ORDER BY id;
END
GO


-- CREATE OR ALTER PROCEDURE dbo.sp_service_status_get_kpis
-- AS
-- BEGIN
--     SET NOCOUNT ON;

--     DECLARE @total_statuses BIGINT;
--     DECLARE @active_statuses BIGINT;
--     DECLARE @operational_service_count BIGINT;

--     SELECT
--         @total_statuses = COUNT_BIG(*),
--         @active_statuses = COUNT_BIG(
--             CASE WHEN deleted_at IS NULL THEN 1 END
--         )
--     FROM dbo.service_status;

--     DECLARE @operational_statuses TABLE
--     (
--         status_id INT NOT NULL PRIMARY KEY,
--         status_name VARCHAR(100) NULL,
--         service_count BIGINT NOT NULL
--     );

--     INSERT INTO @operational_statuses
--         (status_id, status_name, service_count)
--     SELECT
--         ss.id,
--         ss.description,
--         COALESCE(dbo.fn_get_services_count_by_status(ss.id), 0)
--     FROM dbo.service_status AS ss
--     WHERE ss.deleted_at IS NULL
--       AND ss.id IN (1, 2, 3);

--     SELECT @operational_service_count = COALESCE(SUM(service_count), 0)
--     FROM @operational_statuses;

--     SELECT
--         @total_statuses AS total_statuses,
--         @active_statuses AS active_statuses,
--         top_status.status_id AS highest_volume_status_id,
--         top_status.status_name AS highest_volume_status,
--         COALESCE(top_status.service_count, 0) AS highest_volume_services,
--         CONVERT(DECIMAL(7, 2),
--             CASE
--                 WHEN @operational_service_count = 0 THEN 0
--                 ELSE top_status.service_count * 100.0
--                      / @operational_service_count
--             END
--         ) AS highest_volume_percentage
--     FROM (VALUES (1)) AS one_row(dummy)
--     OUTER APPLY
--     (
--         SELECT TOP (1)
--             status_id,
--             status_name,
--             service_count
--         FROM @operational_statuses
--         WHERE service_count > 0
--         ORDER BY service_count DESC, status_id
--     ) AS top_status;
-- END
-- GO

CREATE OR ALTER PROCEDURE dbo.sp_service_status_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @total_statuses BIGINT;
    DECLARE @active_statuses BIGINT;
    DECLARE @operational_service_count BIGINT;

    SELECT
        @total_statuses = COUNT_BIG(*),
        @active_statuses = COUNT_BIG(
            CASE WHEN deleted_at IS NULL THEN 1 END
        )
    FROM dbo.service_status;

    DECLARE @operational_statuses TABLE
    (
        status_id INT NOT NULL PRIMARY KEY,
        status_name VARCHAR(100) NULL,
        service_count BIGINT NOT NULL
    );

    INSERT INTO @operational_statuses
        (status_id, status_name, service_count)
    SELECT
        ss.id,
        ss.description,
        COALESCE(
            dbo.fn_get_services_count_by_status(ss.id, NULL, NULL),
            0
        )
    FROM dbo.service_status AS ss
    WHERE ss.deleted_at IS NULL
      AND ss.id IN (1, 2, 3);

    SELECT @operational_service_count = COALESCE(SUM(service_count), 0)
    FROM @operational_statuses;

    SELECT
        @total_statuses AS total_statuses,
        @active_statuses AS active_statuses,
        top_status.status_id AS highest_volume_status_id,
        top_status.status_name AS highest_volume_status,
        COALESCE(top_status.service_count, 0) AS highest_volume_services,
        CONVERT(DECIMAL(7, 2),
            CASE
                WHEN @operational_service_count = 0 THEN 0
                ELSE top_status.service_count * 100.0
                     / @operational_service_count
            END
        ) AS highest_volume_percentage
    FROM (VALUES (1)) AS one_row(dummy)
    OUTER APPLY
    (
        SELECT TOP (1)
            status_id,
            status_name,
            service_count
        FROM @operational_statuses
        WHERE service_count > 0
        ORDER BY service_count DESC, status_id
    ) AS top_status;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_service_status_get_flow
AS
BEGIN
    SET NOCOUNT ON;

    -- Result set 1: estados y orden fijado por sus IDs.
    SELECT
        id AS status_id,
        description AS status_name,
        id AS sequence_order,
        CONVERT(BIT, CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS is_active
    FROM dbo.service_status
    ORDER BY id;

    -- Result set 2: transiciones que permite actualmente
    -- dbo.sp_cargo_service_change_status.
    DECLARE @allowed_transitions TABLE
    (
        from_status_id INT NOT NULL,
        to_status_id INT NOT NULL,
        requires_driver BIT NOT NULL,
        requires_no_payments BIT NOT NULL,
        is_cancellation BIT NOT NULL,
        business_condition VARCHAR(100) NOT NULL
    );

    INSERT INTO @allowed_transitions
    (
        from_status_id, to_status_id, requires_driver,
        requires_no_payments, is_cancellation, business_condition
    )
    VALUES
        (1, 2, 1, 0, 0, 'Requiere conductor asignado'),
        (2, 3, 1, 0, 0, 'Requiere conductor asignado'),
        (3, 4, 1, 0, 0, 'Requiere conductor asignado'),
        (1, 5, 0, 1, 1, 'No debe tener pagos registrados'),
        (2, 5, 0, 1, 1, 'No debe tener pagos registrados'),
        (3, 5, 0, 1, 1, 'No debe tener pagos registrados');

    SELECT
        transition.from_status_id,
        source_status.description AS from_status,
        transition.to_status_id,
        target_status.description AS to_status,
        transition.requires_driver,
        transition.requires_no_payments,
        transition.is_cancellation,
        transition.business_condition
    FROM @allowed_transitions AS transition
    INNER JOIN dbo.service_status AS source_status
        ON source_status.id = transition.from_status_id
       AND source_status.deleted_at IS NULL
    INNER JOIN dbo.service_status AS target_status
        ON target_status.id = transition.to_status_id
       AND target_status.deleted_at IS NULL
    ORDER BY transition.from_status_id, transition.to_status_id;
END
GO


-- =========================================================
-- 6.2 MÉTODOS DE PAGO: LISTADO Y EDICIÓN POR NOMBRE
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_payment_method_list
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        id AS payment_method_id,
        method_name,
        CONVERT(BIT, CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS is_active,
        created_at,
        updated_at
    FROM dbo.payment_method
    ORDER BY id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_method_create
    @method_name VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @method_name = LTRIM(RTRIM(@method_name));

    IF NULLIF(@method_name, '') IS NULL
        THROW 54101, N'El nombre del método de pago es obligatorio.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.payment_method WITH (UPDLOCK, HOLDLOCK)
            WHERE method_name = @method_name
              AND deleted_at IS NULL
        )
            THROW 54102, N'Ya existe un método de pago activo con ese nombre.', 1;

        INSERT INTO dbo.payment_method (method_name)
        VALUES (@method_name);

        DECLARE @payment_method_id INT =
            CONVERT(INT, SCOPE_IDENTITY());

        COMMIT TRANSACTION;

        SELECT @payment_method_id AS payment_method_id,
               @method_name AS method_name;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_method_update
    @payment_method_id INT,
    @method_name VARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @method_name = LTRIM(RTRIM(@method_name));

    IF NULLIF(@method_name, '') IS NULL
        THROW 54103, N'El nombre del método de pago es obligatorio.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS
        (
            SELECT 1
            FROM dbo.payment_method WITH (UPDLOCK, HOLDLOCK)
            WHERE id = @payment_method_id
              AND deleted_at IS NULL
        )
            THROW 54104, N'No se encontró el método de pago activo.', 1;

        IF EXISTS
        (
            SELECT 1
            FROM dbo.payment_method WITH (UPDLOCK, HOLDLOCK)
            WHERE method_name = @method_name
              AND deleted_at IS NULL
              AND id <> @payment_method_id
        )
            THROW 54105, N'Ya existe otro método activo con ese nombre.', 1;

        UPDATE dbo.payment_method
        SET method_name = @method_name
        WHERE id = @payment_method_id
          AND deleted_at IS NULL;

        COMMIT TRANSACTION;

        SELECT @payment_method_id AS payment_method_id,
               @method_name AS method_name;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_method_get_by_id
    @payment_method_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.payment_method
        WHERE id = @payment_method_id
    )
        THROW 54106, N'No se encontró el método de pago indicado.', 1;

    SELECT
        id AS payment_method_id,
        method_name,
        CONVERT(BIT, CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END) AS is_active,
        created_at,
        updated_at
    FROM dbo.payment_method
    WHERE id = @payment_method_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_payment_method_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME = GETUTCDATE();
    DECLARE @month_start DATETIME =
        CONVERT(DATETIME, DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    DECLARE @next_month_start DATETIME =
        DATEADD(MONTH, 1, @month_start);

    ;WITH ActiveMethods AS
    (
        SELECT id, method_name
        FROM dbo.payment_method
        WHERE deleted_at IS NULL
    ),
    MonthlyCollections AS
    (
        SELECT
            receipt.payment_method,
            SUM(receipt.amount) AS collected_amount,
            COUNT_BIG(*) AS receipt_count
        FROM dbo.payment_receipt AS receipt
        INNER JOIN ActiveMethods AS method
            ON method.id = receipt.payment_method
        WHERE receipt.deleted_at IS NULL
          AND receipt.date_time >= @month_start
          AND receipt.date_time < @next_month_start
        GROUP BY receipt.payment_method
    ),
    MonthlyTotal AS
    (
        SELECT COALESCE(SUM(collected_amount), 0) AS total_amount
        FROM MonthlyCollections
    )
    SELECT
        (SELECT COUNT_BIG(*) FROM ActiveMethods) AS active_methods,
        -- IDs semilla: QR (2), Transferencia (3), Tigo Money (4), POS (5).
        (
            SELECT COUNT_BIG(*)
            FROM ActiveMethods
            WHERE id IN (2, 3, 4, 5)
        ) AS active_digital_methods,
        top_method.payment_method_id AS most_used_method_id,
        top_method.method_name AS most_used_method,
        COALESCE(top_method.collected_amount, 0) AS most_used_method_amount,
        CONVERT(DECIMAL(7, 2),
            CASE
                WHEN total.total_amount = 0 THEN 0
                ELSE COALESCE(top_method.collected_amount, 0) * 100.0
                     / total.total_amount
            END
        ) AS most_used_method_percentage,
        total.total_amount AS total_collected_this_month
    FROM (VALUES (1)) AS one_row(dummy)
    CROSS JOIN MonthlyTotal AS total
    OUTER APPLY
    (
        SELECT TOP (1)
            method.id AS payment_method_id,
            method.method_name,
            collection.collected_amount,
            collection.receipt_count
        FROM MonthlyCollections AS collection
        INNER JOIN ActiveMethods AS method
            ON method.id = collection.payment_method
        WHERE collection.collected_amount > 0
        ORDER BY
            collection.collected_amount DESC,
            collection.receipt_count DESC,
            method.id
    ) AS top_method;
END
GO


-- =========================================================
-- 7.1 PROCEDIMIENTOS DE AUDITORÍA
-- =========================================================

CREATE OR ALTER PROCEDURE dbo.sp_audit_log_record_event
    @event_type VARCHAR(20),
    @action_name VARCHAR(200),
    @table_name VARCHAR(50) = NULL,
    @operation VARCHAR(10) = NULL,
    @row_id VARCHAR(100) = NULL,
    @result_status VARCHAR(20) = 'OK',
    @is_critical BIT = 0,
    @actor_name VARCHAR(200) = NULL,
    @actor_id INT = NULL,
    @ip_address VARCHAR(45) = NULL,
    @context_json NVARCHAR(MAX) = NULL,
    @trigger_chain VARCHAR(300) = NULL,
    @old_values NVARCHAR(MAX) = NULL,
    @new_values NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF NULLIF(LTRIM(RTRIM(@event_type)), '') IS NULL
        THROW 57001, N'El tipo de evento es obligatorio.', 1;

    SET @actor_name = COALESCE(
        NULLIF(LTRIM(RTRIM(@actor_name)), ''),
        CONVERT(VARCHAR(200),
            NULLIF(SESSION_CONTEXT(N'actor_name'), N'')),
        'system_sp'
    );

    SET @actor_id = COALESCE(
        @actor_id,
        TRY_CONVERT(INT, SESSION_CONTEXT(N'actor_id'))
    );

    SET @ip_address = COALESCE(
        NULLIF(LTRIM(RTRIM(@ip_address)), ''),
        CONVERT(VARCHAR(45),
            NULLIF(SESSION_CONTEXT(N'ip_address'), N''))
    );

    SET @context_json = COALESCE(@context_json, N'{}');

    IF ISJSON(@context_json) <> 1
        THROW 57002, N'context_json debe contener JSON válido.', 1;

    INSERT INTO dbo.audit_log
    (
        event_type, action_name, table_name, operation, row_id,
        actor_name, actor_id, ip_address, result_status, is_critical,
        context_json, trigger_chain, old_values, new_values
    )
    VALUES
    (
        @event_type, @action_name,
        @table_name, @operation, @row_id,
        @actor_name, @actor_id, @ip_address,
        @result_status, @is_critical,
        @context_json, @trigger_chain,
        @old_values, @new_values
    );

    SELECT
        CONVERT(INT, SCOPE_IDENTITY()) AS audit_log_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_audit_log_list
    @from_date DATETIME2 = NULL,
    @to_date DATETIME2 = NULL,
    @event_type VARCHAR(20) = NULL,
    @actor_name VARCHAR(200) = NULL,
    @page_number INT = 1,
    @page_size INT = 20
AS
BEGIN
    SET NOCOUNT ON;

    IF @page_number IS NULL OR @page_number < 1
        THROW 57003, N'page_number debe ser mayor o igual a 1.', 1;

    IF @page_size IS NULL OR @page_size < 1 OR @page_size > 500
        THROW 57004, N'page_size debe estar entre 1 y 500.', 1;

    ;WITH filtered_events AS
    (
        SELECT *
        FROM dbo.audit_log AS al
        WHERE (@from_date IS NULL OR al.changed_at >= @from_date)
          AND (@to_date IS NULL OR al.changed_at < DATEADD(DAY, 1, @to_date))
          AND (
              NULLIF(LTRIM(RTRIM(@event_type)), '') IS NULL
              OR @event_type = 'ALL'
              OR al.event_type = @event_type
          )
          AND (
              NULLIF(LTRIM(RTRIM(@actor_name)), '') IS NULL
              OR al.actor_name = @actor_name
          )
    )
    SELECT COUNT_BIG(*) AS total_records
    FROM filtered_events;

    ;WITH filtered_events AS
    (
        SELECT *
        FROM dbo.audit_log AS al
        WHERE (@from_date IS NULL OR al.changed_at >= @from_date)
          AND (@to_date IS NULL OR al.changed_at < DATEADD(DAY, 1, @to_date))
          AND (
              NULLIF(LTRIM(RTRIM(@event_type)), '') IS NULL
              OR @event_type = 'ALL'
              OR al.event_type = @event_type
          )
          AND (
              NULLIF(LTRIM(RTRIM(@actor_name)), '') IS NULL
              OR al.actor_name = @actor_name
          )
    )
    SELECT
        id,
        changed_at,
        event_type,
        action_name,
        operation,
        table_name,
        row_id,
        actor_name,
        actor_id,
        ip_address,
        result_status,
        is_critical,
        trigger_chain
    FROM filtered_events
    ORDER BY changed_at DESC, id DESC
    OFFSET (@page_number - 1) * @page_size ROWS
    FETCH NEXT @page_size ROWS ONLY;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_audit_log_get_by_id
    @audit_log_id INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.audit_log
        WHERE id = @audit_log_id
    )
        THROW 57005, N'No se encontró el evento de auditoría indicado.', 1;

    SELECT
        id,
        changed_at,
        event_type,
        action_name,
        operation,
        table_name,
        row_id,
        actor_name,
        actor_id,
        ip_address,
        result_status,
        is_critical,
        context_json,
        trigger_chain,
        old_values,
        new_values
    FROM dbo.audit_log
    WHERE id = @audit_log_id;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_audit_log_export_data
    @from_date DATETIME2 = NULL,
    @to_date DATETIME2 = NULL,
    @event_type VARCHAR(20) = NULL,
    @actor_name VARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        id,
        changed_at,
        event_type,
        action_name,
        operation,
        table_name,
        row_id,
        actor_name,
        actor_id,
        ip_address,
        result_status,
        is_critical,
        context_json,
        trigger_chain,
        old_values,
        new_values
    FROM dbo.audit_log AS al
    WHERE (@from_date IS NULL OR al.changed_at >= @from_date)
      AND (@to_date IS NULL OR al.changed_at < DATEADD(DAY, 1, @to_date))
      AND (
          NULLIF(LTRIM(RTRIM(@event_type)), '') IS NULL
          OR @event_type = 'ALL'
          OR al.event_type = @event_type
      )
      AND (
          NULLIF(LTRIM(RTRIM(@actor_name)), '') IS NULL
          OR al.actor_name = @actor_name
      )
    ORDER BY al.changed_at DESC, al.id DESC;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_audit_log_get_users
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH actors AS
    (
        SELECT DISTINCT
            actor_name,
            actor_id
        FROM dbo.audit_log
        WHERE NULLIF(actor_name, '') IS NOT NULL
    ),
    users AS
    (
        SELECT
            username AS actor_name,
            id AS actor_id,
            CONVERT(BIT, is_active) AS is_active
        FROM dbo.users
    )
    SELECT
        COALESCE(u.actor_name, a.actor_name) AS actor_name,
        COALESCE(u.actor_id, a.actor_id) AS actor_id,
        COALESCE(u.is_active, 0) AS is_active,
        COUNT_BIG(al.id) AS event_count
    FROM users AS u
    FULL OUTER JOIN actors AS a
        ON a.actor_name = u.actor_name
       AND a.actor_id = u.actor_id
    LEFT JOIN dbo.audit_log AS al
        ON al.actor_name = COALESCE(u.actor_name, a.actor_name)
    GROUP BY
        COALESCE(u.actor_name, a.actor_name),
        COALESCE(u.actor_id, a.actor_id),
        COALESCE(u.is_active, 0)
    ORDER BY event_count DESC, actor_name;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_audit_log_get_kpis
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @now DATETIME2 = SYSUTCDATETIME();
    DECLARE @today_start DATETIME2 =
        CONVERT(DATETIME2, CONVERT(DATE, @now));
    DECLARE @yesterday_start DATETIME2 =
        DATEADD(DAY, -1, @today_start);

    DECLARE @events_today BIGINT;
    DECLARE @events_yesterday BIGINT;
    DECLARE @critical_events BIGINT;
    DECLARE @trigger_events BIGINT;
    DECLARE @active_sessions BIGINT;

    SELECT @events_today = COUNT_BIG(*)
    FROM dbo.audit_log
    WHERE changed_at >= @today_start
      AND changed_at < DATEADD(DAY, 1, @today_start);

    SELECT @events_yesterday = COUNT_BIG(*)
    FROM dbo.audit_log
    WHERE changed_at >= @yesterday_start
      AND changed_at < @today_start;

    SELECT @critical_events = COUNT_BIG(*)
    FROM dbo.audit_log
    WHERE is_critical = 1
      AND changed_at >= @today_start;

    SELECT @trigger_events = COUNT_BIG(*)
    FROM dbo.audit_log
    WHERE event_type = 'TRIGGER'
      AND changed_at >= @today_start;

    SELECT @active_sessions = COUNT_BIG(*)
    FROM dbo.django_session
    WHERE expire_date >= @now;

    SELECT
        @events_today AS events_today,
        @events_yesterday AS events_yesterday,
        CONVERT(DECIMAL(7, 2),
            CASE
                WHEN @events_yesterday = 0 THEN 0
                ELSE (@events_today - @events_yesterday) * 100.0
                     / @events_yesterday
            END
        ) AS percentage_vs_yesterday,
        @critical_events AS critical_events_today,
        @trigger_events AS trigger_events_today,
        @active_sessions AS active_sessions;

    SELECT
        event_type,
        COUNT_BIG(*) AS event_count
    FROM dbo.audit_log
    WHERE changed_at >= @today_start
      AND changed_at < DATEADD(DAY, 1, @today_start)
    GROUP BY event_type
    ORDER BY event_count DESC, event_type;
END
GO


CREATE OR ALTER PROCEDURE dbo.sp_audit_log_purge
    @before_date DATETIME2
AS
BEGIN
    SET NOCOUNT ON;

    IF @before_date IS NULL
        THROW 57006, N'Debe indicarse la fecha límite de purga.', 1;

    DELETE FROM dbo.audit_log
    WHERE changed_at < @before_date;

    SELECT @@ROWCOUNT AS purged_events;
END
GO





CREATE OR ALTER PROCEDURE dbo._sp_reset_nodes_edges
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON; -- any error automatically rolls back the whole tx

    BEGIN TRANSACTION;

    DELETE FROM edges;
    DELETE FROM nodes;

    -- =========================================
    -- NODES (120 rows)
    -- =========================================
    INSERT INTO nodes (id, city_name, state, latitude, longitude, listed)
    VALUES
    (1, 'La Paz', 'La Paz', -16.5, -68.1193, 1),
    (2, 'El Alto', 'La Paz', -16.5047, -68.1633, 1),
    (3, 'Santa Cruz de la Sierra', 'Santa Cruz', -17.7833, -63.1821, 1),
    (4, 'Cochabamba', 'Cochabamba', -17.3895, -66.1568, 1),
    (5, 'Sucre', 'Chuquisaca', -19.0333, -65.2627, 1),
    (6, 'Oruro', 'Oruro', -17.9833, -67.15, 1),
    (7, 'Potosí', 'Potosí', -19.5836, -65.7531, 1),
    (8, 'Tarija', 'Tarija', -21.5355, -64.7296, 1),
    (9, 'Trinidad', 'Beni', -14.8333, -64.9, 1),
    (10, 'Cobija', 'Pando', -11.0267, -68.7692, 1),
    (11, 'Quillacollo', 'Cochabamba', -17.3936, -66.2769, 1),
    (12, 'Sacaba', 'Cochabamba', -17.4058, -66.0397, 1),
    (13, 'Punata', 'Cochabamba', -17.5486, -65.8322, 1),
    (14, 'Villa Tunari', 'Cochabamba', -16.9667, -65.4167, 1),
    (15, 'Montero', 'Santa Cruz', -17.3333, -63.25, 1),
    (16, 'Warnes', 'Santa Cruz', -17.5142, -63.1667, 1),
    (17, 'La Guardia', 'Santa Cruz', -17.9167, -63.1833, 1),
    (18, 'Camiri', 'Santa Cruz', -20.05, -63.5167, 1),
    (19, 'Puerto Suárez', 'Santa Cruz', -18.95, -57.8, 1),
    (20, 'Yacuiba', 'Tarija', -22.0333, -63.6667, 1),
    (21, 'Bermejo', 'Tarija', -22.7333, -64.3333, 1),
    (22, 'Villamontes', 'Tarija', -21.25, -63.45, 1),
    (23, 'Villazón', 'Potosí', -22.0866, -65.5942, 1),
    (24, 'Tupiza', 'Potosí', -21.4444, -65.7167, 1),
    (25, 'Uyuni', 'Potosí', -20.46, -66.825, 1),
    (26, 'Riberalta', 'Beni', -10.9833, -66.1, 1),
    (27, 'Guayaramerín', 'Beni', -10.8333, -65.3667, 1),
    (28, 'San Borja', 'Beni', -14.8167, -66.8333, 1),
    (29, 'Rurrenabaque', 'Beni', -14.4333, -67.5333, 1),
    (30, 'Caranavi', 'La Paz', -15.8333, -67.5667, 1),
    (31, 'Viacha', 'La Paz', -16.65, -68.3, 1),
    (32, 'Sica Sica', 'La Paz', -17.3333, -67.7167, 0),
    (33, 'Charazani', 'La Paz', -15.1833, -68.9833, 0),
    (34, 'Ixiamas', 'La Paz', -13.75, -68.1167, 0),
    (35, 'Puerto Acosta', 'La Paz', -15.5, -69.05, 0),
    (36, 'Apolo', 'La Paz', -14.7167, -68.4667, 0),
    (37, 'Curahuara de Carangas', 'La Paz', -18.0833, -68.4667, 0),
    (38, 'Inquisivi', 'La Paz', -17.0333, -67.25, 0),
    (39, 'Santiago de Machaca', 'La Paz', -17.0833, -69.2667, 0),
    (40, 'Sorata', 'La Paz', -15.7667, -68.65, 0),
    (41, 'Luribay', 'La Paz', -17.05, -67.6167, 0),
    (42, 'Pucarani', 'La Paz', -16.3833, -68.4833, 0),
    (43, 'Copacabana', 'La Paz', -16.1667, -69.0833, 0),
    (44, 'Chuma', 'La Paz', -15.4667, -68.9167, 0),
    (45, 'Coroico', 'La Paz', -16.1833, -67.7333, 0),
    (46, 'Achacachi', 'La Paz', -16.05, -68.6833, 0),
    (47, 'Coro Coro', 'La Paz', -17.1833, -68.45, 0),
    (48, 'Palca', 'La Paz', -16.5833, -67.95, 0),
    (49, 'Chulumani', 'La Paz', -16.4, -67.5167, 0),
    (50, 'Sabaya', 'Oruro', -19.0333, -68.3833, 0),
    (51, 'Corque', 'Oruro', -18.3333, -67.7, 0),
    (52, 'Challapata', 'Oruro', -18.9, -66.7667, 0),
    (53, 'Huanuni', 'Oruro', -18.2833, -66.8333, 0),
    (54, 'Poopó', 'Oruro', -18.3833, -66.9667, 0),
    (55, 'Machacamarca', 'Oruro', -18.1667, -67.05, 0),
    (56, 'Villa de Sacaca', 'Potosí', -18.1167, -66.0, 0),
    (57, 'Arampampa', 'Potosí', -18.2167, -66.2333, 0),
    (58, 'San Pedro de Buena Vista', 'Potosí', -18.2333, -65.95, 0),
    (59, 'Colquechaca', 'Potosí', -18.6833, -65.9333, 0),
    (60, 'Betanzos', 'Potosí', -19.55, -65.4667, 0),
    (61, 'Llica', 'Potosí', -19.85, -68.25, 0),
    (62, 'San Agustín', 'Potosí', -20.95, -66.8667, 0),
    (63, 'Puna', 'Potosí', -19.7667, -65.5, 0),
    (64, 'Cotagaita', 'Potosí', -20.8167, -65.6833, 0),
    (65, 'Colcha K', 'Potosí', -20.6667, -67.6833, 0),
    (66, 'Uncía', 'Potosí', -18.4667, -66.5333, 0),
    (67, 'San Pablo de Lípez', 'Potosí', -21.6667, -66.6167, 0),
    (68, 'Tinguipaya', 'Potosí', -19.2, -65.9833, 0),
    (69, 'Azurduy', 'Chuquisaca', -19.9667, -64.5333, 0),
    (70, 'Villa Zudáñez', 'Chuquisaca', -19.1167, -64.9333, 0),
    (71, 'Padilla', 'Chuquisaca', -19.3, -64.3167, 0),
    (72, 'Monteagudo', 'Chuquisaca', -19.8167, -63.9667, 0),
    (73, 'Tarabuco', 'Chuquisaca', -19.1833, -64.9167, 0),
    (74, 'Camargo', 'Chuquisaca', -20.6333, -65.2, 0),
    (75, 'Villa Abecia', 'Chuquisaca', -21.0, -65.35, 0),
    (76, 'Villa Serrano', 'Chuquisaca', -19.1167, -64.4333, 0),
    (77, 'Muyupampa', 'Chuquisaca', -20.0667, -63.7333, 0),
    (78, 'Cliza', 'Cochabamba', -17.5975, -65.9328, 0),
    (79, 'Tarata', 'Cochabamba', -17.6167, -66.0167, 0),
    (80, 'Aiquile', 'Cochabamba', -18.2003, -65.1747, 0),
    (81, 'Mizque', 'Cochabamba', -17.9439, -65.3181, 0),
    (82, 'Totora', 'Cochabamba', -17.7167, -65.1667, 0),
    (83, 'Ivirgarzama', 'Cochabamba', -17.0333, -64.9667, 0),
    (84, 'Colomi', 'Cochabamba', -17.3419, -65.8747, 0),
    (85, 'Vinto', 'Cochabamba', -17.3833, -66.2833, 0),
    (86, 'Sipe Sipe', 'Cochabamba', -17.4333, -66.3833, 0),
    (87, 'Anzaldo', 'Cochabamba', -17.7333, -65.95, 0),
    (88, 'Arani', 'Cochabamba', -17.5667, -65.7667, 0),
    (89, 'Capinota', 'Cochabamba', -17.7167, -66.25, 0),
    (90, 'Independencia', 'Cochabamba', -17.1, -66.4, 0),
    (91, 'San Ignacio de Velasco', 'Santa Cruz', -16.3733, -60.9542, 0),
    (92, 'Buena Vista', 'Santa Cruz', -17.4581, -63.6608, 0),
    (93, 'San José de Chiquitos', 'Santa Cruz', -17.85, -60.7667, 0),
    (94, 'Portachuelo', 'Santa Cruz', -17.3556, -63.3931, 0),
    (95, 'Lagunillas', 'Santa Cruz', -18.9333, -63.6833, 0),
    (96, 'Vallegrande', 'Santa Cruz', -18.4833, -64.1, 0),
    (97, 'Samaipata', 'Santa Cruz', -18.1783, -63.8767, 0),
    (98, 'Concepción', 'Santa Cruz', -16.1333, -62.0333, 0),
    (99, 'San Matías', 'Santa Cruz', -16.3667, -58.4, 0),
    (100, 'Comarapa', 'Santa Cruz', -17.9167, -64.5333, 0),
    (101, 'Ascensión de Guarayos', 'Santa Cruz', -15.9, -63.1167, 0),
    (102, 'Yapacaní', 'Santa Cruz', -17.4, -63.8333, 0),
    (103, 'Cotoca', 'Santa Cruz', -17.8167, -63.05, 0),
    (104, 'Pailón', 'Santa Cruz', -17.6667, -62.75, 0),
    (105, 'Padcaya', 'Tarija', -21.9333, -64.9667, 0),
    (106, 'Entre Ríos', 'Tarija', -21.5333, -64.2333, 0),
    (107, 'San Lorenzo', 'Tarija', -21.4333, -64.8, 0),
    (108, 'Uriondo', 'Tarija', -21.7167, -64.7333, 0),
    (109, 'Reyes', 'Beni', -14.3167, -67.3667, 0),
    (110, 'Santa Ana de Yacuma', 'Beni', -13.75, -65.4167, 0),
    (111, 'San Ignacio de Moxos', 'Beni', -14.9833, -65.6333, 0),
    (112, 'Loreto', 'Beni', -15.2, -64.6833, 0),
    (113, 'San Joaquín', 'Beni', -13.05, -64.15, 0),
    (114, 'Magdalena', 'Beni', -13.3333, -64.1167, 0),
    (115, 'San Javier', 'Beni', -15.9333, -64.7167, 0),
    (116, 'Santa Rosa de Abuná', 'Pando', -10.4667, -66.6667, 0),
    (117, 'Puerto Rico', 'Pando', -11.1167, -67.55, 0),
    (118, 'Porvenir', 'Pando', -11.05, -68.7, 0),
    (119, 'Filadelfia', 'Pando', -11.4667, -68.9333, 0),
    (120, 'Bella Flor', 'Pando', -10.8667, -65.3833, 0);

    -- =========================================
    -- EDGES (57 rows)
    -- =========================================
    INSERT INTO edges (origin_node, destination_node, range_km, locked_road, gas_cost, cash_cost, time_lapse, google_json) 
	VALUES 
	(1, 2, 14.38, 0, 21.39, 60.38, '00:27:04', N'{"distance_matrix":{"status":"OK","origin_addresses":["C. Francisco de Miranda 1748, La Paz, Bolivia"],"destination_addresses":["FRVP+XQM Pasarela Del Arquitecto, Av 6 de Marzo, El Alto, Bolivia"],"rows":[{"elements":[{"distance":{"text":"14.4 km","value":14375},"duration":{"text":"27 mins","value":1624},"status":"OK"}]}]},"directions":{"overview_polyline":"~sucBdpw~KpDG`BG?DPzI?`@?DIDKDgCpBs@h@URKIOGOGQC_@AiDHYF]NYZOXI^A\\@b@Fd@LVXVf@VPPFTb@bBLhAF\\HLFBD@DJBNBbA@|EItAIt@AREx@UfB_A~C_@nAQ^i@bAs@vAe@`Ak@zAIJQKWSO]SgAG[EOQb@w@~Aw@~AyG~MoCpFo@nAB@yAlC{AxCWZ_BfAwA`AYXBRWXa@d@s@|@_AvA]l@Un@oFdQY`Aq@tAk@`AiAdAuD|CaAl@y@ZUD{Bp@mCv@m@Vu@d@o@l@qBfCe@d@k@^s@ZmDhAiIjCiBn@mAj@YTYXSTSVmAlCe@v@Q\\e@n@s@n@kGjFuAnAiAv@oAf@q@PaBZg@@iBQyASkEw@eCg@_AMiEEoGAgBBiFRsAHaGt@{@?[Eu@U{B}@}EuAk@Ui@][YSUg@gAe@_BK{@m@cEO{@q@}Bg@sAg@_Aa@c@k@_@a@Q{@Oy@C}@Hs@Pi@X[\\g@x@Md@Mz@DfAVjAZt@f@l@~@x@|CdClB|A\\^R`@f@tAlAfEXv@`@r@^d@f@d@v@j@ZPbA`@bC|@~@`@vAz@xCzBz@h@x@XlAXhBVf@J|@ThBNfAXZJn@\\t@p@h@x@Vh@n@jBfBzE`@`AZp@t@bAbAp@b@R`@HZ@x@?|@GvASjC{@nA_@jAUjAMlBDjC^lCZ|AZdAJt@DdG^jER`@BzAThAPb@@l@I`@I\\Sj@e@lAi@z@_@v@]p@KrBIbADz@VPFtAz@jAxADL\\`AVhBAlAMbDOnAIVg@dL?fBJ`APt@d@dA|@hBjAzBz@nAjAlAl@d@x@h@p@ZjA`@f@J`BZf@D~B@tBOlAW~@WjBw@v@c@rBuAlDcCjA_AlAsA^e@v@wA|@mBt@oAl@y@jAoAbCwBxBkBVQr@[v@Ut@KhAEdACpBMdCWlBWfCc@t@GfEHrBNz@PrAV^Xt@h@HH"}}'),
	 
	(2, 1, 14.79, 0, 22.01, 62.12, '00:26:41', N'{"distance_matrix":{"status":"OK","origin_addresses":["FRVP+XQM Pasarela Del Arquitecto, Av 6 de Marzo, El Alto, Bolivia"],"destination_addresses":["C. Francisco de Miranda 1748, La Paz, Bolivia"],"rows":[{"elements":[{"distance":{"text":"14.8 km","value":14790},"duration":{"text":"27 mins","value":1601},"status":"OK"}]}]},"directions":{"overview_polyline":"nqvcBnc`_LpDxC|@x@~ApAHHLO[YgAy@a@YmAkAoAmA]_@]o@g@{@MIMESA]?]DIDa@Ks@Kk@GMCoCIeA?}AB}BVeEl@mC\\sAJiABaALkA\\m@V]TiCtBmB`BaA`AcApA}BtE]j@u@~@m@n@k@d@uAbA_G|DcAl@o@TmAd@mA^_@Ju@FiAD}AA}@GeAQ}@WeA]y@a@y@i@}@s@i@k@_@e@oA{BgBsD[_AI[K_ABWFaBP_FJsCHo@Z{EBeBEg@Gu@]oAo@cAU]u@o@]U]So@UeAOyA?gABg@Fs@X_CdAcAj@c@ZYHa@Dc@?c@EsCg@aBIiBCqCOeBIuBQu@OoAMgBYmCe@y@Io@C}@@k@HgB`@qErAeAPeBNw@Eu@WcAy@k@m@_@u@mAuCwAuDe@oAYo@e@q@m@k@u@e@o@WaASaAMsCa@yAQ_ASy@]cAq@w@m@aCaB{@a@c@O{EgBoAw@a@_@}@iA]w@oAqDq@cCc@y@g@m@{AqAgBqAuAcAq@s@c@w@Qi@Gc@Cc@@w@Ry@b@s@`@Yx@_@`AQl@Ar@Ft@Vt@j@j@x@`@~@^dAXhAd@jCt@bFR`ANb@x@zAd@j@`@Zz@f@zDpAtCbAl@Nl@DtA?hGa@hE]tE[nCI`BAzB@x@@jBZrGhArBb@dATz@Jx@C~@KtDoBVQdBuAfC_CpCaChBaBb@q@Ta@bBkDp@eAl@i@l@[xAe@pCy@fAa@xBo@lA[fB_@|@e@r@o@|BoCh@o@j@g@n@a@lCcA`Be@pAc@jAq@fByAjAgA|A{AZg@`@_ARk@XaA\\aAz@gC\\cAz@aCx@iCVw@`@}@t@uAb@o@j@y@r@q@^[^Q~@a@h@Ch@?d@On@URA|@Oj@MNH~@BRAHEv@aAl@kAhA_CdAwB|BsEbCyEzAsCxDaIn@gAtBhA^Rr@y@HMDWCSYq@_@cAGkBNiAB]He@j@wARc@RULKHc@FYB_@AOMs@oB}Ey@cCAe@By@TgBPs@NWLKl@]Va@Nw@Ag@CSWu@]c@OGa@K_@AiADCoBCeAOcHhB}@VC"}}'), 

	(2, 31, 23.15, 0, 34.45, 97.24, '00:54:36', N'{"distance_matrix":{"status":"OK","origin_addresses":["FRVP+XQM Pasarela Del Arquitecto, Av 6 de Marzo, El Alto, Bolivia"],"destination_addresses":["Pedro Domingo Murillo 397, Viacha, Bolivia"],"rows":[{"elements":[{"distance":{"text":"23.2 km","value":23153},"duration":{"text":"55 mins","value":3276},"status":"OK"}]}]},"directions":{"overview_polyline":"nqvcBnc`_LpDxC|@x@~ApAbCvBvDdDzBtBlB}BdDaEd@s@jBb@rDz@hGvA`FlAzLpCCTCdAVvLV`PFvE?TKp@OXKRxBpB|@v@h@X^XlAfA`DrCpF~ExQlPfVhT|X|VlOhN\\Xp@`@|@d@`BvAp@r@h@t@f@n@b@^j@\\pBfBnBhByAdB]`@B@v@r@nJpIhJhIlGxFr@p@tDbDtMlLnIrHzChCRVt@p@nIpHPNX_@`AeATU|AtA~@z@rAhAhFvEbMfLbM|KhYhWrF`FjLjKzDhD~CrCbLdKdJjIjUtSnJnIdEzDjAbApMlLtF`Fdf@fc@rJvIbAhApEjEnG~FjJjIzFdFr@p@jGtFnOrNt@f@xGhGpE~Df@b@jHxGtHtGrBrBbCtArDlDlAdAjIrH|IbIrPhOfGrFjAjAfArAx@r@lDbDdEvDlD~CzClCbB|AnCdCP|@nCdCzApAbAfAjC|BLHLBp@@rBxAxLvKpEzD`QtOdDxCtCjChJlI|TjS`\\tYzEdEtBdBjBbBbExDfArAxBxBjCtC~FbGxJ`J^\\k@dAe@~@Wn@sAfFM^ZJ`@HhCd@"}}'), 

	(31, 2, 24.09, 0, 35.85, 101.19, '01:02:17', N'{"distance_matrix":{"status":"OK","origin_addresses":["Pedro Domingo Murillo 397, Viacha, Bolivia"],"destination_addresses":["FRVP+XQM Pasarela Del Arquitecto, Av 6 de Marzo, El Alto, Bolivia"],"rows":[{"elements":[{"distance":{"text":"24.1 km","value":24093},"duration":{"text":"1 hour 2 mins","value":3737},"status":"OK"}]}]},"directions":{"overview_polyline":"f}rdB~zz_LiCe@a@I[KL_@f@iBj@}BVo@d@_Aj@eA_@]sBkBeGuF_GcGkCuCyByBgAsAcEyDkBcBuBeB{EeEa\\uY}TkSiJmIuCkCeDyCaQuOqE{DyLwKsByAq@AMCMIkC}BcAgA{AqAoCeCQ}@oCeCcB}A{CmCmD_DeEwDmDcDy@s@gAsAkAkAgGsFsPiOiTwRmAeAsDmDcCuAsBsBuHuGkHyGg@c@qE_EyGiGu@g@oOsNkGuFs@q@{FeFkJkIoG_GqEkEcAiAsJwI_\\yYeImHgUoSkAcAeE{DoJoIkUuSiWqU_DsC{DiDkLkKsFaFiYiWcM}KcMgL}J}ImBcBuAzAuAsAkBcBoFyEwEcEcRqP]^{AoAkCaCgC{B_UgSeIiHECdBqBPUm@i@aB}AqAiAIOs@s@g@k@g@w@i@m@k@e@eBwAe@U_Ai@_EsDuJwIaWgUuLqKoMkL{KyJeQ}OkCaCi@_ASYJq@?UGwEWaPWwLBeABUDWuBg@_ImBqA[kJyBEA@^CXGPsDrEoCbDo@z@s@o@YWyFeFaFmEoCeCsA`By@bAgB~BeKvO[`@MHw@eBKSSOOEu@UuAk@TkAVyATiAhBwJv@uCDSJGTUJQd@oAl@iBXWrAV^Xt@h@HH"}}'), 

	(1, 6, 367.68, 0, 547.11, 1544.26, '06:08:29', N'{"distance_matrix":{"status":"OK","origin_addresses":["C. Francisco de Miranda 1748, La Paz, Bolivia"],"destination_addresses":["2V82+M2 Oruro, Bolivia"],"rows":[{"elements":[{"distance":{"text":"368 km","value":367680},"duration":{"text":"6 hours 8 mins","value":22109},"status":"OK"}]}]},"directions":{"overview_polyline":"~sucBdpw~KrGIP|JT|LTrCpA`A|@`Cm@fJeAnHnCrAtIcAf@h@aBfAwDnCfDjG~AfAnK`FvFpFhGhIKJANXLXPlJ`NnC~GAtEu@jF}BtFyAdKChGo@tE|AdFvBxDLqBv@}ApAj@`BdDlBNfDXDT^^tABhEUqGnCaFvFdAGqCtEe@x@kDlAjDlBbCQxMrEpB`DvVjPz[rTfEpCXnBCpAcIpY{AvF|EfAf`@jJpNfDjs@pPl]jIrz@fSpm@fQxi@rPto@{@npB}FfpCkIhsBcGtvAwEj`@cAvHl@jyAv^dbApVrXlGrXo@th@sDlt@mHp]gFn\\iBtn@eBr{BwFn{AaF`mDoJf`@kAfV{Crz@o\\|cDarA`j@cUtQsLt|AiiAfb@eZvw@ac@bRwHrc@cKnm@eN`t@mPhj@{Qn|@i]j]eLbcA}[|k@{SvsCqtBfe@wHhOaCjOyE|YyKdd@oPp`A}`@vr@{Xjb@cFxJsB`VqMpXyQlGqHxFcLnKqRlJiLrP{LppAwr@h`B{|@njEkaCzXaQrW{YlgAouAbb@mh@|GoJ|CiKzEu[rJyVlMoYpL{Pzp@{i@fMiGzWcEpOaEnIiInMoPv\\qZhF{D~HkCld@}JpWl@`SxAz[vB|KqBrh@eShSuQjGuCjD[pb@bE`n@fGdO}@fc@cVlm@c^j[cVh[u_@vb@go@trA}mA|[wVl[eRjQuNlLwM`LkQvVsj@pb@qaAbp@gzAtZws@jsEamK~|@usBda@a_ArK}TfQmRlWuXtD{JfNyo@dNmi@j_@yl@rfAogBft@_nAve@{w@lUyn@p`@eiAbKg[fKcm@fDoXv@o_@zAmr@nJwtAnKktAlMsiB~Co^zDoKbDwEfZ}c@dg@mw@ncAk`BfuB}dDb|BmpD`f@cv@le@mo@vbBs{B~w@udAnMqOpLyJ~I}DfKwD|G{GlNyQtWmW`v@ex@nf@si@p]yn@rn@_gAzZge@vk@kbAvj@s|@pPclAfv@opBtRig@py@}pB|w@ouBdOmj@~MmZjc@u|@|q@_oAfv@{uAl\\km@dUe]nQ_WjQ_RbLkI~IiCx_@sBdReIpT{Tda@oe@~Yc`@dLkI|NgGh|De_AjoGq|Av{LywCbmCyo@|tDwv@`}B{g@fyDiw@|rBa`@lCTt@hAhCze@n@dHpDjKzFlGzHhEhb@hVhYvWpb@hYnTlEbPi@rPcCrs@}Jb[_NhSuBxQaBnEtKJpBn@jDhApApBdAbB~@tG~CbAjB]fBrCb@j@Jr@Hr@JvEv@d@?NxAWh@"}}'), 

	(6, 1, 227.28, 0, 338.2, 954.59, '03:53:59', N'{"distance_matrix":{"status":"OK","origin_addresses":["2V82+M2 Oruro, Bolivia"],"destination_addresses":["C. Francisco de Miranda 1748, La Paz, Bolivia"],"rows":[{"elements":[{"distance":{"text":"227 km","value":227283},"duration":{"text":"3 hours 54 mins","value":14039},"status":"OK"}]}]},"directions":{"overview_polyline":"lewlBpkyxKHcCS?eFu@gBUsCo@a@wCqHmEqDoBgCwBu@eGkDeJg@}AsNjAoKtAiIbAoHzCcQ|HsPxBks@jKmPv@eJ{@eSoIce@k\\iVqUyb@cUiGgGwDqJqCga@s@{Mx@sBMyCsBBmA|A_]zGiy@pOg{@bPyyDlx@}oEz_A_tAtYutAn\\_fEdcAowGn_BkvKtjCgt@tPwRjHeOzKgPvSwd@rk@m[n[}IlE}IlB}^pB}IpDyUvSe\\zc@cg@|z@ySd_@uEhG{BbHwZ~j@}Tda@}b@fw@ol@jnAoG`VuLfa@aj@~xAuv@`jBeg@vpA{T`k@sX|u@wE`_@cGld@mCjHws@jiAcT~^ks@liAcv@lvAuU~Zc_BdcBma@~d@}OdGsT`Pmq@rz@kbBxzBibAttAueArbBwk@z_As}@zuAylBjzCalBhyC_Uv\\mCvMaBpTuCff@}Gn_A_PjpBaGnbAwBrcAuAzUmHdc@aKzd@kNdb@eVlr@gQtf@qJxRev@nnAag@`{@apApsB_JnNsFdOwV|jAsE~MuQzReUlUaLtSmh@tlAuu@zeBwcAx_CklCbhGs]`z@iaApyB_i@dmA{LzRgNtOwUjQw_@vUwlAjfAk]~\\g_@pk@uZl^}YxTyj@j\\kb@lVcFpAiJPcSsByu@eH{H[yFfAcYzUcd@~PgMxC{VuA_S}Am]mAq\\rHkOlDiF`Do[~XgOxQ}LvLsTjEsVhF_s@hi@cRdTkP~]kIlS{G|b@_CbG{QrUmv@xaAmr@~{@iNnNoT`Nu\\`RyeAll@k~CfdBsoBlfAiRnK{KdJoRnXaPnYaZlS_XvN}TrCa[~E{ZzLcx@d]m_Af^qo@hTqj@~H}I|Cc[hUenBrwAgR|Jg_@xL{sA|b@afBdq@ofAlVit@jP}f@nNseAdl@srAnaAwt@th@otEzkBew@jZod@|CcvAbEmnFrOcyChIgdAxMah@|D{k@lCmt@uPkdBkb@_^qIyTM}`BpFepApDuhBpFcoEtM_f@^sj@_Qow@qT_t@aQsv@}QgImBhBcIn@qDMkAqA{@_HwEcG}DkJqHoSeNyq@ud@{O}L~A{AcBgA{@p@gOyFiBgB|AwD~@iA}@DhHuG~DmBmETkBOFW]]yEG_DeF_B^OvA[tA_CoHk@wCz@sFDmMoRmD}EmJW]W\\cCXgBlAoAkAe@m@?[GkBl@kEd@wBmAwAa@k@]cBiHeIoJ}HoGcDjEoLnAmDsAkES{D~@iD^mC{BoG{@_Fd@yCtBuCQmBoAiAsB@SgJbAyC^QXG"}}'), 

	(1, 30, 163.22, 0, 255.02, 750.82, '03:52:07', N'{"distance_matrix":{"status":"OK","origin_addresses":["C. Francisco de Miranda 1748, La Paz, Bolivia"],"destination_addresses":["5C8M+Q96, Cochabamba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"163 km","value":163221},"duration":{"text":"3 hours 52 mins","value":13927},"status":"OK"}]}]},"directions":{"overview_polyline":"~sucBdpw~KrGIgA~I{[h@sJHq^x@md@gDqG{Bkk@eLqh@oL{FeVgQ_Qu_@}i@_e@yj@yLcYirAu_Ag^gZiT_l@sOiq@ik@ce@sl@}Vy}@iZah@wOw_@mCsk@}HsVrIac@tL}j@_E_v@uPmnB}S_VzHkOlKsLzEgN{EeFkf@qFgXaGuFoLl@uZ`_@iGCMoH|Swe@cMcYkPeA|JDdW}j@~Msl@rZqkA_Gu[~Kid@bX{cAw@sKmHk@sIgWjD}[aDof@eMqNdImMoCap@cUm`@qXmq@gRu_@}KaIKuJyIwd@wQaeAiE{]{Xg\\wNqHaMxCcc@eZeZmc@_Jwc@~RyhBlBym@kRwBiMuLC}XiFuToDwSlIoVEqf@zNeT_F_EuIzJmHyBaNiEy\\{Qu\\mIoLxHiBpOxArQsm@vZom@lGsWEeLkHsRyGoWC}u@}PiLsKuJgLoDg]qNxFrBt`AvEjVsQqr@gMav@jOcZkCcYChVeOjRkRfLzIxRwElYmCjJfLBlDrNnDlSsA`l@kC~P}@m\\f@cSuDuZsXvEgTa@lHcMoFyUnNeUkP}FiEkQrCu[fSkNsDaTgMyIcDmPcAyUzJiTs@yu@cMlz@aPxSgGtNpNml@`BsWHwXoMeVqD{N_KwXfAs]iJqr@oL{c@{EwMxIju@h@hZuBbClAoF{Ga`@gDyXwNqZq@kXe@ef@eSqTeb@v@gXBaSkH_Vm]qZcI}Ykd@eG}T{WoUix@uXeW_M_UmDog@iQwL{MScHuEpCiBtGaFoDwLaKqRrJqUhDqOjM}QsLoWt@i[xMiH}AvFwJnCaNol@dSaUqAeG}Moa@cMcReMwGsHNaGxM{LnFaJaJkAoOpCaOdFsBnJoGF_QsPaRyCiBiNc_@uOwAaXkSbMuZdCkT_NsNoLuKtKaXgGmK_QoQuG}EwYcI_d@qS}c@mBs`@{HoFS}ReNg_@cPyb@qEui@`@}ZhS{S`RoFfRqPqCi@oWrKw[`NmHeEgi@_]gb@aXcc@eR{W_ZwK}m@_Ucf@eNkj@iPkc@_FqSsUuMyi@d@_e@gNiV_[}j@ai@oNgJgG_OmP?{VnIuRxCmNdKkIjGyKsFqe@p@kJiLeVWoO}IoQ_Ai`@qVcGeK_OjBkSaFiYbEmVz@cKcAtE}GrLeRvAiZ_S|UmSo@sGkK}JjJmi@eOmH`JsKkJ}F~OsWpRmI~A}FvQsc@v\\sR`NuMsB`@yTwOeLsk@vNyWfM{MbQkp@pZmMpByEkN}d@oM}DyJnLk[gLu~@aTsLgJzTeKpf@qIhh@"}}'), 

	(30, 1, 162.97, 0, 254.63, 749.67, '03:52:35', N'{"distance_matrix":{"status":"OK","origin_addresses":["5C8M+Q96, Cochabamba, Bolivia"],"destination_addresses":["C. Francisco de Miranda 1748, La Paz, Bolivia"],"rows":[{"elements":[{"distance":{"text":"163 km","value":162971},"duration":{"text":"3 hours 53 mins","value":13955},"status":"OK"}]}]},"directions":{"overview_polyline":"pks_Bbrk{KhAoSpEmMd@gK~Oue@pG}PrTvSnGx~@yKrYlI|F~XbFbJ`KnFvL`RcGzk@w[bQgS~ZuI~e@{KfJdNxCjQ`O[hRcL`b@m^lGaRxGs@pUqRnEqH|DiAvJtFhIoGnh@rLlBoHzElAvJvIhSeEfPcNaWrq@ve@bAnYeE|StHlIgAdOfOz[tPxc@zL|Tj@xHpIrg@M|H`GjK{N`d@cKjXkKhJrHfZrTpRzRxm@ps@vQvHvT`@|j@R|RrRlB|PdOfh@ph@frAxJjg@|YbZxf@`R~]`XtNpQdWfM`k@mLzPgOBzHig@pW{PpUlAjXhHtl@`[f`ApBzP~EdKfDt^jUbh@nI|_@|BpW~SjF|LzR|ZlAzGeEfNfQjVfGn]yGpGyHrFrEr@tSn]dOtGxNdMbEvSfNpIcO|c@aIsFtOwLtKhLjR|T~Ij_@pO|IbMzTIti@qRmLtV~J`Bn]qLxXxBrGzHxEyC`TwIjO_EtI{GpJ~@nJtMrIkLjDtMfPhLpj@dO`m@xTp`@xHbNtM`TbKhJjUdSbf@p[tEfVv^rQdMbWb@d]XnZjIhEzSLfV|Kbs@jRvq@IpUhEaW_Liv@iA{GxCjFfJb_@zK`v@gBhX|K~_@tKzf@dMlWoIvX_G`Wg@~V`@`CtFc[vRkS|Gqd@tAuC}B~`@_Jxr@z@nTlPnHxB`QvBjJ}InHqHxOwCl[xSrJaKpOrGpUeH|OpIrGz[eHfI~OkBhUvDt]|@pF|@kGmAc[jCkRyDuh@mPqC`IoYlByKkGuHiCgGpH_BjWmPo@__@rCzKoCj\\kIpKtCbIrGp]nKnv@~KrDiIqKiFk_AnLuS|DjWrSh_@vs@hPtZS`W`HnGjH`UWpc@vCxr@eX~R}ToCeObFiPl\\~Gz]jOzMpGjQb@fO{FoLvQiAhe@eHrV|@bWbFrLmAx`@`JxN`TnAIdk@vA~VmGpZgHpr@fApf@`Ybc@nd@|YjFpG~EqE|LlFd[bYrIr]p@~_@vNrd@rHn`@j@nPlItGhRl]lr@|sAdDjo@eItPhJvG|G~]oHv`@tFp^zObI}QpcAuOh^lCff@uRziAaMji@kVvm@eNhFgAhF|OgBrFpK_@xXmJpRyA~OrY_]j[gC|C|QhJfm@rHnNfK{Glc@uJ`LgJlXlD`r@rKjeAdJjq@`O|c@aEzTmN|UeAtRvFvgAxN|y@z]jq@rYz[bHjOfN~Tj^rChWzI~b@p_@da@znA|~@vXh\\bV|f@bl@|p@x`@hg@pDxGl^bLn~@|I~QbJ|g@o@bCoCt]oH"}}'), 

	(30, 29, 263.73, 0, 412.05, 1213.14, '06:28:22', N'{"distance_matrix":{"status":"OK","origin_addresses":["5C8M+Q96, Cochabamba, Bolivia"],"destination_addresses":["HF88+MM Rurrenabaque, Bolivia"],"rows":[{"elements":[{"distance":{"text":"264 km","value":263726},"duration":{"text":"6 hours 28 mins","value":23302},"status":"OK"}]}]},"directions":{"overview_polyline":"pks_Bbrk{K`Ien@~Oue@dLk]lHyYhUm^fFaf@yHiZcIoZib@{PsHvHsI{JuT}KxG{UuOqEqQeS{WsUul@zGs\\bCgQcMqTbBaSyO{ZxUaPtZwBuO_MiEaHi\\w`@|JcL}Q}UvCsLsL{P}Sib@qXil@_Dy|@bWo_@~D{]dUiVmB_InPaQrLcMpAqBcSy\\cJeA_`@aSyB{SeOwGkVqV|EqKjE_KsNyVwPaDn_@u@t\\e\\vLqq@mb@kR|C{K}GiM`IgSyRsP~LoQiE}[eCaEiMfHsLtZmGwKyIg@oP_KcT`CqPjMoDqG_JqPmCuWjGiJoa@nOuHeLkFRqYxCkWv@se@gWsHCmUgPaQyE_Zih@us@gQoUiS`K}[rQq[yPep@wl@ma@oBg\\u^ol@ia@}_@ai@q]f@sQyo@fAoZ_QiJih@z\\am@`MyPsHcIiZgUwAy^zAyXsZaMgRtEwc@i^{PwBe\\xI{}Ah@wg@{M_c@kMyl@yRmYhHm`BuNmIvC}TcHqNqJ|G{W~CqG}[mBkU{OqDkUoVcIk~@~FmJ_FsWvFeb@cb@}EiJq]pAuXkUiBhHmYvPqLyL{D}LcHtGul@}MuIiTVaZgNyXvHkUgCkL{o@{Ael@}I{R|C_MlBeUwIeLoV_UuZra@c@`a@aLhAmJaQqa@eUiOrDqMyQjBeWaYoQyLki@nTmQgJyLeNBtB{QwNeBbN}Y|Isn@qd@ub@u\\k^ubAeDoQw[mMG}BgZ}KoAoNqA_M_[fBo^kC}CgRd@u^nXgKae@m]dBqp@d_@eh@yN}Wgf@{a@RsImx@wg@_M_K}HxFsOnKoa@gf@ow@ceAui@at@kW}\\{YuByl@}f@mFkVu\\_hCsk@{e@bGgi@qNdQud@tE{\\_h@dBiYw`@aUlf@w^fLaWsLqHxQa]vLwHgLmS}Cie@jJyf@{NXgS{`@~DmZlq@ec@lIsI`Sil@^ah@qUgSkDhGqd@kQnAad@mGu^x@aPmGY{Vi]oPo]cCcm@yQqe@k~@yPiRxHo^lQkaAaIk^sd@yIqp@fIqn@vJ}Rnc@eb@pBgr@qJww@dDylEp_Ai`Dj`Ag_Eh|@_o@hNqdAfEg{Dxy@ur@zf@c~@iAo_Evz@avE~bAu~EleAoaDnRggAoD{aDtFy_AjQmq@~a@_rAf|As~A`lAg_Ahk@wyB`dAg^fJwQza@y~Bx|A_eAhi@mwGp`E_oMjsHafKxrGczC|hBqw@x_@kSns@cYtzCemAdwC}zAzuFmyDluHsSho@e@xh@px@j_B`Yz]_y@ns@yJeJ"}}'), 

	(29, 26, 516.93, 0, 807.65, 2377.87, '07:26:24', N'{"distance_matrix":{"status":"OK","origin_addresses":["HF88+MM Rurrenabaque, Bolivia"],"destination_addresses":["2W82+M2 Las Piedros, Bolivia"],"rows":[{"elements":[{"distance":{"text":"517 km","value":516929},"duration":{"text":"7 hours 26 mins","value":26784},"status":"OK"}]}]},"directions":{"overview_polyline":"rkbwAbse{KtIrJjMkDlW{P|Pyd@uUkVyu@awAnDe_AnM}_@qn@}jA{~AgcDiw@_`As{@uk@_v@iq@{eAqp@ejAemBojBs}@ok@kq@gx@}_@eyBowA_vAod@{B{vAk]{l@o^aj@tB}c@`r@_l@ec@cxEf_@kiD}B}bAsc@oRyT_r@gXwsByKeiBmJoWon@oMqcBm`@glAk|@aX_eA_hA_vAuhByxBiqDywDoc@q`@iJsz@qt@ytA_}@gyBo_Aio@id@okAagA_Yo}AefBge@gfAzZ}dA}Gop@ihAydAioAukB}K{~@rH_xAkKicAw~AceEey@gjCnu@avE||@ucCnm@i_A{g@}N_pAoFow@dw@ev@~m@ynA`NchDcNigA{h@qdAiNgeAz[wgAtDggAz]wr@k^ygBsGqw@i^urBmlFwxB{Ay_Dup@kcAex@it@adAiFy~@ub@eWcw@{p@si@aFet@~Cgr@ys@pFa`BfDqd@aRkQyq@uo@oeA{Tw}AwgCcb@{o@qu@{s@iqAeu@caByKuyBeOivAqJkb@mf@yeF|J_lLlUaeDrIwuBqeAct@ct@ueAuB_rD{FekC|NyiCfeCe}Dt{Be|DlpAu_L`kCsbIr`A}_CxZyl@bt@{[|Vcd@^ehAeSc`A}PqzA}w@ulCirBytCebCioDg~AqnDgo@svFoN{xFd`AoqAoDkrBme@kqAyRkxBv@}}@h@io@sReyBmuAktAer@{}Ak^s`Dwt@w}Bai@cvBwf@uW}z@{KsoAbAowCxJkeAqo@kz@aeDiuCcpE{{D{qCocCkdA_bAwW{mBsg@ghEmnBkwCa~Gg{JqsAw}A}qBhNetEdb@e{AfLa_Ai~@coCwuDynCauD}lAwaBupBqr@ymEumAeoCiwBagDypCez@yn@{sAhL_`HngAwwEnv@wqEl{@of@xvDsh@z`A}iAht@k|Ct\\gx@DwoAyWanCkk@}xGevAyhEuy@uoM`q@anC`No_ErfCaqKvbHujB`lAufCzSegFvNasSzf@akOb]otF~M{~BfFgcClk@kqF`tAkj@jH}h@kOweBci@krBwk@ajBev@ymB{wA{{@a{AabAkbE_|@}\\_bAwMulCi^mcAkRkkA{{@e~CmjBalEqcCauCgQmx@bCqrAfo@gk@lS{n@eRomBkm@cvAac@et@acAcWcmAxAqnAaQeg@s{D_nCepB}sAquAkc@mc@ap@{cAof@wlAmb@cgA~FmcAhVut@dGyRzIrC|[jFve@}DzM_w@|jAc\\cA}HlG"}}'), 

	(26, 27, 90.43, 0, 94.19, 235.12, '01:22:43', N'{"distance_matrix":{"status":"OK","origin_addresses":["2W82+M2 Las Piedros, Bolivia"],"destination_addresses":["5J8M+M8 Guayaramerín, Bolivia"],"rows":[{"elements":[{"distance":{"text":"90.4 km","value":90429},"duration":{"text":"1 hour 23 mins","value":4963},"status":"OK"}]}]},"directions":{"overview_polyline":"fkcbAhqirKvBAj@A~J}@xMoAcA_M_@eEYsDi@kFgAaNyA{QeCsYa@aEGe@D?Jq@@G`AaLvAeNN}BrAkPXsCDADKAKGIpB_Vt@oJl@oG^aFhA}L@C@E?KAA^gF~BeX@CBE?EAEAAXyEE[FwARcHF}CP{Ix@sa@~As{@N}KVaOb@kWTyDrBsN`Iwh@|Kyt@tHeh@tCyR|@kF\\qCN_D@yEOyKO{I]mRi@g^gAkq@s@mZiA}k@aAgf@{CkaBqDkeBEkDNgC`@aCp@mBfAqBbBuCzAcDxH{NzOmZxf@k_Avc@wz@j[em@jOyYlI}O|CsFvFuK`CyEn@kAd@qATaAb@sCb@mCdBeKrEmXjOc_AfNuy@fMyv@~AyJdAaJHsBKeBWwAy@aCw@yAi@u@sAoAkAs@mCoAgJkCss@eSuMuDeJkCkDqA_Ag@sAsAqAkBUa@eAqCYqASuAAmBF_ClCyYhIi}@tGgt@pAyNbC}Yz@iJhDw_@vBaWDaBEcBIgAOs@WeAk@}AoCwH{Nk_@kJkVuOib@sNe_@kDkJoOia@yEuM}AuFc@kCg@}DeHek@}Jcx@wQ{wAwH{l@mDwXmCoTgDmXeBiNq@cFMk@iA{EgHiYgB_HaGuViBiHgF{So@iC}A{G{CiMeJ}^m@_C{E{ReG{VmAcEa@_Ay@uAgBmBqJiGeBcAoL_HuHuEsAkA}@aA_AwAg@gA_@eAYoASsB?wBNmC\\yBpDmUpDuTn@uEF_A@}@I}Be@{DqAmKo@qEmAoJqBiOEeBDiBPwB`@sBdBaGxByG`BqFZmBH_A@gBE{BWkEgAcWQuDkAyWOsBU{ASaAc@cA{AeCmBcCm@w@cAsA{AyBa@y@Ka@WmACqAHmBh@gGnDy^bBiQzI{_AvBqUzA}OXoCVoCJeB?cBGiAWgBc@yAq@{AkAqBqHoM}m@kgAeRq\\wVec@cYcg@s[yj@cM}TiMaU}FcKyB_EoAyBwCwFuAuCmDwH{IkRsE}JyBiEo@iA{@gA_D}D{CyDiAoAgBcCsAgBmCcF_DuG}EwJaDuGsAeCaAaBsAeByHaJ_eA_mAkfAqnAkh@}l@uX{[s\\}_@aq@wv@qSyU_HgIws@wy@qu@{{@wQaTiJqK}KkMoDiEuJ}KyTuWiFiGoFgGuAyAmTgX}O{QcOwPgN{OqFgGiHkIuBaCk@w@eAgBs@{Ac@gAs@cCi@aDe@qDa@mCYcAWe@g@q@{@u@c@Ug@Sw@U}CWw\\yBgCMsAM}Bu@uDwAqAm@}MgFuAm@{AvDqA_A"}}'), 

	(27, 26, 90.49, 0, 94.25, 235.27, '01:23:41', N'{"distance_matrix":{"status":"OK","origin_addresses":["5J8M+M8 Guayaramerín, Bolivia"],"destination_addresses":["2W82+M2 Las Piedros, Bolivia"],"rows":[{"elements":[{"distance":{"text":"90.5 km","value":90489},"duration":{"text":"1 hour 24 mins","value":5021},"status":"OK"}]}]},"directions":{"overview_polyline":"b{baAz|}mK_@W[UCYFg@p@aBbEwKdB{E~DjBfc@fQ~J~DzGlCZFDDBJAPi@lBKf@A`@FnA|CVv@Tf@Rb@Tz@t@f@p@Vd@XbA`@lCd@pDh@`Dr@bCb@fAr@zAdAfBj@v@tB`ChHjIpFfGfNzObOvP|OzQlTfXvAnB~DtExErF|@z@xTjWhGhHjBrBnDhEfW|YvQ`Tjc@pg@pYr\\jk@lp@~GfI|a@|e@d_AhfA|\\t`@~m@bs@biC|xC`DxD|BjD`DhGhDbHrDpHrBhElCbFlCpDvBhCzHvJz@fAn@hA`AjBv@|A~AnDhDlHlJhSfDnHjDvGpIfOjJrP|DbHnGbLpFvJr`@lr@za@jt@hl@tdAd]rm@dIjNfAtBp@tBVfBFhA?bBKdBc@vEc@bEqAhN{Nl}AqDt_@wAlOIlBBpAb@nB`@x@zAxBpBjClBbCzAdCb@bAh@|CNrB`AdTR`FnAjYVjEDzB@bAMbB[lBaBpFsErNWhAc@|CItCDdBj@vErBfOnAjJpAlK\\fCPpDA|@G~@o@tEyB`NcD~RcBzKOlCA|@JdCRjAn@pBbArB`BlBrAjAtHtEtObJpJhGfBlBx@tA`@~@lAbEp@pClC|KvDtOdEtPrFzTxC|LdAhE|AzGjDpNdHjY~DlP`Kba@vAfGp@bFbAnI|B`RxEt_@xUtjBzXjzBrFtc@b@jCl@`Cn@rBpCzHlDjJfMx\\tK`Y|GtQbJpVzJvWzHbSnHjRnCvHj@|AVdANr@HfADbBE`BkA~MuA|PkCbYo@`HYrDuBpVqCf[aKvhA_H|t@G~B@lBRtAXpAdApCT`@pAjBrArA~@f@jDpAhMrD|f@jNb`@rKjA^lCnAlBnAp@r@h@t@v@xAh@tANj@VvAJdBIrBeA`Jc@lCkD`T{Jpm@uMlw@kFh\\iH|b@kG`_@u@tEc@rCU`Ae@pA{BfE{BrEkFzJcBvCkGrLiDvGeTpa@iYti@ad@b{@yd@j|@kUfc@{AbDcBtCS^s@pAq@lBa@`CIhAE|@BbCNdHpB~aAr@v\\xBvlAnA|l@j@rZn@|[r@lZhAts@f@|[TfLRdMRtNAxEO~C]pC}@jFwEt[_Kpq@_Jpl@uIvk@[zCKpBOjJIhFSpKU|MYxPmA~p@o@xZOzISvJSbHGvAITa@xEC@A@AD?LaAzL{ArQA@CDADDJgFho@qAzNCD?J@Dk@hHyAnQgArLaJp@_F^a@F@J@R\\|Df@fF`BnSd@dF^`FdBdSbBlSz@jK^bEUByD^eFd@f@|EqBF"}}'), 

	(26, 10, 426.67, 1, 666.63, 1962.7, '09:36:39', N'{"distance_matrix":{"status":"OK","origin_addresses":["2W82+M2 Las Piedros, Bolivia"],"destination_addresses":["X6FJ+85M, Cobija, Bolivia"],"rows":[{"elements":[{"distance":{"text":"427 km","value":426673},"duration":{"text":"9 hours 37 mins","value":34599},"status":"OK"}]}]},"directions":{"overview_polyline":"fkcbAhqirKdk@sIzr@{gAiAow@yCs^xa@oDl{@cJd|As[fj@lHzzAfi@no@hf@nd@bi@~~Apk@nlF`sD~u@lj@jC`}@]hnAfd@faAt\\|g@fm@|SzxA~d@njBbl@ra@mCdrAco@lp@uQpfA|DzcAvDl_A~W`pBxhA`nDfoBtrCxjBvaHx~@vTvJpN`h@|e@boBdu@feBl]nq@v~@bg@r~@f|@naCdt@vmEtqAj~AyUdyB_j@xrBgg@pi@wDnGnSfXfhBvWjeBjv@`jFdJlz@_f@`z@auB~kDvH`jAro@|mFtnBp~CfgBnrAdb@zPhIxXqNp{@c\\pm@uvA`iB_p@|_AsVhr@nw@dxEdGrwAs}@ngCbJf~AbY`nD|VxfBvAdyAkFfcApQfb@rA|bA_Ljv@ueAjwA}o@nm@kR~p@sh@pX{a@vbAxW`cAtPfv@vOri@Utg@k^vgDv@~bAdNjpA|y@vb@~`@tt@t]pqCm@tiAxZbi@~D~bAhHhi@eLvNyRti@`Bfi@hVtl@|iAf}@nd@DzXnWbe@`s@oe@ngAxO|YeNtk@wz@~`Bao@fqAlGjpBwAzrBqTnuBs@p_BgqAxjAux@~cAwd@riApRp`A}h@dnAgc@rVqRf}@cSnyAjEpj@eHhx@pJfy@gnArkAgn@zIii@iPcpArWa]hUqFbf@oMvzA_cBdk@yoAf^qc@v]{{Avo@{bAn]uc@|Lc_@sMolAm`@kpAqe@wdCwFsp@}Ac|@pHgzAyZss@cBsXdDkMrY_U~{@{HddAxExx@tXju@vEdz@yRfdAc@bnAq_@bdA}aBb{C_Txo@yu@|aAi[dv@mr@re@q`AruAe}AeAccCrI}yBdaAkm@t`@c`@QcrAjo@}jBtzCynAriDq^nvB{h@`z@_Wjh@oNjOqSxD_CzY_EjUt@foA`YtoBpWvhBot@xoEog@phEtObs@z`@j|@sT~gA{kAzbD}jAvjDwvB~nFke@fs@ce@j`Bz@np@|`Ar_BdpB~xD~xAzkDzxBhjFxnBjxEpmF`tMpb@xtAdClqBfFf~EvTzaNzJfhIrB~aGme@rvAoShcAgi@|yAw}@h_@we@`r@k[fm@c@tdAaHt~AoYhiC}[pqCel@xrBp`B|~EfeB|vEpKvaAgCdhB`iBfpEj_CbeGhrE|nKnl@fa@nIxVet@fk@qUjuAub@|cAgDbvAq|Cp`CubBv|AyBhi@ai@`t@q{@zJetAlp@_v@jUi{AyYgrE{|@scAnQk[tN{t@cEuvBgmAmS~^{j@_O}l@ii@"}}'), 

	(10, 26, 426.9, 0, 666.98, 1963.72, '09:28:42', N'{"distance_matrix":{"status":"OK","origin_addresses":["X6FJ+85M, Cobija, Bolivia"],"destination_addresses":["2W82+M2 Las Piedros, Bolivia"],"rows":[{"elements":[{"distance":{"text":"427 km","value":426895},"duration":{"text":"9 hours 29 mins","value":34122},"status":"OK"}]}]},"directions":{"overview_polyline":"nshbAbnvbLfn@fj@dk@vMhIwOp_@mBhiBlfA|pA{Lfb@mNxaAhHziFzcAx}@{Exe@}SnmAok@ru@uNja@mm@jC{k@vwBehB~oAiaAdv@gx@dKe{Anh@qnApLm_Aja@kRnKa]ic@sRc]mq@mfAo`Cyj@mkAw}As}DqyBgyF{|@avBaUuj@}Oa_AzBw|AcS_`A_fBmzEow@awBgZaz@Hkl@xi@cvBh^c_DzVq{BjAk{AnJk_A`Z}k@ve@in@ddA_h@|^}tAdVclAte@wpAyHo_GyIkfImSg|MqHksFkCuaBwj@w_Bk{BkuF{yB}lFq`FitL{_BqxDwnB{oDi|@izAzTo_Avb@mzAd`@s\\tfAyqC~r@ilBh|CwvIpEas@}o@_nAnt@o}Gv_@oyB?m|@{ZstBkNq|CvEwOv@y\\vY^j[as@z[o]~Y}dAl\\ynB~oAi{CtqBkyCnvAkd@bjAak@ttBuu@~lCeKnoAcAja@co@hv@en@~x@{xA|w@scAnLul@~rBaqDfT}sCtSw|@kT{r@iYqx@xAuy@`d@e~Bvh@_Kdx@j@`p@lWbm@\\rlBq@neClIphAbe@|gAb_@da@vInf@}PvcAm]`v@mU`b@{a@n}Bsv@b}@sR`U{[rMe~AbLs_@dd@eVfjA{Nrm@rUfq@_Y~i@gf@rNyj@zBgkBqE{o@lWmdBnUko@v_@mPxe@_nAuUgeA|mBytCjhA{aAsBkeBrUiwBdAooBgCauBnw@{qAvr@}`BvGqb@gNi]nUmf@rHw]up@{`Ag|@mImkAsdAkGwd@cAkl@f_@ej@{Lo`CkWiUsA}\\YgkAya@mmCqm@ah@eb@uPiRol@sA{dAjDwuAx]epC_m@o|BqOuh@dGee@jb@au@hf@_i@nkAawA|}@kyA{@mrBwKmn@xB{w@gDo}AiRg{Aq\\saE_AewAv|@}dCq[caCs]}jBwEwqAhf@uj@jc@g_AhbBejBpZkdBsy@yb@ybBwuAi{@clA{n@cwA{o@cpFR}cAv`Co{DzSui@eOueAmz@izF{l@wyDmrAdMomB~e@{cCnm@ij@rIai@_OufBoi@kpB_k@}iBgt@{}@q{@uq@w]ef@oz@ip@gqBif@qoBgx@y]orCu^adCca@w|IspF{yAgz@y_AeJonAeFs~@hByjAxj@wo@dXoo@{PeoBcn@ivAac@yt@ubAwW}mAxAcnAiPcg@uaAuq@khFooD}vAsc@{c@ip@{qCujAigA|Fu`AvU}v@rGoThC~Cp^xF~h@kD~M_u@bkAeYsAiNjH"}}'), 

	(6, 7, 318.55, 0, 474, 1337.91, '05:46:29', N'{"distance_matrix":{"status":"OK","origin_addresses":["2V82+M2 Oruro, Bolivia"],"destination_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"rows":[{"elements":[{"distance":{"text":"319 km","value":318549},"duration":{"text":"5 hours 46 mins","value":20789},"status":"OK"}]}]},"directions":{"overview_polyline":"lewlBpkyxKbw@qoDaHebAey@uaAy\\aL`Aee@|Kib@_@kQqTeDdDw`@~J_kApPq|@psB}j@hvC}gBrqCi{Abw@}\\l}@aIdlDvXnwDmn@rhCucAvwAm]do@fYoOdcAA`g@vTnMnkAfb@ddCuY~~Emm@v`TsuB~_RiqAf_LepAlkGqbAzsCieAflBqhA~n@yeAnrAir@jaDc_AljD{`AnxD_g@bkAuTxf@ee@ht@qO~w@~T|xDi{@bcMwuFvkCsqAxeBqrAn|B{dBeCap@wb@}]aSgPuUsI{gCom@_oBaf@e}@oaAoGio@fKeh@fUkGi@wSmPi`@_FuXoE_`@xPyq@PaaCte@uoBnh@gqAxQon@tyAeyA~U{aAnq@k|@dd@_Zbc@iAza@wHzZqa@dr@{Z~^y`@vRig@bTyDbR|MlTyC`[{\\di@i`@|hB{[`hE}RnoDm]v`Bck@p]z@|KeUv~@es@h{Amz@hfA}{Anj@ecAjt@mo@ti@sc@|Tam@t^ynBlcAcx@d_@oo@lc@_yB`g@smBfYglDTagBfJww@aLwf@ms@yoC{Ym}@hKmEs@cY_Puk@g\\_c@mUy_AsO{BdGwHrWaI`Xgl@yJkKbLyHtGul@rIuJbBai@nTc^iFyNqVcq@mKsV{a@cN{vAcNa{@{}@yaAiZ_X{f@`VaZnIeh@`Jwg@zf@sk@do@oRvgAaXj]mW`|Amh@pD}`@vS_RvSqc@ve@m`@tTajA@o\\bQw@vLoWf^}g@`KmHfOiXfk@s^jLwStDg[bVuBfYhf@f\\cFiAo^|TgM`Fyc@lQoIfYmTj^\\fr@tN~\\nLz^x@hj@jMj@mZ~Q{@hMcVbj@sCtQpElM}DxLiAlB}Kx[ai@r]eItH~FrLb@`d@c@|m@eVv\\eg@jdBkLnm@cUzx@ii@xt@ueA|{@ma@t{@}cArf@q\\dMqObR|Bvk@kg@|H|F~ZyNr^|MxIgS`Xk]`J_h@dVsc@~Icg@sNo\\uYog@eHs\\yPuXkIwj@pGsi@m^qcAzByt@pR}b@|`@uVpkAic@p`@iz@bL{TxS_CkXsUzKcWd^aQcYm@sP{c@`WcQbb@vB|p@}RrUyR|Q{G_SePhE}K`{@mMvKaVbg@gIxzA}]hTog@mKuXvAok@hXyf@zYq~@h{AwrAfI{Rtk@kA|SkX`n@lGplAdLzsB`RzfDng@j_Afh@h[~Ffc@oMfK}l@dSgZ~Iec@~K{Iq^mk@ko@aXcd@e^zEk_@wJgRxU}Zpv@cL``@cCvAcTzRuIhJwUvNgZyCcTyBkA"}}'), 

	(7, 6, 318.98, 0, 474.64, 1339.7, '05:40:52', N'{"distance_matrix":{"status":"OK","origin_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"destination_addresses":["2V82+M2 Oruro, Bolivia"],"rows":[{"elements":[{"distance":{"text":"319 km","value":318977},"duration":{"text":"5 hours 41 mins","value":20452},"status":"OK"}]}]},"directions":{"overview_polyline":"`}ovBzjipKmW~^{H~Bca@pV`Gx_@sJfOqY|GoY|A{XnZnGrRqCb_@va@d^vg@fWjg@rk@_Wxn@a[~dAkc@|Pu[kDm_Amg@abDuf@sbEcb@ej@cEu[hU{i@jAsLtQwl@ze@mj@zj@c[x}@sW`f@wE`g@nKp_@yLte@q~Aj`@ei@bJwIxUey@|NyOfG|VrSyf@|Z}l@`Ueb@s@q[lLtOdd@dYpAaT~N_SnHaCjN`TrIxEhLeSxB{K|Se`@fz@sfAra@{b@zUeW`e@uCvt@r]paA_Ehl@zDzk@tRrUzCf^``@|f@~Kh[aDng@cXpf@aK|f@eYl[mFxVm_@_Ms[zK{IiDui@de@eTgAsItLwg@b\\su@d}@i_Ahg@mXn[q^pk@wy@zi@ii@tSeeB~OmPjL_NfWek@z[}e@sFePtDeGeJa^xHk\\hi@yA`M_MFkL`HuJwIqq@zFo_@fX}GjGdE|Pui@iL{KsF}QpDcUDyFoKqo@uMma@kEyXzVqQtGqF~b@sSvOi@rZmGxIsQbAqXef@aUSoGpYiGdWki@bZe_@ne@{_@pg@i]l\\kBxY}Hz\\oItl@sd@d]kUtf@iRhRqFj]e]|X}{@fRqbB|o@oo@fQuc@|d@oS|k@cEtg@mXh\\nQ`h@~cA~X|{@p`AjsAbOxb@rJrNlWfWrr@nHbLmTb`@{Bxh@kJxK}Ehh@_MlMtJdJuW|l@yVlIDxK`Vpz@la@tg@pMvj@|Fn[kMbDrK`h@to@|iBnNnr@fKfl@wElo@aAnnBmV~cDgg@~pB_e@b`CgbBzeBe_@doB}Ujp@ue@da@wx@dq@si@xaAc_AlyAm|Ah}@_cAxr@oN~W_Y_@ubBnj@}wCn]}mEjQ{vBjXc~AtmA{e@}QsV~j@sXpWw[h_@iYjEkZf\\ib@`Oke@Nsc@~Wsp@b{@aUl_AiwA|xAoWhq@eh@dpAsd@fnBuClx@rBdfA}Rrw@tD~^dWdu@tBxWeRxIgOfb@bFz^sAjO|}@ngAltFrsAnm@|Z|^pZdKld@mb@pk@mrAzbA}`BtnAkfCbrAgoMd|Fo|Dh_Aqw@eU_s@bNid@`d@kbAbTmzDxg@}bC~m@}jEnoAaxAjo@os@hkAo`Bx`AgwCjkAsaGtaAmzK~qAilR`rAisShrBghFjo@_pCz\\_cAm[a`@aQgBaZvQulAog@a^wc@Bce@~Pui@bV{a@nL}wAtl@uvD|l@i}AwVe`B}CmwBbv@{|G|}D{fBjb@eRzkAe_@tqDl[nNjgAxu@jTrbA_Ef`AwZtcAaUn|@EbC"}}'), 

	(6, 4, 230.66, 0, 343.23, 968.78, '04:36:20', N'{"distance_matrix":{"status":"OK","origin_addresses":["2V82+M2 Oruro, Bolivia"],"destination_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"231 km","value":230663},"duration":{"text":"4 hours 36 mins","value":16580},"status":"OK"}]}]},"directions":{"overview_polyline":"lewlBpkyxKoFyDoQkLoJmNkDeJk\\bAyR~Ewb@vL_pAfKiy@{f@cz@uk@sQau@GiVac@|JkpHbzAsaQf|D{nTdkFqpBzf@wLeOlSkaIzT{{Gd]u|DzO_uApVuqAiRc|EyVsi@dEq]dEmaAu@wRsUmQydAyQew@`@{HgGpHuQr@oLsI{KdCoNkLsLbL_McHiM_Bc^_FwNcXaWwU}Fkx@`FqbArD_j@tRqj@yHuI|A}HyKwKy\\aKuo@kSyVbI_c@he@gO`Li]`TyNzq@ag@rf@ko@jb@_k@fb@ka@fS?bCkMjMcWiCqMjGaB~l@eBdL_QkJiMeCk_@vIuGaTeXlVmU{Dac@vGst@xPiWfG}]~^uOhT}j@|n@cm@lKwK_@aTzSoOfe@cVqDk]d[q`@tv@qa@pU{_AlEgd@dLc\\tZqFnK}g@{DcJ~IoGNg[oOaZa@o`@gVyGge@O_n@lDqk@~UeTnBa@wThUal@rj@i{@|Aq[xl@s~@v[on@lHkVaJcLrWki@xa@ca@jg@ok@`LcTjGaCgD_WjF}]bMaPpBsd@}FgVxKkd@~Ba`@wYacAnDgYxPu[bq@icA~Dee@zL}\\w^cKiGg\\|G}G_GkPcKeCe@uRjCkc@nGcOiDyUsOiIyIiQpZeU|N_TfOqMoDiLgDwUf@u]eCyZed@wXgSs]}RkIvFmd@gFmTdSkZ{Bm[cf@aS}^uc@qf@qg@c[kRxCmLpPaL`V}Qns@ym@_JwJ}ScLjZ{o@kAaPbCkNqp@nTkP`A?iK}n@xPgv@fL{ZgGkNmGc\\Iyu@`BqUkFkP_d@pYg[tMyLaAyMcK}`@xFkWvUaI`n@_j@bF{U|Q{NdFoRpAmTdL}ExBkOrI_Qh]i[mSsEw]|EsTzCiTfI_^Mp@eXoCyKfI}FpU}S~Dw`@qLu]qVZoXtFaH_BzEkQyC}`@gMwD_@aX{VDkN{@sXyQeToKs^xKuNsAEdNuMvFyEoIvOu_@Nc^lJ_k@vWa[}FoTg@iLsGxBmQdAsKo@}DqOcPaVeI}JwI`M_BdJhBjGaH[aRsCuFcR}IcMqJxB?|JbEjFsKCgXwMyDgGuLv@kIfQcIiEgO|EuBfHoHeI{JkTTgp@GmOkU`N_JlJtMdRoHhK}VCikAmj@ub@uAeg@cZyR{FsXtEgYgJiTaBk`@kYsd@{Eqd@pAs}@sOge@dJi~@kEu[dA{l@x[wp@aGk^jMmlB}GstA|AcnA{^sa@gMcu@jFo|@aB{aAmd@kO{|@kOcjGgN_xCxIucIdGewDiDi\\gHuHgBqS{IyC"}}'), 

	(4, 6, 231.07, 0, 343.83, 970.49, '04:43:09', N'{"distance_matrix":{"status":"OK","origin_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"destination_addresses":["2V82+M2 Oruro, Bolivia"],"rows":[{"elements":[{"distance":{"text":"231 km","value":231069},"duration":{"text":"4 hours 43 mins","value":16989},"status":"OK"}]}]},"directions":{"overview_polyline":"vkciBrixrK_NpHx@bJpArM{AzMw@vCth@lIyQxzLzVdeIvOnmEjQpVdk@~Txe@~Ll^eCbhAwA~nAp_@jvAbEnaA^nx@~Dr\\qKjq@jEjj@mWzv@gHlb@lIxVmJbh@kA~b@fPhe@}Bzf@rEh^dR~l@jUdi@uArm@n\\zb@tDnf@jQh|@hYtNsHcN}RdDwLrUwOvDdMWdUhGrn@~MhI`MgMbJjJtIgPbGcGvIhFbVzMdNbDHaGEyOrSpHGvNrQjG~MU{AyLtImK`Yt[xObVjTeAjKv@`GhYgStUiP|n@f@n^gF`PuDx\\rLeFvA{LxKFlPoC`OkD`TjC`UrVvSs@vTf@|BhTjK`IdEp_@qBjWhWyEj[mA`Mz[gAp`@kO`TwQ|SrAfYfYhEpWaMbSFlZaI`WNyFtKmQjOcGvRqMtW{H`MaBpWqS`MaFzWeYrUyMvRaXpIsMpVlKf^gAzZ{Z~TeDzUdLfOnKpRz{A_EnMhJvPcBpJ|I`WoIft@aF`XkLdCxGbJvA`ZsJjVmIrGf@kEdJN|MuJ~YkMzMjAnPbKtFfNhGgGnGu[rVeq@jl@_KvLtYbO`eAhoAjk@pSpBdT{Mv_@oHhIfEvJdFzIsFlVs@|JjLdBfVr\\`e@fYzHxYyErZvCpZrF`H_GnMoTlV_Z~U~CtQpO|HlHxTcIxO[bZuBhW|HbJvGhWuG|FdF|Nb`@lQiFbWuFrh@eNjW}r@hbAqJp]|MzZvMbeAeQth@vInVwD~c@gI|NqJ|]tAp`@qb@nh@afAnjAaIjTnHdMuPhl@a}@puA}Br^i\\b_@oYdt@uK|h@ti@sEpk@gWzg@_Bpk@pJdAr\\dS~n@oKpZ|BpJyJp\\iWtHmHh\\qKjJdE`TeIf^eOta@am@tf@qRvDkQtWrDp^og@dViQrNqHjb@_d@`g@{UpP_J|]{\\~O}Jz[iXz}@|Cnm@{HvYiMrAnRjWgM`UvN|l@gp@tOaKiByBhH~CfPmMdIIbNkQjByf@vYoSz[eiAh|Ago@d[{LnZwb@pPuP|e@xQrVhM~n@~GbVfIxVzIw@jc@tIzl@}Pz|B}MrSk@|VxY`MxLrDv[fGpUoI`LtMbWaCnQfIxEyIvc@lt@Zf`@wAvf@`Pf_@xZoEbbAuF~d@`Uzi@vMppB{BjoAdIvb@yPhk@oRhcBiSveBgYxfGaXveIoGnjBtIp_@lAjDhb@aNl|L}wCbsTqjFt`KowBd_Cmc@dd@wGlBvPnPlt@xy@bk@tx@rg@ppAiJlt@kSt^aDtIdWdT|OvBZ`G|@NbC"}}'), 

	(7, 5, 154.99, 0, 230.63, 650.96, '02:56:40', N'{"distance_matrix":{"status":"OK","origin_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"destination_addresses":["Av. Juana Azurduy de Padilla 279, Sucre, Bolivia"],"rows":[{"elements":[{"distance":{"text":"155 km","value":154991},"duration":{"text":"2 hours 57 mins","value":10600},"status":"OK"}]}]},"directions":{"overview_polyline":"`}ovBzjipK}M{EyMwHhFwIzGkKxAkEkHu@yGq@gLuNcLo@iEyIiEoD{FfGqTgBa_@s@{SsG}Wm^wVmNcNePac@acAcOyWmP_Kak@}Fmx@}g@{x@qv@cKeb@sa@}MemAeyBqZoh@|Bke@NyUhQ}Xxk@w^dTwdAwAgWnGoPgIag@}Mww@lR_}@bUmh@~LiLvFyLb@uZ`F}p@vTyh@b_@aVrSyJrHtCzZeHhY}Oz^cl@zv@c_@jQ_TaE_TvDmNb@aM`V}p@zC_`@jF_c@|QsKzBiJvKeChJkWlRuZjSyQxJu[qS}u@wQ_Z^sVtK_RqJuH}VwAkBiUkJoNcKP{GaTuZePiR{VGi[xPm`@vE_b@kDin@xCmMzJgE`Nka@|PcLrb@}GfZoU`b@}OlZkJn^rCba@aHl\\yA~YeVvHmZbRoEcAyOsCoD~DoGvTia@qAeQfQ}Ob`@e\\lIeIvAs]bHwdAtCem@Fqs@sYajAgnAwwAmw@op@mH_M_Fqv@eCsgAWisA{Jwq@aJwNmUkJg[bB}[fLmQ`DwXyC{s@uEo]vCeQqJyBcQHe`@~JwSmG{OsI_HsEyNyM_FiSaJwX`@_DkH}W_CbGoLzDeCcYbAqAfEbA~KyBdA?qHeLi@oNiBhNoRpNaGoCqNY_LmLmEiP?l@_KlCkIsYqCqGkL{SuTqUoQyQKsYwIwHeIgK}DsVz@m\\aMwZIom@hFo_@zJ}dA{`@iLqI_BuSuAwIcMoIwL_Y}V{LyVkJmVaAqPhIuItAuFoHuQwMsWgJ{Dg[}Gs]_RyGuNdOoYzTia@`Fka@bQmy@NcWbHe[kQcXcCyRfFsd@cEah@?{TR{PiMi`@cSm^ee@jK}Ni@oKoAcP_D{Q_d@{Bcc@wRym@mBwMuFmP[sOvHkAhPyD~LuO`HcMkGsOVmRpIeTtLib@}I_d@_Cao@~AabAqRqfA`n@wj@`j@qm@tAgZbE{ZbGqVdIq@|]eWgAoNlJ__@`P}j@|K_m@|SgWtMu\\rBsZpE_VtSmq@nZ{p@`S}AxLeIfGwGpIaMdTaYfDwFpILjGeBrE~BdLuAvLaUzMgA|QjE|E{WjHea@fAgXbQuVdEoL~VrCnLqE~MtFhj@|@dOTjIe]{Ckh@yI_OkOk[rPkIhBiD{HeMg@uM`Dul@bHmD}GoHd@ua@|OyNpPm\\`Dwn@Ae`@`Aw\\c@{g@pCgPsGuOtKqKPsO|DqGzD}KSgo@tAuPlNp@lJeLbGc`@iDsXB}KqNtA}F}F{CaRoB{^{FkKcPw@eI}MkOvIyF"}}'), 

	(5, 7, 155, 0, 230.63, 650.98, '03:01:57', N'{"distance_matrix":{"status":"OK","origin_addresses":["Av. Juana Azurduy de Padilla 279, Sucre, Bolivia"],"destination_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"rows":[{"elements":[{"distance":{"text":"155 km","value":154995},"duration":{"text":"3 hours 2 mins","value":10917},"status":"OK"}]}]},"directions":{"overview_polyline":"rmdsBtsimKkItKbFlDjIzGbD|PtShKnWx@pOdCp@`GxDvOrSD~\\tDhP~@lGmKm@gKdk@{Hhb@c@lO{Ddk@uTjPzGlQoA~d@j@heAoDl^bCl[wJ~VoWjUuFhJzH`XaG|b@sDvKlG|ViDrN_KvIhAjOlQfk@~I|Tu@eH}Lk@{UmBqXdEcRHkYpNiMfZqOxJyErQdBfYyEjQgJgHyDfJkVdScLqAq^d@{LfQwFdHzAnIqJnIoMfNoKjH}Uh\\_Hnt@u]rRgM~TsHhx@}M`m@{UviAkX`TsPzRkEbNxAlCoCc@kTrGuJrSgGlc@oEnPmBdSkAlQxAxNkLdSkS~U_Tbk@_]rK{FdPxAza@xIx_@tC~j@r@|g@d@fYnGrS}Mb[iG`HbDrTmAtHw^|ZsKbs@rLjMeAbKnG`d@jLr^xB}AnUhHpTgLrMnCzKj`@~`@jU|JhOrNpm@pA|t@xCrf@iDp`@jQdKLna@oFfx@cDfXaOlUaBnOqJjU}PtNqIdPtPzChd@x@fKlNfDjNtLvRfOrRcBlNoJrX`InWrK|RjN`QhWrHpIHxMrErNjUbIna@xQnPpItL}Bxi@iG|f@sFna@|C|NnK~SCjLn@~FrMj_@~E`ObFvf@~e@xPdJfPnBkIxLhGxBbUlDxCdUDzIkNvMaKfNhWGtDdLtAgGuC{J`PsAvNeAwN|F~DrJlO@hA`FbM]xV|Elb@xRW~MpPrPeKl_@rAbf@`ZlN~p@qD`p@lKpj@kOv[uDbYjHzSbd@lE~cClGj`BtFbXxWdP~`AlbArh@rk@`W~r@xGdWyAtc@lCpk@_Ljv@}AldAgd@v`@cPhNoHxPiAlScUv^hGjJ@|IiJjByJ~KiMrXkZ~Ry]~AaWpEkF}Bmd@|DgW|I_`@bRo]pOu`@~IcMhM_G`X}L|FcAnZxAtReKxbAiOtV~En`@`q@rd@bDvLrLnA|EvPBdLfNpAnObDbDtJoKtSrC`ZpQrZjJp[dErKyGlJgHpYwe@fn@aCbNuKtDsLbReN|Li@be@oYzy@a@vT{HjHpCz[uLfUwUvGam@|`@q_@vn@w]pIuSh@ic@`SeYhYeTfv@wBj|@mMdGkQl[mM|d@qD~`@yDxWbP~{@nDnTqF|Nx@jf@w\\fcAo\\hOuUtZmD~j@cAlObHrQld@bz@v`@jv@ja@xh@x\\pK`Tfn@f]hX~r@be@x`@`Rjg@fIde@ru@f[`u@|h@x^`Tv\\jZPnY~EjLp@`GgH~IvMvMh@`HlKvKbFtIzAbX`MyA~MkCdLsEv@"}}'), 

	(7, 25, 204.29, 0, 303.98, 858.01, '03:22:04', N'{"distance_matrix":{"status":"OK","origin_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"destination_addresses":["G5QG+X39, Av. Cabrera, Uyuni, Bolivia"],"rows":[{"elements":[{"distance":{"text":"204 km","value":204287},"duration":{"text":"3 hours 22 mins","value":12124},"status":"OK"}]}]},"directions":{"overview_polyline":"`}ovBzjipKkIrH`OzJdCrRlOtBaKnWeCtRdD~HcKfr@_Wno@|r@_ArC|LnIiA~NrMlHzJnSrI`]gOfJvKdPaGh@nHbHrPcE|Tl}@vH~n@`J`t@r@d_@vMnLuG`n@~Jjk@jHxZ|IpOhU~PgJpL|EtXtEvSpHmH|k@hdAx`Ap~@zt@pTbZlBbZ~z@l[fXfKj[_@gTn]~Fvn@}RhE_QfC}@hJdJ}AqGfHzGxWgBf]jDjX{@v[~g@bXzIj^|@~Q~OtG|TeFfRrJji@w@hRpHxE~RmK~IdGvH~IrGzEbZFdZvEyCkO|VbBjHpLkFj[bU`n@jYh[pg@dHn_@zLvNhOaA|Rlb@XpgAnGlc@mKbWcFdLxAzPtHh^uVlaAjd@js@zDtwA~l@r\\pHvM{C~OaJhUxd@by@|g@`t@bVjXj[pLjJp^h[`WtQ`nAcHhUaB~Vbe@lSr[|h@aHvrB{DzdAlZhPdVrHba@}@h{@~V`bBv{@h]p[~xA`Cxk@uHzbA|A`fAqAlItHoHlOkFfPhCzXqChb@hBn_@eAfQzRnOjZlFpfAwKxh@bFfgAfMhPpGpWqFhWnD`YsJbUnC`f@bCba@xIlg@zDhh@sCbwAyRpk@jP~_@{C`r@}ThsAsSri@sEbXcBjcAoJfPzOnJn^x\\~l@lLnSoOdQpGfTp@bb@~^~b@|t@hl@vUxS{Ahl@|Try@hM~x@dKp^vWpXbR`PpXzHpNzGn@fNto@lS|JnMbVU~n@y@xGxLiGnXmYvWiPzLfI|EbDlPv^zH`j@rOrb@|_@dAb_@nHlYgSjJyAnd@oCyQiDRjDna@pYdZhQbVpw@aEh|@|UmOtb@bJff@pYxWrJfX~b@d}@hT|C~]_Hpe@aAzm@nMfXhPjSb\\d`@~j@i@f[rOld@hw@lk@hw@tzAha@xj@zDp_@xp@zu@~\\htA`e@vd@pWv_@|lBdO|gAtXvd@tt@T|`@rW`T|i@bd@|_@pm@~Sfr@qN``@|Wvc@vkBtfC|}@ncArtAtu@xcEhuBtz@vc@v\\zc@j}@`\\nsA|nBx^z{@n\\h[hgAxi@}F|aAlZtxBhChZqOd^}WpSw_@pQaJp]g\\jJsc@eCrDfSgEhF{N_DiWxKy_@dR_MdJgOhXi[jm@mVdNgR`_AiIlHTzSbN_@jSfFjA~V~KbV}Wtj@gKfH`QnPnN~NxFnYxIlKjXnJnl@vG|g@f^`lA~^ld@hAnG`^wFjb@tN`HZlFkNf@mSbRiDphAvSxo@dd@f|@x`@bjAjJf^dDhb@dTjUwAvEzBvLnOnN"}}'), 

	(25, 7, 204.18, 0, 303.81, 857.54, '03:23:48', N'{"distance_matrix":{"status":"OK","origin_addresses":["G5QG+X39, Av. Cabrera, Uyuni, Bolivia"],"destination_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"rows":[{"elements":[{"distance":{"text":"204 km","value":204176},"duration":{"text":"3 hours 24 mins","value":12228},"status":"OK"}]}]},"directions":{"overview_polyline":"jc{{BruzvKzI}GiN{M}QsP_HcQoLye@uJs_@mc@}kAsb@wy@yNkt@hCm`AzSoR|M`@uQaQtHic@mJ}\\yiAwNspAcp@yl@iHgUuKaJoJcImXo]kb@nLcFtHmUlM{VqLgUeBmU{R{FuNp@^aWzIyDtI{TbGyj@f[qRvVsl@xPiR`p@eb@lUaG|QiCeBgS`e@dExYwNlJ{[`e@gRxc@yt@oFoWoA}]kRwy@oCs_@|Gyi@mB{Voa@wQee@{Va]ub@_kAuqBif@yq@y\\mQm`@aIu[_e@cvCkxA}_EoxBsvBoiCqgA{cBvMea@qV_v@}^wh@qk@qd@{T{TkBog@iPw]uWcN{lAgXcbBmNq}@mkAia@ksA_k@}r@oEq^ce@}m@g]ex@g]oa@_d@mYgJcSwNe_@k@a[ws@ghAiZiPip@uL_`AxJuSeFwNsa@y_@kr@kXaX_I}SfFqd@fHwNi^aLga@cHmu@dDok@kq@eCya@|DfArCbPxAoe@|SkIcJcZmEse@{_@gY}i@yPcQq@sKuEIaEyLgQv]cZ~KcLpGkWoJ_M_XQem@|ByImMa^gIuO_Ja@cO}i@aQmj@ik@}Ry{@{OcaAgImSx@kk@w|@gl@gUob@cW}TcAub@kEcVxNmNea@op@_U}o@ePoNmk@|GqWh@sYtD_mAtHsaBpf@c`@nAiRiH}WsEub@tH}_BjN_gA{Qo|@eF{WxIkWmCoWxEiQgH{c@eEmlA_MueA~K_[_HsQwOzBaRwCq_@~Cea@{Ck[bK{NzCmO{JiFogAdAuoBfFyvAqCg^{\\}`Bwz@aaAqX{[hB_L{KmHjCwZoSvEs\\pCmqBMur@k[o]ia@sSzB}UtHiVmN{d@iCch@_[iVyLq_@yYiMsb@kp@uq@ix@qMs[fL}UgFw]aR}HoYaSiEgxAgd@wr@nJw]zKgb@aAgOiJ_`@lSye@}H_c@~@qb@}@gc@mTab@qNxA}MgRkGc_@s[ce@mm@mY_[_TiMxEa@wHpN_WeFhELgd@oEgRcMwDeEaK|LuIuGgTqTiEuU`Bic@kM}TfFqPgIGeU_KeZsg@}X|@}ZyCsXb@gq@yEmC|FoHiJlBvAeJ|e@gJmHgo@fOaQtBoJc]\\cw@oWmYgO}AeZsm@gt@aiA{_Aqa@e\\xDu]yEoUgp@eMgQlJyOoVmo@gO}v@kJa[`Dq_@iNuw@g@u}@{Iyj@sIfGqLy@aQcIkO{PxF_JsKq]lOgRiJmZcZ}GhBmDmMqr@rAzHqKt[}rAJQmDuE|Ci_@~FaQqO{BuCuSrCkKeGsF"}}'), 

	(7, 24, 253.18, 0, 376.73, 1063.34, '04:04:26', N'{"distance_matrix":{"status":"OK","origin_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"destination_addresses":["calle final, Tupiza, Bolivia"],"rows":[{"elements":[{"distance":{"text":"253 km","value":253176},"duration":{"text":"4 hours 4 mins","value":14666},"status":"OK"}]}]},"directions":{"overview_polyline":"`}ovBzjipKhE}[x[wFdu@pCnb@cPx^ia@lc@uItn@eEz_AbLd\\oMtIzMzk@lo@xb@f@fRvAdHlVj_A~Gd~A?|eDeFlh@gBhm@gSrlAuf@d`AgQ`o@dDf~BnPvlEeVvd@d@jn@qQ`r@a^|f@aj@EkQzR}KhTyW~^w_@bf@_Odg@_Wvl@lDt\\_Hpu@g\\Ow\\uGqh@t^iaAjdBcaEfVwfB|Qyt@lc@km@tk@qVvkAwgA~Iaz@nC_mAhPo\\xNyDd^iBl{AgFtjAIrP|FrSpRlZr@jj@kP|JnMxO}C|\\kMfPyYjYyO`RaTxNiMfSx@r[iKbi@]rYyQ`MzDjL}P`\\mh@vL{a@dXyTh_@_Tju@[hjA{Bno@eZx[{r@bLuHhOaHmE}x@jJ_PbS}Ez|@}DjT_HhRlCni@oJ`OaPn`@gBbc@|PdWmCrd@Ghb@wC`k@bFfd@nVrcAqUxkAhF~nAoGd`@cK|XbQ`r@rMb\\o@tQnZxg@df@hjA`r@|p@xGnx@wUviAyDnh@~L||AbDx|@tJbpAjDfuAgI||@fElk@tPtKvRjVhHdk@zG|bAtCns@vYhWtk@nTbSvd@d{@vd@tQtOzYfDzc@~OxHf_@e@ne@FlcBr^f^bp@zr@p[bc@u@mDoTj^jXpBdN_GzI~f@t[p]jb@zk@vYva@l[raA|]vXvXtXxHtlA`s@bzAlr@xt@lUlHfIuDhKjSje@yJbYbM}Gbe@~CxXpAxg@}RpKuHbWbEzmAb@jd@mJtXr]|jAlRfzA~\\rn@xKp{@`D|q@lGlvAuSjq@gCx\\`EndBrKhw@bFnv@}Dfq@@paAuLje@aKl|@jCt|@eJpjAiBhvAwBt_@kEnm@xJ|m@kBfr@vDfzA_IzmArMf[`a@nb@{Wxz@sGxcA}B`kAwE`q@\\hg@xKdm@|Nzi@~_@b~A`\\lz@Sdf@iStv@sSdbA_GdpAtLhgAdXnnBgHr|@ed@fT{AvSi_@dx@{Mbm@sD~_AwPtJeZ|p@iSxw@mAjd@jFr_@aFpy@yr@|rByJtn@`Kfi@sIlt@nLx|@oGr]`Tff@a@tmB|EnjAmEjOih@~HiMcNcSeCqPvL}P|OgSoWgQsDcc@ryAt@t{@k]tbA{LlYcLxs@jJjdAtTd|Cjm@hgAvQtl@cGrw@eXdUiC|R`Mx}AjbBjsAdgBjZxcAje@db@xh@pa@ha@fSpNzPnPeFrYnEpl@zJ|rA`W|yAl_@`f@x]zq@jIlk@rMjRxWsFbZxXja@dg@x\\fRtThc@jHno@bCb{@uNfj@pH~f@iLyLpO"}}'), 

	(24, 7, 253.26, 0, 376.85, 1063.69, '04:13:14', N'{"distance_matrix":{"status":"OK","origin_addresses":["calle final, Tupiza, Bolivia"],"destination_addresses":["C. Bustillos 682, Villa Imperial de Potosí, Bolivia"],"rows":[{"elements":[{"distance":{"text":"253 km","value":253260},"duration":{"text":"4 hours 13 mins","value":15194},"status":"OK"}]}]},"directions":{"overview_polyline":"lj{aCjhbpKrKsRyg@tOwk@eKwx@fRocAcJig@g\\cf@_^uTa_@bGyXyUkYui@uJmq@cJsi@k^qs@_Jwe@gTsqAkVgj@gNoYVyPjBgN{Pqa@sTcKcPod@aUk`@mb@sWe`AgwDqmE{P{F}XxEyt@nXcj@rCqyAqZerCag@_qAaWg^gDo[lLojAdQow@vWq}@cDuRtD`Hvf@dUpMcVvUiHrP`O~XgF`[wOlc@qlA`DmmBmF}g@Nc^cT}y@|Hox@gK_h@~Gao@aHosBtJav@br@y_@fD_e@uEyz@|Amm@rUyMhXk_AlN}k@dF}{@xUoM`WyWhC{~@fb@amBjEihAcVikA}K}eAxHw_@jRcXKs`@|Sq`AiAsyAq]ii@a^}j@uM}h@sKiw@TehAxD_dAjAav@zJ_OxOyU|BeY{`@moAuKeyAlGidBsDei@kF_b@xG_xAnAutAt@_z@fGar@q@{r@vLemB~Ngq@vAi}@qF{w@yJ_d@j@i]qFw~@zF{l@zJac@Oyh@_D{`AmCcj@aL}gBw_@_a@gAe]wQsToWkWhMg_@wA{_AsAwU}B{JzIkg@hRqWa@{d@}FoKzEtKs_@yJuKqEoTxAaL_S_Iin@yT_~A_u@qjA{k@mr@_f@qfAq`@ofAkt@}]ea@_d@y[fJkIyJ}QaZgRpDjVqd@FcUsF}f@qd@}Ugc@_bAeNm^}KmgAKyKgM{I{d@kYm]k[oTo`@go@}UwXo\\on@or@wP}jB{Mwf@_^yg@mN_iAgAaqApDolAeCqmAsJchAeDih@qKgoAdHuu@nQqs@}MwjAur@es@u{@moAwKwZ_Oi_@|HuxAvIcaAeH{dA`Umh@uXgd@uDig@`Hqb@sCuVhCab@mOo_@vDoOxOij@bJqQyDmT~F}bAdDeXpZdGrz@wQhCgKjNi_@nq@cx@bXw_AlByx@lBw[pRyWnUyObf@sWne@kMzMuL{D_\\`Qug@lBsZtJwR_CcOtQaRtP}YhRoRxVe\\vLiP~BeHoIyk@dO}YiCgSaQsRuHskAPc}AjHg^`Am[fi@{@hlA_@|\\qTnd@iiA~_Aye@~Rwf@tr@iLlp@cYfiBalBvoEkSdo@~H|h@y@pZgv@b\\o\\lFqm@oCmnAtg@ws@ly@qRbLVpP{g@fi@sx@xb@_tAjK_hB`MefBnIwaCiUgf@WsbApRckAnf@oq@pTqb@MixAzFqoA`@kzAs@i}@uI}GgWeUv@k`@{Ask@wr@qIeJka@rJk_AgJcu@lH}NfIkHm@m`@rd@_LxT_PxTCjN_l@o@ym@uK"}}'), 

	(24, 23, 89.67, 0, 133.42, 376.6, '01:25:39', N'{"distance_matrix":{"status":"OK","origin_addresses":["calle final, Tupiza, Bolivia"],"destination_addresses":["WC74+79R, Villazon, Bolivia"],"rows":[{"elements":[{"distance":{"text":"89.7 km","value":89667},"duration":{"text":"1 hour 26 mins","value":5139},"status":"OK"}]}]},"directions":{"overview_polyline":"lj{aCjhbpKvOuGcC}IdJqCjPK~Gb@rR|CtJ~EpMfE~ETpIk@tOwAnEeC~LqKpJwHbCmGzAqFzFiGfH}GbJkD`IyB|DUfEx@jMnF`OzC|HUdExBvHjDdUvAlHCbLhAnTjFzK|AfDUrF_BByE_A_LbAeCzCuD`I{@rIHfCOr@kAz@}MPiGFyDtBoDlBqHfDwAtEx@lGbErX~@`C{@jC{DpE_CxDsBbF}@dDV|F_BtBoA`@eBq@{AmGy@uG{CmCwFi@kEaEgEuE_HgEsFqCkBaCqDaEyD_@wJg@oIu@aCiFkGsIiKoDiEm@kDlI}b@nB_H`GkEbDUrGb@pAoB^iE`CkDrBs@pJgAdLdAtCi@jAsCOoEx@oGAuDf@iCzK}AdIyDdKmGdFMhHmAnEaArCqCjBiAhF[pB}BVuIqAog@PaEbCeE|IaLtHmFdTkO~H}DlG}AjKq@|Mr@hEk@jEcE`I_F~AeBfAsEp\\mRd\\gTnJaSzCyEbAuFzA}BdBaE|@qIvAiEoBoHYgEnAeMVqLt@yC~FcCtBcBxAsHlCcDnCaCtByEjMm^nCmK~GaRhGwRpGcNlDuIvAyAfEcAnHqCfZmClI{DnB]lE`CdE`DlB~GlIfBjR|@zRrAtPZzVKja@FvG~AxEy@h\\mKpDYxd@mD|`@gCvHn@bFtCfIdCrLMxDNjHfB|HNdJqBjW\\`IIjJmA|Mq@lFv@rDJ~BqBbCyOzBgDhCo@xI|@vVdBxJxB~Me@`Fg@fGwBvHcB~DsCnDyAxL_BhI{@zRiG~JiBbHa@tDw@jEoDhGwB~G_ClHiFdQkL`DL|EdFdB~BrClApC@tDcAxU_HnBVbAjB\\pG`BtCbDBhLgCtFo@vNsFbO}AfHZzDg@nEmBfMmFnY}FjcAuZbW@~ODx[iC`VoBnFLnb@zGlKe@jPgExo@iFxq@cEbOhBvBLzCy@|PaHjJkAfgAyHfc@kE`TeDdMMx_@j@vUo@v`@gKjn@mKrOuEzIaHvGaLtA_FhCeIlI{GfRgS`P_TpZeS~FcCzM_Czf@aJvk@qLtUqEdLiDbm@}RzZeQjS}KnN}LhXyVdHcEhJqB~IYdJPlDfCtPtV~rAnoAxd@dThXzLlIlC~f@zB`v@xTdbCns@vlAf^pMvD|MbH~G~E~FdIvFrGxJ`F|WzM`DvBtAtChDrFvHhDbIpKlJnEtoApHz`ApFzRlAhIvBtl@lZtc@fUrXfQjLjHrOlFrf@pPx^hRxb@|Rvk@bLRr@~GZp\\]zOi@jDXPCBUGIBiCfEPHkBJoE"}}'), 

	(5, 4, 331.95, 0, 493.94, 1394.19, '06:16:41', N'{"distance_matrix":{"status":"OK","origin_addresses":["Av. Juana Azurduy de Padilla 279, Sucre, Bolivia"],"destination_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"332 km","value":331949},"duration":{"text":"6 hours 17 mins","value":22601},"status":"OK"}]}]},"directions":{"overview_polyline":"rmdsBtsimKe[mE{z@sc@wOqa@yr@mq@M}r@}l@{]kS{QbVq\\lGcs@iRgT|PkRfYwRtTdd@nTiAbKcn@~JseAaeAen@aB}H~TsXaNnAuH_X}T}HkFiOsWlEeg@b@sSaKiv@g[eXkIi@if@}x@{]i}@ud@cSww@|G{y@cWke@y_AyWmVxCmdAzJsQyLaObBsxByVad@oEck@bd@mXjAah@rk@mXtu@qrAtq@kk@aUy]qeAeu@fBiZwc@yzAeKk}@zk@_zAgXuVce@mTtTak@zh@o{@~Ds|@nTeSr_@_m@rD_fAnaAgc@hu@kgAwF{d@x|@{_@v@qpB`S_eAdGmj@wFicAkDcUr\\if@|B}[dU{z@_H_X~]cm@zH{YfN{J}NpS{`@yOwRih@kj@{Mwd@vC}^c^qSqKoWqS|I_mDfgBk`B|XayBSylBe@kg@`^oVta@gnAfXogAvt@{x@rIggDpx@oxCb_A}nCdSyfBnVwo@vZoo@kAarAxNg}AaIorBrDsyB_e@}jAjEgr@wWiuA}Ek\\uTm_A|KsqAoDo_@gc@tByf@s~@q@yt@if@ss@{QqpBQqn@zn@ux@pc@gkBjh@aaAxi@dOzBoNnM}o@fZowA~fAybC|qAi`GdeCwqFlmAm|@sBap@vLuLePsZhJcm@fl@siBvh@obBt]cp@|Bm`A~Sqp@qKgYqg@y^nPlD``@pd@laAre@vlAsFhc@ox@jWsn@gMyZkOmwBvcBic@ra@vJuFhO~Q{JeBkg@zk@wgA~dCae@ny@oHzs@hEvh@}UyE_Ijd@uZ~^cEzvBu|@ph@Yxf@{YdC}CuVoB}UwMr@Nqb@eKxQsaAdmBcs@x^{c@zU|UU{C|SoIgAae@rdAg{@xWuw@mVs~@fAyVpVkd@eAydArXcm@~Ta\\zf@yeA|yAoxAj~@ifAr|@idAzuAo\\jsAgtAly@ei@~Sm`@~`Amt@~kAghAjgAwtAd[cYxsAgd@fnAgOnoAc`BbwAsm@xHe`A}JkqCmUam@~@mu@x[|v@fvCjk@l}BrVvQqB~XrZd[|f@pBmSdi@j\\zIxOtQ}GrY`i@|`@a@rHck@?x@lF~UjMq_@`Aom@phAwh@`iCky@rjCmkAjgBoc@hd@cc@{@ooAuMeTuBkApdAs@rwAxg@hiE|^|{Brm@d_FsErgC~lAt{F_HtiEqh@j_FoUrk@ie@lE{zAxZqm@o@mSpVad@gDgd@b\\{_@d`@kHdj@ix@`Ucr@xl@w`Abi@gvAbkBqmAvx@yqBxRikBpOaR}H"}}'), 

	(4, 5, 332.67, 0, 495.02, 1397.23, '06:21:40', N'{"distance_matrix":{"status":"OK","origin_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"destination_addresses":["Av. Juana Azurduy de Padilla 279, Sucre, Bolivia"],"rows":[{"elements":[{"distance":{"text":"333 km","value":332674},"duration":{"text":"6 hours 22 mins","value":22900},"status":"OK"}]}]},"directions":{"overview_polyline":"vkciBrixrKeLtSfFpGt~@eHtCBz]uInvCsc@hbDccD~tBqwApp@kQxNya@t_AogAj\\jDtQ{Onw@yCliBc^bb@wKnVq|@r\\}nB~F}rAeFiz@nN}yBwgAosEwK{xGuhAqwH}]_~Gr@e\\`e@zD`g@hFte@|Erj@aUzi@eh@vrAqfDfp@enCxu@epB~_@eJi[gRjz@gAiq@q`@|Kso@ij@oFbSug@yNuW}TpOs_@{[sd@s_Bix@icCoWcqArDs_@l_@iLht@`K`v@kIfqCpc@lkB{i@rk@mj@|XquAzZuoAzLubApi@wV`cBqj@vaAeyAvn@m_BnsA}o@fx@wgAjp@eiBby@aw@bpDgtCl_A_mAroAmn@bhAkGty@sb@loBvb@zf@ew@|]sm@nLdJ|OiVyQwEnjB_tAjk@q`BkBdd@nLzAfNfi@z^eKlNsi@vc@sUpLam@GiaA`Sor@dL|E~AyZvQMI{|@tMou@|kA}_Cbn@ow@nMy]zP|GeHqZyV|NtfAilA~bAop@th@mCzb@jOfo@V|k@od@cl@_eAa]_iAeMw\\pHa`@rh@zKd`@z_@bw@eQtkAxEtEeW|a@kH`q@aAxm@qO~v@uWbc@oe@hb@}XlU`Ill@gNlf@xNjfBmXt}F{fBxeFk_C`jBekAd{Aqw@fVy[fQwApnAuv@~t@oKlr@yq@js@oMfc@ui@zkC|Vvd@bf@laApCvXb_AduAl\\bv@yWrf@lLdrA|Ebi@jf@ncAgIphCt\\joBz@deBzEnz@dCtdAuQbc@f@dtAqg@`}CeMzeIyvBhdCir@ztAky@|n@qLbRg^fpAeIdeCjD~mBsMhaDujBll@i\\nElOji@zr@{Cf_@tk@|q@~SpS_C~`@qDdPb[z@`fAmf@z`AgIx~@{[lSkEhR_Uxa@tLnl@zGvbAhBvr@}P|eAgBhd@eKra@yo@rqApBh_@yn@pfAoeArhAkd@r`@me@lbAkCfZ]jVug@hPuEjR}ItHvUhp@n`@nh@rBlbAyf@lq@yEnb@zFhh@t[zBjO~T}If\\fLwBfT~QpZ`l@hm@fjAkf@`f@_s@r[up@ve@yH``@ko@tq@w@ldBdWz]iC`P~Oh_AzC`c@yWl[pUd_Av]mEzs@}@zhA~f@d^l]zIpz@z[dRtz@de@MfRlShc@vFsHnGll@_Dhi@~GqHzMrO|Ef[~Tab@d]jlAz_@dHzc@{Dnb@wLpt@gQpFuRmb@w`@tC_G~a@vKhNoAhl@w_@bY`Idf@`c@C~OlRzW||Abg@bXeBpOzjAjt@nWiB"}}'), 

	(4, 11, 13.6, 0, 16.69, 43.51, '00:25:52', N'{"distance_matrix":{"status":"OK","origin_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"destination_addresses":["JP4F+H68, Tocopilla, Quillacollo, Bolivia"],"rows":[{"elements":[{"distance":{"text":"13.6 km","value":13598},"duration":{"text":"26 mins","value":1552},"status":"OK"}]}]},"directions":{"overview_polyline":"vkciBrixrKkBPwEj@uD^XrEf@nFPrB\\lDr@dHXxDADENo@|B]rAQn@C@IFSr@EZQf@KJAF@JJLP?BAJDzCp@J?FArB`@zJzAlEb@dALtD\\pAPDDDBj@XRFLNHP?PEtACtAGjE?fBDhAGjIOxHUrNUfJKzJOxIM`KY|MK|FYzTCpAKdDS~NSvLQxKG`DYzP]dVUbJMrLUpOWjNCpDIlBInGAlBGhBMjK]hRIzG]`Se@n[YfQMfIOvAGPDTBjBGtHCvNCt@G^Eb@BfARbB`@fXFxGHbBJbAFl@V~G~@fSLlC^vERzFTjFbB|[T`G`@rHHvB`@vIf@dL?h@@h@EDCH@X@B^vGn@pO"}}'), 

	(11, 4, 13.42, 0, 16.48, 42.95, '00:25:54', N'{"distance_matrix":{"status":"OK","origin_addresses":["JP4F+H68, Tocopilla, Quillacollo, Bolivia"],"destination_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"13.4 km","value":13422},"duration":{"text":"26 mins","value":1554},"status":"OK"}]}]},"directions":{"overview_polyline":"bediBruosKJ~BPrBBV@@F@F@REBCBCQaDYoFS{FMwC[_GFKBWIQEEE[_@gGUuFc@kI{B_f@c@_JWyEu@sNMuBq@ePS{E]cIa@yNWmRLoABa@?k@KeBEiA?gBBmJF{HDmA@]DOAOGm@Cg@RkJ`@qW@aBT{KZqSJyDFaFV_RPuKXmQLqHNqKF{AReLNoM\\{QNgKZkTh@{ZV{QZqQDcENoHTuRP}HNgJTiOJgFZsN@{HF{DDaBJmABk@JqF@kBDcB?mA@c@KoBGcAKc@GUo@qGqAiLYsCQB{E\\_@cEcAkLc@eFe@uEK@iHx@"}}'), 

	(4, 12, 14.43, 0, 17.71, 46.16, '00:27:54', N'{"distance_matrix":{"status":"OK","origin_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"destination_addresses":["HXV6+H4P, Bolivar, Sacaba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"14.4 km","value":14425},"duration":{"text":"28 mins","value":1674},"status":"OK"}]}]},"directions":{"overview_polyline":"vkciBrixrKkBPwEj@_@kFo@aFw@[eCuAgE_CmCwABI?K?OKY_@Y]Kc@AE@KJeCoAoD_CDQFc@AQI_@O[WW]Ma@CWBSFYPQVK\\CRc@RuBTWBCCKEe@Cy@MiAk@MGOYKa@UiB}@gGy@wFeBoKoB}L[oB[qAYqBYqB@q@Mu@YqB_@_CS{Ag@gCi@mBq@eBe@cA}DmHi@sAQs@QcAG}@A_A?oJAaGAmAD{@VkBJ_@R_@h@m@RYLe@@K?m@FSHO`DeFv@sAnEmG|BqDnDeGdB_DjAeBd@s@lAyBh@}@V[n@k@t@q@HKTu@F_BJq@ZaA`@uAn@qC^qBbBsN~BkRrAkKdD{XvAaM|@cHdAqIn@{DRmANeB\\{B`@_ENoBpAyKf@_EbAkIpAwK|B{Qf@wCb@sDZ_CLsAHuARsBbCsRtAeLHu@TmAZoBNqAp@aGDy@D{@ZsCp@wF~AgMt@uGxC{VZyBXwAf@_Ef@{C~AgGhByD|AyCjGqLfF_KjC_FrDoHb@oAXqAH?HGFK@[@QLq@l@cBd@sArDsKdBwFl@mBjBl@dBf@|@{BFSb@qBrBkHjBkHXaBXkB`ByIdBj@"}}'), 

	(12, 4, 14.81, 0, 18.18, 47.39, '00:27:19', N'{"distance_matrix":{"status":"OK","origin_addresses":["HXV6+H4P, Bolivar, Sacaba, Bolivia"],"destination_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"14.8 km","value":14809},"duration":{"text":"27 mins","value":1639},"status":"OK"}]}]},"directions":{"overview_polyline":"tqfiB|iarKl@VaAxEaAzEWzAeC~MsBhLoLsDQEK^c@lAaBtFwCpIOf@KNIBMBEAGCi@IYGCpAGtAMhAkAzFm@bB_AfBaB~C}IrP_BdDqBzDyAlCo@zAwAlC[t@gAxCk@hCm@zDYvCCr@El@g@hEyBzQcD~W}@pHWbBa@xBMbBS~AWbBObBKbBYjCuBfQwAdL_AjGu@pF_@bF[lCiD`YqApKu@~Ew@vGa@tC}@vGe@dDIrASnBeCzSwAjLeAxJy@pGo@dFcAdIm@nEg@|E_BtMs@`GO~@o@rCeBvFgAxBgArBqBtD{AbCwCbFkFxI}HlLkAlByA`C_@z@a@z@Uv@YfAU~ACh@CrB@pC@tG?bFHnBPfATbAZr@hArBpBnDfAlC`@jAj@vBd@fCp@|EVrC\\hCf@pCtA|HfB`LtC~Qz@rGXlBP~@HXNLFBPARMVMTEf@EDCNI\\CbBMfAGNd@NTTLLFJ@LB\\A\\I^WJMDGnD~BdCnACFALBX^`@PHd@HZEHEzC~AxDvB`@OnBu@b@EdAMvBWlEg@nAhLd@`FeBN"}}'), 

	(12, 13, 56.12, 0, 68.9, 179.59, '01:08:28', N'{"distance_matrix":{"status":"OK","origin_addresses":["HXV6+H4P, Bolivar, Sacaba, Bolivia"],"destination_addresses":["F529+P54, Punata, Bolivia"],"rows":[{"elements":[{"distance":{"text":"56.1 km","value":56122},"duration":{"text":"1 hour 8 mins","value":4108},"status":"OK"}]}]},"directions":{"overview_polyline":"tqfiB|iarKlLjErKfEvDNfEBhBOrEy@x@Uh@QfA?pBd@jD|@i@pJOZ]bEa@pCo@~DWdCS~I[|KUpF]`DoAzEWxBq@rH[fFCjDJxHOdLJt@Q~E[vI_AfT{@`PmBnX_AbU_ArO]|DAvAFpBOvE]|C]|IWnHFtAPlEF|DRvD~@|Dx@zBp@pDJr@LlFd@rIHb@d@rEx@dGPdEf@pQFlETxELrEf@lERxAb@dCn@`EdBxFb@`A`ArAzA~@dDhAbIvBnApA~AnCZt@F|@NfALTlAr@xDbB\\^h@z@nAdA`CzClAjAxAbBXnFJpF`@vOBRHUnCwAZKrEKz[q@~KShGSnD]lNwAlNuA|Gq@b@Df@eG|@LlECzHSrA_@vDiBKu@~@eN|OZlHHx@|AjEzJn@z@r@DrAUjCgAtI_EvQmIjAi@pAnIfC~OR`HEpGSjAA@GFCFAPFPz@[jFiC`BcAjH_GlB{AnD_BxGcCr@e@fBcBbBgD`@eBPeCX{Bb@aAhAoAtDmBfF}BnAw@hAkAtBeDt@gApAm@tAUfFKbE{@jJMlDcA`Bs@~F{BtTiIxDwA`As@fAuBt@{Ex@_GdA{JZeP|@mEfAqBfC_ClCsAhLcDxBcBl@q@hJoNjAyAvCeB|LkFfCm@zBGjBNvI`D~@VbDVbHPbAS~AqA\\}@TsDXkB~@iBj@s@nBiArBw@bC{@rDu@tEa@tJRlCp@|CpA`Df@lDOzG}BnOkGrGeCtDu@`He@jJUpGy@vEw@bTiEtCa@dDCtM^fDa@|Bu@lBeAtBsBbCeDzEkEzAeDrBuLjCiOvD_SpFcXrE{P~AaGrAiH|AwSlB}OlB{L|@eHV{DG_@b@wGbBua@t@oRK}Cy@mCgCaCmBoB}@wAsAqD_@wC?yDp@eEhEgU`GsZx@oETkFD}b@@eKPgF~BmTBsCc@{My@kRg@mGsCyS{@_G{DkWWoC{@yD}C_KkBiFcEoMsOo]uB_E}FiMgGmNsAgEwAwIe@yEgA}SUkIEgLBiGb@uPnAyTbAwNjB{ZNyE?{Lq@wP}BmWeB{QcBw\\sByO_OuaA}Hwh@yIok@_VohA}AaKi@cF{@aPk@wN_AgMmC{RiJus@qRgyAiAqLEcHb@c@j@WjDu@p_@mIhi@qLvh@mL`\\eH`Cq@bB]\\y@rDkJ~A}CnFsKzBcEpByCZULIzC]|N_B~JeAi@qFyAiNcBuOi@yEVKt@]|@UDu@B{@"}}'), 

	(13, 12, 56.41, 0, 69.25, 180.52, '01:09:26', N'{"distance_matrix":{"status":"OK","origin_addresses":["F529+P54, Punata, Bolivia"],"destination_addresses":["HXV6+H4P, Bolivar, Sacaba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"56.4 km","value":56414},"duration":{"text":"1 hour 9 mins","value":4166},"status":"OK"}]}]},"directions":{"overview_polyline":"lnbjBfzxpKIpBsBr@WJh@xEj@pFbBlOvApNkU~BkI|@AOKK[L?NsDfGgFjKuChF{BpFoA~CqBfAqBv@sUbFgYjGeXfGedA`UcH|Ay@Cc@ECt@?tAPjF`@jFvCzTvMvcAjCfSfGfe@jDfVn@dLT|Kr@jN^`DfA`JzBnLlLpi@pF|VvEjZjG`a@lBvNjOhcArC`Sv@nLx@fR`BzQjAhMhA|OXjQQbLcCr`@{@jMm@|IWrG[pLApT\\fMlAhTd@~Eh@lDlAzE|BxFrLrWbAlBhInQxEhKfBzE`GvQ|CbLp@rDpIfl@tAhLv@tLZrJ^hMItCuApMs@hICdHG`j@OhDiBjKeBtI}I`e@QvB?tBb@xDXlAv@dB|@vAlBlBpBlBb@r@n@bC?dEkDb{@BbA_A|ImBfMyBnQs@zHg@jH_AxGwA~FyFlTkG`[oGn]{BtM}@vCsCbDqBjBuAlBeBtBuBtAoB|@iDl@cBFiKYoCC{D`@{IdB_JdB_Ev@_Hz@sITsEPmCXwBd@uKhEoIbDkEbBwDjAyCF{AQuAa@sDyAwA[yCGuDEyENwCb@cCr@uFxBeBnAoAbCs@`Hi@lAsA|@yANgHYeCWcBo@sCkAuDaAwCEcC`@oJ~DyEdB}@n@}@pAkFvHwCpEkBpBq@\\gErAgCp@aAZgDxAeBzAgAtAa@~@Q`@u@pDQnNeAxKy@pFm@nEs@tB}@fAsDbBmMvEkO~FeE|AqD\\cHHwBj@eIXkBx@sC~DgBxB}@n@cCnAkHbDwBxC]xBe@lEy@bCyAtBuBtAcBr@sHrCiCbByCfCgF~D{At@sD~AQg@DoEMqJeB{KmBaLIiAe@@iBp@oHhDiIrDoGvCuClAy@Jc@QwB{EkBkEi@kAo@e@wBEcGC_GMsCCuS_@sLQiZi@eUe@mCEWDeA[yA{@gBgA}CP_Fp@{B`AyA`A_@|AYxCGn@kBDwN~@iBNKPgAb@{@y@oEcFqAcAe@w@w@q@yDaBu@c@Qg@_@iBsAgCgBaCi@[qCk@{FgBoBy@qAkAq@mAoBmGg@oCUoBKkBOmAc@{DImBWeLSyJc@{Ja@eGaBwMe@}Mk@oDi@kAy@{B_A}D[uJQmEGy@BmB|@uS\\qD@kDG{AL}AhAwQ`AsTj@kKt@eJfA_Sx@wPz@_Vt@gIX_EGuBa@{DKkDb@wG^yEd@cDjAkEb@cGd@_MFaCXkKt@cF^eC^wEL{DZwEyAWeBk@aB_@gA?oA^eCf@wB^cBHqGEuBSqB_AwJwDICj@gBt@iC}Ac@yIcCeAzEdBj@"}}'), 

	(4, 14, 160.23, 1, 250.34, 737.04, '03:45:59', N'{"distance_matrix":{"status":"OK","origin_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"destination_addresses":["2HMM+88 Villa Tunari, Bolivia"],"rows":[{"elements":[{"distance":{"text":"160 km","value":160227},"duration":{"text":"3 hours 46 mins","value":13559},"status":"OK"}]}]},"directions":{"overview_polyline":"vkciBrixrKcJmDo@aFoO_J_CcAsNgIqHbAgJib@gU{`At@ke@df@uw@jm@qwEr`@e}Cla@i{@Bkl@|Cob@pOww@xMe|A|@cs@vIws@~@_s@qX{jAL{Q`RqT`]ac@nd@}k@hJwW~Ayh@U_SaA}DcMkB{OsBs@wLrKgJ_CuM|CiKzTH~HsIaC{RgHwMpCcJpPmFbTs\\sBaNkWyTmDuOnCoUrFuNwBiLym@{\\ow@eeBiOqBcI{JcJyq@yWqn@yJ}g@yHqrAgFub@\\wSoKwFiTpLmTfBy`AnAg|@dq@opAtiAkwA~oAe^j[cWzLad@uDuOf@aF}LbGsa@eFyXaEkBgKrGm[fTqU|ImInIkSzAcp@pA{VtFgy@tPmd@zHqUnRqU|X}PnLwg@rb@ea@f[{Tc[kQmHcTgCoJ_Kod@Vii@lGmg@f[wc@aPgPaI}Up@aZvKeQdUuL`LeG~HuIAi^uE_Q`Dw]bIuPvEse@oBkGuAbAeIx@eMaK_\\fAgKtN}Fvd@mAlZuKpb@yRhL_GtGmOlLuKjKbAhZ}ExFwV_AyZpC_TwBoIiHFqL~MoJR^sIbOsMpNqEvCiKgRyCwd@gSsBqH`E{BpJkMtA_WtE_ZjCqS~J}ZhGcYpSx@pJ{B~FaNjFoUtIoL{JvAyWq@uMYeIwGaGcC}[WuNXiIyFcEkQyGyP_B}JlFkRiN{[jWyO{L_Mkb@uGiV{A{MgBiAeFkK{Tk@sMgD_MoIiR}D}UfFsS}BcHdEoBlNaMnKwKpPyB}ImX|NqOnDkZfNkDbVwLwN}NmNmJxHsNJ_H}FmC{VqJob@gWe^mMaJeAeZkDsQBiTmKgc@Dyl@i^gGoa@tEuOiCkH}SiCsLyEnA{JxHmOpLtFdCbJlN_AxOw@rDyCeF{C{OoAkIwCmA_HnJnEpM_JfEhEpAcD}MaIiQuKiWiEuk@{d@i^wb@cQyR{U?sr@cp@im@eMyYaA}\\kIsQ{OuEmEwFtCe_@yGiNaMkUoM{HcZyi@}VuRuS}I_NiCeS`BkNuFiMfA}OmH_GwWpCeU`K_k@|Nga@nUon@ja@iVyJg[lAc}@a]a\\q[gDsK_PsHcKaIiBkUwQ_]gRab@_Pwl@lAe{@n@wdBbPcHpKuNxGkf@i@uHwT}L{IkIjE_UxWux@bP{k@`S}Cf[pGrNwGnBwQ}IkNaCmTKaVhKy]nTcs@~E{OoFkRiBqU~Fm]bJwc@lLwLdCmSbIwdAiMg_Aol@sqCga@kaAil@seAy{CgqAcKgLcIsPqS`IsEmEsEiHmDcJyCgG"}}'), 

	(4, 3, 471.56, 0, 491.17, 1226.05, '09:08:25', N'{"distance_matrix":{"status":"OK","origin_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"destination_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"rows":[{"elements":[{"distance":{"text":"472 km","value":471556},"duration":{"text":"9 hours 8 mins","value":32905},"status":"OK"}]}]},"directions":{"overview_polyline":"vkciBrixrKwo@{b@aj@abBzg@a~Ajm@qwEr`@e}C`w@}dEn\\ayFqX{jAnRmg@pbA_pAhMqaA{Oi\\oQkPrG}XxY_K|Do]uC{Xte@ad@_[{c@]ef@zB_\\ym@{\\ow@eeBmYmNcJyq@sc@owAyHqrAyQe_AqkBhRwmCz{BunCfzBy{@kQ\\m{@wm@nYk}Bpa@guB`n@gpA`jAea@f[gg@qd@s_@gOynAdHmg@f[wc@aPeg@oGgl@|a@q_@~Uip@s@avAjLoOaw@|PeSvd@mA~}@o_@xn@_b@bb@u]pAyo@ce@jDld@ck@_x@aX~LyZvXobBhGcYbg@cP`Q_c@uc@d@{|@mMc_@kXkCcp@iN{[jWyOgp@uUog@iLo\\ydAh@qj@tPuY`]qO~C_i@vSw_@bVwLwN}NsDaZm^_XwlA{g@yl@gDkfBqj@{Dq{@a_@_VjVwGrRbHfNmJu\\gO`YoCcE{GivA{w@i^wb@_h@yR}`Bi~@yxAa^on@{Ug_@sh@yi@}V}a@{v@yJsu@}m@rOw|BxgAupBmf@ir@yq@ea@m}@gc@yoAlAe{@n@wdBne@e_AaVsVoCk_@|h@qeBho@rBbRoZ_Nyc@l`@_iBdCgxAv[}eAeC_eCol@sqCqnA_hCy{CgqAkp@sfBRuy@hO{p@oT}s@~DyiBfBsjBheBulAvfA{gBzf@sfAjf@yc@ujAcoC}hAa}Cw[}hBtU_~Av`@eu@nHe_BfEetFpHgbF{]ezDb`AclE`fAu~GjR_xKhcA_dI|G_qBvv@siAtrFacEf{A}fAfeAioCnzAe{Fjo@ykH~fBooFthDebLpoAolErg@i~A`k@a^fjAo`@bc@qOvPyo@hBqz@gNoe@_a@su@_Aq~CtgAmuCzJwpD}EwtBpWkz@`hCs`F`qAagCLiaBcgAubFga@gpBjVieCjt@{jEfmAqdBpzE}sGxoBevCdjCosE|rBktIvZeyB|IsoAlxAgrF`[ivCxlAkuFvRwsBpcAmc@rNqy@tDskBy`@er@ak@wjA}^qqB~Pi~G|^iuEt]_h@zDkoA`x@auAr^}ZbpAsKt[qr@Da`AnSsy@md@stAhGycBavAilBwtCgoCwgAknIw@ayBegAouEwv@kjF}u@ofFsVefBnQo~AsYk~@cjAe[stCopI_c@ojAyAswCzFabCxh@sV`~Aga@to@{[tQu[zBs@dcB{nAhxFiuEx`Ask@bqDab@tgDaa@`hEg}AffAib@d|Kme@zxFpC~cM|C~aDj^rbEflAl{Bre@|TcKnm@r@yHX"}}'), 

	(3, 4, 471.21, 0, 490.82, 1225.15, '09:22:04', N'{"distance_matrix":{"status":"OK","origin_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"destination_addresses":["JR6V+43Q, España 342, Cochabamba, Bolivia"],"rows":[{"elements":[{"distance":{"text":"471 km","value":471213},"duration":{"text":"9 hours 22 mins","value":33724},"status":"OK"}]}]},"directions":{"overview_polyline":"jhpkB~cs`KesCiOevDyfAc~Dep@azE{Gk|TlI{{Eb[knAre@giChaAskEvu@oqEzl@{jCllBu}FpzEinB`~@scBvv@M~aHt_DxaJzm@daAxcA`l@N`oDzbBvdLva@nqCvx@tvCdG|xCjh@lkEjUbjB`u@nu@vnBtjBraApnAgCx~Arj@`tAaUpxC_g@vn@k}ArXoN~o@wb@fYsXpxBiZxp@cL~pAuUjlDgElcEzKteB|^`lAz|@|zA{WzcDi_Ax^iCzw@s}@drE}^laEs}@`|Bub@znBi\\nlC}@jw@ui@jaBacAliEm\\dbBsjAhdC}tC|dE{xDjqFsaB~qBg~@xpCyx@x~EhRpjAvnAnjFvMxpC}wFr_L`MxmFs}@biDy_@fiBGrkAp\\jaA|b@zmAaa@hyAsfAhXyoAvm@uyA`{Eof@~kCeg@fx@gkBtjGa~@b~ColAd`FcYnxE}i@doBcmB||FwgK|iIgB~yAsa@tgBkq@btJ}`@dcLwdBhuGqMlwC~Wt~AlAfsDiE~dAeFb}EaDvqBqa@h|@yVldCvk@fcBnaB~cEr\\do@cChq@_k@dW_Rjd@{VbcA}bBpzAql@xZkL~l@aGfeBvPnzBuIfvAvHffA``@naAx~@bb@dsAzg@xt@vfAlz@d_Che@fqCcTrlBmWdsAgJrsAyM~uAfI`b@cg@fGeU}BkPve@{]p_Bx]xVoEhb@{Z|Y}E~e@RxuApGvnAlf@lbAfg@~t@paAno@zs@jLh\\pKjOeQxpAqm@x_AiXdRzd@hWdy@`hAplAhoAba@f}A``@fbB`w@xcAjfApjApm@qUjIuA|EnWrKwb@n@yRkNqGlYpZxFvIpw@rdApf@~lA|Mfm@nZd`Av\\yBf`@xVzXcb@tSuOvr@aM~Qs[fWeCrc@rXliAv`@pWvw@hOqL~`@rJh}@|Vt`@dt@xDhp@nFaDnRiXh`@cT~MuTlu@cGjm@_R~[bw@b[i`@tf@fc@mD[|m@aTti@wqB~}@__AxNvF~_AhuAcIhuAkMdd@ya@~k@aCxc@hT`i@iVnaAsNlf@dQxk@d_@~^qSnrAcgA|pB{n@l{B}c@vv@_`@xFvq@bChZb`@A~s@eQvkAkeA~|CcpCdkBiPl^YbArf@fHpaAp_AtuDhz@nzA`d@~VdUdc@aIfc@p^fe@og@f_AtJfb@ya@xHkEtq@n^`QkBdy@o|@`xAkc@ne@nMlv@WxdCsa@rpEmDxnAqc@daAo^|vCkl@ftEui@xfAbLpp@fV~oAzZ~Gp^`N_ApF"}}'), 

	(3, 16, 30.73, 0, 32.01, 79.9, '00:41:31', N'{"distance_matrix":{"status":"OK","origin_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"destination_addresses":["Tte. Dionisio Manjon 300, Warnes, Bolivia"],"rows":[{"elements":[{"distance":{"text":"30.7 km","value":30731},"duration":{"text":"42 mins","value":2491},"status":"OK"}]}]},"directions":{"overview_polyline":"jhpkB~cs`KoHTkFTeKV{ELi@FgEVSGwCEmA?y@@kETiDL_HNqENqB@mCEwBOuAO}A[yA][ImF_BsEqAuGiB_Cu@_EmAyDgAeGcBoLmD{RyF_L_DaCm@aCm@{DgAoFcBiBg@aAYsNmEsHuBoJiCoC{@wJoCoEqAiCy@cJkCeI{BqJsC_Cq@gHsBqDoAgDy@wToGoRyFeBk@oBg@uF_BuEwA{JqCk@OeA_@yFwAiGeB_Ck@sBa@{Es@}Ee@uCM}KQ{T[oXa@uBE{GIoFIyTYcHKoGKcb@o@aMS}NQgEI}NScEG}HM}IKiCEyB?oEImKO{FIiIOgHGoKYaQW_jAaBuJGcGHyYx@aQf@yHV}fAtCaMZiQj@{Ub@cBJ]AaDNaCHyCFwFAUDq@GQDcAAoIc@uKQeGIqDQ_KYaH]iGEiN[_FKkFKqUm@qDMoZq@mRe@wJI}GRaGPmOf@yVx@aY`AkOf@kK\\iz@pCmTn@oGLsg@bBaSp@k[dAmRh@{ZjAeM`@oDZ}Ch@cB`@}@XqHpC{HpCc@HmAFQAG@ODQRERBVFNPLJBZh@Pd@^rBsFtBaGxBsAf@g@Ri@sB"}}'), 

	(16, 3, 31.35, 0, 32.66, 81.51, '00:43:02', N'{"distance_matrix":{"status":"OK","origin_addresses":["Tte. Dionisio Manjon 300, Warnes, Bolivia"],"destination_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"rows":[{"elements":[{"distance":{"text":"31.4 km","value":31351},"duration":{"text":"43 mins","value":2582},"status":"OK"}]}]},"directions":{"overview_polyline":"fw{iBtfp`Ke@mBpAe@fBs@tGcCdA]v@M^ED@\\ANKDG\\[j@g@^SxNqF~DsAfE{@hCWxEUfe@}AlVw@nq@}Bp`@qA|O_@vBGds@_Cd]iA|HWfRo@~K[dGWb`@qArK]`GA~Sf@`Th@~GVjADhHF~Yr@nBHjMXdHPpEH`Rf@hFLtCDvDLbIRzEPhAA^RlAIbF@rLYvAI~JUpPg@fAAbDC~CMlLa@`HStTm@d\\{@zJYhDGhDGdCMdLa@pIQdBKfGM~GQlEG|D@dCFhMP`NPp\\j@xGN|GDvIHlOX`DHhFBzFNjCBxHNvJNzMJfGJ~GPbDDxTXrVZnEHpJNdV\\`QVvADzFFfV\\vBFrGLjBAnBB~V\\nFHlED`JP~AFxDXzATxGfA~Cv@tEnAbGjB^N~@N|@Xd@N~Bj@rJrChGnB|Cr@dG`BjDjAzBf@`KvC`ElApEtA|JtCzA`@tJlCfNbEhCx@zIfC|MvDdQdFnBp@jGlB`RhFjA^`ANzFdBhJnCxAb@XPhCv@bHnBxF`BnFzAdEnAlLfDbBb@zBr@fCn@pCv@v@VzDhA~FfBbMpD|Ct@x@P~AT~CRdCDdCClKYjEMf@ADj@PjBP`@PPPNrAIpBKlDKtI[BAm@gFY_C@_@hAC|AMj@EnGe@`DWzKk@hG]lCMT`Fi@BqDL}AF"}}'), 

	(16, 15, 23.86, 0, 24.85, 62.04, '00:29:25', N'{"distance_matrix":{"status":"OK","origin_addresses":["Tte. Dionisio Manjon 300, Warnes, Bolivia"],"destination_addresses":["MQ82+M25, Montero, Bolivia"],"rows":[{"elements":[{"distance":{"text":"23.9 km","value":23861},"duration":{"text":"29 mins","value":1765},"status":"OK"}]}]},"directions":{"overview_polyline":"fw{iBtfp`Ke@mBpAe@AIEMCEcHjC_LbEwLpEoEbByBv@u@Ng@DKCU@SFIHMXg@d@]PyDjA_A\\aClAcAh@aA`@eC|@iMxEwo@fVaZtKmPjG_]hM}EfBiQvGaJdDuCz@}A\\sARoOjBmh@`GmHz@gpA~Nq`AxKgcAlLeWvCgHz@yLrAiH|@wCj@yA^yC`AuClAyBlA{A`A_IxFmS~N}SpOyG|Eak@pa@u`@lYiGnEmF~DmB~AiO~M{H`HoR|PmS|QcRrPcDzCkHnGeRvPkMfLeM~KyNpMyTrR_ClBuBxAgH|DwLzGiP|I}@JAAaAe@eBmDMLcBjBaHpHS?WFUHoCxAuExBqExBgEtBwIvDyBjAcAb@kEpB}FrBqDxAsCbA}GdCaFdB{AaEoFqOg@mAk@_AIMsA{CcDmH_BwCbEqB"}}'), 

	(15, 16, 23.54, 0, 24.52, 61.2, '00:28:16', N'{"distance_matrix":{"status":"OK","origin_addresses":["MQ82+M25, Montero, Bolivia"],"destination_addresses":["Tte. Dionisio Manjon 300, Warnes, Bolivia"],"rows":[{"elements":[{"distance":{"text":"23.5 km","value":23539},"duration":{"text":"28 mins","value":1696},"status":"OK"}]}]},"directions":{"overview_polyline":"`lxhBjo`aKxC{AhEoBjArCl@[lA|C]PrAjChA`CZx@j@YxAnDJVYj@z@l@b@d@~DfJbD_BfBu@fDoAlCgAjKsEhLkEdLaFtD_BxBoAfJcFZf@lBxDF|@CJ?H@RJRNHLBRAPKL[?CZe@ROlAm@hFuCnIyErIuElHaElBqA`CqBb_@e\\rXuVrZgX|Z{XrE{DfByA|AyAfFcFvI_InUwS~MyLdCyBfEeDrHqF`DwBtCsB~BkBlLuI~G}ExU}P|OiL|HyFrBuAxEcDdAy@|CgCtImGfBqAlLoIdDaCzEgDfAq@tBaAdCaAtBq@pBg@`Ca@`H{@dKgAdUoC|R{BjDY|De@zc@oFpYeD~IeArAOjYeDxEa@|De@pCc@nAOxXaDzR}BnJgAxKgA~Dc@jBYjIgAzGu@h_@iEzJmAfAUxBk@lCy@fRkHzI{CtAe@rH_DfIwCtRiHtBy@lMyE~PqGjPeGpQ{Gb^{M~EaBhDqAfB_Ad@SVGv@CTBVCRMLWhAs@pJqDjTaIfCaAnEcBd@lB"}}'), 

	(3, 17, 21.72, 0, 22.63, 56.48, '00:57:50', N'{"distance_matrix":{"status":"OK","origin_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"destination_addresses":["3RM8+8M Santa Cruz de la Sierra, Bolivia"],"rows":[{"elements":[{"distance":{"text":"21.7 km","value":21724},"duration":{"text":"58 mins","value":3470},"status":"OK"}]}]},"directions":{"overview_polyline":"jhpkB~cs`KoHTOqEjEShG]~H]hHUvIk@pKk@zFa@vFc@rF_@^~DT|CA?A?C@CBEH@JFFPABAtFk@hJu@fFa@rAOhBKnFG|GGfOIpD?lCDxAPrAP`ATfAZlAb@bFfB~JnDbDdAfEpAdA\\j@Jl@JdAFfCRpDTbGh@~Ir@zDXfDZnCZVFZL@FDJNVRN^J`@@`@I\\UNUBEtEZbLt@`PnAxQxAp@Ld@RLH\\LRBVAVGRMPUFMBI`A{@dEyCnCoB|GuErPiLnBsAdAc@t@ObAEl@@t@H`Ex@bB`@bGrAJXPLRDTGHGPD~JzBvEbAdJtBfATfA\\zJ|Cb@NlIlCbCr@`HvBnJ`DtDnAzBv@nNpE`Cr@hGtBvGpBhLxDjDhAzHjCjLvDrExAlCbAhAZtBv@NHDFHBNCHOCQOIG?gBk@iBi@}By@SGf@gAR[b@_A\\mAdCRnAJ`FVjJn@dFX~DV|@FHDPLLJLBdAHnKp@|EXxALMfCSrCSfCO`Ci@dErGtBdCx@lDhAlAb@CJW|@xCdA|E|AjDjA~Ad@fBl@xCx@~ElAhBf@XHb@DZDt@X^XLTHZHLNH^L`AVhCr@h@Nx@Xt@XnC|@f@P|Ab@lD~@d@JzBZj@@PGNG^Hh@ClAIvAOlCm@fBc@`Ba@nASx@SzBk@rD}@hIsBdG{AnG{A|R}E|A_@NAD?NBlExCxEfDLCrAk@fAe@dAW|D}@`@En@GzASpAqLpCBvCHrDIXArBVrEh@fLrAhM|AnN`BvC^dDXjBN`ThBnDZSKq@k@eD_EsCcD{AsAqAo@k@]i@g@mBoBg@q@g@U{De@e@MiGmCaDuAq@g@mAk@MUCMOyAKa@Oi@Sa@sByE@e@H[zA{CDe@E_@GMMGo@GyDXq@B}@Gg@Ck@?m@H[N[V"}}'), 

	(17, 3, 20.64, 0, 21.5, 53.67, '00:53:43', N'{"distance_matrix":{"status":"OK","origin_addresses":["3RM8+8M Santa Cruz de la Sierra, Bolivia"],"destination_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"rows":[{"elements":[{"distance":{"text":"20.6 km","value":20644},"duration":{"text":"54 mins","value":3223},"status":"OK"}]}]},"directions":{"overview_polyline":"p}klBz`u`KPOTOd@Mj@E~@D|@FV?bDWz@EZDPDFHFT?d@I^{AzCEP?T@N|BhF\\fAVrBNZlAj@^XRL`KlEv@Z~Df@\\Hb@Tf@v@`C`CZVd@Tt@^RJzArAzBdC|D|EdAv@yQ}A{Gm@mFc@eH{@cKmAa_@mEuC]mEJiHMqApL_@@{AVS@gCf@yCr@{CpAMBwB{AoHeF[CSDiBb@gV~FuG|AcDz@uD~@_Dx@kGzA{AZo@JiBf@oBb@w@RiBXyBPc@@KEUCSJQDYAeBSkAWgEeAoC_AuCaAw@YeAYeCq@iA[[SO[IUMSQM_@Oa@Mo@IWCSIcCq@eDu@}@YoA[wAe@mDeAuDoAuC}@y@]yAg@i@QLa@Lg@mBq@uDkAyBu@gBm@oC{@Ls@ZqCN_CHiAj@{IcEYiEW}Hg@iAKIEe@[iPaAyE]cCMsDUaBMiBOQv@Uj@e@x@o@rA_Be@{OoFqC{@uIuCuGsBsC_AiG{B{HeCwAg@eD}@yEcBmGqBoGoByFsB{G}B{DwAw@WmBs@_Cs@iA]iCu@mBg@}@WwA_@gIsByBc@eIkByG{AGOKKKGOCM@KFCBkASeFgA{FmA}@Oy@EgADk@HcAZy@l@}@t@{BzAsCpB{A~@wF`EuE`DuE`Ds@`@yAl@c@L}@HQISG_@A]HWLSV_@VYLUDM@eF_@uD[gEY}L_AeKy@wDY{@Ma@MQKIGCGEMGIYYYG[Cg@H]PSTCDYDw@AsEYiGk@gCUY@kBMoGi@oAKwCUwDUa@E_B_@_EoA}C}@kE}A}I_DiEyA_Co@y@OcBO}@AyYLiNLmBFmBRsHj@cGh@qFj@AACAAAY}CyMfA{AHyQnAcKx@cLh@{EP}AF"}}'), 

	(3, 18, 294.4, 0, 306.65, 765.44, '04:46:07', N'{"distance_matrix":{"status":"OK","origin_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"destination_addresses":["WFXM+X88, Camiri, Bolivia"],"rows":[{"elements":[{"distance":{"text":"294 km","value":294401},"duration":{"text":"4 hours 46 mins","value":17167},"status":"OK"}]}]},"directions":{"overview_polyline":"jhpkB~cs`KoHTwDzHrAzb@lEhElLCVxGX`G^`KrC~@pdA_GrGuCzSdVrn@xt@ntCzgDxdBpqBr|AxhBbZj]vHlItDoCrIgHrZgThg@yPrjAoa@r}@cn@bpAmQbk@kBrj@nEdrAdFfd@kBrMgHje@afAnUkv@g@sqCcRafATwJv\\qK|qAsZhbD|O|jD|Pl|EzT~z@bDtbA_FlzBsI`lDeNpgE{^`iBkMfpAwAtoEqEjeOfgAb|Fvg@dqFxWj}D`QtjEfb@xcE`WrfFjMb}Fn\\rlC~Jl{A|MnvEzm@puDj`@zxHjaEvwG`lDpgGvaDls@h`@vYvcAj_@b|AvKn]vMxHrj@bAhz@ti@|d@jSjl@yFtb@pOxm@x@vwAxGzQrDhQjQrh@f{@fa@jcAxInGxKiAp^{A|\\~@vTwEx_@_RrV_FlLo@zHaPlUol@pSwHbg@rUrb@fYxh@pZ`VZlUyE|YtCnKvY~]xGld@xBb\\zOdSeXfN}Xzb@|Epa@mBtd@aIzI`CxEtMb`@fNzU`UdNj[n@pTiK~EWdQdO~QzS~e@jDhJ|PxCbu@zYxM`[dJnu@h\\pe@b]xeAsBdWbKzC|HhPnG`NcA`M`NpElVlLheApbBjH~c@r[pYxZ~Ilj@\\v^bWtb@pW|\\o@hLkIj^aYtQoHtQ|@n`@uDfZh@dSkGbsAmb@zaAiAbjAoTvm@?jr@uNj{By[`t@eDdf@aKrWq`@tcAuMb`Cah@re@aE~[pAbbBfq@npA|XvoAqKdwD`Ndc@pPjU|R`Rtb@dTfVdIp\\v`@jaB|FrOjK|Cfs@rI~f@jM~c@p@xs@aLlaAiAhi@mKxh@uC|JNxNhN|\\n]`NxCdXoB~v@_F`ZK`QjEvwAsAh{@xBlnBhCh`@hAf]}AlDtEuIzN~NtFzH`KjAjVkJp^kA|Xfy@zZvm@lNxa@^pdAiAdo@nJfg@cBlz@aUrjAcF~hAyPfUkFr_@hHzHtOlt@iGnzB|DfgAvQpUxDrBzTbD~Lx}@vBxjB{PbaAaOrc@_JbQzDt^xs@xo@Uvm@gGfvApCzw@w@|j@sGps@sJrp@WrrA~Mx`@qP|O_Klf@wErlAvEbe@{At[yOfuAX``CgW~tAwZ~tAqZdqA}a@`u@_Wr~@w@j_BuDfs@ea@jn@oPfwAgJ~e@sItd@K~SdDpGlMtFtAtUoL`LhE|OhT`KhLnLw@f[sMvC{N|TzNxa@tArKxJ`g@nZ~l@{KhmBzAvAiAngAmSll@uBt@uGLQGI]wE`MuHhZcRrC_ErLHeGkI_@eEbBI"}}'), 

	(18, 3, 293.44, 0, 305.65, 762.94, '04:42:45', N'{"distance_matrix":{"status":"OK","origin_addresses":["WFXM+X88, Camiri, Bolivia"],"destination_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"rows":[{"elements":[{"distance":{"text":"293 km","value":293438},"duration":{"text":"4 hours 43 mins","value":16965},"status":"OK"}]}]},"directions":{"overview_polyline":"p_kyBzrtbKwEpCfHdFKlHqIk@yYzF}UjP~AjTaa@dBc`@dBos@bRk|BhAcWdHqIiB}i@s^wn@_HoIcKeFLkDlOw^~MoLiDaKwO{NkQ{PnAwO`ImFkJ{NiL{R|CeT_DkMhEybAjMgj@jB{SbFwn@fPuo@~]yeBn@wi@r@eTnHgr@vSqwAxe@qhAtSkkBba@uwBxPap@cBkc@rKmbAvFqh@gEqg@bBwS`EsT`QuN`FeQaAwk@oIqn@Oqx@~@wm@tMcfBxAkk@}Cwe@tEk}@bEiKi@_DaIoQc^gPsPocAxPolAzNeu@`HodARcPiDCcWcIyJge@cHo{AqNgx@aBwp@jBc[nD_FeDeIgOwb@k@{TfDosA`QsgA|Ia[fLw[jBei@Fsi@cIkgAtBgp@wDk\\{Qkd@qI}J{NzNey@eCgWeTsDdAwJvDoHmDuEko@~C_n@uDupBsEwgA`Ai{@_EgkBzIu`@sScZ_]ehAtHiq@xGyv@\\wXtIs^p@ojAwTwk@mHgMi`@e]y~Aga@am@kRma@u\\{Tke@wJimBgJilAf@cqAjFaxAib@krAsg@w`@Wuk@tN{`AnOabAtSkn@`MsVn^gl@jLk|@~Aq{Bz^me@lJsWoBo]zE_cAlQoeAbDusAtc@uk@bCic@Xyh@dRoSvUyUpE{ZiC{Y{X{c@iUeg@r@iZuLwXkZaN}k@gbA{|AgZuFmEqAjBoH_MqW{EmRwJ{AlEkNmD}LsRyi@y@}M_NuM{Tyd@mJgu@kUuXa\\qP}[kFcLiXaTab@wGwCeCmQjPkN_GeIh@_L}Tk[mGaNkOiDkPmE}HsNaG{GwLp@ib@hIeb@L{TgFgLdDiJ`]{T|Oog@}Si\\?uYuJeNyYaYH}UbEgYcDqh@e]sf@_Xsa@eQ}PzRmWfo@uZhE{u@|\\st@QwYhDeKcAcMeUc`@y`Aoj@cx@wa@_MeeBwF_`@mCib@}Muj@nHim@o]ow@ua@ae@cAaM}L{Piq@m^kyAeMof@aKkKqy@yb@gcBk|@geCyqAqvGikDobIgiE{gDo^uiEok@slBwS{cCgJwhG{]cbFwLg`EoTwwEie@kbEqQabFyTseG}i@}{NefAg{E~BknAtA}_BpJwmEr`@mmDpNipBzHazBhE{kFmVghIma@wc@x@cm@rPok@lP_CjH`Sr~@n@bvC_Lzk@al@htA{JfI{`@dEmuAgFkpA}DuuAlPsy@pi@}_@lTul@fQeaAba@qWnRgQiQ_u@i{@wv@a~@kpBk_Ci`CoqCmlBa}Bq@gFkDq_@{ZjB}[`B"}}'), 

	(18, 22, 158.97, 0, 165.58, 413.32, '02:17:27', N'{"distance_matrix":{"status":"OK","origin_addresses":["WFXM+X88, Camiri, Bolivia"],"destination_addresses":["B/Cnel manuel marzana calle ancoche entre 14 de junio, El Ancoche, Villa Montes, Bolivia"],"rows":[{"elements":[{"distance":{"text":"159 km","value":158969},"duration":{"text":"2 hours 17 mins","value":8247},"status":"OK"}]}]},"directions":{"overview_polyline":"p_kyBzrtbKeEpAQ~@xEpBlArBlCjCyC`DiEuBgCB?dAcAUgAVMbE{JpG|BxFJbDRhLjAdBhMfApDrAbBrC|CHbAaClCcD|]q@hZUxD_CzC{QdGab@dGwKrD{E~AqHr@iO~CoEhEkAtLpA~OpGn\\ZfHDrIoBh]_FrPGx[sEjEgDhAaGeAaZvDos@hAkFnGyIx`@wNh]yJxnAeSpOkA~U|Anf@tDf[l@|b@cKrh@qM`JeBl]Erv@r@j_@q@`e@{@bk@cCbnA{U~iAuMvPcBfJuGfMcInCuHhBgJlGsDvS}K`XiDxQuMxOcQlIcDjw@HfiAgHf\\{C|W{Mj_@iSrKqB~j@cD`Sn@`M|EpXtMbUvJn}@~Kxk@rGba@jDlJ{CnZ|B~FIfKwCfb@eQptAk\\dTmFhJoEpP_NniAmcAbKsNvT_f@nR}a@jDqYzL{NtPm\\tCaEtFeDfVwAr^w@vKY`FwA|E_H|KeZzCiFzLsJhOaMzAeG}Gq_@sDyd@iA}R_DqOsCwN`AsJkEyVyDqf@sDyg@j@ySlMqh@bK_X~E_MvIiNrJaQ^{OjCyG`TaKbKkHbH}KhF__@jGeLlB_Hb@yMvDqKza@uq@~y@mtA|HsFvTo@pSI`HmAvd@wZ`fAiLjq@}Fr|ApJ~vDxUhuCvQ|_BnVjZxDzWV`gAfAzaDfDdp@zCji@xDfe@|Ctv@mAbw@pN|StPpL|KzHvGjItB|c@`B|qA|Ejp@`CjnAkLhrDk_@~WhExn@tP`t@rRrLpCbb@vAxl@zAtj@hBhP`DjMzE|x@~Zn{Ajk@v`AtYtMjGhJdJf\\``@~MfQdaAdgA`O~KnfArTfwAlYjFpBvCfE`CdGbJnGzGtC`GPxOgB~ElA~JnI|YdLzS~G``A~W~IpCvPhLpWfR`IdEhGPru@iDvg@_EbOz@fi@l_@~FdDnHz@dYqBvJ]dGbAhZxOvLtFrKlBzk@`GtrBnSzp@|G`W`BxOw@f[l@ff@jBlv@lCpNqDxs@{Ytt@yTl[iJdEoB~DgFnFiLjEsCl`@sInn@qLxs@{Dpb@yA~]zFb]tGpi@rQlLzFtD`HnAjMzF~Ipc@`Ol^|KnI`AtSu@pnAqGfb@gBjLpAjo@zPpk@pOdRdJdYle@nPjUvTnIva@hItX~EtRhA`Qt@~PfD`e@vU`K|DtStD~\\fGzUnLdYxE~J^hIeBvJsGvIgCzGExo@pLzPrDjXdMdhAbi@j]rOf\\~Fl[fF`e@vHvj@bJtV|Ibs@~d@nRfM`C~A|@aBvBf@iAwBy@eDGS"}}'), 

	(22, 18, 158.97, 0, 165.58, 413.32, '02:22:20', N'{"distance_matrix":{"status":"OK","origin_addresses":["B/Cnel manuel marzana calle ancoche entre 14 de junio, El Ancoche, Villa Montes, Bolivia"],"destination_addresses":["WFXM+X88, Camiri, Bolivia"],"rows":[{"elements":[{"distance":{"text":"159 km","value":158969},"duration":{"text":"2 hours 22 mins","value":8540},"status":"OK"}]}]},"directions":{"overview_polyline":"`ku`CtqgbKpBfG\\r@{Bq@}@`B}CuBcN_JaHsEkGcEq`@mWgL{GsKyC}l@uJgd@oHm[gFw[wFsYaMwjAuj@wYcNkNcDur@qMmGCgIhBgK|GiIxBkJIiYyEiVkLu]uGi^oIse@eV_PyDyR}@kc@kEah@iKsVcIeRuVqXud@uE_EoKwDkf@sMat@sRoK{Aw[dAmqAzGuWhAqIs@a_@}Kmc@uN_HwJmAgMuCcGmJmFqk@{R{]{Gm\\yFq`@dAkw@fEsi@bKod@rJqE`CqFrKyCdFgFzCyUbHmz@~Vus@xYiN|Deu@aCscAeDeNt@sUaAyo@uG_oB}Rco@sGmPaCgKmE{[_QyPcAw[~BwGi@oG_DeRqMqVmQoNgAec@jDa{@bEyFKwHsDcVcQ{QmMuIyCe^gIka@yMkn@kTgK{ImFeBaOvAmGD{H}CoIoFgC_GkDqFcFoBmiAgUssAoXuMwIu`AwfAcl@is@wKwK_KoFwaAeZsvAwh@{{@q\\ca@sLqtAeE}e@sAgLeCiq@qQkq@qQgYgFylDb^}rAtMom@wB{vAiFeb@yAsIaBmHwFqb@c_@sv@uNkv@dAmb@iCwxAcJobDgD{fAgAi]]cUkCaaAqOua@cGitCsQetDoUm`BaK}m@xE_kAbMad@hZiHzAyNJmYd@kIjFaw@bpAwc@rt@{E|Km@rN}A|GoG~KgFr^oGlL_KjH{TrKqC~F]|OeJhQqIhM_FdMaKzV_Mzf@iBhLLfJpDjg@dDhe@dFpXcApJfAnHfFzU|@zN~Che@dI`c@mAbGuGlG}XpVwLn[cExGeFhBqKZ}[r@sXlAoG|CuC|DiPh\\sMhO_DrX_Rta@cTxd@mJfOyiA|cAeQtNgJ~EmU|Fan@tNwb@jKkc@rQsKnDiGRsZgCwJ~Cm]mCuo@kHy|@sKsUyJ}WgMuMoFgQ}@yv@nF}_@zRmYdOk]hDqfA`H{y@CiIvCqOtPeQ|MyVlD_LpEmHnEaHpDmBtIoCnIqLrHeJ|GqPlBwgA`MqkAzTaVnCmT`@ii@bAktA@k_@EcJxAyh@rM_c@jKm[Ygc@eDeYsB}Nv@og@dIkf@zHy\\nJsb@`OiGnH{AnFaEls@~@vZu@lGgExDo[vEaQJ}n@tIu^e@qEi@yHsEaMeBgEv@kD|DeAxNiA`IgD|E{G|KsFh_@kDvTsDtCuZZm]d@yCnCWlC_ET_BuByDaC{MeAgAwAQsKwBiL`JyGd@kDe@iAdA@nA`@FeA`BUfFhCvC}CyB{BuAcCoEsBCcAdEsAFA"}}'), 

	(22, 20, 97.1, 0, 101.14, 252.47, '01:38:21', N'{"distance_matrix":{"status":"OK","origin_addresses":["B/Cnel manuel marzana calle ancoche entre 14 de junio, El Ancoche, Villa Montes, Bolivia"],"destination_addresses":["X88M+M8 Salvador Mazza, Salta Province, Argentina"],"rows":[{"elements":[{"distance":{"text":"97.1 km","value":97104},"duration":{"text":"1 hour 38 mins","value":5901},"status":"OK"}]}]},"directions":{"overview_polyline":"`ku`CtqgbKz@bDt@bB\\r@{Bq@}@`BtExCzFtDdKhGnB`ApGtCbBt@rFfBxFnCpDzBBTTRZAHEvLzEvHvAvA\\FDFBPEjSjBpLx@pGl@`Dp@zQ`HlK~D~K|D@LVHDCdHlBz_AlY~M`EpGzAfGh@vEBz_@_@t_@[~eAcA|GHnCTxGjA~D~@jMrCtN`C|k@pJbuA|Tnf@~H`WfDhnA`QxxAnSpz@fLzn@nIdPvBrI|@zGLvRg@pVs@lUq@jBErAVjOa@|d@qAn`@gAxHcA|GuBzk@mV~f@{S`VaKvQwH~GcDjZqOlXeNtD}A|Cy@hG_AfXcCf{AsMho@wFpB]nNuApUwBjReBhV}BpC[nKuBbQwFnJ}Cx@w@rGgCnKmDnL}DrP{FhKoDfGaB|Eo@dEKhTd@l^z@|FLfF\\`K`Bvn@xLbVpEtKfCdGfCdJ`GvR~LlXxPpR~HnTpInJzDz@p@zFlClE`CpJlFjOpI|k@x[jTtLfHhDpJvCbh@tJrDl@bEV`GUvC]~Ek@|Fc@hFLlIhAbJvAvFjA|D|AfC|AhBvAxFvFvH~H~[h\\`RnRlg@jh@vM`NnFbF~AjAdFxBxP|DlBf@rBr@fBbAbCvBhBdCnAjCz@vCl@hEx@fJ|BbWdFdk@hGvq@t@rErBrFtB|CxChCxH|ElJ~FvMzHpM`I`DtA`HpBzFp@hJhApt@pIrd@fF~SjC~JbB`q@`Rn~@hW`HzAfQ~Bzt@pJnj@fHdG\\tH?xQc@db@_AxtA{Ctn@}@lTWfCFvCb@rDfAvM~EhOxF~OjGfGvBfXxJr[|Ivr@rR|SjGfGhCvGhDrXzNbUlLtVjM|EpBzBp@nHx@rODlXB`CLzEt@fFbB`G~BjQbHtRvHvGvD~`@x\\piBh}A~v@lp@hStPhBdAfC`AxD~@lD`@`NBhQE|XGzSExPOrKMjEMzHKzD?vCTzD`A~B`AjBhAjO~Lz_@b[|_@~ZdIxG|DjCnFfCpGjBnLxCjVhGxu@pRnQjEnLbDrJrC`MlExg@zRna@vOjTvIxDfAfDvAhNjFl[zL~M|Ep^lLlApAhBh@pHdCxEzB~Cv@|AZ`Cx@hDz@~CdAbFnBnDtAjAPfBVfCx@fGpBrKxDtNhFnKfClLnEvDtApDp@lFfBrCXvDjAbBZrHd@bGPzAP`AZFNNJX?VKHc@Oa@RsFv@{LVuCnBkGrA{DRGvO|EpaAhZfXnIb]dKrIpCdIvB|A\\t@XFQh@mBTo@bB_FrAeGr@iCfF|AdKvCpEyMv@sAbAJpA@"}}'), 

	(20, 22, 96.95, 0, 100.98, 252.06, '01:36:17', N'{"distance_matrix":{"status":"OK","origin_addresses":["X88M+M8 Salvador Mazza, Salta Province, Argentina"],"destination_addresses":["B/Cnel manuel marzana calle ancoche entre 14 de junio, El Ancoche, Villa Montes, Bolivia"],"rows":[{"elements":[{"distance":{"text":"96.9 km","value":96946},"duration":{"text":"1 hour 36 mins","value":5777},"status":"OK"}]}]},"directions":{"overview_polyline":"nsmeC~|rcKqAAcAKw@rAqExM{CnJaAlCmFc@qHq@gAES@UDcCu@Uj@ILSH]HiAAgEgAm^_Let@cUgx@sVuGkBWFa@l@oD`LUjBe@`Iy@zKqAHeOg@wFu@yDoAwBgB}FaB{DeBkS_GoKgDcJeDkK}CsCiA}Aw@kBO{Bw@qLyDeDcAiBw@W[gBo@mBk@iEcAuCiAwI}C_GmBeAY_@AsAFMHaAOeIkCcPgFqg@kRiY{KsEuAcDwAsGiCmc@uPue@yQ}NqF_LgDeLcDcQeEoXcHc[aIkm@qOcHwCkDwBkI{GaN{KiPwMct@el@iCkAuDiA_D[gDEuFFqGNwLPcPPiRB{VF{S@yNBqDYaE{@sCaAoBcA}OsMsy@yr@qq@uk@su@io@wb@m^kG{DuQmHeRoHkNiF{Cq@iEa@kFEkPAsO?_EUyCa@yGwBeUiL_q@w]wH_EaGgCoNiE}t@qSuRkFcKwCiJaDcLkEaFcByPyGkPeGaLiEkFeByCk@uCM}PPgq@~@ciC~FaJFuFUcKgAcZ}Dgw@cKyRcCyIgB}a@gLcYaI}s@gSiHsAeR_Csh@cGgt@mIeSaCyEmAiFuBgJsFeEkCoHeEmImFyImFgDaCkAiAqAiBwBuEmAaGkFwk@cKqiAcBgPs@yCeAeC}AcCiBmBuByAgBy@kCw@gPqDeFmByByAyDcDeKqKif@eg@_p@}p@cIeIcHiHsDgDkCeBoD}A}EmAaIqAeLaBcEOwFTiFl@aD`@sF\\iEM_Dc@{h@yJaKwC_GkCsOqIo[iQoK_Gqe@wWeE_C{FkCaAu@qDaByWeKyT_J{PgKiXaQwJoGwFsC{JkC_RoDgh@{JgVoEcEc@_GUiO[oIWy[u@iDFoGp@yEjA_H|BwTxHmIpCeO`FyGdCy@x@gDjAeV|H_JpBkEj@_Iv@gMjAeg@rEeP|AsB\\i^`DihBvOyZnCoGx@eHrBeYpNkXjN}HzDoStIgQpHuwAhm@sHhCoGfAgJ`@sPb@el@~AeOb@yAUsA@qTn@iVr@eQf@{HA}Ge@cLyAep@yIwz@gLuyAwSgqAuQqU{C{e@wHgwAqUej@}IsNaCqNwC{OgD_D]mGOqj@h@_ZXy~@z@aH@wF]kGkA_LiDc\\{Jyf@eOiHyB@GEMKESLyIyCsJqDySaIiDy@sGq@cBM{A]}Fq@}Ii@uH_ACGGES@O?sDa@oEaAiC_AwDiBiAm@_@QAMMQa@IIDc@KyF}CoFuB}CeAkB_@qGuCoBaAeKiGqMoI|@aBzBp@]s@u@cB{@cD"}}'), 

	(22, 8, 213.31, 0, 317.4, 895.88, '04:37:13', N'{"distance_matrix":{"status":"OK","origin_addresses":["B/Cnel manuel marzana calle ancoche entre 14 de junio, El Ancoche, Villa Montes, Bolivia"],"destination_addresses":["Ingavi 156, Tarija, Bolivia"],"rows":[{"elements":[{"distance":{"text":"213 km","value":213305},"duration":{"text":"4 hours 37 mins","value":16633},"status":"OK"}]}]},"directions":{"overview_polyline":"`ku`CtqgbKfLzT~a@~R|HrN_O|_@{D`ZrCdm@zV`xCsU|[kH`UnPlMtk@fb@|R`SgHrFaFh_@qJl]`D~a@sNhw@_PnH_RcLar@qIsUtUj@|ZmEzb@mHbEmZ_@k[wHaKnKkHfKoTtBcQx[pLtc@n\\nQln@nZbyAv_@~iBjd@jcBzWxl@xJlW`UcNtd@t`B`ZlWvLiGzFjIzDa@jIaAlMvWbGrq@bQt_@_@dl@bVl\\`Pd\\nMx[eA|p@jT`Qq@|HfMpIgExAfLzJdIm@fHnN|Jr[b_@~Kf\\z_Bfa@`KuFpKtObv@vOrg@h@h[jQ|_AfMz_@`V`a@|Ctl@`ZmNjZbSh`@|qAhq@lj@bZzUrIZvTgUbDwPzQo^u@wZpUgw@~ImZp@qXx`@bPf\\eTdy@qgA~kAqRtc@zDxe@wa@~y@eRh`@oI`lAvApgByB|x@oAzj@iTrUl`@di@bq@lU~s@h\\j`@j[~N~k@wAho@xTh~AiZ`_BgW`gAa[rWoSfPgRiD_^vTxJhRzl@p\\zTzReEf_@cT~t@cVvc@LfQ}NnMyH~S|FzDaLnNiDnZnWrJoRbd@sPhQh@za@tX|DjSjZdJjk@t@xf@jMrV~Uz^z`@lQjFfJwING`T~Nfh@nb@hp@iDzd@f^vGg@lEcO`Dl@vPqGzIpFxLdWlPw_@vEnBroAlFnf@bZb[cCbj@mJrI~E`v@yMz[`LzNwNvx@hVfZl@l|@xDze@pFlb@lRlJbn@bMt[|LyQ`Q]l\\bS|MtKDkElJwMhOeQrUf|@fGrf@bTzQxXg@`\\nIxj@nnCbA`aBla@zIrOrCf_@qL|WgXxv@sTt^ci@ngA{e@r^jCp\\_NzQiR~MiJxXsI~Qi@fp@wOdl@bUdTrPpR{EpQgOt_@gBh[iFzw@cOlb@k[pb@_Kri@yIrb@kUbRn@h\\cBxb@}QjFaD~K{O~[iRtKk{@rViChLxEdOfHb[~DzMsUdL_Ivx@gU]pHbX~KjPkEpOhSzYmQdWmY|b@gp@hn@wBr\\cPbP_h@n`@og@zb@c@jj@yRtTfW~GgLjN{Gxz@_D|r@xQdG~EzT~Dty@xOxs@ve@`bA|JnUhPpPpTtd@hd@~h@`PtN{AlOpPdU|n@je@t_Bna@xa@h~@nk@nW`e@gGtShBfKrGr^dTtGzc@zUtK~}@jm@iHpuBdHdo@eC`\\gN~LnI|Grs@C`z@pNfh@pa@h`AhkD|`@~cBhQrZ_A~e@zK|cDlDbr@mNl[cbAv{Aol@jbAcJzm@{Ffj@iGho@uDnSgJcEgStLExH"}}'), 

	(8, 22, 213.31, 1, 317.41, 895.92, '04:33:27', N'{"distance_matrix":{"status":"OK","origin_addresses":["Ingavi 156, Tarija, Bolivia"],"destination_addresses":["B/Cnel manuel marzana calle ancoche entre 14 de junio, El Ancoche, Villa Montes, Bolivia"],"rows":[{"elements":[{"distance":{"text":"213 km","value":213314},"duration":{"text":"4 hours 33 mins","value":16407},"status":"OK"}]}]},"directions":{"overview_polyline":"tcmbCnoajKjW`JvDiPh@eHvBYxRehBxe@c`B|aB{kC}QapDkA{xAmbAavDg^m{A}`@ui@qy@yRkv@mDuTm@gEiNvQyKoFia@q@mrB`@ap@g]wNcp@{l@_Lqa@uOgCwLoMmQvC}OaK{f@dFuk@e\\gN{]{P{\\cv@kSkp@kQ_i@ya@qIsc@}aAkjAeMaSgCmUaVmMyKsg@{\\c_A_Dss@{Pkk@uNaJzBkZjL{v@Am\\hGsLoUyIxIkNtIsBsE}TfHsXt^mMnHiSxZwKd_@we@vNic@~i@yl@|OaLvFyXlHeLsKcMy@__@wPiSHyNhSiBoAqf@`a@y]{Ec^_Su^n_@qW`\\h@~WaHrLm[xNkT`Tu^oJ_[bi@}u@~Bce@dWme@b\\efAgBkXnHk\\|Tw_Awh@es@jPsSwAeh@tV_w@jGeTlVqJwCyYfOcUlZ}ItUi_@`Ku`@pWeYbPyk@hXcg@dD}[gDka@_c@sN_a@MsOyNwgAqDknA_ByU{F}FsX`GaVqKc^ob@q[y_@qD{g@n@vIqWbLePjKoQyVeCcCiYjKsLdEcRgLmEge@oJe]wIqQgTwE_q@uHoq@|DiXeLaQsJsF|KgJvCwYiJcXhLsw@D_[qE_QbJsCbD{NcLo_@mT}ZoF}jA|B}e@vUvAlE}GwIqL{NDmDiQfPqQsDcGdUwB_ZaGaKw^~EqPaXmViWes@}H}ZlPwG}]gMuRa`@mTqN_@i`@}Ls\\bCe[_GmPy]gUyM{HbCsPwGeMdP_FrJg[|JeT_RuAzBaVmC}Q|KgGeGeFjLyFvNmYbE_VtW}v@|K{aAcu@mYcRkR{E{JpIaHjQkO~PvDna@iZbWwYpJo]|\\uwAtDap@iOel@[i~AeUip@gf@eQomBmz@aN}f@zWySUqhAFs_ArMgoCng@ccAvBef@zHsm@v^qS|_AecBq@ed@kDiZpKgRl[cBvWiCv[sAhZySnu@wL~a@uX{i@i]apAin@oi@i]eK{PrKkI]wa@{w@{PyaCsp@ea@iBoz@mRk^cUcJtFkYyHwt@wSyXePwa@mx@cOaQgHcO}SqIgo@_DyRuNyIlEw[_NoQiH{MG{m@_TaSa@wt@eW_b@a@iFeOaCcL@}IiCoLgwAm]aUd@hEsN\\_RkFsXalB}[__C_a@umAqb@ghAoW_]wNsUyXkCsTxMoOsBeOtTiGbUqShr@r@dRxC_DsMpGcQs@u[dHgSj`@yKtq@hUrIeFnFqLfQow@q@ob@jLsg@zEoQ_p@yi@m]qYp]__@}OqpBkG_eBlW{aAip@aZgL{T"}}'), 

	(8, 21, 193.68, 1, 288.19, 813.44, '03:10:55', N'{"distance_matrix":{"status":"OK","origin_addresses":["Ingavi 156, Tarija, Bolivia"],"destination_addresses":["7M88+JR9, Nils Klemen, Bermejo, Bolivia"],"rows":[{"elements":[{"distance":{"text":"194 km","value":193677},"duration":{"text":"3 hours 11 mins","value":11455},"status":"OK"}]}]},"directions":{"overview_polyline":"tcmbCnoajKjW`JvDiPh@eHvBYxRehBrJiw@dZyg@|aB{kCtGiQb_Akg@ty@_i@he@oq@rq@{_@bu@V|p@fFla@iHdSql@~n@o\\jl@{k@vm@w@p|Aep@vpBqq@hoAuj@le@oAdRtErWzZt[dPjw@he@b_AxmBhg@b`@~{@fTpWnWznAhi@d|ArWhzBxJfj@kEtmA~Zhx@nRni@la@h|BdgAxXxr@bNrc@ro@t]lhAx}@|QXjZpJvR]zEqE|SiB_@kIsXuXt{@k|@{DyRrJ{Vn_@cE|V~FjCbQ}@rNjOfEtb@zHjn@_E|QwQhNcUjSpIbQam@WsX|BsVNdSnId@rEsSvRfH|i@rT~h@lH`^fPnc@fDtUzGnPqDlVy@nSoOn^kTrWyc@jL[OqHReMtV{QfQbBvUXvXi[`OyAtRjS`GqF}A}NxEiIfU~@sAff@zA~i@bZnJp_@aBrd@lIt`@iCzVpFp\\sD|e@|@zd@sCb[k@|RxJ`|@{Nf~@{T`[dD~WhKh|@mH~c@uIpbABhaAVlbAw@li@nDzh@TtaAiR|VeFrOaMxUmFhF_OtJ^rJyJnLDhBiN`Bmr@jUyb@n@m[f\\_S|NyD|B{s@tM{L`YwBwScWdIyTnWo@tLfBbIwIxXkSl_@{b@hOeSdQmCld@{Mfh@qHbEoQbVwIbQe_Ajh@mjAxd@uo@~n@yrAjHie@pSuZkEgKaFaNlG}K`ZqFhd@mT~BmMo@yP|OkBr^iUhUiExY`Bdw@xLt[a~@~s@q_@bz@aMvQsSxSQzg@~DpLoLfMqLdHfRpn@g@rLi`@iVcYfd@wP|PwNnI~Er_@tQ`DjL`YzOhRz@rNiH`GpRvQ|AbLlJpLi@|JeAtBzGnN~I~IdPrSvFnb@vFlEfQbKlObg@nEli@_@rg@oCvU{Fq@mHhKiEhEuPeDuz@lSa]nq@_Kln@xArQoNPiSlDc[rQmJtTc@lZcOfh@px@tYnC~Ocf@`d@gKmBkXZwMzJuCbM~CZcQsAq_@lb@iNxWlB|SkNiKov@tUcZj_@|Rha@w@jKgs@tA_y@fSkJpl@cu@xt@oy@x~@\\xpAw@x_@vH|g@~W|dBp_Af`@rLpb@oDptAtGde@tNxb@rQrLeB?kUvFmXtUgKb`@j@bS}CxLwLxq@rRtGgYbUy_@rXxBtt@fUd_@uChMiJzHuq@zO}vAlz@eBrQ~VpOlC`q@jDnSaKvBmRvZcOfSs[`H{c@vMyg@rb@yBz@}KaLoV{DiW`Xaj@j`@ic@~MqSjJwJnHwSm^{[uHuGpJoL"}}'), 

	(21, 8, 193.85, 1, 288.45, 814.17, '03:14:23', N'{"distance_matrix":{"status":"OK","origin_addresses":["7M88+JR9, Nils Klemen, Bermejo, Bolivia"],"destination_addresses":["Ingavi 156, Tarija, Bolivia"],"rows":[{"elements":[{"distance":{"text":"194 km","value":193851},"duration":{"text":"3 hours 14 mins","value":11663},"status":"OK"}]}]},"directions":{"overview_polyline":"t`wiCt`tgKlN~HRFzLlKbPtNqHfKmPdTkJvJ_NpSk`@hc@aX`j@zDhW`LnV{@|Ksb@xBwMxg@aHzc@gSr[wZbOwBlRoS`KwMaEib@TqOmCsQ_Wmz@dB{O|vA{Htq@iMhJe_@tCut@gUsXyBcUx_@uGfYyq@sRyLvLcS|Cyv@zIwFlX?jUsLdByb@sQee@uNqtAuGqb@nDg`@sL}dBq_A}g@_Xy_@wHypAv@y~@]yt@ny@ql@bu@gSjJuA~x@kKfs@ia@v@k_@}RuUbZhKnv@}SjNyWmBmb@hNrAp_@[bQcM_D{JtC[vMlBjXad@fK_Pbf@uYoCgh@qx@mZbOuTb@sQlJmDb[QhSsQnNmn@yAoq@~JmS`]dDtz@iEtPiKhEp@lHwUzFsg@nCmi@^cg@oEcKmOmEgQob@wFsSwF_JePoN_JsNuEqLh@cLmJwQ}AaGqRsNhHiR{@aY{OaDkLs_@uQoI_F}PvNgd@vPhVbYsLh`@qn@f@eHgRgMpLqLnL{g@_EySPwQrScz@`M_t@p_@u[`~@ew@yLyYaBiUhEs^hU}OjBn@xP_ClMid@lTaZpFmG|K`F`NjEfKqStZkHhe@_o@xrAyd@to@kh@ljAcQd_AcVvIcEnQgh@pHmd@zMeQlCiOdSm_@zb@yXjScIvIuLgBoWn@eIxTvSbWaYvBuMzL}Bzs@}NxDg\\~Ro@l[kUxb@aBlr@iBhNoLEsJxJuJ_@iF~NyUlFsO`M}VdFuaAhR{h@Umi@oDmbAv@iaAWqbAC_d@tIi|@lH_XiKa[eDg~@zTa|@zN}RyJc[j@{d@rCocAtB{VqFu`@hCsd@mIq_@`BcZoJ{A_j@rAgf@gU_AyEhI|A|NaGpFuRkSyh@b^_h@}BuVzQSdMNpHkLZsWxc@o^jToSnOmVx@oPpDuU{Goc@gDa^gP_i@mH}i@sTwRgHsErSoIe@OeSeBfp@cQ`m@kSqIiNbU}QvQkn@~Dub@{HkOgE|@sNkCcQ}V_Go_@bEsJzVzDxRu{@j|@rXtX^jI}ShB{EpEwR\\kZqJwE?eKY_SmWmt@ke@so@u]cNsc@yXyr@i|BegAoi@ma@ix@oRumA_[gj@jEizByJe|AsW{nAii@qWoW_|@gTig@c`@c_AymBatAov@sW{ZeRuEme@nAioAtj@wpBpq@q|Adp@wm@v@kl@zk@_o@n\\eSpl@ma@hH}p@gFcu@Wsq@z_@ie@nq@uy@~h@c_Ajg@wKhWk|@duA{u@xjAiQj~@oHbs@{D~Z}BrVmH|BoGaDiMbGqAhP"}}'), 

	(8, 23, 193.71, 0, 288.24, 813.57, '04:29:34', N'{"distance_matrix":{"status":"OK","origin_addresses":["Ingavi 156, Tarija, Bolivia"],"destination_addresses":["WC74+79R, Villazon, Bolivia"],"rows":[{"elements":[{"distance":{"text":"194 km","value":193707},"duration":{"text":"4 hours 30 mins","value":16174},"status":"OK"}]}]},"directions":{"overview_polyline":"tcmbCnoajKjW`JkE`KaGlIqTt\\cg@aA}^z\\iRpf@ga@mEiT{Emr@|Vyw@xJHbKeHtL{NmA}FfFa_AuBsYQsLkMu~AwMef@~Cyc@cGaf@wEiIdc@uEbUa^fGeMpHqGnZiLvMsRjCaZxYsm@{Jya@eOxAdLiKfD|BpJwQr]pBfjAsG~OsBaIeMgO{JlCd@nNuEra@cMkDdChObKdXsBrR}NvGlL~Ww@jIkNkAC`QsKtTpKfXiMre@o[xRkJtVsC~ObSvOjRnZh@lTgMfB}ZdRgHpS|BfaAvf@fQlIbNu@h]b[v_@_EpYnl@v`AVz[cNnHSrGvP~RhFhRnBkGjGcOdDvNoSt^_GcIgJ~J}LmDkLxDoM_EgJ~GpA|kAqLxf@eN~qBfS~tAbChz@xl@eSlVqTpmAuf@~U}@n{B{@v_Db@v~CpXroApa@bgA`g@n_@hSxOb[|q@zWr\\tP~TnMrYu@z{@|VfeAlb@z\\rKhc@bj@rv@ra@dPze@`Fvg@lSjY`\\hKfXpL{FhJl}@}BngCv[viA}FdtAd[hoDdgAxnAxa@xm@|Ud[hZdYjf@zm@dl@|yBvuA~xDjbCjoDj|B|gA|p@vl@hc@xd@te@~]bQhKnZcAtXmIpBgS|XeLuMaGlCtFtCh@jSvJz@qIhPcArc@_Drm@tGns@xWjUhGsCzVdf@oP`j@GnMhFrB@xCmAx`@Sj`AkHz]uB~QsOjWaLbK]~LdKlCg`@tWcNpHiBzMoJhLtWYlPiBgAzDi_@zLeNfIuBzHoFzGfHfM`F~ItOnFrJg@tD{DKiKvJzEvJ`LfLrIGoJdOdKzKzQaD|RbIzRrO~CvNjOtLhDrBeHc@eNy@tA|EbOcIfJsU|CrFpBoA`JuEjLvB~GsIhI_SzMmWzOwUr}@kCxNtXhPzk@hTbWPbGiEhCjDrElVfOpCaBzFvF~FrBhGhAdc@cLlWi@pG~CnBx@hIbHbD~DlLpIbCwH|NwCtMzCxIR|^z@bLwStOgJp@iLtQ`CjP|L~M|R`KsDzRpW|Rf_Bp@tiAhc@vNlLtOaApQmDdKhJhCzm@g@nj@zZzd@bOmHuDrGxFmDlDsH`SzS|[lh@d\\r\\zKdR_ErXeUzHlQnKy]~MwHt[w@bc@_Op]oH~_@zf@dQ~LbGmRkEcN~CnKdBjf@~U`JlfA}Vpr@yGx]`Bte@fNh_@xq@xv@bgAr|@zp@bZxc@|BzsBxk@hpBll@r`A|Zna@~^f~@br@tYpI`oBvKfm@jE~f@bVfbAvi@peCthA~v@hRtz@e@GU~EuL"}}'), 

	(23, 8, 193.83, 0, 288.41, 814.07, '04:18:01', N'{"distance_matrix":{"status":"OK","origin_addresses":["WC74+79R, Villazon, Bolivia"],"destination_addresses":["Ingavi 156, Tarija, Bolivia"],"rows":[{"elements":[{"distance":{"text":"194 km","value":193825},"duration":{"text":"4 hours 18 mins","value":15481},"status":"OK"}]}]},"directions":{"overview_polyline":"jxxeCvjjoKmFrLuy@HyoAu^e}BifAwrAyq@__BsM}pAsH{TuQsaAkq@al@c`@}fA{[yiCsv@q}AwX}hA_f@qsAwoAoVm^wMqv@ba@ymBkEg\\_CsT_TyMgLcJsRm@|IiGlRvAvCdByQaHqTeEqMcOrNq^dKk`AjLoXjQgElE{G}KsE_@oGfV_K~@uVgN{Ou]o^ia@un@oMuGmBxJ_IRvHaDmQbGeLsQyIqc@c@kk@eJmg@e`@pG_]mUovAya@gs@lEab@}E_KwJdDyPoI}PoTaGsEwQ|FsQ`OkDdBkEfN_Fp@uFi@wPtAkOwEcK]qNtLgHzAqKoF|@uBuJsJcJ_HaEO}J}CgBfDqIfKa[sCwc@aC|CaFcM|@iD_QgLkFiNgK~@}[oCuf@_XuS_IpH}T`Fw[fRo^nj@ma@lBa]x@oEoAKhXkJb@{UmC_@dAdMsI~HmGsJ}McOcNmA{J{SfDcSoBuImJqFwHcGoDvDsG}IaHDiDkJmGoAcCjHi@~GqQk@{VkUg@{M~D_IvJkAbL{Mda@qN_^E_SFtQyPpEsIxLgHx]eWoQuGx[ya@|P_m@zDqtBkIsF~DoW`MaWgRc[sCyMkE`DeX_QgG}NqDi|@lGyf@tBo\\lGmIuFJyJoZxJiD`ApLpM}EpRwSn@{d@oS_\\e]iJuf@mp@a{B_qAc_KynGsvButAsy@imAggAcd@mtAgf@m_EwhAqdAiNud@pEag@iEmcAwLiv@aH_p@dBxG{FoFsE}_@mOuUiGeOia@cDcf@mLs]}[_Iud@_b@{ReXkMgEib@yUouAod@yu@qG}`@sTgi@yTsWqGwOk[u}@}g@ccAaa@q|B}c@}pC}PaxFdDi{@~Zmi@h\\om@lVsGpCvBaIs@a^iJux@_Kg_A|SaqBdHoiBxIdA~O_BzJj@hMsIrGzGtG}D`LoNbDoOsCgHuDfByAvPyDIuIeXiQoOtJWjE{Pw@g^ki@m~@hCi\\sZy]lCg]aTsNqS{BuGoOc@u\\lAu^~FgTba@mNtBsNgDiRsUcVgLuEjCwG`DqGjNub@bWmQrGkXaE_KiEcM`HeFh@ia@~MlAhEgHaKoO~BqOtHj@lBcTgPsi@lKrBrDiK`Caa@rGeI~DvHpJhO|F}EV_S~@sn@vBiUxK}SyEsJpLcDmC}LjlA`YjZkTrUsH~KiGvGa\\fk@sSvOqv@|`@Gn]rDp_ADjpAjIpHhK|QdHxYwEjx@fEzXsExD}Tty@cKjq@gXb^rL|P~B`Wk`@bd@mVxf@aSbOgYfLiSaDaMsMgDwCdG"}}'), 

	(3, 19, 640.9, 0, 667.56, 1666.35, '08:50:25', N'{"distance_matrix":{"status":"OK","origin_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"destination_addresses":["26X2+X2 Puerto Suárez, Bolivia"],"rows":[{"elements":[{"distance":{"text":"641 km","value":640903},"duration":{"text":"8 hours 50 mins","value":31825},"status":"OK"}]}]},"directions":{"overview_polyline":"jhpkB~cs`KoMis@jG_q@{FkwA}q@uiCkt@wrDW_jE|QurAaH}dAeg@_}D~_@yZk@aeAcVwy@au@el@_}A{fGweDehI_nEaxKmk@gpAaFekAmLs}CuS{wCeOygBk\\k]wbCgbC{eAibAq_AwTw}A}_A}j@sJdDcuA~J_bC|R}tE}QkrGkl@gaPkOqwFxe@_nH|y@qhIzNeyHpB{hHm`@_wIum@{|KaTozDaCetGhg@ecHkWokEncA_`QvoCc~Upf@k~Dt^_xEfpAsdKbZc}Ddm@}lEzr@msIxy@qpHh_Cuu[`ToqEhQ_`Czs@c|Bji@e|Ael@ogAqi@mqA|EyzA~f@{uDjyBilHr`CslGr_AwoCz`@uiBvn@qeJvc@kbGaBivAlh@m~EfgA_cG|wA{jE~rAwoC_f@wkDn@yaAzE{TtkC_sA~MskAj_@w_Bbg@klAlAeeAxq@_yBp\\}c@xCky@uE}`BtI{iB|Bk|DbRijFmF_qFeFsnAha@aiAmCszA}^ikAm@kwAnv@ioChYit@hj@_g@rkAuvBbnBkhAbLwf@dm@oVrfDerEb{B}xD~uAohDtImxBrDyr@zj@mt@roBgeBrhA}eA|vAqaApz@_`C~q@glBrq@ynCb}@krCd@cy@tuCgUjgAcH`Kvd@rh@wCbx@oNlp@mXpu@emC`A}h@__@sh@lB_\\hb@asAz_BuDd`AcYfhAkgAddAer@n|@cVtK{s@vs@{q@f_@yCdSwu@mC{g@du@mcArk@eaAj@slAgIez@zFs~AlkAkzDvq@shBxRepBfe@qjAnk@wn@rbBy~@tsCcoDrb@iz@|~@i|@th@os@p@{DnL{j@jg@aQ~m@oRnGq\\bPyjC|QwkAxy@m{Ata@_{Ad_CarFn~CgvKx@qfC`e@{xAxo@kmBfCmgAbUeg@zk@iDzr@yeAvdAwzBr{@ssCkGodCoNw^jOudAj{@ufCpNm~Bnz@quDjy@iHxv@gf@bh@urCtJ}lBbqCw{JlsA}}Ez|@}~DvdB_hFvh@stFfyAuqPx|@kt@bqAeVboDajGn~@u~ClAoxBfL{_E{D_iCbk@{eCnv@ieBtz@ylBb`Ak}@j|AwkBhdBw_BxpD{bDtsFwtKn\\_lAiQ{}Ahn@oxA~Wud@~D}bJnZqoAvaAqqBtlA_vCzsA{vC`q@k_C|kAcvHrpBw`Gve@_sEboAobBxtF{lId_CueJjf@sdCxBkmBpg@{mInA{mD_p@owFgf@_qJdG}lKeMy|N_Vc_A_dAe~@y`Aip@sd@@mRcA"}}'), 

	(19, 3, 637.68, 1, 664.21, 1657.98, '09:05:48', N'{"distance_matrix":{"status":"OK","origin_addresses":["26X2+X2 Puerto Suárez, Bolivia"],"destination_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"rows":[{"elements":[{"distance":{"text":"638 km","value":637683},"duration":{"text":"9 hours 6 mins","value":32748},"status":"OK"}]}]},"directions":{"overview_polyline":"~qtrB|_x_Jx\\zAdf@dG`_BvrAbf@~RfJvtApN~hHiDdqFm@`{Ldp@rsIbi@z|EqKvyDoh@v~HkGrgBmo@f_DohAvwEej@rzA}vF~mIigApzA_p@jiF_oBbbGqiAvnH_x@~oCqvAdiCudA`oCw_AbnB}SxwAwEvtIqd@zh@oa@rvAbTv~Aqj@puAacCxxEagBnlDyuDjgD{bB||Ae_B`tBk`AvhA{v@d|Aa|@fsBo_@~wBpFp|DoP`kCkEpbCyy@|oCyqD|lG}qAfQgz@nz@izAjaQat@heG}}ArsE_{@d}D_zAjoF}gC|bJsHdpBe[jxBa[zYgpAt\\gSbJky@n~DoLntB_|@fgCuLndAdMj`@hCxpCa}@|jCijAldCcr@lr@yd@bFqShj@}EloAwp@xgBq_@jyAaBjhCyzAtxEgeAlyDa`Cx~FkcB~rDwYf{EuaAva@_^nQaJlf@uIrf@_fAbr@an@lr@{h@hmA{vAxjB{_Ann@cjAvn@gc@|j@{q@lwCskA~sEko@htAyRbeBzPpt@mFxhAgCzy@w`AlwA}^rb@lH|l@}Sz`@yTNyi@jWg[|z@uCfWwa@vIecAho@q{@xi@gmAz`AmsArCch@zEgRzf@cOriAdd@dz@k[x_Ai]bkAsEnXwVjHuy@~^ap@UsO\\iGeSeKaOecDjVgq@`HsGlWoCxdAmoAtdDmf@leCq}@lmCez@~nAwzA|aAyiB~aBswArdBoWloE_oBzxD{`AlgBemAlnAa_BrhC{l@b^km@t}@olAfn@_p@du@u`AtaBgh@lh@cO~~@gl@|rAsC`xAzf@fzC}GbqAm\\jcA|SteDiJt|DyIfwEqGrlEaCheEe|@xlB_Nt~A{hAnyCaE~bB}y@|k@kfBtlAPpFpC~iBj`@nwBwIn`@kw@nyA}h@|iAqwAfxEay@bwFcXt`Eis@nsKmj@rjI_yBnmGy{B~eGk_CbuIeLbiDpmAzcCg@rq@qu@~|Bg]v~@iQ~_CaTnqEae@zjGw_AxtMki@deG_m@l|GoeAnyJ{bCpmTmwAn_NkkCluVmg@rsGsJlxFlShdEiYnhA_VdhIbn@jlLjh@jiJr_@tdJsJtbHoVvgIieA`hI}MbbHnL|aFbq@pqPbNfnCaNr~DoZhnHxbAjShtA|aApbA~SvnAjnAjlAlaAhj@tn@vZ`z@lIfsB~QjeClMtkDdIpq@tuAhdDdzDtpJvhD~mIjkArkGxIn`Arn@twDlPhiBaEndAoBxgCt@nsCbkAlaFzY~rBtIdmAfA~x@cBF"}}'), 

	(3, 9, 553.39, 0, 576.41, 1438.82, '09:15:43', N'{"distance_matrix":{"status":"OK","origin_addresses":["6R89+M4H, Santa Cruz de la Sierra, Bolivia"],"destination_addresses":["C. Sucre 866, Trinidad, Bolivia"],"rows":[{"elements":[{"distance":{"text":"553 km","value":553392},"duration":{"text":"9 hours 16 mins","value":33343},"status":"OK"}]}]},"directions":{"overview_polyline":"jhpkB~cs`KoMis@jG_q@{FkwA}q@uiCkt@wrDW_jE|QurAaH}dAeg@_}D~_@yZk@aeAcVwy@au@el@_}A{fGweDehI_nEaxKmk@gpAaFekAmLs}CuS{wCeOygBk\\k]wbCgbC{eAibAq_AwTw}A}_Ay_Cue@wtIctByuFssBqzDwmBixFixBw{LicGwmOEwnI`S}iKvy@ehBjjAwtCj`CoSbm@a|@~hAo~BjtBm|@uj@kzAao@ofA_kAwtBodBkk@}g@ck@iI_uDdIwxD~uAooDxbBq`BkQk`Li~@g`AmNqaD{dAuaHi}CmxDmiBy`A{s@ccCaq@ukEyzByj@_c@c\\lCia@tU_aA}_@_w@AoByd@sOrGupChyAwbAbwBqzBxsA}g@reB{tBntCwNzqAcq@fk@a]lkBkpBfqBmw@|iA}QrcArs@t|EoFtwA}y@~w@orC||D{bCr}Dk~@vh@yMvo@ea@jv@yLlbB_OlmB_q@h`@sr@tf@cr@fPasAyRi`AncAi_BpjAqxAns@i[rr@{W|m@iVdmAib@v}@axA`fAst@pKqz@uFivBh|@kaE`{DwuBvt@iwA|eA}nAnkAscBpw@}zBd`AchBv}Aym@n_@ij@gHcuBb]e{Bx[qt@jD_n@v\\w_AvoA}uBzfA_mAdZmk@jg@e`Cv{AsaDbjBwf@|w@ymAjm@uz@bb@k|AxZix@tPciAb|@eb@z~@yn@PycAdJ[ffAlT~dE|Qt~H}@bpDeh@dhAmvAb`BuwE~nFyoApxAyo@l_@wsHzhAafCl`@gf@dgAq{@lqCcHvpAv@bjAszApWurA`k@cuEvyDu_@riAeg@hYu_ApwBcfC|dHchAj_Dmt@`|AucGjmAscA|h@_|AnRm{B`W_nA`Vu|D~kCc}CjxBuyCdoD_jCxsDueAdw@ihDj`CaoGp_Ey`DzlAguBjkA{hCjfB{p@jv@hBtaDyAp\\wr@do@o_@hm@m@znA|\\deB{t@nqAe|BnvEcr@xoBexA~kB{pDhdEknE`eIiw@dxCuPjzBkMjqDvBraDwFvcIwu@~wCuThx@eb@|Q{cDzaAwuA~iAg|EphGgtApMqa@nAg_Adq@mu@zhBasArmDuZt^a}@bY}wFxFg_Ale@}jA~iA}s@|gA^fnBzc@~}@|_CjrC|p@vnAj`AhwGtyA|dKlNddAgWthBat@rcCm_Aj`Ai~@~t@g|C|gCwfB|kC}m@~rBwmAlaCunAnwAdA~mBkh@~lClV~pAgMxyB|ShrBt@dBdCdFfG~c@fLtG"}}');

    COMMIT TRANSACTION;
END
GO

-----------------------------------------
--Verificar creación de procedimientos almacenados
-----------------------------------------
-- SELECT name
-- FROM sys.procedures
-- WHERE name IN
-- (
--     'sp_driver_get_kpis',
--     'sp_edge_list',
--     'sp_service_status_get_kpis'
-- );

SELECT
    COUNT(*) AS total_procedures,
    COUNT(CASE WHEN name LIKE 'sp_%' THEN 1 END) AS dashboard_sp,
    COUNT(CASE WHEN name LIKE '_sp_%' THEN 1 END) AS reset_sp
FROM sys.procedures
WHERE is_ms_shipped = 0;

SELECT name AS missing_or_created_procedure
FROM sys.procedures
WHERE is_ms_shipped = 0
  AND name LIKE 'sp_%'
  OR name LIKE '_sp_%'
ORDER BY name;