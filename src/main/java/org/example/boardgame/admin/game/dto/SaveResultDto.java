package org.example.boardgame.admin.game.dto;

public record SaveResultDto(int gameId, Outcome outcome) {

    public enum Outcome {
        DRAFT_SAVED,
        SAVED,
        ACTIVATED,
        ACTIVATION_FAILED,
        /** Someone changed the game after the form was opened; nothing is saved. */
        STALE
    }
}
