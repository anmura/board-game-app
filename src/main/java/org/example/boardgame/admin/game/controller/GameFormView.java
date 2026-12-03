package org.example.boardgame.admin.game.controller;

import org.example.boardgame.admin.game.form.GameForm;
import org.example.boardgame.admin.game.form.PhotoForm;
import org.example.boardgame.admin.game.form.UnitForm;
import org.example.boardgame.admin.game.service.GamePageService;

import org.springframework.stereotype.Component;
import org.springframework.ui.Model;

/** Shows the game form page; the game, photo and unit controllers all return to it on errors. */
@Component
class GameFormView {

    private final GamePageService pages;

    GameFormView(GamePageService pages) {
        this.pages = pages;
    }

    /** The form of an existing game with its current data. */
    String show(Model model, int gameId) {
        return show(model, gameId, pages.formOf(gameId));
    }

    /** @param gameId null for a new game */
    String show(Model model, Integer gameId, GameForm form) {
        model.addAttribute("page", pages.formPage(gameId, form));
        model.addAttribute("gameForm", form);
        addIfMissing(model, "photoForm", new PhotoForm());
        addIfMissing(model, "unitForm", new UnitForm());
        return "admin/game-form";
    }

    /** A form that failed validation is already in the model with its errors. */
    private static void addIfMissing(Model model, String name, Object form) {
        if (!model.containsAttribute(name)) {
            model.addAttribute(name, form);
        }
    }
}
