-- =====================================================================
-- Lauamängude rent: trigerid
-- Käivita pärast 01_create_tables.sql ja 02_insert_classifiers.sql.
-- Trigerid jõustavad reegleid, mida ei saa deklaratiivsete kitsendustega
-- (CHECK, UNIQUE, FOREIGN KEY) realiseerida.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Mängu seisundi muutmine vastavalt seisundidiagrammile
-- ---------------------------------------------------------------------

CREATE
OR REPLACE FUNCTION f_trg_game_status_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF
(OLD.game_status_code, NEW.game_status_code) NOT IN (
            ('PENDING',  'ACTIVE'),
            ('ACTIVE',   'INACTIVE'),
            ('INACTIVE', 'ACTIVE'),
            ('INACTIVE', 'CLOSED')) THEN
        RAISE EXCEPTION 'Mängu seisundit ei saa muuta: % -> %', OLD.game_status_code, NEW.game_status_code
            USING ERRCODE = 'check_violation';
END IF;

    -- Aktiivseks saab muuta ainult mängu, millel on kõigi aktiivsete kohustuslike siltide
    -- aktiivne valik.
    IF
NEW.game_status_code = 'ACTIVE' AND EXISTS (
            SELECT tag_id
            FROM tag
            WHERE is_required AND is_active
            EXCEPT
            SELECT tag_option.tag_id
            FROM game_tag_option
            INNER JOIN tag_option ON tag_option.tag_option_id = game_tag_option.tag_option_id
            WHERE game_tag_option.game_id = NEW.game_id
              AND tag_option.is_active) THEN
        RAISE EXCEPTION 'Mängu % ei saa aktiveerida: puudub kohustusliku sildi valik', NEW.game_id
            USING ERRCODE = 'check_violation';
END IF;
RETURN NEW;
END;
$$;

COMMENT
ON FUNCTION f_trg_game_status_transition() IS
'Mängu seisundi muutmise reeglid: 1) lubatud on ainult mängu seisundidiagrammis kirjeldatud
üleminekud: ootel -> aktiivne, aktiivne -> mitteaktiivne, mitteaktiivne -> aktiivne,
mitteaktiivne -> lõpetatud; 2) aktiivseks saab muuta ainult mängu, millele on määratud kõigi
aktiivsete kohustuslike siltide aktiivne valik. Muul juhul katkestab andmemuudatuse.';

CREATE TRIGGER trg_game_status_transition
    BEFORE UPDATE OF game_status_code
    ON game
    FOR EACH ROW
    WHEN (OLD.game_status_code IS DISTINCT FROM NEW.game_status_code)
    EXECUTE FUNCTION f_trg_game_status_transition();

COMMENT
ON TRIGGER trg_game_status_transition ON game IS
'Kontrollib mängu seisundi muutmisel, et üleminek on seisundidiagrammis lubatud ja et aktiveeritaval
mängul on kõigi kohustuslike siltide valikud. Käivitub ainult siis, kui seisundi kood tegelikult muutub.';

CREATE
OR REPLACE FUNCTION f_trg_game_delete_pending_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE
EXCEPTION 'Mängu % ei saa kustutada, sest see pole ootel seisundis', OLD.game_id
        USING ERRCODE = 'check_violation';
END;
$$;

COMMENT
ON FUNCTION f_trg_game_delete_pending_only() IS
'Ärireegel: kustutada saab ainult ootel (PENDING) seisundis mängu. Kataloogis olnud mäng
lõpetatakse, mitte ei kustutata.';

CREATE TRIGGER trg_game_delete_pending_only
    BEFORE DELETE
    ON game
    FOR EACH ROW
    WHEN (OLD.game_status_code <> 'PENDING')
    EXECUTE FUNCTION f_trg_game_delete_pending_only();

COMMENT
ON TRIGGER trg_game_delete_pending_only ON game IS
'Takistab mängu kustutamist, kui mäng pole ootel seisundis.';

-- ---------------------------------------------------------------------
-- 2. Eksemplari ei tohi broneerida kattuvateks perioodideks
-- ---------------------------------------------------------------------

CREATE
OR REPLACE FUNCTION f_trg_booking_line_unit_overlap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame eksemplari rea, et kaks samaaegset tehingut ei saaks
    -- sama eksemplari kattuvateks perioodideks määrata.
    PERFORM
1 FROM game_unit WHERE game_unit_id = NEW.game_unit_id FOR
UPDATE;

