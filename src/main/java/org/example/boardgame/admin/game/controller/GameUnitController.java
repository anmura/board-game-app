package org.example.boardgame.admin.game.controller;

import org.example.boardgame.admin.game.form.UnitForm;
import org.example.boardgame.admin.game.service.GameUnitService;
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
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

/** Units (physical copies) in the game form (OP12). */
@Controller
@RequestMapping("/admin/games/{id}/units")
public class GameUnitController {

    private final GameUnitService units;
    private final GameFormView formView;

    public GameUnitController(GameUnitService units, GameFormView formView) {
        this.units = units;
        this.formView = formView;
    }

    @PostMapping
    public String add(@PathVariable int id, @Valid @ModelAttribute("unitForm") UnitForm form, BindingResult errors,
                      @AuthenticationPrincipal AdminUser admin, Model model, RedirectAttributes redirect) {
        if (Actions.run(errors, () -> units.add(id, form, admin.appUserId()))) {
            redirect.addFlashAttribute("notice", "notice.unit.added");
            return GamePaths.edit(id, "units");
        }
        return formView.show(model, id);
    }
}
