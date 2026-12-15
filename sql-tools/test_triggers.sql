-- =====================================================================
-- Ülesanne 9: trigerite testimise laused (dokumendi jaoks).
-- Iga stsenaarium on eraldi tagasirullitavas transaktsiooniplokis, nii et
-- testandmed (05_sample_data.sql) pärast testimist ei muutu.
-- "Peab ebaõnnestuma" plokis katkestab triger lause; järgnev ROLLBACK
-- lõpetab katkestatud transaktsiooni. "Peab õnnestuma" plokis kuvab SELECT
-- muudatuse tulemuse enne tagasirullimist.
--
-- Testandmete seis, millele stsenaariumid tuginevad:
--   CARC     aktiivne, tulevikus algavaid broneeringuid pole
--   CATAN    aktiivne, kinnitatud broneering algab 5 päeva pärast
--   MONOPOLY mitteaktiivne
--   RISK     lõpetatud (pehmelt kustutatud)
--   WINGSPAN ootel: on aktiivne eksemplar, pole pilti ega silte
--   TFM      ootel: on pilt, pole eksemplari
--   Mari ja Jaan on aktiivsed haldurid, Liis on ainult mängija.
--   Silt "Hooaeg" on mitteaktiivne, "Raskusaste" on ühe valikuga silt.
-- =====================================================================

-- ---------------------------------------------------------------------
-- trg_game_status_transition: lubatud on ainult seisundidiagrammi üleminekud
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: aktiivne -> ootel pole lubatud.
START TRANSACTION;
UPDATE game SET game_status_code = 'PENDING' WHERE game_code = 'CARC';
ROLLBACK;

-- Peab ebaõnnestuma: mitteaktiivne -> ootel pole lubatud.
START TRANSACTION;
UPDATE game SET game_status_code = 'PENDING' WHERE game_code = 'MONOPOLY';
ROLLBACK;

-- Peab õnnestuma: aktiivne -> mitteaktiivne -> aktiivne.
START TRANSACTION;
UPDATE game SET game_status_code = 'INACTIVE' WHERE game_code = 'CARC';
UPDATE game SET game_status_code = 'ACTIVE' WHERE game_code = 'CARC';
SELECT game_code, game_status_code FROM game WHERE game_code = 'CARC';
ROLLBACK;

-- Peab õnnestuma: ootel -> lõpetatud.
START TRANSACTION;
UPDATE game SET game_status_code = 'CLOSED' WHERE game_code = 'TFM';
SELECT game_code, game_status_code FROM game WHERE game_code = 'TFM';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_insert_pending: uus mäng peab olema ootel
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: mängu lisamine aktiivsena.
START TRANSACTION;
INSERT INTO game (game_code, game_status_code, game_name, daily_price, created_by_app_user_id,
                  updated_by_app_user_id)
SELECT 'TEST-1', 'ACTIVE', 'Testmäng', 2.00, app_user_id, app_user_id
FROM app_user WHERE email = 'mari.tamm@lauamang.ee';
ROLLBACK;

-- Peab õnnestuma: mängu lisamine ootel seisundis (vaikimisi väärtus).
START TRANSACTION;
INSERT INTO game (game_code, game_name, daily_price, created_by_app_user_id, updated_by_app_user_id)
SELECT 'TEST-1', 'Testmäng', 2.00, app_user_id, app_user_id
FROM app_user WHERE email = 'mari.tamm@lauamang.ee';
SELECT game_code, game_status_code FROM game WHERE game_code = 'TEST-1';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_editor_admin: mängu registreerib ja muudab aktiivne haldur
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: registreerija on mängija, mitte haldur.
START TRANSACTION;
INSERT INTO game (game_code, game_name, daily_price, created_by_app_user_id, updated_by_app_user_id)
SELECT 'TEST-2', 'Testmäng', 2.00, app_user_id, app_user_id
FROM app_user WHERE email = 'liis.mets@gmail.com';
ROLLBACK;

