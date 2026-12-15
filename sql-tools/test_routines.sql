-- =====================================================================
-- Ülesanne 8: andmebaasioperatsioonide funktsioonide testimise laused
-- (dokumendi jaoks). Parameetritele viidatakse nime järgi. Kõik muudatused
-- tühistatakse lõpus (ROLLBACK), seega testandmed jäävad samaks.
-- Halduriks on testandmete haldur mari.tamm@lauamang.ee.
-- =====================================================================

BEGIN;

-- OP1 Tuvasta kasutaja: oodatud TRUE; vale parooliga ja mängija rolliga halduri töökohas FALSE.
SELECT f_is_app_user_authenticated(p_email := 'mari.tamm@lauamang.ee', p_password := 'Parool123',
                                   p_user_role_code := 'ADMIN') AS is_authenticated;
SELECT f_is_app_user_authenticated(p_email := 'mari.tamm@lauamang.ee', p_password := 'vale',
                                   p_user_role_code := 'ADMIN') AS is_authenticated;
SELECT f_is_app_user_authenticated(p_email := 'liis.mets@gmail.com', p_password := 'Parool123',
                                   p_user_role_code := 'ADMIN') AS is_authenticated;

-- OP6 Registreeri mäng: oodatud uue mängu id; mäng on ootel, registreerija on Mari.
SELECT f_register_game(p_game_code := 'GLOOM', p_game_name := 'Gloomhaven',
                       p_game_description := 'Kampaaniapõhine koostöömäng.', p_daily_price := 5.00,
                       p_release_year := 2017::SMALLINT,
                       p_app_user_id := (SELECT app_user_id FROM admin_user
                                         WHERE email = 'mari.tamm@lauamang.ee')) AS game_id;
SELECT game_code, game_status_name, created_by_email FROM admin_game WHERE game_code = 'GLOOM';

-- OP8 Lisa mängule pilt: kaks pilti järjekorras 1 ja 2.
SELECT f_add_game_photo(p_game_id := game_id, p_image_url := 'https://pildid.lauamang.ee/gloom-karp.jpg',
                        p_caption := 'Karp', p_sort_order := 1::SMALLINT,
                        p_app_user_id := (SELECT app_user_id FROM admin_user
                                          WHERE email = 'mari.tamm@lauamang.ee')) AS game_photo_id
FROM admin_game WHERE game_code = 'GLOOM';
SELECT f_add_game_photo(p_game_id := game_id, p_image_url := 'https://pildid.lauamang.ee/gloom-laud.jpg',
                        p_caption := 'Mängulaud', p_sort_order := 2::SMALLINT,
                        p_app_user_id := (SELECT app_user_id FROM admin_user
                                          WHERE email = 'mari.tamm@lauamang.ee')) AS game_photo_id
FROM admin_game WHERE game_code = 'GLOOM';

-- OP11 Muuda piltide järjekorda: mängulaud tõstetakse esimeseks (kaanepildiks).
SELECT f_set_game_photo_order(p_game_id := game_id,
                              p_game_photo_ids := ARRAY(SELECT game_photo_id FROM admin_game_photo AS p
                                                        WHERE p.game_id = g.game_id ORDER BY p.sort_order DESC),
                              p_app_user_id := (SELECT app_user_id FROM admin_user
                                                WHERE email = 'mari.tamm@lauamang.ee')) AS game_id
FROM admin_game AS g WHERE game_code = 'GLOOM';
SELECT caption, sort_order FROM admin_game_photo WHERE game_code = 'GLOOM' ORDER BY sort_order;

-- OP13 Muuda mängu pilti: mängulaua pildile antakse uus aadress ja allkiri.
SELECT f_change_game_photo(p_game_photo_id := p.game_photo_id, p_game_id := p.game_id,
                           p_image_url := 'https://pildid.lauamang.ee/gloom-mangulaud.jpg',
                           p_caption := 'Mängulaud kaartidega',
                           p_app_user_id := (SELECT app_user_id FROM admin_user
                                             WHERE email = 'mari.tamm@lauamang.ee')) AS game_photo_id
FROM admin_game_photo AS p WHERE p.game_code = 'GLOOM' AND p.caption = 'Mängulaud';
SELECT image_url, caption, sort_order FROM admin_game_photo WHERE game_code = 'GLOOM' ORDER BY sort_order;

-- OP9 Eemalda mängult pilt: karbi pilt eemaldatakse, alles jääb üks pilt.
SELECT f_remove_game_photo(p_game_photo_id := p.game_photo_id, p_game_id := p.game_id,
                           p_app_user_id := (SELECT app_user_id FROM admin_user
                                             WHERE email = 'mari.tamm@lauamang.ee')) AS game_photo_id
FROM admin_game_photo AS p WHERE p.game_code = 'GLOOM' AND p.caption = 'Karp';
SELECT game_code, photo_count FROM admin_game WHERE game_code = 'GLOOM';

-- OP10 Määra mängu sildi valikud: raskusaste "Raske"; puuduvate kohustuslike siltide arv väheneb.
SELECT f_set_game_tag_options(p_game_id := g.game_id, p_tag_id := o.tag_id,
                              p_tag_option_ids := ARRAY[o.tag_option_id],
                              p_app_user_id := (SELECT app_user_id FROM admin_user
                                                WHERE email = 'mari.tamm@lauamang.ee')) AS game_id
