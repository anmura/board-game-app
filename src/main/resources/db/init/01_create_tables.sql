-- =====================================================================
-- Lauamängude rent: PostgreSQL andmebaasi tabelid
-- Allikas: dokument "Lauamängude rent — andmebaasi tabelid ja kasutaja tegevused"
--
-- Nimetamine:
--   * tabelid ja vaated ainsuses, snake_case;
--   * põhitabeli primaarvõti = <tabel>_id (süsteem genereerib);
--   * klassifikaatori primaarvõti = <tabel>_code (sisestab inimene, ei genereerita);
--   * välisvõtme veerg = viidatava primaarvõtme veeru nimi; kui samale tabelile
--     on mitu viidet, lisatakse ette roll (created_by_app_user_id);
--   * sõltuv tabel algab ülemtabeli täisnimega (game_unit_status, app_user_status);
--   * kitsendused: pk_, ak_ (unikaalsus), fk_, chk_; indeksid: ix_.
-- Välisvõtmed:
--   * klassifikaatori koodile viitav välisvõti: ON UPDATE CASCADE (sisuline võti);
--   * kompositsioon: ON DELETE CASCADE;
--   * muudel juhtudel vaikimisi NO ACTION (kustutamine keelatakse).
--   * igal välisvõtme veerul on indeks, mille eesliide see veerg on (ix_ või võtme indeks).
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- Domeenid: andmete liigid koos ühiste omadustega.
-- NOT NULL on domeenis siis, kui kõik seda domeeni kasutavad veerud on kohustuslikud.
-- ---------------------------------------------------------------------

-- Klassifikaatori kood: ACTIVE, REPLACED
CREATE DOMAIN code_text AS VARCHAR(10) NOT NULL
    CONSTRAINT chk_code_text_format CHECK (VALUE ~ '^[A-Z0-9_]+$');

-- Halduri sisestatav kood: CATAN-EE, CATAN-003
CREATE DOMAIN identifier_text AS VARCHAR(20) NOT NULL
    CONSTRAINT chk_identifier_text_format CHECK (VALUE ~* '^[a-z0-9-]+$');

-- Lühike nimetus: klassifikaatori, sildi ja valiku nimetus
CREATE DOMAIN short_name AS VARCHAR(50) NOT NULL
    CONSTRAINT chk_short_name_not_empty CHECK (VALUE !~ '^[[:space:]]*$');

-- Isikunime osa. Perenimi on valikuline, sest kõigil inimestel pole perenime.
CREATE DOMAIN person_name AS VARCHAR(50)
    CONSTRAINT chk_person_name_not_empty CHECK (VALUE !~ '^[[:space:]]*$');

-- Vaba tekst ilma pikkuse piiranguta (kirjeldused, märkused, selgitused)
CREATE DOMAIN not_empty_text AS TEXT
    CONSTRAINT chk_not_empty_text_not_empty CHECK (VALUE !~ '^[[:space:]]*$');

-- Rahasumma eurodes (kogusumma, trahv).
-- PostgreSQL lubab NUMERIC-veergu ka erilise väärtuse 'NaN', mis on võrdlustes suurem kui iga arv
-- ja läbiks seega kontrolli VALUE >= 0; seetõttu keelatakse see eraldi. Lõpmatust ('Infinity')
-- ei saa täpsusega NUMERIC(8,2) veergu salvestada.
CREATE DOMAIN money_amount AS NUMERIC(8,2) NOT NULL DEFAULT 0
    CONSTRAINT chk_money_amount_not_nan CHECK (VALUE <> 'NaN')
    CONSTRAINT chk_money_amount_not_negative CHECK (VALUE >= 0);

-- Päevahind eurodes ('NaN' keelatakse samal põhjusel kui money_amount puhul)
CREATE DOMAIN daily_price_amount AS NUMERIC(8,2)
    CONSTRAINT chk_daily_price_amount_not_nan CHECK (VALUE <> 'NaN')
    CONSTRAINT chk_daily_price_amount_positive CHECK (VALUE > 0);

