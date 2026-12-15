-- =====================================================================
-- Lauamängude rent: algandmed ja testandmed
-- Käivita pärast 01-04 (vajab pgcrypto laiendust skeemis extensions).
-- Kõigi kasutajate parool: Parool123
-- Kuupäevad on suhtelised (CURRENT_DATE), et kalender, hilinenud
-- broneeringud ja tulevased broneeringud oleksid alati ajakohased.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Kasutajad ja rollid
-- ---------------------------------------------------------------------

INSERT INTO app_user (app_user_status_code, email, given_name, family_name, phone, password_hash, created_at)
VALUES ('ACTIVE', 'mari.tamm@lauamang.ee', 'Mari', 'Tamm', '+372 5123 4567',
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '90 days'),
       ('ACTIVE', 'jaan.kask@lauamang.ee', 'Jaan', 'Kask', '+372 5234 5678',
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '80 days'),
       ('ACTIVE', 'liis.mets@gmail.com', 'Liis', 'Mets', '+372 5345 6789',
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '60 days'),
       ('ACTIVE', 'karl.saar@gmail.com', 'Karl', 'Saar', '+372 5456 7890',
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '50 days'),
       ('ACTIVE', 'anna.lepp@hot.ee', 'Anna', 'Lepp', NULL,
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '40 days'),
       ('BLOCKED', 'peeter.pold@gmail.com', 'Peeter', 'Põld', '+372 5567 8901',
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '35 days'),
       ('CLOSED', 'toomas.oja@gmail.com', 'Toomas', 'Oja', NULL,
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '30 days'),
       ('UNVERIFIED', 'kristi.kuusk@gmail.com', 'Kristi', 'Kuusk', NULL,
        extensions.crypt('Parool123', extensions.gen_salt('bf', 12)), CURRENT_TIMESTAMP(0) - INTERVAL '2 days');

-- Kõik kasutajad on mängijad; Mari ja Jaan on lisaks haldurid.
INSERT INTO role_assignment (app_user_id, user_role_code)
SELECT app_user_id, 'PLAYER'
FROM app_user;

INSERT INTO role_assignment (app_user_id, user_role_code)
SELECT app_user_id, 'ADMIN'
FROM app_user
WHERE email IN ('mari.tamm@lauamang.ee', 'jaan.kask@lauamang.ee');

-- ---------------------------------------------------------------------
-- 2. Sildid ja valikud
-- ---------------------------------------------------------------------

INSERT INTO tag (tag_type_code, tag_name, tag_description, is_required, is_multiple_choice, sort_order)
VALUES ('LIST', 'Žanr', 'Mängu liik; mängul võib olla mitu žanri', TRUE, TRUE, 1),
       ('SCALE', 'Mängijate arv', 'Mitu mängijat saab korraga mängida (vahemik)', TRUE, TRUE, 2),
       ('SCALE', 'Raskusaste', 'Kui keeruline on reegleid õppida ja mängida', TRUE, FALSE, 3),
       ('SCALE', 'Mänguaeg', 'Ühe mängu tavaline kestus', FALSE, FALSE, 4),
       ('SCALE', 'Vanus', 'Soovitatav vanim alampiir', FALSE, FALSE, 5),
       ('FLAG', 'Lastele sobiv', 'Sobib mängimiseks koos lastega', FALSE, FALSE, 6),
       ('FLAG', 'Eesti keeles', 'Mängu reeglid ja materjalid on eesti keeles', FALSE, FALSE, 7),
       ('LIST', 'Hooaeg', 'Hooajaline teema (enam ei kasutata)', FALSE, FALSE, 8);

