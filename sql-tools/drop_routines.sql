-- =====================================================================
-- Ülesanne 8: andmebaasioperatsioonide funktsioonide kustutamise laused
-- (dokumendi jaoks). Trigerite funktsioonid kustutatakse failis drop_triggers.sql.
-- f_submit_booking (OP5) on välja kommenteeritud (vt 07_booking_rules.sql),
-- seega seda siin ei kustutata.
-- =====================================================================

BEGIN;

DROP FUNCTION IF EXISTS f_is_app_user_authenticated(app_user.email%TYPE, TEXT, role_assignment.user_role_code%TYPE);
DROP FUNCTION IF EXISTS f_activate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_deactivate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_end_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_register_game(game.game_code%TYPE, game.game_name%TYPE, game.game_description%TYPE,
    game.daily_price%TYPE, game.release_year%TYPE, game.created_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_update_game(game.game_id%TYPE, game.updated_at%TYPE, game.game_code%TYPE,
    game.game_name%TYPE, game.game_description%TYPE, game.daily_price%TYPE, game.release_year%TYPE,
    game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_add_game_photo(game_photo.game_id%TYPE, game_photo.image_url%TYPE,
    game_photo.caption%TYPE, game_photo.sort_order%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_remove_game_photo(game_photo.game_photo_id%TYPE, game_photo.game_id%TYPE,
    game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_change_game_photo(game_photo.game_photo_id%TYPE, game_photo.game_id%TYPE,
    game_photo.image_url%TYPE, game_photo.caption%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_set_game_tag_options(game_characteristic.game_id%TYPE, tag.tag_id%TYPE, INTEGER[],
    game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_set_game_photo_order(game_photo.game_id%TYPE, INTEGER[], game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_add_game_unit(game_unit.game_id%TYPE, game_unit.inventory_number%TYPE,
    game_unit.condition_note%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_lock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_unlock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE);

COMMIT;
