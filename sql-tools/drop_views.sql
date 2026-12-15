-- =====================================================================
-- Ülesanne 7: vaadete kustutamise laused (dokumendi jaoks).
-- Ükski vaade ei põhine teisel vaatel, seega CASCADE-i pole vaja.
-- =====================================================================

BEGIN;

DROP VIEW IF EXISTS catalog_game;
DROP VIEW IF EXISTS catalog_game_tag;
DROP VIEW IF EXISTS catalog_filter_option;
DROP VIEW IF EXISTS game_daily_availability;
DROP VIEW IF EXISTS overdue_booking;
DROP VIEW IF EXISTS game_missing_required_tag;
DROP VIEW IF EXISTS admin_user;
DROP VIEW IF EXISTS admin_game;
DROP VIEW IF EXISTS admin_game_photo;
DROP VIEW IF EXISTS admin_tag_option;
DROP VIEW IF EXISTS admin_game_characteristic;
DROP VIEW IF EXISTS admin_game_unit;

COMMIT;