-- Peab ebaõnnestuma: muutjaks määratakse mängija.
START TRANSACTION;
UPDATE game
SET updated_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'liis.mets@gmail.com')
WHERE game_code = 'CARC';
ROLLBACK;

-- Peab õnnestuma: muutjaks määratakse teine aktiivne haldur.
START TRANSACTION;
UPDATE game
SET updated_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'jaan.kask@lauamang.ee')
WHERE game_code = 'CARC';
SELECT game_code, updated_by_app_user_id FROM game WHERE game_code = 'CARC';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_edit_locked: kui mängu muutmisvorm on ühel halduril avatud,
-- siis teised haldurid mängu muuta ei saa
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: Mari avas CARC muutmisvormi (lukk), Jaan muudab mängu hinda.
START TRANSACTION;
UPDATE game
SET edit_locked_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'mari.tamm@lauamang.ee'),
    edit_locked_until = CURRENT_TIMESTAMP(0) + INTERVAL '15 minutes'
WHERE game_code = 'CARC';
UPDATE game
SET daily_price = daily_price + 1,
    updated_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'jaan.kask@lauamang.ee')
WHERE game_code = 'CARC';
ROLLBACK;

-- Peab õnnestuma: luku omanik Mari muudab mängu ise.
START TRANSACTION;
UPDATE game
SET edit_locked_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'mari.tamm@lauamang.ee'),
    edit_locked_until = CURRENT_TIMESTAMP(0) + INTERVAL '15 minutes'
WHERE game_code = 'CARC';
UPDATE game
SET daily_price = daily_price + 1,
    updated_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'mari.tamm@lauamang.ee')
WHERE game_code = 'CARC';
SELECT game_code, daily_price FROM game WHERE game_code = 'CARC';
ROLLBACK;

-- Peab õnnestuma: Mari lukk on aegunud, Jaan saab mängu muuta.
START TRANSACTION;
UPDATE game
SET edit_locked_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'mari.tamm@lauamang.ee'),
    edit_locked_until = CURRENT_TIMESTAMP(0) - INTERVAL '1 minute'
WHERE game_code = 'CARC';
UPDATE game
SET daily_price = daily_price + 1,
    updated_by_app_user_id = (SELECT app_user_id FROM app_user WHERE email = 'jaan.kask@lauamang.ee')
WHERE game_code = 'CARC';
SELECT game_code, daily_price FROM game WHERE game_code = 'CARC';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_activation_photo, trg_game_activation_active_unit,
-- trg_game_activation_required_tags: aktiveerimise eeltingimused
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma (trg_game_activation_photo): WINGSPAN-il pole pilti.
START TRANSACTION;
UPDATE game SET game_status_code = 'ACTIVE' WHERE game_code = 'WINGSPAN';
ROLLBACK;

-- Peab ebaõnnestuma (trg_game_activation_active_unit): TFM-il pole aktiivset eksemplari.
START TRANSACTION;
UPDATE game SET game_status_code = 'ACTIVE' WHERE game_code = 'TFM';
ROLLBACK;

-- Peab ebaõnnestuma (trg_game_activation_required_tags): pilt on lisatud, kuid kohustuslike
-- siltide valikud puuduvad.
START TRANSACTION;
INSERT INTO game_photo (game_id, image_url, caption, sort_order)
SELECT game_id, 'https://example.com/tiivad.webp', 'Karp', 1
FROM game WHERE game_code = 'WINGSPAN';
UPDATE game SET game_status_code = 'ACTIVE' WHERE game_code = 'WINGSPAN';
ROLLBACK;

