-- =====================================================================
-- Kontrolltesti ("Quick test") leidude parandus olemasolevas andmebaasis (nt t242223).
-- Samad muudatused on ka db/init skriptides, seega uues andmebaasis seda faili vaja ei ole.
--   * indeksid välisvõtme veergudele, mis ei olnud indeksiga kaetud;
--   * f_trg_game_characteristic_required_tag: eemaldatakse lisatud lukustused (edasilükatud
--     kitsendustriger kontrollib tehingu lõpus, seega selgesõnalist lukustamist ei kasutata);
--   * f_trg_game_soft_delete_only: RAISE EXCEPTION järel olev kättesaamatu RETURN on eemaldatud;
--   * klassifikaatoritabelite fillfactor 95 (VACUUM FULL tihendab olemasolevad lehed).
-- VACUUM ei tohi olla tehingus, seega on see faili lõpus pärast COMMIT-i.
-- =====================================================================

BEGIN;

CREATE INDEX IF NOT EXISTS ix_role_assignment_user_role_code ON role_assignment (user_role_code);
CREATE INDEX IF NOT EXISTS ix_game_created_by_app_user_id ON game (created_by_app_user_id);
CREATE INDEX IF NOT EXISTS ix_game_updated_by_app_user_id ON game (updated_by_app_user_id);
CREATE INDEX IF NOT EXISTS ix_tag_tag_type_code ON tag (tag_type_code);
CREATE INDEX IF NOT EXISTS ix_game_characteristic_tag_option_id ON game_characteristic (tag_option_id);
CREATE INDEX IF NOT EXISTS ix_booking_app_user_id ON booking (app_user_id);
CREATE INDEX IF NOT EXISTS ix_booking_booking_status_code ON booking (booking_status_code);
CREATE INDEX IF NOT EXISTS ix_game_unit_note_game_unit_note_type_code ON game_unit_note (game_unit_note_type_code);
CREATE INDEX IF NOT EXISTS ix_game_unit_note_booking_line_id ON game_unit_note (booking_line_id);

ALTER TABLE app_user_status SET (fillfactor = 95);
ALTER TABLE user_role SET (fillfactor = 95);
ALTER TABLE game_status SET (fillfactor = 95);
ALTER TABLE tag_type SET (fillfactor = 95);
ALTER TABLE game_unit_status SET (fillfactor = 95);
ALTER TABLE game_unit_note_type SET (fillfactor = 95);
ALTER TABLE booking_status SET (fillfactor = 95);

CREATE OR REPLACE FUNCTION f_trg_game_characteristic_required_tag()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_tag_name TEXT;
BEGIN
    SELECT tag.tag_name
    INTO v_tag_name
    FROM game
    INNER JOIN tag_option AS old_option ON old_option.tag_option_id = OLD.tag_option_id
    INNER JOIN tag ON tag.tag_id = old_option.tag_id
    WHERE game.game_id = OLD.game_id
      AND game.game_status_code = 'ACTIVE'
      AND tag.is_required
      AND tag.is_active
      AND NOT EXISTS (SELECT 1
                      FROM game_characteristic
                      INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
                      WHERE game_characteristic.game_id = OLD.game_id
                        AND tag_option.tag_id = tag.tag_id
                        AND tag_option.is_active);

    IF FOUND THEN
        RAISE EXCEPTION 'Aktiivselt mängult ei saa eemaldada kohustusliku sildi viimast valikut'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_characteristic_required_tag',
                  DETAIL = format('Mäng %s, silt %s', OLD.game_id, v_tag_name),
                  HINT = 'Vali sildile teine väärtus või muuda mäng enne mitteaktiivseks.';
    END IF;
    RETURN NULL;
END;
$$;

COMMENT ON FUNCTION f_trg_game_characteristic_required_tag() IS
'Ärireegel: aktiivse mängu muutmisel ei saa eemaldada aktiivse kohustusliku sildi viimast aktiivset
valikut, sest kataloogis olev mäng peab olema kirjeldatud kõigi kohustuslike siltidega. Ühe valiku
asendamine teisega on lubatud: kontroll on edasilükatud (tehingu lõpus või SET CONSTRAINTS ...
IMMEDIATE järel), seega arvestab see ka sama tehingu jooksul lisatud valikuid. Kontroll toimub
tehingu lõpus, mistõttu ridu selgesõnaliselt ei lukustata. Mitteaktiivse sildi valikute eemaldamist ei
kontrollita. Edasilükatud kitsendustrigeri funktsioon, mille tagastusväärtust (NULL) ei kasutata.';

CREATE OR REPLACE FUNCTION f_trg_game_soft_delete_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Mängu ei saa kustutada'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'game_soft_delete_only',
              DETAIL = format('%s-lause tabelis %s', TG_OP, TG_TABLE_NAME),
              HINT = 'Mäng kustutatakse pehmelt: muuda see lõpetatuks (f_end_game).';
END;
$$;

COMMENT ON FUNCTION f_trg_game_soft_delete_only() IS
'Ärireegel: mängu kustutatakse ainult pehmelt, muutes selle lõpetatuks. Mängu rida koos piltide,
siltide valikute ja eksemplaridega jääb alles. Lausetaseme trigeri funktsioon, mis katkestab
lause alati veaga, seega RETURN-lauset ei ole.';

COMMIT;

VACUUM FULL app_user_status;
VACUUM FULL user_role;
VACUUM FULL game_status;
VACUUM FULL tag_type;
VACUUM FULL game_unit_status;
VACUUM FULL game_unit_note_type;
VACUUM FULL booking_status;
