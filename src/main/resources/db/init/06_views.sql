-- =====================================================================
-- Lauamängude rent: vaated
-- Käivita pärast 01-05.
-- Kataloogi lugemine käib vaadete kaudu (ka külalise jaoks). Vaated on
-- security_barrier, et kasutaja tingimused ei pääseks enne vaate filtreid
-- ligi mitteaktiivsete mängude ridadele.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- Kataloog (T11, T12)
-- ---------------------------------------------------------------------

CREATE OR REPLACE VIEW v_catalog_game WITH (security_barrier) AS
SELECT game.game_id,
       game.game_code,
       game.name,
       game.description,
       game.daily_price,
       game.release_year,
       (SELECT game_photo.image_url
        FROM game_photo
        WHERE game_photo.game_id = game.game_id
        ORDER BY game_photo.sort_order
        LIMIT 1) AS cover_image_url,
       active_unit.unit_count AS active_unit_count
FROM game
INNER JOIN LATERAL (SELECT count(*) AS unit_count
                    FROM game_unit
                    WHERE game_unit.game_id = game.game_id
                      AND game_unit.game_unit_status_code = 'ACTIVE') AS active_unit ON TRUE
WHERE game.game_status_code = 'ACTIVE'
  AND active_unit.unit_count > 0;

COMMENT ON VIEW v_catalog_game IS
'Kataloogis näidatavad mängud (T11, T12): aktiivsed mängud, millel on vähemalt üks aktiivne eksemplar.
Kaanepilt on väikseima järjekorranumbriga pilt.';

CREATE OR REPLACE VIEW v_catalog_game_tag WITH (security_barrier) AS
SELECT v_catalog_game.game_id,
       tag.tag_id,
       tag.tag_type_code,
       tag.name AS tag_name,
       tag.sort_order AS tag_sort_order,
       tag_option.tag_option_id,
       tag_option.name AS option_name,
       tag_option.sort_order AS option_sort_order
FROM v_catalog_game
INNER JOIN game_tag_option ON game_tag_option.game_id = v_catalog_game.game_id
INNER JOIN tag_option ON tag_option.tag_option_id = game_tag_option.tag_option_id
INNER JOIN tag ON tag.tag_id = tag_option.tag_id
WHERE tag.is_active
  AND tag_option.is_active;

COMMENT ON VIEW v_catalog_game_tag IS
'Kataloogi mängude aktiivsed sildid ja valikud filtrite ja mängu kaardi jaoks (T11, T12).';

CREATE OR REPLACE VIEW v_catalog_filter_option WITH (security_barrier) AS
SELECT tag.tag_id,
       tag.tag_type_code,
       tag.name AS tag_name,
       tag.sort_order AS tag_sort_order,
       tag.allows_multiple,
       tag_option.tag_option_id,
       tag_option.name AS option_name,
       tag_option.sort_order AS option_sort_order
FROM tag
INNER JOIN tag_option ON tag_option.tag_id = tag.tag_id
WHERE tag.is_active
  AND tag_option.is_active;

COMMENT ON VIEW v_catalog_filter_option IS
'Kataloogi filtrites näidatavad aktiivsed sildid ja nende aktiivsed valikud (T11).';

-- ---------------------------------------------------------------------
-- Vabade eksemplaride kalender (T13)
-- ---------------------------------------------------------------------

CREATE OR REPLACE VIEW v_game_daily_availability WITH (security_barrier) AS
SELECT v_catalog_game.game_id,
       day::DATE AS day,
       v_catalog_game.active_unit_count AS total_unit_count,
       booked.unit_count AS booked_unit_count,
       greatest(v_catalog_game.active_unit_count - booked.unit_count, 0) AS free_unit_count
FROM v_catalog_game
CROSS JOIN generate_series(CURRENT_DATE, CURRENT_DATE + 59, INTERVAL '1 day') AS day
INNER JOIN LATERAL (SELECT count(*) AS unit_count
                    FROM booking_line
                    INNER JOIN booking ON booking.booking_id = booking_line.booking_id
                    INNER JOIN game_unit ON game_unit.game_unit_id = booking_line.game_unit_id
                    WHERE booking_line.game_id = v_catalog_game.game_id
                      AND game_unit.game_unit_status_code = 'ACTIVE'
                      AND booking.booking_status_code IN ('SUBMITTED', 'CONFIRMED', 'ISSUED')
                      AND day::DATE BETWEEN booking.rental_start AND booking.rental_end) AS booked ON TRUE;

COMMENT ON VIEW v_game_daily_availability IS
'Kataloogi mängu vabade eksemplaride arv päevade kaupa 60 päeva ette (T13). Hõivatud on eksemplarid,
mis on esitatud, kinnitatud või väljastatud broneeringus, mille rendiperiood sisaldab seda päeva.
Broneerijat ei näidata.';

-- ---------------------------------------------------------------------
-- Haldurile (T41, T18)
-- ---------------------------------------------------------------------

CREATE OR REPLACE VIEW v_booking_overdue WITH (security_barrier) AS
SELECT booking.booking_id,
       booking.app_user_id,
       app_user.given_name,
       app_user.family_name,
       app_user.email,
       app_user.phone,
       booking.rental_start,
       booking.rental_end,
       CURRENT_DATE - booking.rental_end AS days_overdue
FROM booking
INNER JOIN app_user ON app_user.app_user_id = booking.app_user_id
WHERE booking.booking_status_code = 'ISSUED'
  AND booking.rental_end < CURRENT_DATE;

COMMENT ON VIEW v_booking_overdue IS
'Hilinenud broneeringud (T41): väljastatud, kuid rendiperioodi lõpp on möödas.';

CREATE OR REPLACE VIEW v_game_missing_required_tag WITH (security_barrier) AS
SELECT game.game_id,
       game.game_code,
       game.name,
       game.game_status_code,
       tag.tag_id,
       tag.name AS tag_name
FROM game
CROSS JOIN tag
WHERE game.game_status_code IN ('PENDING', 'ACTIVE', 'INACTIVE')
  AND tag.is_required
  AND tag.is_active
  AND NOT EXISTS (SELECT 1
                  FROM game_tag_option
                  INNER JOIN tag_option ON tag_option.tag_option_id = game_tag_option.tag_option_id
                  WHERE game_tag_option.game_id = game.game_id
                    AND tag_option.tag_id = tag.tag_id
                    AND tag_option.is_active);

COMMENT ON VIEW v_game_missing_required_tag IS
'Mängud, millel puudub mõne aktiivse kohustusliku sildi aktiivne valik (T18). Ootel mängu ei saa
sellisena aktiveerida; aktiivne mäng vajab täiendamist (nt pärast uue kohustusliku sildi lisamist).';

COMMIT;
