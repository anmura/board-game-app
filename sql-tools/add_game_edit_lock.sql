-- =====================================================================
-- Mängu muutmislukk olemasolevas andmebaasis (nt t242223).
-- Samad muudatused on ka db/init skriptides, seega uues andmebaasis seda faili vaja ei ole.
--   * game: veerud edit_locked_by_app_user_id ja edit_locked_until, välisvõti, indeks ja
--     kitsendus, et lukul on alati nii omanik kui ka lõpuaeg;
--   * triger trg_game_edit_locked: teine haldur ei saa lukustatud mängu muuta;
--   * f_lock_game_for_edit ja f_unlock_game_for_edit: luku võtmine ja vabastamine;
--   * f_end_game: lõpetatud mängult eemaldatakse lukk;
--   * vaade admin_game: kehtiva luku omanik ja lõpuaeg (uued veerud on vaate lõpus);
--   * halduri rollile õigus uusi funktsioone käivitada.
-- =====================================================================

BEGIN;

ALTER TABLE game
    ADD COLUMN edit_locked_by_app_user_id INTEGER,
    ADD COLUMN edit_locked_until TIMESTAMPTZ(0),
    ADD CONSTRAINT fk_game_edit_locked_by_app_user FOREIGN KEY (edit_locked_by_app_user_id)
        REFERENCES app_user (app_user_id),
    ADD CONSTRAINT chk_game_edit_lock_complete CHECK (
        (edit_locked_by_app_user_id IS NULL) = (edit_locked_until IS NULL));

CREATE INDEX ix_game_edit_locked_by_app_user_id ON game (edit_locked_by_app_user_id);

CREATE OR REPLACE FUNCTION f_trg_game_edit_locked()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Mängu muudab praegu teine haldur'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'game_edit_locked',
              DETAIL = format('Mäng %s on kuni %s lukustatud kasutajale %s, muutja %s', OLD.game_id,
                              OLD.edit_locked_until, OLD.edit_locked_by_app_user_id, NEW.updated_by_app_user_id),
              HINT = 'Oota, kuni teine haldur muutmise lõpetab või tema lukk aegub.';
END;
$$;

COMMENT ON FUNCTION f_trg_game_edit_locked() IS
'Ärireegel: kui mängu muutmisvorm on ühel halduril avatud (kehtiv muutmislukk), siis teised haldurid
mängu ega selle osi (pilte, sildi valikuid, eksemplare, seisundit) muuta ei saa. Kõik muutmise
operatsioonid märgivad mängule muutja, seega piisab muutja kontrollist. Funktsioon katkestab lause alati
veaga, seega RETURN-lauset ei ole; millal see käivitub, määrab trigeri WHEN-tingimus.';

CREATE TRIGGER trg_game_edit_locked
    BEFORE UPDATE OF updated_by_app_user_id ON game
    FOR EACH ROW
    WHEN (OLD.edit_locked_by_app_user_id <> NEW.updated_by_app_user_id
          AND OLD.edit_locked_until > CURRENT_TIMESTAMP)
    EXECUTE FUNCTION f_trg_game_edit_locked();

COMMENT ON TRIGGER trg_game_edit_locked ON game IS
'Takistab mängu muutmist teisel halduril, kui mängul on kehtiv muutmislukk. Käivitub ainult siis.';

