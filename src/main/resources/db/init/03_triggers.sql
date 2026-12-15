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
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'game_status_transition',
              DETAIL = format('Mäng %s: %s -> %s', NEW.game_id, OLD.game_status_code, NEW.game_status_code),
              HINT = 'Lubatud: PENDING -> ACTIVE, ACTIVE -> INACTIVE, INACTIVE -> ACTIVE, PENDING/ACTIVE/INACTIVE -> CLOSED';
END;
$$;

COMMENT ON FUNCTION f_trg_game_status_transition() IS
'Ärireegel: lubatud on ainult mängu seisundidiagrammis kirjeldatud üleminekud: ootel -> aktiivne,
aktiivne -> mitteaktiivne, mitteaktiivne -> aktiivne ning ootel, aktiivne või mitteaktiivne ->
lõpetatud (mängu pehme kustutamine). Muu ülemineku korral katkestab andmemuudatuse.';

CREATE TRIGGER trg_game_status_transition
    BEFORE UPDATE OF game_status_code ON game
    FOR EACH ROW
    WHEN (OLD.game_status_code IS DISTINCT FROM NEW.game_status_code
          AND (OLD.game_status_code, NEW.game_status_code) NOT IN (
              ('PENDING', 'ACTIVE'), ('ACTIVE', 'INACTIVE'), ('INACTIVE', 'ACTIVE'),
              ('PENDING', 'CLOSED'), ('ACTIVE', 'CLOSED'), ('INACTIVE', 'CLOSED')))
    EXECUTE FUNCTION f_trg_game_status_transition();

COMMENT ON TRIGGER trg_game_status_transition ON game IS
'Takistab mängu seisundi muutmist, kui üleminek pole seisundidiagrammis lubatud.';

CREATE OR REPLACE FUNCTION f_trg_game_activation_photo()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    PERFORM 1 FROM game_photo WHERE game_id = NEW.game_id ORDER BY game_photo_id FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mängul puudub pilt'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_activation_photo',
                  DETAIL = format('Mäng %s', NEW.game_id),
                  HINT = 'Lisa mängule enne aktiveerimist vähemalt üks pilt.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_activation_photo() IS
'Ärireegel: aktiivseks saab muuta ainult mängu, millel on vähemalt üks pilt, sest kataloogis
näidatakse mängu pildiga. Muul juhul katkestab andmemuudatuse. Kontrolli ajal lukustatakse mängu
pildid (id järjekorras), et neid samaaegselt ei eemaldataks.';

CREATE TRIGGER trg_game_activation_photo
    BEFORE UPDATE OF game_status_code ON game
    FOR EACH ROW
    WHEN (NEW.game_status_code = 'ACTIVE'
          AND OLD.game_status_code IS DISTINCT FROM NEW.game_status_code)
    EXECUTE FUNCTION f_trg_game_activation_photo();

COMMENT ON TRIGGER trg_game_activation_photo ON game IS
'Kontrollib mängu aktiveerimisel pildi olemasolu. Käivitub ainult aktiveerimisel.';

CREATE OR REPLACE FUNCTION f_trg_game_activation_active_unit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    PERFORM 1
    FROM game_unit
    WHERE game_id = NEW.game_id
      AND game_unit_status_code = 'ACTIVE'
    ORDER BY game_unit_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mängul puudub aktiivne eksemplar'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_activation_active_unit',
                  DETAIL = format('Mäng %s', NEW.game_id),
                  HINT = 'Lisa mängule enne aktiveerimist vähemalt üks aktiivne eksemplar.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_activation_active_unit() IS
'Ärireegel: aktiivseks saab muuta ainult mängu, millel on vähemalt üks aktiivne eksemplar, sest
broneeritakse eksemplare. Muul juhul katkestab andmemuudatuse. Kontrolli ajal lukustatakse mängu
aktiivsed eksemplarid (id järjekorras), et neid samaaegselt ei muudetaks.';

CREATE TRIGGER trg_game_activation_active_unit
    BEFORE UPDATE OF game_status_code ON game
    FOR EACH ROW
    WHEN (NEW.game_status_code = 'ACTIVE'
          AND OLD.game_status_code IS DISTINCT FROM NEW.game_status_code)
    EXECUTE FUNCTION f_trg_game_activation_active_unit();

