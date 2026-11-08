-- =====================================================================
-- Lauamängude rent: trigerid
-- Käivita pärast 01_create_tables.sql ja 02_insert_classifiers.sql.
-- Trigerid jõustavad reegleid, mida ei saa deklaratiivsete kitsendustega
-- (CHECK, UNIQUE, FOREIGN KEY) realiseerida.
-- Veateadete põhitekst on muutumatu; konkreetsed väärtused on DETAIL-osas.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Mängu seisundi muutmine vastavalt seisundidiagrammile
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_game_status_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Mängu seisundi üleminek pole lubatud'
        USING ERRCODE = 'check_violation',
              CONSTRAINT = 'game_status_transition',
              DETAIL = concat('Mäng ', NEW.game_id, ': ', OLD.game_status_code, ' -> ', NEW.game_status_code),
              HINT = 'Lubatud: PENDING -> ACTIVE, ACTIVE -> INACTIVE, INACTIVE -> ACTIVE, INACTIVE -> CLOSED';
END;
$$;

COMMENT ON FUNCTION f_trg_game_status_transition() IS
'Ärireegel: lubatud on ainult mängu seisundidiagrammis kirjeldatud üleminekud: ootel -> aktiivne,
aktiivne -> mitteaktiivne, mitteaktiivne -> aktiivne, mitteaktiivne -> lõpetatud. Muu ülemineku
korral katkestab andmemuudatuse.';

CREATE TRIGGER trg_game_status_transition
    BEFORE UPDATE OF game_status_code ON game
    FOR EACH ROW
    WHEN (OLD.game_status_code IS DISTINCT FROM NEW.game_status_code
          AND (OLD.game_status_code, NEW.game_status_code) NOT IN (
              ('PENDING', 'ACTIVE'), ('ACTIVE', 'INACTIVE'), ('INACTIVE', 'ACTIVE'), ('INACTIVE', 'CLOSED')))
    EXECUTE FUNCTION f_trg_game_status_transition();

COMMENT ON TRIGGER trg_game_status_transition ON game IS
'Takistab mängu seisundi muutmist, kui üleminek pole seisundidiagrammis lubatud.';

CREATE OR REPLACE FUNCTION f_trg_game_activation_required_tags()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame mängu valikud, et neid ei muudetaks kontrolli ajal.
    PERFORM 1
    FROM game_characteristic
    INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
    WHERE game_characteristic.game_id = NEW.game_id
    FOR SHARE;

    IF EXISTS (SELECT tag_id
               FROM tag
               WHERE is_required AND is_active
               EXCEPT
               SELECT tag_option.tag_id
               FROM game_characteristic
               INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
               WHERE game_characteristic.game_id = NEW.game_id
                 AND tag_option.is_active) THEN
        RAISE EXCEPTION 'Mängul puudub kohustusliku sildi valik'
            USING ERRCODE = 'check_violation',
                  CONSTRAINT = 'game_activation_required_tags',
                  DETAIL = concat('Mäng ', NEW.game_id),
                  HINT = 'Määra mängule kõigi kohustuslike siltide valikud (vt vaade game_missing_required_tag).';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_activation_required_tags() IS
'Ärireegel: aktiivseks saab muuta ainult mängu, millele on määratud kõigi aktiivsete kohustuslike
siltide aktiivne valik. Muul juhul katkestab andmemuudatuse.';

CREATE TRIGGER trg_game_activation_required_tags
    BEFORE UPDATE OF game_status_code ON game
    FOR EACH ROW
    WHEN (NEW.game_status_code = 'ACTIVE'
          AND OLD.game_status_code IS DISTINCT FROM NEW.game_status_code)
    EXECUTE FUNCTION f_trg_game_activation_required_tags();

COMMENT ON TRIGGER trg_game_activation_required_tags ON game IS
'Kontrollib mängu aktiveerimisel kohustuslike siltide olemasolu. Käivitub ainult aktiveerimisel.';

CREATE OR REPLACE FUNCTION f_trg_game_delete_pending_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Kustutada saab ainult ootel mängu'
        USING ERRCODE = 'check_violation',
              CONSTRAINT = 'game_delete_pending_only',
              DETAIL = concat('Mäng ', OLD.game_id, ' on seisundis ', OLD.game_status_code),
              HINT = 'Kataloogis olnud mäng muudetakse mitteaktiivseks ja lõpetatakse.';
END;
$$;