CREATE OR REPLACE FUNCTION f_end_game(
    p_game_id                game.game_id%TYPE,
    p_updated_by_app_user_id game.updated_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    -- Mängu eksemplarid lõpetatakse koos mänguga. Kui mängu lõpetamise eeltingimus pole täidetud,
    -- katkestab triger kogu operatsiooni ja ka eksemplaride muudatus tühistatakse.
    UPDATE game_unit
    SET game_unit_status_code = 'CLOSED',
        updated_at = CURRENT_TIMESTAMP(0)
    WHERE game_id = p_game_id
      AND game_unit_status_code <> 'CLOSED';

    -- Lõpetatud mängu muuta ei saa, seega eemaldatakse ka muutmislukk.
    UPDATE game
    SET game_status_code = 'CLOSED',
        updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_updated_by_app_user_id,
        edit_locked_by_app_user_id = NULL,
        edit_locked_until = NULL
    WHERE game_id = p_game_id
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_end_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) IS
'OP4 Andmebaasioperatsiooni leping "Kustuta mäng" (Mängude FAS, pehme kustutamine).
Eeltingimused: mäng on seisundis ootel, aktiivne või mitteaktiivne; mängu eksemplaridel pole esitatud
ega kinnitatud broneeringuid, mis algavad täna või hiljem. Järeltingimused: mäng on seisundis lõpetatud
(lõppseisund, mängu andmeid enam muuta ei saa), kõik mängu eksemplarid on lõpetatud, märgitud on muutja
ja muutmise aeg. Eeltingimusi kontrollivad trigerid trg_game_status_transition ja
trg_game_no_future_bookings; eksemplarid lõpetab funktsioon ise samas operatsioonis. Tagastab mängu
id või NULL, kui mängu pole.';

CREATE OR REPLACE FUNCTION f_lock_game_for_edit(
    p_game_id     game.game_id%TYPE,
    p_app_user_id game.edit_locked_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_game game%ROWTYPE;
BEGIN
    -- Mängu rida lukustatakse, et kaks haldurit ei saaks samaaegselt lukku võtta.
    SELECT * INTO v_game FROM game WHERE game_id = p_game_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    PERFORM 1
    FROM role_assignment
    INNER JOIN app_user ON app_user.app_user_id = role_assignment.app_user_id
    WHERE role_assignment.app_user_id = p_app_user_id
      AND role_assignment.user_role_code = 'ADMIN'
      AND app_user.app_user_status_code = 'ACTIVE'
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mängu saab muuta ainult aktiivne haldur'
            USING ERRCODE = 'check_violation',
                  CONSTRAINT = 'game_editor_admin',
                  DETAIL = format('Mäng %s, kasutaja %s', p_game_id, p_app_user_id);
    END IF;

    IF v_game.edit_locked_by_app_user_id <> p_app_user_id
       AND v_game.edit_locked_until > CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'Mängu muudab praegu teine haldur'
            USING ERRCODE = 'check_violation',
                  CONSTRAINT = 'game_edit_locked',
                  DETAIL = format('Mäng %s on kuni %s lukustatud kasutajale %s', p_game_id,
                                  v_game.edit_locked_until, v_game.edit_locked_by_app_user_id);
    END IF;

    -- Lõpetatud mängu korral katkestab triger trg_game_closed_immutable muudatuse.
    UPDATE game
    SET edit_locked_by_app_user_id = p_app_user_id,
        edit_locked_until = CURRENT_TIMESTAMP(0) + INTERVAL '15 minutes'
    WHERE game_id = p_game_id;
    RETURN p_game_id;
END;
$$;

COMMENT ON FUNCTION f_lock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE) IS
'OP14 Andmebaasioperatsiooni leping "Lukusta mäng muutmiseks" (Mängude FAS, osa mängu andmete muutmisest).
Eeltingimused: mäng pole lõpetatud; kasutaja on aktiivne haldur; mängul pole teise halduri kehtivat
muutmislukku. Järeltingimus: mäng on 15 minutiks lukustatud sellele haldurile (sama halduri lukk
pikeneb, aegunud lukk asendatakse). Muutja ja muutmise aega ei märgita, sest mängu andmed ei muutu.
Mängu rida lukustatakse (FOR UPDATE), et kaks haldurit ei saaks samaaegselt lukku võtta. Tagastab
mängu id või NULL, kui mängu pole.';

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
        edit_locked_until = NULL
    WHERE game_id = p_game_id
      AND edit_locked_by_app_user_id = p_app_user_id
      AND game_status_code <> 'CLOSED'
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_unlock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE) IS
'OP15 Andmebaasioperatsiooni leping "Vabasta mängu muutmislukk" (Mängude FAS). Eemaldab halduri enda muutmisluku,
kui ta salvestas muudatused või loobus muutmisest. Teise halduri lukku ei eemaldata. Tagastab mängu id
või NULL, kui sellel halduril polnud mängule lukku.';

