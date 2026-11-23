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

-- Kõigepealt sinu loodud laiendused (nt postgres_fdw, pgcrypto): DROP OWNED BY ei saa kustutada
-- laiendusele kuuluvaid objekte (nt välisandmete ümbrist postgres_fdw) eraldi.
-- CASCADE kustutab ka nendest sõltuvad objektid (välisserveri, kasutajavastenduse, välistabelid).
DO $$
DECLARE
    v_extension_name name;
BEGIN
    FOR v_extension_name IN
        SELECT extname FROM pg_extension WHERE extname <> 'plpgsql' ORDER BY extname
    LOOP
        BEGIN
            EXECUTE format('DROP EXTENSION %I CASCADE', v_extension_name);
        EXCEPTION
            WHEN insufficient_privilege THEN
                -- Laiendus ei ole sinu oma; DROP OWNED BY jätab selle samuti puutumata.
                RAISE NOTICE 'Laiendus % jäeti alles (pole omanik)', v_extension_name;
        END;
    END LOOP;
END;
$$;

DROP OWNED BY CURRENT_USER;

-- Kui skeem public kuulus sulle, kustus ka see; loome selle tagasi.
CREATE SCHEMA IF NOT EXISTS public;


COMMIT;


-- ROLLBACK;