INSERT INTO tag_option (tag_id, tag_option_name, sort_order)
SELECT tag.tag_id, option_data.option_name, option_data.sort_order
FROM (VALUES ('Žanr', 'Strateegia', 1),
             ('Žanr', 'Perekonnamäng', 2),
             ('Žanr', 'Peomäng', 3),
             ('Žanr', 'Kooperatiivne', 4),
             ('Žanr', 'Kaardimäng', 5),
             ('Žanr', 'Sõnamäng', 6),
             ('Mängijate arv', '1', 1),
             ('Mängijate arv', '2', 2),
             ('Mängijate arv', '3', 3),
             ('Mängijate arv', '4', 4),
             ('Mängijate arv', '5', 5),
             ('Mängijate arv', '6+', 6),
             ('Raskusaste', 'Lihtne', 1),
             ('Raskusaste', 'Keskmine', 2),
             ('Raskusaste', 'Raske', 3),
             ('Mänguaeg', 'Kuni 30 min', 1),
             ('Mänguaeg', '30–60 min', 2),
             ('Mänguaeg', '60–120 min', 3),
             ('Mänguaeg', 'Üle 120 min', 4),
             ('Vanus', '6+', 1),
             ('Vanus', '8+', 2),
             ('Vanus', '10+', 3),
             ('Vanus', '12+', 4),
             ('Vanus', '14+', 5),
             ('Lastele sobiv', 'Jah', 1),
             ('Eesti keeles', 'Jah', 1),
             ('Hooaeg', 'Jõulud', 1)) AS option_data (tag_name, option_name, sort_order)
         INNER JOIN tag ON tag.tag_name = option_data.tag_name;

-- Pehme kustutamise näide: silt "Hooaeg" ei ole enam kasutusel.
UPDATE tag
SET is_active = FALSE
WHERE tag_name = 'Hooaeg';

-- ---------------------------------------------------------------------
-- 3. Mängud ja pildid
-- Mängud lisatakse ootel seisundis; seisundit muudetakse pärast siltide,
-- piltide ja eksemplaride lisamist (vt jaotis 4).
-- ---------------------------------------------------------------------

INSERT INTO game (game_code, game_name, game_description, daily_price, release_year, created_by_app_user_id,
                  updated_by_app_user_id, created_at, updated_at)
SELECT game_data.game_code,
       game_data.game_name,
       game_data.game_description,
       game_data.daily_price,
       game_data.release_year,
       admin_user.app_user_id,
       admin_user.app_user_id,
       CURRENT_TIMESTAMP(0) - INTERVAL '70 days', CURRENT_TIMESTAMP (0) - INTERVAL '70 days'
FROM (VALUES
    ('CATAN', 'Catani asustajad', 'Kauplemis- ja ehitusmäng, kus mängijad rajavad saarele asulaid ja teid.', 3.00, 1995), ('CARC', 'Carcassonne', 'Plaatide paigutamise mäng keskaegse Prantsusmaa maastikul.', 2.50, 2000), ('TTR-EU', 'Piletit, palun! Euroopa', 'Raudteeliinide ehitamise mäng Euroopa kaardil.', 3.50, 2005), ('DIXIT', 'Dixit', 'Fantaasiapiltidega jutustamis- ja äraarvamismäng.', 2.50, 2008), ('CODENAMES', 'Koodnimed', 'Meeskondlik sõnamäng, kus kapten vihjab ühe sõnaga.', 2.00, 2015), ('PANDEMIC', 'Pandeemia', 'Koostöömäng, kus mängijad peatavad nelja haiguse leviku.', 3.50, 2008), ('7WONDERS', '7 maailmaimet', 'Kaardimäng tsivilisatsiooni arendamisest kolme ajastu jooksul.', 4.00, 2010), ('AZUL', 'Azul', 'Mosaiigiplaatide kogumise ja paigutamise mäng.', 3.00, 2017), ('ALIAS', 'Alias', 'Seletamismäng: seleta sõna, ilma seda ennast ütlemata.', 2.00, 1989), ('TFM', 'Terraformeerides Marsi', 'Pikk strateegiamäng Marsi elamiskõlblikuks muutmisest.', 5.00, 2016), ('MONOPOLY', 'Monopol', 'Kinnisvaratehingute klassika.', 2.00, 1935), ('RISK', 'Risk', 'Maailma vallutamise strateegiamäng.', 2.50, 1959),
    -- Pooleli registreering: pilte ja silte pole, aktiveerida ei saa.
    ('WINGSPAN', 'Tiivad', NULL, 4.00, 2019)
    ) AS game_data (game_code, game_name, game_description, daily_price, release_year)
    CROSS JOIN (SELECT app_user_id FROM app_user WHERE email = 'mari.tamm@lauamang.ee') AS admin_user;