-- Rea registreerimise või viimase muutmise ajahetk (created_at, updated_at):
-- ajavööndiga, sekundi täpsusega. Piirid on Tallinna aja järgi, et suveaeg oleks arvestatud.
CREATE DOMAIN record_time AS TIMESTAMPTZ(0) NOT NULL DEFAULT CURRENT_TIMESTAMP(0)
    CONSTRAINT chk_record_time_range CHECK (
        VALUE >= '2025-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn'
        AND VALUE < '2101-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn');

-- Sündmuse ajahetk; 'infinity' = sündmust pole veel toimunud.
CREATE DOMAIN event_time AS TIMESTAMPTZ(0) NOT NULL DEFAULT 'infinity'
    CONSTRAINT chk_event_time_range CHECK (
        VALUE = 'infinity'
        OR (VALUE >= '2025-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn'
            AND VALUE < '2101-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn'));

-- Rendiperioodi päev
CREATE DOMAIN rental_date AS DATE
    CONSTRAINT chk_rental_date_range CHECK (VALUE >= '2025-01-01' AND VALUE < '2101-01-01');

-- Järjekorranumber loendis (mängu pildid, sildid, sildi valikud): 1, 2, 3, ...
CREATE DOMAIN sort_position AS SMALLINT NOT NULL
    CONSTRAINT chk_sort_position_positive CHECK (VALUE >= 1);

-- ---------------------------------------------------------------------
-- Klassifikaatorid (seisundid ja liigid)
-- Koodid sisestatakse failis 02_insert_classifiers.sql.
-- ---------------------------------------------------------------------

CREATE TABLE app_user_status (
    app_user_status_code code_text,
    app_user_status_name short_name,
    app_user_status_description not_empty_text,
    CONSTRAINT pk_app_user_status PRIMARY KEY (app_user_status_code)
) WITH (fillfactor = 95);
CREATE UNIQUE INDEX ak_app_user_status_name ON app_user_status (lower(app_user_status_name));

CREATE TABLE user_role (
    user_role_code   code_text,
    user_role_name short_name,
    user_role_description not_empty_text,
    CONSTRAINT pk_user_role PRIMARY KEY (user_role_code)
) WITH (fillfactor = 95);
CREATE UNIQUE INDEX ak_user_role_name ON user_role (lower(user_role_name));

CREATE TABLE game_status (
    game_status_code code_text,
    game_status_name short_name,
    game_status_description not_empty_text,
    CONSTRAINT pk_game_status PRIMARY KEY (game_status_code)
) WITH (fillfactor = 95);
CREATE UNIQUE INDEX ak_game_status_name ON game_status (lower(game_status_name));

CREATE TABLE tag_type (
    tag_type_code code_text,
    tag_type_name short_name,
    tag_type_description not_empty_text,
    CONSTRAINT pk_tag_type PRIMARY KEY (tag_type_code)
) WITH (fillfactor = 95);
CREATE UNIQUE INDEX ak_tag_type_name ON tag_type (lower(tag_type_name));

CREATE TABLE game_unit_status (
    game_unit_status_code code_text,
    game_unit_status_name short_name,
    game_unit_status_description not_empty_text,
    CONSTRAINT pk_game_unit_status PRIMARY KEY (game_unit_status_code)
) WITH (fillfactor = 95);
CREATE UNIQUE INDEX ak_game_unit_status_name ON game_unit_status (lower(game_unit_status_name));

CREATE TABLE game_unit_note_type (
    game_unit_note_type_code code_text,
    game_unit_note_type_name short_name,
    game_unit_note_type_description not_empty_text,
    CONSTRAINT pk_game_unit_note_type PRIMARY KEY (game_unit_note_type_code)
) WITH (fillfactor = 95);
CREATE UNIQUE INDEX ak_game_unit_note_type_name ON game_unit_note_type (lower(game_unit_note_type_name));

