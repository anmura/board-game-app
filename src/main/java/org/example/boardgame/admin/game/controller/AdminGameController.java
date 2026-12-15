package org.example.boardgame.admin.game.controller;

import org.example.boardgame.admin.game.dto.GameOverviewDto;
import org.example.boardgame.admin.game.dto.SaveResultDto;
import org.example.boardgame.admin.game.exception.GameRuleMessages;
import org.example.boardgame.admin.game.form.GameForm;
import org.example.boardgame.admin.game.form.PhotoForm;
import org.example.boardgame.admin.game.form.UnitForm;
import org.example.boardgame.admin.game.service.AdminGameService;
import org.example.boardgame.admin.game.service.GameQueryService;
import org.example.boardgame.common.exception.RuleViolationException;
import org.example.boardgame.common.web.Flash;
import org.example.boardgame.security.AdminUser;

import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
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

import java.time.OffsetDateTime;
import java.time.format.DateTimeFormatter;

@Controller
@RequestMapping("/admin/games")
public class AdminGameController {

    private static final String LIST_VIEW = "admin/games";
    private static final String GAME_VIEW = "admin/game-view";
    private static final String FORM_VIEW = "admin/game-form";
    private static final String TO_GAME = "redirect:/admin/games/{id}";
    private static final String TO_EDIT = "redirect:/admin/games/{id}/edit";
    private static final String WINDOW_LOCK = "windowEditLock";

    private final AdminGameService games;
    private final GameQueryService queries;

    public AdminGameController(AdminGameService games, GameQueryService queries) {
        this.games = games;
        this.queries = queries;
    }

    @GetMapping
    public String list(@RequestParam(defaultValue = "ALL") String status,
                       @RequestParam(required = false) String q, Model model) {
        model.addAttribute("catalog", queries.catalog(status, q));
        return LIST_VIEW;
    }

    @GetMapping("/{id}")
    public String view(@PathVariable int id, @AuthenticationPrincipal AdminUser admin, Model model) {
        GameOverviewDto overview = queries.overview(id);
        model.addAttribute("overview", overview);
        model.addAttribute("lockedByOther", overview.game().lockedByOther(admin.appUserId()));
        model.addAttribute("editFormOpen", overview.game().editLocked());
        return GAME_VIEW;
    }

    @GetMapping("/new")
    public String createForm(Model model) {
        return showForm(null, new GameForm(), model);
    }

    @PostMapping
    public String create(@Valid @ModelAttribute("gameForm") GameForm form, BindingResult errors,
                         @RequestParam(required = false) String draft,
                         @AuthenticationPrincipal AdminUser admin, Model model, RedirectAttributes redirect) {
        if (errors.hasErrors()) {
            return showForm(null, form, model);
        }
        try {
            return redirectAfterSave(games.create(form, draft != null, admin.appUserId()), redirect);
        } catch (RuleViolationException e) {
            GameRuleMessages.reject(e, errors);
            return showForm(null, form, model);
        }
    }

    /**
     * Opens the edit form. While an edit form of the game is open (in any window, also of the same
     * admin) the form cannot be opened again. A redirect from the open form window itself (after
     * adding a photo or saving a draft) carries the window's lock end time as a flash attribute.
     */
    @GetMapping("/{id}/edit")
    public String editForm(@PathVariable int id, @AuthenticationPrincipal AdminUser admin, Model model,
                           RedirectAttributes redirect) {
        if (queries.isClosed(id)) {
            Flash.error(redirect, "error.game.closed");
            return TO_GAME;
        }
        if (model.getAttribute(WINDOW_LOCK) instanceof OffsetDateTime windowLock
                && games.holdsEditLock(id, admin.appUserId(), windowLock)) {
            return showForm(id, queries.formOf(id), model);
        }
        try {
            games.lockForEdit(id, admin.appUserId());
        } catch (RuleViolationException e) {
            Flash.error(redirect, AdminGameService.EDIT_FORM_OPEN.equals(e.getConstraint())
                    ? "error.game.editOpenElsewhere" : GameRuleMessages.statusChange(e, "error.game.editLocked"));
            return TO_GAME;
        }
        return showForm(id, queries.formOf(id), model);
    }

    /** Releases this admin's own edit lock from the game view, e.g. when the form window was closed without cancelling. */
    @PostMapping("/{id}/edit/release")
    public String releaseEdit(@PathVariable int id, @AuthenticationPrincipal AdminUser admin,
                              RedirectAttributes redirect) {
        games.releaseOwnLock(id, admin.appUserId());
        Flash.notice(redirect, "notice.game.editReleased");
        return TO_GAME;
    }

