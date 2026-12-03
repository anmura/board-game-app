package org.example.boardgame.admin.game.controller;

import org.example.boardgame.admin.game.form.PhotoForm;
import org.example.boardgame.admin.game.service.GamePhotoService;
import org.example.boardgame.security.AdminUser;

import jakarta.validation.Valid;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.validation.BindingResult;
import org.springframework.web.bind.annotation.ModelAttribute;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

/** Photos in the game form: adding, ordering and removing (OP8, OP9, OP11). */
@Controller
@RequestMapping("/admin/games/{id}/photos")
public class GamePhotoController {

    private static final String SECTION = "photos";

    private final GamePhotoService photos;
    private final GameFormView formView;

    public GamePhotoController(GamePhotoService photos, GameFormView formView) {
        this.photos = photos;
        this.formView = formView;
    }

    @PostMapping
    public String add(@PathVariable int id, @Valid @ModelAttribute("photoForm") PhotoForm form, BindingResult errors,
                      @AuthenticationPrincipal AdminUser admin, Model model) {
        if (Actions.run(errors, () -> photos.add(id, form, admin.appUserId()))) {
            return GamePaths.edit(id, SECTION);
        }
        return formView.show(model, id);
    }

    @PostMapping("/{photoId}/move")
    public String move(@PathVariable int id, @PathVariable int photoId, @RequestParam String direction,
                       @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        boolean earlier = "earlier".equals(direction);
        return afterChange(id, Actions.button(redirect,
                () -> photos.move(id, photoId, earlier, admin.appUserId()), null, e -> "error.game.closed"));
    }

    @PostMapping("/{photoId}/delete")
    public String remove(@PathVariable int id, @PathVariable int photoId,
                         @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        return afterChange(id, Actions.button(redirect,
                () -> photos.remove(id, photoId, admin.appUserId()), null, e -> "error.game.closed"));
    }

    /** Only a closed game refuses photo changes; its page then says so. */
    private static String afterChange(int gameId, boolean done) {
        return done ? GamePaths.edit(gameId, SECTION) : GamePaths.game(gameId);
    }
}
