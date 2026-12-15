-- =====================================================================
-- Kohustusliku sildi triger tavaliseks BEFORE-trigeriks olemasolevas andmebaasis (nt t242223), pärast
-- fix_game_edit_lock.sql. Samad muudatused on ka db/init skriptides, seega uues andmebaasis seda
-- faili vaja ei ole.
--   * trg_game_characteristic_required_tag: edasilükatud kitsendustrigeri asemel tavaline BEFORE-triger,
--     funktsioon lukustab loetud read (FOR SHARE);
--   * f_set_game_tag_options: asendab esmalt ühe vana valiku uuega, lisab ülejäänud uued ja eemaldab
--     alles siis ülejäänud vanad, et kohe toimuv kontroll ei näeks silti valikuta; alampäringud
--     lukustavad loetud read (FOR SHARE);
--   * f_trg_game_characteristic_single_choice: valiku asendamisel ei arvestata muudetava rea vana valikut.
-- =====================================================================

BEGIN;

DROP TRIGGER IF EXISTS trg_game_characteristic_required_tag ON game_characteristic;

CREATE OR REPLACE FUNCTION f_trg_game_characteristic_single_choice()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    PERFORM 1 FROM game WHERE game_id = NEW.game_id FOR SHARE;

    PERFORM 1
    FROM tag_option AS new_option
    INNER JOIN tag ON tag.tag_id = new_option.tag_id
    INNER JOIN tag_option AS other_option
        ON other_option.tag_id = tag.tag_id
       AND other_option.tag_option_id <> new_option.tag_option_id
    INNER JOIN game_characteristic
        ON game_characteristic.tag_option_id = other_option.tag_option_id
       AND game_characteristic.game_id = NEW.game_id
    WHERE new_option.tag_option_id = NEW.tag_option_id
      AND tag.is_multiple_choice = FALSE
      -- Valiku asendamisel (UPDATE) ei arvestata muudetava rea vana valikut.
      AND (game_characteristic.game_id, game_characteristic.tag_option_id)
          IS DISTINCT FROM (OLD.game_id, OLD.tag_option_id)
    ORDER BY other_option.tag_option_id
    FOR SHARE;

    IF FOUND THEN
        RAISE EXCEPTION 'Mängul saab selle sildi kohta olla ainult üks valik'
            USING ERRCODE = 'unique_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_characteristic_single_choice',
                  DETAIL = format('Mäng %s, valik %s', NEW.game_id, NEW.tag_option_id),
                  HINT = 'Eemalda enne sama sildi teine valik.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_characteristic_single_choice() IS
'Ärireegel: kui sildil is_multiple_choice = FALSE, on mängul selle sildi kohta ülimalt üks valik.
Mängu rida lukustatakse (FOR SHARE), et mängu ei muudetaks kontrolli ajal (mängu sildi valikuid muutev
tehing muudab enne mängu rida, seega samaaegsed muutmised ootavad üksteist); sama sildi teised valikud
lukustatakse (FOR SHARE) id järjekorras, et vältida ummikseisu.';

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
      -- Mängu ülejäänud valikud (muudetavat rida ei arvestata) ja asendamisel (UPDATE) rea uus valik.
      AND NOT EXISTS (SELECT 1
                      FROM tag_option
                      WHERE tag_option.tag_id = tag.tag_id
                        AND tag_option.is_active
                        AND (tag_option.tag_option_id = NEW.tag_option_id AND NEW.game_id = OLD.game_id
                             OR tag_option.tag_option_id IN (SELECT game_characteristic.tag_option_id
                                                             FROM game_characteristic
                                                             WHERE game_characteristic.game_id = OLD.game_id
                                                               AND game_characteristic.tag_option_id <> OLD.tag_option_id
                                                             FOR SHARE))
                      FOR SHARE)
    FOR SHARE;

    IF FOUND THEN
        RAISE EXCEPTION 'Aktiivselt mängult ei saa eemaldada kohustusliku sildi viimast valikut'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_characteristic_required_tag',
                  DETAIL = format('Mäng %s, silt %s', OLD.game_id, v_tag_name),
                  HINT = 'Vali sildile teine väärtus või muuda mäng enne mitteaktiivseks.';
    END IF;
    RETURN coalesce(NEW, OLD);
END;
$$;

COMMENT ON FUNCTION f_trg_game_characteristic_required_tag() IS
'Ärireegel: aktiivse mängu muutmisel ei saa eemaldada aktiivse kohustusliku sildi viimast aktiivset
valikut, sest kataloogis olev mäng peab olema kirjeldatud kõigi kohustuslike siltidega. Ühe valiku
asendamine teisega (UPDATE) on lubatud. BEFORE-triger: muudetavat rida ennast ei arvestata (asendamisel
arvestatakse selle uut valikut); sama lause varem eemaldatud read on trigerile juba nähtavad. Kontrolli ajal lukustatakse (FOR SHARE) mängu, sildi ja mängu
ülejäänud sildi valikute read, et samaaegne tehing ei saaks muuta mängu seisundit ega sildi
kohustuslikkust ega eemaldada sildi viimast valikut. Mitteaktiivse sildi valikute eemaldamist ei
kontrollita. Kui reegel on täidetud, tagastab funktsioon kustutamisel OLD ja muutmisel NEW (kustutamisel
on NEW NULL).';

