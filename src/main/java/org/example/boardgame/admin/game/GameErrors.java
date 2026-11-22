package org.example.boardgame.admin.game;

import org.postgresql.util.PSQLException;
import org.postgresql.util.ServerErrorMessage;
import org.springframework.core.NestedExceptionUtils;
import org.springframework.dao.DataAccessException;
import org.springframework.validation.Errors;

import java.util.Map;

/**
 * Turns a rule violation reported by the database (a constraint or a trigger that names a CONSTRAINT)
 * into a message at the form field it concerns. Message keys are in messages*.properties.
 */
public final class GameErrors {

    /** constraint name -> {field or null for the whole form, message key} */
    private static final Map<String, String[]> BY_CONSTRAINT = Map.ofEntries(
            Map.entry("ak_game_game_code", new String[]{"code", "error.game.code.taken"}),
            Map.entry("chk_identifier_text_format", new String[]{"code", "Pattern.gameForm.code"}),
            Map.entry("game_code_pending_only", new String[]{"code", "error.game.code.locked"}),
            Map.entry("chk_game_game_name_not_empty", new String[]{"name", "NotBlank.gameForm.name"}),
            Map.entry("chk_daily_price_amount_positive", new String[]{"dailyPrice", "DecimalMin.gameForm.dailyPrice"}),
            Map.entry("chk_game_release_year_range", new String[]{"releaseYear", "Min.gameForm.releaseYear"}),
            Map.entry("chk_not_empty_text_not_empty", new String[]{"description", "error.game.description.blank"}),
            Map.entry("chk_game_photo_image_url_protocol", new String[]{"photoUrl", "Pattern.gameForm.photoUrl"}),
            Map.entry("chk_game_photo_caption_not_empty", new String[]{"photoCaption", "error.photo.caption.blank"}),
            Map.entry("ak_game_photo_sort_order", new String[]{null, "error.photo.order"}),
            Map.entry("game_characteristic_single_choice", new String[]{"tagOptions", "error.tags.single"}),
            Map.entry("game_characteristic_active_option", new String[]{"tagOptions", "error.tags.inactive"}),
            Map.entry("game_closed_immutable", new String[]{null, "error.game.closed"}),
            Map.entry("game_photo_closed_game", new String[]{null, "error.game.closed"}),
            Map.entry("game_characteristic_closed_game", new String[]{null, "error.game.closed"}),
            Map.entry("game_editor_admin", new String[]{null, "error.game.notAdmin"}));

    private GameErrors() {
    }

    /**
     * Records the violation in {@code errors}; fields the form does not have go to the whole form.
     *
     * @return false when the exception is not a known rule violation and must be rethrown
     */
    public static boolean reject(DataAccessException exception, Errors errors) {
        if (!(NestedExceptionUtils.getMostSpecificCause(exception) instanceof PSQLException psql)) {
            return false;
        }
        ServerErrorMessage message = psql.getServerErrorMessage();
        String[] target = message == null || message.getConstraint() == null
                ? null : BY_CONSTRAINT.get(message.getConstraint());
        if (target == null) {
            if ("22001".equals(psql.getSQLState())) {
                errors.reject("error.value.tooLong");
                return true;
            }
            return false;
        }
        String field = target[0];
        if (field != null && !hasField(errors, field)) {
            // The photo form names its fields differently from the game form
            field = PHOTO_FORM_FIELDS.get(field);
        }
        if (field != null && hasField(errors, field)) {
            errors.rejectValue(field, target[1]);
        } else {
            errors.reject(target[1]);
        }
        return true;
    }

    private static final Map<String, String> PHOTO_FORM_FIELDS = Map.of("photoUrl", "imageUrl", "photoCaption", "caption");

    private static boolean hasField(Errors errors, String field) {
        try {
            return errors.getFieldType(field) != null;
        } catch (RuntimeException e) {
            return false;
        }
    }
}