IF
EXISTS (
        SELECT 1
        FROM booking AS this_booking
        INNER JOIN booking_line AS other_line
            ON other_line.game_unit_id = NEW.game_unit_id
           AND other_line.booking_id <> NEW.booking_id
        INNER JOIN booking AS other_booking
            ON other_booking.booking_id = other_line.booking_id
        WHERE this_booking.booking_id = NEW.booking_id
          AND other_booking.booking_status_code IN ('SUBMITTED', 'CONFIRMED', 'ISSUED')
          AND daterange(other_booking.rental_start, other_booking.rental_end, '[]')
           && daterange(this_booking.rental_start, this_booking.rental_end, '[]')) THEN
        RAISE EXCEPTION 'Eksemplar % on sellel perioodil juba broneeritud', NEW.game_unit_id
            USING ERRCODE = 'exclusion_violation';
END IF;
RETURN NEW;
END;
$$;

COMMENT
ON FUNCTION f_trg_booking_line_unit_overlap() IS
'Ärireegel: üht eksemplari ei tohi määrata kahele esitatud, kinnitatud või väljastatud broneeringule,
mille rendiperioodid kattuvad. Lukustab enne kontrolli eksemplari rea (SELECT ... FOR UPDATE),
sest andmete lugemine ei blokeeri samaaegset muutmist.';

CREATE TRIGGER trg_booking_line_unit_overlap
    BEFORE INSERT OR
UPDATE OF game_unit_id
ON booking_line
    FOR EACH ROW
    WHEN (NEW.game_unit_id IS NOT NULL)
    EXECUTE FUNCTION f_trg_booking_line_unit_overlap();

COMMENT
ON TRIGGER trg_booking_line_unit_overlap ON booking_line IS
'Kontrollib eksemplari määramisel broneeringu reale, et eksemplar pole sama perioodi jooksul
teises aktiivses broneeringus. Käivitub ainult siis, kui reale määratakse eksemplar.';

-- ---------------------------------------------------------------------
-- 3. Broneeringu kogusumma (kontrollitud liiasus)
-- ---------------------------------------------------------------------

CREATE
OR REPLACE FUNCTION f_trg_booking_total_price()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
UPDATE booking
SET total_price = coalesce((SELECT sum(booking_line.daily_price)
                            FROM booking_line
                            WHERE booking_line.booking_id = booking.booking_id), 0)
    * coalesce(rental_end - rental_start + 1, 0)
WHERE booking_id IN (OLD.booking_id, NEW.booking_id);
RETURN NULL;
END;
$$;

COMMENT
ON FUNCTION f_trg_booking_total_price() IS
'Hoiab broneeringu kogusumma (booking.total_price) kooskõlas broneeringu ridadega:
kogusumma = ridade päevahindade summa * rendipäevade arv. Rakendus kogusummat otse ei muuda.';

CREATE TRIGGER trg_booking_line_total_price
    AFTER INSERT OR
DELETE
OR UPDATE OF daily_price, booking_id ON booking_line
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_booking_total_price();

COMMENT
ON TRIGGER trg_booking_line_total_price ON booking_line IS
'Arvutab broneeringu kogusumma ümber, kui broneeringusse lisatakse rida, sealt eemaldatakse rida
või muutub rea päevahind.';

CREATE TRIGGER trg_booking_total_price
    AFTER UPDATE OF rental_start, rental_end
    ON booking
    FOR EACH ROW
    WHEN (OLD.rental_start IS DISTINCT FROM NEW.rental_start
       OR OLD.rental_end IS DISTINCT FROM NEW.rental_end)
    EXECUTE FUNCTION f_trg_booking_total_price();

COMMENT
ON TRIGGER trg_booking_total_price ON booking IS
'Arvutab broneeringu kogusumma ümber, kui muutub rendiperiood.';

-- ---------------------------------------------------------------------
-- 4. Süsteemis peab alati olema vähemalt üks aktiivne haldur
-- ---------------------------------------------------------------------

CREATE
OR REPLACE FUNCTION f_trg_last_active_admin()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame halduri rollid, et kaks samaaegset tehingut ei saaks
    -- eemaldada kahte viimast haldurit korraga.
    PERFORM
1 FROM app_user_role WHERE role_code = 'ADMIN' FOR
UPDATE;

IF
EXISTS (SELECT 1
               FROM app_user_role
               WHERE app_user_id = OLD.app_user_id
                 AND role_code = 'ADMIN')
       AND NOT EXISTS (SELECT 1
                       FROM app_user_role
                       INNER JOIN app_user USING (app_user_id)
                       WHERE app_user_role.role_code = 'ADMIN'
                         AND app_user.app_user_status_code = 'ACTIVE'
                         AND app_user_role.app_user_id <> OLD.app_user_id) THEN
        RAISE EXCEPTION 'Süsteemis peab jääma vähemalt üks aktiivne haldur'
            USING ERRCODE = 'check_violation';
