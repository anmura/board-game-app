-- =====================================================================
-- Lauamängude rent: rakendusest kasutatavad funktsioonid
-- Käivita pärast 01-03.
--
-- Andmebaasioperatsioonide lepingute alusel loodud funktsioonid on SQL keeles ja
-- SQL standardi kohase kehandiga (BEGIN ATOMIC / RETURN); erand on
-- f_lock_game_for_edit (PL/pgSQL), mis kontrollib muutmislukku ise. Eeltingimusi,
-- mida jõustavad trigerid ja deklaratiivsed kitsendused, funktsioonides ei dubleerita.
-- =====================================================================

BEGIN;

-- Laiendused on eraldi skeemis, mitte rakenduse objektidega samas skeemis.
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS pgcrypto SCHEMA extensions;

-- ---------------------------------------------------------------------
-- Kasutaja tuvastamine
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_is_app_user_authenticated(
    p_email     app_user.email%TYPE,
    p_password  TEXT,
    p_user_role_code role_assignment.user_role_code%TYPE)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
-- Räsi arvutatakse alati täpselt üks kord: kui sobivat kasutajat pole, siis näidisräsiga
-- (kulutegur 12 nagu kasutajatel). Nii ei saa vastuse aja järgi teada, kas e-post on olemas.
-- Päring tagastab alati täpselt ühe rea; kasutaja puudumisel on võrdluse tulemus NULL, IS TRUE teeb
-- sellest FALSE.
RETURN (
    SELECT (extensions.crypt(p_password,
                             coalesce(app_user.password_hash,
                                      '$2a$12$gz1SOoLHZSbZ67E0SgGqUuVG2TpO1sJQcpUTrWhmN5n3/wS10LCR6'))
            = app_user.password_hash) IS TRUE
    FROM (VALUES (1)) AS one_row (n)
    LEFT JOIN (app_user
               INNER JOIN role_assignment
                   ON role_assignment.app_user_id = app_user.app_user_id
                  AND role_assignment.user_role_code = p_user_role_code)
        ON lower(app_user.email) = lower(p_email)
       AND app_user.app_user_status_code = 'ACTIVE');

COMMENT ON FUNCTION f_is_app_user_authenticated(app_user.email%TYPE, TEXT, role_assignment.user_role_code%TYPE) IS
'OP1 Andmebaasioperatsiooni leping "Tuvasta kasutaja" töökohta sisenemisel. Tagastab TRUE, kui leidub
aktiivne kasutaja, kelle e-post (tõstutundetult) ja parool sobivad ning kellel on töökoha roll
(nt ADMIN halduri töökohas); muul juhul FALSE. Parooli võrreldakse bcrypt-räsiga (pgcrypto crypt),
räsi ise rakendusse ei jõua. Ajastusrünnaku vastu arvutatakse räsi ka siis, kui kasutajat pole
(näidisräsiga), nii et vastuse aeg ei sõltu e-posti olemasolust. Andmeid ei muuda.';

-- ---------------------------------------------------------------------
-- Mängu seisundi muutmine
-- Seisundi ülemineku lubatavust ja muid eeltingimusi kontrollivad trigerid
-- (vt 03_triggers.sql), seetõttu funktsioonid neid ei dubleeri.
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_activate_game(
    p_game_id                game.game_id%TYPE,
    p_updated_by_app_user_id game.updated_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    UPDATE game
    SET game_status_code = 'ACTIVE',
        updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_updated_by_app_user_id
    WHERE game_id = p_game_id
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_activate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) IS
'OP2 Andmebaasioperatsiooni leping "Aktiveeri mäng" (Mängude FAS).
Eeltingimused: mäng on seisundis ootel või mitteaktiivne; mängule on määratud kõigi aktiivsete
kohustuslike siltide aktiivne valik; mängul on vähemalt üks pilt ja vähemalt üks aktiivne eksemplar.
Järeltingimus: mäng on seisundis aktiivne, märgitud on muutja ja muutmise aeg. Eeltingimusi
kontrollivad trigerid trg_game_status_transition, trg_game_activation_required_tags,
trg_game_activation_photo ja trg_game_activation_active_unit: kui need pole täidetud, katkestatakse
muudatus veaga ja järeltingimust ei saavutata. Tagastab mängu id või NULL, kui mängu pole.';