COMMENT ON FUNCTION f_trg_game_delete_pending_only() IS
'Ärireegel: kustutada saab ainult ootel (PENDING) seisundis mängu. Kataloogis olnud mäng
lõpetatakse, mitte ei kustutata.';

CREATE TRIGGER trg_game_delete_pending_only
    BEFORE DELETE ON game
    FOR EACH ROW
    WHEN (OLD.game_status_code <> 'PENDING')
    EXECUTE FUNCTION f_trg_game_delete_pending_only();

COMMENT ON TRIGGER trg_game_delete_pending_only ON game IS
'Takistab mängu kustutamist, kui mäng pole ootel seisundis. Käivitub ainult siis.';

-- ---------------------------------------------------------------------
-- 2. Eksemplari ei tohi broneerida kattuvateks perioodideks
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_booking_line_unit_overlap()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame eksemplari rea, et kaks samaaegset tehingut ei saaks
    -- sama eksemplari kattuvateks perioodideks määrata.
    PERFORM 1 FROM game_unit WHERE game_unit_id = NEW.game_unit_id FOR UPDATE;

    IF EXISTS (
        SELECT 1
        FROM booking AS this_booking
        INNER JOIN booking_line AS other_line
            ON other_line.game_unit_id = NEW.game_unit_id
           AND other_line.booking_id <> NEW.booking_id
        INNER JOIN booking AS other_booking
            ON other_booking.booking_id = other_line.booking_id
        WHERE this_booking.booking_id = NEW.booking_id
          AND this_booking.booking_status_code <> 'DRAFT'
          AND other_booking.booking_status_code IN ('SUBMITTED', 'CONFIRMED', 'ISSUED')
          AND daterange(other_booking.rental_start, other_booking.rental_end, '[]')
           && daterange(this_booking.rental_start, this_booking.rental_end, '[]')) THEN
        RAISE EXCEPTION 'Eksemplar on sellel perioodil juba broneeritud'
            USING ERRCODE = 'exclusion_violation',
                  CONSTRAINT = 'booking_line_unit_overlap',
                  DETAIL = concat('Eksemplar ', NEW.game_unit_id, ', broneering ', NEW.booking_id),
                  HINT = 'Vali teine eksemplar või muu rendiperiood.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_line_unit_overlap() IS
'Ärireegel: üht eksemplari ei tohi määrata kahele esitatud, kinnitatud või väljastatud broneeringule,
mille rendiperioodid kattuvad (nt eksemplari vahetamisel, T44). Ostukorvi ridu ei kontrollita: seal
kontrollitakse kattuvust esitamisel (trg_booking_submit_units_free). Lukustab enne kontrolli eksemplari
rea (SELECT ... FOR UPDATE), sest andmete lugemine ei blokeeri samaaegset muutmist.';

CREATE TRIGGER trg_booking_line_unit_overlap
    BEFORE INSERT OR UPDATE OF game_unit_id ON booking_line
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_booking_line_unit_overlap();

COMMENT ON TRIGGER trg_booking_line_unit_overlap ON booking_line IS
'Kontrollib esitatud broneeringu reale eksemplari määramisel, et eksemplar pole sama perioodi jooksul
teises aktiivses broneeringus.';

-- ---------------------------------------------------------------------
-- 3. Broneeringu kogusumma (kontrollitud liiasus)
-- Rendiperioodi muutmisel arvutatakse summa BEFORE-trigeris otse uude reasse.
-- Ridade muutmisel arvutatakse summa üks kord lausetaseme trigeris.
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_calculate_booking_total_price(
    p_booking_id   booking.booking_id%TYPE,
    p_rental_start booking.rental_start%TYPE,
    p_rental_end   booking.rental_end%TYPE)
RETURNS booking.total_price%TYPE
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
RETURN coalesce((SELECT sum(booking_line.daily_price)
                 FROM booking_line
                 WHERE booking_line.booking_id = p_booking_id), 0)
       * coalesce(p_rental_end - p_rental_start + 1, 0);

COMMENT ON FUNCTION f_calculate_booking_total_price(booking.booking_id%TYPE, booking.rental_start%TYPE, booking.rental_end%TYPE) IS
'Arvutab broneeringu kogusumma: ridade päevahindade summa * rendipäevade arv (mõlemad päevad
kaasa arvatud). Määramata rendiperioodi korral on summa 0. Andmeid ei muuda.';

