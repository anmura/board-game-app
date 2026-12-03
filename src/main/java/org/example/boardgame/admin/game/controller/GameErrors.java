package org.example.boardgame.admin.game.controller;

import org.postgresql.util.PSQLException;
import org.postgresql.util.ServerErrorMessage;
import org.springframework.core.NestedExceptionUtils;
import org.springframework.dao.DataAccessException;
import org.springframework.validation.Errors;

import java.util.Map;
import java.util.Optional;

/**
 * Turns a rule violation reported by the database (a constraint or a trigger that names a CONSTRAINT)
 * into a message at the form field it concerns. Message keys are in messages*.properties.
 */
final class GameErrors {

    /** A message and the form field it belongs to; a null field means the whole form. */
    private record Target(String field, String message) {
    }

    private static final Map<String, Target> BY_CONSTRAINT = Map.ofEntries(
            field("ak_game_game_code", "code", "error.game.code.taken"),
            field("chk_identifier_text_format", "code", "Pattern.gameForm.code"),
            field("game_code_pending_only", "code", "error.game.code.locked"),
            field("chk_game_game_name_not_empty", "name", "NotBlank.gameForm.name"),
            field("chk_daily_price_amount_positive", "dailyPrice", "DecimalMin.gameForm.dailyPrice"),
            field("chk_game_release_year_range", "releaseYear", "Min.gameForm.releaseYear"),
            field("chk_not_empty_text_not_empty", "description", "error.game.description.blank"),
            field("chk_game_photo_image_url_protocol", "photoUrl", "Pattern.gameForm.photoUrl"),
            field("chk_game_photo_caption_not_empty", "photoCaption", "error.photo.caption.blank"),
            field("ak_game_photo_sort_order", null, "error.photo.order"),
            field("game_characteristic_single_choice", "tagOptions", "error.tags.single"),
            field("game_characteristic_active_option", "tagOptions", "error.tags.inactive"),
            field("game_characteristic_required_tag", "tagOptions", "error.tags.requiredActive"),
            field("game_closed_immutable", null, "error.game.closed"),
            field("game_photo_closed_game", null, "error.game.closed"),
            field("game_characteristic_closed_game", null, "error.game.closed"),
            field("game_editor_admin", null, "error.game.notAdmin"),
            field("ak_game_unit_inventory_number", "inventoryNumber", "error.unit.number.taken"),
            field("game_unit_closed_game", null, "error.game.closed"));

    /** Status-change rules that are reported on the game page, not at a form field. */
    private static final Map<String, String> STATUS_CHANGE = Map.of(
            "game_no_future_bookings", "error.game.futureBookings",
            "game_activation_photo", "error.game.noPhoto",
            "game_activation_active_unit", "error.game.noActiveUnit",
            "game_activation_required_tags", "error.game.missingTags",
            "game_closed_immutable", "error.game.closed",
            "game_editor_admin", "error.game.notAdmin");

    /** Game form field -> photo form field; unit form field -> the game form's first unit. */
    private static final Map<String, String> OTHER_FORM_FIELDS = Map.of(
            "photoUrl", "imageUrl", "photoCaption", "caption", "inventoryNumber", "unitNumber");

    /** SQLSTATE string_data_right_truncation: a text longer than its column allows. */
    private static final String VALUE_TOO_LONG = "22001";

    private GameErrors() {
    }

    /**
     * Records the violation in {@code errors}.
     *
     * @return false when the exception is not a known rule violation and must be rethrown
     */
    static boolean reject(DataAccessException exception, Errors errors) {
        Optional<Target> target = constraint(exception).map(BY_CONSTRAINT::get);
        if (target.isPresent()) {
            rejectAt(errors, target.get());
            return true;
        }
        if (psql(exception).filter(e -> VALUE_TOO_LONG.equals(e.getSQLState())).isPresent()) {
            errors.reject("error.value.tooLong");
            return true;
        }
        return false;
    }

    /**
     * @return the message key for a refused status change (activation or deactivation); {@code fallback}
     * when the database gave no known reason, e.g. the transition itself is not allowed
     */
    static String statusChangeError(DataAccessException exception, String fallback) {
        return constraint(exception).map(STATUS_CHANGE::get).orElse(fallback);
    }

    /** Fields the form does not have go to the whole form. */
    private static void rejectAt(Errors errors, Target target) {
        String field = formField(errors, target.field());
        if (field == null) {
            errors.reject(target.message());
        } else {
            errors.rejectValue(field, target.message());
        }
    }

    /** The photo and unit forms name their fields differently from the game form. */
    private static String formField(Errors errors, String field) {
        if (field == null || hasField(errors, field)) {
            return field;
        }
        String other = OTHER_FORM_FIELDS.get(field);
        return other != null && hasField(errors, other) ? other : null;
    }

    private static Optional<String> constraint(DataAccessException exception) {
        return psql(exception)
                .map(PSQLException::getServerErrorMessage)
                .map(ServerErrorMessage::getConstraint);
    }

    private static Optional<PSQLException> psql(DataAccessException exception) {
        return NestedExceptionUtils.getMostSpecificCause(exception) instanceof PSQLException e
                ? Optional.of(e) : Optional.empty();
    }

    private static boolean hasField(Errors errors, String field) {
        try {
            return errors.getFieldType(field) != null;
        } catch (RuntimeException e) {
            return false;
        }
    }

    private static Map.Entry<String, Target> field(String constraint, String field, String message) {
        return Map.entry(constraint, new Target(field, message));
    }
}