CREATE TABLE booking_status (
    booking_status_code code_text,
    booking_status_name short_name,
    booking_status_description not_empty_text,
    CONSTRAINT pk_booking_status PRIMARY KEY (booking_status_code)
) WITH (fillfactor = 95);
CREATE UNIQUE INDEX ak_booking_status_name ON booking_status (lower(booking_status_name));

-- ---------------------------------------------------------------------
-- Kasutajad
-- ---------------------------------------------------------------------

CREATE TABLE app_user (
    app_user_id          INTEGER GENERATED ALWAYS AS IDENTITY,
    app_user_status_code code_text DEFAULT 'UNVERIFIED',
    email                VARCHAR(254) NOT NULL,
    given_name           person_name,
    family_name          person_name,
    phone                VARCHAR(20),
    password_hash        VARCHAR(60) NOT NULL,
    created_at           record_time,
    updated_at           record_time,  -- profiili või seisundi viimane muutmine
    CONSTRAINT pk_app_user PRIMARY KEY (app_user_id),
    CONSTRAINT fk_app_user_app_user_status FOREIGN KEY (app_user_status_code)
        REFERENCES app_user_status (app_user_status_code) ON UPDATE CASCADE,
    -- bcrypt räsi koos soolaga, kulutegur vähemalt 12 (12-31),
    -- nt pgcrypto crypt(parool, gen_salt('bf', 12))
    CONSTRAINT chk_app_user_password_hash_bcrypt CHECK (
        password_hash ~* '^\$2[aby]\$(1[2-9]|2[0-9]|3[01])\$[./a-z0-9]{53}$'),
    -- Telefon: valikuline "+" ning vähemalt 7 numbrit või tühikut (ülempiir tuleb andmetüübist)
    CONSTRAINT chk_app_user_phone_format CHECK (phone ~ '^\+?[0-9][0-9 ]{5,}[0-9]$'),
    -- Kohalikus osas võib olla ka @ (jutumärkides), seega piiratakse ainult tühikuid.
    CONSTRAINT chk_app_user_email_format CHECK (email ~ '^[^[:space:]]+@[^[:space:]]+$'),
    -- Mõnel inimesel on ainult üks nimi; vähemalt üks nimeosa peab olema.
    CONSTRAINT chk_app_user_has_name CHECK (given_name IS NOT NULL OR family_name IS NOT NULL),
    CONSTRAINT chk_app_user_updated_at_not_before_created_at CHECK (updated_at >= created_at)
) WITH (fillfactor = 90);

-- E-post on unikaalne tõstutundetult (Mari@x.ee = mari@x.ee)
CREATE UNIQUE INDEX ak_app_user_email ON app_user (lower(email));
CREATE INDEX ix_app_user_app_user_status_code ON app_user (app_user_status_code);

CREATE TABLE role_assignment (
    app_user_id INTEGER NOT NULL,
    user_role_code   code_text,
    CONSTRAINT pk_role_assignment PRIMARY KEY (app_user_id, user_role_code),
    -- Kasutajat kustutatakse ainult siis, kui ta pole e-posti kinnitanud (T7);
    -- koos temaga kustuvad tema rollid.
    CONSTRAINT fk_role_assignment_app_user FOREIGN KEY (app_user_id)
        REFERENCES app_user (app_user_id) ON DELETE CASCADE,
    CONSTRAINT fk_role_assignment_user_role FOREIGN KEY (user_role_code)
        REFERENCES user_role (user_role_code) ON UPDATE CASCADE
) WITH (fillfactor = 90);
CREATE INDEX ix_role_assignment_user_role_code ON role_assignment (user_role_code);

-- ---------------------------------------------------------------------
-- Mängud ja sildid
-- ---------------------------------------------------------------------

