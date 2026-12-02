-- ---------------------------------------------------------
-- fn_get_winner(@board) -> 'X' | 'O' | NULL
-- ---------------------------------------------------------
CREATE OR ALTER FUNCTION dbo.fn_get_winner(@board CHAR(9))
RETURNS CHAR(1)
AS
BEGIN
    DECLARE @w CHAR(1) = NULL;

    SELECT TOP 1 @w = SUBSTRING(@board, l.a, 1)
    FROM (VALUES (1,2,3),(4,5,6),(7,8,9),
                 (1,4,7),(2,5,8),(3,6,9),
                 (1,5,9),(3,5,7)) AS l(a, b, c)
    WHERE SUBSTRING(@board, l.a, 1) <> '-'
      AND SUBSTRING(@board, l.a, 1) = SUBSTRING(@board, l.b, 1)
      AND SUBSTRING(@board, l.a, 1) = SUBSTRING(@board, l.c, 1);

    RETURN @w;
END
GO
