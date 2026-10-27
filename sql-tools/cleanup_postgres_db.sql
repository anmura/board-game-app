-- =====================================================================
-- Eemaldab andmebaasist postgres kõik lauamängude rendi objektid, mis
-- db/init skriptid sinna ekslikult lõid. Teiste kasutajate objekte ei puuduta:
-- kustutatakse ainult nimeliselt loetletud objektid.
--
-- Käivita ühenduses, mille andmebaas on postgres (mitte t242223).
-- =====================================================================

-- 1. Kontroll: mis on alles ja kellele kuulub
SELECT c.relkind, c.relname, pg_get_userbyid(c.relowner) AS owner
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind IN ('r', 'v')
  AND c.relname IN ('app_user_status', 'role', 'game_status', 'tag_type', 'game_unit_status',
                    'game_unit_note_type', 'booking_status', 'app_user', 'app_user_role', 'game',
                    'game_photo', 'tag', 'tag_option', 'game_tag_option', 'game_unit', 'booking',
                    'booking_line', 'game_unit_note', 'v_catalog_game', 'v_catalog_game_tag',
                    'v_catalog_filter_option', 'v_game_daily_availability', 'v_booking_overdue',
                    'v_game_missing_required_tag')
ORDER BY c.relkind, c.relname;

-- 2. Kustutamine: üks plokk, kas kõik või mitte midagi
DO $$
BEGIN
    IF current_database() <> 'postgres' THEN
        RAISE EXCEPTION 'Käivita see skript andmebaasis postgres, praegu: %', current_database();
    END IF;

    DROP VIEW IF EXISTS v_catalog_game_tag, v_game_daily_availability, v_catalog_game,
        v_catalog_filter_option, v_booking_overdue, v_game_missing_required_tag CASCADE;

    -- Koos tabelitega kustuvad nende trigerid, indeksid ja kitsendused.
    DROP TABLE IF EXISTS game_unit_note, booking_line, booking, game_unit, game_tag_option,
        tag_option, tag, game_photo, game, app_user_role, app_user,
        booking_status, game_unit_note_type, game_unit_status, tag_type, game_status, role,
        app_user_status CASCADE;

    DROP FUNCTION IF EXISTS f_trg_game_status_transition, f_trg_game_delete_pending_only,
        f_trg_booking_line_unit_overlap, f_trg_booking_total_price, f_trg_last_active_admin,
        f_trg_tag_immutable, f_trg_tag_delete_inactive_only, f_trg_tag_option_flag_single,
        f_trg_game_tag_option_rules, f_trg_booking_status_transition, f_trg_booking_period_draft_only,
        f_trg_booking_line_game_unit_same_game, f_trg_game_unit_note_same_game_unit;

    -- Rakenduse funktsioonid sõltuvad domeenidest, seega kustuvad ka koos nendega.
    DROP FUNCTION IF EXISTS f_authenticate_app_user, f_activate_game, f_deactivate_game,
        f_end_game, f_submit_booking;

    DROP DOMAIN IF EXISTS code_text, identifier_text, short_name, long_name, email_address,
        description_text, not_empty_text, creation_time;

    -- Skeemi extensions (koos pgcrypto laiendusega) kustutame ainult siis, kui selle lõid sina.
    IF EXISTS (SELECT 1 FROM pg_namespace
               WHERE nspname = 'extensions' AND pg_get_userbyid(nspowner) = current_user) THEN
        DROP SCHEMA extensions CASCADE;
    END IF;
END;
$$;

-- 3. Kontroll pärast kustutamist: päring 1 peab nüüd tagastama 0 rida.