    /** Leaving the edit form without saving releases the edit lock, if this form window still holds it. */
    @PostMapping("/{id}/edit/cancel")
    public String cancelEdit(@PathVariable int id, @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) OffsetDateTime editLock,
                             @AuthenticationPrincipal AdminUser admin) {
        games.unlockForEdit(id, admin.appUserId(), editLock);
        return TO_GAME;
    }

    @PostMapping("/{id}")
    public String update(@PathVariable int id, @Valid @ModelAttribute("gameForm") GameForm form, BindingResult errors,
                         @RequestParam(required = false) String draft,
                         @AuthenticationPrincipal AdminUser admin, Model model, RedirectAttributes redirect) {
        if (!games.holdsEditLock(id, admin.appUserId(), form.getEditLock())) {
            return editLockLost(redirect);
        }
        if (errors.hasErrors()) {
            return showForm(id, form, model);
        }
        try {
            SaveResultDto result = games.update(id, form, draft != null, admin.appUserId());
            if (result.outcome() == SaveResultDto.Outcome.STALE) {
                errors.reject("error.game.stale");
                return showForm(id, form, model);
            }
            if (leavesForm(result)) {
                games.unlockForEdit(id, admin.appUserId(), form.getEditLock());
            }
            keepWindow(redirect, form.getEditLock());
            return redirectAfterSave(result, redirect);
        } catch (RuleViolationException e) {
            GameRuleMessages.reject(e, errors);
            return showForm(id, form, model);
        }
    }

    @PostMapping("/{id}/deactivate")
    public String deactivate(@PathVariable int id, @AuthenticationPrincipal AdminUser admin,
                             RedirectAttributes redirect) {
        try {
            games.deactivate(id, admin.appUserId());
            Flash.notice(redirect, "notice.game.deactivated");
        } catch (RuleViolationException e) {
            Flash.error(redirect, GameRuleMessages.statusChange(e, "error.game.deactivate"));
        }
        return TO_GAME;
    }

    @PostMapping("/{id}/activate")
    public String activate(@PathVariable int id, @AuthenticationPrincipal AdminUser admin,
                           RedirectAttributes redirect) {
        try {
            games.activate(id, admin.appUserId());
            Flash.notice(redirect, "notice.game.activated");
        } catch (RuleViolationException e) {
            Flash.error(redirect, GameRuleMessages.statusChange(e, "error.game.activate"));
        }
        return TO_GAME;
    }

    @PostMapping("/{id}/end")
    public String end(@PathVariable int id, @AuthenticationPrincipal AdminUser admin,
                      RedirectAttributes redirect) {
        try {
            games.end(id, admin.appUserId());
            Flash.notice(redirect, "notice.game.ended");
        } catch (RuleViolationException e) {
            Flash.error(redirect, GameRuleMessages.statusChange(e, "error.game.end"));
        }
        return TO_GAME;
    }

    /** Passes the form window's lock end time to the edit form opened by the redirect. */
    public static void keepWindow(RedirectAttributes redirect, OffsetDateTime editLock) {
        redirect.addFlashAttribute(WINDOW_LOCK, editLock);
    }

    /** The edit form window no longer holds the edit lock: it was released or the lock expired. */
    public static String editLockLost(RedirectAttributes redirect) {
        Flash.error(redirect, "error.game.editLockLost");
        return TO_GAME;
    }

    private String showForm(Integer gameId, GameForm form, Model model) {
        model.addAttribute("editData", queries.editData(gameId, form));
        model.addAttribute("gameForm", form);
        model.addAttribute("editLock", form.getEditLock() == null ? null
                : DateTimeFormatter.ISO_OFFSET_DATE_TIME.format(form.getEditLock()));
        if (!model.containsAttribute("photoForm")) {
            model.addAttribute("photoForm", new PhotoForm());
        }
        if (!model.containsAttribute("unitForm")) {
            model.addAttribute("unitForm", new UnitForm());
        }
        return FORM_VIEW;
    }

    private static String redirectAfterSave(SaveResultDto result, RedirectAttributes redirect) {
        redirect.addAttribute("id", result.gameId());
        return switch (result.outcome()) {
            case DRAFT_SAVED -> withNotice(redirect, "notice.game.draftSaved", TO_EDIT);
            case ACTIVATION_FAILED -> {
                redirect.addFlashAttribute("activationFailed", true);
                yield TO_EDIT;
            }
            case ACTIVATED -> withNotice(redirect, "notice.game.activated", TO_GAME);
            case SAVED, STALE -> withNotice(redirect, "notice.game.saved", TO_GAME);
        };
    }

    /** After these outcomes the admin goes back to the game view, so the edit form is closed. */
    private static boolean leavesForm(SaveResultDto result) {
        return result.outcome() == SaveResultDto.Outcome.SAVED
                || result.outcome() == SaveResultDto.Outcome.ACTIVATED;
    }

    private static String withNotice(RedirectAttributes redirect, String messageKey, String target) {
        Flash.notice(redirect, messageKey);
        return target;
    }
}
