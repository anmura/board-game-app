-- =====================================================================
-- Lauamängude rent: vaated
-- Käivita pärast 01-05.
-- Kataloogi lugemine käib vaadete kaudu (ka külalise jaoks). Vaated on
-- security_barrier, et kasutaja tingimused ei pääseks enne vaate filtreid
-- ligi mitteaktiivsete mängude ridadele. Iga vaade põhineb ainult baastabelitel.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- Kataloog (T11, T12)
-- Kataloogis on aktiivsed mängud, millel on vähemalt üks aktiivne eksemplar.
-- ---------------------------------------------------------------------

CREATE OR REPLACE VIEW catalog_game WITH (security_barrier) AS
SELECT game.game_id,
       game.game_code,
       game.game_name AS game_name,
       game.game_description AS game_description,
       game.daily_price,
       game.release_year,
       (SELECT game_photo.image_url
        FROM game_photo
        WHERE game_photo.game_id = game.game_id
        ORDER BY game_photo.sort_order
        FETCH FIRST 1 ROW ONLY) AS cover_image_url,
       active_unit.unit_count AS active_unit_count
FROM game
INNER JOIN LATERAL (SELECT count(*) AS unit_count
                    FROM game_unit
                    WHERE game_unit.game_id = game.game_id
                      AND game_unit.game_unit_status_code = 'ACTIVE') AS active_unit ON TRUE
WHERE game.game_status_code = 'ACTIVE'
  AND active_unit.unit_count > 0;

COMMENT ON VIEW catalog_game IS
'Kataloogis näidatavad mängud (T11, T12): aktiivsed mängud, millel on vähemalt üks aktiivne eksemplar.
Kaanepilt on väikseima järjekorranumbriga pilt.';

CREATE OR REPLACE VIEW catalog_game_tag WITH (security_barrier) AS
SELECT game.game_id,
       tag.tag_id,
       tag.tag_type_code,
       tag.tag_name AS tag_name,
       tag.sort_order AS tag_sort_order,
       tag_option.tag_option_id,
       tag_option.tag_option_name AS option_name,
       tag_option.sort_order AS option_sort_order
FROM game
INNER JOIN game_characteristic ON game_characteristic.game_id = game.game_id
INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
INNER JOIN tag ON tag.tag_id = tag_option.tag_id
WHERE game.game_status_code = 'ACTIVE'
  AND EXISTS (SELECT 1
              FROM game_unit
              WHERE game_unit.game_id = game.game_id
                AND game_unit.game_unit_status_code = 'ACTIVE')
  AND tag.is_active
  AND tag_option.is_active;

COMMENT ON VIEW catalog_game_tag IS
'Kataloogi mängude aktiivsed sildid ja valikud filtrite ja mängu kaardi jaoks (T11, T12).';

CREATE OR REPLACE VIEW catalog_filter_option WITH (security_barrier) AS
SELECT tag.tag_id,
       tag.tag_type_code,
       tag.tag_name AS tag_name,
       tag.sort_order AS tag_sort_order,
       tag.is_multiple_choice,
       tag_option.tag_option_id,
       tag_option.tag_option_name AS option_name,
       tag_option.sort_order AS option_sort_order
FROM tag
INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id
WHERE tag.is_active
  AND tag_option.is_active;

COMMENT ON VIEW catalog_filter_option IS
'Kataloogi filtrites näidatavad aktiivsed sildid ja nende aktiivsed valikud (T11).';

-- ---------------------------------------------------------------------
-- Vabade eksemplaride kalender (T13)
-- ---------------------------------------------------------------------

CREATE OR REPLACE VIEW game_daily_availability WITH (security_barrier) AS
SELECT game.game_id,
       calendar_day::DATE AS calendar_day,
       active_unit.unit_count AS total_unit_count,
       booked.unit_count AS booked_unit_count,
       greatest(active_unit.unit_count - booked.unit_count, 0) AS free_unit_count
FROM game
INNER JOIN LATERAL (SELECT count(*) AS unit_count
                    FROM game_unit
                    WHERE game_unit.game_id = game.game_id
                      AND game_unit.game_unit_status_code = 'ACTIVE') AS active_unit ON TRUE
CROSS JOIN generate_series(CURRENT_DATE, CURRENT_DATE + 59, INTERVAL '1 day') AS calendar_day
INNER JOIN LATERAL (SELECT count(*) AS unit_count
                    FROM booking_line
                    INNER JOIN booking ON booking.booking_id = booking_line.booking_id
                    INNER JOIN game_unit ON game_unit.game_unit_id = booking_line.game_unit_id
                    WHERE game_unit.game_id = game.game_id
                      AND game_unit.game_unit_status_code = 'ACTIVE'
                      AND booking.booking_status_code IN ('SUBMITTED', 'CONFIRMED', 'ISSUED')
                      AND calendar_day::DATE BETWEEN booking.rental_start AND booking.rental_end) AS booked ON TRUE
