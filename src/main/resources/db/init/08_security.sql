-- =====================================================================
-- Lauamängude rent: õigused (vähima õiguse põhimõte)
-- Käivita pärast 01-07.
--
-- PUBLIC-ilt (kõik praegused ja tulevased kasutajad) võetakse vaikimisi
-- õigused ära. Rakenduse roll <andmebaasi omanik>_app saab kasutada ainult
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

-- Skeemides ei saa PUBLIC objekte luua ega neid kasutada; rakenduse roll saab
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
-- 2. Rakenduse roll
-- ---------------------------------------------------------------------

DO $$
DECLARE
    v_app_role TEXT := current_user || '_app';
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_app_role) THEN
        BEGIN
            EXECUTE format('CREATE ROLE %I NOLOGIN', v_app_role);
        EXCEPTION WHEN insufficient_privilege THEN
            RAISE NOTICE 'Rolli % ei saanud luua (puudub CREATEROLE); rakenduse rolli õigused jäävad andmata', v_app_role;
            RETURN;
        END;
    END IF;

    EXECUTE format('GRANT CONNECT ON DATABASE %I TO %I', current_database(), v_app_role);
    EXECUTE format('GRANT USAGE ON SCHEMA public TO %I', v_app_role);

    EXECUTE format('GRANT SELECT ON catalog_game, catalog_game_tag, catalog_filter_option, '
                   'game_daily_availability, overdue_booking, game_missing_required_tag TO %I', v_app_role);

    EXECUTE format('GRANT EXECUTE ON FUNCTION '
                   'f_is_app_user_authenticated(app_user.email%%TYPE, TEXT, role_assignment.role_code%%TYPE), '
                   'f_activate_game(game.game_id%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_deactivate_game(game.game_id%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_end_game(game.game_id%%TYPE, game.updated_by_app_user_id%%TYPE), '
                   'f_submit_booking(booking.booking_id%%TYPE, booking.app_user_id%%TYPE) TO %I', v_app_role);
END;
$$;

-- ---------------------------------------------------------------------
-- 3. Rakenduse andmebaasikasutaja
-- Rakendus ühendub kasutajana <andmebaasi omanik>_app_user, kes on rakenduse
-- rolli liige ega oma ise ühtki objekti. Parooli skriptis pole: rakendus seab
-- selle käivitamisel .env failist (APP_DB_PASSWORD). Paroolita kasutaja ei saa
-- parooliga sisse logida.
-- ---------------------------------------------------------------------

DO $$
DECLARE
    v_app_role TEXT := current_user || '_app';
    v_app_user TEXT := current_user || '_app_user';
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_app_role) THEN
        RAISE NOTICE 'Rakenduse rolli % pole; kasutajat % ei looda', v_app_role, v_app_user;
        RETURN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_app_user) THEN
        BEGIN
            EXECUTE format('CREATE ROLE %I LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE INHERIT', v_app_user);
        EXCEPTION WHEN insufficient_privilege THEN
            RAISE NOTICE 'Kasutajat % ei saanud luua (puudub CREATEROLE)', v_app_user;
            RETURN;
        END;
    END IF;
    EXECUTE format('GRANT %I TO %I', v_app_role, v_app_user);
END;
$$;

COMMIT;
