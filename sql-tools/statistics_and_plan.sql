-- =====================================================================
-- Andmebaasi statistika kogumine ja päringu täitmisplaani näide
-- (dokumendi jaotised "Andmebaasi statistika kogumine" ja "Päringu
-- täitmisplaani näide").
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Statistika kogumine kõigi projekti tabelite kohta
-- ANALYZE kogub veergude väärtuste jaotuse statistika, mille põhjal
-- päringute planeerija valib täitmisplaani.
-- ---------------------------------------------------------------------

ANALYZE app_user_status;
ANALYZE user_role;
ANALYZE game_status;
ANALYZE tag_type;
ANALYZE game_unit_status;
ANALYZE game_unit_note_type;
ANALYZE booking_status;
ANALYZE app_user;
ANALYZE role_assignment;
ANALYZE game;
ANALYZE game_photo;
ANALYZE tag;
ANALYZE tag_option;
ANALYZE game_characteristic;
ANALYZE game_unit;
ANALYZE booking;
ANALYZE booking_line;
ANALYZE game_unit_note;

-- Statistika kogumise kontroll: millal tabelit viimati analüüsiti ja mitu
-- rida selles on.
SELECT relname AS table_name,
       n_live_tup AS row_count,
       last_analyze
FROM pg_stat_user_tables
WHERE schemaname = 'public'
ORDER BY relname;

-- ---------------------------------------------------------------------
-- 2. Päringu täitmisplaani näide
-- Päring põhineb vaatel catalog_game (OP "Vaata aktiivseid mänge"):
-- kataloogi mängud, mille päevahind on kuni 3 eurot, odavamad eespool.
-- EXPLAIN ANALYZE käivitab päringu ja näitab tegelikku täitmisplaani
-- koos ajakuluga; BUFFERS näitab loetud lehekülgede arvu.
-- ---------------------------------------------------------------------

EXPLAIN (ANALYZE, BUFFERS)
SELECT game_name, daily_price, active_unit_count
FROM catalog_game
WHERE daily_price <= 3.00
ORDER BY daily_price, game_name;