-- Peab õnnestuma: pilt ja kõigi kohustuslike siltide (Žanr, Mängijate arv, Raskusaste) valikud
-- on olemas, aktiivne eksemplar samuti.
START TRANSACTION;
INSERT INTO game_photo (game_id, image_url, caption, sort_order)
SELECT game_id, 'https://example.com/tiivad.webp', 'Karp', 1
FROM game WHERE game_code = 'WINGSPAN';
INSERT INTO game_characteristic (game_id, tag_option_id)
SELECT game.game_id, tag_option.tag_option_id
FROM (VALUES ('Žanr', 'Strateegia'),
             ('Mängijate arv', '2'),
             ('Raskusaste', 'Keskmine')) AS option_data (tag_name, option_name)
INNER JOIN tag ON tag.tag_name = option_data.tag_name
INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id
                     AND tag_option.tag_option_name = option_data.option_name
CROSS JOIN game
WHERE game.game_code = 'WINGSPAN';
UPDATE game SET game_status_code = 'ACTIVE' WHERE game_code = 'WINGSPAN';
SELECT game_code, game_status_code FROM game WHERE game_code = 'WINGSPAN';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_no_future_bookings: tulevikus algavate broneeringutega mängu
-- ei saa muuta mitteaktiivseks ega lõpetada
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: CATAN-i eksemplaridel on kinnitatud tulevane broneering.
START TRANSACTION;
UPDATE game SET game_status_code = 'INACTIVE' WHERE game_code = 'CATAN';
ROLLBACK;

-- Peab ebaõnnestuma: sama lõpetamisel.
START TRANSACTION;
UPDATE game SET game_status_code = 'CLOSED' WHERE game_code = 'CATAN';
ROLLBACK;

-- Peab õnnestuma: CARC-il tulevasi broneeringuid pole.
START TRANSACTION;
UPDATE game SET game_status_code = 'CLOSED' WHERE game_code = 'CARC';
SELECT game_code, game_status_code FROM game WHERE game_code = 'CARC';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_closed_immutable: lõpetatud mängu ei saa muuta
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: lõpetatud mängu nime muutmine.
START TRANSACTION;
UPDATE game SET game_name = 'Risk 2' WHERE game_code = 'RISK';
ROLLBACK;

-- Peab ebaõnnestuma: lõpetatud mängu taasaktiveerimine.
START TRANSACTION;
UPDATE game SET game_status_code = 'ACTIVE' WHERE game_code = 'RISK';
ROLLBACK;

-- Peab õnnestuma (triger ei käivitu): mitte-lõpetatud mängu nime muutmine.
START TRANSACTION;
UPDATE game SET game_name = 'Carcassonne (uus väljaanne)' WHERE game_code = 'CARC';
SELECT game_code, game_name FROM game WHERE game_code = 'CARC';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_code_pending_only: mängu koodi saab muuta ainult ootel mängul
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: aktiivse mängu koodi muutmine.
START TRANSACTION;
UPDATE game SET game_code = 'CARC-2' WHERE game_code = 'CARC';
ROLLBACK;

-- Peab õnnestuma: ootel mängu koodi muutmine.
START TRANSACTION;
UPDATE game SET game_code = 'WINGSPAN-EE' WHERE game_code = 'WINGSPAN';
SELECT game_code, game_status_code FROM game WHERE game_code = 'WINGSPAN-EE';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_soft_delete_only: mängu ei saa kustutada (ainult pehme kustutamine)
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: ka ootel mängu kustutamine.
START TRANSACTION;
DELETE FROM game WHERE game_code = 'WINGSPAN';
ROLLBACK;

-- Peab ebaõnnestuma: lausetaseme triger keelab ka lause, mis ei leia ühtki rida.
START TRANSACTION;
DELETE FROM game WHERE game_code = 'POLE-OLEMAS';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_photo_closed_game, trg_game_characteristic_closed_game,
-- trg_game_unit_closed_game: lõpetatud mängu osi ei saa muuta
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: lõpetatud mängule pildi lisamine.
START TRANSACTION;
INSERT INTO game_photo (game_id, image_url, caption, sort_order)
SELECT game_id, 'https://example.com/risk.webp', 'Mängulaud', 2
FROM game WHERE game_code = 'RISK';
ROLLBACK;

