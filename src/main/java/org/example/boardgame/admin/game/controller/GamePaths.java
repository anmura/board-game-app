package org.example.boardgame.admin.game.controller;

/** Redirects to the administrator's game pages. */
final class GamePaths {

    private GamePaths() {
    }

    static String game(int gameId) {
        return "redirect:/admin/games/" + gameId;
    }

    static String edit(int gameId) {
        return game(gameId) + "/edit";
    }

    /** @param section id of the form section to scroll to, e.g. "photos" */
    static String edit(int gameId, String section) {
        return edit(gameId) + "#" + section;
    }
}