CREATE TABLE game (
    game_id                INTEGER GENERATED ALWAYS AS IDENTITY,
    game_status_code       code_text DEFAULT 'PENDING',
    game_code              identifier_text,
    game_name              VARCHAR(100) NOT NULL,
    game_description       not_empty_text,
    daily_price            daily_price_amount NOT NULL,
    release_year           SMALLINT,
    created_at             record_time,
    updated_at             record_time,
    created_by_app_user_id INTEGER NOT NULL,
    updated_by_app_user_id INTEGER NOT NULL,
    -- Muutmislukk: haldur, kelle muutmisvorm on avatud, ja aeg, milleni lukk kehtib.
    edit_locked_by_app_user_id INTEGER,
    edit_locked_until      TIMESTAMPTZ(0),
    CONSTRAINT pk_game PRIMARY KEY (game_id),
    CONSTRAINT fk_game_game_status FOREIGN KEY (game_status_code)
        REFERENCES game_status (game_status_code) ON UPDATE CASCADE,
    CONSTRAINT fk_game_created_by_app_user FOREIGN KEY (created_by_app_user_id)
        REFERENCES app_user (app_user_id),
    CONSTRAINT fk_game_updated_by_app_user FOREIGN KEY (updated_by_app_user_id)
        REFERENCES app_user (app_user_id),
    CONSTRAINT fk_game_edit_locked_by_app_user FOREIGN KEY (edit_locked_by_app_user_id)
        REFERENCES app_user (app_user_id),
    CONSTRAINT chk_game_edit_lock_complete CHECK (
        (edit_locked_by_app_user_id IS NULL) = (edit_locked_until IS NULL)),
    CONSTRAINT chk_game_edit_locked_until_range CHECK (
        edit_locked_until >= '2025-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn'
        AND edit_locked_until < '2101-01-01 00:00:00'::TIMESTAMP AT TIME ZONE 'Europe/Tallinn'),
    CONSTRAINT chk_game_edit_locked_until_after_created_at CHECK (edit_locked_until > created_at),
    CONSTRAINT chk_game_game_name_not_empty CHECK (game_name !~ '^[[:space:]]*$'),
    CONSTRAINT chk_game_release_year_range CHECK (release_year BETWEEN 1900 AND 2100),
    CONSTRAINT chk_game_updated_at_not_before_created_at CHECK (updated_at >= created_at)
) WITH (fillfactor = 90);

CREATE UNIQUE INDEX ak_game_game_code ON game (lower(game_code));
CREATE INDEX ix_game_game_status_code ON game (game_status_code);
CREATE INDEX ix_game_created_by_app_user_id ON game (created_by_app_user_id);
CREATE INDEX ix_game_updated_by_app_user_id ON game (updated_by_app_user_id);
CREATE INDEX ix_game_edit_locked_by_app_user_id ON game (edit_locked_by_app_user_id);

-- Mängu pilt on mängu osa (kompositsioon).
CREATE TABLE game_photo (
    game_photo_id INTEGER GENERATED ALWAYS AS IDENTITY,
    game_id       INTEGER NOT NULL,
    image_url     VARCHAR(500) NOT NULL,
    caption       VARCHAR(200),
    sort_order    sort_position,
    CONSTRAINT pk_game_photo PRIMARY KEY (game_photo_id),
    -- DEFERRABLE: kontrollitakse lause lõpus, et piltide järjekorda saaks muuta ühe lausega.
    CONSTRAINT ak_game_photo_sort_order UNIQUE (game_id, sort_order) DEFERRABLE INITIALLY IMMEDIATE,
    -- Sama pilti ei lisata ühele mängule kaks korda.
    CONSTRAINT ak_game_photo_image_url UNIQUE (game_id, image_url),
    CONSTRAINT fk_game_photo_game FOREIGN KEY (game_id)
        REFERENCES game (game_id) ON DELETE CASCADE,
    CONSTRAINT chk_game_photo_image_url_protocol CHECK (image_url ~* '^https?://[^[:space:]]+$'),
    CONSTRAINT chk_game_photo_caption_not_empty CHECK (caption !~ '^[[:space:]]*$')
) WITH (fillfactor = 90);
-- Ühe mängu piltidel on erinevad allkirjad (tõstutundetult, äärmisi tühikuid arvestamata);
-- allkirjata pilte võib olla mitu.
CREATE UNIQUE INDEX ak_game_photo_caption ON game_photo (game_id, lower(btrim(caption)))
    WHERE caption IS NOT NULL;

