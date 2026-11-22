-- =====================================================================
-- Lauamängude rent: broneeringu ja eksemplari reeglid
-- Käivita pärast 01-06 (pärast testandmeid: 05_sample_data.sql viib
-- broneeringud otse lõppseisundisse, mida selle faili triger enam ei luba).
-- Täiendab 03_triggers.sql ja 04_functions.sql analüüsis leitud puudujääkide
-- järgi: broneeringu seisundi üleminekud, eksemplari määramise reeglid,
-- rendiperioodi muutmine ja broneeringu esitamine (f_submit_booking).
-- =====================================================================

/* VÄLJA KOMMENTEERITUD: ei ole seotud Mängude FAS-iga (broneeringud, haldurid, sildid).
   Taasta, kui vastav funktsionaalne allsüsteem realiseeritakse.

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Broneeringu seisundi muutmine vastavalt seisundidiagrammile
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_booking_status_transition()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Broneeringu seisundi üleminek pole lubatud'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'booking_status_transition',
              DETAIL = format('Broneering %s: %s -> %s', NEW.booking_id, OLD.booking_status_code, NEW.booking_status_code),
              HINT = 'Vaata broneeringu seisundidiagrammi.';
END;
$$;

COMMENT ON FUNCTION f_trg_booking_status_transition() IS
'Broneeringu seisundi muutmise reeglid: 1) lubatud on ainult üleminekud koostamisel -> esitatud,
esitatud -> kinnitatud | tagasi lükatud | tühistatud, kinnitatud -> väljastatud | tühistatud,
väljastatud -> tagastatud. Muul juhul katkestab andmemuudatuse.';

CREATE TRIGGER trg_booking_status_transition
    BEFORE UPDATE OF booking_status_code ON booking
    FOR EACH ROW
    WHEN (OLD.booking_status_code IS DISTINCT FROM NEW.booking_status_code
          AND (OLD.booking_status_code, NEW.booking_status_code) NOT IN (
              ('DRAFT', 'SUBMITTED'), ('SUBMITTED', 'CONFIRMED'), ('SUBMITTED', 'REJECTED'),
              ('SUBMITTED', 'CANCELLED'), ('CONFIRMED', 'ISSUED'), ('CONFIRMED', 'CANCELLED'),
              ('ISSUED', 'RETURNED')))
    EXECUTE FUNCTION f_trg_booking_status_transition();

COMMENT ON TRIGGER trg_booking_status_transition ON booking IS
'Takistab broneeringu seisundi muutmist, kui üleminek pole seisundidiagrammis lubatud.';

CREATE OR REPLACE FUNCTION f_trg_booking_submit_complete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM booking_line WHERE booking_id = NEW.booking_id FOR SHARE) THEN
        RAISE EXCEPTION 'Tühja ostukorvi ei saa esitada'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'booking_submit_complete',
                  DETAIL = format('Broneering %s', NEW.booking_id),
                  HINT = 'Lisa ostukorvi vähemalt üks mäng.';
    END IF;
    IF EXISTS (SELECT 1
               FROM booking_line
               INNER JOIN game_unit ON game_unit.game_unit_id = booking_line.game_unit_id
               INNER JOIN game ON game.game_id = game_unit.game_id
               WHERE booking_line.booking_id = NEW.booking_id
                 AND (booking_line.daily_price IS NULL
                      OR game_unit.game_unit_status_code <> 'ACTIVE'
                      OR game.game_status_code <> 'ACTIVE')
               FOR SHARE) THEN
        RAISE EXCEPTION 'Mittetäielikku broneeringut ei saa esitada'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'booking_submit_complete',
                  DETAIL = format('Broneering %s', NEW.booking_id),
                  HINT = 'Igal real peab olema aktiivse mängu aktiivne eksemplar ja päevahind; kasuta f_submit_booking.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_submit_complete() IS
'Ärireegel: esitada saab ainult broneeringu, millel on vähemalt üks rida ning igal real aktiivse mängu
aktiivne eksemplar ja päevahind.';

CREATE TRIGGER trg_booking_submit_complete
    BEFORE UPDATE OF booking_status_code ON booking
    FOR EACH ROW
    WHEN (NEW.booking_status_code = 'SUBMITTED'
          AND OLD.booking_status_code IS DISTINCT FROM NEW.booking_status_code)
    EXECUTE FUNCTION f_trg_booking_submit_complete();

COMMENT ON TRIGGER trg_booking_submit_complete ON booking IS
'Kontrollib broneeringu esitamisel, et broneering on täielik. Käivitub ainult esitamisel.';

CREATE OR REPLACE FUNCTION f_trg_booking_submit_units_free()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Lukustame broneeringu eksemplarid ja read, et kaks samaaegset esitamist ei saaks sama
    -- eksemplari kattuvaks perioodiks ega rea eksemplari kontrolli ajal muuta.
    PERFORM 1
    FROM game_unit
    INNER JOIN booking_line ON booking_line.game_unit_id = game_unit.game_unit_id
    WHERE booking_line.booking_id = NEW.booking_id
    FOR UPDATE;

    -- Lukustame ka kattuvad broneeringud, et nende seisundit ega perioodi ei muudetaks kontrolli ajal.
    PERFORM 1
    FROM booking_line AS this_line
    INNER JOIN booking_line AS other_line
        ON other_line.game_unit_id = this_line.game_unit_id
       AND other_line.booking_id <> this_line.booking_id
    INNER JOIN booking AS other_booking ON other_booking.booking_id = other_line.booking_id
    WHERE this_line.booking_id = NEW.booking_id
      AND other_booking.booking_status_code IN ('SUBMITTED', 'CONFIRMED', 'ISSUED')
      AND daterange(other_booking.rental_start, other_booking.rental_end, '[]')
       && daterange(NEW.rental_start, NEW.rental_end, '[]')
    FOR SHARE;

    IF FOUND THEN
        RAISE EXCEPTION 'Eksemplar on sellel perioodil juba broneeritud'
            USING ERRCODE = 'exclusion_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'booking_submit_units_free',
                  DETAIL = format('Broneering %s, periood %s - %s', NEW.booking_id, NEW.rental_start, NEW.rental_end),
                  HINT = 'Vali muu rendiperiood või teine eksemplar.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_submit_units_free() IS
'Ärireegel: esitada saab ainult broneeringu, mille kõik eksemplarid on kogu rendiperioodi vabad (pole
teises esitatud, kinnitatud või väljastatud broneeringus). Lukustab enne kontrolli eksemplaride read.';

CREATE TRIGGER trg_booking_submit_units_free
    BEFORE UPDATE OF booking_status_code ON booking
    FOR EACH ROW
    WHEN (NEW.booking_status_code = 'SUBMITTED'
          AND OLD.booking_status_code IS DISTINCT FROM NEW.booking_status_code)
    EXECUTE FUNCTION f_trg_booking_submit_units_free();

COMMENT ON TRIGGER trg_booking_submit_units_free ON booking IS
'Kontrollib broneeringu esitamisel, et eksemplarid on rendiperioodil vabad. Käivitub ainult esitamisel.';

-- ---------------------------------------------------------------------
-- 2. Rendiperioodi saab muuta ainult ostukorvis
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_booking_period_draft_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Rendiperioodi saab muuta ainult enne esitamist'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'booking_period_draft_only',
              DETAIL = format('Broneering %s on seisundis %s', OLD.booking_id, OLD.booking_status_code),
              HINT = 'Tühista broneering ja esita uus.';
END;
$$;

COMMENT ON FUNCTION f_trg_booking_period_draft_only() IS
'Ärireegel: rendiperioodi saab muuta ainult koostamisel broneeringus. Esitatud broneeringu
eksemplaride kattuvust kontrollitakse eksemplari määramisel; hilisem kuupäevade muutmine
mööduks sellest kontrollist.';

CREATE TRIGGER trg_booking_period_draft_only
    BEFORE UPDATE OF rental_start, rental_end ON booking
    FOR EACH ROW
    WHEN (OLD.booking_status_code <> 'DRAFT'
          AND (OLD.rental_start IS DISTINCT FROM NEW.rental_start
               OR OLD.rental_end IS DISTINCT FROM NEW.rental_end))
    EXECUTE FUNCTION f_trg_booking_period_draft_only();

COMMENT ON TRIGGER trg_booking_period_draft_only ON booking IS
'Takistab esitatud broneeringu rendiperioodi muutmist.';

-- ---------------------------------------------------------------------
-- 3. Broneeringu reale määratav eksemplar
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_booking_line_game_unit_active()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1
                   FROM game_unit
                   WHERE game_unit_id = NEW.game_unit_id
                     AND game_unit_status_code = 'ACTIVE'
                   FOR SHARE) THEN
        RAISE EXCEPTION 'Broneerida saab ainult aktiivset eksemplari'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'booking_line_game_unit_active',
                  DETAIL = format('Eksemplar %s, broneering %s', NEW.game_unit_id, NEW.booking_id),
                  HINT = 'Vali sama mängu teine, aktiivne eksemplar.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_line_game_unit_active() IS
'Ärireegel: broneeringu reale saab lisada ainult aktiivse eksemplari (T34, T44).';

CREATE TRIGGER trg_booking_line_game_unit_active
    BEFORE INSERT OR UPDATE OF game_unit_id ON booking_line
    FOR EACH ROW
    EXECUTE FUNCTION f_trg_booking_line_game_unit_active();

COMMENT ON TRIGGER trg_booking_line_game_unit_active ON booking_line IS
'Kontrollib eksemplari lisamisel või vahetamisel, et eksemplar on aktiivne.';

-- ---------------------------------------------------------------------
-- 4. Eksemplari märkus ja broneeringu rida puudutavad sama eksemplari
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_game_unit_note_same_game_unit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1
                   FROM booking_line
                   WHERE booking_line_id = NEW.booking_line_id
                     AND game_unit_id = NEW.game_unit_id
                   FOR SHARE) THEN
        RAISE EXCEPTION 'Broneeringu rida ei puuduta märkuse eksemplari'
            USING ERRCODE = 'check_violation',
                  SCHEMA = TG_TABLE_SCHEMA,
                  TABLE = TG_TABLE_NAME,
                  CONSTRAINT = 'game_unit_note_same_game_unit',
                  DETAIL = format('Broneeringu rida %s, eksemplar %s', NEW.booking_line_id, NEW.game_unit_id),
                  HINT = 'Seo märkus selle broneeringu reaga, millel oli sama eksemplar.';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_game_unit_note_same_game_unit() IS
'Ärireegel: märkusega seotud broneeringu rida peab olema sama eksemplari rida (T31, T46).';

CREATE TRIGGER trg_game_unit_note_same_game_unit
    BEFORE INSERT OR UPDATE OF game_unit_id, booking_line_id ON game_unit_note
    FOR EACH ROW
    WHEN (NEW.booking_line_id IS NOT NULL)
    EXECUTE FUNCTION f_trg_game_unit_note_same_game_unit();

COMMENT ON TRIGGER trg_game_unit_note_same_game_unit ON game_unit_note IS
'Kontrollib märkuse lisamisel, et seotud broneeringu rida puudutab sama eksemplari.';

-- ---------------------------------------------------------------------
-- 5. Broneeringu esitamine (T37)
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION f_trg_booking_submit_period_not_past()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'Rendiperiood algab minevikus'
        USING ERRCODE = 'check_violation',
              SCHEMA = TG_TABLE_SCHEMA,
              TABLE = TG_TABLE_NAME,
              CONSTRAINT = 'booking_submit_period_not_past',
              DETAIL = format('Broneering %s, algus %s', NEW.booking_id, NEW.rental_start),
              HINT = 'Vali rendiperiood, mis algab täna või hiljem.';
END;
$$;

COMMENT ON FUNCTION f_trg_booking_submit_period_not_past() IS
'Ärireegel: esitada saab ainult broneeringu, mille rendiperiood algab täna või hiljem. Määramata
rendiperioodi korral katkestab esitamise kitsendus chk_booking_submitted_has_rental_period.';

CREATE TRIGGER trg_booking_submit_period_not_past
    BEFORE UPDATE OF booking_status_code ON booking
    FOR EACH ROW
    WHEN (NEW.booking_status_code = 'SUBMITTED'
          AND OLD.booking_status_code IS DISTINCT FROM NEW.booking_status_code
          AND NEW.rental_start < CURRENT_DATE)
    EXECUTE FUNCTION f_trg_booking_submit_period_not_past();

COMMENT ON TRIGGER trg_booking_submit_period_not_past ON booking IS
'Takistab broneeringu esitamist, kui rendiperiood algab minevikus. Käivitub ainult siis.';

CREATE OR REPLACE FUNCTION f_submit_booking(
    p_booking_id  booking.booking_id%TYPE,
    p_app_user_id booking.app_user_id%TYPE)
RETURNS booking.booking_id%TYPE
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- Päevahind fikseeritakse esitamise hetkel (ainult kasutaja ostukorvi ridadel).
    UPDATE booking_line
    SET daily_price = game.daily_price
    FROM booking, game_unit
    INNER JOIN game ON game.game_id = game_unit.game_id
    WHERE booking_line.booking_id = p_booking_id
      AND booking.booking_id = booking_line.booking_id
      AND booking.app_user_id = p_app_user_id
      AND booking.booking_status_code = 'DRAFT'
      AND game_unit.game_unit_id = booking_line.game_unit_id;

    -- UPDATE lukustab broneeringu ja kontrollib tingimused uuesti viimase versiooni peal, seega
    -- samaaegne esitamine jõuab siia 0 reaga. Rendiperioodi, täielikkust ja eksemplaride vabadust
    -- kontrollivad kitsendus chk_booking_submitted_has_rental_period ja trigerid trg_booking_submit_*.
    UPDATE booking
    SET booking_status_code = 'SUBMITTED',
        submitted_at = CURRENT_TIMESTAMP(0)
    WHERE booking_id = p_booking_id
      AND app_user_id = p_app_user_id
      AND booking_status_code = 'DRAFT';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Kasutajal pole sellist ostukorvi'
            USING ERRCODE = 'no_data_found',
                  SCHEMA = 'public',
                  TABLE = 'booking',
                  CONSTRAINT = 'f_submit_booking',
                  DETAIL = format('Kasutaja %s, broneering %s', p_app_user_id, p_booking_id),
                  HINT = 'Esitada saab ainult oma koostamisel olevat ostukorvi.';
    END IF;
    RETURN p_booking_id;
END;
$$;

COMMENT ON FUNCTION f_submit_booking(booking.booking_id%TYPE, booking.app_user_id%TYPE) IS
'OP5 Andmebaasioperatsiooni leping "Esita broneering" (T37).
Eeltingimused: broneering on kasutaja ostukorv (koostamisel), rendiperiood on määratud ega alga
minevikus, igal real on aktiivse mängu aktiivne eksemplar, mis on kogu perioodi vaba.
Järeltingimus: igale reale on fikseeritud mängu kehtiv päevahind, broneering on esitatud ja märgitud on
esitamise aeg. Ostukorvi olemasolu kontrollib funktsioon ise; rendiperioodi kontrollivad kitsendus
chk_booking_submitted_has_rental_period ja triger trg_booking_submit_period_not_past, täielikkust
trg_booking_submit_complete. Kui eksemplar on samal perioodil juba broneeritud, katkestab triger
trg_booking_submit_units_free muudatuse veaga exclusion_violation. Tagastab broneeringu id.';

REVOKE EXECUTE ON FUNCTION f_submit_booking(booking.booking_id%TYPE, booking.app_user_id%TYPE) FROM PUBLIC;

COMMIT;
*/
