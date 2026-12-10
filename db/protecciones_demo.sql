-- Protecciones de la demo pública. Se ejecuta con el usuario administrador, después de cargar db/demo.sql.
-- La aplicación se conecta con "demo_lector": puede leer y ejecutar las funciones de cálculo, pero no puede
-- insertar, modificar ni borrar nada (no tiene esos permisos y además todas sus transacciones son de solo lectura).
-- La contraseña del usuario se define aparte (no va en el repositorio).
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'demo_lector') THEN CREATE ROLE demo_lector LOGIN; END IF;
END $$;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
DO $$ DECLARE s text; BEGIN
  FOREACH s IN ARRAY ARRAY['core','cs','dt','ingesta','legado','liq','ops','tarifas','tr','demo'] LOOP
    EXECUTE format('REVOKE ALL ON ALL TABLES IN SCHEMA %I FROM demo_lector', s);
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO demo_lector', s);
    EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA %I TO demo_lector', s);
    EXECUTE format('GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA %I TO demo_lector', s);
  END LOOP;
END $$;
-- Ninguna función debe ejecutarse con los permisos de su dueño (eso permitiría escribir)
DO $$ DECLARE f text; BEGIN
  FOR f IN SELECT p.oid::regprocedure::text FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
           WHERE p.prosecdef AND n.nspname IN ('core','cs','dt','ingesta','legado','liq','ops','tarifas','tr','demo') LOOP
    EXECUTE format('ALTER FUNCTION %s SECURITY INVOKER', f);
  END LOOP;
END $$;
ALTER ROLE demo_lector SET default_transaction_read_only = on;
ALTER ROLE demo_lector SET statement_timeout = '10s';
ALTER ROLE demo_lector SET idle_in_transaction_session_timeout = '15s';
ALTER ROLE demo_lector CONNECTION LIMIT 20;
