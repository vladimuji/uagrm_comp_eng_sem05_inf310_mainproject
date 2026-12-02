-- =====================================================================
-- 10) updated_at TRIGGERS
-- SQL Server does not refresh updated_at by itself. One AFTER UPDATE
-- trigger per table, generated here from each table's primary key.
-- "users" is excluded from the loop: it has its own trigger below
-- (Django's login only changes last_login and must not count as an edit).
-- To cover a future table: add it to the list and re-run this section
-- (CREATE OR ALTER makes it safe to repeat).
-- =====================================================================

DECLARE @tables TABLE (name SYSNAME);
INSERT INTO @tables (name) VALUES
('auth_group'), ('auth_group_permissions'), ('auth_permission'),
('car'), ('car_owner'), ('cargo_service'), ('cargo_type'), ('customer'),
('driver'), ('edges'), ('geographic_zone'), ('nodes'), ('payment_method'),
('payment_receipt'), ('service_status'), ('staff'),
('users_addresses'), ('users_groups'), ('users_mobiles'),
('users_user_permissions');

DECLARE @t SYSNAME, @join NVARCHAR(MAX), @sql NVARCHAR(MAX), @msg NVARCHAR(200);

DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT name FROM @tables;
OPEN c;
FETCH NEXT FROM c INTO @t;
WHILE @@FETCH_STATUS = 0
BEGIN
    -- JOIN condition built from the table's primary key columns
    SET @join = NULL;
    SELECT @join = STRING_AGG(
               CAST('t.' + QUOTENAME(col.name) + ' = i.' + QUOTENAME(col.name) AS NVARCHAR(MAX)),
               ' AND ') WITHIN GROUP (ORDER BY ic.key_ordinal)
    FROM sys.indexes ix
    JOIN sys.index_columns ic ON ic.object_id = ix.object_id AND ic.index_id = ix.index_id
    JOIN sys.columns col      ON col.object_id = ic.object_id AND col.column_id = ic.column_id
    WHERE ix.object_id = OBJECT_ID('dbo.' + @t) AND ix.is_primary_key = 1;

    IF @join IS NULL
    BEGIN
        SET @msg = CONCAT(N'No primary key found for table ', @t);
        THROW 50001, @msg, 1;
    END

    SET @sql = N'
CREATE OR ALTER TRIGGER dbo.' + QUOTENAME('trg_' + @t + '_updated_at') + N'
ON dbo.' + QUOTENAME(@t) + N'
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF UPDATE(updated_at) RETURN;  -- do not override a manual value
    UPDATE t
    SET updated_at = GETUTCDATE()
    FROM dbo.' + QUOTENAME(@t) + N' t
    JOIN inserted i ON ' + @join + N';
END;';
    EXEC sp_executesql @sql;

    FETCH NEXT FROM c INTO @t;
END
CLOSE c;
DEALLOCATE c;
GO

-- users: only real edits bump updated_at (a login only changes last_login)
CREATE OR ALTER TRIGGER dbo.trg_users_updated_at
ON dbo.users
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF UPDATE(updated_at) RETURN;
    IF NOT (   UPDATE(password)   OR UPDATE(is_superuser) OR UPDATE(username)
            OR UPDATE(first_name) OR UPDATE(last_name)    OR UPDATE(email)
            OR UPDATE(is_staff)   OR UPDATE(is_active)    OR UPDATE(ci)
            OR UPDATE(deleted_at))
        RETURN;

    UPDATE u
    SET updated_at = GETUTCDATE()
    FROM dbo.users u
    JOIN inserted i ON u.id = i.id;
END;
GO

-- ---------------------------------------------------------
-- Audit trigger on nodes (AFTER INSERT/UPDATE/DELETE)
-- Fires no matter whether the DML came from a proc, raw
-- SQL, or (in theory) the ORM.
-- ---------------------------------------------------------
CREATE OR ALTER TRIGGER dbo.trg_audit_nodes
ON dbo.nodes
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
    BEGIN
        INSERT INTO dbo.audit_log (table_name, operation, row_id, old_values, new_values)
        SELECT 'nodes', 'UPDATE', i.id,
               (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
               (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
        FROM inserted i
        JOIN deleted d ON d.id = i.id;
    END
    ELSE IF EXISTS (SELECT 1 FROM inserted)
    BEGIN
        INSERT INTO dbo.audit_log (table_name, operation, row_id, new_values)
        SELECT 'nodes', 'INSERT', i.id,
               (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
        FROM inserted i;
    END
    ELSE IF EXISTS (SELECT 1 FROM deleted)
    BEGIN
        INSERT INTO dbo.audit_log (table_name, operation, row_id, old_values)
        SELECT 'nodes', 'DELETE', d.id,
               (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
        FROM deleted d;
    END
END
GO


-- ---------------------------------------------------------
-- Delete any route/edge that points to a deleted node.
-- This keeps the graph consistent when a node is removed.
-- ---------------------------------------------------------
-- CREATE OR ALTER TRIGGER dbo.trg_delete_edges_for_deleted_node
-- ON dbo.nodes
-- AFTER DELETE
-- AS
-- BEGIN
--     SET NOCOUNT ON;

--     DELETE e
--     FROM dbo.edges AS e
--     INNER JOIN deleted AS d
--         ON e.origin_node = d.id
--         OR e.destination_node = d.id;
-- END
-- GO

-- =========================================================
-- TRIGGER: BAJA LÓGICA DE ARISTAS AL DAR DE BAJA UN NODO
-- Reemplaza dbo.trg_delete_edges_for_deleted_node.
-- =========================================================

CREATE OR ALTER TRIGGER dbo.trg_delete_edges_for_deleted_node
ON dbo.nodes
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @removed_nodes TABLE
    (
        id INT NOT NULL PRIMARY KEY
    );

    INSERT INTO @removed_nodes (id)
    SELECT d.id
    FROM deleted AS d
    LEFT JOIN inserted AS i
        ON i.id = d.id
    WHERE i.id IS NULL
       OR (d.deleted_at IS NULL AND i.deleted_at IS NOT NULL);

    UPDATE e
    SET deleted_at = GETUTCDATE()
    FROM dbo.edges AS e
    INNER JOIN @removed_nodes AS removed
        ON removed.id = e.origin_node
        OR removed.id = e.destination_node
    WHERE e.deleted_at IS NULL;
END
GO


-- =========================================================
-- 7.2 TRIGGERS DE INTEGRIDAD
-- =========================================================

CREATE OR ALTER TRIGGER dbo.trg_car_driver_unique_assignment
ON dbo.car
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT i.driver_id
        FROM inserted AS i
        WHERE i.driver_id IS NOT NULL
          AND i.deleted_at IS NULL
        GROUP BY i.driver_id
        HAVING COUNT(*) > 1
    )
       OR EXISTS
       (
           SELECT i.driver_id
           FROM inserted AS i
           INNER JOIN dbo.car AS c
               ON c.driver_id = i.driver_id
              AND c.plate <> i.plate
              AND c.deleted_at IS NULL
           WHERE i.driver_id IS NOT NULL
             AND i.deleted_at IS NULL
       )
    BEGIN
        THROW 57010, N'Un conductor solo puede estar asignado a un vehículo activo.', 1;
    END;
END
GO


CREATE OR ALTER TRIGGER dbo.trg_car_on_driver_delete
ON dbo.driver
AFTER DELETE
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE c
    SET c.driver_id = NULL
    FROM dbo.car AS c
    INNER JOIN deleted AS d
        ON c.driver_id = d.user_id
    WHERE c.deleted_at IS NULL;
END
GO


CREATE OR ALTER TRIGGER dbo.trg_cargo_service_on_driver_delete
ON dbo.driver
AFTER DELETE
AS
BEGIN
    SET NOCOUNT ON;

    UPDATE cs
    SET cs.driver_id = NULL
    FROM dbo.cargo_service AS cs
    INNER JOIN deleted AS d
        ON cs.driver_id = d.user_id
    WHERE cs.status = 1
      AND cs.deleted_at IS NULL;
END
GO


CREATE OR ALTER TRIGGER dbo.trg_payment_update_loyalty_points
ON dbo.payment_receipt
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH point_changes AS
    (
        SELECT
            i.customer_id,
            SUM(i.amount) AS delta
        FROM inserted AS i
        WHERE i.deleted_at IS NULL
        GROUP BY i.customer_id

        UNION ALL

        SELECT
            d.customer_id,
            -SUM(d.amount)
        FROM deleted AS d
        WHERE d.deleted_at IS NULL
        GROUP BY d.customer_id
    ),
    grouped_changes AS
    (
        SELECT
            customer_id,
            SUM(delta) AS delta
        FROM point_changes
        GROUP BY customer_id
    )
    UPDATE c
    SET c.loyalty_points =
        CASE
            WHEN c.loyalty_points + g.delta < 0 THEN 0
            ELSE c.loyalty_points + g.delta
        END
    FROM dbo.customer AS c
    INNER JOIN grouped_changes AS g
        ON g.customer_id = c.user_id
    WHERE g.delta <> 0;
END
GO


-- =========================================================
-- 7.3 TRIGGERS DE AUDITORÍA AUTOMÁTICA
-- Cubre: cargo_service, payment_receipt, nodes, edges,
-- car, customer, driver, staff y car_owner.
-- =========================================================

-- DECLARE @audit_tables TABLE
-- (
--     table_name SYSNAME NOT NULL PRIMARY KEY
-- );

-- INSERT INTO @audit_tables (table_name)
-- VALUES
--     ('cargo_service'),
--     ('payment_receipt'),
--     ('nodes'),
--     ('edges'),
--     ('car'),
--     ('customer'),
--     ('driver'),
--     ('staff'),
--     ('car_owner');

-- DECLARE @table_name SYSNAME;
-- DECLARE @join_sql NVARCHAR(MAX);
-- DECLARE @row_id_insert_sql NVARCHAR(MAX);
-- DECLARE @row_id_update_sql NVARCHAR(MAX);
-- DECLARE @row_id_delete_sql NVARCHAR(MAX);
-- DECLARE @trigger_sql NVARCHAR(MAX);

-- DECLARE audit_cursor CURSOR LOCAL FAST_FORWARD
-- FOR
-- SELECT table_name
-- FROM @audit_tables;

-- OPEN audit_cursor;
-- FETCH NEXT FROM audit_cursor INTO @table_name;

-- WHILE @@FETCH_STATUS = 0
-- BEGIN
--     SET @join_sql = NULL;
--     SET @row_id_insert_sql = NULL;
--     SET @row_id_update_sql = NULL;
--     SET @row_id_delete_sql = NULL;

--     SELECT
--         @join_sql = STRING_AGG(
--             CAST(
--                 'i.' + QUOTENAME(column_name)
--                 + ' = d.' + QUOTENAME(column_name)
--                 AS NVARCHAR(MAX)
--             ),
--             ' AND '
--         ) WITHIN GROUP (
--             ORDER BY key_ordinal
--         ),
--         @row_id_insert_sql = STRING_AGG(
--             CAST(
--                 'CAST(i.' + QUOTENAME(column_name) + ' AS VARCHAR(100))'
--                 AS NVARCHAR(MAX)
--             ),
--             ' + ''/'' '
--         ) WITHIN GROUP (
--             ORDER BY key_ordinal
--         ),
--         @row_id_update_sql = STRING_AGG(
--             CAST(
--                 'CAST(i.' + QUOTENAME(column_name) + ' AS VARCHAR(100))'
--                 AS NVARCHAR(MAX)
--             ),
--             ' + ''/'' '
--         ) WITHIN GROUP (
--             ORDER BY key_ordinal
--         ),
--         @row_id_delete_sql = STRING_AGG(
--             CAST(
--                 'CAST(d.' + QUOTENAME(column_name) + ' AS VARCHAR(100))'
--                 AS NVARCHAR(MAX)
--             ),
--             ' + ''/'' '
--         ) WITHIN GROUP (
--             ORDER BY key_ordinal
--         )
--     FROM
--     (
--         SELECT
--             column_name,
--             key_ordinal
--         FROM
--         (
--             SELECT
--                 c.name AS column_name,
--                 ic.key_ordinal
--             FROM sys.tables AS t
--             INNER JOIN sys.indexes AS ix
--                 ON ix.object_id = t.object_id
--                AND ix.is_primary_key = 1
--             INNER JOIN sys.index_columns AS ic
--                 ON ic.object_id = ix.object_id
--                AND ic.index_id = ix.index_id
--             INNER JOIN sys.columns AS c
--                 ON c.object_id = ic.object_id
--                AND c.column_id = ic.column_id
--             WHERE t.object_id = OBJECT_ID('dbo.' + @table_name)
--         ) AS keys
--     ) AS key_columns;

--     IF @join_sql IS NULL
--     BEGIN
--         FETCH NEXT FROM audit_cursor INTO @table_name;
--         CONTINUE;
--     END;

--     DECLARE @trigger_name VARCHAR(200) =
--         'trg_audit_' + @table_name;

--     SET @trigger_sql = N'
-- CREATE OR ALTER TRIGGER dbo.' + QUOTENAME(@trigger_name) + N'
-- ON dbo.' + QUOTENAME(@table_name) + N'
-- AFTER INSERT, UPDATE, DELETE
-- AS
-- BEGIN
--     SET NOCOUNT ON;

--     DECLARE @actor_name VARCHAR(200) =
--         COALESCE(
--             CONVERT(VARCHAR(200), NULLIF(SESSION_CONTEXT(N''actor_name''), N'''')),
--             ''system_trigger''
--         );

--     DECLARE @actor_id INT =
--         TRY_CONVERT(INT, SESSION_CONTEXT(N''actor_id''));

--     DECLARE @ip_address VARCHAR(45) =
--         CONVERT(VARCHAR(45), NULLIF(SESSION_CONTEXT(N''ip_address''), N''''));

--     IF EXISTS (SELECT 1 FROM inserted)
--        AND EXISTS (SELECT 1 FROM deleted)
--     BEGIN
--         INSERT INTO dbo.audit_log
--         (
--             event_type, action_name, table_name, operation, row_id,
--             actor_name, actor_id, ip_address, result_status, is_critical,
--             context_json, trigger_chain, old_values, new_values
--         )
--         SELECT
--             ''TRIGGER'',
--             ''' + @trigger_name + ''',
--             ''' + @table_name + ''',
--             ''UPDATE'',
--             ' + @row_id_update_sql + ',
--             @actor_name,
--             @actor_id,
--             @ip_address,
--             ''OK'',
--             0,
--             N''{"source":"trigger"}'',
--             ''' + @trigger_name + ''',
--             (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
--             (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
--         FROM inserted AS i
--         INNER JOIN deleted AS d
--             ON ' + @join_sql + ';
--     END
--     ELSE IF EXISTS (SELECT 1 FROM inserted)
--     BEGIN
--         INSERT INTO dbo.audit_log
--         (
--             event_type, action_name, table_name, operation, row_id,
--             actor_name, actor_id, ip_address, result_status, is_critical,
--             context_json, trigger_chain, new_values
--         )
--         SELECT
--             ''TRIGGER'',
--             ''' + @trigger_name + ''',
--             ''' + @table_name + ''',
--             ''INSERT'',
--             ' + @row_id_insert_sql + ',
--             @actor_name,
--             @actor_id,
--             @ip_address,
--             ''OK'',
--             0,
--             N''{"source":"trigger"}'',
--             ''' + @trigger_name + ''',
--             (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
--         FROM inserted AS i;
--     END
--     ELSE IF EXISTS (SELECT 1 FROM deleted)
--     BEGIN
--         INSERT INTO dbo.audit_log
--         (
--             event_type, action_name, table_name, operation, row_id,
--             actor_name, actor_id, ip_address, result_status, is_critical,
--             context_json, trigger_chain, old_values
--         )
--         SELECT
--             ''TRIGGER'',
--             ''' + @trigger_name + ''',
--             ''' + @table_name + ''',
--             ''DELETE'',
--             ' + @row_id_delete_sql + ',
--             @actor_name,
--             @actor_id,
--             @ip_address,
--             ''OK'',
--             0,
--             N''{"source":"trigger"}'',
--             ''' + @trigger_name + ''',
--             (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
--         FROM deleted AS d;
--     END
-- END;';

--     EXEC sp_executesql @trigger_sql;

--     FETCH NEXT FROM audit_cursor INTO @table_name;
-- END;

-- CLOSE audit_cursor;
-- DEALLOCATE audit_cursor;
-- GO

DECLARE @audit_tables TABLE
(
    table_name SYSNAME NOT NULL PRIMARY KEY
);

INSERT INTO @audit_tables (table_name)
VALUES
    ('cargo_service'),
    ('payment_receipt'),
    ('nodes'),
    ('edges'),
    ('car'),
    ('customer'),
    ('driver'),
    ('staff'),
    ('car_owner');

DECLARE @table_name SYSNAME;
DECLARE @join_sql NVARCHAR(MAX);
DECLARE @row_insert_sql NVARCHAR(MAX);
DECLARE @row_update_sql NVARCHAR(MAX);
DECLARE @row_delete_sql NVARCHAR(MAX);
DECLARE @trigger_name SYSNAME;
DECLARE @trigger_sql NVARCHAR(MAX);

DECLARE audit_cursor CURSOR LOCAL FAST_FORWARD
FOR
SELECT table_name
FROM @audit_tables;

OPEN audit_cursor;
FETCH NEXT FROM audit_cursor INTO @table_name;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @join_sql =
        CASE @table_name
            WHEN 'edges' THEN
                N'i.origin_node = d.origin_node
                 AND i.destination_node = d.destination_node'
            WHEN 'car' THEN
                N'i.plate = d.plate'
            WHEN 'cargo_service' THEN
                N'i.id = d.id'
            WHEN 'payment_receipt' THEN
                N'i.number = d.number'
            WHEN 'nodes' THEN
                N'i.id = d.id'
            ELSE
                N'i.user_id = d.user_id'
        END;

    SET @row_insert_sql =
        CASE @table_name
            WHEN 'edges' THEN
                N'CONCAT(
                    CAST(i.origin_node AS VARCHAR(100)),
                    ''/'',
                    CAST(i.destination_node AS VARCHAR(100))
                )'
            WHEN 'car' THEN
                N'CAST(i.plate AS VARCHAR(100))'
            WHEN 'payment_receipt' THEN
                N'CAST(i.number AS VARCHAR(100))'
            ELSE
                N'CAST(i.id AS VARCHAR(100))'
        END;

    SET @row_update_sql =
        CASE @table_name
            WHEN 'edges' THEN
                N'CONCAT(
                    CAST(i.origin_node AS VARCHAR(100)),
                    ''/'',
                    CAST(i.destination_node AS VARCHAR(100))
                )'
            WHEN 'car' THEN
                N'CAST(i.plate AS VARCHAR(100))'
            WHEN 'payment_receipt' THEN
                N'CAST(i.number AS VARCHAR(100))'
            WHEN 'cargo_service' THEN
                N'CAST(i.id AS VARCHAR(100))'
            WHEN 'nodes' THEN
                N'CAST(i.id AS VARCHAR(100))'
            ELSE
                N'CAST(i.user_id AS VARCHAR(100))'
        END;

    SET @row_delete_sql =
        CASE @table_name
            WHEN 'edges' THEN
                N'CONCAT(
                    CAST(d.origin_node AS VARCHAR(100)),
                    ''/'',
                    CAST(d.destination_node AS VARCHAR(100))
                )'
            WHEN 'car' THEN
                N'CAST(d.plate AS VARCHAR(100))'
            WHEN 'payment_receipt' THEN
                N'CAST(d.number AS VARCHAR(100))'
            ELSE
                N'CAST(d.id AS VARCHAR(100))'
        END;

    IF @table_name IN ('customer', 'driver', 'staff', 'car_owner')
    BEGIN
        SET @row_insert_sql =
            N'CAST(i.user_id AS VARCHAR(100))';
        SET @row_delete_sql =
            N'CAST(d.user_id AS VARCHAR(100))';
    END;

    SET @trigger_name = 'trg_audit_' + @table_name;

    SET @trigger_sql = N'
CREATE OR ALTER TRIGGER dbo.' + QUOTENAME(@trigger_name) + N'
ON dbo.' + QUOTENAME(@table_name) + N'
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @actor_name VARCHAR(200) =
        COALESCE(
            CONVERT(VARCHAR(200), NULLIF(SESSION_CONTEXT(N''actor_name''), N'''')),
            ''system_trigger''
        );

    DECLARE @actor_id INT =
        TRY_CONVERT(INT, SESSION_CONTEXT(N''actor_id''));

    DECLARE @ip_address VARCHAR(45) =
        CONVERT(VARCHAR(45),
            NULLIF(SESSION_CONTEXT(N''ip_address''), N''''));

    IF EXISTS (SELECT 1 FROM inserted)
       AND EXISTS (SELECT 1 FROM deleted)
    BEGIN
        INSERT INTO dbo.audit_log
        (
            event_type, action_name, table_name, operation, row_id,
            actor_name, actor_id, ip_address, result_status, is_critical,
            context_json, trigger_chain, old_values, new_values
        )
        SELECT
            ''TRIGGER'',
            ''' + @trigger_name + ''',
            ''' + @table_name + ''',
            ''UPDATE'',
            ' + @row_update_sql + ',
            @actor_name,
            @actor_id,
            @ip_address,
            ''OK'',
            0,
            N''{"source":"trigger"}'',
            ''' + @trigger_name + ''',
            (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
            (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
        FROM inserted AS i
        INNER JOIN deleted AS d
            ON ' + @join_sql + ';
    END
    ELSE IF EXISTS (SELECT 1 FROM inserted)
    BEGIN
        INSERT INTO dbo.audit_log
        (
            event_type, action_name, table_name, operation, row_id,
            actor_name, actor_id, ip_address, result_status, is_critical,
            context_json, trigger_chain, new_values
        )
        SELECT
            ''TRIGGER'',
            ''' + @trigger_name + ''',
            ''' + @table_name + ''',
            ''INSERT'',
            ' + @row_insert_sql + ',
            @actor_name,
            @actor_id,
            @ip_address,
            ''OK'',
            0,
            N''{"source":"trigger"}'',
            ''' + @trigger_name + ''',
            (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
        FROM inserted AS i;
    END
    ELSE IF EXISTS (SELECT 1 FROM deleted)
    BEGIN
        INSERT INTO dbo.audit_log
        (
            event_type, action_name, table_name, operation, row_id,
            actor_name, actor_id, ip_address, result_status, is_critical,
            context_json, trigger_chain, old_values
        )
        SELECT
            ''TRIGGER'',
            ''' + @trigger_name + ''',
            ''' + @table_name + ''',
            ''DELETE'',
            ' + @row_delete_sql + ',
            @actor_name,
            @actor_id,
            @ip_address,
            ''OK'',
            0,
            N''{"source":"trigger"}'',
            ''' + @trigger_name + ''',
            (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
        FROM deleted AS d;
    END
END;';

    EXEC sys.sp_executesql @trigger_sql;

    FETCH NEXT FROM audit_cursor INTO @table_name;
END;

CLOSE audit_cursor;
DEALLOCATE audit_cursor;
GO



SELECT
    COUNT(*) AS total_triggers,
    COUNT(CASE WHEN name LIKE 'trg_%' THEN 1 END) AS dashboard_triggers
FROM sys.triggers
WHERE is_ms_shipped = 0;

SELECT
    tr.name AS trigger_name,
    OBJECT_NAME(tr.parent_id) AS table_name,
    tr.is_disabled,
    tr.is_instead_of_trigger
FROM sys.triggers AS tr
WHERE tr.is_ms_shipped = 0
  AND tr.name LIKE 'trg_%'
ORDER BY table_name, tr.name;