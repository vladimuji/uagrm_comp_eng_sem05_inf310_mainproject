USE logistics;
GO

CREATE TABLE games (
    id          INT IDENTITY(1,1) PRIMARY KEY,
    board       CHAR(9)     NOT NULL DEFAULT '---------', -- '-' empty, 'X', 'O'
    turn        CHAR(1)     NOT NULL DEFAULT 'X',
    mode        VARCHAR(10) NOT NULL,                      -- human | minimax | ml
    status      VARCHAR(10) NOT NULL DEFAULT 'playing',    -- playing | X | O | draw
    created_at  DATETIME    NOT NULL DEFAULT GETDATE(),
    updated_at  DATETIME    NOT NULL DEFAULT GETDATE(),
    CONSTRAINT CK_games_mode   CHECK (mode IN ('human','minimax','ml')),
    CONSTRAINT CK_games_turn   CHECK (turn IN ('X','O')),
    CONSTRAINT CK_games_status CHECK (status IN ('playing','X','O','draw'))
);
GO

CREATE TABLE game_moves (
    game_id      INT     NOT NULL,
    move_number  INT     NOT NULL,
    cell         TINYINT NOT NULL,   -- 0..8 (row*3 + column)
    mark         CHAR(1) NOT NULL,
    board_before CHAR(9) NOT NULL,   -- state the player saw: ML features
    CONSTRAINT PK_game_moves PRIMARY KEY (game_id, move_number),
    CONSTRAINT FK_game_moves_games FOREIGN KEY (game_id)
        REFERENCES games(id) ON DELETE CASCADE,
    CONSTRAINT CK_game_moves_cell CHECK (cell BETWEEN 0 AND 8),
    CONSTRAINT CK_game_moves_mark CHECK (mark IN ('X','O'))
);
GO