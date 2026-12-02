-- ---------------------------------------------------------
-- fn_node_exists(@id) -> BIT
-- ---------------------------------------------------------
-- CREATE OR ALTER FUNCTION dbo.fn_node_exists(@id INT)
-- RETURNS BIT
-- AS
-- BEGIN
--     DECLARE @exists BIT = 0;
--     IF EXISTS (SELECT 1 FROM dbo.nodes WHERE id = @id)
--         SET @exists = 1;
--     RETURN @exists;
-- END
-- GO

CREATE OR ALTER FUNCTION dbo.fn_node_exists
(
    @id INT
)
RETURNS BIT
AS
BEGIN
    IF EXISTS
    (
        SELECT 1
        FROM dbo.nodes
        WHERE id = @id
          AND deleted_at IS NULL
    )
        RETURN 1;

    RETURN 0;
END
GO


-- =========================================================
-- FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_get_monthly_revenue
(
    @month INT,
    @year INT
)
RETURNS DECIMAL(19, 4)
AS
BEGIN
    IF @month IS NULL OR @year IS NULL
        RETURN NULL;

    DECLARE @month_start DATETIME2(7);
    DECLARE @next_month_start DATETIME2(7);
    DECLARE @total DECIMAL(19, 4);

    SET @month_start =
        CONVERT(DATETIME2(7), DATEFROMPARTS(@year, @month, 1));
    SET @next_month_start = DATEADD(MONTH, 1, @month_start);

    SELECT @total = COALESCE(
        SUM(CONVERT(DECIMAL(19, 4), COALESCE(pr.amount, 0))),
        CONVERT(DECIMAL(19, 4), 0)
    )
    FROM dbo.payment_receipt AS pr
    INNER JOIN dbo.cargo_service AS cs
        ON cs.id = pr.cargo_service_id
       AND cs.deleted_at IS NULL
    WHERE pr.deleted_at IS NULL
      AND pr.date_time >= @month_start
      AND pr.date_time < @next_month_start;

    RETURN @total;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_get_fleet_availability_ratio()
RETURNS TABLE
AS
RETURN
(
    WITH Fleet AS
    (
        SELECT
            c.plate,
            CONVERT(BIGINT,
                CASE WHEN EXISTS
                (
                    SELECT 1
                    FROM dbo.cargo_service AS cs
                    WHERE cs.driver_id = c.driver_id
                      AND cs.status = 3 -- En tránsito
                      AND cs.deleted_at IS NULL
                )
                THEN 1 ELSE 0 END
            ) AS en_ruta
        FROM dbo.car AS c
        WHERE c.deleted_at IS NULL
    )
    SELECT
        COALESCE(SUM(en_ruta), 0) AS en_ruta,
        COUNT_BIG(*) AS total,
        CONVERT(DECIMAL(5, 2),
            CASE
                WHEN COUNT_BIG(*) = 0 THEN 0
                ELSE COALESCE(SUM(en_ruta), 0) * 100.0 / COUNT_BIG(*)
            END
        ) AS porcentaje
    FROM Fleet
);
GO


CREATE OR ALTER FUNCTION dbo.fn_get_monthly_collection_rate
(
    @month INT,
    @year INT
)
RETURNS DECIMAL(9, 2)
AS
BEGIN
    IF @month IS NULL OR @year IS NULL
        RETURN NULL;

    DECLARE @month_start DATETIME2(7);
    DECLARE @next_month_start DATETIME2(7);
    DECLARE @total_agreed DECIMAL(19, 4);
    DECLARE @total_paid DECIMAL(19, 4);

    SET @month_start =
        CONVERT(DATETIME2(7), DATEFROMPARTS(@year, @month, 1));
    SET @next_month_start = DATEADD(MONTH, 1, @month_start);

    SELECT
        @total_agreed = COALESCE(
            SUM(CONVERT(DECIMAL(19, 4), COALESCE(cs.agreed_price, 0))),
            CONVERT(DECIMAL(19, 4), 0)
        ),
        @total_paid = COALESCE(
            SUM(COALESCE(payments.total_paid, 0)),
            CONVERT(DECIMAL(19, 4), 0)
        )
    FROM dbo.cargo_service AS cs
    OUTER APPLY
    (
        SELECT
            SUM(CONVERT(DECIMAL(19, 4), COALESCE(pr.amount, 0))) AS total_paid
        FROM dbo.payment_receipt AS pr
        WHERE pr.cargo_service_id = cs.id
          AND pr.deleted_at IS NULL
    ) AS payments
    WHERE cs.deleted_at IS NULL
      AND cs.created_at >= @month_start
      AND cs.created_at < @next_month_start
      AND cs.status <> 5; -- Exclude canceled services

    IF @total_agreed = 0
        RETURN 0;

    RETURN CONVERT(DECIMAL(9, 2), @total_paid * 100.0 / @total_agreed);
