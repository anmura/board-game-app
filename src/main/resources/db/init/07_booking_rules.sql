-- =====================================================================
-- Lauamängude rent: broneeringu ja eksemplari reeglid
-- Käivita pärast 01-06 (pärast testandmeid: 05_sample_data.sql viib
-- broneeringud otse lõppseisundisse, mida selle faili triger enam ei luba).
-- Täiendab 03_triggers.sql ja 04_functions.sql analüüsis leitud puudujääkide
-- järgi: broneeringu seisundi üleminekud, eksemplari määramise reeglid,
-- rendiperioodi muutmine ja broneeringu esitamine (f_submit_booking).
-- =====================================================================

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
    IF (OLD.booking_status_code, NEW.booking_status_code) NOT IN (
            ('DRAFT',     'SUBMITTED'),
            ('SUBMITTED', 'CONFIRMED'),
            ('SUBMITTED', 'REJECTED'),
            ('SUBMITTED', 'CANCELLED'),
            ('CONFIRMED', 'ISSUED'),
            ('CONFIRMED', 'CANCELLED'),
            ('ISSUED',    'RETURNED')) THEN
        RAISE EXCEPTION 'Broneeringu seisundit ei saa muuta: % -> %', OLD.booking_status_code, NEW.booking_status_code
            USING ERRCODE = 'check_violation';
    END IF;

    -- Esitada saab ainult täieliku ostukorvi: vähemalt üks rida, igal real eksemplar
    -- ja päevahind ning kõik mängud on aktiivsed.
    IF NEW.booking_status_code = 'SUBMITTED' THEN
        IF NOT EXISTS (SELECT 1 FROM booking_line WHERE booking_id = NEW.booking_id) THEN
            RAISE EXCEPTION 'Broneeringut % ei saa esitada: ostukorv on tühi', NEW.booking_id
                USING ERRCODE = 'check_violation';
        END IF;
        IF EXISTS (SELECT 1
                   FROM booking_line
                   INNER JOIN game ON game.game_id = booking_line.game_id
                   WHERE booking_line.booking_id = NEW.booking_id
                     AND (booking_line.game_unit_id IS NULL
                          OR booking_line.daily_price IS NULL
                          OR game.game_status_code <> 'ACTIVE')) THEN
            RAISE EXCEPTION 'Broneeringut % ei saa esitada: igal real peab olema aktiivse mängu eksemplar ja hind', NEW.booking_id
                USING ERRCODE = 'check_violation';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_status_transition() IS
'Broneeringu seisundi muutmise reeglid: 1) lubatud on ainult üleminekud koostamisel -> esitatud,
esitatud -> kinnitatud | tagasi lükatud | tühistatud, kinnitatud -> väljastatud | tühistatud,
väljastatud -> tagastatud; 2) esitada saab ainult broneeringu, millel on vähemalt üks rida ning igal
real aktiivse mängu eksemplar ja päevahind. Muul juhul katkestab andmemuudatuse.';

CREATE TRIGGER trg_booking_status_transition
    BEFORE UPDATE OF booking_status_code ON booking
    FOR EACH ROW
    WHEN (OLD.booking_status_code IS DISTINCT FROM NEW.booking_status_code)
    EXECUTE FUNCTION f_trg_booking_status_transition();

COMMENT ON TRIGGER trg_booking_status_transition ON booking IS
'Kontrollib broneeringu seisundi muutmisel, et üleminek on seisundidiagrammis lubatud ja et esitatav
broneering on täielik. Käivitub ainult siis, kui seisundi kood tegelikult muutub.';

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
    RAISE EXCEPTION 'Broneeringu % rendiperioodi saab muuta ainult enne esitamist', OLD.booking_id
        USING ERRCODE = 'check_violation';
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

CREATE OR REPLACE FUNCTION f_trg_booking_line_game_unit_same_game()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF NOT EXISTS (SELECT 1
                   FROM game_unit
                   WHERE game_unit_id = NEW.game_unit_id
                     AND game_id = NEW.game_id
                     AND game_unit_status_code = 'ACTIVE') THEN
        RAISE EXCEPTION 'Eksemplar % ei ole mängu % aktiivne eksemplar', NEW.game_unit_id, NEW.game_id
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END;
$$;

COMMENT ON FUNCTION f_trg_booking_line_game_unit_same_game() IS
'Ärireegel: broneeringu reale saab määrata ainult sama mängu aktiivse eksemplari (T37, T44).';

CREATE TRIGGER trg_booking_line_game_unit_same_game
    BEFORE INSERT OR UPDATE OF game_unit_id, game_id ON booking_line
    FOR EACH ROW
    WHEN (NEW.game_unit_id IS NOT NULL)
    EXECUTE FUNCTION f_trg_booking_line_game_unit_same_game();