WHERE game.game_status_code = 'ACTIVE'
  AND active_unit.unit_count > 0;

COMMENT ON VIEW game_daily_availability IS
'Kataloogi mängu vabade eksemplaride arv päevade kaupa 60 päeva ette (T13). Hõivatud on eksemplarid,
mis on esitatud, kinnitatud või väljastatud broneeringus, mille rendiperiood sisaldab seda päeva.
Broneerijat ei näidata.';

-- ---------------------------------------------------------------------
-- Haldurile (T41, T18)
-- ---------------------------------------------------------------------

CREATE OR REPLACE VIEW overdue_booking WITH (security_barrier) AS
SELECT booking.booking_id,
       booking.app_user_id,
       -- Üks nimeosadest võib puududa; concat_ws jätab puuduva osa ja liigse tühiku välja.
       concat_ws(' ', app_user.given_name, app_user.family_name) AS borrower_name,
       app_user.email AS borrower_email,
       app_user.phone AS borrower_phone,
       booking.rental_start,
       booking.rental_end,
       CURRENT_DATE - booking.rental_end AS days_overdue
FROM booking
INNER JOIN app_user ON app_user.app_user_id = booking.app_user_id
WHERE booking.booking_status_code = 'ISSUED'
  AND booking.rental_end < CURRENT_DATE;

COMMENT ON VIEW overdue_booking IS
'Hilinenud broneeringud (T41): väljastatud, kuid rendiperioodi lõpp on möödas.';

CREATE OR REPLACE VIEW game_missing_required_tag WITH (security_barrier) AS
SELECT game.game_id,
       game.game_code,
       game.game_name AS game_name,
       game.game_status_code,
       tag.tag_id,
       tag.tag_name AS tag_name
FROM game
CROSS JOIN tag
WHERE game.game_status_code IN ('PENDING', 'ACTIVE', 'INACTIVE')
  AND tag.is_required
  AND tag.is_active
  AND NOT EXISTS (SELECT 1
                  FROM game_characteristic
                  INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
                  WHERE game_characteristic.game_id = game.game_id
                    AND tag_option.tag_id = tag.tag_id
                    AND tag_option.is_active);

COMMENT ON VIEW game_missing_required_tag IS
'Mängud, millel puudub mõne aktiivse kohustusliku sildi aktiivne valik (T18). Ootel mängu ei saa
sellisena aktiveerida; aktiivne mäng vajab täiendamist (nt pärast uue kohustusliku sildi lisamist).';

-- ---------------------------------------------------------------------
-- Halduri mängude haldus (Mängude FAS: registreeri, muuda, vaata kõiki)
-- ---------------------------------------------------------------------

CREATE OR REPLACE VIEW admin_user WITH (security_barrier) AS
SELECT app_user.app_user_id,
       app_user.email,
       concat_ws(' ', app_user.given_name, app_user.family_name) AS display_name
FROM app_user
INNER JOIN role_assignment ON role_assignment.app_user_id = app_user.app_user_id
WHERE role_assignment.user_role_code = 'ADMIN'
  AND app_user.app_user_status_code = 'ACTIVE';

COMMENT ON VIEW admin_user IS
'Aktiivsed haldurid. Rakendus leiab siit pärast tuvastamist halduri id ja nime; parooliräsi ei näidata.';

CREATE OR REPLACE VIEW admin_game WITH (security_barrier) AS
SELECT game.game_id,
       game.game_code,
       game.game_name,
       game.game_description,
       game.daily_price,
       game.release_year,
       game.game_status_code,
       game_status.game_status_name,
       game.created_at,
       game.updated_at,
       concat_ws(' ', creator.given_name, creator.family_name) AS created_by_name,
       concat_ws(' ', updater.given_name, updater.family_name) AS updated_by_name,
       creator.email AS created_by_email,
       updater.email AS updated_by_email,
       (SELECT game_photo.image_url
        FROM game_photo
        WHERE game_photo.game_id = game.game_id
        ORDER BY game_photo.sort_order
        FETCH FIRST 1 ROW ONLY) AS cover_image_url,
       (SELECT count(*) FROM game_photo WHERE game_photo.game_id = game.game_id) AS photo_count,
       (SELECT count(*) FROM game_unit WHERE game_unit.game_id = game.game_id) AS total_unit_count,
       (SELECT count(*)
        FROM game_unit
        WHERE game_unit.game_id = game.game_id
          AND game_unit.game_unit_status_code = 'ACTIVE') AS active_unit_count,
       (SELECT count(*)
        FROM tag
        WHERE tag.is_required
          AND tag.is_active
          AND NOT EXISTS (SELECT 1
                          FROM game_characteristic
                          INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
                          WHERE game_characteristic.game_id = game.game_id
                            AND tag_option.tag_id = tag.tag_id
                            AND tag_option.is_active)) AS missing_required_tag_count,
       editor.app_user_id AS edit_locked_by_app_user_id,
       nullif(concat_ws(' ', editor.given_name, editor.family_name), '') AS edit_locked_by_name,
       editor.email AS edit_locked_by_email,
       CASE WHEN editor.app_user_id IS NOT NULL THEN game.edit_locked_until END AS edit_locked_until
