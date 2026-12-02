-- ---------------------------------------------------------
-- Audit trigger on game_moves (reuses dbo.audit_log)
-- ---------------------------------------------------------
CREATE OR ALTER TRIGGER dbo.trg_audit_game_moves
ON dbo.game_moves
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.audit_log (table_name, operation, row_id, new_values)
    SELECT 'game_moves', 'INSERT', i.game_id,
           (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i;
END
GO