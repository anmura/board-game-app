package org.example.boardgame.admin.game.exception;

import org.example.boardgame.common.exception.RuleViolationException;

import org.springframework.validation.Errors;

import java.util.List;
import java.util.Map;

public final class GameRuleMessages {

    private record Target(String message, List<String> fields) {
    }

    private static final Map<String, Target> FORM_RULES = Map.ofEntries(
            rule("ak_game_game_code", "error.game.code.taken", "code"),
            rule("chk_identifier_text_format", "Pattern.gameForm.code", "code"),
            rule("game_code_pending_only", "error.game.code.locked", "code"),
            rule("chk_game_game_name_not_empty", "NotBlank.gameForm.name", "name"),
            rule("chk_daily_price_amount_positive", "DecimalMin.gameForm.dailyPrice", "dailyPrice"),
            rule("chk_game_release_year_range", "Min.gameForm.releaseYear", "releaseYear"),
            rule("chk_not_empty_text_not_empty", "error.game.description.blank", "description"),
            rule("chk_game_photo_image_url_protocol", "Pattern.imageUrl", "imageUrl", "photos"),
            rule("chk_game_photo_caption_not_empty", "error.photo.caption.blank", "caption", "photos"),
            rule("ak_game_photo_image_url", "error.photo.url.taken", "imageUrl", "photos"),
            rule("ak_game_photo_caption", "error.photo.caption.taken", "caption", "photos"),
            rule("ak_game_photo_sort_order", "error.photo.order"),
            rule("game_characteristic_single_choice", "error.tags.single", "tagOptions"),
            rule("game_characteristic_active_option", "error.tags.inactive", "tagOptions"),
            rule("game_characteristic_required_tag", "error.tags.requiredActive", "tagOptions"),
            rule("game_closed_immutable", "error.game.closed"),
            rule("game_photo_closed_game", "error.game.closed"),
            rule("game_characteristic_closed_game", "error.game.closed"),
            rule("game_editor_admin", "error.game.notAdmin"),
            rule("game_edit_locked", "error.game.editLocked"),
            rule("ak_game_unit_inventory_number", "error.unit.number.taken", "inventoryNumber", "units"),
            rule("game_unit_closed_game", "error.game.closed"));

    private static final Map<String, String> STATUS_RULES = Map.of(
            "game_no_future_bookings", "error.game.futureBookings",
            "game_activation_photo", "error.game.noPhoto",
            "game_activation_active_unit", "error.game.noActiveUnit",
            "game_activation_required_tags", "error.game.missingTags",
            "game_closed_immutable", "error.game.closed",
            "game_editor_admin", "error.game.notAdmin",
            "game_edit_locked", "error.game.editLocked",
            "game_edit_form_open", "error.game.editOpen");

    private static final String UNKNOWN_RULE = "error.rule.unknown";
    private static final String VALUE_TOO_LONG = "error.value.tooLong";

    private GameRuleMessages() {
    }

    public static void reject(RuleViolationException violation, Errors errors) {
        Target target = FORM_RULES.get(String.valueOf(violation.getConstraint()));
        if (target == null) {
            errors.reject(violation.isValueTooLong() ? VALUE_TOO_LONG : UNKNOWN_RULE);
            return;
        }
        String field = firstFieldInForm(errors, target.fields());
        if (field == null) {
            errors.reject(target.message());
        } else {
            errors.rejectValue(field, target.message());
        }
    }

    public static String statusChange(RuleViolationException violation, String fallback) {
        return STATUS_RULES.getOrDefault(String.valueOf(violation.getConstraint()), fallback);
    }

    private static String firstFieldInForm(Errors errors, List<String> fields) {
        return fields.stream().filter(field -> hasField(errors, field)).findFirst().orElse(null);
    }

    private static boolean hasField(Errors errors, String field) {
        try {
            return errors.getFieldType(field) != null;
        } catch (RuntimeException e) {
            return false;
        }
    }

    private static Map.Entry<String, Target> rule(String constraint, String message, String... fields) {
        return Map.entry(constraint, new Target(message, List.of(fields)));
    }
}