CREATE OR REPLACE FUNCTION f_deactivate_game(
    p_game_id                game.game_id%TYPE,
    p_updated_by_app_user_id game.updated_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    UPDATE game
    SET game_status_code = 'INACTIVE',
        updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_updated_by_app_user_id
    WHERE game_id = p_game_id
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_deactivate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) IS
'OP3 Andmebaasioperatsiooni leping "Muuda mäng mitteaktiivseks" (Mängude FAS).
Eeltingimused: mäng on seisundis aktiivne; mängu eksemplaridel pole esitatud ega kinnitatud
broneeringuid, mis algavad täna või hiljem. Järeltingimus: mäng on seisundis mitteaktiivne (kataloogis
ei näidata, uusi broneeringuid ei saa teha), märgitud on muutja ja muutmise aeg. Eeltingimusi
kontrollivad trigerid trg_game_status_transition ja trg_game_no_future_bookings: kui need pole
täidetud, katkestatakse muudatus veaga. Tagastab mängu id või NULL, kui mängu pole.';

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

-- ---------------------------------------------------------------------
-- Mängu muutmislukk: kui haldur avab mängu muutmisvormi, siis saab mängu muuta ainult selles
-- vormi aknas, kuni haldur salvestab, loobub või luku vabastab või kuni lukk aegub (15 minutit).
-- Vormi ei saa avada teises aknas. Teiste halduride muudatused keelab triger trg_game_edit_locked.
-- ---------------------------------------------------------------------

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

