-- =====================================================================
-- Ülesanne 8: andmebaasioperatsioonide funktsioonide testimise laused
-- (dokumendi jaoks). Parameetritele viidatakse nime järgi. Kõik muudatused
-- tühistatakse lõpus (ROLLBACK), seega testandmed jäävad samaks.
-- =====================================================================

BEGIN;

-- OP1 Tuvasta kasutaja: oodatud TRUE, vale parooliga FALSE.
SELECT f_is_app_user_authenticated(p_email := 'mari.tamm@lauamang.ee', p_password := 'Parool123',
                                   p_role_code := 'ADMIN') AS is_authenticated;
SELECT f_is_app_user_authenticated(p_email := 'mari.tamm@lauamang.ee', p_password := 'vale',
                                   p_role_code := 'ADMIN') AS is_authenticated;

-- OP6 Registreeri mäng: oodatud uue mängu id; mäng on ootel.
SELECT f_register_game(p_game_code := 'GLOOM', p_game_name := 'Gloomhaven',
                       p_game_description := 'Kampaaniapõhine koostöömäng.', p_daily_price := 5.00,
                       p_release_year := 2017,
                       p_created_by_app_user_id := (SELECT app_user_id FROM app_user
                                                    WHERE email = 'mari.tamm@lauamang.ee')) AS game_id;
SELECT game_code, game_status_name, created_by_email FROM admin_game WHERE game_code = 'GLOOM';

-- OP7 Muuda mängu andmeid: värske rea versiooniga oodatud mängu id ...
SELECT f_update_game(p_game_id := game_id, p_row_version := row_version, p_game_code := game_code,
                     p_game_name := game_name, p_game_description := game_description,
                     p_daily_price := 5.50, p_release_year := release_year,
                     p_updated_by_app_user_id := (SELECT app_user_id FROM app_user
                                                  WHERE email = 'jaan.kask@lauamang.ee')) AS game_id
FROM admin_game
WHERE game_code = 'GLOOM';
-- ... ja vananenud rea versiooniga NULL (keegi muutis rida vahepeal); hind jääb 5.50.
SELECT f_update_game(p_game_id := game_id, p_row_version := 0, p_game_code := game_code,
                     p_game_name := game_name, p_game_description := game_description,
                     p_daily_price := 9.99, p_release_year := release_year,
                     p_updated_by_app_user_id := (SELECT app_user_id FROM app_user
                                                  WHERE email = 'jaan.kask@lauamang.ee')) AS game_id
FROM admin_game
WHERE game_code = 'GLOOM';
SELECT game_code, daily_price, updated_by_email FROM admin_game WHERE game_code = 'GLOOM';

-- OP3 Muuda mäng mitteaktiivseks ja OP2 Aktiveeri mäng (7 maailmaimet pole broneeritud).
SELECT f_deactivate_game(p_game_id := game_id, p_updated_by_app_user_id := updated_by_app_user_id) AS game_id
FROM game WHERE game_code = '7WONDERS';
SELECT game_code, game_status_name FROM admin_game WHERE game_code = '7WONDERS';
SELECT f_activate_game(p_game_id := game_id, p_updated_by_app_user_id := updated_by_app_user_id) AS game_id
FROM game WHERE game_code = '7WONDERS';
SELECT game_code, game_status_name FROM admin_game WHERE game_code = '7WONDERS';

-- OP4 Kustuta (lõpeta) mäng: ootel mäng GLOOM on pärast seda lõpetatud.
SELECT f_end_game(p_game_id := game_id, p_updated_by_app_user_id := updated_by_app_user_id) AS game_id
FROM game WHERE game_code = 'GLOOM';
SELECT game_code, game_status_name FROM admin_game WHERE game_code = 'GLOOM';

-- OP5 Esita broneering: Liisi ostukorv esitatakse; teise kasutaja nimel esitamine tagastab NULL.
SELECT f_submit_booking(p_booking_id := booking_id,
                        p_app_user_id := (SELECT app_user_id FROM app_user WHERE email = 'karl.saar@gmail.com'))
       AS booking_id
FROM booking INNER JOIN app_user USING (app_user_id)
WHERE email = 'liis.mets@gmail.com' AND booking_status_code = 'DRAFT';
SELECT f_submit_booking(p_booking_id := booking_id, p_app_user_id := app_user_id) AS booking_id
FROM booking INNER JOIN app_user USING (app_user_id)
WHERE email = 'liis.mets@gmail.com' AND booking_status_code = 'DRAFT';
SELECT booking_id, booking_status_code, total_price
FROM booking INNER JOIN app_user USING (app_user_id)
WHERE email = 'liis.mets@gmail.com'
  AND booking_status_code = 'SUBMITTED';

ROLLBACK;
