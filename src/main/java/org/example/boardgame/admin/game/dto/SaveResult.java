package org.example.boardgame.admin.game.dto;

/** What happened when the game form was saved. */
public record SaveResult(int gameId, Outcome outcome) {

    public enum Outcome {
        /** "Save draft": the game stays as it was (pending, active ...). */
        DRAFT_SAVED,
        /** The changes of a game that was not pending are saved. */
        SAVED,
        /** A pending game was saved and activated. */
        ACTIVATED,
        /** A pending game was saved but the database refused to activate it. */
        ACTIVATION_FAILED,
        /** Someone changed the game after the form was opened; nothing is saved. */
        STALE
    }
}
