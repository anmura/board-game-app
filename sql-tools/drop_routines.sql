-- =====================================================================
-- Ülesanne 8: andmebaasioperatsioonide funktsioonide kustutamise laused
-- (dokumendi jaoks). Trigerite funktsioonid kustuvad koos trigeritega
-- (vt 03_triggers.sql ja 07_booking_rules.sql).
-- =====================================================================

BEGIN;

DROP FUNCTION IF EXISTS f_is_app_user_authenticated(app_user.email%TYPE, TEXT, role_assignment.role_code%TYPE);
DROP FUNCTION IF EXISTS f_activate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_deactivate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_end_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_submit_booking(booking.booking_id%TYPE, booking.app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_register_game(game.game_code%TYPE, game.game_name%TYPE, game.game_description%TYPE,
    game.daily_price%TYPE, game.release_year%TYPE, game.created_by_app_user_id%TYPE);
DROP FUNCTION IF EXISTS f_update_game(game.game_id%TYPE, BIGINT, game.game_code%TYPE, game.game_name%TYPE,
    game.game_description%TYPE, game.daily_price%TYPE, game.release_year%TYPE, game.updated_by_app_user_id%TYPE);

COMMIT;
