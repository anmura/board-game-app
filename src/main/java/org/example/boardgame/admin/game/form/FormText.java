package org.example.boardgame.admin.game.form;

/** Cleaning of text typed into the forms. */
final class FormText {

    private FormText() {
    }

    static String trim(String value) {
        return value == null ? null : value.trim();
    }

    /** An optional field left empty is stored as NULL. */
    static String blankToNull(String value) {
        return value == null || value.isBlank() ? null : value.trim();
    }
}