COMMENT ON TRIGGER trg_game_activation_active_unit ON game IS
'Kontrollib mängu aktiveerimisel aktiivse eksemplari olemasolu. Käivitub ainult aktiveerimisel.';

CREATE OR REPLACE FUNCTION f_trg_game_no_future_bookings()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_booking_id booking.booking_id%TYPE;
BEGIN
    PERFORM 1 FROM game_unit WHERE game_id = NEW.game_id ORDER BY game_unit_id FOR SHARE;

    SELECT booking.booking_id
    INTO v_booking_id
    FROM game_unit
    INNER JOIN booking_line ON booking_line.game_unit_id = game_unit.game_unit_id
    INNER JOIN booking ON booking.booking_id = booking_line.booking_id
    WHERE game_unit.game_id = NEW.game_id
      AND booking.booking_status_code IN ('SUBMITTED', 'CONFIRMED')
      AND booking.rental_start >= CURRENT_DATE
    ORDER BY booking.rental_start, booking.booking_id
    FOR SHARE;

    IF FOUND THEN
        RAISE EXCEPTION 'Mängu eksemplaridel on tulevikus algavaid broneeringuid'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_no_future_bookings',
                  DETAIL = format('Mäng %s, nt broneering %s', NEW.game_id, v_booking_id),
                  HINT = 'Tühista enne tulevikus algavad esitatud ja kinnitatud broneeringud.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_no_future_bookings() IS
'Ärireegel: mängu ei saa muuta mitteaktiivseks ega lõpetada (pehmelt kustutada), kui mängu
eksemplaridel on esitatud või kinnitatud broneeringuid, mille rendiperiood algab täna või hiljem.
Haldur peab need broneeringud enne tühistama. Muul juhul katkestab andmemuudatuse. Kontrolli ajal
lukustatakse (FOR SHARE) mängu eksemplarid id järjekorras, et samaaegne tehing ei saaks neid muuta
ega kustutada ega tekiks ummikseisu, ning leitud broneeringud, et nende seisundit ei muudetaks. Veateates näidatakse varaseima algusega broneeringut.';

CREATE TRIGGER trg_game_no_future_bookings
    BEFORE UPDATE OF game_status_code ON game
    FOR EACH ROW
    WHEN (NEW.game_status_code IN ('INACTIVE', 'CLOSED')
          AND OLD.game_status_code IS DISTINCT FROM NEW.game_status_code)
    EXECUTE FUNCTION f_trg_game_no_future_bookings();

COMMENT ON TRIGGER trg_game_no_future_bookings ON game IS
'Kontrollib mängu mitteaktiivseks muutmisel ja lõpetamisel, et eksemplaridel pole tulevikus algavaid
broneeringuid. Käivitub ainult nende üleminekute korral.';

CREATE OR REPLACE FUNCTION f_trg_game_closed_immutable()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Lõpetatud mängu andmeid ei saa muuta'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'game_closed_immutable',
              DETAIL = format('Mäng %s', OLD.game_id),
              HINT = 'Lõpetatud seisund on lõppseisund.';
END;
$$;

COMMENT ON FUNCTION f_trg_game_closed_immutable() IS
'Ärireegel: lõpetatud mäng on lõppseisundis, selle andmeid ei saa muuta.';

CREATE TRIGGER trg_game_closed_immutable
    BEFORE UPDATE ON game
    FOR EACH ROW
    WHEN (OLD.game_status_code = 'CLOSED')
    EXECUTE FUNCTION f_trg_game_closed_immutable();

COMMENT ON TRIGGER trg_game_closed_immutable ON game IS
'Takistab lõpetatud mängu muutmist. Käivitub ainult lõpetatud mängu korral.';