-- Peab ebaõnnestuma: lõpetatud mängu pildi eemaldamine.
START TRANSACTION;
DELETE FROM game_photo
WHERE game_id = (SELECT game_id FROM game WHERE game_code = 'RISK');
ROLLBACK;

-- Peab õnnestuma: aktiivsele mängule pildi lisamine.
START TRANSACTION;
INSERT INTO game_photo (game_id, image_url, caption, sort_order)
SELECT game_id, 'https://example.com/carcassonne.webp', 'Mängulaud', 2
FROM game WHERE game_code = 'CARC';
SELECT game_id, image_url, sort_order
FROM game_photo WHERE game_id = (SELECT game_id FROM game WHERE game_code = 'CARC');
ROLLBACK;

-- Peab ebaõnnestuma: lõpetatud mängule sildi valiku lisamine.
START TRANSACTION;
INSERT INTO game_characteristic (game_id, tag_option_id)
SELECT game.game_id, tag_option.tag_option_id
FROM game
CROSS JOIN tag_option
INNER JOIN tag ON tag.tag_id = tag_option.tag_id
WHERE game.game_code = 'RISK' AND tag.tag_name = 'Vanus' AND tag_option.tag_option_name = '10+';
ROLLBACK;

-- Peab ebaõnnestuma: lõpetatud mängule eksemplari lisamine.
START TRANSACTION;
INSERT INTO game_unit (game_id, game_unit_status_code, inventory_number)
SELECT game_id, 'ACTIVE', 'RISK-002'
FROM game WHERE game_code = 'RISK';
ROLLBACK;

-- Peab ebaõnnestuma: lõpetatud mängu eksemplari taasavamine.
START TRANSACTION;
UPDATE game_unit SET game_unit_status_code = 'ACTIVE' WHERE inventory_number = 'RISK-001';
ROLLBACK;

-- Peab õnnestuma: aktiivsele mängule eksemplari lisamine.
START TRANSACTION;
INSERT INTO game_unit (game_id, game_unit_status_code, inventory_number)
SELECT game_id, 'ACTIVE', 'CARC-002'
FROM game WHERE game_code = 'CARC';
SELECT inventory_number, game_unit_status_code FROM game_unit WHERE inventory_number = 'CARC-002';
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_characteristic_active_option: mängule saab määrata ainult
-- aktiivse sildi aktiivse valiku
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: silt "Hooaeg" on mitteaktiivne.
START TRANSACTION;
INSERT INTO game_characteristic (game_id, tag_option_id)
SELECT game.game_id, tag_option.tag_option_id
FROM game
CROSS JOIN tag_option
INNER JOIN tag ON tag.tag_id = tag_option.tag_id
WHERE game.game_code = 'CARC' AND tag.tag_name = 'Hooaeg' AND tag_option.tag_option_name = 'Jõulud';
ROLLBACK;

-- Peab õnnestuma: aktiivse sildi aktiivne valik.
START TRANSACTION;
INSERT INTO game_characteristic (game_id, tag_option_id)
SELECT game.game_id, tag_option.tag_option_id
FROM game
CROSS JOIN tag_option
INNER JOIN tag ON tag.tag_id = tag_option.tag_id
WHERE game.game_code = 'CARC' AND tag.tag_name = 'Eesti keeles' AND tag_option.tag_option_name = 'Jah';
SELECT game_id, tag_option_id
FROM game_characteristic WHERE game_id = (SELECT game_id FROM game WHERE game_code = 'CARC');
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_characteristic_single_choice: ühe valikuga sildil on mängul
-- ülimalt üks valik
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: CARC-il on Raskusaste "Lihtne", teist raskusastet lisada ei saa.
START TRANSACTION;
INSERT INTO game_characteristic (game_id, tag_option_id)
SELECT game.game_id, tag_option.tag_option_id
FROM game
CROSS JOIN tag_option
INNER JOIN tag ON tag.tag_id = tag_option.tag_id
WHERE game.game_code = 'CARC' AND tag.tag_name = 'Raskusaste' AND tag_option.tag_option_name = 'Keskmine';
ROLLBACK;

