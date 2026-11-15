-- =====================================================================
-- Ülesanne 5: isikute laadimine apex2 andmebaasist testandmed (postgres_fdw)
--
-- Rakendus käivitab selle faili ise (ExternalDataLoader), kui .env failis on
-- TESTANDMED_PASSWORD ja välistabelit valine.isik_sisend veel pole.
-- Muutujad :'testandmed_...' asendab rakendus .env / keskkonnamuutujate
-- väärtustega. psql-is saab faili käivitada nii:
--   \set testandmed_host 'apex2.taltech.ee'
--   \set testandmed_port '5432'
--   \set testandmed_dbname 'testandmed'
--   \set testandmed_user 't242223'
--   \set testandmed_password '...'
--   \i load_testandmed.sql
--
-- Projektis on isik ja kasutajakonto üks tabel (app_user), kasutajakonto
-- rolli vaste on role_assignment. Riikide tabelit (Riik) projektis ei ole,
-- seega riikide välistabelist andmeid ei kopeerita. Isikute lähteandmete struktuur:
--   {"riik": "EST", "isikud": [{"isikukood", "eesnimi", "perekonnanimi",
--     "email", "synni_aeg", "seisund", "aadress", "parool"}, ...]}
-- Isikukoodi, sünniaega ja aadressi app_user ei hoia.
-- Parool on lähteandmetes avatekstina; app_user lubab ainult bcrypt-räsi
-- (chk_app_user_password_hash_bcrypt), seega räsitakse see laadimisel.
-- Kordused (sama e-post tõstutundetult) jäetakse vahele.
-- =====================================================================

BEGIN;

-- Laiendused on samas eraldi skeemis kui pgcrypto (vt 04_functions.sql).
CREATE SCHEMA IF NOT EXISTS extensions;
CREATE EXTENSION IF NOT EXISTS postgres_fdw SCHEMA extensions;

CREATE SERVER minu_testandmete_server_apex FOREIGN DATA WRAPPER postgres_fdw
    OPTIONS (host :'testandmed_host', dbname :'testandmed_dbname', port :'testandmed_port');

CREATE USER MAPPING FOR CURRENT_USER SERVER minu_testandmete_server_apex
    OPTIONS (user :'testandmed_user', password :'testandmed_password');

-- Välised tabelid on eraldi skeemis, rakenduse rollil sellele ligipääsu pole.
CREATE SCHEMA IF NOT EXISTS valine;
REVOKE ALL ON SCHEMA valine FROM PUBLIC;

CREATE FOREIGN TABLE valine.isik_sisend (
    isik JSONB
) SERVER minu_testandmete_server_apex
  OPTIONS (schema_name 'public', table_name 'isik_jsonb', updatable 'false');

-- Riikide andmed (ISO 3166-1). Projektis riikide tabelit pole, seega andmeid ei kopeerita;
-- välistabel võimaldab neid vajadusel lugeda, nt
-- SELECT riik ->> 'Alpha-3 code', riik ->> 'English short name lower case' FROM valine.riik_sisend;
CREATE FOREIGN TABLE valine.riik_sisend (
    riik JSONB
) SERVER minu_testandmete_server_apex
  OPTIONS (schema_name 'public', table_name 'riik_jsonb', updatable 'false');

-- Isikud: ainult elus isikud (seisund = 1), kõik kontod on aktiivsed.
INSERT INTO app_user (app_user_status_code, email, given_name, family_name, password_hash)
SELECT 'ACTIVE',
       lahteandmed.email,
       nullif(trim(lahteandmed.eesnimi), ''),
       nullif(trim(lahteandmed.perekonnanimi), ''),
       extensions.crypt(lahteandmed.parool, extensions.gen_salt('bf', 6))
FROM valine.isik_sisend
CROSS JOIN LATERAL jsonb_to_recordset(isik_sisend.isik -> 'isikud') AS lahteandmed (
    email         VARCHAR(254),
    eesnimi       VARCHAR(50),
    perekonnanimi VARCHAR(50),
    seisund       SMALLINT,
    parool        TEXT)
WHERE lahteandmed.seisund = 1
  AND lahteandmed.email ~ '^[^[:space:]]+@[^[:space:]]+$'
  AND lahteandmed.parool IS NOT NULL
  AND (nullif(trim(lahteandmed.eesnimi), '') IS NOT NULL
       OR nullif(trim(lahteandmed.perekonnanimi), '') IS NOT NULL)
ON CONFLICT ((lower(email))) DO NOTHING;

-- Kasutajakontod: igale laaditud isikule mängija roll (seos e-posti kaudu).
INSERT INTO role_assignment (app_user_id, role_code)
SELECT app_user.app_user_id, 'PLAYER'
FROM app_user
WHERE lower(app_user.email) IN (SELECT lower(lahteandmed.email)
                                FROM valine.isik_sisend
                                CROSS JOIN LATERAL jsonb_to_recordset(isik_sisend.isik -> 'isikud')
                                    AS lahteandmed (email VARCHAR(254), seisund SMALLINT)
                                WHERE lahteandmed.seisund = 1)
ON CONFLICT (app_user_id, role_code) DO NOTHING;

COMMIT;

-- Kontroll:
-- SELECT jsonb_pretty(isik) FROM valine.isik_sisend LIMIT 1;
-- SELECT count(*) FROM app_user;

-- ---------------------------------------------------------------------
-- Kustutamise laused (dokumendi jaoks; lõppversioonis EI käivitata)
-- ---------------------------------------------------------------------
-- DROP FOREIGN TABLE IF EXISTS valine.riik_sisend CASCADE;
-- DROP FOREIGN TABLE IF EXISTS valine.isik_sisend CASCADE;
-- DROP USER MAPPING IF EXISTS FOR CURRENT_USER SERVER minu_testandmete_server_apex;
-- DROP SERVER IF EXISTS minu_testandmete_server_apex CASCADE;
-- DROP SCHEMA IF EXISTS valine CASCADE;
-- DROP EXTENSION IF EXISTS postgres_fdw CASCADE;
