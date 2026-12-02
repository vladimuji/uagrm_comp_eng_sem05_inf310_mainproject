-- ---------------------------------------------------------
-- sp_get_game
-- ---------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_get_game
    @game_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT id, board, turn, mode, status, created_at, updated_at
    FROM dbo.games
    WHERE id = @game_id;
END
GO