COMMENT ON TRIGGER trg_booking_line_game_unit_same_game ON booking_line IS
'Kontrollib eksemplari määramisel, et eksemplar kuulub rea mängule ja on aktiivne.';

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
                     AND game_unit_id = NEW.game_unit_id) THEN
        RAISE EXCEPTION 'Broneeringu rida % ei puuduta eksemplari %', NEW.booking_line_id, NEW.game_unit_id
            USING ERRCODE = 'check_violation';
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

CREATE OR REPLACE FUNCTION f_submit_booking(
    p_booking_id  booking.booking_id%TYPE,
    p_app_user_id booking.app_user_id%TYPE)
RETURNS booking.booking_id%TYPE
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_rental_start booking.rental_start%TYPE;
    v_line_count   INTEGER;
    v_assigned     INTEGER;
BEGIN
    SELECT rental_start
    INTO v_rental_start
    FROM booking
    WHERE booking_id = p_booking_id
      AND app_user_id = p_app_user_id
      AND booking_status_code = 'DRAFT'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Kasutajal % pole ostukorvi %', p_app_user_id, p_booking_id
            USING ERRCODE = 'no_data_found';
    END IF;
    IF v_rental_start IS NULL THEN
        RAISE EXCEPTION 'Broneeringu % rendiperiood on määramata', p_booking_id
            USING ERRCODE = 'check_violation';
    END IF;
    IF v_rental_start < CURRENT_DATE THEN
        RAISE EXCEPTION 'Broneeringu % rendiperiood ei saa alata minevikus', p_booking_id
            USING ERRCODE = 'check_violation';
    END IF;

    SELECT count(*) INTO v_line_count FROM booking_line WHERE booking_id = p_booking_id;

    -- Igale reale vaba aktiivne eksemplar: sama mängu read ja vabad eksemplarid
    -- paaritatakse järjekorranumbri järgi.
    WITH line AS (
        SELECT booking_line_id,
               game_id,
               row_number() OVER (PARTITION BY game_id ORDER BY booking_line_id) AS rn
        FROM booking_line
        WHERE booking_id = p_booking_id),
    this_booking AS (
        SELECT rental_start, rental_end FROM booking WHERE booking_id = p_booking_id),
    free_unit AS (
        SELECT game_unit.game_unit_id,
               game_unit.game_id,
               row_number() OVER (PARTITION BY game_unit.game_id ORDER BY game_unit.game_unit_id) AS rn
        FROM game_unit
        CROSS JOIN this_booking
        WHERE game_unit.game_id IN (SELECT game_id FROM line)
          AND game_unit.game_unit_status_code = 'ACTIVE'
          AND NOT EXISTS (
              SELECT 1
              FROM booking_line AS other_line
              INNER JOIN booking AS other_booking ON other_booking.booking_id = other_line.booking_id
              WHERE other_line.game_unit_id = game_unit.game_unit_id
                AND other_booking.booking_status_code IN ('SUBMITTED', 'CONFIRMED', 'ISSUED')
                AND daterange(other_booking.rental_start, other_booking.rental_end, '[]')
                 && daterange(this_booking.rental_start, this_booking.rental_end, '[]')))
    UPDATE booking_line
    SET game_unit_id = free_unit.game_unit_id,
        daily_price = game.daily_price
    FROM line
    INNER JOIN free_unit ON free_unit.game_id = line.game_id AND free_unit.rn = line.rn
    INNER JOIN game ON game.game_id = line.game_id
    WHERE booking_line.booking_line_id = line.booking_line_id;

    GET DIAGNOSTICS v_assigned = ROW_COUNT;
    IF v_assigned < v_line_count THEN
        RAISE EXCEPTION 'Broneeringu % mängudele pole sellel perioodil piisavalt vabu eksemplare', p_booking_id
            USING ERRCODE = 'exclusion_violation';
    END IF;

    UPDATE booking
    SET booking_status_code = 'SUBMITTED',
        submitted_at = CURRENT_TIMESTAMP(0)
    WHERE booking_id = p_booking_id;

    RETURN p_booking_id;
END;
$$;

COMMENT ON FUNCTION f_submit_booking(booking.booking_id%TYPE, booking.app_user_id%TYPE) IS
'Andmebaasioperatsiooni leping "Esita broneering" (T37).
Eeltingimused: broneering on kasutaja ostukorv (koostamisel), rendiperiood on määratud ega alga
minevikus, igale reale leidub sama mängu aktiivne eksemplar, mis on kogu perioodi vaba.
Järeltingimus: igale reale on määratud eksemplar ja mängu kehtiv päevahind, broneering on esitatud ja
märgitud on esitamise aeg. Kui samal ajal võttis eksemplari teine tehing, katkestab triger
trg_booking_line_unit_overlap muudatuse veaga exclusion_violation. Tagastab broneeringu id.';

REVOKE EXECUTE ON FUNCTION f_submit_booking(booking.booking_id%TYPE, booking.app_user_id%TYPE) FROM PUBLIC;

COMMIT;
