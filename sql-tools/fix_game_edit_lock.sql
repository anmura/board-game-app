-- =====================================================================
-- Mängu muutmisluku parandused olemasolevas andmebaasis (nt t242223), pärast add_game_edit_lock.sql.
-- Samad muudatused on ka db/init skriptides, seega uues andmebaasis seda faili vaja ei ole.
--   * game.edit_locked_until: väärtuste vahemiku kitsendus ja kitsendus, et lukk lõpeb pärast mängu
--     registreerimist;
--   * f_lock_game_for_edit: SQL-funktsioon ühe UPDATE-lausega; vormi ei saa avada, kui see on juba
--     avatud (ka sama halduri teises aknas); märgitakse muutja ja muutmise aeg;
--   * f_unlock_game_for_edit: märgitakse muutja ja muutmise aeg.
-- =====================================================================

BEGIN;

-- Aegunud lukud eemaldatakse, et uued kitsendused kehtiksid ka olemasolevatele ridadele.
UPDATE game
SET edit_locked_by_app_user_id = NULL,
    edit_locked_until = NULL
WHERE edit_locked_until <= CURRENT_TIMESTAMP;

ALTER TABLE game
    ADD CONSTRAINT chk_game_edit_locked_until_range CHECK (
        edit_locked_until >= '2025-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn'
        AND edit_locked_until < '2101-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn'),
    ADD CONSTRAINT chk_game_edit_locked_until_after_created_at CHECK (edit_locked_until > created_at);

CREATE OR REPLACE FUNCTION f_lock_game_for_edit(
    p_game_id     game.game_id%TYPE,
    p_app_user_id game.edit_locked_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    UPDATE game
    SET edit_locked_by_app_user_id = p_app_user_id,
        edit_locked_until = CURRENT_TIMESTAMP(0) + INTERVAL '15 minutes',
        updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id
      AND (edit_locked_by_app_user_id IS DISTINCT FROM p_app_user_id OR edit_locked_until <= CURRENT_TIMESTAMP)
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_lock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE) IS
'OP14 Andmebaasioperatsiooni leping "Lukusta mäng muutmiseks" (Mängude FAS, osa mängu andmete muutmisest).
Eeltingimused: mäng pole lõpetatud; kasutaja on aktiivne haldur; mängul pole kehtivat muutmislukku
(ka sama halduri oma, st mängu muutmisvorm pole avatud üheski aknas). Järeltingimused: mäng on
15 minutiks lukustatud sellele haldurile; luku lõpuaeg on muutmisvormi akna tunnus; märgitud on muutja
ja muutmise aeg. Teise halduri kehtiva luku korral katkestab muudatuse triger trg_game_edit_locked,
mitte-halduri korral trg_game_editor_admin ja lõpetatud mängu korral trg_game_closed_immutable.
UPDATE lukustab mängu rea ja kontrollib WHERE-tingimust pärast samaaegse tehingu lõppu uuesti, seega
ei saa kaks akent korraga lukku võtta. Tagastab mängu id või NULL, kui mängu pole või kui sama halduri
muutmisvorm on juba avatud.';

CREATE OR REPLACE FUNCTION f_unlock_game_for_edit(
    p_game_id     game.game_id%TYPE,
    p_app_user_id game.edit_locked_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    UPDATE game
    SET edit_locked_by_app_user_id = NULL,
        edit_locked_until = NULL,
        updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id
      AND edit_locked_by_app_user_id = p_app_user_id
      AND game_status_code <> 'CLOSED'
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_unlock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE) IS
'OP15 Andmebaasioperatsiooni leping "Vabasta mängu muutmislukk" (Mängude FAS). Eemaldab halduri enda muutmisluku,
kui ta salvestas muudatused, loobus muutmisest või vabastas luku mängu kaardil (nt kui vormi aken
suleti), ja märgib muutja ning muutmise aja. Teise halduri lukku ei eemaldata. Tagastab mängu id või NULL, kui sellel halduril polnud mängule lukku.';

COMMIT;