CREATE OR REPLACE FUNCTION f_trg_game_part_of_closed_game()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_game_id game.game_id%TYPE;
    v_is_closed BOOLEAN;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_game_id := OLD.game_id;
    ELSE
        v_game_id := NEW.game_id;
    END IF;

    FOR v_is_closed IN
        SELECT game_status_code = 'CLOSED'
        FROM game
        WHERE game_id = v_game_id
           OR (TG_OP = 'UPDATE' AND game_id = OLD.game_id)
        ORDER BY game_id
        FOR SHARE
    LOOP
        IF v_is_closed THEN
            RAISE EXCEPTION 'Lõpetatud mängu andmeid ei saa muuta'
                USING ERRCODE = 'check_violation',
                      SCHEMA = TG_TABLE_SCHEMA,
                      TABLE = TG_TABLE_NAME,
                      CONSTRAINT = format('%s_closed_game', TG_TABLE_NAME),
                      DETAIL = format('Mäng %s (%s tabelis %s)', v_game_id, TG_OP, TG_TABLE_NAME),
                      HINT = 'Lõpetatud seisund on lõppseisund.';
        END IF;
    END LOOP;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_part_of_closed_game() IS
'Ärireegel: lõpetatud mängu pilte ja sildi valikuid ei saa lisada ega muuta (pilte ka mitte
eemaldada). Sildi valikute eemaldamine on lubatud, sest mitteaktiivse sildi kustutamisel kustuvad ka
mängudele määratud valikud. Mängu rida (muutmisel ka endise mängu rida) lukustatakse ühe päringuga
id järjekorras (FOR SHARE), et mängu ei lõpetataks samaaegselt kontrolli ajal.';

CREATE TRIGGER trg_game_photo_closed_game
    BEFORE INSERT OR UPDATE OR DELETE ON game_photo
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_part_of_closed_game();

COMMENT ON TRIGGER trg_game_photo_closed_game ON game_photo IS
'Takistab lõpetatud mängu piltide muutmist.';

CREATE TRIGGER trg_game_characteristic_closed_game
    BEFORE INSERT OR UPDATE ON game_characteristic
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_part_of_closed_game();

COMMENT ON TRIGGER trg_game_characteristic_closed_game ON game_characteristic IS
'Takistab lõpetatud mängule sildi valikute lisamist ja muutmist.';

CREATE TRIGGER trg_game_unit_closed_game
    BEFORE INSERT OR UPDATE OF game_id, game_unit_status_code ON game_unit
    FOR EACH ROW
    WHEN (NEW.game_unit_status_code <> 'CLOSED')
    EXECUTE FUNCTION f_trg_game_part_of_closed_game();

COMMENT ON TRIGGER trg_game_unit_closed_game ON game_unit IS
'Takistab lõpetatud mängule eksemplari lisamist ja selle eksemplari taasavamist. Lõpetatud
eksemplari salvestamine on lubatud (mängu lõpetamisel lõpetatakse eksemplarid).';

CREATE OR REPLACE FUNCTION f_trg_game_code_pending_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Mängu koodi saab muuta ainult ootel mängul'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'game_code_pending_only',
              DETAIL = format('Mäng %s on seisundis %s: %s -> %s', OLD.game_id, OLD.game_status_code,
                              OLD.game_code, NEW.game_code),
              HINT = 'Kataloogis olnud mängu kood jääb samaks.';
END;
$$;

COMMENT ON FUNCTION f_trg_game_code_pending_only() IS
'Ärireegel: mängu koodi saab muuta ainult siis, kui mäng on ootel (pole veel kataloogis olnud).';

CREATE TRIGGER trg_game_code_pending_only
    BEFORE UPDATE OF game_code ON game
    FOR EACH ROW
    WHEN (OLD.game_code IS DISTINCT FROM NEW.game_code
          AND OLD.game_status_code <> 'PENDING')
    EXECUTE FUNCTION f_trg_game_code_pending_only();

COMMENT ON TRIGGER trg_game_code_pending_only ON game IS
'Takistab mängu koodi muutmist, kui mäng pole ootel. Käivitub ainult koodi tegelikul muutumisel.';

CREATE OR REPLACE FUNCTION f_trg_game_insert_pending()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Uus mäng peab olema ootel'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'game_insert_pending',
              DETAIL = format('Mäng %s, seisund %s', NEW.game_code, NEW.game_status_code),
              HINT = 'Registreeri mäng ootel seisundis ja aktiveeri see eraldi (f_activate_game).';
