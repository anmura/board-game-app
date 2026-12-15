package org.example.boardgame.admin.game.form;

final class FormText {

    private FormText() {
    }

    static String trim(String value) {
        return value == null ? null : value.trim();
    }

    static String trimToEmpty(String value) {
        return value == null ? "" : value.trim();
    }

    static String blankToNull(String value) {
        return value == null || value.isBlank() ? null : value.trim();
    }
}