-- Pildid: Brain Games OÜ e-poe (brain-games.ee) tootepildid. Põhimängu puudumisel on RISK-il ja TFM-il
-- sama sarja teise väljaande pilt.
INSERT INTO game_photo (game_id, image_url, caption, sort_order)
SELECT game.game_id, photo_data.image_url, photo_data.caption, photo_data.sort_order
FROM (VALUES ('CATAN', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/catan-catan-5-6-mangija-mangulaiend-2025_67538860.webp?v=1783743214', 'Karp', 1),
             ('CATAN', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/catan-2025-2.webp?v=1781696809', 'Mängulaud', 2),
             ('CARC', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/carcassonne.webp?v=1781770741', 'Karp', 1),
             ('TTR-EU', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/ticket-to-ride-europe.webp?v=1781768522', 'Karp', 1),
             ('DIXIT', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/Dixit_9c2a96ba-06f3-4413-adfc-832fe3316562.webp?v=1793631296', 'Karp', 1),
             ('CODENAMES', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/codenames-ee.webp?v=1781770432', 'Karp', 1),
             ('PANDEMIC', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/Pandemic_74c1b9e5-3921-487b-816e-01b37004be59.webp?v=1792793014', 'Karp', 1),
             ('7WONDERS', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/7-wonders-ee.webp?v=1781771743', 'Karp', 1),
             ('AZUL', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/azul.webp?v=1781770995', 'Karp', 1),
             ('AZUL', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/azul-2.webp?v=1781770997', 'Plaadid', 2),
             ('ALIAS', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/Alias.webp?v=1781715124', 'Karp', 1),
             ('MONOPOLY', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/monopoly-classic.webp?v=1781787461', 'Karp', 1),
             ('RISK', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/risk-stranger-things.webp?v=1781749029', 'Karp', 1),
             ('TFM', 'https://cdn.shopify.com/s/files/1/0619/5721/0332/files/terraforming-mars-the-dice-game.webp?v=1781785099', 'Karp', 1)
         ) AS photo_data (game_code, image_url, caption, sort_order)
         INNER JOIN game ON game.game_code = photo_data.game_code;

-- Mängude sildi valikud (mängijate arv on vahemik, seega mitu valikut).
INSERT INTO game_characteristic (game_id, tag_option_id)
SELECT game.game_id, tag_option.tag_option_id
FROM (VALUES ('CATAN', 'Žanr', 'Strateegia'),
             ('CATAN', 'Žanr', 'Perekonnamäng'),
             ('CATAN', 'Mängijate arv', '3'),
             ('CATAN', 'Mängijate arv', '4'),
             ('CATAN', 'Raskusaste', 'Keskmine'),
             ('CATAN', 'Mänguaeg', '60–120 min'),
             ('CATAN', 'Vanus', '10+'),
             ('CATAN', 'Eesti keeles', 'Jah'),

             ('CARC', 'Žanr', 'Strateegia'),
             ('CARC', 'Žanr', 'Perekonnamäng'),
             ('CARC', 'Mängijate arv', '2'),
             ('CARC', 'Mängijate arv', '3'),
             ('CARC', 'Mängijate arv', '4'),
             ('CARC', 'Mängijate arv', '5'),
             ('CARC', 'Raskusaste', 'Lihtne'),
             ('CARC', 'Mänguaeg', '30–60 min'),
             ('CARC', 'Vanus', '8+'),
             ('CARC', 'Lastele sobiv', 'Jah'),

             ('TTR-EU', 'Žanr', 'Strateegia'),
             ('TTR-EU', 'Žanr', 'Perekonnamäng'),
             ('TTR-EU', 'Mängijate arv', '2'),
             ('TTR-EU', 'Mängijate arv', '3'),
             ('TTR-EU', 'Mängijate arv', '4'),
             ('TTR-EU', 'Mängijate arv', '5'),
             ('TTR-EU', 'Raskusaste', 'Lihtne'),
             ('TTR-EU', 'Mänguaeg', '30–60 min'),
             ('TTR-EU', 'Vanus', '8+'),
             ('TTR-EU', 'Eesti keeles', 'Jah'),

             ('DIXIT', 'Žanr', 'Peomäng'),
             ('DIXIT', 'Žanr', 'Kaardimäng'),
             ('DIXIT', 'Mängijate arv', '3'),
             ('DIXIT', 'Mängijate arv', '4'),
             ('DIXIT', 'Mängijate arv', '5'),
             ('DIXIT', 'Mängijate arv', '6+'),
             ('DIXIT', 'Raskusaste', 'Lihtne'),
             ('DIXIT', 'Mänguaeg', 'Kuni 30 min'),
             ('DIXIT', 'Vanus', '8+'),
             ('DIXIT', 'Lastele sobiv', 'Jah'),

             ('CODENAMES', 'Žanr', 'Peomäng'),
             ('CODENAMES', 'Žanr', 'Sõnamäng'),
             ('CODENAMES', 'Mängijate arv', '2'),
             ('CODENAMES', 'Mängijate arv', '3'),
             ('CODENAMES', 'Mängijate arv', '4'),
             ('CODENAMES', 'Mängijate arv', '5'),
             ('CODENAMES', 'Mängijate arv', '6+'),
             ('CODENAMES', 'Raskusaste', 'Lihtne'),
             ('CODENAMES', 'Mänguaeg', 'Kuni 30 min'),
             ('CODENAMES', 'Vanus', '12+'),
             ('CODENAMES', 'Eesti keeles', 'Jah'),

             ('PANDEMIC', 'Žanr', 'Kooperatiivne'),
             ('PANDEMIC', 'Žanr', 'Strateegia'),
             ('PANDEMIC', 'Mängijate arv', '2'),
             ('PANDEMIC', 'Mängijate arv', '3'),
             ('PANDEMIC', 'Mängijate arv', '4'),
             ('PANDEMIC', 'Raskusaste', 'Keskmine'),
             ('PANDEMIC', 'Mänguaeg', '30–60 min'),
             ('PANDEMIC', 'Vanus', '8+'),

             ('7WONDERS', 'Žanr', 'Strateegia'),
             ('7WONDERS', 'Žanr', 'Kaardimäng'),
             ('7WONDERS', 'Mängijate arv', '3'),
             ('7WONDERS', 'Mängijate arv', '4'),
             ('7WONDERS', 'Mängijate arv', '5'),
             ('7WONDERS', 'Mängijate arv', '6+'),
             ('7WONDERS', 'Raskusaste', 'Keskmine'),
             ('7WONDERS', 'Mänguaeg', '30–60 min'),
             ('7WONDERS', 'Vanus', '10+'),

             ('AZUL', 'Žanr', 'Perekonnamäng'),
             ('AZUL', 'Mängijate arv', '2'),
             ('AZUL', 'Mängijate arv', '3'),
             ('AZUL', 'Mängijate arv', '4'),
             ('AZUL', 'Raskusaste', 'Lihtne'),
             ('AZUL', 'Mänguaeg', '30–60 min'),
             ('AZUL', 'Vanus', '8+'),
             ('AZUL', 'Lastele sobiv', 'Jah'),

             ('ALIAS', 'Žanr', 'Peomäng'),
             ('ALIAS', 'Žanr', 'Sõnamäng'),
             ('ALIAS', 'Mängijate arv', '4'),
             ('ALIAS', 'Mängijate arv', '5'),
             ('ALIAS', 'Mängijate arv', '6+'),
             ('ALIAS', 'Raskusaste', 'Lihtne'),
             ('ALIAS', 'Mänguaeg', '30–60 min'),
             ('ALIAS', 'Vanus', '10+'),
             ('ALIAS', 'Eesti keeles', 'Jah'),

             -- Ootel mäng: Raskusaste on veel määramata, seega seda ei saa aktiveerida.
             ('TFM', 'Žanr', 'Strateegia'),
             ('TFM', 'Mängijate arv', '1'),
             ('TFM', 'Mängijate arv', '2'),
             ('TFM', 'Mängijate arv', '3'),
             ('TFM', 'Mängijate arv', '4'),
             ('TFM', 'Mängijate arv', '5'),

             ('MONOPOLY', 'Žanr', 'Perekonnamäng'),
             ('MONOPOLY', 'Mängijate arv', '2'),
             ('MONOPOLY', 'Mängijate arv', '3'),
             ('MONOPOLY', 'Mängijate arv', '4'),
             ('MONOPOLY', 'Mängijate arv', '5'),
             ('MONOPOLY', 'Mängijate arv', '6+'),
             ('MONOPOLY', 'Raskusaste', 'Lihtne'),
             ('MONOPOLY', 'Mänguaeg', 'Üle 120 min'),

             ('RISK', 'Žanr', 'Strateegia'),
             ('RISK', 'Mängijate arv', '2'),
             ('RISK', 'Mängijate arv', '3'),
             ('RISK', 'Mängijate arv', '4'),
             ('RISK', 'Mängijate arv', '5'),
             ('RISK', 'Mängijate arv', '6+'),
             ('RISK', 'Raskusaste', 'Keskmine'),
             ('RISK', 'Mänguaeg', 'Üle 120 min')) AS option_data (game_code, tag_name, option_name)
         INNER JOIN game ON game.game_code = option_data.game_code
         INNER JOIN tag ON tag.tag_name = option_data.tag_name
         INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id AND tag_option.tag_option_name = option_data.option_name;

-- ---------------------------------------------------------------------
-- 4. Eksemplarid ja märked
-- ---------------------------------------------------------------------

INSERT INTO game_unit (game_id, game_unit_status_code, inventory_number, condition_note, created_at, updated_at)
SELECT game.game_id,
       unit_data.status_code,
       unit_data.inventory_number,
       unit_data.condition_note,
       CURRENT_TIMESTAMP(0) - INTERVAL '65 days', CURRENT_TIMESTAMP (0) - INTERVAL '65 days'
FROM (VALUES
    ('CATAN', 'CATAN-001', 'ACTIVE', NULL), ('CATAN', 'CATAN-002', 'ACTIVE', NULL), ('CATAN', 'CATAN-003', 'INACTIVE', 'Puudub üks tee tükk, ootab asendust'), ('CARC', 'CARC-001', 'ACTIVE', NULL), ('TTR-EU', 'TTR-EU-001', 'ACTIVE', NULL), ('TTR-EU', 'TTR-EU-002', 'ACTIVE', NULL), ('DIXIT', 'DIXIT-001', 'ACTIVE', 'Karbi nurk veidi kulunud'), ('CODENAMES', 'CODENAMES-001', 'ACTIVE', NULL), ('PANDEMIC', 'PANDEMIC-001', 'ACTIVE', NULL), ('7WONDERS', '7WONDERS-001', 'ACTIVE', NULL), ('AZUL', 'AZUL-001', 'ACTIVE', NULL), ('AZUL', 'AZUL-002', 'ACTIVE', NULL), ('ALIAS', 'ALIAS-001', 'ACTIVE', NULL), ('MONOPOLY', 'MONOPOLY-001', 'ACTIVE', NULL), ('RISK', 'RISK-001', 'ACTIVE', 'Mängulaud rikutud, maha kantud'),
    -- Ootel mängu eksemplar: pärast siltide ja pildi lisamist saab mängu aktiveerida.
    ('WINGSPAN', 'WINGSPAN-001', 'ACTIVE', NULL)
    ) AS unit_data (game_code, inventory_number, status_code, condition_note)
    INNER JOIN game
ON game.game_code = unit_data.game_code;

-- Mängude seisundid seisundidiagrammi järgi (trigerid kontrollivad iga sammu).
-- Aktiveerimiseks on vaja kohustuslikke silte, pilti ja aktiivset eksemplari,
-- seetõttu muudetakse seisundeid pärast eksemplaride lisamist.
UPDATE game
SET game_status_code = 'ACTIVE'
WHERE game_code IN
      ('CATAN', 'CARC', 'TTR-EU', 'DIXIT', 'CODENAMES', 'PANDEMIC', '7WONDERS', 'AZUL', 'ALIAS', 'MONOPOLY', 'RISK');
UPDATE game
SET game_status_code = 'INACTIVE'
WHERE game_code IN ('MONOPOLY', 'RISK'); -- ajutiselt kataloogist väljas
-- Enam ei pakuta: lõpetamine (pehme kustutamine) lõpetab ka mängu eksemplari.
SELECT f_end_game(game_id, updated_by_app_user_id)
FROM game
WHERE game_code = 'RISK';
-- TFM ja WINGSPAN jäävad ootele (PENDING).

-- Muutmisluku näide: Mari avas TFM-i muutmisvormi kaks päeva tagasi ega salvestanud ega loobunud
-- (nt sulges akna). Lukk on aegunud, seega ei takista see mängu muutmist ega vormi avamist.
UPDATE game
SET edit_locked_by_app_user_id = updated_by_app_user_id,
    edit_locked_until = CURRENT_TIMESTAMP(0) - INTERVAL '2 days'
WHERE game_code = 'TFM';

-- Mängu jäänud eksemplar on ajutiselt kasutusest väljas.
UPDATE game_unit
SET game_unit_status_code = 'INACTIVE'
WHERE inventory_number = 'MONOPOLY-001';

-- Hooldusmärge, mis ei ole seotud broneeringuga.
INSERT INTO game_unit_note (game_unit_id, game_unit_note_type_code, game_unit_note_description, created_at)
SELECT game_unit_id, 'MISSING', 'Pärast inventuuri puudub üks tee tükk', CURRENT_TIMESTAMP(0) - INTERVAL '12 days'
FROM game_unit
WHERE inventory_number = 'CATAN-003';

-- ---------------------------------------------------------------------
-- 5. Broneeringud
-- Iga broneering luuakse ostukorvina (DRAFT), lisatakse read ja alles siis
-- viiakse lõppseisundisse: nii töötavad kogusumma triger ja kontrollid.
-- ---------------------------------------------------------------------

DO
$$
DECLARE
v_booking_id booking.booking_id%TYPE;
BEGIN
    -- 1) Liis: tagastatud õigel ajal; Dixiti karbil avastati kahjustus.
INSERT INTO booking (app_user_id, rental_start, rental_end, created_at)
SELECT app_user_id, CURRENT_DATE - 25, CURRENT_DATE - 22, CURRENT_TIMESTAMP(0) - INTERVAL '30 days'
FROM app_user
WHERE email = 'liis.mets@gmail.com'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number IN ('CATAN-001', 'DIXIT-001');

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'RETURNED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '28 days', confirmed_at = CURRENT_TIMESTAMP (0) - INTERVAL '27 days', issued_at = CURRENT_TIMESTAMP (0) - INTERVAL '25 days', returned_at = CURRENT_TIMESTAMP (0) - INTERVAL '22 days'
WHERE booking_id = v_booking_id;

INSERT INTO game_unit_note (game_unit_id, game_unit_note_type_code, booking_line_id, game_unit_note_description, created_at)
SELECT booking_line.game_unit_id,
       'DAMAGE',
       booking_line.booking_line_id,
       'Karbi nurk rebenenud, sisu korras',
       CURRENT_TIMESTAMP(0) - INTERVAL '22 days'
FROM booking_line INNER JOIN game_unit USING (game_unit_id)
WHERE booking_line.booking_id = v_booking_id AND game_unit.inventory_number = 'DIXIT-001';

-- 2) Karl: tagastatud 2 päeva hiljem, hilinemistasu 2 x päevahind.
INSERT INTO booking (app_user_id, rental_start, rental_end, created_at)
SELECT app_user_id, CURRENT_DATE - 15, CURRENT_DATE - 12, CURRENT_TIMESTAMP(0) - INTERVAL '18 days'
FROM app_user
WHERE email = 'karl.saar@gmail.com'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number = 'CARC-001';

UPDATE booking_line
SET line_late_fee = 2 * daily_price
WHERE booking_id = v_booking_id;

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'RETURNED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '17 days', confirmed_at = CURRENT_TIMESTAMP (0) - INTERVAL '16 days', issued_at = CURRENT_TIMESTAMP (0) - INTERVAL '15 days', returned_at = CURRENT_TIMESTAMP (0) - INTERVAL '10 days'
WHERE booking_id = v_booking_id;

-- 3) Anna: praegu väljastatud, kättetoimetamisega (summa >= 20 eurot).
INSERT INTO booking (app_user_id, rental_start, rental_end, is_delivery, created_at)
SELECT app_user_id, CURRENT_DATE - 2, CURRENT_DATE + 3, TRUE, CURRENT_TIMESTAMP(0) - INTERVAL '6 days'
FROM app_user
WHERE email = 'anna.lepp@hot.ee'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number IN ('PANDEMIC-001', '7WONDERS-001');

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'ISSUED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '5 days', confirmed_at = CURRENT_TIMESTAMP (0) - INTERVAL '4 days', issued_at = CURRENT_TIMESTAMP (0) - INTERVAL '2 days'
WHERE booking_id = v_booking_id;

-- 4) Karl: väljastatud ja hilinenud (rendiperiood lõppes eile).
INSERT INTO booking (app_user_id, rental_start, rental_end, created_at)
SELECT app_user_id, CURRENT_DATE - 6, CURRENT_DATE - 1, CURRENT_TIMESTAMP(0) - INTERVAL '9 days'
FROM app_user
WHERE email = 'karl.saar@gmail.com'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number = 'TTR-EU-001';

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'ISSUED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '8 days', confirmed_at = CURRENT_TIMESTAMP (0) - INTERVAL '7 days', issued_at = CURRENT_TIMESTAMP (0) - INTERVAL '6 days'
WHERE booking_id = v_booking_id;

-- 5) Liis: kinnitatud tulevane broneering, sama mängu kaks eksemplari.
INSERT INTO booking (app_user_id, rental_start, rental_end, created_at)
SELECT app_user_id, CURRENT_DATE + 5, CURRENT_DATE + 7, CURRENT_TIMESTAMP(0) - INTERVAL '3 days'
FROM app_user
WHERE email = 'liis.mets@gmail.com'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number IN ('CATAN-001', 'CATAN-002');

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'CONFIRMED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '2 days', confirmed_at = CURRENT_TIMESTAMP (0) - INTERVAL '1 day'
WHERE booking_id = v_booking_id;

-- 6) Anna: esitatud, ootab halduri kinnitust.
INSERT INTO booking (app_user_id, rental_start, rental_end, created_at)
SELECT app_user_id, CURRENT_DATE + 10, CURRENT_DATE + 12, CURRENT_TIMESTAMP(0) - INTERVAL '1 day'
FROM app_user
WHERE email = 'anna.lepp@hot.ee'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number = 'AZUL-001';

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'SUBMITTED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '12 hours'
WHERE booking_id = v_booking_id;

-- 7) Liis: haldur lükkas tagasi.
INSERT INTO booking (app_user_id, rental_start, rental_end, created_at)
SELECT app_user_id, CURRENT_DATE - 8, CURRENT_DATE - 7, CURRENT_TIMESTAMP(0) - INTERVAL '14 days'
FROM app_user
WHERE email = 'liis.mets@gmail.com'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number = 'ALIAS-001';

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'REJECTED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '13 days'
WHERE booking_id = v_booking_id;

-- 8) Karl: tühistas ise.
INSERT INTO booking (app_user_id, rental_start, rental_end, created_at)
SELECT app_user_id, CURRENT_DATE + 3, CURRENT_DATE + 4, CURRENT_TIMESTAMP(0) - INTERVAL '4 days'
FROM app_user
WHERE email = 'karl.saar@gmail.com'
    RETURNING booking_id
INTO v_booking_id;

INSERT INTO booking_line (booking_id, game_unit_id, daily_price)
SELECT v_booking_id, game_unit.game_unit_id, game.daily_price
FROM game_unit
         INNER JOIN game USING (game_id)
WHERE game_unit.inventory_number = 'CODENAMES-001';

UPDATE booking
SET total_price = (SELECT coalesce(sum(booking_line.daily_price), 0) FROM booking_line
                   WHERE booking_line.booking_id = v_booking_id) * (rental_end - rental_start + 1),
    booking_status_code = 'CANCELLED',
    submitted_at        = CURRENT_TIMESTAMP(0) - INTERVAL '3 days'
WHERE booking_id = v_booking_id;
END;
$$;

-- 9) Liis: praegune ostukorv (eksemplari ja hinda veel pole).
INSERT INTO booking (app_user_id, rental_start, rental_end)
SELECT app_user_id, CURRENT_DATE + 14, CURRENT_DATE + 16
FROM app_user
WHERE email = 'liis.mets@gmail.com';

INSERT INTO booking_line (booking_id, game_unit_id)
SELECT booking.booking_id, game_unit.game_unit_id
FROM booking
         INNER JOIN app_user USING (app_user_id)
         CROSS JOIN game_unit
WHERE app_user.email = 'liis.mets@gmail.com'
  AND booking.booking_status_code = 'DRAFT'
  AND game_unit.inventory_number IN ('CODENAMES-001', 'AZUL-002');

-- 10) Karl: hüljatud ostukorv (loodud 20 päeva tagasi, T40 kustutab selle).
INSERT INTO booking (app_user_id, created_at)
SELECT app_user_id, CURRENT_TIMESTAMP(0) - INTERVAL '20 days'
FROM app_user
WHERE email = 'karl.saar@gmail.com';

INSERT INTO booking_line (booking_id, game_unit_id)
SELECT booking.booking_id, game_unit.game_unit_id
FROM booking
         INNER JOIN app_user USING (app_user_id)
         CROSS JOIN game_unit
WHERE app_user.email = 'karl.saar@gmail.com'
  AND booking.booking_status_code = 'DRAFT'
  AND game_unit.inventory_number = 'DIXIT-001';

COMMIT;
