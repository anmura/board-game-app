-- =====================================================================
-- Lauamängude rent: klassifikaatorite väärtused
-- Käivita pärast 01_create_tables.sql.
-- Koodid sisestab inimene (neid ei genereeri süsteem). Vaikimisi väärtused
-- tabelites viitavad koodidele UNVERIFIED, PENDING, INACTIVE ja DRAFT.
-- =====================================================================

BEGIN;

INSERT INTO app_user_status (app_user_status_code, app_user_status_name, app_user_status_description) VALUES
    ('UNVERIFIED',  'kinnitamata', 'Kasutaja on registreerunud, kuid pole e-posti aadressi kinnitanud'),
    ('ACTIVE',      'aktiivne',    'Kasutaja saab süsteemi siseneda'),
    ('BLOCKED',     'blokeeritud', 'Haldur on kasutaja blokeerinud'),
    ('CLOSED',      'suletud',     'Kasutaja on oma konto sulgenud');

INSERT INTO user_role (user_role_code, user_role_name, user_role_description) VALUES
    ('PLAYER', 'mängija', 'Saab mänge broneerida'),
    ('ADMIN',  'haldur',  'Haldab mänge, eksemplare, silte, broneeringuid ja kasutajaid');

INSERT INTO game_status (game_status_code, game_status_name, game_status_description) VALUES
    ('PENDING',  'ootel',         'Mäng on registreeritud, kuid pole veel kataloogis'),
    ('ACTIVE',   'aktiivne',      'Mäng on kataloogis nähtav ja broneeritav'),
    ('INACTIVE', 'mitteaktiivne', 'Mäng on ajutiselt kataloogist eemaldatud'),
    ('CLOSED',   'lõpetatud',     'Mängu enam ei pakuta');

INSERT INTO tag_type (tag_type_code, tag_type_name, tag_type_description) VALUES
    ('LIST',  'loend',  'Järjestamata valikud; mängul võib olla üks või mitu'),
    ('SCALE', 'skaala', 'Järjestatud astmed; mängul üks aste või astmete vahemik'),
    ('FLAG',  'lipp',   'Üks valik „Jah“; mängul on see või ei ole');

INSERT INTO game_unit_status (game_unit_status_code, game_unit_status_name, game_unit_status_description) VALUES
    ('INACTIVE', 'mitteaktiivne', 'Eksemplari ei saa broneerida'),
    ('ACTIVE',   'aktiivne',      'Eksemplari saab broneerida'),
    ('CLOSED',   'lõpetatud',     'Eksemplar on kasutusest kõrvaldatud');

INSERT INTO game_unit_note_type (game_unit_note_type_code, game_unit_note_type_name, game_unit_note_type_description) VALUES
    ('REPLACED',      'osa asendatud', 'Eksemplari osa on asendatud'),
    ('DAMAGE',        'kahjustus',     'Eksemplaril on avastatud kahjustus'),
    ('MISSING',       'puuduv osa',    'Eksemplarist puudub osa');

INSERT INTO booking_status (booking_status_code, booking_status_name, booking_status_description) VALUES
    ('DRAFT',     'koostamisel',    'Ostukorv, mida mängija veel koostab'),
    ('SUBMITTED', 'esitatud',       'Mängija on broneeringu esitanud'),
    ('CONFIRMED', 'kinnitatud',     'Haldur on broneeringu kinnitanud'),
    ('ISSUED',    'väljastatud',    'Mängud on mängijale üle antud'),
    ('RETURNED',  'tagastatud',     'Mängud on tagastatud'),
    ('REJECTED',  'tagasi lükatud', 'Haldur on broneeringu tagasi lükanud'),
    ('CANCELLED', 'tühistatud',     'Broneering on tühistatud');

COMMIT;