CREATE OR REPLACE FUNCTION f_trg_booking_total_price()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    NEW.total_price := f_calculate_booking_total_price(NEW.booking_id, NEW.rental_start, NEW.rental_end);
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_total_price() IS
'Arvutab rendiperioodi muutmisel broneeringu kogusumma uude reasse. Ei muuda teisi ridu, seega
ei käivita trigerit uuesti.';

CREATE TRIGGER trg_booking_total_price
    BEFORE UPDATE OF rental_start, rental_end ON booking
    FOR EACH ROW
    WHEN (OLD.rental_start IS DISTINCT FROM NEW.rental_start
       OR OLD.rental_end IS DISTINCT FROM NEW.rental_end)
    EXECUTE FUNCTION f_trg_booking_total_price();

COMMENT ON TRIGGER trg_booking_total_price ON booking IS
'Arvutab broneeringu kogusumma ümber, kui muutub rendiperiood.';

CREATE OR REPLACE FUNCTION f_trg_booking_line_total_price()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        PERFORM 1 FROM booking WHERE booking_id IN (SELECT booking_id FROM new_line) FOR UPDATE;
        UPDATE booking
        SET total_price = f_calculate_booking_total_price(booking_id, rental_start, rental_end)
        WHERE booking_id IN (SELECT booking_id FROM new_line);
    END IF;
    IF TG_OP IN ('DELETE', 'UPDATE') THEN
        PERFORM 1 FROM booking WHERE booking_id IN (SELECT booking_id FROM old_line) FOR UPDATE;
        UPDATE booking
        SET total_price = f_calculate_booking_total_price(booking_id, rental_start, rental_end)
        WHERE booking_id IN (SELECT booking_id FROM old_line);
    END IF;
    RETURN NULL;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_line_total_price() IS
'Hoiab broneeringu kogusumma (booking.total_price) kooskõlas broneeringu ridadega. Lausetaseme
trigeri funktsioon: arvutab iga muudetud broneeringu summa üks kord, mitte iga rea järel.
Rakendus kogusummat otse ei muuda.';

CREATE TRIGGER trg_booking_line_insert_total_price
    AFTER INSERT ON booking_line
    REFERENCING NEW TABLE AS new_line
    FOR EACH STATEMENT
    EXECUTE FUNCTION f_trg_booking_line_total_price();

CREATE TRIGGER trg_booking_line_update_total_price
    AFTER UPDATE ON booking_line
    REFERENCING OLD TABLE AS old_line NEW TABLE AS new_line
    FOR EACH STATEMENT
    EXECUTE FUNCTION f_trg_booking_line_total_price();

CREATE TRIGGER trg_booking_line_delete_total_price
    AFTER DELETE ON booking_line
    REFERENCING OLD TABLE AS old_line
    FOR EACH STATEMENT
    EXECUTE FUNCTION f_trg_booking_line_total_price();

COMMENT ON TRIGGER trg_booking_line_insert_total_price ON booking_line IS
'Arvutab broneeringute kogusumma ümber pärast ridade lisamist.';
COMMENT ON TRIGGER trg_booking_line_update_total_price ON booking_line IS
'Arvutab broneeringute kogusumma ümber pärast ridade muutmist (nt päevahinna määramist).';
COMMENT ON TRIGGER trg_booking_line_delete_total_price ON booking_line IS
'Arvutab broneeringute kogusumma ümber pärast ridade eemaldamist.';

-- ---------------------------------------------------------------------
-- 4. Süsteemis peab alati olema vähemalt üks aktiivne haldur
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_last_active_admin()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame halduri rollid, et kaks samaaegset tehingut ei saaks
    -- eemaldada kahte viimast haldurit korraga.
    PERFORM 1 FROM role_assignment WHERE role_code = 'ADMIN' FOR UPDATE;

    IF EXISTS (SELECT 1
               FROM role_assignment
               WHERE app_user_id = OLD.app_user_id
                 AND role_code = 'ADMIN')
       AND NOT EXISTS (SELECT 1
                       FROM role_assignment
                       INNER JOIN app_user USING (app_user_id)
                       WHERE role_assignment.role_code = 'ADMIN'
                         AND app_user.app_user_status_code = 'ACTIVE'
                         AND role_assignment.app_user_id <> OLD.app_user_id) THEN
        RAISE EXCEPTION 'Süsteemis peab jääma vähemalt üks aktiivne haldur'
            USING ERRCODE = 'check_violation',
                  CONSTRAINT = 'app_user_role_assignment_last_active_admin',
                  DETAIL = concat('Kasutaja ', OLD.app_user_id, ' on viimane aktiivne haldur (', TG_OP, ' tabelis ', TG_TABLE_NAME, ')'),
                  HINT = 'Anna enne halduri roll mõnele teisele aktiivsele kasutajale.';
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_last_active_admin() IS
'Ärireegel: süsteemis on alati vähemalt üks aktiivne haldur. Takistab viimaselt aktiivselt
haldurilt halduri rolli eemaldamist ning viimase aktiivse halduri blokeerimist või konto sulgemist.';