CREATE OR REPLACE VIEW admin_game WITH (security_barrier) AS
SELECT game.game_id,
       game.game_code,
       game.game_name,
       game.game_description,
       game.daily_price,
       game.release_year,
       game.game_status_code,
       game_status.game_status_name,
       game.created_at,
       game.updated_at,
       concat_ws(' ', creator.given_name, creator.family_name) AS created_by_name,
       concat_ws(' ', updater.given_name, updater.family_name) AS updated_by_name,
       creator.email AS created_by_email,
       updater.email AS updated_by_email,
       (SELECT game_photo.image_url
        FROM game_photo
        WHERE game_photo.game_id = game.game_id
        ORDER BY game_photo.sort_order
        FETCH FIRST 1 ROW ONLY) AS cover_image_url,
       (SELECT count(*) FROM game_photo WHERE game_photo.game_id = game.game_id) AS photo_count,
       (SELECT count(*) FROM game_unit WHERE game_unit.game_id = game.game_id) AS total_unit_count,
       (SELECT count(*)
        FROM game_unit
        WHERE game_unit.game_id = game.game_id
          AND game_unit.game_unit_status_code = 'ACTIVE') AS active_unit_count,
       (SELECT count(*)
        FROM tag
        WHERE tag.is_required
          AND tag.is_active
          AND NOT EXISTS (SELECT 1
                          FROM game_characteristic
                          INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
                          WHERE game_characteristic.game_id = game.game_id
                            AND tag_option.tag_id = tag.tag_id
                            AND tag_option.is_active)) AS missing_required_tag_count,
       editor.app_user_id AS edit_locked_by_app_user_id,
       nullif(concat_ws(' ', editor.given_name, editor.family_name), '') AS edit_locked_by_name,
       editor.email AS edit_locked_by_email,
       CASE WHEN editor.app_user_id IS NOT NULL THEN game.edit_locked_until END AS edit_locked_until
FROM game
INNER JOIN game_status ON game_status.game_status_code = game.game_status_code
INNER JOIN app_user AS creator ON creator.app_user_id = game.created_by_app_user_id
INNER JOIN app_user AS updater ON updater.app_user_id = game.updated_by_app_user_id
-- Ainult kehtiv muutmislukk: aegunud lukk ei takista muutmist ja seda ei näidata.
LEFT JOIN app_user AS editor ON editor.app_user_id = game.edit_locked_by_app_user_id
                            AND game.edit_locked_until > CURRENT_TIMESTAMP;

COMMENT ON VIEW admin_game IS
'Kõik mängud kõigis seisundites halduri mängude nimekirja, mängu vaate ja muutmisvormi jaoks:
põhiandmed, kes ja millal registreeris ning muutis, kaanepilt, piltide ja eksemplaride arv,
puuduvate kohustuslike siltide arv (aktiveerimise eeltingimused) ning kehtiva muutmisluku omanik ja
lõpuaeg.';

REVOKE EXECUTE ON FUNCTION f_trg_game_edit_locked(),
    f_lock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE),
    f_unlock_game_for_edit(game.game_id%TYPE, game.edit_locked_by_app_user_id%TYPE) FROM PUBLIC;

DO $$
BEGIN
    EXECUTE format('GRANT EXECUTE ON FUNCTION '
                   'f_lock_game_for_edit(game.game_id%%TYPE, game.edit_locked_by_app_user_id%%TYPE), '
                   'f_unlock_game_for_edit(game.game_id%%TYPE, game.edit_locked_by_app_user_id%%TYPE) TO %I',
                   current_user || '_admin');
END;
$$;

COMMIT;