END
GO


CREATE OR ALTER FUNCTION dbo.fn_get_service_count_variation()
RETURNS DECIMAL(9, 2)
AS
BEGIN
    DECLARE @now DATETIME2(7) = SYSUTCDATETIME();
    DECLARE @this_month_start DATETIME2(7);
    DECLARE @next_month_start DATETIME2(7);
    DECLARE @previous_month_start DATETIME2(7);
    DECLARE @this_month_count BIGINT = 0;
    DECLARE @previous_month_count BIGINT = 0;

    SET @this_month_start =
        CONVERT(DATETIME2(7), DATEFROMPARTS(YEAR(@now), MONTH(@now), 1));
    SET @next_month_start = DATEADD(MONTH, 1, @this_month_start);
    SET @previous_month_start = DATEADD(MONTH, -1, @this_month_start);

    SELECT
        @this_month_count = COUNT_BIG(
            CASE
                WHEN cs.created_at >= @this_month_start
                 AND cs.created_at < @next_month_start
                THEN 1
            END
        ),
        @previous_month_count = COUNT_BIG(
            CASE
                WHEN cs.created_at >= @previous_month_start
                 AND cs.created_at < @this_month_start
                THEN 1
            END
        )
    FROM dbo.cargo_service AS cs
    WHERE cs.deleted_at IS NULL
      AND cs.created_at >= @previous_month_start
      AND cs.created_at < @next_month_start;

    -- Definición acordada: si el mes anterior fue cero, devolver 0%.
    IF @previous_month_count = 0
        RETURN 0;

    RETURN CONVERT(
        DECIMAL(9, 2),
        (@this_month_count - @previous_month_count) * 100.0
            / @previous_month_count
    );
END
GO

-- =========================================================
-- 2.1 SERVICIOS: FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_is_driver_available
(
    @driver_id INT,
    @date_time DATETIME
)
RETURNS BIT
AS
BEGIN
    IF @driver_id IS NULL OR @date_time IS NULL
        RETURN 0;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.driver AS d
        INNER JOIN dbo.users AS u ON u.id = d.user_id
        WHERE d.user_id = @driver_id
          AND d.deleted_at IS NULL
          AND u.deleted_at IS NULL
          AND u.is_active = 1
    )
        RETURN 0;

    IF EXISTS
    (
        SELECT 1
        FROM dbo.cargo_service AS cs
        WHERE cs.driver_id = @driver_id
          AND cs.date_time_scheduled = @date_time
          AND cs.status IN (2, 3)
          AND cs.deleted_at IS NULL
    )
        RETURN 0;

    RETURN 1;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_get_services_count_by_status
(
    @status_id INT,
    @month INT = NULL,
    @year INT = NULL
)
RETURNS BIGINT
AS
BEGIN
    IF @status_id IS NULL
        RETURN NULL;

    IF (@month IS NULL AND @year IS NOT NULL)
       OR (@month IS NOT NULL AND @year IS NULL)
        RETURN NULL;

    DECLARE @period_start DATETIME = NULL;
    DECLARE @next_period_start DATETIME = NULL;
    DECLARE @total BIGINT;

    IF @month IS NOT NULL
    BEGIN
        SET @period_start =
            CONVERT(DATETIME, DATEFROMPARTS(@year, @month, 1));
        SET @next_period_start = DATEADD(MONTH, 1, @period_start);
    END;

    SELECT @total = COUNT_BIG(*)
    FROM dbo.cargo_service AS cs
    WHERE cs.status = @status_id
      AND cs.deleted_at IS NULL
      AND
      (
          @period_start IS NULL
          OR
          (
              cs.created_at >= @period_start
              AND cs.created_at < @next_period_start
          )
      );

    RETURN @total;