CREATE TRIGGER trg_game_characteristic_required_tag
    BEFORE DELETE OR UPDATE OF game_id, tag_option_id ON game_characteristic
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_characteristic_required_tag();

COMMENT ON TRIGGER trg_game_characteristic_required_tag ON game_characteristic IS
'Takistab aktiivselt mängult kohustusliku sildi viimase valiku eemaldamist.';

CREATE OR REPLACE FUNCTION f_set_game_tag_options(
    p_game_id        game_characteristic.game_id%TYPE,
    p_tag_id         tag.tag_id%TYPE,
    p_tag_option_ids INTEGER[],
    p_app_user_id    game.updated_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    -- Lukustame sildi valikud (id järjekorras), et neid ei muudetaks mitteaktiivseks ega kustutataks,
    -- kuni mängu valikuid muudetakse.
    SELECT tag_option.tag_option_id
    FROM tag_option
    WHERE tag_option.tag_id = p_tag_id
    ORDER BY tag_option.tag_option_id
    FOR SHARE;

    -- Esmalt asendatakse üks eemaldatav valik ühe lisatavaga, seejärel lisatakse ülejäänud uued ja
    -- alles siis eemaldatakse ülejäänud vanad. Nii ei ole ühe valikuga sildil vahepeal kahte valikut
    -- (trg_game_characteristic_single_choice) ega jää kohustuslik silt vahepeal valikuta
    -- (trg_game_characteristic_required_tag).
    UPDATE game_characteristic
    SET tag_option_id = new_option.tag_option_id
    FROM (SELECT game_characteristic.tag_option_id
          FROM game_characteristic
          WHERE game_characteristic.game_id = p_game_id
            AND game_characteristic.tag_option_id IN (SELECT tag_option.tag_option_id
                                                      FROM tag_option
                                                      WHERE tag_option.tag_id = p_tag_id
                                                      FOR SHARE)
            AND game_characteristic.tag_option_id <> ALL (coalesce(p_tag_option_ids, '{}'))
          ORDER BY game_characteristic.tag_option_id
          FETCH FIRST 1 ROW ONLY
          FOR SHARE) AS old_option,
         (SELECT tag_option.tag_option_id
          FROM tag_option
          WHERE tag_option.tag_id = p_tag_id
            AND tag_option.tag_option_id = ANY (p_tag_option_ids)
            AND tag_option.is_active
            AND NOT EXISTS (SELECT 1
                            FROM game_characteristic
                            WHERE game_characteristic.game_id = p_game_id
                              AND game_characteristic.tag_option_id = tag_option.tag_option_id
                            FOR SHARE)
          ORDER BY tag_option.tag_option_id
          FETCH FIRST 1 ROW ONLY
          FOR SHARE) AS new_option
    WHERE game_characteristic.game_id = p_game_id
      AND game_characteristic.tag_option_id = old_option.tag_option_id;

    INSERT INTO game_characteristic (game_id, tag_option_id)
    SELECT p_game_id, tag_option.tag_option_id
    FROM tag_option
    WHERE tag_option.tag_id = p_tag_id
      AND tag_option.tag_option_id = ANY (p_tag_option_ids)
      AND tag_option.is_active
    FOR SHARE
    ON CONFLICT (game_id, tag_option_id) DO NOTHING;

    DELETE FROM game_characteristic
    USING tag_option
    WHERE game_characteristic.game_id = p_game_id
      AND tag_option.tag_option_id = game_characteristic.tag_option_id
      AND tag_option.tag_id = p_tag_id
      AND game_characteristic.tag_option_id <> ALL (coalesce(p_tag_option_ids, '{}'));

    -- Viimasena: lõpetatud mängu või mitte-halduri korral katkestab triger kogu operatsiooni.
    UPDATE game
    SET updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_set_game_tag_options(game_characteristic.game_id%TYPE, tag.tag_id%TYPE, INTEGER[],
    game.updated_by_app_user_id%TYPE) IS
'OP10 Andmebaasioperatsiooni leping "Määra mängu sildi valikud" (Mängude FAS, osa mängu andmete
muutmisest). Eeltingimused: mäng pole lõpetatud; muutja on aktiivne haldur; valikud on selle sildi
aktiivsed valikud; ühe valikuga sildil on ülimalt üks valik. Järeltingimus: mängul on selle sildi
kohta täpselt antud aktiivsed valikud (teiste siltide valikud ei muutu), märgitud on muutja ja
muutmise aeg. Valikute reegleid kontrollivad trigerid trg_game_characteristic_active_option ja
trg_game_characteristic_single_choice; triger trg_game_characteristic_required_tag kontrollib, et
aktiivsel mängul ei jääks kohustuslik silt valikuta. Seepärast asendatakse esmalt üks vana valik uuega,
seejärel lisatakse ülejäänud uued ja alles siis eemaldatakse ülejäänud vanad. Tagastab mängu id
või NULL, kui mängu pole.';

COMMIT;