CREATE TABLE tag (
    tag_id          INTEGER GENERATED ALWAYS AS IDENTITY,
    tag_type_code   code_text,
    tag_name        short_name,
    tag_description not_empty_text,
    is_required     BOOLEAN NOT NULL DEFAULT FALSE,
    is_multiple_choice BOOLEAN NOT NULL DEFAULT FALSE,
    sort_order      sort_position,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_tag PRIMARY KEY (tag_id),
    CONSTRAINT fk_tag_tag_type FOREIGN KEY (tag_type_code)
        REFERENCES tag_type (tag_type_code) ON UPDATE CASCADE,
    -- Lipu (FLAG) korral on mängul ülimalt üks valik.
    CONSTRAINT chk_tag_flag_not_multiple CHECK (tag_type_code <> 'FLAG' OR is_multiple_choice = FALSE)
) WITH (fillfactor = 90);
CREATE UNIQUE INDEX ak_tag_name ON tag (lower(tag_name));
CREATE INDEX ix_tag_tag_type_code ON tag (tag_type_code);

-- Sildi valik on sildi osa (kompositsioon): sildi kustutamisel kustuvad ka valikud (T24).
CREATE TABLE tag_option (
    tag_option_id INTEGER GENERATED ALWAYS AS IDENTITY,
    tag_id        INTEGER NOT NULL,
    tag_option_name short_name,
    sort_order    sort_position,
    is_active     BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT pk_tag_option PRIMARY KEY (tag_option_id),
    CONSTRAINT ak_tag_option_sort_order UNIQUE (tag_id, sort_order),   -- SCALE-sildil aste
    CONSTRAINT fk_tag_option_tag FOREIGN KEY (tag_id)
        REFERENCES tag (tag_id) ON DELETE CASCADE
) WITH (fillfactor = 90);
CREATE UNIQUE INDEX ak_tag_option_name ON tag_option (tag_id, lower(tag_option_name));

-- Seos mängu ja sildi valiku vahel. Rida kaotab mõtte, kui mäng või valik kustutatakse.
CREATE TABLE game_characteristic (
    game_id       INTEGER NOT NULL,
    tag_option_id INTEGER NOT NULL,
    CONSTRAINT pk_game_characteristic PRIMARY KEY (game_id, tag_option_id),
    CONSTRAINT fk_game_characteristic_game FOREIGN KEY (game_id)
        REFERENCES game (game_id) ON DELETE CASCADE,
    CONSTRAINT fk_game_characteristic_tag_option FOREIGN KEY (tag_option_id)
        REFERENCES tag_option (tag_option_id) ON DELETE CASCADE
);
CREATE INDEX ix_game_characteristic_tag_option_id ON game_characteristic (tag_option_id);

-- ---------------------------------------------------------------------
-- Mängude eksemplarid (füüsilised karbid)
-- ---------------------------------------------------------------------

CREATE TABLE game_unit (
    game_unit_id          INTEGER GENERATED ALWAYS AS IDENTITY,
    game_id               INTEGER NOT NULL,
    game_unit_status_code code_text DEFAULT 'INACTIVE',
    inventory_number      identifier_text,
    condition_note        not_empty_text,
    created_at            record_time,
    updated_at            record_time,  -- seisundi või seisukorra viimane muutmine
    CONSTRAINT pk_game_unit PRIMARY KEY (game_unit_id),
    CONSTRAINT fk_game_unit_game FOREIGN KEY (game_id)
        REFERENCES game (game_id),
    CONSTRAINT fk_game_unit_game_unit_status FOREIGN KEY (game_unit_status_code)
        REFERENCES game_unit_status (game_unit_status_code) ON UPDATE CASCADE,
    CONSTRAINT chk_game_unit_updated_at_not_before_created_at CHECK (updated_at >= created_at)
) WITH (fillfactor = 90);