END
GO

-- =========================================================
-- 2.2 PAGOS: FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_cargo_service_total_paid
(
    @cargo_service_id INT
)
RETURNS DECIMAL(12, 2)
AS
BEGIN
    DECLARE @total_paid DECIMAL(12, 2);

    SELECT @total_paid = COALESCE(SUM(pr.amount), 0)
    FROM dbo.payment_receipt AS pr
    WHERE pr.cargo_service_id = @cargo_service_id
      AND pr.deleted_at IS NULL;

    RETURN @total_paid;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_cargo_service_balance
(
    @cargo_service_id INT
)
RETURNS DECIMAL(12, 2)
AS
BEGIN
    DECLARE @agreed_price DECIMAL(12, 2);
    DECLARE @status INT;

    SELECT
        @agreed_price = cs.agreed_price,
        @status = cs.status
    FROM dbo.cargo_service AS cs
    WHERE cs.id = @cargo_service_id
      AND cs.deleted_at IS NULL;

    IF @status IS NULL OR @status = 5
        RETURN NULL;

    RETURN @agreed_price - dbo.fn_cargo_service_total_paid(@cargo_service_id);
END
GO


CREATE OR ALTER FUNCTION dbo.fn_is_service_fully_paid
(
    @cargo_service_id INT
)
RETURNS BIT
AS
BEGIN
    DECLARE @balance DECIMAL(12, 2);

    SET @balance = dbo.fn_cargo_service_balance(@cargo_service_id);

    IF @balance IS NULL
        RETURN 0;

    IF @balance <= 0
        RETURN 1;

    RETURN 0;
END
GO

---------------------------------------
--Ejemplo de uso
--SELECT dbo.fn_cargo_service_suggest_price(3, 16) AS suggested_route_cost;
---------------------------------------
CREATE OR ALTER FUNCTION dbo.fn_cargo_service_suggest_price
(
    @origin_node INT,
    @destination_node INT
)
RETURNS DECIMAL(12, 2)
AS
BEGIN
    IF @origin_node IS NULL OR @destination_node IS NULL
        RETURN NULL;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.nodes
        WHERE id = @origin_node
          AND listed = 1
          AND deleted_at IS NULL
    )
        RETURN NULL;

    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.nodes
        WHERE id = @destination_node
          AND listed = 1
          AND deleted_at IS NULL
    )
        RETURN NULL;

    IF @origin_node = @destination_node
        RETURN 0;

    DECLARE @distances TABLE
    (
        node_id INT NOT NULL PRIMARY KEY,
        total_cost DECIMAL(28, 2) NULL,
        visited BIT NOT NULL DEFAULT 0
    );

    INSERT INTO @distances (node_id, total_cost)
    SELECT id, NULL
    FROM dbo.nodes
    WHERE deleted_at IS NULL;

    UPDATE @distances
    SET total_cost = 0
    WHERE node_id = @origin_node;

    DECLARE @current_node INT;
    DECLARE @current_cost DECIMAL(28, 2);
    DECLARE @destination_cost DECIMAL(28, 2);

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

        UPDATE destination
        SET total_cost = CONVERT(
            DECIMAL(28, 2),
            @current_cost + CONVERT(DECIMAL(13, 2), edge.gas_cost + edge.cash_cost)
        )
        FROM @distances AS destination
        INNER JOIN dbo.edges AS edge
            ON edge.destination_node = destination.node_id
        WHERE edge.origin_node = @current_node
          AND edge.deleted_at IS NULL
          AND edge.gas_cost + edge.cash_cost >= 0
          AND destination.visited = 0
          AND
          (
              destination.total_cost IS NULL
              OR @current_cost + edge.gas_cost + edge.cash_cost
                    < destination.total_cost
          );
    END;

    SELECT @destination_cost = total_cost
    FROM @distances
    WHERE node_id = @destination_node;

    IF @destination_cost IS NULL
        RETURN NULL;

    RETURN CONVERT(DECIMAL(12, 2), @destination_cost);