-- Peab õnnestuma: mitme valikuga sildile (Žanr) lisavaliku lisamine.
START TRANSACTION;
INSERT INTO game_characteristic (game_id, tag_option_id)
SELECT game.game_id, tag_option.tag_option_id
FROM game
CROSS JOIN tag_option
INNER JOIN tag ON tag.tag_id = tag_option.tag_id
WHERE game.game_code = 'CARC' AND tag.tag_name = 'Žanr' AND tag_option.tag_option_name = 'Peomäng';
SELECT game_id, tag_option_id
FROM game_characteristic WHERE game_id = (SELECT game_id FROM game WHERE game_code = 'CARC');
ROLLBACK;

-- ---------------------------------------------------------------------
-- trg_game_characteristic_required_tag: aktiivselt mängult ei saa eemaldada
-- kohustusliku sildi viimast valikut. Kontroll toimub kohe lause lõpus.
-- ---------------------------------------------------------------------

-- Peab ebaõnnestuma: aktiivselt CARC-ilt eemaldatakse ainus raskusaste.
START TRANSACTION;
DELETE FROM game_characteristic
USING tag_option, tag
WHERE game_characteristic.game_id = (SELECT game_id FROM game WHERE game_code = 'CARC')
  AND tag_option.tag_option_id = game_characteristic.tag_option_id
  AND tag.tag_id = tag_option.tag_id
  AND tag.tag_name = 'Raskusaste';
ROLLBACK;

-- Peab õnnestuma: raskusaste asendatakse teisega (UPDATE asendab vana valiku uuega).
START TRANSACTION;
UPDATE game_characteristic
SET tag_option_id = (SELECT tag_option.tag_option_id
                     FROM tag_option
                     INNER JOIN tag ON tag.tag_id = tag_option.tag_id
                     WHERE tag.tag_name = 'Raskusaste' AND tag_option.tag_option_name = 'Keskmine')
FROM tag_option, tag
WHERE game_characteristic.game_id = (SELECT game_id FROM game WHERE game_code = 'CARC')
  AND tag_option.tag_option_id = game_characteristic.tag_option_id
  AND tag.tag_id = tag_option.tag_id
  AND tag.tag_name = 'Raskusaste';
SELECT game_id, tag_option_id
FROM game_characteristic WHERE game_id = (SELECT game_id FROM game WHERE game_code = 'CARC');
ROLLBACK;

-- Peab õnnestuma: mitteaktiivselt MONOPOLY-lt võib kohustusliku sildi valiku eemaldada.
START TRANSACTION;
DELETE FROM game_characteristic
USING tag_option, tag
WHERE game_characteristic.game_id = (SELECT game_id FROM game WHERE game_code = 'MONOPOLY')
  AND tag_option.tag_option_id = game_characteristic.tag_option_id
  AND tag.tag_id = tag_option.tag_id
  AND tag.tag_name = 'Raskusaste';
SELECT game_id, tag_option_id
FROM game_characteristic WHERE game_id = (SELECT game_id FROM game WHERE game_code = 'MONOPOLY');
ROLLBACK;

-- Peab õnnestuma: mittekohustusliku sildi (Mänguaeg) valiku eemaldamine aktiivselt mängult.
START TRANSACTION;
DELETE FROM game_characteristic
USING tag_option, tag
WHERE game_characteristic.game_id = (SELECT game_id FROM game WHERE game_code = 'CARC')
  AND tag_option.tag_option_id = game_characteristic.tag_option_id
  AND tag.tag_id = tag_option.tag_id
  AND tag.tag_name = 'Mänguaeg';
ROLLBACK;
