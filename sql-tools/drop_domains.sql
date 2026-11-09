-- =====================================================================
-- Ülesanne 6: domeenide kustutamise laused (dokumendi jaoks).
-- Domeene saab kustutada alles pärast neid kasutavate tabelite kustutamist.
-- CASCADE-i ei kasutata meelega: PostgreSQLis kustutaks DROP DOMAIN ... CASCADE
-- ka kõik domeeni põhjal defineeritud veerud koos andmetega.
-- Kogu andmebaasi tühjendamiseks kasuta reset_database.sql.
-- =====================================================================

BEGIN;

DROP DOMAIN IF EXISTS code_text;
DROP DOMAIN IF EXISTS identifier_text;
DROP DOMAIN IF EXISTS short_name;
DROP DOMAIN IF EXISTS person_name;
DROP DOMAIN IF EXISTS not_empty_text;
DROP DOMAIN IF EXISTS money_amount;
DROP DOMAIN IF EXISTS daily_price_amount;
DROP DOMAIN IF EXISTS record_time;
DROP DOMAIN IF EXISTS event_time;
DROP DOMAIN IF EXISTS rental_date;
DROP DOMAIN IF EXISTS sort_position;

COMMIT;
