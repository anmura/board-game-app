package org.example.boardgame.common.web;

import org.springframework.validation.BindingResult;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;

public final class Flash {

    private Flash() {
    }

    public static void notice(RedirectAttributes redirect, String messageKey) {
        redirect.addFlashAttribute("notice", messageKey);
    }

    public static void error(RedirectAttributes redirect, String messageKey) {
        redirect.addFlashAttribute("error", messageKey);
    }

    public static void keepForm(RedirectAttributes redirect, String name, Object form, BindingResult errors) {
        redirect.addFlashAttribute(BindingResult.MODEL_KEY_PREFIX + name, errors);
        redirect.addFlashAttribute(name, form);
    }
}
