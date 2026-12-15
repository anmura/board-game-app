package org.example.boardgame.admin.game.controller;

import org.example.boardgame.admin.game.exception.GameRuleMessages;
import org.example.boardgame.admin.game.form.PhotoForm;
import org.example.boardgame.admin.game.service.GamePhotoService;
import org.example.boardgame.admin.game.service.AdminGameService;
import org.example.boardgame.common.exception.RuleViolationException;
import org.example.boardgame.common.web.Flash;
import org.example.boardgame.security.AdminUser;

import jakarta.validation.Valid;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.validation.BindingResult;
import org.springframework.web.bind.annotation.ModelAttribute;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

import java.time.OffsetDateTime;

@Controller
@RequestMapping("/admin/games/{id}/photos")
public class GamePhotoController {

    private static final String TO_PHOTOS = "redirect:/admin/games/{id}/edit#photos";
    private static final String TO_GAME = "redirect:/admin/games/{id}";

    private final GamePhotoService photos;
    private final AdminGameService games;

    public GamePhotoController(GamePhotoService photos, AdminGameService games) {
        this.photos = photos;
        this.games = games;
    }

    @PostMapping
    public String add(@PathVariable int id, @Valid @ModelAttribute("photoForm") PhotoForm form, BindingResult errors,
                      @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) OffsetDateTime editLock,
                      @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        if (!games.holdsEditLock(id, admin.appUserId(), editLock)) {
            return AdminGameController.editLockLost(redirect);
        }
        AdminGameController.keepWindow(redirect, editLock);
        if (!errors.hasErrors()) {
            try {
                photos.add(id, form, admin.appUserId());
                return TO_PHOTOS;
            } catch (RuleViolationException e) {
                GameRuleMessages.reject(e, errors);
            }
        }
        Flash.keepForm(redirect, "photoForm", form, errors);
        return TO_PHOTOS;
    }

    @PostMapping("/{photoId}")
    public String change(@PathVariable int id, @PathVariable int photoId,
                         @Valid @ModelAttribute("photoEditForm") PhotoForm form, BindingResult errors,
                         @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) OffsetDateTime editLock,
                         @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        if (!games.holdsEditLock(id, admin.appUserId(), editLock)) {
            return AdminGameController.editLockLost(redirect);
        }
        AdminGameController.keepWindow(redirect, editLock);
        if (!errors.hasErrors()) {
            try {
                photos.change(id, photoId, form, admin.appUserId());
                return TO_PHOTOS;
            } catch (RuleViolationException e) {
                GameRuleMessages.reject(e, errors);
            }
        }
        Flash.keepForm(redirect, "photoEditForm", form, errors);
        redirect.addFlashAttribute("editedPhotoId", photoId);
        return TO_PHOTOS;
    }

    @PostMapping("/{photoId}/move")
    public String move(@PathVariable int id, @PathVariable int photoId, @RequestParam String direction,
                       @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) OffsetDateTime editLock,
                       @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        if (!games.holdsEditLock(id, admin.appUserId(), editLock)) {
            return AdminGameController.editLockLost(redirect);
        }
        AdminGameController.keepWindow(redirect, editLock);
        try {
            photos.move(id, photoId, "earlier".equals(direction), admin.appUserId());
            return TO_PHOTOS;
        } catch (RuleViolationException e) {
            return refused(redirect);
        }
    }

    @PostMapping("/{photoId}/delete")
    public String remove(@PathVariable int id, @PathVariable int photoId,
                         @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) OffsetDateTime editLock,
                         @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        if (!games.holdsEditLock(id, admin.appUserId(), editLock)) {
            return AdminGameController.editLockLost(redirect);
        }
        AdminGameController.keepWindow(redirect, editLock);
        try {
            photos.remove(id, photoId, admin.appUserId());
            return TO_PHOTOS;
        } catch (RuleViolationException e) {
            return refused(redirect);
        }
    }

    private static String refused(RedirectAttributes redirect) {
        Flash.error(redirect, "error.game.closed");
        return TO_GAME;
    }
}