-- ---------------------------------------------------------------------
-- Mängu registreerimine ja andmete muutmine
-- Halduri õigust, seisundit ja andmete vormingut kontrollivad trigerid ja
-- kitsendused (vt 01_create_tables.sql ja 03_triggers.sql).
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_register_game(
    p_game_code        game.game_code%TYPE,
    p_game_name        game.game_name%TYPE,
    p_game_description game.game_description%TYPE,
    p_daily_price      game.daily_price%TYPE,
    p_release_year     game.release_year%TYPE,
    p_app_user_id      game.created_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    INSERT INTO game (game_code, game_name, game_description, daily_price, release_year,
                      created_by_app_user_id, updated_by_app_user_id)
    VALUES (p_game_code, p_game_name, p_game_description, p_daily_price, p_release_year,
            p_app_user_id, p_app_user_id)
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_register_game(game.game_code%TYPE, game.game_name%TYPE, game.game_description%TYPE,
    game.daily_price%TYPE, game.release_year%TYPE, game.created_by_app_user_id%TYPE) IS
'OP6 Andmebaasioperatsiooni leping "Registreeri mäng" (Mängude FAS).
Eeltingimused: registreerija on aktiivne haldur; kood on vormingus (tähed, numbrid, sidekriips) ja
tõstutundetult unikaalne; nimi on antud; päevahind on positiivne; väljalaskeaasta, kui on antud, on
1900-2100. Järeltingimus: mäng on registreeritud ootel seisundis, registreerija ja muutja on see
haldur. Eeltingimusi kontrollivad kitsendused ja trigerid trg_game_editor_admin ning
trg_game_insert_pending. Tagastab uue mängu id.';

CREATE OR REPLACE FUNCTION f_update_game(
    p_game_id          game.game_id%TYPE,
    p_updated_at       game.updated_at%TYPE,
    p_game_code        game.game_code%TYPE,
    p_game_name        game.game_name%TYPE,
    p_game_description game.game_description%TYPE,
    p_daily_price      game.daily_price%TYPE,
    p_release_year     game.release_year%TYPE,
    p_app_user_id      game.updated_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    UPDATE game
    SET game_code = p_game_code,
        game_name = p_game_name,
        game_description = p_game_description,
        daily_price = p_daily_price,
        release_year = p_release_year,
        updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id
      AND updated_at = p_updated_at
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_update_game(game.game_id%TYPE, game.updated_at%TYPE, game.game_code%TYPE,
    game.game_name%TYPE, game.game_description%TYPE, game.daily_price%TYPE, game.release_year%TYPE,
    game.updated_by_app_user_id%TYPE) IS
'OP7 Andmebaasioperatsiooni leping "Muuda mängu andmeid" (Mängude FAS).
Eeltingimused: mäng pole lõpetatud; muutja on aktiivne haldur; koodi saab muuta ainult ootel mängul;
andmed vastavad registreerimise reeglitele; mängu pole pärast vormi avamist muudetud (p_updated_at on
mängu viimase muutmise aeg, optimistlik lukustamine). Järeltingimus: mängu andmed on muudetud, märgitud
on muutja ja muutmise aeg. Tagastab mängu id või NULL, kui mängu pole või seda on vahepeal muudetud.
Ülejäänud eeltingimusi kontrollivad kitsendused ja trigerid trg_game_closed_immutable,
trg_game_code_pending_only ja trg_game_editor_admin.';

CREATE OR REPLACE FUNCTION f_add_game_photo(
    p_game_id     game_photo.game_id%TYPE,
    p_image_url   game_photo.image_url%TYPE,
    p_caption     game_photo.caption%TYPE,
    p_sort_order  game_photo.sort_order%TYPE,
    p_app_user_id game.updated_by_app_user_id%TYPE)
RETURNS game_photo.game_photo_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    -- Mängu rea muutmine lukustab mängu ja kontrollib, et mäng pole lõpetatud ja muutja on haldur.
    UPDATE game
    SET updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id;

    INSERT INTO game_photo (game_id, image_url, caption, sort_order)
    VALUES (p_game_id, p_image_url, p_caption, p_sort_order)
    RETURNING game_photo_id;
END;

COMMENT ON FUNCTION f_add_game_photo(game_photo.game_id%TYPE, game_photo.image_url%TYPE,
    game_photo.caption%TYPE, game_photo.sort_order%TYPE, game.updated_by_app_user_id%TYPE) IS
'OP8 Andmebaasioperatsiooni leping "Lisa mängule pilt" (Mängude FAS, osa mängu andmete muutmisest).
Eeltingimused: mäng on olemas ega ole lõpetatud; muutja on aktiivne haldur; pildi aadress algab
http:// või https://; järjekorranumber on mängu piires unikaalne. Järeltingimus: pilt on lisatud,
mängule on märgitud muutja ja muutmise aeg. Tagastab pildi id.';

CREATE OR REPLACE FUNCTION f_remove_game_photo(
    p_game_photo_id game_photo.game_photo_id%TYPE,
    p_game_id       game_photo.game_id%TYPE,
    p_app_user_id   game.updated_by_app_user_id%TYPE)
RETURNS game_photo.game_photo_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    UPDATE game
    SET updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id;

    DELETE FROM game_photo
    WHERE game_photo_id = p_game_photo_id
      AND game_id = p_game_id
    RETURNING game_photo_id;
END;

COMMENT ON FUNCTION f_remove_game_photo(game_photo.game_photo_id%TYPE, game_photo.game_id%TYPE,
    game.updated_by_app_user_id%TYPE) IS
'OP9 Andmebaasioperatsiooni leping "Eemalda mängult pilt" (Mängude FAS, osa mängu andmete muutmisest).
Eeltingimused: mäng pole lõpetatud; muutja on aktiivne haldur. Järeltingimus: pilt on eemaldatud,
mängule on märgitud muutja ja muutmise aeg. Tagastab pildi id või NULL, kui mängul sellist pilti pole.';

CREATE OR REPLACE FUNCTION f_change_game_photo(
    p_game_photo_id game_photo.game_photo_id%TYPE,
    p_game_id       game_photo.game_id%TYPE,
    p_image_url     game_photo.image_url%TYPE,
    p_caption       game_photo.caption%TYPE,
    p_app_user_id   game.updated_by_app_user_id%TYPE)
RETURNS game_photo.game_photo_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    UPDATE game
    SET updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id;

    UPDATE game_photo
    SET image_url = p_image_url,
        caption = p_caption
    WHERE game_photo_id = p_game_photo_id
      AND game_id = p_game_id
    RETURNING game_photo_id;
END;

COMMENT ON FUNCTION f_change_game_photo(game_photo.game_photo_id%TYPE, game_photo.game_id%TYPE,
    game_photo.image_url%TYPE, game_photo.caption%TYPE, game.updated_by_app_user_id%TYPE) IS
'OP13 Andmebaasioperatsiooni leping "Muuda mängu pilti" (Mängude FAS, osa mängu andmete muutmisest).
Eeltingimused: mäng pole lõpetatud; muutja on aktiivne haldur; pildi aadress algab http:// või https://;
pildiallkiri puudub või ei koosne ainult tühikutest. Järeltingimus: pildi aadress ja allkiri on muudetud
(järjekord ei muutu), mängule on märgitud muutja ja muutmise aeg. Eeltingimusi kontrollivad kitsendused
ning trigerid trg_game_editor_admin, trg_game_closed_immutable ja trg_game_photo_closed_game. Tagastab
pildi id või NULL, kui mängul sellist pilti pole.';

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

CREATE OR REPLACE FUNCTION f_set_game_photo_order(
    p_game_id        game_photo.game_id%TYPE,
    p_game_photo_ids INTEGER[],
    p_app_user_id    game.updated_by_app_user_id%TYPE)
RETURNS game.game_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    -- Üks lause: kordumatust järjekorranumbrist kinni pidamist kontrollitakse lause lõpus.
    UPDATE game_photo
    SET sort_order = new_order.photo_position
    FROM unnest(p_game_photo_ids) WITH ORDINALITY AS new_order (game_photo_id, photo_position)
    WHERE game_photo.game_photo_id = new_order.game_photo_id
      AND game_photo.game_id = p_game_id;

    UPDATE game
    SET updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id
    RETURNING game_id;
END;

COMMENT ON FUNCTION f_set_game_photo_order(game_photo.game_id%TYPE, INTEGER[], game.updated_by_app_user_id%TYPE) IS
'OP11 Andmebaasioperatsiooni leping "Muuda mängu piltide järjekorda" (Mängude FAS, osa mängu andmete
muutmisest). Eeltingimused: mäng pole lõpetatud; muutja on aktiivne haldur; massiivis on kõik mängu
pildid soovitud järjekorras. Järeltingimus: piltide järjekorranumbrid on 1, 2, 3 ... massiivi järjekorras
(esimene on kaanepilt), mängule on märgitud muutja ja muutmise aeg. Lõpetatud mängu korral katkestab
triger trg_game_photo_closed_game operatsiooni. Tagastab mängu id või NULL, kui mängu pole.';

CREATE OR REPLACE FUNCTION f_add_game_unit(
    p_game_id          game_unit.game_id%TYPE,
    p_inventory_number game_unit.inventory_number%TYPE,
    p_condition_note   game_unit.condition_note%TYPE,
    p_app_user_id      game.updated_by_app_user_id%TYPE)
RETURNS game_unit.game_unit_id%TYPE
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
BEGIN ATOMIC
    -- Mängu rea muutmine lukustab mängu ja kontrollib, et mäng pole lõpetatud ja muutja on haldur.
    UPDATE game
    SET updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_app_user_id
    WHERE game_id = p_game_id;

    INSERT INTO game_unit (game_id, game_unit_status_code, inventory_number, condition_note)
    VALUES (p_game_id, 'ACTIVE', p_inventory_number, p_condition_note)
    RETURNING game_unit_id;
END;

COMMENT ON FUNCTION f_add_game_unit(game_unit.game_id%TYPE, game_unit.inventory_number%TYPE,
    game_unit.condition_note%TYPE, game.updated_by_app_user_id%TYPE) IS
'OP12 Andmebaasioperatsiooni leping "Lisa mängule eksemplar" (Mängude FAS, osa mängu andmete
muutmisest). Eeltingimused: mäng on olemas ega ole lõpetatud; muutja on aktiivne haldur;
inventarinumber koosneb tähtedest, numbritest ja sidekriipsudest ning on (tõstutundetult) unikaalne;
seisukorra märkus puudub või ei koosne ainult tühikutest. Järeltingimus: mängul on uus aktiivne
eksemplar (seda saab broneerida ja see võimaldab mängu aktiveerida), mängule on märgitud muutja ja
muutmise aeg. Eeltingimusi kontrollivad kitsendused ning trigerid trg_game_editor_admin,
trg_game_closed_immutable ja trg_game_unit_closed_game. Tagastab eksemplari id.';

