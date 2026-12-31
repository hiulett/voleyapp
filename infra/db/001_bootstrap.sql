-- 001_bootstrap.sql
-- Línea base de seguridad de la base `voleyapp`: rol de ejecución de la API (`app_rw`),
-- privilegios mínimos y verificación de Row-Level Security (RLS).
--
-- Ejecutar como propietario/superusuario (voley_admin), dentro de una transacción (el script la abre):
--   psql -U voley_admin -d voleyapp -v ON_ERROR_STOP=1 -v app_rw_password="<contraseña>" -f 001_bootstrap.sql
--
-- Es idempotente: volver a ejecutarlo rota la contraseña de app_rw.

\set ON_ERROR_STOP on

BEGIN;

-- 1) Rol de ejecución de la API: sin superusuario, sin crear objetos, sin saltar RLS.
SELECT format(
  'CREATE ROLE app_rw LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD %L',
  :'app_rw_password'
)
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw')
\gexec

SELECT format(
  'ALTER ROLE app_rw WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS PASSWORD %L',
  :'app_rw_password'
)
\gexec

ALTER ROLE app_rw SET statement_timeout = '30s';
ALTER ROLE app_rw SET idle_in_transaction_session_timeout = '60s';

-- 2) Privilegios mínimos sobre la base y el esquema public
REVOKE ALL ON DATABASE voleyapp FROM PUBLIC;
GRANT CONNECT ON DATABASE voleyapp TO app_rw;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO app_rw;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO app_rw;

-- Los objetos que cree el rol migrador (voley_admin) quedan disponibles para app_rw.
ALTER DEFAULT PRIVILEGES FOR ROLE voley_admin IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_rw;
ALTER DEFAULT PRIVILEGES FOR ROLE voley_admin IN SCHEMA public
  GRANT USAGE, SELECT ON SEQUENCES TO app_rw;
ALTER DEFAULT PRIVILEGES FOR ROLE voley_admin IN SCHEMA public
  GRANT EXECUTE ON FUNCTIONS TO app_rw;

-- 3) Utilidad append-only (se usará en ledger_entries, payments, player_badges, audit_log, etc.)
CREATE OR REPLACE FUNCTION public.forbid_mutation() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Tabla append-only: %', TG_TABLE_NAME USING ERRCODE = 'insufficient_privilege';
END;
$$;

-- 4) Prueba de humo de RLS (objetos temporales que se eliminan al final)
CREATE TABLE public._rls_smoke (
  id bigserial PRIMARY KEY,
  academy_id uuid NOT NULL,
  note text
);
ALTER TABLE public._rls_smoke ENABLE ROW LEVEL SECURITY;
ALTER TABLE public._rls_smoke FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON public._rls_smoke
  USING (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid)
  WITH CHECK (academy_id = nullif(current_setting('app.academy_id', true), '')::uuid);
GRANT SELECT, INSERT, UPDATE, DELETE ON public._rls_smoke TO app_rw;
GRANT USAGE, SELECT ON SEQUENCE public._rls_smoke_id_seq TO app_rw;

SET LOCAL ROLE app_rw;
DO $verify$
DECLARE
  a uuid := '11111111-1111-4111-8111-111111111111';
  b uuid := '22222222-2222-4222-8222-222222222222';
  n integer;
BEGIN
  -- La academia A inserta y ve su propia fila
  PERFORM set_config('app.academy_id', a::text, true);
  INSERT INTO public._rls_smoke (academy_id, note) VALUES (a, 'fila academia A');
  SELECT count(*) INTO n FROM public._rls_smoke;
  IF n <> 1 THEN
    RAISE EXCEPTION 'RLS: la academia A debería ver 1 fila y ve %', n;
  END IF;

  -- La academia B no ve filas de la academia A
  PERFORM set_config('app.academy_id', b::text, true);
  SELECT count(*) INTO n FROM public._rls_smoke;
  IF n <> 0 THEN
    RAISE EXCEPTION 'RLS: la academia B ve % filas de la academia A', n;
  END IF;

  -- La academia B no puede insertar una fila de la academia A (WITH CHECK)
  BEGIN
    INSERT INTO public._rls_smoke (academy_id, note) VALUES (a, 'intruso');
    RAISE EXCEPTION 'RLS: la academia B pudo insertar una fila de la academia A';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- esperado
  END;

  -- Sin academia en el contexto no se ve nada (falla cerrado)
  PERFORM set_config('app.academy_id', '', true);
  SELECT count(*) INTO n FROM public._rls_smoke;
  IF n <> 0 THEN
    RAISE EXCEPTION 'RLS: sin academia en contexto se ven % filas', n;
  END IF;
END
$verify$;
RESET ROLE;

DROP TABLE public._rls_smoke;

COMMIT;

\echo 'RLS_OK: bootstrap completado y aislamiento entre academias verificado'
