-- =====================================================================
-- Ühe mängu piltidel ei tohi olla sama aadress ega sama allkiri (olemasolevas andmebaasis, nt t242223).
-- Samad kitsendused on ka failis db/init/01_create_tables.sql, seega uues andmebaasis seda faili vaja ei ole.
--
-- 1. Kontroll: kui see päring leiab ridu, siis tuleb need pildid enne parandada (muuta aadress või
--    allkiri või pilt eemaldada), muidu kitsenduse loomine ebaõnnestub.
-- =====================================================================

SELECT game_photo.game_id, game_photo.game_photo_id, game_photo.image_url, game_photo.caption
FROM game_photo
WHERE EXISTS (SELECT 1
              FROM game_photo AS other
              WHERE other.game_id = game_photo.game_id
                AND other.game_photo_id <> game_photo.game_photo_id
                AND (other.image_url = game_photo.image_url
                     OR lower(btrim(other.caption)) = lower(btrim(game_photo.caption))))
ORDER BY game_photo.game_id, game_photo.game_photo_id;

-- 2. Kitsendused
BEGIN;

ALTER TABLE game_photo
    ADD CONSTRAINT ak_game_photo_image_url UNIQUE (game_id, image_url);

-- Allkirjad on tõstutundetult erinevad, äärmisi tühikuid arvestamata; allkirjata pilte võib olla mitu.
CREATE UNIQUE INDEX ak_game_photo_caption ON game_photo (game_id, lower(btrim(caption)))
    WHERE caption IS NOT NULL;

COMMIT;
