-- =====================================================================
-- Ülejäänud andmebaasiobjektide kustutamise laused (dokumendi jaotis
-- "Andmebaasiobjektide kustutamine"). Vaadete, rutiinide, trigerite ja
-- domeenide laused on eraldi failides:
--   drop_views.sql, drop_routines.sql, drop_triggers.sql, drop_domains.sql.
--
-- Kogu andmebaasi tühjendamisel käivita failid selles järjekorras:
--   1) selle faili jaotis 1 (õigused, kasutajad ja rollid)
--   2) drop_views.sql, drop_routines.sql, drop_triggers.sql
--   3) selle faili jaotised 2-3 (indeksid, tabelid)
--   4) drop_domains.sql
--   5) selle faili jaotised 4-5 (välised tabelid, laiendused, skeemid)
-- Kiirem viis kõik korraga kustutada on reset_database.sql.
-- Rollide nimed eeldavad andmebaasi omanikku t242223 (vt 08_security.sql).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Õiguste äravõtmine, kasutajate ja rollide kustutamine
-- ---------------------------------------------------------------------

BEGIN;

REVOKE t242223_admin FROM t242223_admin_user;

REVOKE SELECT ON catalog_game, catalog_game_tag, catalog_filter_option, game_daily_availability,
    overdue_booking, game_missing_required_tag, admin_user, admin_game, admin_game_photo,
    admin_tag_option, admin_game_characteristic, admin_game_unit FROM t242223_admin;

REVOKE EXECUTE ON FUNCTION
    f_is_app_user_authenticated(app_user.email%TYPE, TEXT, role_assignment.user_role_code%TYPE),
    f_activate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE),
    f_deactivate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE),
    f_end_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE),
    f_register_game(game.game_code%TYPE, game.game_name%TYPE, game.game_description%TYPE,
        game.daily_price%TYPE, game.release_year%TYPE, game.created_by_app_user_id%TYPE),
    f_update_game(game.game_id%TYPE, game.updated_at%TYPE, game.game_code%TYPE, game.game_name%TYPE,
        game.game_description%TYPE, game.daily_price%TYPE, game.release_year%TYPE,
        game.updated_by_app_user_id%TYPE),
    f_add_game_photo(game_photo.game_id%TYPE, game_photo.image_url%TYPE, game_photo.caption%TYPE,
        game_photo.sort_order%TYPE, game.updated_by_app_user_id%TYPE),
    f_remove_game_photo(game_photo.game_photo_id%TYPE, game_photo.game_id%TYPE,
        game.updated_by_app_user_id%TYPE),
    f_change_game_photo(game_photo.game_photo_id%TYPE, game_photo.game_id%TYPE, game_photo.image_url%TYPE,
        game_photo.caption%TYPE, game.updated_by_app_user_id%TYPE),
    f_set_game_photo_order(game_photo.game_id%TYPE, INTEGER[], game.updated_by_app_user_id%TYPE),
    f_set_game_tag_options(game_characteristic.game_id%TYPE, tag.tag_id%TYPE, INTEGER[],
        game.updated_by_app_user_id%TYPE),
    f_add_game_unit(game_unit.game_id%TYPE, game_unit.inventory_number%TYPE, game_unit.condition_note%TYPE,
        game.updated_by_app_user_id%TYPE),
    f_lock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE),
    f_unlock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE)
FROM t242223_admin;

REVOKE USAGE ON SCHEMA public FROM t242223_admin;
REVOKE CONNECT ON DATABASE t242223 FROM t242223_admin;

DROP ROLE IF EXISTS t242223_admin_user;
DROP ROLE IF EXISTS t242223_admin;

COMMIT;

-- ---------------------------------------------------------------------
-- 2. Indeksite kustutamine
-- Kitsenduste (PRIMARY KEY, UNIQUE) indeksid kustuvad koos kitsendusega,
-- siin on ainult CREATE INDEX-lausetega loodud indeksid.
-- ---------------------------------------------------------------------

BEGIN;