CREATE TRIGGER trg_role_assignment_last_active_admin
    BEFORE DELETE ON role_assignment
    FOR EACH ROW
    WHEN (OLD.role_code = 'ADMIN')
    EXECUTE FUNCTION f_trg_last_active_admin();

COMMENT ON TRIGGER trg_role_assignment_last_active_admin ON role_assignment IS
'Takistab halduri rolli eemaldamist viimaselt aktiivselt haldurilt.';

CREATE TRIGGER trg_app_user_last_active_admin
    BEFORE UPDATE OF app_user_status_code ON app_user
    FOR EACH ROW
    WHEN (OLD.app_user_status_code = 'ACTIVE' AND NEW.app_user_status_code <> 'ACTIVE')
    EXECUTE FUNCTION f_trg_last_active_admin();

COMMENT ON TRIGGER trg_app_user_last_active_admin ON app_user IS
'Takistab viimase aktiivse halduri blokeerimist või tema konto sulgemist.';

-- ---------------------------------------------------------------------
-- 5. Silte ja sildi valikuid ei saa muuta; kustutada saab ainult mitteaktiivset silti
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_tag_immutable()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Sildi andmeid ei saa pärast lisamist muuta'
        USING ERRCODE = 'check_violation',
              CONSTRAINT = 'tag_tag_option_immutable',
              DETAIL = concat('Tabel ', TG_TABLE_NAME, ', rida ', to_jsonb(OLD)),
              HINT = 'Muuta saab ainult aktiivsust; vale silt deaktiveeri ja loo uus.';
END;
$$;

COMMENT ON FUNCTION f_trg_tag_immutable() IS
'Ärireegel: silti ja sildi valikut ei saa pärast lisamist muuta, sest mängudele määratud valikud
peavad jääma kehtivaks. Lubatud on ainult aktiivsuse (is_active) muutmine.';

CREATE TRIGGER trg_tag_immutable
    BEFORE UPDATE OF tag_type_code, name, description, is_required, is_multiple_choice, sort_order ON tag
    FOR EACH ROW
    WHEN ((OLD.tag_type_code, OLD.name, OLD.description, OLD.is_required, OLD.is_multiple_choice, OLD.sort_order)
          IS DISTINCT FROM
          (NEW.tag_type_code, NEW.name, NEW.description, NEW.is_required, NEW.is_multiple_choice, NEW.sort_order))
    EXECUTE FUNCTION f_trg_tag_immutable();

COMMENT ON TRIGGER trg_tag_immutable ON tag IS
'Takistab sildi andmete muutmist. Käivitub ainult siis, kui mõni muu veerg kui is_active tegelikult muutub.';

CREATE TRIGGER trg_tag_option_immutable
    BEFORE UPDATE OF tag_id, name, sort_order ON tag_option
    FOR EACH ROW
    WHEN ((OLD.tag_id, OLD.name, OLD.sort_order) IS DISTINCT FROM (NEW.tag_id, NEW.name, NEW.sort_order))
    EXECUTE FUNCTION f_trg_tag_immutable();

COMMENT ON TRIGGER trg_tag_option_immutable ON tag_option IS
'Takistab sildi valiku andmete muutmist. Käivitub ainult siis, kui mõni muu veerg kui is_active tegelikult muutub.';

CREATE OR REPLACE FUNCTION f_trg_tag_delete_inactive_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Aktiivset silti ei saa kustutada'
        USING ERRCODE = 'check_violation',
              CONSTRAINT = 'tag_delete_inactive_only',
              DETAIL = concat('Silt ', OLD.tag_id, ' (', OLD.name, ')'),
              HINT = 'Muuda silt enne mitteaktiivseks.';
END;
$$;

COMMENT ON FUNCTION f_trg_tag_delete_inactive_only() IS
'Ärireegel: silti saab kustutada ainult siis, kui see on mitteaktiivne (pehmelt kustutatud).
Koos sildiga kustuvad selle valikud ja mängudele määratud valikud.';

