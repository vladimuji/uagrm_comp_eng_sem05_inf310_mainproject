-- ---------------------------------------------------------
-- sp_create_game
-- Status: 0 = OK (returns the new id too)
-- ---------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_create_game
    @mode   VARCHAR(10),
    @status INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dbo.games (mode) VALUES (@mode);
    SET @status = 0;
    SELECT @status AS status, SCOPE_IDENTITY() AS game_id;
END
GO