FROM admin_game AS g
CROSS JOIN admin_tag_option AS o
WHERE g.game_code = 'GLOOM' AND o.tag_name = 'Raskusaste' AND o.tag_option_name = 'Raske';
SELECT tag_name, tag_option_name FROM admin_game_characteristic
WHERE game_id = (SELECT game_id FROM admin_game WHERE game_code = 'GLOOM');
SELECT game_code, missing_required_tag_count FROM admin_game WHERE game_code = 'GLOOM';

-- OP7 Muuda mängu andmeid: värske muutmise ajaga oodatud mängu id ...
SELECT f_update_game(p_game_id := game_id, p_updated_at := updated_at, p_game_code := game_code,
                     p_game_name := game_name, p_game_description := game_description,
                     p_daily_price := 5.50, p_release_year := release_year::SMALLINT,
                     p_app_user_id := (SELECT app_user_id FROM admin_user
                                       WHERE email = 'jaan.kask@lauamang.ee')) AS game_id
FROM admin_game WHERE game_code = 'GLOOM';
-- ... ja vananenud muutmise ajaga NULL (keegi muutis mängu vahepeal); hind jääb 5.50.
SELECT f_update_game(p_game_id := game_id, p_updated_at := '2025-01-01 00:00:00+00', p_game_code := game_code,
                     p_game_name := game_name, p_game_description := game_description,
                     p_daily_price := 9.99, p_release_year := release_year::SMALLINT,
                     p_app_user_id := (SELECT app_user_id FROM admin_user
                                       WHERE email = 'jaan.kask@lauamang.ee')) AS game_id
FROM admin_game WHERE game_code = 'GLOOM';
SELECT game_code, daily_price, updated_by_email FROM admin_game WHERE game_code = 'GLOOM';

-- OP3 Muuda mäng mitteaktiivseks ja OP2 Aktiveeri mäng (7 maailmaimet pole tulevikus broneeritud).
SELECT f_deactivate_game(p_game_id := game_id,
                         p_updated_by_app_user_id := (SELECT app_user_id FROM admin_user
                                                      WHERE email = 'mari.tamm@lauamang.ee')) AS game_id
FROM admin_game WHERE game_code = '7WONDERS';
SELECT game_code, game_status_name FROM admin_game WHERE game_code = '7WONDERS';
SELECT f_activate_game(p_game_id := game_id,
                       p_updated_by_app_user_id := (SELECT app_user_id FROM admin_user
                                                    WHERE email = 'mari.tamm@lauamang.ee')) AS game_id
FROM admin_game WHERE game_code = '7WONDERS';
SELECT game_code, game_status_name FROM admin_game WHERE game_code = '7WONDERS';

-- OP12 Lisa mängule eksemplar: GLOOM saab aktiivse eksemplari.
SELECT f_add_game_unit(p_game_id := game_id, p_inventory_number := 'GLOOM-001',
                       p_condition_note := 'Uus, kile peal',
                       p_app_user_id := (SELECT app_user_id FROM admin_user
                                         WHERE email = 'mari.tamm@lauamang.ee')) AS game_unit_id
FROM admin_game WHERE game_code = 'GLOOM';
SELECT inventory_number, game_unit_status_name, condition_note FROM admin_game_unit
WHERE game_id = (SELECT game_id FROM admin_game WHERE game_code = 'GLOOM');
SELECT game_code, active_unit_count, total_unit_count FROM admin_game WHERE game_code = 'GLOOM';

-- OP14 Lukusta mäng muutmiseks: Mari avab GLOOM muutmisvormi; lukk kehtib 15 minutit.
SELECT f_lock_game_for_edit(p_game_id := game_id,
                            p_app_user_id := (SELECT app_user_id FROM admin_user
                                              WHERE email = 'mari.tamm@lauamang.ee')) AS game_id
FROM admin_game WHERE game_code = 'GLOOM';
SELECT game_code, edit_locked_by_name, edit_locked_until FROM admin_game WHERE game_code = 'GLOOM';

-- OP15 Vabasta mängu muutmislukk: Mari loobub muutmisest; lukku enam ei ole.
SELECT f_unlock_game_for_edit(p_game_id := game_id,
                              p_app_user_id := (SELECT app_user_id FROM admin_user
                                                WHERE email = 'mari.tamm@lauamang.ee')) AS game_id
FROM admin_game WHERE game_code = 'GLOOM';
SELECT game_code, edit_locked_by_name, edit_locked_until FROM admin_game WHERE game_code = 'GLOOM';

-- OP4 Kustuta (lõpeta) mäng: ootel mäng GLOOM on pärast seda lõpetatud.
SELECT f_end_game(p_game_id := game_id,
                  p_updated_by_app_user_id := (SELECT app_user_id FROM admin_user
                                               WHERE email = 'mari.tamm@lauamang.ee')) AS game_id
FROM admin_game WHERE game_code = 'GLOOM';
SELECT game_code, game_status_name FROM admin_game WHERE game_code = 'GLOOM';

-- OP5 Esita broneering (Broneeringute FAS) on välja kommenteeritud, vt 07_booking_rules.sql.

ROLLBACK;