END
GO

-- =========================================================
-- 3.2 CLIENTES: FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_customer_total_services
(
    @customer_id INT
)
RETURNS BIGINT
AS
BEGIN
    DECLARE @total BIGINT;

    SELECT @total = COUNT_BIG(*)
    FROM dbo.cargo_service
    WHERE customer_id = @customer_id
      AND deleted_at IS NULL;

    RETURN COALESCE(@total, 0);
END
GO


CREATE OR ALTER FUNCTION dbo.fn_customer_is_frequent
(
    @customer_id INT,
    @min_services INT
)
RETURNS BIT
AS
BEGIN
    IF @customer_id IS NULL OR @min_services IS NULL OR @min_services < 0
        RETURN 0;

    IF
    (
        SELECT COUNT_BIG(*)
        FROM dbo.cargo_service
        WHERE customer_id = @customer_id
          AND status = 4
          AND deleted_at IS NULL
    ) > @min_services
        RETURN 1;

    RETURN 0;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_customer_total_loyalty_points()
RETURNS DECIMAL(19, 2)
AS
BEGIN
    DECLARE @points DECIMAL(19, 2);

    SELECT @points = COALESCE(SUM(loyalty_points), 0)
    FROM dbo.customer
    WHERE deleted_at IS NULL;

    RETURN @points;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_customer_active_services_count()
RETURNS BIGINT
AS
BEGIN
    DECLARE @total BIGINT;

    SELECT @total = COUNT_BIG(DISTINCT cs.customer_id)
    FROM dbo.cargo_service AS cs
    INNER JOIN dbo.customer AS c
        ON c.user_id = cs.customer_id
       AND c.deleted_at IS NULL
    INNER JOIN dbo.users AS u
        ON u.id = c.user_id
       AND u.is_active = 1
    WHERE cs.status IN (2, 3)
      AND cs.deleted_at IS NULL;

    RETURN COALESCE(@total, 0);
END
GO


-- =========================================================
-- 3.3 CONDUCTORES: FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_get_driver_assigned_car
(
    @driver_id INT
)
RETURNS VARCHAR(20)
AS
BEGIN
    DECLARE @plate VARCHAR(20);

    SELECT TOP (1) @plate = plate
    FROM dbo.car
    WHERE driver_id = @driver_id
      AND deleted_at IS NULL
    ORDER BY plate;

    RETURN @plate;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_driver_completed_services_count
(
    @driver_id INT
)
RETURNS BIGINT
AS
BEGIN
    DECLARE @total BIGINT;

    SELECT @total = COUNT_BIG(*)
    FROM dbo.cargo_service
    WHERE driver_id = @driver_id
      AND status = 4
      AND deleted_at IS NULL;

    RETURN COALESCE(@total, 0);
END
GO


CREATE OR ALTER FUNCTION dbo.fn_driver_operational_status
(
    @driver_id INT
)
RETURNS VARCHAR(20)
AS
BEGIN
    IF NOT EXISTS
    (
        SELECT 1
        FROM dbo.driver AS d
        INNER JOIN dbo.users AS u ON u.id = d.user_id
        WHERE d.user_id = @driver_id
          AND d.deleted_at IS NULL
          AND u.is_active = 1
    )
        RETURN NULL;

    IF dbo.fn_get_driver_assigned_car(@driver_id) IS NULL
        RETURN 'En Reserva';

    IF EXISTS
    (
        SELECT 1
        FROM dbo.cargo_service
        WHERE driver_id = @driver_id
          AND status = 3
          AND deleted_at IS NULL
    )
        RETURN 'En Ruta';

    RETURN 'Disponible';
END
GO


CREATE OR ALTER FUNCTION dbo.fn_driver_get_car_owner
(
    @driver_id INT
)
RETURNS NVARCHAR(301)
AS
BEGIN
    DECLARE @owner_name NVARCHAR(301);

    SELECT TOP (1)
        @owner_name = NULLIF(
            LTRIM(RTRIM(CONCAT(owner_user.first_name, N' ',
                               owner_user.last_name))), N'')
    FROM dbo.car AS c
    INNER JOIN dbo.car_owner AS co
        ON co.user_id = c.car_owner_id
       AND co.deleted_at IS NULL
    INNER JOIN dbo.users AS owner_user
        ON owner_user.id = co.user_id
    WHERE c.driver_id = @driver_id
      AND c.deleted_at IS NULL
    ORDER BY c.plate;

    RETURN @owner_name;
