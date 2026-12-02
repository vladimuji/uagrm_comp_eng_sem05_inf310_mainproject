-- ---------------------------------------------------------
-- sp_make_move
-- Status: 0 = OK, 1 = game not found, 2 = game over,
--         3 = invalid cell, 4 = cell taken, 5 = not that mark's turn
-- ---------------------------------------------------------
CREATE OR ALTER PROCEDURE dbo.sp_make_move
    @game_id INT,
    @cell    TINYINT,
    @mark    CHAR(1),
    @status  INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @board CHAR(9), @turn CHAR(1), @state VARCHAR(10);

    BEGIN TRANSACTION;

    SELECT @board = board, @turn = turn, @state = status
    FROM dbo.games WITH (UPDLOCK)
    WHERE id = @game_id;

    IF @board IS NULL
    BEGIN SET @status = 1; ROLLBACK; SELECT @status AS status; RETURN; END

    IF @state <> 'playing'
    BEGIN SET @status = 2; ROLLBACK; SELECT @status AS status; RETURN; END

    IF @cell NOT BETWEEN 0 AND 8
    BEGIN SET @status = 3; ROLLBACK; SELECT @status AS status; RETURN; END

    IF SUBSTRING(@board, @cell + 1, 1) <> '-'
    BEGIN SET @status = 4; ROLLBACK; SELECT @status AS status; RETURN; END

    IF @mark <> @turn
    BEGIN SET @status = 5; ROLLBACK; SELECT @status AS status; RETURN; END

    DECLARE @new_board CHAR(9) = STUFF(@board, @cell + 1, 1, @mark);
    DECLARE @winner CHAR(1) = dbo.fn_get_winner(@new_board);
    DECLARE @new_state VARCHAR(10) =
        CASE
            WHEN @winner IS NOT NULL THEN @winner
            WHEN CHARINDEX('-', @new_board) = 0 THEN 'draw'
            ELSE 'playing'
        END;

    INSERT INTO dbo.game_moves (game_id, move_number, cell, mark, board_before)
    SELECT @game_id, COUNT(*) + 1, @cell, @mark, @board
    FROM dbo.game_moves WHERE game_id = @game_id;

    UPDATE dbo.games
    SET board      = @new_board,
        turn       = CASE WHEN @mark = 'X' THEN 'O' ELSE 'X' END,
        status     = @new_state,
        updated_at = GETDATE()
    WHERE id = @game_id;

    COMMIT TRANSACTION;
    SET @status = 0;
    SELECT @status AS status;
END
GO
