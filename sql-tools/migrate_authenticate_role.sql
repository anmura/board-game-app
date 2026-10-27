-- =====================================================================
-- Muudab olemasolevas andmebaasis (t242223) funktsiooni f_authenticate_app_user:
-- lisandub parameeter p_role_code, funktsioon kontrollib ka kasutaja rolli.
-- Uue andmebaasi puhul pole seda vaja: 04_functions.sql sisaldab juba uut versiooni.
-- =====================================================================

BEGIN;

-- Parameetrite arv muutub, seega CREATE OR REPLACE lisaks uue funktsiooni
-- vana kõrvale. Vana kahe parameetriga versioon kustutatakse.
DROP FUNCTION IF EXISTS f_authenticate_app_user(app_user.email%TYPE, TEXT);

CREATE OR REPLACE FUNCTION f_authenticate_app_user(
    p_email     app_user.email%TYPE,
    p_password  TEXT,
    p_role_code app_user_role.role_code%TYPE)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
RETURN EXISTS (
    SELECT 1
    FROM app_user
    INNER JOIN app_user_role ON app_user_role.app_user_id = app_user.app_user_id
    WHERE lower(app_user.email) = lower(p_email)
      AND app_user.app_user_status_code = 'ACTIVE'
      AND app_user.password_hash = extensions.crypt(p_password, app_user.password_hash)
      AND app_user_role.role_code = p_role_code);

COMMENT ON FUNCTION f_authenticate_app_user(app_user.email%TYPE, TEXT, app_user_role.role_code%TYPE) IS
'Kasutaja tuvastamine töökohta sisenemisel (kasutusjuht "Tuvasta kasutaja"). Tagastab TRUE, kui leidub
aktiivne kasutaja, kelle e-post (tõstutundetult) ja parool sobivad ning kellel on töökoha roll
(nt ADMIN halduri töökohas); muul juhul FALSE. Parooli võrreldakse bcrypt-räsiga (pgcrypto crypt),
räsi ise rakendusse ei jõua. Andmeid ei muuda.';

REVOKE EXECUTE ON FUNCTION f_authenticate_app_user(app_user.email%TYPE, TEXT, app_user_role.role_code%TYPE) FROM PUBLIC;

COMMIT;

-- Kontroll (parool Parool123 testandmetest):
-- SELECT f_authenticate_app_user('mari.tamm@lauamang.ee', 'Parool123', 'ADMIN');   -- TRUE: haldur
-- SELECT f_authenticate_app_user('liis.mets@gmail.com',   'Parool123', 'ADMIN');   -- FALSE: ainult mängija
-- SELECT f_authenticate_app_user('liis.mets@gmail.com',   'Parool123', 'PLAYER');  -- TRUE