END
GO


-- =========================================================
-- 3.4 PROPIETARIOS: FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_owner_get_cars
(
    @car_owner_id INT
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        c.plate,
        c.brand,
        c.model,
        c.color,
        c.capacity,
        c.driver_id,
        NULLIF(LTRIM(RTRIM(CONCAT(driver_user.first_name, N' ',
                                  driver_user.last_name))), N'') AS driver_name
    FROM dbo.car AS c
    LEFT JOIN dbo.driver AS d
        ON d.user_id = c.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS driver_user
        ON driver_user.id = d.user_id
    WHERE c.car_owner_id = @car_owner_id
      AND c.deleted_at IS NULL
);
GO


CREATE OR ALTER FUNCTION dbo.fn_owner_car_count
(
    @car_owner_id INT
)
RETURNS BIGINT
AS
BEGIN
    DECLARE @total BIGINT;

    SELECT @total = COUNT_BIG(*)
    FROM dbo.car
    WHERE car_owner_id = @car_owner_id
      AND deleted_at IS NULL;

    RETURN COALESCE(@total, 0);
END
GO


CREATE OR ALTER FUNCTION dbo.fn_owner_is_multi_vehicle
(
    @car_owner_id INT
)
RETURNS BIT
AS
BEGIN
    IF dbo.fn_owner_car_count(@car_owner_id) >= 2
        RETURN 1;

    RETURN 0;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_fleet_cars_with_driver_count()
RETURNS BIGINT
AS
BEGIN
    DECLARE @total BIGINT;

    SELECT @total = COUNT_BIG(*)
    FROM dbo.car AS c
    INNER JOIN dbo.driver AS d
        ON d.user_id = c.driver_id
       AND d.deleted_at IS NULL
    INNER JOIN dbo.users AS u
        ON u.id = d.user_id
       AND u.is_active = 1
    WHERE c.deleted_at IS NULL;

    RETURN COALESCE(@total, 0);
END
GO


-- =========================================================
-- 4.1 VEHÍCULOS: FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_car_operational_status
(
    @plate VARCHAR(20)
)
RETURNS VARCHAR(30)
AS
BEGIN
    DECLARE @driver_id INT;
    DECLARE @in_maintenance BIT;

    SELECT
        @driver_id = c.driver_id,
        @in_maintenance = c.in_maintenance
    FROM dbo.car AS c
    WHERE c.plate = @plate
      AND c.deleted_at IS NULL;

    IF @@ROWCOUNT = 0
        RETURN NULL;

    IF @in_maintenance = 1
        RETURN 'En Mantenimiento';

    IF EXISTS
    (
        SELECT 1
        FROM dbo.cargo_service AS cs
        WHERE cs.driver_id = @driver_id
          AND cs.status = 3
          AND cs.deleted_at IS NULL
    )
        RETURN 'En Ruta';

    IF EXISTS
    (
        SELECT 1
        FROM dbo.driver AS d
        INNER JOIN dbo.users AS u ON u.id = d.user_id
        WHERE d.user_id = @driver_id
          AND d.deleted_at IS NULL
          AND u.is_active = 1
    )
        RETURN 'En Operación';

    RETURN 'Disponible';
END
GO


CREATE OR ALTER FUNCTION dbo.fn_car_assigned_driver_name
(
    @plate VARCHAR(20)
)
RETURNS NVARCHAR(301)
AS
BEGIN
    DECLARE @driver_name NVARCHAR(301);

    SELECT
        @driver_name = NULLIF(
            LTRIM(RTRIM(CONCAT(u.first_name, N' ', u.last_name))),
            N''
        )
    FROM dbo.car AS c
    INNER JOIN dbo.driver AS d
        ON d.user_id = c.driver_id
       AND d.deleted_at IS NULL
    INNER JOIN dbo.users AS u
        ON u.id = d.user_id
       AND u.is_active = 1
    WHERE c.plate = @plate
      AND c.deleted_at IS NULL;

    RETURN @driver_name;
