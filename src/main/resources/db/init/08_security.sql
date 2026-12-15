-- =====================================================================
-- Lauamängude rent: õigused (vähima õiguse põhimõte)
-- Käivita pärast 01-07.
--
-- PUBLIC-ilt (kõik praegused ja tulevased kasutajad) võetakse vaikimisi
-- õigused ära. Halduri roll <andmebaasi omanik>_admin saab kasutada ainult
-- vaateid ja andmebaasioperatsioonide funktsioone, mitte baastabeleid.
-- Kui sul pole õigust rolli luua, jäetakse rolliga seotud sammud vahele
-- (NOTICE) ja ülejäänud õigused seatakse ikkagi.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. PUBLIC-i õigused
-- ---------------------------------------------------------------------

DO $$
BEGIN
    EXECUTE format('REVOKE CONNECT, TEMPORARY ON DATABASE %I FROM PUBLIC', current_database());
END;
$$;

-- Skeemides ei saa PUBLIC objekte luua ega neid kasutada; halduri roll saab
-- skeemi public kasutusõiguse eraldi (jaotis 2). Kui skeem pole sinu oma,
-- annab PostgreSQL hoiatuse ja õigused jäävad muutmata.
REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON SCHEMA extensions FROM PUBLIC;

REVOKE USAGE ON DOMAIN code_text, identifier_text, short_name, person_name, not_empty_text,
    money_amount, daily_price_amount, record_time, event_time, rental_date, sort_position FROM PUBLIC;

-- Keel plpgsql kuulub superkasutajale; tavakasutaja jaoks jäetakse samm vahele.
DO $$
BEGIN
    REVOKE USAGE ON LANGUAGE plpgsql FROM PUBLIC;
EXCEPTION WHEN insufficient_privilege THEN
    RAISE NOTICE 'USAGE ON LANGUAGE plpgsql jäi PUBLIC-ile: keel pole sinu oma';
END;
$$;

-- Kõik selle skeemi funktsioonid, sh trigerite funktsioonid ja pgcrypto funktsioonid.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public FROM PUBLIC;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA extensions FROM PUBLIC;

-- Ka edaspidi loodavad funktsioonid ei ole PUBLIC-ile käivitatavad.
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON ROUTINES FROM PUBLIC;

-- ---------------------------------------------------------------------
-- 2. Halduri roll (süsteemi roll ADMIN)
-- ---------------------------------------------------------------------

DO $$
DECLARE
    v_admin_role TEXT := current_user || '_admin';
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_admin_role) THEN
        BEGIN
            EXECUTE format('CREATE ROLE %I NOLOGIN', v_admin_role);
        EXCEPTION WHEN insufficient_privilege THEN
            RAISE NOTICE 'Rolli % ei saanud luua (puudub CREATEROLE); halduri rolli õigused jäävad andmata', v_admin_role;
            RETURN;
        END;
    END IF;

    EXECUTE format('GRANT CONNECT ON DATABASE %I TO %I', current_database(), v_admin_role);
    EXECUTE format('GRANT USAGE ON SCHEMA public TO %I', v_admin_role);

    EXECUTE format('GRANT SELECT ON catalog_game, catalog_game_tag, catalog_filter_option, '
                   'game_daily_availability, overdue_booking, game_missing_required_tag, '
                   'admin_user, admin_game, admin_game_photo, admin_tag_option, admin_game_characteristic, '
                   'admin_game_unit TO %I',
                   v_admin_role);

    EXECUTE format('GRANT EXECUTE ON FUNCTION '
                   'f_register_game(game.game_code%%TYPE, game.game_name%%TYPE, game.game_description%%TYPE, '
                   'game.daily_price%%TYPE, game.release_year%%TYPE, game.created_by_app_user_id%%TYPE), '
                   'f_update_game(game.game_id%%TYPE, game.updated_at%%TYPE, game.game_code%%TYPE, '
                   'game.game_name%%TYPE, game.game_description%%TYPE, game.daily_price%%TYPE, '
                   'game.release_year%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_add_game_photo(game_photo.game_id%%TYPE, game_photo.image_url%%TYPE, '
                   'game_photo.caption%%TYPE, game_photo.sort_order%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_remove_game_photo(game_photo.game_photo_id%%TYPE, game_photo.game_id%%TYPE, '
                   'game.updated_by_app_user_id%%TYPE), '
                   'f_change_game_photo(game_photo.game_photo_id%%TYPE, game_photo.game_id%%TYPE, '
                   'game_photo.image_url%%TYPE, game_photo.caption%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_set_game_photo_order(game_photo.game_id%%TYPE, INTEGER[], game.updated_by_app_user_id%%TYPE), '
                   'f_set_game_tag_options(game_characteristic.game_id%%TYPE, tag.tag_id%%TYPE, INTEGER[], '
                   'game.updated_by_app_user_id%%TYPE), '
                   'f_add_game_unit(game_unit.game_id%%TYPE, game_unit.inventory_number%%TYPE, '
                   'game_unit.condition_note%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_lock_game_for_edit(game.game_id%%TYPE, game.edit_locked_by_app_user_id%%TYPE), '
                   'f_unlock_game_for_edit(game.game_id%%TYPE, game.edit_locked_by_app_user_id%%TYPE) TO %I',
                   v_admin_role);

    EXECUTE format('GRANT EXECUTE ON FUNCTION '
                   'f_is_app_user_authenticated(app_user.email%%TYPE, TEXT, role_assignment.user_role_code%%TYPE), '
                   'f_activate_game(game.game_id%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_deactivate_game(game.game_id%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_end_game(game.game_id%%TYPE, game.updated_by_app_user_id%%TYPE) TO %I', v_admin_role);
    -- f_submit_booking (Broneeringute FAS) on välja kommenteeritud, vt 07_booking_rules.sql.
END;
$$;

-- ---------------------------------------------------------------------
-- 3. Halduri töökoha andmebaasikasutaja
-- Rakendus ühendub kasutajana <andmebaasi omanik>_admin_user, kes on halduri
-- rolli liige ega oma ise ühtki objekti. Parooli skriptis pole: rakendus seab
-- selle käivitamisel .env failist (APP_DB_PASSWORD). Paroolita kasutaja ei saa
-- parooliga sisse logida.
-- ---------------------------------------------------------------------

DO $$
DECLARE
    v_admin_role TEXT := current_user || '_admin';
    v_admin_user TEXT := current_user || '_admin_user';
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_admin_role) THEN
        RAISE NOTICE 'Halduri rolli % pole; kasutajat % ei looda', v_admin_role, v_admin_user;
        RETURN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_admin_user) THEN
        BEGIN
            EXECUTE format('CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE INHERIT', v_admin_user);
        EXCEPTION WHEN insufficient_privilege THEN
            RAISE NOTICE 'Kasutajat % ei saanud luua (puudub CREATEROLE)', v_admin_user;
            RETURN;
        END;
    END IF;
    EXECUTE format('GRANT %I TO %I', v_admin_role, v_admin_user);
END;
$$;

COMMIT;