END IF;

    IF
TG_OP = 'DELETE' THEN
        RETURN OLD;
END IF;
RETURN NEW;
END;
$$;

COMMENT
ON FUNCTION f_trg_last_active_admin() IS
'Ärireegel: süsteemis on alati vähemalt üks aktiivne haldur. Takistab viimaselt aktiivselt
haldurilt halduri rolli eemaldamist ning viimase aktiivse halduri blokeerimist või konto sulgemist.';

CREATE TRIGGER trg_app_user_role_last_active_admin
    BEFORE DELETE
    ON app_user_role
    FOR EACH ROW
    WHEN (OLD.role_code = 'ADMIN')
    EXECUTE FUNCTION f_trg_last_active_admin();

COMMENT
ON TRIGGER trg_app_user_role_last_active_admin ON app_user_role IS
'Takistab halduri rolli eemaldamist viimaselt aktiivselt haldurilt.';

CREATE TRIGGER trg_app_user_last_active_admin
    BEFORE UPDATE OF app_user_status_code
    ON app_user
    FOR EACH ROW
    WHEN (OLD.app_user_status_code = 'ACTIVE' AND NEW.app_user_status_code <> 'ACTIVE')
    EXECUTE FUNCTION f_trg_last_active_admin();

COMMENT
ON TRIGGER trg_app_user_last_active_admin ON app_user IS
'Takistab viimase aktiivse halduri blokeerimist või tema konto sulgemist.';

-- ---------------------------------------------------------------------
-- 5. Silte ja sildi valikuid ei saa muuta; kustutada saab ainult mitteaktiivset silti
-- ---------------------------------------------------------------------

CREATE
OR REPLACE FUNCTION f_trg_tag_immutable()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE
EXCEPTION 'Tabeli % andmeid ei saa pärast lisamist muuta; muuta saab ainult aktiivsust', TG_TABLE_NAME
        USING ERRCODE = 'check_violation';
END;
$$;

COMMENT
ON FUNCTION f_trg_tag_immutable() IS
'Ärireegel: silti ja sildi valikut ei saa pärast lisamist muuta, sest mängudele määratud valikud
peavad jääma kehtivaks. Lubatud on ainult aktiivsuse (is_active) muutmine.';

CREATE TRIGGER trg_tag_immutable
    BEFORE UPDATE OF tag_type_code, name, description, is_required, allows_multiple, sort_order
    ON tag
    FOR EACH ROW
    WHEN ((OLD.tag_type_code, OLD.name, OLD.description, OLD.is_required, OLD.allows_multiple, OLD.sort_order)
    IS DISTINCT FROM
          (NEW.tag_type_code, NEW.name, NEW.description, NEW.is_required, NEW.allows_multiple, NEW.sort_order))
    EXECUTE FUNCTION f_trg_tag_immutable();

COMMENT
ON TRIGGER trg_tag_immutable ON tag IS
'Takistab sildi andmete muutmist. Käivitub ainult siis, kui mõni muu veerg kui is_active tegelikult muutub.';

CREATE TRIGGER trg_tag_option_immutable
    BEFORE UPDATE OF tag_id, name, sort_order
    ON tag_option
    FOR EACH ROW
    WHEN ((OLD.tag_id, OLD.name, OLD.sort_order) IS DISTINCT FROM (NEW.tag_id, NEW.name, NEW.sort_order))
    EXECUTE FUNCTION f_trg_tag_immutable();

COMMENT
ON TRIGGER trg_tag_option_immutable ON tag_option IS
'Takistab sildi valiku andmete muutmist. Käivitub ainult siis, kui mõni muu veerg kui is_active tegelikult muutub.';

CREATE
OR REPLACE FUNCTION f_trg_tag_delete_inactive_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE
EXCEPTION 'Aktiivset silti % ei saa kustutada; muuda see enne mitteaktiivseks', OLD.tag_id
        USING ERRCODE = 'check_violation';
END;
$$;

COMMENT
ON FUNCTION f_trg_tag_delete_inactive_only() IS
'Ärireegel: silti saab kustutada ainult siis, kui see on mitteaktiivne (pehmelt kustutatud).
Koos sildiga kustuvad selle valikud ja mängudele määratud valikud.';

