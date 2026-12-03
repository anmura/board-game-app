package org.example.boardgame.admin.game.controller;

import org.springframework.dao.DataAccessException;
import org.springframework.validation.BindingResult;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

import java.util.Optional;
import java.util.function.Function;
import java.util.function.Supplier;

/** Runs a service call from a form or a button and reports a rule the database refused. */
final class Actions {

    private Actions() {
    }

    /**
     * Runs the form's action when the form is valid; a refused rule is shown at its form field.
     *
     * @return the action's result, or empty when the form has errors
     */
    static <T> Optional<T> attempt(BindingResult errors, Supplier<T> action) {
        if (errors.hasErrors()) {
            return Optional.empty();
        }
        try {
            return Optional.of(action.get());
        } catch (DataAccessException e) {
            if (!GameErrors.reject(e, errors)) {
                throw e;
            }
            return Optional.empty();
        }
    }

    /** {@link #attempt} for an action without a result; true when it succeeded. */
    static boolean run(BindingResult errors, Runnable action) {
        return attempt(errors, () -> {
            action.run();
            return true;
        }).isPresent();
    }

    /**
     * Runs the action of a button on a game page; the outcome is shown after the redirect.
     *
     * @param notice message key on success, or null for none
     * @param error  message key for a refused action
     * @return true when the action succeeded
     */
    static boolean button(RedirectAttributes redirect, Runnable action, String notice,
                          Function<DataAccessException, String> error) {
        try {
            action.run();
        } catch (DataAccessException e) {
            redirect.addFlashAttribute("error", error.apply(e));
            return false;
        }
        if (notice != null) {
            redirect.addFlashAttribute("notice", notice);
        }
        return true;
    }
}