-- Välisvõtmete veergude indeksid
DROP INDEX IF EXISTS ix_app_user_app_user_status_code;
DROP INDEX IF EXISTS ix_role_assignment_user_role_code;
DROP INDEX IF EXISTS ix_game_game_status_code;
DROP INDEX IF EXISTS ix_game_created_by_app_user_id;
DROP INDEX IF EXISTS ix_game_updated_by_app_user_id;
DROP INDEX IF EXISTS ix_game_edit_locked_by_app_user_id;
DROP INDEX IF EXISTS ix_tag_tag_type_code;
DROP INDEX IF EXISTS ix_game_characteristic_tag_option_id;
DROP INDEX IF EXISTS ix_game_unit_game_id;
DROP INDEX IF EXISTS ix_game_unit_game_unit_status_code;
DROP INDEX IF EXISTS ix_booking_app_user_id;
DROP INDEX IF EXISTS ix_booking_booking_status_code;
DROP INDEX IF EXISTS ix_booking_line_game_unit_id;
DROP INDEX IF EXISTS ix_game_unit_note_game_unit_note_type_code;
DROP INDEX IF EXISTS ix_game_unit_note_booking_line_id;

-- Funktsioonil põhinevad (tõstutundetud) unikaalsed indeksid
DROP INDEX IF EXISTS ak_app_user_status_name;
DROP INDEX IF EXISTS ak_user_role_name;
DROP INDEX IF EXISTS ak_game_status_name;
DROP INDEX IF EXISTS ak_tag_type_name;
DROP INDEX IF EXISTS ak_game_unit_status_name;
DROP INDEX IF EXISTS ak_game_unit_note_type_name;
DROP INDEX IF EXISTS ak_booking_status_name;
DROP INDEX IF EXISTS ak_app_user_email;
DROP INDEX IF EXISTS ak_game_game_code;
DROP INDEX IF EXISTS ak_game_photo_caption;
DROP INDEX IF EXISTS ak_tag_name;
DROP INDEX IF EXISTS ak_tag_option_name;
DROP INDEX IF EXISTS ak_game_unit_inventory_number;

-- Osaline unikaalne indeks
DROP INDEX IF EXISTS ak_booking_one_draft_per_app_user;

COMMIT;

-- ---------------------------------------------------------------------
-- 3. Tabelite kustutamine
-- Järjekord: kõigepealt viitavad tabelid, siis need, millele viidatakse.
-- Surrogaatvõtmed on GENERATED ALWAYS AS IDENTITY, nende arvujada
-- generaatorid kustuvad koos tabeliga.
-- ---------------------------------------------------------------------

BEGIN;

DROP TABLE IF EXISTS game_unit_note;
DROP TABLE IF EXISTS booking_line;
DROP TABLE IF EXISTS booking;
DROP TABLE IF EXISTS game_unit;
DROP TABLE IF EXISTS game_characteristic;
DROP TABLE IF EXISTS tag_option;
DROP TABLE IF EXISTS tag;
DROP TABLE IF EXISTS game_photo;
DROP TABLE IF EXISTS game;
DROP TABLE IF EXISTS role_assignment;
DROP TABLE IF EXISTS app_user;

-- Klassifikaatorid
DROP TABLE IF EXISTS booking_status;
DROP TABLE IF EXISTS game_unit_note_type;
DROP TABLE IF EXISTS game_unit_status;
DROP TABLE IF EXISTS tag_type;
DROP TABLE IF EXISTS game_status;
DROP TABLE IF EXISTS user_role;
DROP TABLE IF EXISTS app_user_status;

COMMIT;

-- ---------------------------------------------------------------------
-- 4. Väliste tabelite ja seotud andmebaasiobjektide kustutamine
-- ---------------------------------------------------------------------

BEGIN;

DROP FOREIGN TABLE IF EXISTS valine.isik_sisend;
DROP USER MAPPING IF EXISTS FOR CURRENT_USER SERVER minu_testandmete_server_apex;
DROP SERVER IF EXISTS minu_testandmete_server_apex;

COMMIT;

-- ---------------------------------------------------------------------
-- 5. Laienduste ja skeemide kustutamine
-- ---------------------------------------------------------------------

BEGIN;

DROP EXTENSION IF EXISTS postgres_fdw;
DROP EXTENSION IF EXISTS pgcrypto;

DROP SCHEMA IF EXISTS valine;
DROP SCHEMA IF EXISTS extensions;

COMMIT;