CREATE TRIGGER trg_tag_delete_inactive_only
    BEFORE DELETE
    ON tag
    FOR EACH ROW
    WHEN (OLD.is_active)
    EXECUTE FUNCTION f_trg_tag_delete_inactive_only();

COMMENT
ON TRIGGER trg_tag_delete_inactive_only ON tag IS
'Takistab aktiivse sildi kustutamist. Käivitub ainult aktiivse sildi korral.';

-- ---------------------------------------------------------------------
-- 6. Lipul (FLAG) on täpselt üks valik
-- ---------------------------------------------------------------------

CREATE
OR REPLACE FUNCTION f_trg_tag_option_flag_single()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame sildi rea, et kaks samaaegset tehingut ei saaks lipule
    -- korraga valikut lisada.
    PERFORM
1 FROM tag WHERE tag_id = NEW.tag_id FOR
UPDATE;

IF
EXISTS (SELECT 1
               FROM tag
               INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id
               WHERE tag.tag_id = NEW.tag_id
                 AND tag.tag_type_code = 'FLAG'
                 AND tag_option.tag_option_id <> NEW.tag_option_id) THEN
        RAISE EXCEPTION 'Lipul % saab olla ainult üks valik', NEW.tag_id
            USING ERRCODE = 'unique_violation';
END IF;
RETURN NEW;
END;
$$;

COMMENT
ON FUNCTION f_trg_tag_option_flag_single() IS
'Ärireegel: lipu (FLAG) tüüpi sildil on ainult üks valik ("Jah"); mängul lipp on, kui see valik on
mängule määratud. Takistab lipule teise valiku lisamist.';

CREATE TRIGGER trg_tag_option_flag_single
    BEFORE INSERT
    ON tag_option
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_tag_option_flag_single();

COMMENT
ON TRIGGER trg_tag_option_flag_single ON tag_option IS
'Kontrollib valiku lisamisel, et lipul ei oleks rohkem kui üks valik.';

-- ---------------------------------------------------------------------
-- 7. Mängule määratav sildi valik
-- ---------------------------------------------------------------------

CREATE
OR REPLACE FUNCTION f_trg_game_tag_option_rules()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame mängu rea, et kaks samaaegset tehingut ei saaks samale mängule
    -- sama sildi valikuid korraga lisada.
    PERFORM
1 FROM game WHERE game_id = NEW.game_id FOR
UPDATE;

-- Valik ja selle silt peavad olema aktiivsed (mitteaktiivne = pehmelt kustutatud).
IF
NOT EXISTS (SELECT 1
                   FROM tag_option
                   INNER JOIN tag ON tag.tag_id = tag_option.tag_id
                   WHERE tag_option.tag_option_id = NEW.tag_option_id
                     AND tag_option.is_active
                     AND tag.is_active) THEN
        RAISE EXCEPTION 'Mängule ei saa määrata mitteaktiivset valikut või mitteaktiivse sildi valikut'
            USING ERRCODE = 'check_violation';
END IF;

    -- Kui silt ei luba mitut valikut, on mängul selle sildi kohta ülimalt üks valik.
    IF
EXISTS (SELECT 1
               FROM tag_option AS new_option
               INNER JOIN tag ON tag.tag_id = new_option.tag_id
               INNER JOIN tag_option AS other_option
                   ON other_option.tag_id = tag.tag_id
                  AND other_option.tag_option_id <> new_option.tag_option_id
               INNER JOIN game_tag_option
                   ON game_tag_option.tag_option_id = other_option.tag_option_id
                  AND game_tag_option.game_id = NEW.game_id
               WHERE new_option.tag_option_id = NEW.tag_option_id
                 AND tag.allows_multiple = FALSE) THEN
        RAISE EXCEPTION 'Mängul saab selle sildi kohta olla ainult üks valik'
            USING ERRCODE = 'unique_violation';
END IF;
RETURN NEW;
END;
$$;

COMMENT
ON FUNCTION f_trg_game_tag_option_rules() IS
'Ärireeglid mängule sildi valiku määramisel: 1) valik ja selle silt on aktiivsed;
2) kui sildil allows_multiple = FALSE, on mängul selle sildi kohta ülimalt üks valik.';

CREATE TRIGGER trg_game_tag_option_rules
    BEFORE INSERT OR
UPDATE OF game_id, tag_option_id
ON game_tag_option
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_tag_option_rules();

COMMENT
ON TRIGGER trg_game_tag_option_rules ON game_tag_option IS
'Kontrollib mängule sildi valiku määramisel, et valik on aktiivne ja sildi valikute arvu reegel on täidetud.';

COMMIT;
