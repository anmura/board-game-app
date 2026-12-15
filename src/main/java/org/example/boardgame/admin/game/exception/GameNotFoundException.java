package org.example.boardgame.admin.game.exception;

import org.example.boardgame.common.exception.NotFoundException;

public class GameNotFoundException extends NotFoundException {

    public GameNotFoundException(int gameId) {
        super("Game " + gameId + " not found");
    }
}