END;
$$;

COMMENT ON FUNCTION f_trg_game_insert_pending() IS
'Ärireegel: registreeritud mäng on alati ootel; aktiivseks saab see ainult aktiveerimisega, mis
kontrollib aktiveerimise eeltingimusi.';

CREATE TRIGGER trg_game_insert_pending
    BEFORE INSERT ON game
    FOR EACH ROW
    WHEN (NEW.game_status_code <> 'PENDING')
    EXECUTE FUNCTION f_trg_game_insert_pending();

COMMENT ON TRIGGER trg_game_insert_pending ON game IS
'Takistab mängu lisamist muus kui ootel seisundis. Käivitub ainult siis.';

CREATE OR REPLACE FUNCTION f_trg_game_editor_admin()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    PERFORM 1
    FROM role_assignment
    INNER JOIN app_user ON app_user.app_user_id = role_assignment.app_user_id
    WHERE role_assignment.app_user_id = NEW.updated_by_app_user_id
      AND role_assignment.user_role_code = 'ADMIN'
      AND app_user.app_user_status_code = 'ACTIVE'
      AND (TG_OP = 'UPDATE' OR NEW.created_by_app_user_id = NEW.updated_by_app_user_id)
    ORDER BY role_assignment.app_user_id, role_assignment.user_role_code
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Mängu saab registreerida ja muuta ainult aktiivne haldur'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_editor_admin',
                  DETAIL = format('Mäng %s, registreerija %s, muutja %s', NEW.game_code,
                                  NEW.created_by_app_user_id, NEW.updated_by_app_user_id),
                  HINT = 'Registreerija ja muutja peab olema aktiivne kasutaja, kellel on halduri roll.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_editor_admin() IS
'Ärireegel: mängu registreerib ja muudab aktiivne haldur. Registreerimisel on registreerija ja muutja
sama haldur; muutmisel kontrollitakse uut muutjat. Kontrolli ajal lukustatakse halduri rolli ja
kasutaja read (võtme järjekorras), et neid samaaegselt ei eemaldataks ega blokeeritaks.';

CREATE TRIGGER trg_game_editor_admin
    BEFORE INSERT OR UPDATE OF created_by_app_user_id, updated_by_app_user_id ON game
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_editor_admin();

COMMENT ON TRIGGER trg_game_editor_admin ON game IS
'Kontrollib mängu registreerimisel ja muutja määramisel, et registreerija ja muutja on aktiivne haldur.';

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

CREATE OR REPLACE FUNCTION f_trg_game_activation_required_tags()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    PERFORM 1
    FROM game_characteristic
    INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
    WHERE game_characteristic.game_id = NEW.game_id
    ORDER BY game_characteristic.tag_option_id
    FOR SHARE;

    PERFORM 1
    FROM tag
    WHERE tag.is_required
      AND tag.is_active
      AND NOT EXISTS (SELECT 1
                      FROM tag_option
                      INNER JOIN game_characteristic
                          ON game_characteristic.tag_option_id = tag_option.tag_option_id
                      WHERE tag_option.tag_id = tag.tag_id
                        AND tag_option.is_active
                        AND game_characteristic.game_id = NEW.game_id
                      FOR SHARE)
    ORDER BY tag.tag_id
    FOR SHARE;

    IF FOUND THEN
        RAISE EXCEPTION 'Mängul puudub kohustusliku sildi valik'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_activation_required_tags',
                  DETAIL = format('Mäng %s', NEW.game_id),
                  HINT = 'Määra mängule kõigi kohustuslike siltide valikud (vt vaade game_missing_required_tag).';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_activation_required_tags() IS
'Ärireegel: aktiivseks saab muuta ainult mängu, millele on määratud kõigi aktiivsete kohustuslike
siltide aktiivne valik. Muul juhul katkestab andmemuudatuse. Kontrolli ajal lukustatakse mängu sildi
valikud ja kohustuslikud sildid id järjekorras, et neid samaaegselt ei muudetaks ega tekiks ummikseisu.';

