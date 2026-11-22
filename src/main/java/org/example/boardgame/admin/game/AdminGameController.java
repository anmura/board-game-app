package org.example.boardgame.admin.game;

import jakarta.validation.Valid;
import org.example.boardgame.web.AdminUser;
import org.springframework.dao.DataAccessException;
import org.springframework.http.HttpStatus;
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
import org.springframework.web.server.ResponseStatusException;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Haldur: games list, game view, registering and editing a game (Mängude FAS). */
@Controller
@RequestMapping("/admin/games")
public class AdminGameController {

    static final List<String> FILTERS = List.of("ALL", "PENDING", "ACTIVE", "INACTIVE", "CLOSED", "FIX");

    private final AdminGameService service;
    private final AdminGameRepository games;

    public AdminGameController(AdminGameService service, AdminGameRepository games) {
        this.service = service;
        this.games = games;
    }

    @GetMapping
    public String list(@RequestParam(defaultValue = "ALL") String status,
                       @RequestParam(required = false) String q, Model model) {
        String filter = FILTERS.contains(status) ? status : "ALL";
        Map<String, Long> counts = new LinkedHashMap<>();
        FILTERS.forEach(f -> counts.put(f, 0L));
        for (GameRows.StatusCount c : games.countByStatus()) {
            counts.merge(c.gameStatusCode(), c.gameCount(), Long::sum);
            if (!"FIX".equals(c.gameStatusCode())) {
                counts.merge("ALL", c.gameCount(), Long::sum);
            }
        }
        model.addAttribute("games", games.findAll("ALL".equals(filter) ? null : filter, q));
        model.addAttribute("filter", filter);
        model.addAttribute("filters", FILTERS);
        model.addAttribute("counts", counts);
        model.addAttribute("q", q);
        return "admin/games";
    }

    @GetMapping("/{id}")
    public String view(@PathVariable int id, Model model) {
        AdminGame game = load(id);
        List<GameRows.Characteristic> characteristics = service.characteristics(id);
        model.addAttribute("game", game);
        model.addAttribute("photos", service.photos(id));
        model.addAttribute("tagGroups", service.tagGroups(GameForm.of(game, characteristics)));
        model.addAttribute("inactiveOptions", characteristics.stream()
                .filter(c -> !c.isTagActive() || !c.isOptionActive()).toList());
        return "admin/game-view";
    }

    @GetMapping("/new")
    public String createForm(Model model) {
        return form(null, new GameForm(), model);
    }

    @PostMapping
    public String create(@Valid @ModelAttribute("gameForm") GameForm form, BindingResult errors,
                         @RequestParam(required = false) String draft,
                         @AuthenticationPrincipal AdminUser admin, Model model, RedirectAttributes redirect) {
        if (!errors.hasErrors()) {
            try {
                int id = service.register(form, admin.appUserId());
                return afterSave(id, draft != null, true, "notice.game.created", admin, redirect);
            } catch (DataAccessException e) {
                if (!GameErrors.reject(e, errors)) {
                    throw e;
                }
            }
        }
        return form(null, form, model);
    }

    @GetMapping("/{id}/edit")
    public String editForm(@PathVariable int id, Model model, RedirectAttributes redirect) {
        AdminGame game = load(id);
        if (game.closed()) {
            redirect.addFlashAttribute("error", "error.game.closed");
            return "redirect:/admin/games/" + id;
        }
        return form(game, GameForm.of(game, service.characteristics(id)), model);
    }

    @PostMapping("/{id}")
    public String update(@PathVariable int id, @Valid @ModelAttribute("gameForm") GameForm form, BindingResult errors,
                         @RequestParam(required = false) String draft,
                         @AuthenticationPrincipal AdminUser admin, Model model, RedirectAttributes redirect) {
        AdminGame game = load(id);
        if (!errors.hasErrors()) {
            try {
                if (service.update(id, form, admin.appUserId())) {
                    return afterSave(id, draft != null, game.pending(), "notice.game.saved", admin, redirect);
                }
                errors.reject("error.game.stale");
            } catch (DataAccessException e) {
                if (!GameErrors.reject(e, errors)) {
                    throw e;
                }
            }
        }
        return form(game, form, model);
    }

    @PostMapping("/{id}/photos")
    public String addPhoto(@PathVariable int id, @Valid @ModelAttribute("photoForm") PhotoForm form, BindingResult errors,
                           @AuthenticationPrincipal AdminUser admin, Model model) {
        AdminGame game = load(id);
        if (!errors.hasErrors()) {
            try {
                service.addPhoto(id, form, admin.appUserId());
                return "redirect:/admin/games/" + id + "/edit#photos";
            } catch (DataAccessException e) {
                if (!GameErrors.reject(e, errors)) {
                    throw e;
                }
            }
        }
        return form(game, GameForm.of(game, service.characteristics(id)), model);
    }

    @PostMapping("/{id}/photos/{photoId}/move")
    public String movePhoto(@PathVariable int id, @PathVariable int photoId, @RequestParam String direction,
                            @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        load(id);
        try {
            service.movePhoto(id, photoId, "earlier".equals(direction), admin.appUserId());
        } catch (DataAccessException e) {
            redirect.addFlashAttribute("error", "error.game.closed");
            return "redirect:/admin/games/" + id;
        }
        return "redirect:/admin/games/" + id + "/edit#photos";
    }

    @PostMapping("/{id}/photos/{photoId}/delete")
    public String removePhoto(@PathVariable int id, @PathVariable int photoId,
                              @AuthenticationPrincipal AdminUser admin, RedirectAttributes redirect) {
        load(id);
        try {
            service.removePhoto(id, photoId, admin.appUserId());
        } catch (DataAccessException e) {
            redirect.addFlashAttribute("error", "error.game.closed");
            return "redirect:/admin/games/" + id;
        }
        return "redirect:/admin/games/" + id + "/edit#photos";
    }

    /**
     * "Save draft" keeps the administrator in the form. For a pending game the main button saves and
     * activates; when the database refuses the activation the saved draft opens again with the reasons.
     */
    private String afterSave(int id, boolean draft, boolean activate, String notice, AdminUser admin,
                             RedirectAttributes redirect) {
        String edit = "redirect:/admin/games/" + id + "/edit";
        if (draft) {
            redirect.addFlashAttribute("notice", "notice.game.draftSaved");
            return edit;
        }
        if (activate) {
            try {
                service.activate(id, admin.appUserId());
            } catch (DataAccessException e) {
                redirect.addFlashAttribute("activationFailed", true);
                return edit;
            }
            notice = "notice.game.activated";
        }
        redirect.addFlashAttribute("notice", notice);
        return "redirect:/admin/games/" + id;
    }

    private String form(AdminGame game, GameForm form, Model model) {
        model.addAttribute("game", game);
        model.addAttribute("gameForm", form);
        if (!model.containsAttribute("photoForm")) {
            model.addAttribute("photoForm", new PhotoForm());
        }
        model.addAttribute("photos", game == null ? List.of() : service.photos(game.gameId()));
        model.addAttribute("tagGroups", service.tagGroups(form));
        return "admin/game-form";
    }

    private AdminGame load(int id) {
        return service.find(id).orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND));
    }
}
