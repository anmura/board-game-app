-- =====================================================================
-- Lauamängude rent: rakendusest kasutatavad funktsioonid
-- Käivita pärast 01-03.
--
-- Andmebaasioperatsioonide lepingute alusel loodud funktsioonid on SQL keeles ja
-- SQL standardi kohase kehandiga (BEGIN ATOMIC / RETURN). Eeltingimused, mida
-- jõustavad trigerid ja deklaratiivsed kitsendused, funktsioonides ei dubleerita.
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
    p_role_code role_assignment.role_code%TYPE)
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
                  AND role_assignment.role_code = p_role_code)
        ON lower(app_user.email) = lower(p_email)
       AND app_user.app_user_status_code = 'ACTIVE');

COMMENT ON FUNCTION f_is_app_user_authenticated(app_user.email%TYPE, TEXT, role_assignment.role_code%TYPE) IS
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

    UPDATE game
    SET game_status_code = 'CLOSED',
        updated_at = CURRENT_TIMESTAMP(0),
        updated_by_app_user_id = p_updated_by_app_user_id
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

-- Funktsioone saab käivitada ainult rakenduse roll (vt 08_security.sql).
REVOKE EXECUTE ON FUNCTION f_is_app_user_authenticated(app_user.email%TYPE, TEXT, role_assignment.role_code%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_activate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_deactivate_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION f_end_game(game.game_id%TYPE, game.updated_by_app_user_id%TYPE) FROM PUBLIC;

COMMIT;