-- Funktsioone saab käivitada ainult halduri roll <omanik>_admin (vt 08_security.sql).
REVOKE EXECUTE ON FUNCTION f_is_app_user_authenticated(app_user.email%TYPE, TEXT, role_assignment.user_role_code%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_activate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_deactivate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_end_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_register_game(game.game_code%TYPE, game.game_name%TYPE, game.game_description%TYPE,
    game.daily_price%TYPE, game.release_year%TYPE, game.created_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_update_game(game.game_id%TYPE, game.updated_at%TYPE, game.game_code%TYPE,
    game.game_name%TYPE, game.game_description%TYPE, game.daily_price%TYPE, game.release_year%TYPE,
    game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_add_game_photo(game_photo.game_id%TYPE, game_photo.image_url%TYPE,
    game_photo.caption%TYPE, game_photo.sort_order%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_remove_game_photo(game_photo.game_photo_id%TYPE, game_photo.game_id%TYPE,
    game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_set_game_photo_order(game_photo.game_id%TYPE, INTEGER[],
    game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_set_game_tag_options(game_characteristic.game_id%TYPE, tag.tag_id%TYPE, INTEGER[],
    game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_add_game_unit(game_unit.game_id%TYPE, game_unit.inventory_number%TYPE,
    game_unit.condition_note%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;

COMMIT;