CREATE UNIQUE INDEX ak_game_unit_inventory_number ON game_unit (lower(inventory_number));
CREATE INDEX ix_game_unit_game_id ON game_unit (game_id);
CREATE INDEX ix_game_unit_game_unit_status_code ON game_unit (game_unit_status_code);

-- ---------------------------------------------------------------------
-- Broneeringud
-- ---------------------------------------------------------------------

CREATE TABLE booking (
    booking_id          INTEGER GENERATED ALWAYS AS IDENTITY,
    app_user_id         INTEGER NOT NULL,                     -- broneerija
    booking_status_code code_text DEFAULT 'DRAFT',
    rental_start        rental_date,
    rental_end          rental_date,
    is_delivery         BOOLEAN NOT NULL DEFAULT FALSE,
    -- Kontrollitud liiasus: ridade hindade summa, mida hoiab ajakohasena triger.
    total_price         money_amount,
    -- Sündmuste ajahetked; 'infinity' = sündmust pole veel toimunud.
    submitted_at        event_time,   -- mängija esitas
    confirmed_at        event_time,   -- haldur kinnitas
    issued_at           event_time,   -- mängud anti üle
    returned_at         event_time,   -- mängud tagastati
    created_at          record_time,
    CONSTRAINT pk_booking PRIMARY KEY (booking_id),
    CONSTRAINT fk_booking_app_user FOREIGN KEY (app_user_id)
        REFERENCES app_user (app_user_id),
    CONSTRAINT fk_booking_booking_status FOREIGN KEY (booking_status_code)
        REFERENCES booking_status (booking_status_code) ON UPDATE CASCADE,
    CONSTRAINT chk_booking_rental_end_not_before_rental_start CHECK (rental_end >= rental_start),
    CONSTRAINT chk_booking_submitted_at_not_before_created_at CHECK (submitted_at >= created_at),
    -- Sündmused toimuvad järjekorras: esitamine -> kinnitamine -> üleandmine -> tagastamine.
    -- Kuna 'infinity' >= 'infinity', ei saa hilisem sündmus toimuda enne varasemat.
    CONSTRAINT chk_booking_confirmed_at_not_before_submitted_at CHECK (confirmed_at >= submitted_at),
    CONSTRAINT chk_booking_issued_at_not_before_confirmed_at CHECK (issued_at >= confirmed_at),
    CONSTRAINT chk_booking_returned_at_not_before_issued_at CHECK (returned_at >= issued_at),
    -- Seisund ja sündmuste ajahetked on kooskõlas.
    CONSTRAINT chk_booking_status_submitted_at CHECK (
        booking_status_code NOT IN ('SUBMITTED', 'CONFIRMED', 'ISSUED', 'RETURNED', 'REJECTED')
        OR submitted_at <> 'infinity'),
    CONSTRAINT chk_booking_status_confirmed_at CHECK (
        booking_status_code NOT IN ('CONFIRMED', 'ISSUED', 'RETURNED') OR confirmed_at <> 'infinity'),
    CONSTRAINT chk_booking_status_issued_at CHECK (
        booking_status_code NOT IN ('ISSUED', 'RETURNED') OR issued_at <> 'infinity'),
    CONSTRAINT chk_booking_status_returned_at CHECK (
        booking_status_code <> 'RETURNED' OR returned_at <> 'infinity'),
    -- Esitatud broneeringul on rendiperiood.
    CONSTRAINT chk_booking_submitted_has_rental_period CHECK (
        submitted_at = 'infinity' OR (rental_start IS NOT NULL AND rental_end IS NOT NULL)),
    -- Esitatud kättetoimetamisega broneeringu kogusumma on vähemalt 20 eurot.
    CONSTRAINT chk_booking_delivery_min_total_price CHECK (
        submitted_at = 'infinity' OR NOT is_delivery OR total_price >= 20)
) WITH (fillfactor = 90);