END
GO


CREATE OR ALTER FUNCTION dbo.fn_car_fleet_ratio()
RETURNS DECIMAL(5, 2)
AS
BEGIN
    DECLARE @total BIGINT;
    DECLARE @operational BIGINT;

    SELECT
        @total = COUNT_BIG(*),
        @operational = COUNT_BIG(
            CASE WHEN c.driver_id IS NOT NULL
                       AND c.in_maintenance = 0
                       AND d.user_id IS NOT NULL
                 THEN 1 END
        )
    FROM dbo.car AS c
    LEFT JOIN dbo.driver AS d
        ON d.user_id = c.driver_id
       AND d.deleted_at IS NULL
    LEFT JOIN dbo.users AS u
        ON u.id = d.user_id
       AND u.is_active = 1
    WHERE c.deleted_at IS NULL
      AND (d.user_id IS NULL OR u.id IS NOT NULL);

    IF @total = 0
        RETURN 0;

    RETURN CONVERT(DECIMAL(5, 2), @operational * 100.0 / @total);
END
GO


-- =========================================================
-- 5.2 NODOS: FUNCIONES
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_nodes_get_listed()
RETURNS TABLE
AS
RETURN
(
    SELECT
        id,
        city_name,
        state,
        latitude,
        longitude,
        listed
    FROM dbo.nodes
    WHERE listed = 1
      AND deleted_at IS NULL
);
GO


-- =========================================================
-- 5.3 RUTAS: FUNCIÓN DE COSTOS DIRECTOS IDA/RETORNO
-- =========================================================

CREATE OR ALTER FUNCTION dbo.fn_calculate_route_costs
(
    @origin_node INT,
    @destination_node INT
)
RETURNS TABLE
AS
RETURN
(
    SELECT
        direction.leg,
        direction.origin_node,
        direction.destination_node,
        CONVERT(BIT, CASE WHEN e.origin_node IS NULL THEN 0 ELSE 1 END)
            AS route_found,
        e.range_km,
        e.time_lapse,
        CASE
            WHEN e.time_lapse IS NULL THEN NULL
            ELSE DATEDIFF(SECOND, CONVERT(TIME, '00:00:00'), e.time_lapse)
        END AS travel_seconds,
        e.gas_cost,
        e.cash_cost,
        CASE
            WHEN e.origin_node IS NULL THEN NULL
            ELSE e.gas_cost + e.cash_cost
        END AS total_cost,
        e.locked_road,
        e.updated_at AS last_updated_at
    FROM
    (
        VALUES
            ('Ida', @origin_node, @destination_node),
            ('Retorno', @destination_node, @origin_node)
    ) AS direction(leg, origin_node, destination_node)
    LEFT JOIN dbo.edges AS e
        ON e.origin_node = direction.origin_node
       AND e.destination_node = direction.destination_node
       AND e.deleted_at IS NULL
       AND EXISTS
       (
           SELECT 1
           FROM dbo.nodes AS origin
           WHERE origin.id = e.origin_node
             AND origin.deleted_at IS NULL
       )
       AND EXISTS
       (
           SELECT 1
           FROM dbo.nodes AS destination
           WHERE destination.id = e.destination_node
             AND destination.deleted_at IS NULL
       )
);
GO




SELECT
    COUNT(*) AS total_functions,
    COUNT(CASE WHEN name LIKE 'fn_%' THEN 1 END) AS dashboard_functions
FROM sys.objects
WHERE type IN ('FN', 'IF', 'TF')
  AND is_ms_shipped = 0;

SELECT
    name AS function_name,
    CASE type
        WHEN 'FN' THEN 'Escalar'
        WHEN 'IF' THEN 'Tabla inline'
        WHEN 'TF' THEN 'Tabla'
    END AS function_type
FROM sys.objects
WHERE type IN ('FN', 'IF', 'TF')
  AND is_ms_shipped = 0
  AND name LIKE 'fn_%'
ORDER BY name;