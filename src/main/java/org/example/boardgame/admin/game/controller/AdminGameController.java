package org.example.boardgame.admin.game.controller;

import org.example.boardgame.admin.game.dto.SaveResult;
import org.example.boardgame.admin.game.dto.SaveResult.Outcome;
import org.example.boardgame.admin.game.form.GameForm;
import org.example.boardgame.admin.game.service.AdminGameService;
import org.example.boardgame.admin.game.service.GamePageService;
import org.example.boardgame.security.AdminUser;

import jakarta.validation.Valid;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.validation.BindingResult;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.ModelAttribute;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

import java.util.Optional;

/** Haldur: games list, game view, registering, editing, activating and deactivating a game (Mängude FAS). */
@Controller
@RequestMapping("/admin/games")
public class AdminGameController {

    private final AdminGameService games;
    private final GamePageService pages;
    private final GameFormView formView;

    public AdminGameController(AdminGameService games, GamePageService pages, GameFormView formView) {
        this.games = games;
        this.pages = pages;
        this.formView = formView;
    }

    @GetMapping
    public String list(@RequestParam(defaultValue = "ALL") String status,
                       @RequestParam(required = false) String q, Model model) {
        model.addAttribute("page", pages.list(status, q));
        return "admin/games";
    }

    @GetMapping("/{id}")
    public String view(@PathVariable int id, Model model) {
        model.addAttribute("page", pages.view(id));
        return "admin/game-view";
    }

    @GetMapping("/new")
    public String createForm(Model model) {
        return formView.show(model, null, new GameForm());
    }

    /** "Save draft" ({@code draft}) only registers the game; the main button also activates it. */
    @PostMapping
    public String create(@Valid @ModelAttribute("gameForm") GameForm form, BindingResult errors,
                         @RequestParam(required = false) String draft,
                         @AuthenticationPrincipal AdminUser admin, Model model, RedirectAttributes redirect) {
        Optional<SaveResult> result = Actions.attempt(errors,
                () -> games.create(form, draft != null, admin.appUserId()));
        return afterSave(result, null, form, errors, model, redirect);
    }

    @GetMapping("/{id}/edit")
    public String editForm(@PathVariable int id, Model model, RedirectAttributes redirect) {
        if (pages.isClosed(id)) {
            redirect.addFlashAttribute("error", "error.game.closed");
            return GamePaths.game(id);
        }
        return formView.show(model, id);
    }

    @PostMapping("/{id}")
    public String update(@PathVariable int id, @Valid @ModelAttribute("gameForm") GameForm form, BindingResult errors,
                         @RequestParam(required = false) String draft,
                         @AuthenticationPrincipal AdminUser admin, Model model, RedirectAttributes redirect) {
        Optional<SaveResult> result = Actions.attempt(errors,
                () -> games.update(id, form, draft != null, admin.appUserId()));
        return afterSave(result, id, form, errors, model, redirect);
    }

    /** OP3: takes an active game out of the catalog. */
    @PostMapping("/{id}/deactivate")
    public String deactivate(@PathVariable int id, @AuthenticationPrincipal AdminUser admin,
                             RedirectAttributes redirect) {
        Actions.button(redirect, () -> games.deactivate(id, admin.appUserId()), "notice.game.deactivated",
                e -> GameErrors.statusChangeError(e, "error.game.deactivate"));
        return GamePaths.game(id);
    }

    /** OP2: returns an inactive game to the catalog. */
    @PostMapping("/{id}/activate")
    public String activate(@PathVariable int id, @AuthenticationPrincipal AdminUser admin,
                           RedirectAttributes redirect) {
        Actions.button(redirect, () -> games.activate(id, admin.appUserId()), "notice.game.activated",
                e -> GameErrors.statusChangeError(e, "error.game.activate"));
        return GamePaths.game(id);
    }

    /**
     * Shows the form again when saving failed or the game was changed meanwhile;
     * otherwise redirects with the outcome.
     *
     * @param gameId null for a new game
     */
    private String afterSave(Optional<SaveResult> result, Integer gameId, GameForm form, BindingResult errors,
                             Model model, RedirectAttributes redirect) {
        if (result.isPresent() && result.get().outcome() != Outcome.STALE) {
            return redirectAfterSave(result.get(), redirect);
        }
        if (result.isPresent()) {
            errors.reject("error.game.stale");
        }
        return formView.show(model, gameId, form);
    }

    /** A draft and a refused activation return to the form; the form then shows what is missing. */
    private static String redirectAfterSave(SaveResult result, RedirectAttributes redirect) {
        int id = result.gameId();
        return switch (result.outcome()) {
            case DRAFT_SAVED -> withNotice(redirect, "notice.game.draftSaved", GamePaths.edit(id));
            case ACTIVATION_FAILED -> {
                redirect.addFlashAttribute("activationFailed", true);
                yield GamePaths.edit(id);
            }
            case ACTIVATED -> withNotice(redirect, "notice.game.activated", GamePaths.game(id));
            case SAVED, STALE -> withNotice(redirect, "notice.game.saved", GamePaths.game(id));
        };
    }

    private static String withNotice(RedirectAttributes redirect, String notice, String target) {
        redirect.addFlashAttribute("notice", notice);
        return target;
    }
}