CREATE INDEX ix_booking_app_user_id ON booking (app_user_id);
CREATE INDEX ix_booking_booking_status_code ON booking (booking_status_code);
-- Kasutajal on ülimalt üks ostukorv.
CREATE UNIQUE INDEX ak_booking_one_draft_per_app_user ON booking (app_user_id)
    WHERE booking_status_code = 'DRAFT';

-- Broneeringu rida on broneeringu osa (kompositsioon): hüljatud ostukorvi kustutamisel kustuvad read (T40).
-- Broneeritakse konkreetne eksemplar: üks rida = üks eksemplar, mäng tuleb eksemplarist.
CREATE TABLE booking_line (
    booking_line_id INTEGER GENERATED ALWAYS AS IDENTITY,
    booking_id      INTEGER NOT NULL,
    game_unit_id    INTEGER NOT NULL,                         -- broneeritud eksemplar
    daily_price     daily_price_amount,                             -- mängu hind esitamise hetkel
    line_late_fee   money_amount,          -- arvutatakse tagastamisel
    CONSTRAINT pk_booking_line PRIMARY KEY (booking_line_id),
    -- Sama eksemplar on broneeringus ülimalt üks kord.
    CONSTRAINT ak_booking_line_game_unit_id UNIQUE (booking_id, game_unit_id),
    CONSTRAINT fk_booking_line_booking FOREIGN KEY (booking_id)
        REFERENCES booking (booking_id) ON DELETE CASCADE,
    -- Et eksemplar on aktiivne (T34, T44), kontrollib triger trg_booking_line_game_unit_active.
    CONSTRAINT fk_booking_line_game_unit FOREIGN KEY (game_unit_id)
        REFERENCES game_unit (game_unit_id)
) WITH (fillfactor = 90);

CREATE INDEX ix_booking_line_game_unit_id ON booking_line (game_unit_id);

-- Eksemplari märge on eksemplari hooldusajalugu. Märkustega eksemplari ei kustutata.
CREATE TABLE game_unit_note (
    game_unit_note_id        INTEGER GENERATED ALWAYS AS IDENTITY,
    game_unit_id             INTEGER NOT NULL,
    game_unit_note_type_code code_text,
    booking_line_id          INTEGER,                         -- rida, mille tagastamisel kahjustus avastati
    game_unit_note_description not_empty_text NOT NULL,
    created_at               record_time,
    CONSTRAINT pk_game_unit_note PRIMARY KEY (game_unit_note_id),
    -- Eksemplari kohta saab samal hetkel (sekundi täpsusega) lisada ühe märkuse.
    CONSTRAINT ak_game_unit_note_created_at UNIQUE (game_unit_id, created_at),
    CONSTRAINT fk_game_unit_note_game_unit FOREIGN KEY (game_unit_id)
        REFERENCES game_unit (game_unit_id),
    CONSTRAINT fk_game_unit_note_game_unit_note_type FOREIGN KEY (game_unit_note_type_code)
        REFERENCES game_unit_note_type (game_unit_note_type_code) ON UPDATE CASCADE,
    -- Et rida puudutab sama eksemplari, kontrollib triger trg_game_unit_note_same_game_unit.
    CONSTRAINT fk_game_unit_note_booking_line FOREIGN KEY (booking_line_id)
        REFERENCES booking_line (booking_line_id)
) WITH (fillfactor = 90);

CREATE INDEX ix_game_unit_note_game_unit_note_type_code ON game_unit_note (game_unit_note_type_code);
CREATE INDEX ix_game_unit_note_booking_line_id ON game_unit_note (booking_line_id);

COMMIT;