FROM game
INNER JOIN game_status ON game_status.game_status_code = game.game_status_code
INNER JOIN app_user AS creator ON creator.app_user_id = game.created_by_app_user_id
INNER JOIN app_user AS updater ON updater.app_user_id = game.updated_by_app_user_id
-- Ainult kehtiv muutmislukk: aegunud lukk ei takista muutmist ja seda ei näidata.
LEFT JOIN app_user AS editor ON editor.app_user_id = game.edit_locked_by_app_user_id
                            AND game.edit_locked_until > CURRENT_TIMESTAMP;

COMMENT ON VIEW admin_game IS
'Kõik mängud kõigis seisundites halduri mängude nimekirja, mängu vaate ja muutmisvormi jaoks:
põhiandmed, kes ja millal registreeris ning muutis, kaanepilt, piltide ja eksemplaride arv,
puuduvate kohustuslike siltide arv (aktiveerimise eeltingimused) ning kehtiva muutmisluku omanik ja
lõpuaeg.';

CREATE OR REPLACE VIEW admin_game_photo WITH (security_barrier) AS
SELECT game_photo.game_photo_id,
       game_photo.game_id,
       game.game_code,
       game_photo.image_url,
       game_photo.caption,
       game_photo.sort_order
FROM game_photo
-- Ühend teeb vaate muutmatuks: pilte muudetakse ainult funktsioonidega.
INNER JOIN game ON game.game_id = game_photo.game_id;

COMMENT ON VIEW admin_game_photo IS
'Mängu pildid järjekorras halduri mängu vaate ja muutmisvormi jaoks; esimene on kaanepilt.';

CREATE OR REPLACE VIEW admin_tag_option WITH (security_barrier) AS
SELECT tag.tag_id,
       tag.tag_type_code,
       tag.tag_name,
       tag.sort_order AS tag_sort_order,
       tag.is_required,
       tag.is_multiple_choice,
       tag_option.tag_option_id,
       tag_option.tag_option_name,
       tag_option.sort_order AS option_sort_order
FROM tag
INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id
WHERE tag.is_active
  AND tag_option.is_active;

COMMENT ON VIEW admin_tag_option IS
'Aktiivsed sildid ja valikud, mida haldur saab mängu muutmisvormis mängule määrata; märgitud on
kohustuslikud sildid ja see, kas sildil võib olla mitu valikut.';

CREATE OR REPLACE VIEW admin_game_characteristic WITH (security_barrier) AS
SELECT game_characteristic.game_id,
       tag.tag_id,
       tag.tag_name,
       tag.sort_order AS tag_sort_order,
       tag.is_active AS is_tag_active,
       tag_option.tag_option_id,
       tag_option.tag_option_name,
       tag_option.sort_order AS option_sort_order,
       tag_option.is_active AS is_option_active
FROM game_characteristic
INNER JOIN tag_option ON tag_option.tag_option_id = game_characteristic.tag_option_id
INNER JOIN tag ON tag.tag_id = tag_option.tag_id;

COMMENT ON VIEW admin_game_characteristic IS
'Mängule määratud sildi valikud (ka mitteaktiivsed) halduri mängu vaate ja muutmisvormi jaoks.';

CREATE OR REPLACE VIEW admin_game_unit WITH (security_barrier) AS
SELECT game_unit.game_unit_id,
       game_unit.game_id,
       game_unit.inventory_number,
       game_unit.game_unit_status_code,
       game_unit_status.game_unit_status_name,
       game_unit.condition_note
FROM game_unit
INNER JOIN game_unit_status ON game_unit_status.game_unit_status_code = game_unit.game_unit_status_code;

COMMENT ON VIEW admin_game_unit IS
'Mängu eksemplarid koos seisundi nimetuse ja seisukorra märkusega halduri mängu muutmisvormi jaoks.';

COMMIT;
