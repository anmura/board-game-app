-- =====================================================================
-- Tühjendab sinu andmebaasi (nt t242223): kustutab kõik objektid, mille
-- omanik oled sina (tabelid, vaated, funktsioonid, domeenid, skeem extensions).
-- Pärast seda loob rakendus käivitumisel kõik uuesti db/init skriptidest.
--
-- Käivita ühenduses, mille andmebaas on sama nimega kui kasutaja (t242223).
-- Kui andmebaas on muu, katkestab kontroll tehingu ja midagi ei kustutata.
-- =====================================================================

BEGIN;

DO $$
BEGIN
    IF current_database() <> current_user THEN
        RAISE EXCEPTION 'Vale andmebaas'
            USING DETAIL = format('Ühendus on andmebaasiga %s, oodati %s', current_database(), current_user);
    END IF;
END;
$$;

DROP OWNED BY CURRENT_USER;

-- Kui skeem public kuulus sulle, kustus ka see; loome selle tagasi.
CREATE SCHEMA IF NOT EXISTS public;

COMMIT;