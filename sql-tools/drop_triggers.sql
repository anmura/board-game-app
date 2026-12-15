-- =====================================================================
-- Ülesanne 9: trigerite ja trigeri funktsioonide kustutamise laused
-- (dokumendi jaotised "Trigerite kustutamine" ja "Trigerifunktsioonide
-- kustutamine"). Kõigepealt kustutatakse trigerid, siis funktsioonid,
-- mille poole need pöördusid. CASCADE-i ei kasutata, et kustutamine ei
-- võtaks kaasa ootamatuid objekte.
-- =====================================================================

BEGIN;

-- Trigerid
DROP TRIGGER IF EXISTS trg_game_status_transition ON game;
DROP TRIGGER IF EXISTS trg_game_activation_photo ON game;
DROP TRIGGER IF EXISTS trg_game_activation_active_unit ON game;
DROP TRIGGER IF EXISTS trg_game_activation_required_tags ON game;
DROP TRIGGER IF EXISTS trg_game_no_future_bookings ON game;
DROP TRIGGER IF EXISTS trg_game_closed_immutable ON game;
DROP TRIGGER IF EXISTS trg_game_code_pending_only ON game;
DROP TRIGGER IF EXISTS trg_game_insert_pending ON game;
DROP TRIGGER IF EXISTS trg_game_editor_admin ON game;
DROP TRIGGER IF EXISTS trg_game_edit_locked ON game;
DROP TRIGGER IF EXISTS trg_game_soft_delete_only ON game;
DROP TRIGGER IF EXISTS trg_game_photo_closed_game ON game_photo;
DROP TRIGGER IF EXISTS trg_game_characteristic_closed_game ON game_characteristic;
DROP TRIGGER IF EXISTS trg_game_characteristic_active_option ON game_characteristic;
DROP TRIGGER IF EXISTS trg_game_characteristic_single_choice ON game_characteristic;
DROP TRIGGER IF EXISTS trg_game_characteristic_required_tag ON game_characteristic;
DROP TRIGGER IF EXISTS trg_game_unit_closed_game ON game_unit;

-- Trigeri funktsioonid
DROP FUNCTION IF EXISTS f_trg_game_status_transition();
DROP FUNCTION IF EXISTS f_trg_game_activation_photo();
DROP FUNCTION IF EXISTS f_trg_game_activation_active_unit();
DROP FUNCTION IF EXISTS f_trg_game_activation_required_tags();
DROP FUNCTION IF EXISTS f_trg_game_no_future_bookings();
DROP FUNCTION IF EXISTS f_trg_game_closed_immutable();
DROP FUNCTION IF EXISTS f_trg_game_code_pending_only();
DROP FUNCTION IF EXISTS f_trg_game_insert_pending();
DROP FUNCTION IF EXISTS f_trg_game_editor_admin();
DROP FUNCTION IF EXISTS f_trg_game_edit_locked();
DROP FUNCTION IF EXISTS f_trg_game_soft_delete_only();
DROP FUNCTION IF EXISTS f_trg_game_part_of_closed_game();
DROP FUNCTION IF EXISTS f_trg_game_characteristic_active_option();
DROP FUNCTION IF EXISTS f_trg_game_characteristic_single_choice();
DROP FUNCTION IF EXISTS f_trg_game_characteristic_required_tag();

COMMIT;