CREATE TRIGGER trg_tag_delete_inactive_only
    BEFORE DELETE ON tag
    FOR EACH ROW
    WHEN (OLD.is_active)
    EXECUTE FUNCTION f_trg_tag_delete_inactive_only();

COMMENT ON TRIGGER trg_tag_delete_inactive_only ON tag IS
'Takistab aktiivse sildi kustutamist. Käivitub ainult aktiivse sildi korral.';

-- ---------------------------------------------------------------------
-- 6. Lipul (FLAG) on täpselt üks valik
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_tag_option_flag_single()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame sildi rea, et kaks samaaegset tehingut ei saaks lipule
    -- korraga valikut lisada.
    PERFORM 1 FROM tag WHERE tag_id = NEW.tag_id FOR UPDATE;

    IF EXISTS (SELECT 1
               FROM tag
               INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id
               WHERE tag.tag_id = NEW.tag_id
                 AND tag.tag_type_code = 'FLAG'
                 AND tag_option.tag_option_id <> NEW.tag_option_id) THEN
        RAISE EXCEPTION 'Lipul saab olla ainult üks valik'
            USING ERRCODE = 'unique_violation',
                  CONSTRAINT = 'tag_option_flag_single',
                  DETAIL = concat('Silt ', NEW.tag_id, ', uus valik ', NEW.name),
                  HINT = 'Lipu ainus valik on "Jah".';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_tag_option_flag_single() IS
'Ärireegel: lipu (FLAG) tüüpi sildil on ainult üks valik ("Jah"); mängul lipp on, kui see valik on
mängule määratud. Takistab lipule teise valiku lisamist.';

CREATE TRIGGER trg_tag_option_flag_single
    BEFORE INSERT ON tag_option
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_tag_option_flag_single();

COMMENT ON TRIGGER trg_tag_option_flag_single ON tag_option IS
'Kontrollib valiku lisamisel, et lipul ei oleks rohkem kui üks valik.';

-- ---------------------------------------------------------------------
-- 7. Mängule määratav sildi valik
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_game_characteristic_rules()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    PERFORM 1 FROM game WHERE game_id = NEW.game_id FOR UPDATE;

    PERFORM 1
    FROM tag_option
    INNER JOIN tag ON tag.tag_id = tag_option.tag_id
    WHERE tag_option.tag_option_id = NEW.tag_option_id
      AND tag_option.is_active
      AND tag.is_active
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mängule ei saa määrata mitteaktiivset valikut'
            USING ERRCODE = 'check_violation',
                  CONSTRAINT = 'game_characteristic_rules',
                  DETAIL = concat('Mäng ', NEW.game_id, ', valik ', NEW.tag_option_id),
                  HINT = 'Nii valik kui ka selle silt peavad olema aktiivsed.';
    END IF;

    IF EXISTS (SELECT 1
               FROM tag_option AS new_option
               INNER JOIN tag ON tag.tag_id = new_option.tag_id
               INNER JOIN tag_option AS other_option
                   ON other_option.tag_id = tag.tag_id
                  AND other_option.tag_option_id <> new_option.tag_option_id
               INNER JOIN game_characteristic
                   ON game_characteristic.tag_option_id = other_option.tag_option_id
                  AND game_characteristic.game_id = NEW.game_id
               WHERE new_option.tag_option_id = NEW.tag_option_id
                 AND tag.is_multiple_choice = FALSE) THEN
        RAISE EXCEPTION 'Mängul saab selle sildi kohta olla ainult üks valik'
            USING ERRCODE = 'unique_violation',
                  CONSTRAINT = 'game_characteristic_rules',
                  DETAIL = concat('Mäng ', NEW.game_id, ', valik ', NEW.tag_option_id),
                  HINT = 'Eemalda enne sama sildi teine valik.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_characteristic_rules() IS
'Ärireeglid mängule sildi valiku määramisel (mängu rida lukustatakse, et samaaegsed lisamised ei
mööduks kontrollist): 1) valik ja selle silt on aktiivsed (mitteaktiivne = pehmelt kustutatud);
2) kui sildil is_multiple_choice = FALSE, on mängul selle sildi kohta ülimalt üks valik.';

CREATE TRIGGER trg_game_characteristic_rules
    BEFORE INSERT OR UPDATE OF game_id, tag_option_id ON game_characteristic
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_characteristic_rules();

COMMENT ON TRIGGER trg_game_characteristic_rules ON game_characteristic IS
'Kontrollib mängule sildi valiku määramisel, et valik on aktiivne ja sildi valikute arvu reegel on täidetud.';

COMMIT;