CREATE TRIGGER trg_game_activation_required_tags
    BEFORE UPDATE OF game_status_code ON game
    FOR EACH ROW
    WHEN (NEW.game_status_code = 'ACTIVE'
          AND OLD.game_status_code IS DISTINCT FROM NEW.game_status_code)
    EXECUTE FUNCTION f_trg_game_activation_required_tags();

COMMENT ON TRIGGER trg_game_activation_required_tags ON game IS
'Kontrollib mängu aktiveerimisel kohustuslike siltide olemasolu. Käivitub ainult aktiveerimisel.';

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

-- Lausetaseme triger: keelab ka DELETE-lause, mis ei leia ühtki rida.
CREATE TRIGGER trg_game_soft_delete_only
    BEFORE DELETE ON game
    FOR EACH STATEMENT
    EXECUTE FUNCTION f_trg_game_soft_delete_only();

COMMENT ON TRIGGER trg_game_soft_delete_only ON game IS
'Takistab mängu kustutamist (lubatud on ainult pehme kustutamine).';

/* VÄLJA KOMMENTEERITUD: ei ole seotud Mängude FAS-iga (broneeringud, haldurid, sildid).
   Taasta, kui vastav funktsionaalne allsüsteem realiseeritakse.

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

    -- Lukustame ka kattuvad broneeringud, et nende seisundit ega perioodi ei muudetaks kontrolli ajal.
    PERFORM 1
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
       && daterange(this_booking.rental_start, this_booking.rental_end, '[]')
    FOR SHARE;

    IF FOUND THEN
        RAISE EXCEPTION 'Eksemplar on sellel perioodil juba broneeritud'
            USING ERRCODE = 'exclusion_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'booking_line_unit_overlap',
                  DETAIL = format('Eksemplar %s, broneering %s', NEW.game_unit_id, NEW.booking_id),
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
        -- Lukustame read enne arvutamist kindlas järjekorras (ummikseisu vältimiseks), et järgmine
        -- lause näeks samaaegselt lisatud ridu. NO KEY UPDATE on sama lukk, mille võtaks UPDATE.
        PERFORM 1 FROM booking WHERE booking_id IN (SELECT booking_id FROM new_line)
        ORDER BY booking_id FOR NO KEY UPDATE;
        UPDATE booking
        SET total_price = f_calculate_booking_total_price(booking_id, rental_start, rental_end)
        WHERE booking_id IN (SELECT booking_id FROM new_line);
    END IF;
    IF TG_OP IN ('DELETE', 'UPDATE') THEN
        PERFORM 1 FROM booking WHERE booking_id IN (SELECT booking_id FROM old_line)
        ORDER BY booking_id FOR NO KEY UPDATE;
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
DECLARE
    v_is_admin BOOLEAN;
BEGIN
    -- Lukustame halduri rollid, et kaks samaaegset tehingut ei saaks
    -- eemaldada kahte viimast haldurit korraga.
    PERFORM 1 FROM role_assignment WHERE user_role_code = 'ADMIN' FOR UPDATE;

    PERFORM 1
    FROM role_assignment
    WHERE app_user_id = OLD.app_user_id
      AND user_role_code = 'ADMIN'
    FOR SHARE;
    v_is_admin := FOUND;

    -- Lukustame teised aktiivsed haldurid, et neid ei blokeeritaks kontrolli ajal.
    PERFORM 1
    FROM role_assignment
    INNER JOIN app_user USING (app_user_id)
    WHERE role_assignment.user_role_code = 'ADMIN'
      AND app_user.app_user_status_code = 'ACTIVE'
      AND role_assignment.app_user_id <> OLD.app_user_id
    FOR SHARE;

    IF v_is_admin AND NOT FOUND THEN
        RAISE EXCEPTION 'Süsteemis peab jääma vähemalt üks aktiivne haldur'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'app_user_role_assignment_last_active_admin',
                  DETAIL = format('Kasutaja %s on viimane aktiivne haldur (%s tabelis %s)', OLD.app_user_id, TG_OP, TG_TABLE_NAME),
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
    WHEN (OLD.user_role_code = 'ADMIN')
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
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'tag_tag_option_immutable',
              DETAIL = format('Tabel %s, rida %s', TG_TABLE_NAME, to_jsonb(OLD)),
              HINT = 'Muuta saab ainult aktiivsust; vale silt deaktiveeri ja loo uus.';
END;
$$;

COMMENT ON FUNCTION f_trg_tag_immutable() IS
'Ärireegel: silti ja sildi valikut ei saa pärast lisamist muuta, sest mängudele määratud valikud
peavad jääma kehtivaks. Lubatud on ainult aktiivsuse (is_active) muutmine.';

CREATE TRIGGER trg_tag_immutable
    BEFORE UPDATE OF tag_type_code, tag_name, tag_description, is_required, is_multiple_choice, sort_order ON tag
    FOR EACH ROW
    WHEN ((OLD.tag_type_code, OLD.tag_name, OLD.tag_description, OLD.is_required, OLD.is_multiple_choice, OLD.sort_order)
          IS DISTINCT FROM
          (NEW.tag_type_code, NEW.tag_name, NEW.tag_description, NEW.is_required, NEW.is_multiple_choice, NEW.sort_order))
    EXECUTE FUNCTION f_trg_tag_immutable();

COMMENT ON TRIGGER trg_tag_immutable ON tag IS
'Takistab sildi andmete muutmist. Käivitub ainult siis, kui mõni muu veerg kui is_active tegelikult muutub.';

CREATE TRIGGER trg_tag_option_immutable
    BEFORE UPDATE OF tag_id, tag_option_name, sort_order ON tag_option
    FOR EACH ROW
    WHEN ((OLD.tag_id, OLD.tag_option_name, OLD.sort_order) IS DISTINCT FROM (NEW.tag_id, NEW.tag_option_name, NEW.sort_order))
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
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'tag_delete_inactive_only',
              DETAIL = format('Silt %s (%s)', OLD.tag_id, OLD.tag_name),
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

    PERFORM 1
    FROM tag
    INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id
    WHERE tag.tag_id = NEW.tag_id
      AND tag.tag_type_code = 'FLAG'
      AND tag_option.tag_option_id <> NEW.tag_option_id
    FOR SHARE;

    IF FOUND THEN
        RAISE EXCEPTION 'Lipul saab olla ainult üks valik'
            USING ERRCODE = 'unique_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'tag_option_flag_single',
                  DETAIL = format('Silt %s, uus valik %s', NEW.tag_id, NEW.tag_option_name),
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

*/

