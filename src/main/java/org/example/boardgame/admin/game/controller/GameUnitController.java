package org.example.boardgame.admin.game.controller;

import org.example.boardgame.admin.game.exception.GameRuleMessages;
import org.example.boardgame.admin.game.form.UnitForm;
import org.example.boardgame.admin.game.service.GameUnitService;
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
@RequestMapping("/admin/games/{id}/units")
public class GameUnitController {

    private static final String TO_UNITS = "redirect:/admin/games/{id}/edit#units";

    private final GameUnitService units;
    private final AdminGameService games;

    public GameUnitController(GameUnitService units, AdminGameService games) {
        this.units = units;
        this.games = games;
    }

    @PostMapping
    public String add(@PathVariable int id, @Valid @ModelAttribute("unitForm") UnitForm form, BindingResult errors,
                      @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE_TIME) OffsetDateTime editLock,
                      @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        if (!games.holdsEditLock(id, admin.appUserId(), editLock)) {
            return AdminGameController.editLockLost(redirect);
        }
        AdminGameController.keepWindow(redirect, editLock);
        if (!errors.hasErrors()) {
            try {
                units.add(id, form, admin.appUserId());
                Flash.notice(redirect, "notice.unit.added");
                return TO_UNITS;
            } catch (RuleViolationException e) {
                GameRuleMessages.reject(e, errors);
            }
        }
        Flash.keepForm(redirect, "unitForm", form, errors);
        return TO_UNITS;
    }
}