-- ---------------------------------------------------------------------
-- 7. Mängule määratav sildi valik
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_game_characteristic_active_option()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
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
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_characteristic_active_option',
                  DETAIL = format('Mäng %s, valik %s', NEW.game_id, NEW.tag_option_id),
                  HINT = 'Nii valik kui ka selle silt peavad olema aktiivsed.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_characteristic_active_option() IS
'Ärireegel: mängule saab määrata ainult aktiivse valiku, mille silt on aktiivne (mitteaktiivne =
pehmelt kustutatud). Muul juhul katkestab andmemuudatuse. Kontrolli ajal lukustatakse valik ja selle
silt, et neid samaaegselt mitteaktiivseks ei muudetaks.';

CREATE TRIGGER trg_game_characteristic_active_option
    BEFORE INSERT OR UPDATE OF game_id, tag_option_id ON game_characteristic
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_characteristic_active_option();

COMMENT ON TRIGGER trg_game_characteristic_active_option ON game_characteristic IS
'Kontrollib mängule sildi valiku määramisel, et valik ja selle silt on aktiivsed.';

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

CREATE TRIGGER trg_game_characteristic_single_choice
    BEFORE INSERT OR UPDATE OF game_id, tag_option_id ON game_characteristic
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_game_characteristic_single_choice();

COMMENT ON TRIGGER trg_game_characteristic_single_choice ON game_characteristic IS
'Kontrollib mängule sildi valiku määramisel, et ühe valikuga sildil oleks mängul ülimalt üks valik.';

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

COMMIT;
