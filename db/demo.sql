--
-- PostgreSQL database dump
--

\restrict h04l4mk2gY8J5kMgsiGZmBAHgXC3ZiE5ROyYB1ZMwlVpgCoXr7t4MYI8zRrWyia

-- Dumped from database version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)
-- Dumped by pg_dump version 16.15 (Ubuntu 16.15-0ubuntu0.24.04.1)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: core; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA core;


--
-- Name: cs; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA cs;


--
-- Name: demo; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA demo;


--
-- Name: dt; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA dt;


--
-- Name: ingesta; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA ingesta;


--
-- Name: SCHEMA ingesta; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA ingesta IS 'Bandeja de entrada de datos externos (data del DT, movilizaciones, servicios del puerto). TI escribe aquí y llama a ingesta.procesar().';


--
-- Name: legado; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA legado;


--
-- Name: SCHEMA legado; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA legado IS 'Objetos de la versión 1 del cotizador. Sin uso; se conservan como respaldo.';


--
-- Name: liq; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA liq;


--
-- Name: ops; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA ops;


--
-- Name: tarifas; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA tarifas;


--
-- Name: tr; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA tr;


--
-- Name: bl_base(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.bl_base(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$ SELECT regexp_replace(upper(regexp_replace(coalesce(p, ''), '\s', '', 'g')), '^[A-Z]{4}(?=[0-9])', '') $$;


--
-- Name: digitos(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.digitos(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$ SELECT nullif(regexp_replace(split_part(coalesce(p, ''), '.', 1), '\D', '', 'g'), '') $$;


--
-- Name: firmar_sin_huella(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.firmar_sin_huella(p_nombre text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE v text := trim(coalesce(p_nombre, '')); f text; n int; out jsonb := '{}';
BEGIN
  IF v = '' THEN RAISE EXCEPTION 'Falta el nombre'; END IF;
  f := v || ' (firma posterior)';
  UPDATE liq.liquidacion SET emitido_por = f WHERE emitido_por IS NULL;           GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('liquidaciones', n);
  UPDATE liq.evento SET usuario = f WHERE usuario IS NULL;                         GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('eventos_liquidacion', n);
  UPDATE liq.solicitante SET registrado_por = f WHERE registrado_por IS NULL;      GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('solicitantes', n);
  UPDATE tarifas.tarifario SET cargado_por = f WHERE cargado_por IS NULL;          GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('tarifarios', n);
  UPDATE tarifas.codigo_facturacion SET actualizado_por = f WHERE actualizado_por IS NULL; GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('codigos_facturacion', n);
  UPDATE tr.servicio SET registrado_por = f WHERE registrado_por IS NULL;          GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('servicios_transporte', n);
  UPDATE tr.evento SET usuario = f WHERE usuario IS NULL;                          GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('eventos_transporte', n);
  UPDATE tr.cupo SET actualizado_por = f WHERE actualizado_por IS NULL;            GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('cupos', n);
  UPDATE ops.importacion SET creado_por = f WHERE creado_por IS NULL;              GET DIAGNOSTICS n = ROW_COUNT; out := out || jsonb_build_object('cargas', n);
  RETURN out;
END $$;


--
-- Name: iso6346_valido(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.iso6346_valido(p text) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    AS $_$
DECLARE
  c text := upper(trim(coalesce(p,'')));
  letras constant text := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  valores constant int[] := ARRAY[10,12,13,14,15,16,17,18,19,20,21,23,24,25,26,27,28,29,30,31,32,34,35,36,37,38];
  s int := 0; v int; ch text;
BEGIN
  IF c !~ '^[A-Z]{4}\d{7}$' THEN RETURN false; END IF;
  FOR i IN 1..10 LOOP
    ch := substr(c, i, 1);
    v := CASE WHEN i <= 4 THEN valores[strpos(letras, ch)] ELSE ch::int END;
    s := s + v * (2 ^ (i-1))::int;
  END LOOP;
  RETURN (s % 11) % 10 = substr(c, 11, 1)::int;
END $_$;


--
-- Name: norm(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.norm(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT NULLIF(regexp_replace(upper(trim(translate(coalesce(p,''),
         'ÁÉÍÓÚÜÑáéíóúüñ', 'AEIOUUNAEIOUUN'))), '\s+', ' ', 'g'), '')
$$;


--
-- Name: salud(); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.salud() RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
  WITH rec AS (
    SELECT c.tipo_servicio, EXISTS (SELECT 1 FROM liq.acuerdo(c, coalesce(c.fecha_salida_balanza, current_date))) con
    FROM dt.contenedor c WHERE c.fecha_ingreso_balanza >= current_date - 30)
  SELECT jsonb_build_object(
    'cargas', (SELECT jsonb_agg(x ORDER BY x->>'tipo') FROM (
                 SELECT jsonb_build_object('tipo', tipo, 'ultima', max(creado_en), 'archivo', (array_agg(archivo ORDER BY creado_en DESC))[1]) x
                 FROM ops.importacion WHERE coalesce(creado_por, '') NOT ILIKE '%prueba%' GROUP BY tipo) t),
    'dato_dt_hasta', (SELECT max(fecha_ingreso_balanza) FROM dt.contenedor),
    'dato_mov_hasta', (SELECT max(fecha) FROM ops.movilizacion),
    'cobertura', (SELECT jsonb_object_agg(tipo_servicio, jsonb_build_object('total', t, 'con_tarifa', n))
                  FROM (SELECT tipo_servicio, count(*) t, count(*) FILTER (WHERE con) n FROM rec GROUP BY 1) z),
    'contenedores', (SELECT count(*) FROM dt.contenedor),
    'standby', (SELECT count(*) FROM dt.contenedor_standby),
    'pendientes_datos', (SELECT count(*) FROM dt.contenedor_pendiente),
    'tarifarios_vigentes', (SELECT count(*) FROM tarifas.tarifario WHERE vigente_hasta IS NULL),
    'liquidaciones', (SELECT jsonb_object_agg(estado, n) FROM (SELECT estado, count(*) n FROM liq.liquidacion GROUP BY 1) z),
    'transporte_atrasados', (SELECT count(*) FROM tr.v_atrasados),
    'vacios_vencidos', (SELECT count(*) FROM tr.v_vacios_pendientes WHERE semaforo = 'VENCIDO'),
    'sin_huella', core.sin_huella(),
    'filas_crudas', (SELECT count(*) FROM ops.importacion_fila),
    'tamano_base', pg_size_pretty(pg_database_size(current_database())),
    'calculado', now())
$$;


--
-- Name: sin_huella(); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.sin_huella() RETURNS integer
    LANGUAGE sql STABLE
    AS $$
  SELECT ((SELECT count(*) FROM liq.liquidacion WHERE emitido_por IS NULL)
        + (SELECT count(*) FROM liq.evento WHERE usuario IS NULL)
        + (SELECT count(*) FROM liq.solicitante WHERE registrado_por IS NULL)
        + (SELECT count(*) FROM tarifas.tarifario WHERE cargado_por IS NULL)
        + (SELECT count(*) FROM tarifas.codigo_facturacion WHERE actualizado_por IS NULL)
        + (SELECT count(*) FROM tr.servicio WHERE registrado_por IS NULL)
        + (SELECT count(*) FROM tr.evento WHERE usuario IS NULL)
        + (SELECT count(*) FROM tr.cupo WHERE actualizado_por IS NULL)
        + (SELECT count(*) FROM ops.importacion WHERE creado_por IS NULL))::int
$$;


--
-- Name: to_fecha(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.to_fecha(p text) RETURNS date
    LANGUAGE plpgsql IMMUTABLE
    AS $_$
DECLARE v text := lower(trim(coalesce(p, ''))); m text[]; mes int;
BEGIN
  IF v ~ '^\d{4}-\d{2}-\d{2}' THEN RETURN left(v, 10)::date; END IF;
  IF v ~ '^\d{1,2}/\d{1,2}/\d{4}$' THEN RETURN to_date(v, 'MM/DD/YYYY'); END IF;
  m := regexp_match(v, '(\d{1,2})\s+de\s+([a-záéíóú]+)\s+(?:de|del)\s+(\d{4})');
  IF m IS NOT NULL THEN
    mes := array_position(ARRAY['enero','febrero','marzo','abril','mayo','junio','julio','agosto','septiembre','octubre','noviembre','diciembre'],
                          replace(m[2], 'setiembre', 'septiembre'));
    IF mes IS NOT NULL THEN RETURN make_date(m[3]::int, mes, m[1]::int); END IF;
  END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN RETURN NULL;
END $_$;


--
-- Name: to_fecha_semana(text, integer); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.to_fecha_semana(p text, p_semana integer) RETURNS date
    LANGUAGE plpgsql IMMUTABLE
    AS $$
DECLARE v text := trim(coalesce(p,'')); a int; b int; y int; c1 date; c2 date;
BEGIN
  IF v ~ '^\d{4}-\d{2}-\d{2}' THEN RETURN left(v,10)::date; END IF;
  IF v !~ '^\d{1,2}/\d{1,2}/\d{4}' THEN RETURN NULL; END IF;
  a := split_part(v,'/',1)::int; b := split_part(v,'/',2)::int; y := left(split_part(v,'/',3),4)::int;
  BEGIN c1 := make_date(y, b, a); EXCEPTION WHEN others THEN c1 := NULL; END;  -- día/mes
  BEGIN c2 := make_date(y, a, b); EXCEPTION WHEN others THEN c2 := NULL; END;  -- mes/día
  IF c1 IS NULL OR c2 IS NULL OR c1 = c2 OR p_semana IS NULL THEN RETURN coalesce(c1, c2); END IF;
  RETURN CASE WHEN abs(extract(week FROM c2)::int - p_semana) < abs(extract(week FROM c1)::int - p_semana)
              THEN c2 ELSE c1 END;
END $$;


--
-- Name: to_hora(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.to_hora(p text) RETURNS time without time zone
    LANGUAGE plpgsql IMMUTABLE
    AS $$
BEGIN
  IF trim(coalesce(p, '')) ~ '^\d{1,2}:\d{2}(:\d{2})?' THEN RETURN substring(trim(p) from '^\d{1,2}:\d{2}(?::\d{2})?')::time; END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN RETURN NULL;
END $$;


--
-- Name: to_num(text); Type: FUNCTION; Schema: core; Owner: -
--

CREATE FUNCTION core.to_num(p text) RETURNS numeric
    LANGUAGE plpgsql IMMUTABLE
    AS $_$
DECLARE v text := regexp_replace(coalesce(p,''), '[\s$,]', '', 'g');
BEGIN
  IF v ~ '^-?\d+(\.\d+)?$' THEN RETURN v::numeric; END IF;
  RETURN NULL;
EXCEPTION WHEN others THEN RETURN NULL;
END $_$;


--
-- Name: actualizar(integer, jsonb, text); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.actualizar(p_id integer, p jsonb, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE antes jsonb; despues jsonb; k text;
BEGIN
  FOR k IN SELECT jsonb_object_keys(p) LOOP
    IF k NOT IN ('modalidad','cobra_almacenaje','nave','orden_servicio','bultos','unidad_bulto','peso_kg','m2','ubicacion',
                 'fecha_ingreso','horas_montacarga','horas_cuadrilla','observacion') THEN
      RAISE EXCEPTION 'No se puede cambiar el campo %', k;
    END IF;
  END LOOP;
  SELECT to_jsonb(c) INTO antes FROM cs.carga c WHERE id = p_id;
  IF antes IS NULL THEN RAISE EXCEPTION 'No existe la carga %', p_id; END IF;
  UPDATE cs.carga c SET
    modalidad        = CASE WHEN p ? 'modalidad' THEN p->>'modalidad' ELSE c.modalidad END,
    cobra_almacenaje = CASE WHEN p ? 'cobra_almacenaje' THEN (p->>'cobra_almacenaje')::boolean ELSE c.cobra_almacenaje END,
    nave             = CASE WHEN p ? 'nave' THEN nullif(upper(trim(p->>'nave')),'') ELSE c.nave END,
    orden_servicio   = CASE WHEN p ? 'orden_servicio' THEN nullif(trim(p->>'orden_servicio'),'') ELSE c.orden_servicio END,
    bultos           = CASE WHEN p ? 'bultos' THEN nullif(p->>'bultos','')::numeric ELSE c.bultos END,
    unidad_bulto     = CASE WHEN p ? 'unidad_bulto' THEN nullif(upper(trim(p->>'unidad_bulto')),'') ELSE c.unidad_bulto END,
    peso_kg          = CASE WHEN p ? 'peso_kg' THEN nullif(p->>'peso_kg','')::numeric ELSE c.peso_kg END,
    m2               = CASE WHEN p ? 'm2' THEN nullif(p->>'m2','')::numeric ELSE c.m2 END,
    ubicacion        = CASE WHEN p ? 'ubicacion' THEN nullif(upper(trim(p->>'ubicacion')),'') ELSE c.ubicacion END,
    fecha_ingreso    = CASE WHEN p ? 'fecha_ingreso' THEN nullif(p->>'fecha_ingreso','')::date ELSE c.fecha_ingreso END,
    horas_montacarga = CASE WHEN p ? 'horas_montacarga' THEN coalesce(nullif(p->>'horas_montacarga','')::numeric,0) ELSE c.horas_montacarga END,
    horas_cuadrilla  = CASE WHEN p ? 'horas_cuadrilla' THEN coalesce(nullif(p->>'horas_cuadrilla','')::numeric,0) ELSE c.horas_cuadrilla END,
    observacion      = CASE WHEN p ? 'observacion' THEN nullif(trim(p->>'observacion'),'') ELSE c.observacion END
  WHERE id = p_id;
  SELECT to_jsonb(c) INTO despues FROM cs.carga c WHERE id = p_id;
  INSERT INTO cs.evento (carga_id, tipo, detalle, usuario) VALUES (p_id, 'CAMBIO',
    (SELECT jsonb_object_agg(key, jsonb_build_object('antes', antes->key, 'despues', despues->key))
     FROM jsonb_each(despues) WHERE despues->key IS DISTINCT FROM antes->key), p_usuario);
END $$;


--
-- Name: calcular_mes(bigint, date); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.calcular_mes(p_ruc bigint, p_mes date) RETURNS TABLE(carga_id integer, bl text, nave text, orden_servicio text, bultos numeric, unidad_bulto text, peso_kg numeric, ubicacion text, fecha_ingreso date, fecha_salida date, motivo_salida text, dias integer, sobre_umbral boolean, periodos jsonb, importe numeric)
    LANGUAGE plpgsql STABLE
    AS $$
#variable_conflict use_column
DECLARE
  v_cli core.cliente := cs.cliente_por_ruc(p_ruc);
  v_fin date := (date_trunc('month', p_mes) + interval '1 month - 1 day')::date;
  v_tar tarifas.tarifario := cs.tarifario(v_cli.id, v_fin);
BEGIN
  RETURN QUERY
  WITH c AS (
    SELECT c.*, cs.dias_mes(c.fecha_ingreso, c.fecha_salida, p_mes) AS d,
           coalesce(c.peso_kg, 0) >= coalesce(v_tar.umbral_kg, 1000) AS mayor
    FROM cs.carga c
    WHERE c.cliente_id = v_cli.id AND c.cobra_almacenaje
  ), p AS (
    SELECT c.id, per.periodo, per.codigo_rubro,
           greatest(0, least(c.d, coalesce(per.dia_hasta, 100000)) - (per.dia_desde - 1)) AS dp,
           CASE WHEN c.mayor THEN per.tarifa_mayor ELSE per.tarifa_menor END AS tarifa,
           CASE WHEN c.mayor THEN c.peso_kg / 1000.0 ELSE 1 END AS factor
    FROM c JOIN tarifas.cs_periodo per ON per.tarifario_id = v_tar.id
    WHERE c.d > 0
  ), pa AS (
    SELECT p.id, jsonb_agg(jsonb_build_object('periodo', p.periodo, 'dias', p.dp, 'tarifa', p.tarifa,
                 'factor_tn', round(p.factor, 3), 'importe', round(p.dp * p.tarifa * p.factor, 4)) ORDER BY p.periodo) AS periodos,
           round(sum(p.dp * p.tarifa * p.factor), 2) AS importe
    FROM p WHERE p.dp > 0 GROUP BY p.id
  )
  SELECT c.id, c.bl, c.nave, c.orden_servicio, c.bultos, c.unidad_bulto, c.peso_kg, c.ubicacion, c.fecha_ingreso,
         CASE WHEN c.fecha_salida <= v_fin THEN c.fecha_salida END,
         CASE WHEN c.fecha_salida <= v_fin THEN c.motivo_salida END,
         c.d, c.mayor, pa.periodos, pa.importe
  FROM c JOIN pa ON pa.id = c.id
  ORDER BY c.bl;
END $$;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: carga; Type: TABLE; Schema: cs; Owner: -
--

CREATE TABLE cs.carga (
    id integer NOT NULL,
    cliente_id integer NOT NULL,
    bl text NOT NULL,
    modalidad text NOT NULL,
    cobra_almacenaje boolean NOT NULL,
    nave text,
    orden_servicio text,
    bultos numeric(12,2),
    unidad_bulto text,
    peso_kg numeric(12,2),
    m2 numeric(12,2),
    ubicacion text,
    fecha_ingreso date,
    horas_montacarga numeric(6,2) DEFAULT 0 NOT NULL,
    horas_cuadrilla numeric(6,2) DEFAULT 0 NOT NULL,
    observacion text,
    fecha_salida date,
    motivo_salida text,
    detalle_salida text,
    creado_por text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT carga_check CHECK (((fecha_salida IS NULL) = (motivo_salida IS NULL))),
    CONSTRAINT carga_check1 CHECK (((fecha_salida IS NULL) OR (fecha_ingreso IS NULL) OR (fecha_salida >= fecha_ingreso))),
    CONSTRAINT carga_modalidad_check CHECK ((modalidad = ANY (ARRAY['ALMACEN'::text, 'DEPOSITO_SIMPLE'::text]))),
    CONSTRAINT carga_motivo_salida_check CHECK ((motivo_salida = ANY (ARRAY['RETIRO'::text, 'DESTRUCCION_SUNAT'::text, 'ADJUDICACION_SUNAT'::text, 'OTRO'::text]))),
    CONSTRAINT carga_peso_kg_check CHECK ((peso_kg >= (0)::numeric))
);


--
-- Name: carga_por_bl(text, bigint); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.carga_por_bl(p_bl text, p_ruc bigint DEFAULT NULL::bigint) RETURNS cs.carga
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE c cs.carga;
BEGIN
  SELECT k.* INTO c FROM cs.carga k JOIN core.cliente cl ON cl.id = k.cliente_id
  WHERE k.bl = upper(trim(p_bl)) AND (p_ruc IS NULL OR cl.ruc = p_ruc)
  ORDER BY (k.fecha_salida IS NULL) DESC, k.fecha_ingreso DESC NULLS LAST, k.id DESC LIMIT 1;
  IF c.id IS NULL THEN RAISE EXCEPTION 'No hay información del BL % en el registro de carga suelta', upper(trim(p_bl)); END IF;
  RETURN c;
END $$;


--
-- Name: cliente; Type: TABLE; Schema: core; Owner: -
--

CREATE TABLE core.cliente (
    id integer NOT NULL,
    ruc bigint,
    razon_social text NOT NULL,
    nombre_corto text NOT NULL,
    alias text[] DEFAULT '{}'::text[] NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    tipo text DEFAULT 'CLIENTE'::text NOT NULL,
    CONSTRAINT cliente_tipo_check CHECK ((tipo = ANY (ARRAY['CLIENTE'::text, 'AGENCIA'::text])))
);


--
-- Name: cliente_por_ruc(bigint); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.cliente_por_ruc(p_ruc bigint) RETURNS core.cliente
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE c core.cliente;
BEGIN
  SELECT * INTO c FROM core.cliente WHERE ruc = coalesce(p_ruc, 20220476244);
  IF c.id IS NULL THEN RAISE EXCEPTION 'No existe el cliente con RUC %', p_ruc; END IF;
  RETURN c;
END $$;


--
-- Name: deposito_json(text, date, jsonb); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.deposito_json(p_bl text, p_fecha_salida date DEFAULT NULL::date, p_ajustes jsonb DEFAULT '{}'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
  c        cs.carga := cs.carga_por_bl(p_bl);
  v_cli    core.cliente;
  v_sal    date := coalesce(p_fecha_salida, c.fecha_salida, current_date);
  v_tar    tarifas.tarifario := cs.tarifario(c.cliente_id, v_sal);
  v_igv    numeric := (SELECT valor FROM core.parametro WHERE clave = 'IGV');
  v_lineas jsonb;
  v_alert  jsonb := '[]'::jsonb;
  v_dias   int;
BEGIN
  SELECT * INTO v_cli FROM core.cliente WHERE id = c.cliente_id;
  IF c.fecha_ingreso IS NOT NULL AND v_sal < c.fecha_ingreso THEN
    RAISE EXCEPTION 'La fecha de salida (%) es anterior al ingreso (%)', to_char(v_sal,'DD/MM/YYYY'), to_char(c.fecha_ingreso,'DD/MM/YYYY');
  END IF;
  v_dias := v_sal - c.fecha_ingreso;
  v_lineas := liq.aplicar_ajustes(cs.deposito_lineas(p_bl, v_sal), p_ajustes, v_igv);

  IF c.modalidad <> 'DEPOSITO_SIMPLE' THEN
    v_alert := v_alert || jsonb_build_object('nivel','medio','mensaje',
      'Este BL está registrado como carga en almacén: su almacenaje se cobra en la liquidación mensual');
  END IF;
  IF c.fecha_ingreso IS NULL THEN
    v_alert := v_alert || jsonb_build_object('nivel','medio','mensaje','El BL no tiene fecha de ingreso registrada');
  ELSIF v_dias > v_tar.dias_libres THEN
    v_alert := v_alert || jsonb_build_object('nivel','alto','mensaje', format(
      '%s días en depósito: supera los %s días libres. La tarifa de almacenaje para carga terrestre no está definida en el tarifario: confirmar con comercial',
      v_dias, v_tar.dias_libres));
  END IF;
  IF c.horas_montacarga = 0 AND c.horas_cuadrilla = 0 THEN
    v_alert := v_alert || jsonb_build_object('nivel','medio','mensaje','No hay horas de montacarga ni cuadrilla registradas al ingreso');
  END IF;
  IF c.fecha_salida IS NULL THEN
    v_alert := v_alert || jsonb_build_object('nivel','info','mensaje','La carga sigue en stock: al emitir puedes registrar su salida');
  END IF;

  RETURN jsonb_build_object(
    'version_formato', 1,
    'tipo', 'CS_DEPOSITO',
    'emisor', jsonb_build_object('empresa', 'DEPOSITO TEMPORAL DEMO S.A.C.', 'sede', 'DT CALLAO'),
    'cliente', jsonb_build_object('ruc', v_cli.ruc, 'razon_social', v_cli.razon_social),
    'tarifario', jsonb_build_object('codigo', v_tar.codigo, 'vigente_desde', v_tar.vigente_desde),
    'servicio', jsonb_build_object(
        'bl', c.bl, 'contenedor', 'CARGA SUELTA', 'descripcion', 'Carga suelta en depósito simple',
        'carga_id', c.id, 'nave', c.nave, 'orden_servicio', c.orden_servicio, 'bultos', c.bultos,
        'unidad_bulto', c.unidad_bulto, 'peso_kg', c.peso_kg, 'm2', c.m2, 'ubicacion', c.ubicacion,
        'horas_montacarga_ingreso', c.horas_montacarga, 'horas_cuadrilla_ingreso', c.horas_cuadrilla,
        'fecha_ingreso', c.fecha_ingreso, 'fecha_retiro', v_sal, 'dias_en_deposito', v_dias, 'dias_libres', v_tar.dias_libres),
    'moneda', 'USD',
    'igv_tasa', v_igv,
    'lineas', v_lineas,
    'totales', liq.totales(v_lineas),
    'totales_por_unidad', liq.totales_por_unidad(v_lineas),
    'alertas', v_alert);
END $$;


--
-- Name: deposito_lineas(text, date); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.deposito_lineas(p_bl text, p_fecha_salida date DEFAULT NULL::date) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
  c      cs.carga := cs.carga_por_bl(p_bl);
  v_sal  date := coalesce(p_fecha_salida, c.fecha_salida, current_date);
  v_tar  tarifas.tarifario := cs.tarifario(c.cliente_id, v_sal);
BEGIN
  RETURN (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'item', r.n, 'regla_id', r.id, 'codigo_rubro', r.codigo_rubro,
      'concepto', r.concepto, 'unidad_negocio', r.unidad_negocio,
      'origen', CASE WHEN r.disparador = 'MANUAL' THEN 'MANUAL' ELSE 'TARIFARIO' END,
      'tarifa', r.monto,
      'cantidad', CASE r.disparador
                    WHEN 'CS_INGRESO'    THEN 1
                    WHEN 'CS_TRANSPORTE' THEN 2
                    WHEN 'CS_MONTACARGA' THEN c.horas_montacarga * 2   -- horas de recepción + las mismas para despacho
                    WHEN 'CS_CUADRILLA'  THEN c.horas_cuadrilla * 2
                    ELSE 1 END,
      'unidad', r.unidad,
      'opcional', r.disparador = 'MANUAL' OR r.removible,
      'incluido', r.disparador <> 'MANUAL',
      'editable', r.disparador <> 'CS_INGRESO',
      'nota', CASE r.disparador
                WHEN 'CS_MONTACARGA' THEN format('%s h al recibir + %s h al despachar', c.horas_montacarga, c.horas_montacarga)
                WHEN 'CS_CUADRILLA'  THEN format('%s h al recibir + %s h al despachar', c.horas_cuadrilla, c.horas_cuadrilla)
                WHEN 'CS_TRANSPORTE' THEN 'Vueltas de transporte'
                ELSE r.pendiente END)
      ORDER BY r.orden, r.id), '[]'::jsonb)
    FROM (SELECT g.*, row_number() OVER (ORDER BY g.orden, g.id) AS n
          FROM tarifas.regla g WHERE g.tarifario_id = v_tar.id AND g.activo) r);
END $$;


--
-- Name: dias_mes(date, date, date); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.dias_mes(p_ingreso date, p_salida date, p_mes date) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT greatest(0,
    least(coalesce(p_salida, fin), fin) - greatest(coalesce(p_ingreso, ini - 1), ini - 1))
  FROM (SELECT date_trunc('month', p_mes)::date AS ini,
               (date_trunc('month', p_mes) + interval '1 month - 1 day')::date AS fin) m
$$;


--
-- Name: emitir_deposito(text, date, jsonb, text, text, boolean); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.emitir_deposito(p_bl text, p_fecha_salida date, p_ajustes jsonb DEFAULT '{}'::jsonb, p_usuario text DEFAULT NULL::text, p_origen text DEFAULT 'REAL'::text, p_registrar_salida boolean DEFAULT true) RETURNS TABLE(liquidacion_id bigint, version integer, reemplazo_id bigint)
    LANGUAGE plpgsql
    AS $$
DECLARE
  c cs.carga := cs.carga_por_bl(p_bl);
  v_sal date := coalesce(p_fecha_salida, c.fecha_salida, current_date);
BEGIN
  IF p_registrar_salida AND c.fecha_salida IS NULL AND p_origen = 'REAL' THEN
    PERFORM cs.registrar_salida(c.id, v_sal, 'RETIRO', 'Registrada al emitir la liquidación', p_usuario);
  END IF;
  RETURN QUERY SELECT * FROM liq.guardar(cs.deposito_json(p_bl, v_sal, p_ajustes), v_sal, 'CS_DEPOSITO', p_usuario, p_origen);
END $$;


--
-- Name: emitir_mensual(bigint, date, jsonb, text, text); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.emitir_mensual(p_ruc bigint, p_mes date, p_ajustes jsonb DEFAULT '{}'::jsonb, p_usuario text DEFAULT NULL::text, p_origen text DEFAULT 'REAL'::text) RETURNS TABLE(liquidacion_id bigint, version integer, reemplazo_id bigint)
    LANGUAGE sql
    AS $$
  SELECT * FROM liq.guardar(cs.mensual_json(p_ruc, p_mes, p_ajustes),
                            (date_trunc('month', p_mes) + interval '1 month - 1 day')::date, 'CS_MENSUAL', p_usuario, p_origen)
$$;


--
-- Name: mensual_json(bigint, date, jsonb); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.mensual_json(p_ruc bigint, p_mes date, p_ajustes jsonb DEFAULT '{}'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
  v_cli    core.cliente := cs.cliente_por_ruc(p_ruc);
  v_ini    date := date_trunc('month', p_mes)::date;
  v_fin    date := (date_trunc('month', p_mes) + interval '1 month - 1 day')::date;
  v_tar    tarifas.tarifario := cs.tarifario(v_cli.id, v_fin);
  v_igv    numeric := (SELECT valor FROM core.parametro WHERE clave = 'IGV');
  v_all    jsonb := cs.mensual_lineas(v_cli.ruc, p_mes);
  v_lineas jsonb;
  v_det    jsonb;
  v_alert  jsonb := '[]'::jsonb;
  v_excl   jsonb := coalesce(p_ajustes->'excluir', '[]');
BEGIN
  v_lineas := liq.aplicar_ajustes(v_all, p_ajustes, v_igv);
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'bl', m.bl, 'nave', m.nave, 'orden_servicio', m.orden_servicio, 'bultos', m.bultos, 'unidad_bulto', m.unidad_bulto,
           'peso_kg', m.peso_kg, 'ubicacion', m.ubicacion, 'fecha_ingreso', m.fecha_ingreso, 'fecha_salida', m.fecha_salida,
           'motivo_salida', m.motivo_salida, 'dias', m.dias, 'tarifa_por_tonelada', m.sobre_umbral,
           'periodos', m.periodos, 'importe', m.importe) ORDER BY m.bl), '[]'::jsonb)
  INTO v_det
  FROM cs.calcular_mes(v_cli.ruc, p_mes) m
  WHERE NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_all) x
                    WHERE x->>'bl' = m.bl AND v_excl @> to_jsonb((x->>'item')::int));

  IF jsonb_array_length(v_det) = 0 THEN
    v_alert := v_alert || jsonb_build_object('nivel','alto','mensaje','No hay carga en stock con almacenaje en este mes');
  END IF;
  IF v_fin >= current_date THEN
    v_alert := v_alert || jsonb_build_object('nivel','medio','mensaje',
      'El mes aún no termina: se calcula hasta el ' || to_char(v_fin, 'DD/MM/YYYY') || ' asumiendo que la carga sigue en stock');
  END IF;
  IF jsonb_array_length(v_excl) > 0 AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_all) x
       WHERE x->>'origen' = 'ALMACENAJE_CS' AND v_excl @> to_jsonb((x->>'item')::int)) THEN
    v_alert := v_alert || jsonb_build_object('nivel','medio','mensaje','Se quitaron BLs de esta liquidación');
  END IF;
  IF EXISTS (SELECT 1 FROM cs.calcular_mes(v_cli.ruc, p_mes) m WHERE m.fecha_salida IS NOT NULL) THEN
    v_alert := v_alert || jsonb_build_object('nivel','info','mensaje',
      (SELECT string_agg(format('%s salió el %s (%s): se cobran %s días', m.bl, to_char(m.fecha_salida,'DD/MM'),
               replace(lower(m.motivo_salida),'_',' '), m.dias), '; ' ORDER BY m.fecha_salida)
       FROM cs.calcular_mes(v_cli.ruc, p_mes) m WHERE m.fecha_salida IS NOT NULL));
  END IF;
  IF EXISTS (SELECT 1 FROM cs.calcular_mes(v_cli.ruc, p_mes) m WHERE m.fecha_ingreso >= v_ini) THEN
    v_alert := v_alert || jsonb_build_object('nivel','info','mensaje',
      (SELECT string_agg(format('%s ingresó el %s: se cobran %s días', m.bl, to_char(m.fecha_ingreso,'DD/MM'), m.dias), '; ' ORDER BY m.fecha_ingreso)
       FROM cs.calcular_mes(v_cli.ruc, p_mes) m WHERE m.fecha_ingreso >= v_ini));
  END IF;

  RETURN jsonb_build_object(
    'version_formato', 1,
    'tipo', 'CS_MENSUAL',
    'emisor', jsonb_build_object('empresa', 'DEPOSITO TEMPORAL DEMO S.A.C.', 'sede', 'DT CALLAO'),
    'cliente', jsonb_build_object('ruc', v_cli.ruc, 'razon_social', v_cli.razon_social),
    'tarifario', jsonb_build_object('codigo', v_tar.codigo, 'vigente_desde', v_tar.vigente_desde),
    'servicio', jsonb_build_object(
        'bl', 'ALMACEN CS ' || to_char(v_ini, 'YYYY-MM'), 'contenedor', 'CARGA SUELTA',
        'descripcion', 'Almacenaje de carga suelta en stock',
        'periodo', to_char(v_ini, 'YYYY-MM'), 'desde', v_ini, 'hasta', v_fin, 'fecha_retiro', v_fin,
        'bls', jsonb_array_length(v_det)),
    'detalle', v_det,
    'moneda', 'USD',
    'igv_tasa', v_igv,
    'lineas', v_lineas,
    'totales', liq.totales(v_lineas),
    'totales_por_unidad', liq.totales_por_unidad(v_lineas),
    'alertas', v_alert);
END $$;


--
-- Name: mensual_lineas(bigint, date); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.mensual_lineas(p_ruc bigint, p_mes date) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
  v_cli core.cliente := cs.cliente_por_ruc(p_ruc);
  v_fin date := (date_trunc('month', p_mes) + interval '1 month - 1 day')::date;
  v_tar tarifas.tarifario := cs.tarifario(v_cli.id, v_fin);
  v_bls jsonb; v_extra jsonb; v_n int;
BEGIN
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'item', m.n, 'regla_id', NULL, 'codigo_rubro', 801,
           'concepto', format('ALMACENAJE CS - BL %s (%s días%s)', m.bl, m.dias,
                              CASE WHEN m.sobre_umbral THEN ', ' || round(m.peso_kg / 1000.0, 3) || ' TN' ELSE '' END),
           'unidad_negocio', 'DT', 'origen', 'ALMACENAJE_CS', 'tarifa', m.importe, 'cantidad', 1, 'unidad', 'BL',
           'opcional', true, 'incluido', true, 'editable', false, 'nota', NULL, 'bl', m.bl) ORDER BY m.bl), '[]'::jsonb),
         count(*)
  INTO v_bls, v_n
  FROM (SELECT k.*, row_number() OVER (ORDER BY k.bl) AS n FROM cs.calcular_mes(v_cli.ruc, p_mes) k) m;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'item', 1000 + r.n, 'regla_id', r.id,
           'codigo_rubro', r.codigo_rubro, 'concepto', r.concepto, 'unidad_negocio', r.unidad_negocio,
           'origen', 'MANUAL', 'tarifa', r.monto, 'cantidad', CASE WHEN r.unidad = 'BL' THEN greatest(v_n, 1) ELSE 1 END,
           'unidad', r.unidad, 'opcional', true, 'incluido', false, 'editable', true, 'nota', r.pendiente)
           ORDER BY r.orden, r.id), '[]'::jsonb)
  INTO v_extra
  FROM (SELECT g.*, row_number() OVER (ORDER BY g.orden, g.id) AS n
        FROM tarifas.regla g WHERE g.tarifario_id = v_tar.id AND g.activo) r;

  RETURN v_bls || v_extra;
END $$;


--
-- Name: registrar_ingreso(jsonb, text); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.registrar_ingreso(p jsonb, p_usuario text DEFAULT NULL::text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_cli  core.cliente := cs.cliente_por_ruc(nullif(p->>'ruc','')::bigint);
  v_mod  text := coalesce(nullif(p->>'modalidad',''), 'ALMACEN');
  v_bl   text := upper(trim(p->>'bl'));
  v_id   int;
BEGIN
  IF coalesce(v_bl, '') = '' THEN RAISE EXCEPTION 'Indique el BL'; END IF;
  IF v_mod = 'ALMACEN' AND nullif(p->>'peso_kg','') IS NULL THEN
    RAISE EXCEPTION 'Indique el peso (kg): define la tarifa de almacenaje';
  END IF;
  IF EXISTS (SELECT 1 FROM cs.carga WHERE cliente_id = v_cli.id AND bl = v_bl AND fecha_salida IS NULL) THEN
    RAISE EXCEPTION 'El BL % ya está en stock', v_bl;
  END IF;
  INSERT INTO cs.carga (cliente_id, bl, modalidad, cobra_almacenaje, nave, orden_servicio, bultos, unidad_bulto,
                        peso_kg, m2, ubicacion, fecha_ingreso, horas_montacarga, horas_cuadrilla, observacion, creado_por)
  VALUES (v_cli.id, v_bl, v_mod,
          coalesce((p->>'cobra_almacenaje')::boolean, v_mod = 'ALMACEN'),
          nullif(upper(trim(p->>'nave')),''), nullif(trim(p->>'orden_servicio'),''),
          nullif(p->>'bultos','')::numeric, nullif(upper(trim(p->>'unidad_bulto')),''),
          nullif(p->>'peso_kg','')::numeric, nullif(p->>'m2','')::numeric, nullif(upper(trim(p->>'ubicacion')),''),
          nullif(p->>'fecha_ingreso','')::date,
          coalesce(nullif(p->>'horas_montacarga','')::numeric, 0), coalesce(nullif(p->>'horas_cuadrilla','')::numeric, 0),
          nullif(trim(p->>'observacion'),''), p_usuario)
  RETURNING id INTO v_id;
  INSERT INTO cs.evento (carga_id, tipo, detalle, usuario) VALUES (v_id, 'INGRESO', p, p_usuario);
  RETURN v_id;
END $$;


--
-- Name: registrar_salida(integer, date, text, text, text); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.registrar_salida(p_id integer, p_fecha date, p_motivo text, p_detalle text DEFAULT NULL::text, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE c cs.carga;
BEGIN
  SELECT * INTO c FROM cs.carga WHERE id = p_id FOR UPDATE;
  IF c.id IS NULL THEN RAISE EXCEPTION 'No existe la carga %', p_id; END IF;
  IF c.fecha_salida IS NOT NULL THEN RAISE EXCEPTION 'El BL % ya salió el %', c.bl, to_char(c.fecha_salida, 'DD/MM/YYYY'); END IF;
  IF p_fecha IS NULL THEN RAISE EXCEPTION 'Indique la fecha de salida'; END IF;
  IF c.fecha_ingreso IS NOT NULL AND p_fecha < c.fecha_ingreso THEN
    RAISE EXCEPTION 'La fecha de salida es anterior al ingreso (%)', to_char(c.fecha_ingreso, 'DD/MM/YYYY');
  END IF;
  IF p_motivo = 'OTRO' AND coalesce(trim(p_detalle), '') = '' THEN RAISE EXCEPTION 'Explique el motivo de la salida'; END IF;
  UPDATE cs.carga SET fecha_salida = p_fecha, motivo_salida = p_motivo, detalle_salida = nullif(trim(p_detalle), '')
  WHERE id = p_id;
  INSERT INTO cs.evento (carga_id, tipo, detalle, usuario)
  VALUES (p_id, 'SALIDA', jsonb_build_object('fecha', p_fecha, 'motivo', p_motivo, 'detalle', p_detalle), p_usuario);
END $$;


--
-- Name: revertir_salida(integer, text, text); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.revertir_salida(p_id integer, p_motivo text, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE c cs.carga;
BEGIN
  SELECT * INTO c FROM cs.carga WHERE id = p_id FOR UPDATE;
  IF c.fecha_salida IS NULL THEN RAISE EXCEPTION 'El BL no tiene salida registrada'; END IF;
  IF coalesce(trim(p_motivo), '') = '' THEN RAISE EXCEPTION 'Indique por qué se revierte la salida'; END IF;
  IF EXISTS (SELECT 1 FROM cs.carga WHERE cliente_id = c.cliente_id AND bl = c.bl AND fecha_salida IS NULL) THEN
    RAISE EXCEPTION 'El BL % ya tiene otro ingreso en stock', c.bl;
  END IF;
  INSERT INTO cs.evento (carga_id, tipo, detalle, usuario) VALUES (p_id, 'SALIDA_REVERTIDA',
    jsonb_build_object('fecha', c.fecha_salida, 'motivo', c.motivo_salida, 'detalle', c.detalle_salida, 'razon', p_motivo), p_usuario);
  UPDATE cs.carga SET fecha_salida = NULL, motivo_salida = NULL, detalle_salida = NULL WHERE id = p_id;
END $$;


--
-- Name: tarifario; Type: TABLE; Schema: tarifas; Owner: -
--

CREATE TABLE tarifas.tarifario (
    id integer NOT NULL,
    cliente_id integer NOT NULL,
    codigo text NOT NULL,
    nombre text NOT NULL,
    operacion text DEFAULT 'IMPO_FCL'::text NOT NULL,
    vigente_desde date NOT NULL,
    vigente_hasta date,
    dias_libres integer DEFAULT 30 NOT NULL,
    documento text,
    notas text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    umbral_kg numeric(12,2),
    cargado_por text,
    archivo text,
    mercaderia text[],
    terminal text DEFAULT 'CALLAO'::text NOT NULL,
    CONSTRAINT tarifario_check CHECK (((vigente_hasta IS NULL) OR (vigente_hasta >= vigente_desde))),
    CONSTRAINT tarifario_operacion_check CHECK ((operacion = ANY (ARRAY['IMPO_FCL'::text, 'EXPO_FCL'::text, 'CARGA_SUELTA'::text]))),
    CONSTRAINT tarifario_terminal_check CHECK ((terminal = ANY (ARRAY['CALLAO'::text, 'CHANCAY'::text])))
);


--
-- Name: COLUMN tarifario.mercaderia; Type: COMMENT; Schema: tarifas; Owner: -
--

COMMENT ON COLUMN tarifas.tarifario.mercaderia IS 'Palabras clave de la mercadería de la data del DT a la que aplica (NULL = toda).';


--
-- Name: tarifario(integer, date); Type: FUNCTION; Schema: cs; Owner: -
--

CREATE FUNCTION cs.tarifario(p_cliente integer, p_fecha date) RETURNS tarifas.tarifario
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE t tarifas.tarifario;
BEGIN
  SELECT * INTO t FROM tarifas.tarifario
  WHERE cliente_id = p_cliente AND operacion = 'CARGA_SUELTA' AND vigente_desde <= p_fecha
    AND (vigente_hasta IS NULL OR vigente_hasta >= p_fecha)
  ORDER BY vigente_desde DESC LIMIT 1;
  IF t.id IS NULL THEN RAISE EXCEPTION 'No hay tarifario de carga suelta vigente al %', to_char(p_fecha, 'DD/MM/YYYY'); END IF;
  RETURN t;
END $$;


--
-- Name: campos_faltantes(jsonb); Type: FUNCTION; Schema: dt; Owner: -
--

CREATE FUNCTION dt.campos_faltantes(d jsonb) RETURNS text[]
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT coalesce((SELECT array_agg(etiqueta ORDER BY orden) FROM (VALUES
      (0, 'cliente',               'cliente (consignatario)'),
      (1, 'clase_cnt',             'clase (ST/HC/RH)'),
      (2, 'tamano_cnt',            'tamaño'),
      (3, 'tipo_carga',            'tipo de carga'),
      (4, 'fecha_ingreso_balanza', 'fecha de ingreso'),
      (5, 'operador_portuario',    'puerto (APM/DPW)'),
      (6, 'conexion',              'conexión'),
      (7, 'ruc_cliente',           'RUC del cliente')
    ) c(orden, campo, etiqueta)
    WHERE nullif(trim(d->>campo), '') IS NULL
       OR (campo = 'fecha_ingreso_balanza' AND core.to_fecha(d->>campo) IS NULL)), '{}'::text[])
$$;


--
-- Name: procesar(text, text, text); Type: FUNCTION; Schema: ingesta; Owner: -
--

CREATE FUNCTION ingesta.procesar(p_tipo text, p_lote text, p_usuario text DEFAULT 'integracion'::text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE v_tipo text := upper(trim(p_tipo)); v_id int; v_n int; v_res jsonb; v_res_txt text;
BEGIN
  IF v_tipo = 'DATA_DT' THEN v_tipo := 'DT'; END IF;
  IF v_tipo NOT IN ('DT', 'MOVILIZACIONES', 'SERV_ADICIONALES') THEN
    RAISE EXCEPTION 'Tipo no válido: %. Usa DT, MOVILIZACIONES o SERV_ADICIONALES', p_tipo;
  END IF;
  IF coalesce(trim(p_lote), '') = '' THEN RAISE EXCEPTION 'Falta el lote'; END IF;

  -- Fechas solo en AAAA-MM-DD: "03/12/2026" es ambiguo (3 de diciembre o 12 de marzo) y no se adivina
  SELECT string_agg(format('fila %s: %s', fila, v), '; ') INTO v_res_txt FROM (
    SELECT fila, v FROM (
      SELECT a.fila, unnest(ARRAY[a.fecha_ingreso_balanza, a.fecha_salida_balanza]) v FROM ingesta.data_dt a WHERE v_tipo = 'DT' AND a.lote = p_lote
      UNION ALL SELECT m.fila, m.fecha FROM ingesta.movilizacion m WHERE v_tipo = 'MOVILIZACIONES' AND m.lote = p_lote
      UNION ALL SELECT s.fila, unnest(ARRAY[s.fecha_desde, s.fecha_hasta, s.fecha_recepcion]) FROM ingesta.servicio_adicional s
                WHERE v_tipo = 'SERV_ADICIONALES' AND s.lote = p_lote) x
    WHERE nullif(trim(v), '') IS NOT NULL AND trim(v) !~ '^\d{4}-\d{2}-\d{2}' LIMIT 5) y;
  IF v_res_txt IS NOT NULL THEN
    RAISE EXCEPTION 'Fechas fuera del formato AAAA-MM-DD (el lote no se procesó y sigue en la bandeja). Ejemplos: %', v_res_txt;
  END IF;

  INSERT INTO ops.importacion (tipo, archivo, filas, creado_por)
  VALUES (v_tipo, 'ingesta:' || p_lote, 0, coalesce(nullif(trim(p_usuario), ''), 'integracion')) RETURNING id INTO v_id;

  IF v_tipo = 'DT' THEN
    INSERT INTO ops.importacion_fila (importacion_id, fila, datos)
    SELECT v_id, row_number() OVER (ORDER BY a.fila NULLS LAST, a.ctid),
           jsonb_strip_nulls(to_jsonb(a) - 'lote' - 'fila' - 'recibido_en' - 'bl_booking' || jsonb_build_object('bl/booking', a.bl_booking))
    FROM ingesta.data_dt a WHERE a.lote = p_lote;
  ELSIF v_tipo = 'MOVILIZACIONES' THEN
    INSERT INTO ops.importacion_fila (importacion_id, fila, datos)
    SELECT v_id, row_number() OVER (ORDER BY m.fila NULLS LAST, m.ctid),
           jsonb_strip_nulls(jsonb_build_object('FECHA', m.fecha, 'REGIMEN', m.regimen, 'AGENCIA', m.agencia, 'TIPO', m.tipo,
             'CTN', m.contenedor, 'OPERACION', m.operacion, 'BL/BK', m.bl_bk, 'ORDEN DE TRABAJO', m.orden_trabajo,
             'CLIENTE', m.cliente, 'CUADRILLA', m.cuadrilla, 'MONTACARGA', m.montacarga, 'MONTACARGA 5TM', m.montacarga_5tm,
             'ANTECAMARA', m.antecamara, 'OBSERVACIONES', m.observaciones, 'EJECUTIVO', m.ejecutivo))
    FROM ingesta.movilizacion m WHERE m.lote = p_lote;
  ELSE
    INSERT INTO ops.importacion_fila (importacion_id, fila, datos)
    SELECT v_id, row_number() OVER (ORDER BY s.fila NULLS LAST, s.ctid),
           jsonb_strip_nulls(to_jsonb(s) - 'lote' - 'fila' - 'recibido_en')
    FROM ingesta.servicio_adicional s WHERE s.lote = p_lote;
  END IF;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n = 0 THEN RAISE EXCEPTION 'El lote % de % no tiene filas en la bandeja', p_lote, v_tipo; END IF;
  UPDATE ops.importacion SET filas = v_n WHERE id = v_id;

  IF v_tipo = 'DT' THEN PERFORM ops.procesar_dt(v_id);
  ELSIF v_tipo = 'MOVILIZACIONES' THEN PERFORM ops.procesar_movilizaciones(v_id);
  ELSE PERFORM ops.procesar_servicios_adicionales(v_id); END IF;

  -- Igual que la carga manual: no se guardan filas crudas ya procesadas, y se vacía la bandeja del lote
  DELETE FROM ops.importacion_fila WHERE importacion_id = v_id;
  IF v_tipo = 'DT' THEN DELETE FROM ingesta.data_dt WHERE lote = p_lote;
  ELSIF v_tipo = 'MOVILIZACIONES' THEN DELETE FROM ingesta.movilizacion WHERE lote = p_lote;
  ELSE DELETE FROM ingesta.servicio_adicional WHERE lote = p_lote; END IF;

  SELECT jsonb_build_object('importacion', id, 'tipo', tipo, 'filas', filas, 'aceptadas', aceptadas,
                            'rechazadas', rechazadas, 'repetidas', repetidas, 'detalle', detalle)
  INTO v_res FROM ops.importacion WHERE id = v_id;
  RETURN v_res;
END $$;


--
-- Name: contenedor; Type: TABLE; Schema: dt; Owner: -
--

CREATE TABLE dt.contenedor (
    tipo_servicio character varying NOT NULL,
    bk character varying NOT NULL,
    orden_servicio integer,
    cod_linea integer,
    linea_maritima character varying,
    codigo_nave character varying,
    nave character varying,
    numero_viaje integer,
    cod_agen_maritimo integer,
    agente_maritimo character varying,
    cod_agencia integer,
    agencia_aduana character varying,
    ruc_agencia_aduana bigint,
    codigo_puerto_destino character varying,
    puerto_destino character varying,
    codigo_puerto_origen character varying,
    puerto_origen character varying,
    sede character varying,
    lugar_llenado character varying,
    contenedor character varying NOT NULL,
    clase_cnt character varying NOT NULL,
    tamano_cnt smallint NOT NULL,
    isotype character varying,
    condicion_cnt character varying DEFAULT 'FCL'::character varying NOT NULL,
    tipo_carga character varying NOT NULL,
    clase_imo character varying,
    fecha_ingreso_balanza date NOT NULL,
    hora_ingreso_balanza time without time zone NOT NULL,
    cliente character varying NOT NULL,
    ruc_cliente bigint,
    mercaderia character varying,
    operador_portuario character varying,
    conexion boolean DEFAULT false NOT NULL,
    temperatura numeric,
    tipo_inspeccion character varying,
    zona character varying,
    balancero character varying,
    guia_ingreso bigint,
    nro_mercaderia smallint,
    fecha_salida_balanza date,
    hora_salida_balanza time without time zone,
    bl_padre character varying,
    tipo_mercaderia character varying,
    ejecutivo_atc character varying,
    unidad_operacion character varying,
    fuente character varying,
    actualizado_en timestamp with time zone DEFAULT now(),
    iqbf boolean DEFAULT false NOT NULL,
    CONSTRAINT chk_operador_portuario CHECK (((operador_portuario)::text = ANY (ARRAY['APM'::text, 'DPW'::text, 'CHANCAY'::text]))),
    CONSTRAINT contenedor_check CHECK ((((tipo_carga)::text = 'IMO'::text) OR (clase_imo IS NULL))),
    CONSTRAINT contenedor_check1 CHECK (((conexion = true) OR (temperatura IS NULL))),
    CONSTRAINT contenedor_clase_cnt_check CHECK (((clase_cnt)::text = ANY (ARRAY[('ST'::character varying)::text, ('HC'::character varying)::text, ('RH'::character varying)::text, ('OT'::character varying)::text, ('TK'::character varying)::text, ('FR'::character varying)::text, ('OH'::character varying)::text, ('SR'::character varying)::text]))),
    CONSTRAINT contenedor_tamano_cnt_check CHECK ((tamano_cnt = ANY (ARRAY[20, 40]))),
    CONSTRAINT contenedor_tipo_carga_check CHECK (((tipo_carga)::text = ANY (ARRAY['DRY'::text, 'REFRIGERADA'::text, 'IMO'::text]))),
    CONSTRAINT contenedor_tipo_inspeccion_check CHECK (((tipo_inspeccion)::text = ANY (ARRAY['aforo'::text, 'senasa'::text, 'aforo + senasa'::text]))),
    CONSTRAINT contenedor_tipo_servicio_check CHECK (((tipo_servicio)::text = ANY (ARRAY[('IMPO'::character varying)::text, ('EXPO'::character varying)::text])))
);


--
-- Name: acuerdo(dt.contenedor, date); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.acuerdo(c dt.contenedor, p_fecha date) RETURNS TABLE(parte_id integer, tipo text, tarifario_id integer)
    LANGUAGE sql STABLE
    AS $$
  WITH op AS (SELECT CASE WHEN c.tipo_servicio = 'EXPO' THEN 'EXPO_FCL' ELSE 'IMPO_FCL' END AS operacion),
  sim AS (
    SELECT t.cliente_id, 'SIMULACION'::text AS tipo, t.id FROM tarifas.tarifario t
    WHERE t.codigo = nullif(current_setting('liq.tarifario_simulado', true), '')
  ), sol AS (
    SELECT s.parte_id, 'SOLICITANTE'::text, t.id
    FROM liq.solicitante s
    JOIN LATERAL (SELECT t.id FROM tarifas.tarifario t, op
                  WHERE t.cliente_id = s.parte_id AND t.operacion = op.operacion AND t.vigente_desde <= p_fecha
                    AND (t.vigente_hasta IS NULL OR t.vigente_hasta >= p_fecha)
                    AND tarifas.aplica_mercaderia(t, c.mercaderia) AND t.terminal = tarifas.terminal_de(c.operador_portuario)
                  ORDER BY (t.mercaderia IS NOT NULL) DESC, t.vigente_desde DESC LIMIT 1) t ON true
    WHERE s.bl = c.bk
  ), partes AS (
    SELECT cl.id, cl.tipo, 1 AS prioridad FROM core.cliente cl
    WHERE cl.tipo = 'AGENCIA' AND cl.activo
      AND (cl.ruc = c.ruc_agencia_aduana
           OR EXISTS (SELECT 1 FROM unnest(cl.alias) a WHERE core.norm(c.agencia_aduana) LIKE '%' || core.norm(a) || '%'))
    UNION ALL
    SELECT cl.id, cl.tipo, 2 FROM core.cliente cl
    WHERE cl.tipo = 'CLIENTE' AND cl.activo
      AND (cl.ruc = c.ruc_cliente OR core.norm(c.cliente) = ANY (SELECT core.norm(a) FROM unnest(cl.alias) a))
  ), real AS (
    SELECT p.id, p.tipo, t.id AS tarifario_id
    FROM partes p
    JOIN LATERAL (SELECT t.id FROM tarifas.tarifario t, op
                  WHERE t.cliente_id = p.id AND t.operacion = op.operacion AND t.vigente_desde <= p_fecha
                    AND (t.vigente_hasta IS NULL OR t.vigente_hasta >= p_fecha)
                    AND tarifas.aplica_mercaderia(t, c.mercaderia) AND t.terminal = tarifas.terminal_de(c.operador_portuario)
                  ORDER BY (t.mercaderia IS NOT NULL) DESC, t.vigente_desde DESC LIMIT 1) t ON true
    ORDER BY p.prioridad
    LIMIT 1
  )
  SELECT * FROM sim
  UNION ALL SELECT * FROM sol  WHERE NOT EXISTS (SELECT 1 FROM sim)
  UNION ALL SELECT * FROM real WHERE NOT EXISTS (SELECT 1 FROM sim) AND NOT EXISTS (SELECT 1 FROM sol)
$$;


--
-- Name: anular(bigint, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.anular(p_id bigint, p_motivo text, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE v_est text;
BEGIN
  IF coalesce(trim(p_motivo), '') = '' THEN RAISE EXCEPTION 'Indique el motivo de la anulación'; END IF;
  SELECT estado INTO v_est FROM liq.liquidacion WHERE id = p_id;
  IF v_est = 'FACTURADA' THEN RAISE EXCEPTION 'Ya está facturada: facturación debe anular la factura con nota de crédito'; END IF;
  PERFORM liq.ctx(p_usuario, NULL, trim(p_motivo));
  UPDATE liq.liquidacion SET estado = 'ANULADA',
         anulado_motivo = trim(p_motivo) || coalesce(' (' || p_usuario || ')', ''), anulado_en = now()
  WHERE id = p_id AND estado IN ('EMITIDA','EN_REVISION','OBSERVADA');
  IF NOT FOUND THEN RAISE EXCEPTION 'La liquidación % no está activa', p_id; END IF;
END $$;


--
-- Name: anular_factura(bigint, text, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.anular_factura(p_factura bigint, p_motivo text, p_nota_credito text DEFAULT NULL::text, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
DECLARE f liq.factura; v_nc text := upper(nullif(trim(p_nota_credito), ''));
BEGIN
  IF coalesce(trim(p_motivo), '') = '' THEN RAISE EXCEPTION 'Indica el motivo de la anulación'; END IF;
  SELECT * INTO f FROM liq.factura WHERE id = p_factura AND tipo = 'FACTURA' FOR UPDATE;
  IF f.id IS NULL OR f.estado = 'ANULADA' THEN RAISE EXCEPTION 'La factura no existe o ya está anulada'; END IF;
  UPDATE liq.factura SET estado = 'ANULADA', anulado_motivo = trim(p_motivo) WHERE id = f.id;
  IF v_nc IS NOT NULL THEN
    INSERT INTO liq.factura (tipo, numero, referencia_id, cliente_ruc, cliente_razon, fecha_emision, moneda, neto, igv, total, observacion, registrado_por)
    VALUES ('NOTA_CREDITO', v_nc, f.id, f.cliente_ruc, f.cliente_razon, current_date, f.moneda, f.neto, f.igv, f.total, trim(p_motivo), p_usuario);
  END IF;
  PERFORM liq.ctx(p_usuario, 'FACTURACION', 'Factura ' || f.numero || ' anulada' || coalesce(' con NC ' || v_nc, '') || ': ' || trim(p_motivo));
  UPDATE liq.liquidacion SET estado = 'ANULADA', anulado_en = now(),
         anulado_motivo = 'Factura ' || f.numero || ' anulada' || coalesce(' con NC ' || v_nc, '') || ': ' || trim(p_motivo)
  WHERE id IN (SELECT liquidacion_id FROM liq.factura_liquidacion WHERE factura_id = f.id)
    AND estado IN ('FACTURADA','EN_REVISION');
END $$;


--
-- Name: aplicar_ajustes(jsonb, jsonb, numeric); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.aplicar_ajustes(p_all jsonb, p_ajustes jsonb, p_igv numeric) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  WITH l AS (
    SELECT * FROM jsonb_to_recordset(p_all) AS x(item int, codigo_rubro int, concepto text, unidad_negocio text,
           origen text, tarifa numeric, cantidad numeric, unidad text, opcional boolean, incluido boolean, editable boolean)
  ), aj AS (
    SELECT l.*,
      CASE WHEN l.opcional AND coalesce(p_ajustes->'excluir', '[]') @> to_jsonb(l.item) THEN false
           WHEN l.opcional AND coalesce(p_ajustes->'incluir', '[]') @> to_jsonb(l.item) THEN true
           ELSE l.incluido END AS va,
      CASE WHEN l.editable AND p_ajustes->'cantidades' ? l.item::text
           THEN greatest((p_ajustes->'cantidades'->>l.item::text)::numeric, 0) ELSE l.cantidad END AS cant,
      CASE WHEN l.origen = 'MANUAL' AND p_ajustes->'tarifas' ? l.item::text
           THEN greatest((p_ajustes->'tarifas'->>l.item::text)::numeric, 0) ELSE l.tarifa END AS tar
    FROM l
  ), fin AS (
    SELECT aj.*, round(aj.tar * aj.cant, 2) AS neto, row_number() OVER (ORDER BY aj.item) AS n
    FROM aj WHERE aj.va AND aj.cant > 0
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'item', n, 'rubro', codigo_rubro, 'concepto', concepto, 'unidad_negocio', unidad_negocio,
           'origen', origen, 'tarifa', tar, 'cantidad', cant, 'unidad', unidad,
           'neto', neto, 'igv', round(neto * p_igv, 2), 'total', neto + round(neto * p_igv, 2)) ORDER BY n), '[]'::jsonb)
  FROM fin
$$;


--
-- Name: contenedor_dt(text, date, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.contenedor_dt(p_contenedor text, p_fecha_retiro date, p_bl text DEFAULT NULL::text) RETURNS dt.contenedor
    LANGUAGE sql STABLE
    AS $$
  SELECT c.* FROM dt.contenedor c
  WHERE c.contenedor = upper(trim(p_contenedor))
    AND (p_bl IS NULL OR c.bk = upper(trim(p_bl)) OR c.bl_padre = upper(trim(p_bl))
         OR core.bl_base(c.bk) = core.bl_base(p_bl) OR core.bl_base(c.bl_padre) = core.bl_base(p_bl))
    AND c.fecha_ingreso_balanza <= p_fecha_retiro
  ORDER BY (c.bk = upper(trim(coalesce(p_bl, '')))) DESC, c.fecha_ingreso_balanza DESC
  LIMIT 1
$$;


--
-- Name: contenedores_de_bl(text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.contenedores_de_bl(p_bl text) RETURNS TABLE(contenedor text, completo boolean)
    LANGUAGE sql STABLE
    AS $$
  WITH exacto AS (
    SELECT c.contenedor, true AS completo FROM dt.contenedor c WHERE c.bk = upper(trim(p_bl))
    UNION
    SELECT p.contenedor, false FROM dt.contenedor_pendiente p
    WHERE p.bk = upper(trim(p_bl)) AND NOT EXISTS (SELECT 1 FROM dt.contenedor c WHERE c.contenedor = p.contenedor AND c.bk = p.bk)
  ), padre AS (
    SELECT c.contenedor, true AS completo FROM dt.contenedor c WHERE c.bl_padre = upper(trim(p_bl))
  ), parecido AS (
    SELECT c.contenedor, true AS completo FROM dt.contenedor c
    WHERE core.bl_base(c.bk) = core.bl_base(p_bl) OR core.bl_base(c.bl_padre) = core.bl_base(p_bl)
    UNION
    SELECT p.contenedor, false FROM dt.contenedor_pendiente p
    WHERE core.bl_base(p.bk) = core.bl_base(p_bl) AND NOT EXISTS (SELECT 1 FROM dt.contenedor c WHERE c.contenedor = p.contenedor AND c.bk = p.bk)
  )
  SELECT * FROM exacto
  UNION ALL
  SELECT * FROM padre WHERE NOT EXISTS (SELECT 1 FROM exacto)
  UNION ALL
  SELECT * FROM parecido WHERE NOT EXISTS (SELECT 1 FROM exacto) AND NOT EXISTS (SELECT 1 FROM padre)
  ORDER BY 1
$$;


--
-- Name: cotizar(text, date, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.cotizar(p_contenedor text, p_fecha_retiro date, p_bl text DEFAULT NULL::text) RETURNS TABLE(item integer, regla_id integer, codigo_rubro integer, concepto text, unidad_negocio text, origen text, tarifa numeric, cantidad numeric, unidad text, opcional boolean, incluido boolean, nota text, moneda text, eleccion text)
    LANGUAGE plpgsql STABLE
    AS $$
#variable_conflict use_column
DECLARE
  c            dt.contenedor;
  v_tarifario  tarifas.tarifario;
  v_conexion   boolean;
  v_tipo_base  text;
  v_grupo      char(1);
  v_dias_rh    int;     -- días con el reefer conectado (ingreso y retiro inclusive)
  v_dias_dep   int;     -- días en depósito (retiro - ingreso)
  v_dias_alm   int;     -- días de almacenaje a cobrar (pasados los días libres)
  v_naviera    text;
  v_msg        text;
  n_cuad int; n_mont int; n_manip int; n_sini int;
BEGIN
  p_fecha_retiro := liq.fecha_servicio(p_contenedor, p_fecha_retiro, p_bl);
  -- 1. Contenedor en la data del DT (o por qué no se puede cotizar)
  c := liq.contenedor_dt(p_contenedor, p_fecha_retiro, p_bl);
  IF c.contenedor IS NULL THEN
    SELECT x.* INTO c FROM dt.contenedor x WHERE x.contenedor = upper(trim(p_contenedor))
    ORDER BY x.fecha_ingreso_balanza DESC LIMIT 1;
    IF c.contenedor IS NOT NULL THEN
      RAISE EXCEPTION 'La fecha de retiro (%) es anterior al ingreso del contenedor % al DT (%, BL %)',
        to_char(p_fecha_retiro,'DD/MM/YYYY'), c.contenedor, to_char(c.fecha_ingreso_balanza,'DD/MM/YYYY'), c.bk USING ERRCODE = 'P0002';
    END IF;
    SELECT 'El contenedor ' || p.contenedor || ' (BL ' || p.bk || ') está en la data del DT pero le falta: ' || array_to_string(p.faltan, ', ')
      INTO v_msg FROM dt.contenedor_pendiente p WHERE p.contenedor = upper(trim(p_contenedor)) LIMIT 1;
    IF v_msg IS NOT NULL THEN RAISE EXCEPTION '%', v_msg USING ERRCODE = 'P0002'; END IF;
    SELECT 'El contenedor ' || s.contenedor || ' (BL ' || s.bk || ') está en stand by: ' || s.motivo || '. Se cargó de la data del DT pero aún no se cotiza.'
      INTO v_msg FROM dt.contenedor_standby s WHERE s.contenedor = upper(trim(p_contenedor)) ORDER BY s.actualizado_en DESC LIMIT 1;
    IF v_msg IS NOT NULL THEN RAISE EXCEPTION '%', v_msg USING ERRCODE = 'P0002'; END IF;
    RAISE EXCEPTION 'No hay información del contenedor % en la data del DT', upper(p_contenedor) USING ERRCODE = 'P0002';
  END IF;

  -- 2. Acuerdo comercial vigente (agencia > cliente)
  SELECT t.* INTO v_tarifario FROM liq.acuerdo(c, p_fecha_retiro) a JOIN tarifas.tarifario t ON t.id = a.tarifario_id;
  IF v_tarifario.id IS NULL THEN
    RAISE EXCEPTION 'No hay acuerdo comercial vigente al % para el cliente % ni para su agencia de aduana %',
      to_char(p_fecha_retiro,'DD/MM/YYYY'), c.cliente, coalesce(c.agencia_aduana, '(sin agencia)') USING ERRCODE = 'P0002';
  END IF;

  -- 3. Datos que deciden qué se cobra
  v_conexion  := (c.clase_cnt = 'RH' AND c.conexion);
  v_tipo_base := CASE WHEN v_conexion THEN 'RH' ELSE 'DRY' END;
  v_dias_rh   := p_fecha_retiro - c.fecha_ingreso_balanza + 1;
  v_dias_dep  := p_fecha_retiro - c.fecha_ingreso_balanza;
  v_dias_alm  := greatest(0, v_dias_dep - v_tarifario.dias_libres);
  v_naviera   := tarifas.naviera_de(c.linea_maritima);
  IF c.tipo_carga = 'IMO' THEN
    SELECT i.grupo INTO v_grupo FROM tarifas.imo_clase i WHERE i.clase = c.clase_imo;
    IF v_grupo IS NULL AND c.clase_imo IS NOT NULL THEN RAISE EXCEPTION 'Clase IMO % sin grupo asignado', c.clase_imo; END IF;
  END IF;

  -- Eventos del Control de Movilizaciones entre el ingreso y el retiro
  SELECT count(*) FILTER (WHERE m.cuadrilla), count(*) FILTER (WHERE m.montacarga OR m.montacarga_5tm),
         count(*) FILTER (WHERE ops.es_movilizacion(m))
  INTO n_cuad, n_mont, n_manip
  FROM ops.movilizacion m
  WHERE m.contenedor = c.contenedor AND m.fecha BETWEEN c.fecha_ingreso_balanza AND p_fecha_retiro;

  -- Traslados a SINI facturados por el puerto
  SELECT count(*) INTO n_sini FROM ops.servicio_adicional s
  JOIN tarifas.recupero_concepto rc ON rc.concepto = s.concepto AND rc.tratamiento = 'DISPARA_SINI'
  WHERE s.contenedor = c.contenedor
    AND liq.sa_corresponde(s, c, p_fecha_retiro)
    AND s.factura_proveedor IS NOT NULL AND s.factura_proveedor NOT LIKE 'ASUME%'
    AND coalesce(s.cliente, '') NOT LIKE 'ASUME%' AND coalesce(s.area, '') !~ '^(ASUME|SILE|VACIO)';

  RETURN QUERY
  WITH sa AS (
    -- Sobrecostos del puerto a trasladar al cliente (no asumidos por Depósito ni de otra unidad)
    SELECT s.* FROM ops.servicio_adicional s
    LEFT JOIN tarifas.recupero_concepto rc ON rc.concepto = s.concepto
    WHERE (rc.tratamiento = 'REFACTURAR' OR (rc.concepto IS NULL AND upper(s.proveedor) IN ('APM','APMT','DPW','DPWC')))
      AND s.contenedor = c.contenedor
      AND liq.sa_corresponde(s, c, p_fecha_retiro)
      AND s.factura_proveedor IS NOT NULL AND s.factura_proveedor NOT LIKE 'ASUME%'
      AND coalesce(s.cliente, '') NOT LIKE 'ASUME%'
      AND coalesce(s.area, '') !~ '^(ASUME|SILE|VACIO)'
      AND liq.monto_origen(s) > 0
  ),
  reglas AS (
    -- Reglas del tarifario que aplican a este contenedor, con la cantidad a cobrar
    SELECT r.*,
      CASE r.disparador
        WHEN 'SIEMPRE'    THEN CASE WHEN r.tipo_carga IN (v_tipo_base, 'TODOS') THEN 1 ELSE 0 END
        WHEN 'CONEXION'   THEN CASE WHEN NOT v_conexion THEN 0
                                    WHEN r.unidad <> 'DIA' THEN 1
                                    WHEN r.rango_tipo = 'DIAS' THEN liq.dias_en_rango(r.rango_desde, r.rango_hasta, 1, v_dias_rh)
                                    ELSE v_dias_rh END
        WHEN 'DPW'        THEN CASE WHEN c.operador_portuario = 'DPW' THEN 1 ELSE 0 END
        WHEN 'IMO'        THEN CASE WHEN c.tipo_carga = 'IMO' AND (r.grupo_imo IS NULL OR r.grupo_imo = v_grupo) THEN 1 ELSE 0 END
        WHEN 'IQBF'       THEN CASE WHEN c.iqbf AND c.tipo_carga <> 'IMO' THEN 1 ELSE 0 END   -- si además es IMO, cobra lo de IMO
        WHEN 'CUADRILLA'  THEN n_cuad
        WHEN 'MONTACARGA' THEN n_mont
        WHEN 'MANIPULEO'  THEN n_manip
        WHEN 'SINI'       THEN n_sini
        WHEN 'ALMACENAJE' THEN CASE WHEN r.rango_tipo = 'DIAS'
                                    THEN liq.dias_en_rango(r.rango_desde, r.rango_hasta, v_tarifario.dias_libres + 1, v_dias_dep)
                                    ELSE v_dias_alm END
        WHEN 'PORCENTAJE' THEN 1
        ELSE 0
      END::numeric AS cant,
      coalesce(r.rango_tipo = 'PESO_BULTO_KG', false) AS por_peso
    FROM tarifas.regla r
    WHERE r.tarifario_id = v_tarifario.id AND r.activo
      AND r.puerto IN (c.operador_portuario, 'TODOS')
      AND r.tamano IN (c.tamano_cnt::text, 'TODOS')
      AND r.clase_cnt IN (c.clase_cnt, 'TODOS')
      AND r.linea IN (coalesce(v_naviera, '-'), 'TODAS')
      AND (r.disparador <> 'IMO' OR r.tipo_carga IN ('IMO','TODOS'))
  ),
  lineas AS (
    -- Automáticas
    SELECT r.orden, r.id AS regla_id, r.codigo_rubro,
           r.concepto || CASE WHEN r.rango_tipo = 'DIAS' THEN ' (' || liq.etiqueta_rango(r.rango_tipo, r.rango_desde, r.rango_hasta) || ')' ELSE '' END AS concepto,
           r.unidad_negocio, 'TARIFARIO'::text AS origen, r.monto AS tarifa, r.cant AS cantidad, r.unidad,
           r.removible AS opcional, true AS incluido, r.pendiente AS nota, 'USD'::text AS moneda, NULL::text AS eleccion
    FROM reglas r WHERE r.disparador NOT IN ('MANUAL','RECUPERO_ADMIN') AND r.cant > 0 AND NOT r.por_peso
    UNION ALL
    -- Con rango de peso del bulto: el ejecutivo elige una opción (obligatorio)
    SELECT r.orden, r.id, r.codigo_rubro, r.concepto || ' (' || liq.etiqueta_rango(r.rango_tipo, r.rango_desde, r.rango_hasta) || ')',
           r.unidad_negocio, 'TARIFARIO', r.monto, r.cant, r.unidad, true, false,
           'Elige el peso del bulto según la operación', 'USD', 'PESO:' || r.disparador
    FROM reglas r WHERE r.disparador NOT IN ('MANUAL','RECUPERO_ADMIN') AND r.cant > 0 AND r.por_peso
    UNION ALL
    -- Sobrecostos del puerto, en la moneda en que los facturó el puerto
    SELECT 80, NULL, NULL, s.concepto || coalesce(' - ' || s.proveedor, ''),
           'DT', 'SERV_ADICIONAL', round(liq.monto_origen(s), 2), 1::numeric, 'EVENTO', true, true,
           nullif(concat_ws(' | ', s.descripcion, 'Fact. puerto ' || s.factura_proveedor), ''), liq.moneda_origen(s), NULL
    FROM sa s
    UNION ALL
    -- Gasto administrativo cuando hay sobrecostos que refacturar
    SELECT r.orden, r.id, r.codigo_rubro, r.concepto, r.unidad_negocio, 'TARIFARIO', r.monto, 1::numeric, r.unidad, true,
           true, r.pendiente, 'USD', NULL
    FROM reglas r WHERE r.disparador = 'RECUPERO_ADMIN' AND EXISTS (SELECT 1 FROM sa)
    UNION ALL
    -- Carga IMO sin clase en la data del DT: el ejecutivo elige la clase (obligatorio)
    SELECT r.orden, r.id, r.codigo_rubro,
           r.concepto || ' - ' || (SELECT string_agg(i.clase, ', ' ORDER BY i.clase) FROM tarifas.imo_clase i WHERE i.grupo = r.grupo_imo) || ' (grupo ' || r.grupo_imo || ')',
           r.unidad_negocio, 'MANUAL', r.monto, 1::numeric, r.unidad, true, false,
           'Carga IMO sin clase en la data del DT: elige la clase según la DAM / hoja de seguridad', 'USD', 'IMO'
    FROM reglas r WHERE r.disparador = 'IMO' AND r.grupo_imo IS NOT NULL AND c.tipo_carga = 'IMO' AND v_grupo IS NULL
    UNION ALL
    -- Opcionales que agrega el ejecutivo
    SELECT r.orden, r.id, r.codigo_rubro, r.concepto, r.unidad_negocio, 'MANUAL', r.monto, 1::numeric, r.unidad, true, false,
           r.pendiente, 'USD', NULL
    FROM reglas r WHERE r.disparador = 'MANUAL'
  )
  SELECT (row_number() OVER (ORDER BY l.orden, l.codigo_rubro NULLS LAST, l.concepto))::int,
         l.regla_id, l.codigo_rubro, l.concepto, l.unidad_negocio, l.origen, l.tarifa, l.cantidad, l.unidad,
         l.opcional, l.incluido, l.nota, l.moneda, l.eleccion
  FROM lineas l
  ORDER BY 1;
END $$;


--
-- Name: cotizar_bk_json(text, text[], date, jsonb); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.cotizar_bk_json(p_bl text, p_contenedores text[], p_fecha date, p_ajustes jsonb DEFAULT '{}'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
  v_docs   jsonb := '[]'::jsonb;
  v_j      jsonb;
  v_cnt    text;
  v_lineas jsonb;
  v_igv    numeric := (SELECT valor FROM core.parametro WHERE clave = 'IGV');
  d        dt.contenedor;
BEGIN
  IF coalesce(array_length(p_contenedores, 1), 0) < 2 THEN RAISE EXCEPTION 'Elige al menos 2 contenedores del booking'; END IF;
  FOREACH v_cnt IN ARRAY p_contenedores LOOP
    v_j := liq.cotizar_json(v_cnt, p_fecha, p_bl, coalesce(p_ajustes->v_cnt, '{}'::jsonb));
    v_docs := v_docs || jsonb_build_array(v_j);
  END LOOP;
  IF (SELECT count(DISTINCT x#>>'{tarifario,codigo}') FROM jsonb_array_elements(v_docs) x) > 1
     OR (SELECT count(DISTINCT coalesce(x#>>'{cliente,ruc}', x#>>'{cliente,razon_social}')) FROM jsonb_array_elements(v_docs) x) > 1 THEN
    RAISE EXCEPTION 'Los contenedores tienen distinto tarifario o cliente: emítelos por separado';
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'item', n, 'rubro', rubro, 'concepto', concepto, 'unidad_negocio', unidad_negocio, 'origen', origen, 'moneda', moneda,
           'tarifa', tarifa, 'cantidad', cantidad, 'unidad', unidad, 'neto', neto, 'igv', igv, 'total', total, 'contenedores', cnts) ORDER BY n), '[]'::jsonb)
  INTO v_lineas
  FROM (SELECT row_number() OVER (ORDER BY min(orden), concepto) n, rubro, concepto, unidad_negocio, origen, moneda, tarifa, unidad,
               sum(cantidad) cantidad, sum(neto) neto, sum(igv) igv, sum(total) total, jsonb_agg(DISTINCT cnt) cnts
        FROM (SELECT (x->>'rubro')::int rubro, x->>'concepto' concepto, x->>'unidad_negocio' unidad_negocio, x->>'origen' origen,
                     coalesce(x->>'moneda', 'USD') moneda, (x->>'tarifa')::numeric tarifa, x->>'unidad' unidad, (x->>'cantidad')::numeric cantidad,
                     (x->>'neto')::numeric neto, (x->>'igv')::numeric igv, (x->>'total')::numeric total, (x->>'item')::int orden,
                     doc#>>'{servicio,contenedor}' cnt
              FROM jsonb_array_elements(v_docs) doc, jsonb_array_elements(doc->'lineas') x) z
        GROUP BY rubro, concepto, unidad_negocio, origen, moneda, tarifa, unidad) g;
  v_j := v_docs->0;
  d := liq.contenedor_dt(p_contenedores[1], greatest(p_fecha, current_date), p_bl);
  RETURN v_j || jsonb_build_object(
    'tipo', 'FCL_BK',
    'servicio', (v_j->'servicio') || jsonb_build_object(
        'contenedor', 'BOOKING (' || array_length(p_contenedores, 1) || ' CNT)',
        'consolidado', true,
        'fecha_ingreso', (SELECT min(x#>>'{servicio,fecha_ingreso}') FROM jsonb_array_elements(v_docs) x),
        'fecha_retiro', (SELECT max(x#>>'{servicio,fecha_retiro}') FROM jsonb_array_elements(v_docs) x),
        'nave', d.nave, 'numero_viaje', d.numero_viaje, 'orden_servicio', d.orden_servicio, 'bl_padre', d.bl_padre, 'mercaderia', d.mercaderia,
        'contenedores', (SELECT jsonb_agg(jsonb_build_object(
            'contenedor', x#>>'{servicio,contenedor}', 'tamano', x#>>'{servicio,tamano}', 'clase', x#>>'{servicio,clase}',
            'tipo_carga', x#>>'{servicio,tipo_carga}', 'fecha_ingreso', x#>>'{servicio,fecha_ingreso}', 'fecha_retiro', x#>>'{servicio,fecha_retiro}',
            'dias', x#>>'{servicio,dias_en_deposito}', 'en_dt', x#>>'{servicio,en_dt}',
            'total', x#>'{totales_por_moneda}') ORDER BY x#>>'{servicio,contenedor}') FROM jsonb_array_elements(v_docs) x)),
    'lineas', v_lineas,
    'monedas', liq.monedas(v_lineas),
    'totales', liq.totales(v_lineas),
    'totales_por_moneda', liq.totales_por_moneda(v_lineas),
    'totales_por_unidad', liq.totales_por_unidad(v_lineas),
    'elecciones', (SELECT coalesce(jsonb_agg(e || jsonb_build_object('contenedor', x#>>'{servicio,contenedor}')), '[]'::jsonb)
                   FROM jsonb_array_elements(v_docs) x, jsonb_array_elements(coalesce(x->'elecciones', '[]'::jsonb)) e),
    'alertas', (SELECT coalesce(jsonb_agg(DISTINCT a), '[]'::jsonb) FROM jsonb_array_elements(v_docs) x, jsonb_array_elements(x->'alertas') a));
END $$;


--
-- Name: cotizar_json(text, date, text, jsonb); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.cotizar_json(p_contenedor text, p_fecha_retiro date, p_bl text DEFAULT NULL::text, p_ajustes jsonb DEFAULT '{}'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
  c          dt.contenedor;
  v_cli      core.cliente;
  v_tar      tarifas.tarifario;
  v_ac       record;
  v_fac      jsonb;
  v_igv      numeric;
  v_all      jsonb;
  v_lineas   jsonb;
  v_elec     jsonb;
  v_alertas  jsonb := '[]'::jsonb;
  v_mov      jsonb;
  v_naviera  text;
BEGIN
  p_fecha_retiro := liq.fecha_servicio(p_contenedor, p_fecha_retiro, p_bl);
  SELECT coalesce(jsonb_agg(to_jsonb(l) ORDER BY l.item), '[]'::jsonb) INTO v_all
  FROM liq.cotizar(p_contenedor, p_fecha_retiro, p_bl) l;            -- valida y lanza error si falta algo
  c := liq.contenedor_dt(p_contenedor, p_fecha_retiro, p_bl);
  v_naviera := tarifas.naviera_de(c.linea_maritima);
  SELECT valor INTO v_igv FROM core.parametro WHERE clave = 'IGV';
  SELECT a.* INTO v_ac FROM liq.acuerdo(c, p_fecha_retiro) a;
  SELECT cl.* INTO v_cli FROM core.cliente cl WHERE cl.id = v_ac.parte_id;
  SELECT t.* INTO v_tar FROM tarifas.tarifario t WHERE t.id = v_ac.tarifario_id;
  -- Se factura al cliente (consignatario). En acuerdo con el cliente se usan sus datos registrados.
  IF v_ac.tipo IN ('CLIENTE', 'SOLICITANTE') THEN
    v_fac := jsonb_build_object('ruc', v_cli.ruc, 'razon_social', v_cli.razon_social);
  ELSE
    v_fac := jsonb_build_object('ruc', c.ruc_cliente, 'razon_social', c.cliente);
  END IF;

  -- Líneas finales: lo automático + lo que el ejecutivo agregó/quitó (p_ajustes: incluir, excluir, cantidades, tarifas)
  WITH l AS (
    SELECT * FROM jsonb_to_recordset(v_all) AS x(item int, codigo_rubro int, concepto text, unidad_negocio text,
           origen text, tarifa numeric, cantidad numeric, unidad text, opcional boolean, incluido boolean, moneda text, eleccion text)
  ),
  aj AS (
    SELECT l.*,
      CASE WHEN coalesce(p_ajustes->'excluir', '[]') @> to_jsonb(l.item) THEN false
           WHEN coalesce(p_ajustes->'incluir', '[]') @> to_jsonb(l.item) THEN true
           ELSE l.incluido END AS va,
      CASE WHEN l.opcional AND p_ajustes->'cantidades' ? l.item::text
           THEN (p_ajustes->'cantidades'->>l.item::text)::numeric ELSE l.cantidad END AS cant
    FROM l
  ),
  fin0 AS (
    SELECT aj.*, round(aj.tarifa * aj.cant, 2) AS neto0, row_number() OVER (ORDER BY aj.item) AS n
    FROM aj WHERE aj.va AND aj.cant > 0
  ),
  fin AS (
    -- Porcentaje del total: % del neto USD de las demás líneas de la misma unidad de negocio
    SELECT f.*, CASE WHEN f.unidad = 'PORCENTAJE' THEN round(coalesce((SELECT sum(o.neto0) FROM fin0 o
                       WHERE o.unidad <> 'PORCENTAJE' AND coalesce(o.moneda, 'USD') = 'USD' AND o.unidad_negocio = f.unidad_negocio), 0)
                       * f.tarifa / 100, 2) ELSE f.neto0 END AS neto
    FROM fin0 f
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'item', n, 'rubro', codigo_rubro,
           'concepto', concepto || CASE WHEN unidad = 'PORCENTAJE' THEN ' (' || liq.num_txt(tarifa) || '%)' ELSE '' END,
           'porcentaje', CASE WHEN unidad = 'PORCENTAJE' THEN tarifa END, 'unidad_negocio', unidad_negocio,
           'origen', origen, 'moneda', coalesce(moneda, 'USD'),
           'tarifa', CASE WHEN unidad = 'PORCENTAJE' THEN neto ELSE tarifa END,
           'cantidad', CASE WHEN unidad = 'PORCENTAJE' THEN 1 ELSE cant END, 'unidad', unidad, 'eleccion', eleccion,
           'neto', neto, 'igv', round(neto * v_igv, 2), 'total', neto + round(neto * v_igv, 2))
           ORDER BY n), '[]'::jsonb)
  INTO v_lineas FROM fin;

  -- Elecciones obligatorias (clase IMO sin dato, rango de peso del bulto): cuántas opciones eligió el ejecutivo
  SELECT coalesce(jsonb_agg(jsonb_build_object('grupo', g, 'etiqueta', liq.etiqueta_eleccion(g), 'elegidos', elegidos, 'opciones', opciones) ORDER BY g), '[]'::jsonb)
  INTO v_elec
  FROM (SELECT x.eleccion g,
               count(*) FILTER (WHERE CASE WHEN coalesce(p_ajustes->'excluir', '[]') @> to_jsonb(x.item) THEN false
                                           WHEN coalesce(p_ajustes->'incluir', '[]') @> to_jsonb(x.item) THEN true
                                           ELSE x.incluido END) AS elegidos,
               jsonb_agg(jsonb_build_object('item', x.item, 'concepto', x.concepto, 'tarifa', x.tarifa) ORDER BY x.item) AS opciones
        FROM jsonb_to_recordset(v_all) AS x(item int, concepto text, tarifa numeric, incluido boolean, eleccion text)
        WHERE x.eleccion IS NOT NULL GROUP BY 1) q;

  SELECT coalesce(jsonb_agg(jsonb_build_object('fecha', m.fecha, 'operacion', m.operacion,
           'cuadrilla', m.cuadrilla, 'montacarga', m.montacarga OR m.montacarga_5tm, 'manipuleo', ops.es_movilizacion(m),
           'observaciones', m.observaciones) ORDER BY m.fecha), '[]'::jsonb)
  INTO v_mov FROM ops.movilizacion m
  WHERE m.contenedor = c.contenedor AND m.fecha BETWEEN c.fecha_ingreso_balanza AND p_fecha_retiro;

  -- Alertas para el ejecutivo (las "alto" en rojo; las que empiezan en mayúsculas bloquean la emisión)
  IF c.tipo_carga = 'IMO' AND c.clase_imo IS NULL THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','alto','mensaje',
      'CARGA IMO SIN CLASE: la data del DT la marca como peligrosa pero no trae la clase IMO. Revisa la DAM / hoja de seguridad y elige la clase IMO que indica. Es obligatorio para emitir.');
  END IF;
  v_alertas := v_alertas || coalesce((SELECT jsonb_agg(jsonb_build_object('nivel','alto','mensaje',
      'FALTA ELEGIR: ' || (e->>'etiqueta') || '. Es obligatorio para emitir.'))
    FROM jsonb_array_elements(v_elec) e WHERE e->>'grupo' <> 'IMO' AND (e->>'elegidos')::int <> 1), '[]'::jsonb);
  IF EXISTS (SELECT 1 FROM tarifas.regla r WHERE r.tarifario_id = v_tar.id AND r.activo AND r.linea <> 'TODAS')
     AND NOT EXISTS (SELECT 1 FROM tarifas.regla r WHERE r.tarifario_id = v_tar.id AND r.activo AND r.linea = v_naviera) THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','alto','mensaje',
      format('SIN PRECIO PARA LA NAVIERA: el acuerdo con %s tiene precios por línea naviera y no incluye %s (%s). Revisa el tarifario antes de emitir.',
             v_cli.nombre_corto, coalesce(v_naviera, 'esta naviera'), coalesce(c.linea_maritima, 'sin naviera en la data del DT')));
  END IF;
  IF NOT core.iso6346_valido(c.contenedor) THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','alto','mensaje','El número de contenedor no pasa el dígito de control ISO 6346');
  END IF;
  IF c.mercaderia = 'SIMULADO' THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','alto','mensaje','Datos del DT simulados para prueba (puerto, tipo e ingreso supuestos)');
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_lineas) x WHERE x->>'rubro' IS NULL AND x->>'origen' <> 'SERV_ADICIONAL') THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','medio','mensaje','Hay conceptos sin código de rubro en Confac');
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_all) x WHERE x->>'origen' = 'SERV_ADICIONAL') THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','medio','mensaje','Incluye facturación del puerto trasladada al cliente (Servicios adicionales)');
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_lineas) x WHERE x->>'moneda' = 'PEN') THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','medio','mensaje',
      'Hay sobrecostos del puerto en soles: esta liquidación genera 2 prefacturas (una en USD y otra en S/)');
  END IF;
  IF c.iqbf THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','info','mensaje','Mercadería IQBF según la data del DT');
  END IF;
  IF c.tipo_servicio <> 'EXPO' AND c.fecha_salida_balanza IS NOT NULL AND c.fecha_salida_balanza <> p_fecha_retiro THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','medio','mensaje',
      format('Según la data del DT el contenedor salió el %s; estás liquidando con retiro al %s',
             to_char(c.fecha_salida_balanza, 'DD/MM/YYYY'), to_char(p_fecha_retiro, 'DD/MM/YYYY')));
  END IF;
  IF c.tipo_servicio = 'EXPO' AND c.fecha_salida_balanza IS NULL THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','medio','mensaje',
      format('Exportación: el contenedor sigue en el DT. Cálculo proyectado al %s (%s días); se emite cuando la data del DT registre la salida al puerto',
             to_char(p_fecha_retiro, 'DD/MM/YYYY'), p_fecha_retiro - c.fecha_ingreso_balanza));
  END IF;
  IF v_ac.tipo = 'SOLICITANTE' THEN
    v_alertas := v_alertas || (SELECT jsonb_build_object('nivel','info','mensaje',
      format('Solicitado por %s (indicado por %s el %s): se aplica su tarifa y se le factura. En la data del DT: cliente %s, agencia %s',
             v_cli.nombre_corto, coalesce(s.registrado_por, '—'), to_char(s.registrado_en, 'DD/MM/YYYY'), c.cliente, coalesce(c.agencia_aduana, '—')))
      FROM liq.solicitante s WHERE s.bl = c.bk);
  END IF;
  IF v_ac.tipo = 'SIMULACION' THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','alto','mensaje',
      'SIMULACIÓN con el tarifario ' || v_tar.codigo || ': no es el acuerdo real de este cliente');
  END IF;
  v_alertas := v_alertas || coalesce((SELECT jsonb_agg(DISTINCT jsonb_build_object('nivel','medio','mensaje',
      'Concepto del puerto sin clasificar: ' || s.concepto || ' (' || s.proveedor || '). Se cobra como servicio del puerto; avisa para clasificarlo'))
    FROM ops.servicio_adicional s LEFT JOIN tarifas.recupero_concepto rc ON rc.concepto = s.concepto
    WHERE s.contenedor = c.contenedor AND rc.concepto IS NULL AND upper(s.proveedor) IN ('APM','APMT','DPW','DPWC')
      AND liq.sa_corresponde(s, c, p_fecha_retiro)), '[]'::jsonb);
  v_alertas := v_alertas || coalesce((
    SELECT jsonb_build_array(jsonb_build_object('nivel','info','mensaje',
      'Tiene uso de área del puerto (' || string_agg(liq.moneda_origen(s) || ' ' || to_char(round(liq.monto_origen(s), 2), 'FM999G990D00'), ' + ')
      || '): no se suma aquí, se liquida aparte en la pestaña Uso de área'
      || CASE WHEN bool_and(it.servicio_id IS NOT NULL) THEN ' (ya liquidado)' WHEN bool_or(it.servicio_id IS NOT NULL) THEN ' (en parte ya liquidado)' ELSE ' (pendiente)' END))
    FROM ops.servicio_adicional s
    JOIN tarifas.recupero_concepto rc ON rc.concepto = s.concepto AND rc.tratamiento = 'LIQUIDACION_APARTE'
    LEFT JOIN liq.uso_area_item it ON it.servicio_id = s.id AND EXISTS (SELECT 1 FROM liq.liquidacion l
              WHERE l.id = it.liquidacion_id AND l.estado NOT IN ('ANULADA','REEMPLAZADA'))
    WHERE s.contenedor = c.contenedor AND liq.sa_corresponde(s, c, p_fecha_retiro)
      AND s.factura_proveedor IS NOT NULL AND s.factura_proveedor NOT LIKE 'ASUME%'
      AND coalesce(s.cliente, '') NOT LIKE 'ASUME%' AND coalesce(s.area, '') !~ '^(ASUME|SILE|VACIO)'
    HAVING count(*) > 0), '[]'::jsonb);
  IF c.unidad_operacion = 'SILE' THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','info','mensaje','En la data del DT la operación figura a cargo de SILE');
  END IF;
  IF v_fac->>'ruc' IS NULL THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','alto','mensaje','Falta el RUC de ' || coalesce(v_fac->>'razon_social','el cliente') || ' (a quien se factura): complétalo en la data del DT');
  END IF;
  IF v_ac.tipo = 'AGENCIA' THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','info','mensaje','Tarifario del acuerdo con la agencia ' || v_cli.nombre_corto || '; se factura al cliente ' || coalesce(v_fac->>'razon_social',''));
  END IF;
  IF (p_fecha_retiro - c.fecha_ingreso_balanza) > v_tar.dias_libres THEN
    v_alertas := v_alertas || jsonb_build_object('nivel','medio','mensaje',
      format('%s días en depósito: supera los %s días libres, se cobran %s días de almacenaje',
             p_fecha_retiro - c.fecha_ingreso_balanza, v_tar.dias_libres, (p_fecha_retiro - c.fecha_ingreso_balanza) - v_tar.dias_libres));
  END IF;
  v_alertas := v_alertas || coalesce((
    SELECT jsonb_agg(DISTINCT jsonb_build_object('nivel','info','mensaje', (x->>'concepto') || ': ' || (x->>'nota')))
    FROM jsonb_array_elements(v_all) x
    WHERE x->>'nota' IS NOT NULL AND x->>'origen' <> 'SERV_ADICIONAL' AND (x->>'incluido')::boolean), '[]'::jsonb);

  RETURN jsonb_build_object(
    'version_formato', 1,
    'emisor', jsonb_build_object('empresa', 'DEPOSITO TEMPORAL DEMO S.A.C.', 'sede', 'DT CALLAO'),
    'cliente', v_fac,
    'acuerdo', jsonb_build_object('tipo', v_ac.tipo, 'ruc', v_cli.ruc, 'razon_social', v_cli.razon_social, 'nombre', v_cli.nombre_corto),
    'tarifario', jsonb_build_object('codigo', v_tar.codigo, 'vigente_desde', v_tar.vigente_desde, 'mercaderia', v_tar.mercaderia),
    'servicio', jsonb_build_object(
        'bl', c.bk, 'contenedor', c.contenedor, 'tipo_servicio', c.tipo_servicio, 'operacion', c.tipo_servicio,
        'en_dt', c.tipo_servicio = 'EXPO' AND c.fecha_salida_balanza IS NULL,
        'tamano', c.tamano_cnt, 'clase', c.clase_cnt, 'isotype', c.isotype,
        'tipo_carga', c.tipo_carga, 'clase_imo', c.clase_imo, 'iqbf', c.iqbf, 'operador_portuario', c.operador_portuario,
        'conexion_reefer', c.conexion, 'linea_naviera', c.linea_maritima, 'naviera', v_naviera, 'agencia_aduana', c.agencia_aduana,
        'fecha_ingreso', c.fecha_ingreso_balanza, 'fecha_retiro', p_fecha_retiro, 'fecha_salida_dt', c.fecha_salida_balanza,
        'dias_en_deposito', p_fecha_retiro - c.fecha_ingreso_balanza),
    'movilizaciones', v_mov,
    'moneda', 'USD',
    'monedas', liq.monedas(v_lineas),
    'igv_tasa', v_igv,
    'lineas', v_lineas,
    'elecciones', v_elec,
    'totales', liq.totales(v_lineas),
    'totales_por_moneda', liq.totales_por_moneda(v_lineas),
    'totales_por_unidad', liq.totales_por_unidad(v_lineas),
    'alertas', v_alertas
  );
END $$;


--
-- Name: ctx(text, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.ctx(p_usuario text, p_perfil text DEFAULT NULL::text, p_comentario text DEFAULT NULL::text) RETURNS void
    LANGUAGE sql
    AS $$
  SELECT set_config('app.usuario', coalesce(p_usuario, ''), true),
         set_config('app.perfil', coalesce(p_perfil, ''), true),
         set_config('app.comentario', coalesce(p_comentario, ''), true), NULL::void
$$;


--
-- Name: dias_en_rango(numeric, numeric, integer, integer); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.dias_en_rango(p_desde numeric, p_hasta numeric, p_ini integer, p_fin integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  -- días del tramo [p_ini, p_fin] que caen dentro del rango [p_desde, p_hasta] (hasta vacío = sin tope)
  SELECT greatest(0, least(coalesce(p_hasta, p_fin)::int, p_fin) - greatest(coalesce(p_desde, p_ini)::int, p_ini) + 1)
$$;


--
-- Name: emitir(text, date, text, jsonb, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.emitir(p_contenedor text, p_fecha_retiro date, p_bl text DEFAULT NULL::text, p_ajustes jsonb DEFAULT '{}'::jsonb, p_usuario text DEFAULT NULL::text, p_origen text DEFAULT 'REAL'::text) RETURNS TABLE(liquidacion_id bigint, version integer, reemplazo_id bigint)
    LANGUAGE plpgsql
    AS $$
#variable_conflict use_column
DECLARE
  v_json   jsonb;
  v_prev   liq.liquidacion;
  v_ver    int;
  v_id     bigint;
  v_cli    int;
  v_tar    int;
BEGIN
  p_fecha_retiro := liq.fecha_servicio(p_contenedor, p_fecha_retiro, p_bl);
  IF EXISTS (SELECT 1 FROM liq.contenedor_dt(p_contenedor, current_date, p_bl) x
             WHERE x.tipo_servicio = 'EXPO' AND x.fecha_salida_balanza IS NULL) THEN
    RAISE EXCEPTION 'EXPORTACION SIN SALIDA: el contenedor % sigue en el DT según la data del DT. Se emite cuando registre la salida al puerto.', upper(p_contenedor);
  END IF;
  v_json := liq.cotizar_json(p_contenedor, p_fecha_retiro, p_bl, p_ajustes);
  IF EXISTS (SELECT 1 FROM liq.liquidacion l JOIN liq.liquidacion_contenedor lc ON lc.liquidacion_id = l.id
             WHERE lc.contenedor = v_json#>>'{servicio,contenedor}' AND l.bl = v_json#>>'{servicio,bl}'
               AND l.estado IN ('EMITIDA','EN_REVISION','OBSERVADA','FACTURADA')) THEN
    RAISE EXCEPTION 'El contenedor % ya está en la liquidación del booking %: anúlala o pide a facturación que la observe.',
      v_json#>>'{servicio,contenedor}', v_json#>>'{servicio,bl}';
  END IF;
  IF jsonb_array_length(v_json->'lineas') = 0 THEN
    RAISE EXCEPTION 'La liquidación no tiene líneas';
  END IF;
  -- Elecciones obligatorias (clase IMO sin dato, rango de peso del bulto) y naviera sin precio
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_json->'elecciones') e WHERE (e->>'elegidos')::int <> 1) THEN
    RAISE EXCEPTION 'FALTA ELEGIR en %: %. Es obligatorio para emitir.', v_json#>>'{servicio,contenedor}',
      (SELECT string_agg(e->>'etiqueta', ', ') FROM jsonb_array_elements(v_json->'elecciones') e WHERE (e->>'elegidos')::int <> 1);
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_json->'alertas') a WHERE a->>'mensaje' LIKE 'SIN PRECIO PARA LA NAVIERA%') THEN
    RAISE EXCEPTION 'SIN PRECIO PARA LA NAVIERA en %: revisa el tarifario del cliente antes de emitir', v_json#>>'{servicio,contenedor}';
  END IF;

  SELECT * INTO v_prev FROM liq.liquidacion l
  WHERE l.bl = v_json#>>'{servicio,bl}' AND l.contenedor = v_json#>>'{servicio,contenedor}'
    AND l.estado IN ('EMITIDA','EN_REVISION','OBSERVADA','FACTURADA')
  FOR UPDATE;
  IF v_prev.estado = 'EMITIDA' THEN
    RAISE EXCEPTION 'El contenedor % del BL % ya fue emitido (LQ-%). Para corregirlo, anula esa liquidación o pide a facturación que la observe.',
      v_prev.contenedor, v_prev.bl, lpad(v_prev.id::text, 6, '0');
  END IF;
  IF v_prev.estado = 'EN_REVISION' THEN
    RAISE EXCEPTION 'Facturación está revisando LQ-%. Pide que la observe para poder corregirla.', lpad(v_prev.id::text, 6, '0');
  END IF;
  IF v_prev.estado = 'FACTURADA' THEN
    RAISE EXCEPTION 'El contenedor % del BL % ya fue facturado (factura %). Anule primero si corresponde.',
      v_prev.contenedor, v_prev.bl, v_prev.factura_numero;
  END IF;
  IF v_prev.id IS NOT NULL THEN
    UPDATE liq.liquidacion SET estado = 'REEMPLAZADA' WHERE id = v_prev.id;
  END IF;

  SELECT coalesce(max(l.version), 0) + 1 INTO v_ver FROM liq.liquidacion l
  WHERE l.bl = v_json#>>'{servicio,bl}' AND l.contenedor = v_json#>>'{servicio,contenedor}';

  SELECT t.cliente_id INTO v_cli FROM tarifas.tarifario t WHERE t.codigo = v_json#>>'{tarifario,codigo}';
  SELECT t.id INTO v_tar FROM tarifas.tarifario t WHERE t.codigo = v_json#>>'{tarifario,codigo}';

  v_json := v_json || jsonb_build_object('liquidacion', jsonb_build_object(
              'version', v_ver, 'emitido_por', p_usuario, 'emitido_en', now(), 'origen', p_origen));

  INSERT INTO liq.liquidacion (facturar_ruc, facturar_razon, cliente_id, tarifario_id, bl, contenedor, fecha_retiro, version, estado, origen,
                               neto, igv, total, neto_pen, igv_pen, total_pen, json, hash, emitido_por)
  VALUES ((v_json#>>'{cliente,ruc}')::bigint, v_json#>>'{cliente,razon_social}', v_cli, v_tar, v_json#>>'{servicio,bl}', v_json#>>'{servicio,contenedor}', p_fecha_retiro, v_ver, 'EMITIDA',
          p_origen, (v_json#>>'{totales,neto}')::numeric, (v_json#>>'{totales,igv}')::numeric,
          (v_json#>>'{totales,total}')::numeric,
          coalesce((v_json#>>'{totales_por_moneda,PEN,neto}')::numeric, 0), coalesce((v_json#>>'{totales_por_moneda,PEN,igv}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,PEN,total}')::numeric, 0), v_json,
          encode(sha256(convert_to(v_json::text, 'UTF8')), 'hex'), p_usuario)
  RETURNING id INTO v_id;

  -- El JSON guardado lleva su propio número de liquidación
  UPDATE liq.liquidacion SET json = json || jsonb_build_object('liquidacion',
           (json->'liquidacion') || jsonb_build_object('id', v_id, 'codigo', 'LQ-' || lpad(v_id::text, 6, '0')))
  WHERE id = v_id;

  INSERT INTO liq.liquidacion_linea (liquidacion_id, item, codigo_rubro, concepto, unidad_negocio, origen,
                                     tarifa, cantidad, neto, igv, total, moneda)
  SELECT v_id, (x->>'item')::int, (x->>'rubro')::int, x->>'concepto', x->>'unidad_negocio', x->>'origen',
         (x->>'tarifa')::numeric, (x->>'cantidad')::numeric, (x->>'neto')::numeric,
         (x->>'igv')::numeric, (x->>'total')::numeric, coalesce(x->>'moneda', 'USD')
  FROM jsonb_array_elements(v_json->'lineas') x;

  RETURN QUERY SELECT v_id, v_ver, v_prev.id;
END $$;


--
-- Name: emitir_bk(text, text[], date, jsonb, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.emitir_bk(p_bl text, p_contenedores text[], p_fecha date, p_ajustes jsonb DEFAULT '{}'::jsonb, p_usuario text DEFAULT NULL::text, p_origen text DEFAULT 'REAL'::text) RETURNS TABLE(liquidacion_id bigint, version integer, reemplazo_id bigint)
    LANGUAGE plpgsql
    AS $$
#variable_conflict use_column
DECLARE
  v_json jsonb;
  v_cnt  text;
  v_prev liq.liquidacion;
  v_obs  bigint;
  v_ver  int;
  v_id   bigint;
  v_cli  int;
  v_tar  int;
  v_bl   text;
BEGIN
  SELECT array_agg(DISTINCT upper(trim(x)) ORDER BY upper(trim(x))) INTO p_contenedores FROM unnest(p_contenedores) x;
  -- Bloqueo: ningún contenedor puede estar en una liquidación vigente (salvo una consolidada OBSERVADA de este mismo booking)
  FOREACH v_cnt IN ARRAY p_contenedores LOOP
    v_prev := liq.liquidacion_vigente(v_cnt, p_bl);
    IF v_prev.id IS NOT NULL AND NOT (v_prev.estado = 'OBSERVADA' AND v_prev.tipo = 'FCL_BK') THEN
      RAISE EXCEPTION 'El contenedor % del BL % ya está en la liquidación LQ-% (%). Anúlala o pide a facturación que la observe.',
        v_cnt, p_bl, lpad(v_prev.id::text, 6, '0'), lower(v_prev.estado);
    END IF;
    IF v_prev.id IS NOT NULL THEN v_obs := v_prev.id; END IF;
    IF EXISTS (SELECT 1 FROM liq.contenedor_dt(v_cnt, current_date, p_bl) x WHERE x.tipo_servicio = 'EXPO' AND x.fecha_salida_balanza IS NULL) THEN
      RAISE EXCEPTION 'EXPORTACION SIN SALIDA: el contenedor % sigue en el DT según la data del DT. Se emite cuando registre la salida al puerto.', v_cnt;
    END IF;
  END LOOP;
  v_json := liq.cotizar_bk_json(p_bl, p_contenedores, p_fecha, p_ajustes);
  IF jsonb_array_length(v_json->'lineas') = 0 THEN RAISE EXCEPTION 'La liquidación no tiene líneas'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_json->'elecciones') e WHERE (e->>'elegidos')::int <> 1) THEN
    RAISE EXCEPTION 'FALTA ELEGIR en %. Es obligatorio para emitir.',
      (SELECT string_agg(DISTINCT (e->>'contenedor') || ': ' || (e->>'etiqueta'), ', ') FROM jsonb_array_elements(v_json->'elecciones') e WHERE (e->>'elegidos')::int <> 1);
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_json->'alertas') a WHERE a->>'mensaje' LIKE 'SIN PRECIO PARA LA NAVIERA%') THEN
    RAISE EXCEPTION 'SIN PRECIO PARA LA NAVIERA: revisa el tarifario del cliente antes de emitir';
  END IF;
  v_bl := v_json#>>'{servicio,bl}';
  IF v_obs IS NOT NULL THEN UPDATE liq.liquidacion SET estado = 'REEMPLAZADA' WHERE id = v_obs; END IF;
  SELECT coalesce(max(l.version), 0) + 1 INTO v_ver FROM liq.liquidacion l WHERE l.bl = v_bl AND l.contenedor = v_json#>>'{servicio,contenedor}';
  SELECT t.cliente_id, t.id INTO v_cli, v_tar FROM tarifas.tarifario t WHERE t.codigo = v_json#>>'{tarifario,codigo}';
  v_json := v_json || jsonb_build_object('liquidacion', jsonb_build_object('version', v_ver, 'emitido_por', p_usuario, 'emitido_en', now(), 'origen', p_origen));
  INSERT INTO liq.liquidacion (facturar_ruc, facturar_razon, cliente_id, tarifario_id, bl, contenedor, fecha_retiro, version, estado, origen, tipo,
                               neto, igv, total, neto_pen, igv_pen, total_pen, json, hash, emitido_por)
  VALUES ((v_json#>>'{cliente,ruc}')::bigint, v_json#>>'{cliente,razon_social}', v_cli, v_tar, v_bl, v_json#>>'{servicio,contenedor}',
          (v_json#>>'{servicio,fecha_retiro}')::date, v_ver, 'EMITIDA', p_origen, 'FCL_BK',
          coalesce((v_json#>>'{totales_por_moneda,USD,neto}')::numeric, 0), coalesce((v_json#>>'{totales_por_moneda,USD,igv}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,USD,total}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,PEN,neto}')::numeric, 0), coalesce((v_json#>>'{totales_por_moneda,PEN,igv}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,PEN,total}')::numeric, 0),
          v_json, encode(sha256(convert_to(v_json::text, 'UTF8')), 'hex'), p_usuario)
  RETURNING id INTO v_id;
  UPDATE liq.liquidacion SET json = json || jsonb_build_object('liquidacion',
           (json->'liquidacion') || jsonb_build_object('id', v_id, 'codigo', 'LQ-' || lpad(v_id::text, 6, '0')))
  WHERE id = v_id;
  INSERT INTO liq.liquidacion_linea (liquidacion_id, item, codigo_rubro, concepto, unidad_negocio, origen, tarifa, cantidad, neto, igv, total, moneda)
  SELECT v_id, (x->>'item')::int, (x->>'rubro')::int, x->>'concepto', x->>'unidad_negocio', x->>'origen',
         (x->>'tarifa')::numeric, (x->>'cantidad')::numeric, (x->>'neto')::numeric, (x->>'igv')::numeric, (x->>'total')::numeric, coalesce(x->>'moneda', 'USD')
  FROM jsonb_array_elements(v_json->'lineas') x;
  INSERT INTO liq.liquidacion_contenedor (liquidacion_id, contenedor) SELECT v_id, unnest(p_contenedores);
  RETURN QUERY SELECT v_id, v_ver, v_obs;
END $$;


--
-- Name: emitir_uso_area(integer, date, date, jsonb, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.emitir_uso_area(p_parte_id integer, p_desde date, p_hasta date, p_excluir jsonb DEFAULT '[]'::jsonb, p_usuario text DEFAULT NULL::text, p_origen text DEFAULT 'REAL'::text) RETURNS TABLE(liquidacion_id bigint, version integer, reemplazo_id bigint)
    LANGUAGE plpgsql
    AS $$
#variable_conflict use_column
DECLARE
  v_json jsonb;
  v_id   bigint;
  v_ver  int;
  v_tar  int;
BEGIN
  -- tarifario del cliente (la liquidación lo exige): el de importación vigente, o el más reciente
  SELECT t.id INTO v_tar FROM tarifas.tarifario t WHERE t.cliente_id = p_parte_id
  ORDER BY (t.operacion = 'IMPO_FCL') DESC, (t.vigente_desde <= p_hasta) DESC, t.vigente_desde DESC LIMIT 1;
  IF v_tar IS NULL THEN RAISE EXCEPTION 'El cliente no tiene tarifario cargado'; END IF;
  IF p_desde IS NULL OR p_hasta IS NULL OR p_hasta < p_desde THEN RAISE EXCEPTION 'Indica un rango de fechas válido'; END IF;
  v_json := liq.uso_area_json(p_parte_id, p_desde, p_hasta, p_excluir);
  IF jsonb_array_length(v_json->'lineas') = 0 THEN RAISE EXCEPTION 'No hay uso de área pendiente de este cliente en esas fechas'; END IF;
  SELECT coalesce(max(l.version), 0) + 1 INTO v_ver FROM liq.liquidacion l
  WHERE l.bl = v_json#>>'{servicio,bl}' AND l.contenedor = 'USO DE AREA';
  IF EXISTS (SELECT 1 FROM liq.liquidacion l WHERE l.bl = v_json#>>'{servicio,bl}' AND l.contenedor = 'USO DE AREA'
             AND l.estado IN ('EMITIDA','EN_REVISION','OBSERVADA','FACTURADA')) THEN
    -- mismo cliente y mismas fechas ya emitido: lo nuevo (facturas del puerto llegadas después) va con un sufijo
    v_json := jsonb_set(v_json, '{servicio,bl}', to_jsonb((v_json#>>'{servicio,bl}') || ' (' || v_ver || ')'));
    v_ver := 1;
  END IF;
  v_json := v_json || jsonb_build_object('tarifario', (SELECT jsonb_build_object('codigo', t.codigo, 'vigente_desde', t.vigente_desde)
                                                      FROM tarifas.tarifario t WHERE t.id = v_tar))
                    || jsonb_build_object('liquidacion', jsonb_build_object(
              'version', v_ver, 'emitido_por', p_usuario, 'emitido_en', now(), 'origen', p_origen));
  INSERT INTO liq.liquidacion (facturar_ruc, facturar_razon, cliente_id, tarifario_id, bl, contenedor, fecha_retiro, version, estado,
                               origen, tipo, neto, igv, total, neto_pen, igv_pen, total_pen, json, hash, emitido_por)
  VALUES ((v_json#>>'{cliente,ruc}')::bigint, v_json#>>'{cliente,razon_social}', p_parte_id, v_tar,
          v_json#>>'{servicio,bl}', 'USO DE AREA', p_hasta, v_ver, 'EMITIDA', p_origen, 'USO_AREA',
          coalesce((v_json#>>'{totales_por_moneda,USD,neto}')::numeric, 0), coalesce((v_json#>>'{totales_por_moneda,USD,igv}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,USD,total}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,PEN,neto}')::numeric, 0), coalesce((v_json#>>'{totales_por_moneda,PEN,igv}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,PEN,total}')::numeric, 0),
          v_json, encode(sha256(convert_to(v_json::text, 'UTF8')), 'hex'), p_usuario)
  RETURNING id INTO v_id;
  UPDATE liq.liquidacion SET json = json || jsonb_build_object('liquidacion',
           (json->'liquidacion') || jsonb_build_object('id', v_id, 'codigo', 'LQ-' || lpad(v_id::text, 6, '0')))
  WHERE id = v_id;
  INSERT INTO liq.liquidacion_linea (liquidacion_id, item, codigo_rubro, concepto, unidad_negocio, origen, tarifa, cantidad, neto, igv, total, moneda)
  SELECT v_id, (x->>'item')::int, NULL, x->>'concepto', 'DT', 'SERV_ADICIONAL', (x->>'tarifa')::numeric, 1,
         (x->>'neto')::numeric, (x->>'igv')::numeric, (x->>'total')::numeric, coalesce(x->>'moneda', 'USD')
  FROM jsonb_array_elements(v_json->'lineas') x;
  -- apagar: estas facturas del puerto ya no se vuelven a liquidar (salvo que se anule esta liquidación)
  INSERT INTO liq.uso_area_item (servicio_id, liquidacion_id)
  SELECT (x->>'servicio_id')::bigint, v_id FROM jsonb_array_elements(v_json->'lineas') x
  ON CONFLICT (servicio_id) DO UPDATE SET liquidacion_id = EXCLUDED.liquidacion_id;
  RETURN QUERY SELECT v_id, v_ver, NULL::bigint;
END $$;


--
-- Name: etiqueta_eleccion(text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.etiqueta_eleccion(p_grupo text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT CASE WHEN p_grupo = 'IMO' THEN 'Clase IMO según la DAM'
              WHEN p_grupo LIKE 'PESO:%' THEN 'Peso del bulto (' || CASE split_part(p_grupo, ':', 2)
                   WHEN 'CUADRILLA' THEN 'cuadrilla' WHEN 'MONTACARGA' THEN 'montacargas' WHEN 'MANIPULEO' THEN 'movilización'
                   ELSE lower(split_part(p_grupo, ':', 2)) END || ')'
              ELSE p_grupo END
$$;


--
-- Name: etiqueta_rango(text, numeric, numeric); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.etiqueta_rango(p_tipo text, p_desde numeric, p_hasta numeric) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT CASE p_tipo
    WHEN 'DIAS' THEN CASE WHEN p_hasta IS NULL THEN 'desde el día ' || liq.num_txt(p_desde)
                          ELSE 'días ' || liq.num_txt(p_desde) || ' a ' || liq.num_txt(p_hasta) END
    WHEN 'PESO_BULTO_KG' THEN CASE WHEN coalesce(p_desde, 0) <= 0 THEN 'bulto hasta ' || liq.num_txt(p_hasta) || ' kg'
                                   WHEN p_hasta IS NULL THEN 'bulto de más de ' || liq.num_txt(p_desde) || ' kg'
                                   ELSE 'bulto de ' || liq.num_txt(p_desde) || ' a ' || liq.num_txt(p_hasta) || ' kg' END
  END
$$;


--
-- Name: fecha_servicio(text, date, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.fecha_servicio(p_contenedor text, p_fecha date, p_bl text DEFAULT NULL::text) RETURNS date
    LANGUAGE sql STABLE
    AS $$
  SELECT coalesce(
    -- el registro vigente a la fecha indicada
    (SELECT CASE WHEN c.tipo_servicio = 'EXPO' THEN coalesce(c.fecha_salida_balanza, current_date) ELSE p_fecha END
     FROM liq.contenedor_dt(p_contenedor, coalesce(p_fecha, current_date), p_bl) c WHERE c.contenedor IS NOT NULL),
    -- una exportación que ingresó después de esa fecha (en EXPO la fecha que se ingresa no importa)
    (SELECT coalesce(c.fecha_salida_balanza, current_date)
     FROM liq.contenedor_dt(p_contenedor, current_date, p_bl) c WHERE c.tipo_servicio = 'EXPO'),
    p_fecha)
$$;


--
-- Name: guardar(jsonb, date, text, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.guardar(p_json jsonb, p_fecha date, p_tipo text, p_usuario text DEFAULT NULL::text, p_origen text DEFAULT 'REAL'::text) RETURNS TABLE(liquidacion_id bigint, version integer, reemplazo_id bigint)
    LANGUAGE plpgsql
    AS $$
#variable_conflict use_column
DECLARE
  v_json jsonb := p_json;
  v_bl   text := p_json#>>'{servicio,bl}';
  v_cnt  text := p_json#>>'{servicio,contenedor}';
  v_prev liq.liquidacion;
  v_ver  int;
  v_id   bigint;
BEGIN
  IF jsonb_array_length(v_json->'lineas') = 0 THEN RAISE EXCEPTION 'La liquidación no tiene líneas'; END IF;
  IF NOT v_json ? 'totales_por_moneda' THEN
    v_json := v_json || jsonb_build_object('totales_por_moneda', liq.totales_por_moneda(v_json->'lineas'), 'monedas', liq.monedas(v_json->'lineas'));
  END IF;
  SELECT * INTO v_prev FROM liq.liquidacion l
  WHERE l.bl = v_bl AND l.contenedor = v_cnt AND l.estado IN ('EMITIDA','EN_REVISION','OBSERVADA','FACTURADA') FOR UPDATE;
  IF v_prev.estado = 'EN_REVISION' THEN
    RAISE EXCEPTION 'Facturación está revisando LQ-%. Pide que la observe para poder corregirla.', lpad(v_prev.id::text, 6, '0');
  END IF;
  IF v_prev.estado = 'FACTURADA' THEN
    RAISE EXCEPTION '% ya fue facturado (factura %). Anule primero si corresponde.', v_bl, v_prev.factura_numero;
  END IF;
  IF v_prev.id IS NOT NULL THEN UPDATE liq.liquidacion SET estado = 'REEMPLAZADA' WHERE id = v_prev.id; END IF;
  SELECT coalesce(max(l.version), 0) + 1 INTO v_ver FROM liq.liquidacion l WHERE l.bl = v_bl AND l.contenedor = v_cnt;

  v_json := v_json || jsonb_build_object('liquidacion', jsonb_build_object(
              'version', v_ver, 'emitido_por', p_usuario, 'emitido_en', now(), 'origen', p_origen));
  INSERT INTO liq.liquidacion (cliente_id, tarifario_id, bl, contenedor, fecha_retiro, version, estado, origen, tipo,
                               neto, igv, total, neto_pen, igv_pen, total_pen, json, hash, emitido_por)
  VALUES ((SELECT id FROM core.cliente WHERE ruc = (v_json#>>'{cliente,ruc}')::bigint),
          (SELECT id FROM tarifas.tarifario WHERE codigo = v_json#>>'{tarifario,codigo}'),
          v_bl, v_cnt, p_fecha, v_ver, 'EMITIDA', p_origen, p_tipo,
          (v_json#>>'{totales,neto}')::numeric, (v_json#>>'{totales,igv}')::numeric, (v_json#>>'{totales,total}')::numeric,
          coalesce((v_json#>>'{totales_por_moneda,PEN,neto}')::numeric, 0), coalesce((v_json#>>'{totales_por_moneda,PEN,igv}')::numeric, 0),
          coalesce((v_json#>>'{totales_por_moneda,PEN,total}')::numeric, 0),
          v_json, encode(sha256(convert_to(v_json::text, 'UTF8')), 'hex'), p_usuario)
  RETURNING id INTO v_id;
  UPDATE liq.liquidacion SET json = json || jsonb_build_object('liquidacion',
           (json->'liquidacion') || jsonb_build_object('id', v_id, 'codigo', 'LQ-' || lpad(v_id::text, 6, '0')))
  WHERE id = v_id;
  INSERT INTO liq.liquidacion_linea (liquidacion_id, item, codigo_rubro, concepto, unidad_negocio, origen,
                                     tarifa, cantidad, neto, igv, total, moneda)
  SELECT v_id, (x->>'item')::int, (x->>'rubro')::int, x->>'concepto', x->>'unidad_negocio', x->>'origen',
         (x->>'tarifa')::numeric, (x->>'cantidad')::numeric, (x->>'neto')::numeric, (x->>'igv')::numeric, (x->>'total')::numeric, coalesce(x->>'moneda', 'USD')
  FROM jsonb_array_elements(v_json->'lineas') x;
  RETURN QUERY SELECT v_id, v_ver, v_prev.id;
END $$;


--
-- Name: liquidacion; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.liquidacion (
    id bigint NOT NULL,
    cliente_id integer NOT NULL,
    tarifario_id integer NOT NULL,
    bl text NOT NULL,
    contenedor text NOT NULL,
    fecha_retiro date NOT NULL,
    version integer NOT NULL,
    estado text NOT NULL,
    origen text DEFAULT 'REAL'::text NOT NULL,
    neto numeric(12,2) NOT NULL,
    igv numeric(12,2) NOT NULL,
    total numeric(12,2) NOT NULL,
    json jsonb NOT NULL,
    hash text NOT NULL,
    emitido_por text,
    emitido_en timestamp with time zone DEFAULT now() NOT NULL,
    factura_numero text,
    facturado_por text,
    facturado_en timestamp with time zone,
    anulado_motivo text,
    anulado_en timestamp with time zone,
    tipo text DEFAULT 'FCL'::text NOT NULL,
    facturar_ruc bigint,
    facturar_razon text,
    observado_motivo text,
    revision_por text,
    revision_en timestamp with time zone,
    factura_id bigint,
    neto_pen numeric(12,2) DEFAULT 0 NOT NULL,
    igv_pen numeric(12,2) DEFAULT 0 NOT NULL,
    total_pen numeric(12,2) DEFAULT 0 NOT NULL,
    CONSTRAINT liquidacion_estado_check CHECK ((estado = ANY (ARRAY['EMITIDA'::text, 'EN_REVISION'::text, 'OBSERVADA'::text, 'FACTURADA'::text, 'REEMPLAZADA'::text, 'ANULADA'::text]))),
    CONSTRAINT liquidacion_origen_check CHECK ((origen = ANY (ARRAY['REAL'::text, 'PRUEBA'::text]))),
    CONSTRAINT liquidacion_tipo_check CHECK ((tipo = ANY (ARRAY['FCL'::text, 'FCL_BK'::text, 'CS_MENSUAL'::text, 'CS_DEPOSITO'::text, 'USO_AREA'::text]))),
    CONSTRAINT liquidacion_version_check CHECK ((version >= 1))
);


--
-- Name: COLUMN liquidacion.total; Type: COMMENT; Schema: liq; Owner: -
--

COMMENT ON COLUMN liq.liquidacion.total IS 'Total en USD (servicios del DT y sobrecostos del puerto facturados en dólares)';


--
-- Name: COLUMN liquidacion.total_pen; Type: COMMENT; Schema: liq; Owner: -
--

COMMENT ON COLUMN liq.liquidacion.total_pen IS 'Total en soles (sobrecostos del puerto facturados en soles, p. ej. uso de área DPW)';


--
-- Name: liquidacion_vigente(text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.liquidacion_vigente(p_contenedor text, p_bl text) RETURNS liq.liquidacion
    LANGUAGE sql STABLE
    AS $$
  SELECT l.* FROM liq.liquidacion l
  WHERE l.estado IN ('EMITIDA','EN_REVISION','OBSERVADA','FACTURADA') AND l.bl = upper(trim(p_bl))
    AND (l.contenedor = upper(trim(p_contenedor))
         OR EXISTS (SELECT 1 FROM liq.liquidacion_contenedor lc WHERE lc.liquidacion_id = l.id AND lc.contenedor = upper(trim(p_contenedor))))
  ORDER BY l.id DESC LIMIT 1
$$;


--
-- Name: marcar_facturada(bigint, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.marcar_facturada(p_id bigint, p_factura text, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN PERFORM liq.registrar_factura(ARRAY[p_id], p_factura, current_date, NULL, p_usuario); END $$;


--
-- Name: servicio_adicional; Type: TABLE; Schema: ops; Owner: -
--

CREATE TABLE ops.servicio_adicional (
    id bigint NOT NULL,
    importacion_id integer,
    fila integer,
    gkey text,
    contenedor text,
    fecha_desde date,
    fecha_hasta date,
    fecha_recepcion date,
    concepto text,
    descripcion text,
    cantidad numeric,
    tarifa numeric,
    monto numeric,
    moneda text,
    monto_usd numeric,
    proveedor text,
    regimen text,
    bl text,
    bl_master text,
    factura_proveedor text,
    cliente text,
    cliente_facturar text,
    ejecutivo text,
    status_ops text,
    area text
);


--
-- Name: moneda_origen(ops.servicio_adicional); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.moneda_origen(s ops.servicio_adicional) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT CASE WHEN upper(coalesce(s.moneda, '')) IN ('PEN','S/','S/.','SOLES','SOL') THEN 'PEN' ELSE 'USD' END
$$;


--
-- Name: monedas(jsonb); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.monedas(p_lineas jsonb) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT coalesce(jsonb_agg(mon ORDER BY mon DESC), '[]'::jsonb)      -- USD primero, luego PEN
  FROM (SELECT DISTINCT coalesce(x->>'moneda', 'USD') mon FROM jsonb_array_elements(p_lineas) x) q
$$;


--
-- Name: monedas_pendientes(bigint); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.monedas_pendientes(p_id bigint) RETURNS text[]
    LANGUAGE sql STABLE
    AS $$
  SELECT coalesce(array_agg(m.mon ORDER BY m.mon DESC), '{}')
  FROM liq.liquidacion l, LATERAL (VALUES ('USD', l.total), ('PEN', l.total_pen)) m(mon, t)
  WHERE l.id = p_id AND m.t > 0
    AND NOT EXISTS (SELECT 1 FROM liq.factura_liquidacion fl JOIN liq.factura f ON f.id = fl.factura_id
                    WHERE fl.liquidacion_id = l.id AND f.tipo = 'FACTURA' AND f.estado <> 'ANULADA' AND f.moneda = m.mon)
$$;


--
-- Name: monto_en(liq.liquidacion, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.monto_en(l liq.liquidacion, p_moneda text) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$ SELECT CASE WHEN p_moneda = 'PEN' THEN l.total_pen ELSE l.total END $$;


--
-- Name: monto_origen(ops.servicio_adicional); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.monto_origen(s ops.servicio_adicional) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT CASE WHEN liq.moneda_origen(s) = 'PEN' THEN s.monto
              ELSE coalesce(CASE WHEN upper(coalesce(s.moneda, '')) = 'USD' THEN s.monto END, s.monto_usd) END
$$;


--
-- Name: num_txt(numeric); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.num_txt(n numeric) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $_$ SELECT regexp_replace(to_char(n, 'FM999999990.##'), '\.$', '') $_$;


--
-- Name: observar(bigint, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.observar(p_id bigint, p_motivo text, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF coalesce(trim(p_motivo), '') = '' THEN RAISE EXCEPTION 'Indica qué hay que corregir'; END IF;
  PERFORM liq.ctx(p_usuario, 'FACTURACION', trim(p_motivo));
  UPDATE liq.liquidacion SET estado = 'OBSERVADA', observado_motivo = trim(p_motivo)
  WHERE id = p_id AND estado IN ('EMITIDA','EN_REVISION');
  IF NOT FOUND THEN RAISE EXCEPTION 'Solo se observa una liquidación pendiente o en revisión'; END IF;
END $$;


--
-- Name: operaciones_directas(text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.operaciones_directas(p_entrada text) RETURNS TABLE(tipo_servicio text, bl text, contenedor text, cliente text, fecha_desde date, fecha_hasta date, fuente text, cargos jsonb)
    LANGUAGE sql STABLE
    AS $$
  WITH e AS (SELECT upper(trim(p_entrada)) AS v, core.bl_base(p_entrada) AS b),
  data_dt AS (   -- directas registradas en la data del DT
    SELECT s.tipo_servicio, s.bk, s.contenedor, s.cliente, s.fecha_ingreso_balanza AS d, s.fecha_salida_balanza AS h
    FROM dt.contenedor_standby s, e
    WHERE s.motivo LIKE 'Embarque o descarga directa%'
      AND (s.contenedor = e.v OR s.bk = e.v OR core.bl_base(s.bk) = e.b)
  ),
  sa AS (      -- cobros del puerto sin servicio del DT
    SELECT s.*, CASE WHEN upper(coalesce(s.regimen, '')) LIKE 'EXP%' THEN 'EXPO' ELSE 'IMPO' END AS ts
    FROM ops.servicio_adicional s, e
    WHERE (s.contenedor = e.v OR s.bl = e.v OR core.bl_base(s.bl) = e.b OR s.bl_master = e.v)
      AND liq.sa_sin_dt(s)
  ),
  grupos AS (
    SELECT a.tipo_servicio, a.bk AS bl, a.contenedor, a.cliente, a.d, a.h, 'DATA_DT' AS fuente FROM data_dt a
    UNION
    SELECT s.ts, coalesce(s.bl, '(sin BL)'), s.contenedor, max(split_part(s.cliente, ' - ', 1)),
           min(coalesce(s.fecha_desde, s.fecha_recepcion)), max(coalesce(s.fecha_hasta, s.fecha_desde, s.fecha_recepcion)), 'FACTURA DEL PUERTO'
    FROM sa s
    WHERE NOT EXISTS (SELECT 1 FROM data_dt a WHERE a.contenedor = s.contenedor)
    GROUP BY 1, 2, 3
  )
  SELECT g.tipo_servicio, g.bl, g.contenedor, g.cliente, g.d, g.h, g.fuente,
         coalesce((SELECT jsonb_agg(jsonb_build_object(
                    'concepto', s.concepto, 'proveedor', s.proveedor, 'descripcion', s.descripcion,
                    'fecha', coalesce(s.fecha_desde, s.fecha_recepcion), 'factura', s.factura_proveedor,
                    'moneda', liq.moneda_origen(s), 'monto', round(liq.monto_origen(s), 2),
                    'tratamiento', CASE
                       WHEN s.factura_proveedor LIKE 'ASUME%' OR coalesce(s.cliente, '') LIKE 'ASUME%' OR coalesce(s.area, '') ~ '^(ASUME|SILE|VACIO)' THEN 'ASUME DEPOSITO'
                       WHEN rc.tratamiento = 'LIQUIDACION_APARTE' THEN 'USO DE ÁREA (APARTE)'
                       WHEN rc.tratamiento = 'STAND_BY' THEN 'STAND BY'
                       WHEN rc.tratamiento = 'CUBIERTO_TARIFA' THEN 'CUBIERTO POR TARIFA'
                       WHEN rc.tratamiento IN ('REFACTURAR', 'DISPARA_SINI') OR (rc.concepto IS NULL AND upper(s.proveedor) IN ('APM','APMT','DPW','DPWC')) THEN 'SE TRASLADA'
                       ELSE 'POR DEFINIR' END)
                    ORDER BY coalesce(s.fecha_desde, s.fecha_recepcion))
                   FROM ops.servicio_adicional s LEFT JOIN tarifas.recupero_concepto rc ON rc.concepto = s.concepto
                   WHERE s.contenedor = g.contenedor AND liq.sa_sin_dt(s)
                     AND (s.bl IS NULL OR core.bl_base(s.bl) = core.bl_base(g.bl) OR left(core.norm(split_part(s.cliente, ' - ', 1)), 10) = left(core.norm(g.cliente), 10))
                     AND coalesce(s.fecha_desde, s.fecha_recepcion) BETWEEN coalesce(g.d, '1900-01-01'::date) - 30 AND coalesce(g.h, current_date) + 60),
                  '[]'::jsonb)
  FROM grupos g
  ORDER BY g.bl, g.contenedor
$$;


--
-- Name: FUNCTION operaciones_directas(p_entrada text); Type: COMMENT; Schema: liq; Owner: -
--

COMMENT ON FUNCTION liq.operaciones_directas(p_entrada text) IS 'Impo/expo directas (no ingresan al DT) de un BL o contenedor: de la data del DT (stand by) o solo de las facturas del puerto, con sus cobros.';


--
-- Name: pagar_factura(bigint, date, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.pagar_factura(p_factura bigint, p_fecha date DEFAULT CURRENT_DATE, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
  UPDATE liq.factura SET estado = 'PAGADA', pagado_en = coalesce(p_fecha, current_date) WHERE id = p_factura AND estado = 'EMITIDA';
  IF NOT FOUND THEN RAISE EXCEPTION 'La factura no está pendiente de pago'; END IF;
  INSERT INTO liq.evento (liquidacion_id, factura_id, accion, de_estado, a_estado, usuario, perfil, comentario)
  SELECT fl.liquidacion_id, p_factura, 'PAGO', 'FACTURADA', 'FACTURADA', p_usuario, 'FACTURACION',
         'Factura cancelada (pagada) el ' || to_char(coalesce(p_fecha, current_date), 'DD/MM/YYYY')
  FROM liq.factura_liquidacion fl WHERE fl.factura_id = p_factura;
END $$;


--
-- Name: registrar_factura(bigint[], text, date, numeric, text, text, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.registrar_factura(p_ids bigint[], p_numero text, p_fecha date DEFAULT CURRENT_DATE, p_total numeric DEFAULT NULL::numeric, p_usuario text DEFAULT NULL::text, p_origen text DEFAULT 'MANUAL'::text, p_observacion text DEFAULT NULL::text, p_moneda text DEFAULT 'USD'::text) RETURNS bigint
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_num  text := upper(regexp_replace(trim(coalesce(p_numero, '')), '\s+', '', 'g'));
  v_mon  text := CASE WHEN upper(trim(coalesce(p_moneda, 'USD'))) IN ('PEN','S/','S/.','SOLES') THEN 'PEN' ELSE 'USD' END;
  v_lbl  text;
  v_n    int;
  v_ok   int;
  v_ruc  int;
  v_txt  text;
  v_sum  record;
  v_igv  numeric;
  v_tot  numeric;
  v_id   bigint;
BEGIN
  v_lbl := CASE v_mon WHEN 'PEN' THEN 'soles (S/)' ELSE 'dólares (USD)' END;
  IF v_num = '' THEN RAISE EXCEPTION 'Indica el número de factura (serie-número)'; END IF;
  IF coalesce(array_length(p_ids, 1), 0) = 0 THEN RAISE EXCEPTION 'Selecciona al menos una liquidación'; END IF;
  IF EXISTS (SELECT 1 FROM liq.factura WHERE numero = v_num) THEN RAISE EXCEPTION 'La factura % ya está registrada', v_num; END IF;
  SELECT count(*), count(*) FILTER (WHERE estado IN ('EMITIDA','EN_REVISION')),
         count(DISTINCT coalesce(l.facturar_ruc, c.ruc, -l.cliente_id))
    INTO v_n, v_ok, v_ruc
  FROM liq.liquidacion l JOIN core.cliente c ON c.id = l.cliente_id WHERE l.id = ANY (p_ids);
  IF v_n <> array_length(p_ids, 1) THEN RAISE EXCEPTION 'Alguna liquidación no existe'; END IF;
  IF v_ok <> v_n THEN RAISE EXCEPTION 'Solo se facturan liquidaciones pendientes o en revisión'; END IF;
  IF v_ruc > 1 THEN RAISE EXCEPTION 'Una factura no puede mezclar clientes distintos'; END IF;

  SELECT string_agg('LQ-' || lpad(l.id::text, 6, '0'), ', ' ORDER BY l.id) INTO v_txt
  FROM liq.liquidacion l WHERE l.id = ANY (p_ids) AND liq.monto_en(l, v_mon) <= 0;
  IF v_txt IS NOT NULL THEN RAISE EXCEPTION 'No hay importes en % para facturar en: %', v_lbl, v_txt; END IF;
  SELECT string_agg(DISTINCT 'LQ-' || lpad(fl.liquidacion_id::text, 6, '0') || ' (' || f.numero || ')', ', ') INTO v_txt
  FROM liq.factura_liquidacion fl JOIN liq.factura f ON f.id = fl.factura_id
  WHERE fl.liquidacion_id = ANY (p_ids) AND f.tipo = 'FACTURA' AND f.estado <> 'ANULADA' AND f.moneda = v_mon;
  IF v_txt IS NOT NULL THEN RAISE EXCEPTION 'Ya tienen factura en %: %', v_lbl, v_txt; END IF;

  SELECT sum(CASE WHEN v_mon = 'PEN' THEN l.neto_pen ELSE l.neto END) neto,
         sum(CASE WHEN v_mon = 'PEN' THEN l.igv_pen  ELSE l.igv  END) igv,
         sum(liq.monto_en(l, v_mon)) total,
         max(coalesce(l.facturar_ruc, c.ruc)) ruc, max(coalesce(l.facturar_razon, c.razon_social)) razon
    INTO v_sum
  FROM liq.liquidacion l JOIN core.cliente c ON c.id = l.cliente_id WHERE l.id = ANY (p_ids);
  SELECT valor::numeric INTO v_igv FROM core.parametro WHERE clave = 'IGV';
  v_tot := coalesce(p_total, v_sum.total);

  INSERT INTO liq.factura (numero, cliente_ruc, cliente_razon, fecha_emision, moneda, neto, igv, total, origen, observacion, registrado_por)
  VALUES (v_num, v_sum.ruc, v_sum.razon, coalesce(p_fecha, current_date), v_mon,
          CASE WHEN p_total IS NULL THEN v_sum.neto ELSE round(v_tot / (1 + v_igv), 2) END,
          CASE WHEN p_total IS NULL THEN v_sum.igv ELSE v_tot - round(v_tot / (1 + v_igv), 2) END,
          v_tot, p_origen, nullif(trim(p_observacion), ''), p_usuario)
  RETURNING id INTO v_id;
  INSERT INTO liq.factura_liquidacion SELECT v_id, unnest(p_ids);

  PERFORM liq.ctx(p_usuario, 'FACTURACION', 'Factura ' || v_num || CASE WHEN v_mon = 'PEN' THEN ' (S/)' ELSE '' END ||
                  CASE WHEN v_tot <> v_sum.total THEN ' (facturado ' || v_tot || ' vs liquidado ' || v_sum.total || ')' ELSE '' END);
  -- Completas: todas sus monedas ya tienen factura
  UPDATE liq.liquidacion l SET estado = 'FACTURADA', factura_id = v_id,
         factura_numero = (SELECT string_agg(f.numero, ' / ' ORDER BY f.moneda DESC, f.id) FROM liq.factura_liquidacion fl
                           JOIN liq.factura f ON f.id = fl.factura_id
                           WHERE fl.liquidacion_id = l.id AND f.tipo = 'FACTURA' AND f.estado <> 'ANULADA'),
         facturado_por = p_usuario, facturado_en = now()
  WHERE l.id = ANY (p_ids) AND cardinality(liq.monedas_pendientes(l.id)) = 0;

  -- En parte: quedan en revisión hasta que se emita la factura de la otra moneda
  PERFORM liq.ctx(p_usuario, 'FACTURACION', 'Facturada en parte con ' || v_num);
  UPDATE liq.liquidacion SET estado = 'EN_REVISION', revision_por = coalesce(revision_por, p_usuario), revision_en = coalesce(revision_en, now())
  WHERE id = ANY (p_ids) AND estado = 'EMITIDA';
  INSERT INTO liq.evento (liquidacion_id, factura_id, accion, de_estado, a_estado, usuario, perfil, comentario)
  SELECT l.id, v_id, 'FACTURA_PARCIAL', l.estado, l.estado, p_usuario, 'FACTURACION',
         'Factura ' || v_num || ' en ' || v_lbl || '; falta la factura en ' ||
         array_to_string(liq.monedas_pendientes(l.id), ' y ')
  FROM liq.liquidacion l WHERE l.id = ANY (p_ids) AND l.estado = 'EN_REVISION';
  RETURN v_id;
END $$;


--
-- Name: sa_corresponde(ops.servicio_adicional, dt.contenedor, date); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.sa_corresponde(s ops.servicio_adicional, c dt.contenedor, p_fecha date) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
  SELECT s.contenedor = c.contenedor
     AND coalesce(s.fecha_desde, s.fecha_recepcion) BETWEEN c.fecha_ingreso_balanza - 30 AND p_fecha + 60
     AND (s.bl IS NULL
          OR core.bl_base(s.bl) = core.bl_base(c.bk)
          OR core.bl_base(s.bl) = core.bl_base(c.bl_padre)
          OR left(core.norm(split_part(s.cliente, ' - ', 1)), 10) = left(core.norm(c.cliente), 10))
$$;


--
-- Name: sa_sin_dt(ops.servicio_adicional); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.sa_sin_dt(s ops.servicio_adicional) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
  SELECT NOT EXISTS (SELECT 1 FROM dt.contenedor c
                     WHERE c.contenedor = s.contenedor
                       AND liq.sa_corresponde(s, c, coalesce(c.fecha_salida_balanza, current_date)))
$$;


--
-- Name: siguiente_numero(text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.siguiente_numero(p_serie text) RETURNS text
    LANGUAGE sql STABLE
    AS $_$
  SELECT upper(p_serie) || '-' || lpad((coalesce(max(substring(numero FROM '-(\d+)$')::int), 0) + 1)::text, 8, '0')
  FROM liq.factura WHERE numero LIKE upper(p_serie) || '-%'
$_$;


--
-- Name: solicitante_set(text, integer, text, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.solicitante_set(p_bl text, p_parte_id integer, p_motivo text DEFAULT NULL::text, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF p_parte_id IS NULL THEN
    DELETE FROM liq.solicitante WHERE bl = upper(trim(p_bl));
  ELSE
    INSERT INTO liq.solicitante (bl, parte_id, motivo, registrado_por) VALUES (upper(trim(p_bl)), p_parte_id, p_motivo, p_usuario)
    ON CONFLICT (bl) DO UPDATE SET parte_id = EXCLUDED.parte_id, motivo = EXCLUDED.motivo,
      registrado_por = EXCLUDED.registrado_por, registrado_en = now();
  END IF;
END $$;


--
-- Name: soltar(bigint, text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.soltar(p_id bigint, p_usuario text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql
    AS $$
BEGIN
  PERFORM liq.ctx(p_usuario, 'FACTURACION', 'Devuelta a pendientes');
  UPDATE liq.liquidacion SET estado = 'EMITIDA', revision_por = NULL, revision_en = NULL WHERE id = p_id AND estado = 'EN_REVISION';
  IF NOT FOUND THEN RAISE EXCEPTION 'La liquidación no está en revisión'; END IF;
END $$;


--
-- Name: tg_evento(); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.tg_evento() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO liq.evento (liquidacion_id, accion, a_estado, usuario, perfil, comentario)
    VALUES (NEW.id, 'EMITIR', NEW.estado, NEW.emitido_por, coalesce(nullif(current_setting('app.perfil', true), ''), 'EJECUTIVO'),
            CASE WHEN NEW.version > 1 THEN 'Versión ' || NEW.version END);
  ELSIF NEW.estado IS DISTINCT FROM OLD.estado THEN
    INSERT INTO liq.evento (liquidacion_id, factura_id, accion, de_estado, a_estado, usuario, perfil, comentario)
    VALUES (NEW.id, NEW.factura_id,
            CASE NEW.estado WHEN 'EN_REVISION' THEN 'TOMAR' WHEN 'OBSERVADA' THEN 'OBSERVAR' WHEN 'FACTURADA' THEN 'FACTURAR'
                            WHEN 'REEMPLAZADA' THEN 'REEMPLAZAR' WHEN 'ANULADA' THEN 'ANULAR' WHEN 'EMITIDA' THEN 'DEVOLVER' END,
            OLD.estado, NEW.estado, nullif(current_setting('app.usuario', true), ''),
            nullif(current_setting('app.perfil', true), ''), nullif(current_setting('app.comentario', true), ''));
  END IF;
  RETURN NEW;
END $$;


--
-- Name: tomar(bigint[], text); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.tomar(p_ids bigint[], p_usuario text DEFAULT NULL::text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE n int;
BEGIN
  PERFORM liq.ctx(p_usuario, 'FACTURACION');
  UPDATE liq.liquidacion SET estado = 'EN_REVISION', revision_por = p_usuario, revision_en = now()
  WHERE id = ANY (p_ids) AND estado = 'EMITIDA';
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;


--
-- Name: totales(jsonb); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.totales(p_lineas jsonb) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT jsonb_build_object(
    'neto',  coalesce(sum((x->>'neto')::numeric), 0),
    'igv',   coalesce(sum((x->>'igv')::numeric), 0),
    'total', coalesce(sum((x->>'total')::numeric), 0))
  FROM jsonb_array_elements(p_lineas) x
  WHERE coalesce(x->>'moneda', 'USD') = 'USD'
$$;


--
-- Name: totales_por_moneda(jsonb); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.totales_por_moneda(p_lineas jsonb) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT coalesce(jsonb_object_agg(mon, jsonb_build_object('neto', neto, 'igv', igv, 'total', total)), '{}'::jsonb)
  FROM (SELECT coalesce(x->>'moneda', 'USD') mon, sum((x->>'neto')::numeric) neto, sum((x->>'igv')::numeric) igv,
               sum((x->>'total')::numeric) total
        FROM jsonb_array_elements(p_lineas) x GROUP BY 1) q
$$;


--
-- Name: totales_por_unidad(jsonb); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.totales_por_unidad(p_lineas jsonb) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT coalesce(jsonb_object_agg(un, t), '{}'::jsonb) FROM (
    SELECT x->>'unidad_negocio' un, sum((x->>'total')::numeric) t FROM jsonb_array_elements(p_lineas) x
    WHERE coalesce(x->>'moneda', 'USD') = 'USD' GROUP BY 1) q
$$;


--
-- Name: uso_area(date, date); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.uso_area(p_desde date DEFAULT NULL::date, p_hasta date DEFAULT NULL::date) RETURNS TABLE(servicio_id bigint, parte_id integer, parte text, tipo_acuerdo text, fecha date, fecha_hasta date, contenedor text, bl text, cliente_dt text, proveedor text, descripcion text, factura_puerto text, moneda text, monto numeric, liquidacion_id bigint, estado text)
    LANGUAGE sql STABLE
    AS $$
  WITH s AS MATERIALIZED (
    SELECT s.* FROM ops.servicio_adicional s
    JOIN tarifas.recupero_concepto rc ON rc.concepto = s.concepto AND rc.tratamiento = 'LIQUIDACION_APARTE'
    WHERE s.factura_proveedor IS NOT NULL AND s.factura_proveedor NOT LIKE 'ASUME%'
      AND coalesce(s.cliente, '') NOT LIKE 'ASUME%' AND coalesce(s.area, '') !~ '^(ASUME|SILE|VACIO)'
      AND liq.monto_origen(s) > 0
      AND (p_desde IS NULL OR coalesce(s.fecha_desde, s.fecha_recepcion) >= p_desde)
      AND (p_hasta IS NULL OR coalesce(s.fecha_desde, s.fecha_recepcion) <= p_hasta)),
  ck AS MATERIALIZED (               -- directa: cliente de la factura del puerto, por los 10 primeros caracteres
    SELECT DISTINCT ON (k) k, cl.id, cl.nombre_corto
    FROM core.cliente cl, unnest(cl.alias || cl.razon_social) x, LATERAL (SELECT left(core.norm(x), 10) k) kk
    WHERE k IS NOT NULL ORDER BY k, cl.id)
  SELECT s.id, coalesce(a.parte_id, cx.id), coalesce(pa.nombre_corto, cx.nombre_corto),
         CASE WHEN a.parte_id IS NOT NULL THEN a.tipo WHEN cx.id IS NOT NULL THEN 'DIRECTA' END,
         coalesce(s.fecha_desde, s.fecha_recepcion), s.fecha_hasta, s.contenedor, coalesce(c.bk, s.bl),
         coalesce(c.cliente, split_part(s.cliente, ' - ', 1)), s.proveedor, s.descripcion, s.factura_proveedor,
         liq.moneda_origen(s::ops.servicio_adicional), round(liq.monto_origen(s::ops.servicio_adicional), 2), it.liquidacion_id,
         CASE WHEN it.liquidacion_id IS NULL THEN 'PENDIENTE' ELSE 'LIQUIDADO' END
  FROM s
  LEFT JOIN LATERAL (SELECT d.* FROM dt.contenedor d
                     WHERE s.contenedor IS NOT NULL AND d.contenedor = s.contenedor
                       AND liq.sa_corresponde(s::ops.servicio_adicional, d, coalesce(d.fecha_salida_balanza, current_date))
                     ORDER BY d.fecha_ingreso_balanza DESC LIMIT 1) c ON true
  LEFT JOIN LATERAL (SELECT * FROM liq.acuerdo(c, coalesce(c.fecha_salida_balanza, s.fecha_desde, s.fecha_recepcion))) a ON c.contenedor IS NOT NULL
  LEFT JOIN core.cliente pa ON pa.id = a.parte_id
  LEFT JOIN ck cx ON c.contenedor IS NULL AND cx.k = left(core.norm(split_part(s.cliente, ' - ', 1)), 10)
  LEFT JOIN liq.uso_area_item it ON it.servicio_id = s.id
       AND EXISTS (SELECT 1 FROM liq.liquidacion l WHERE l.id = it.liquidacion_id AND l.estado NOT IN ('ANULADA','REEMPLAZADA'))
$$;


--
-- Name: uso_area_json(integer, date, date, jsonb); Type: FUNCTION; Schema: liq; Owner: -
--

CREATE FUNCTION liq.uso_area_json(p_parte_id integer, p_desde date, p_hasta date, p_excluir jsonb DEFAULT '[]'::jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
  v_cli    core.cliente;
  v_igv    numeric := (SELECT valor FROM core.parametro WHERE clave = 'IGV');
  v_lineas jsonb;
  v_alert  jsonb := '[]'::jsonb;
BEGIN
  SELECT * INTO v_cli FROM core.cliente WHERE id = p_parte_id;
  IF v_cli.id IS NULL THEN RAISE EXCEPTION 'Cliente % no existe', p_parte_id; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'item', n, 'rubro', NULL, 'servicio_id', servicio_id,
           'concepto', 'USO DE AREA OPERATIVA - ' || proveedor || ' · CNT ' || contenedor || ' · BL ' || coalesce(bl, '—')
                        || ' · ' || to_char(fecha, 'DD/MM') || coalesce('-' || to_char(fecha_hasta, 'DD/MM'), ''),
           'descripcion', descripcion, 'factura_puerto', factura_puerto, 'unidad_negocio', 'DT', 'origen', 'SERV_ADICIONAL',
           'moneda', moneda, 'tarifa', monto, 'cantidad', 1, 'unidad', 'EVENTO',
           'neto', monto, 'igv', round(monto * v_igv, 2), 'total', monto + round(monto * v_igv, 2)) ORDER BY n), '[]'::jsonb)
  INTO v_lineas
  FROM (SELECT u.*, row_number() OVER (ORDER BY u.fecha, u.contenedor, u.servicio_id) n
        FROM liq.uso_area(p_desde, p_hasta) u
        WHERE u.parte_id = p_parte_id AND u.estado = 'PENDIENTE'
          AND NOT coalesce(p_excluir, '[]'::jsonb) @> to_jsonb(u.servicio_id)) x;
  IF jsonb_array_length(v_lineas) = 0 THEN
    v_alert := v_alert || jsonb_build_object('nivel','alto','mensaje','No hay uso de área pendiente de este cliente en esas fechas');
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_lineas) x WHERE x->>'moneda' = 'PEN')
     AND EXISTS (SELECT 1 FROM jsonb_array_elements(v_lineas) x WHERE coalesce(x->>'moneda','USD') = 'USD') THEN
    v_alert := v_alert || jsonb_build_object('nivel','medio','mensaje',
      'Tiene uso de área en soles (DPW) y en dólares (APM): genera 2 prefacturas');
  END IF;
  IF v_cli.tipo = 'AGENCIA' THEN
    v_alert := v_alert || jsonb_build_object('nivel','info','mensaje',
      'Acuerdo con la agencia ' || v_cli.nombre_corto || ': se factura a la agencia (por confirmar con comercial)');
  END IF;
  RETURN jsonb_build_object(
    'version_formato', 1,
    'tipo', 'USO_AREA',
    'emisor', jsonb_build_object('empresa', 'DEPOSITO TEMPORAL DEMO S.A.C.', 'sede', 'DT CALLAO'),
    'cliente', jsonb_build_object('ruc', v_cli.ruc, 'razon_social', v_cli.razon_social),
    'acuerdo', jsonb_build_object('tipo', v_cli.tipo, 'nombre', v_cli.nombre_corto),
    'servicio', jsonb_build_object(
        'bl', 'USO AREA ' || upper(v_cli.nombre_corto) || ' ' || to_char(p_desde, 'YYYYMMDD') || '-' || to_char(p_hasta, 'YYYYMMDD'),
        'contenedor', 'USO DE AREA',
        'descripcion', 'Uso de área operativa del puerto (refacturación de facturas del puerto)',
        'desde', p_desde, 'hasta', p_hasta, 'fecha_retiro', p_hasta,
        'facturas_puerto', (SELECT count(DISTINCT x->>'factura_puerto') FROM jsonb_array_elements(v_lineas) x),
        'contenedores', (SELECT count(DISTINCT split_part(split_part(x->>'concepto', 'CNT ', 2), ' ', 1)) FROM jsonb_array_elements(v_lineas) x)),
    'moneda', 'USD',
    'monedas', liq.monedas(v_lineas),
    'igv_tasa', v_igv,
    'lineas', v_lineas,
    'totales', liq.totales(v_lineas),
    'totales_por_moneda', liq.totales_por_moneda(v_lineas),
    'totales_por_unidad', liq.totales_por_unidad(v_lineas),
    'alertas', v_alert);
END $$;


--
-- Name: fuente_a_dt(jsonb); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.fuente_a_dt(d jsonb) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  WITH x AS (SELECT core.norm(d->>'clase_cnt') clase, core.norm(d->>'tipo_mercaderia') merc, core.norm(d->>'operador_portuario') op)
  SELECT jsonb_strip_nulls(jsonb_build_object(
    'tipo_servicio', CASE WHEN core.norm(d->>'tipo') LIKE 'EXPO%' THEN 'EXPO' ELSE 'IMPO' END,
    'bk', nullif(upper(regexp_replace(coalesce(d->>'bl/booking', ''), '\s', '', 'g')), ''),
    'bl_padre', core.norm(d->>'bl_padre'),
    'orden_servicio', core.digitos(d->>'orden_servicio'),
    'nave', core.norm(d->>'nombre_nave'),
    'contenedor', upper(regexp_replace(coalesce(d->>'contenedor', ''), '\s', '', 'g')),
    'clase_cnt', CASE WHEN x.clase IN ('RE','RF') THEN 'RH' ELSE x.clase END,
    'tamano_cnt', core.digitos(d->>'tamano_cnt'),
    'condicion_cnt', coalesce(core.norm(d->>'condicion_cnt'), 'FCL'),
    -- tipo de carga a partir de tipo_mercaderia: peligrosa → IMO; refrigerado (o RH sin dato) → REFRIGERADA; resto → DRY
    'tipo_carga', CASE WHEN x.merc ~ 'PELIGROS' THEN 'IMO'
                       WHEN x.merc LIKE 'REFRIGERAD%' OR (x.merc IS NULL AND x.clase IN ('RH','RE','RF')) THEN 'REFRIGERADA'
                       ELSE 'DRY' END,
    'tipo_mercaderia', x.merc,
    'iqbf', coalesce(x.merc LIKE '%IQBF%', false),
    -- reefer conectado: contenedor RH con carga refrigerada (un RH con carga general viaja apagado)
    'conexion', (coalesce(x.clase IN ('RH','RE','RF'), false) AND coalesce(x.merc, 'REFRIGERADO') LIKE 'REFRIGERAD%'),
    'fecha_ingreso_balanza', core.to_fecha(d->>'fecha_ingreso_balanza'),
    'hora_ingreso_balanza', coalesce(core.to_hora(d->>'hora_ingreso_balanza'), '00:00'::time),
    'fecha_salida_balanza', core.to_fecha(d->>'fecha_salida_balanza'),
    'hora_salida_balanza', core.to_hora(d->>'hora_salida_balanza'),
    'cliente', core.norm(d->>'consignatario'),
    'ruc_cliente', core.digitos(d->>'ruc_consignatario'),
    'mercaderia', core.norm(d->>'mercaderia'),
    'operador_portuario', CASE WHEN x.op LIKE 'DP%WORLD%' OR x.op IN ('DPW','DPWC') THEN 'DPW'
                               WHEN x.op LIKE 'APM%' THEN 'APM' ELSE x.op END,
    'linea_maritima', core.norm(d->>'linea_naviera'),
    'agencia_aduana', core.norm(d->>'agencia_aduana'),
    'puerto_origen', core.norm(d->>'puerto_origen'),
    'puerto_destino', core.norm(d->>'puerto_destino'),
    'sede', core.norm(d->>'sede'),
    'ejecutivo_atc', core.norm(d->>'ejecutivo_atc'),
    'unidad_operacion', core.norm(d->>'ejecutivo_operacion'),
    'tipo_carga_origen', core.norm(d->>'tipo_carga'),
    'fuente', 'DATA_DT'))
  FROM x
$$;


--
-- Name: clave(text); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.clave(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT regexp_replace(upper(translate(coalesce(p, ''), 'ÁÉÍÓÚÜÑáéíóúüñ', 'AEIOUUNAEIOUUN')), '[^A-Z0-9]', '', 'g')
$$;


--
-- Name: depurar(integer); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.depurar(p_dias integer DEFAULT 7) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE n1 int; n2 int;
BEGIN
  DELETE FROM ops.importacion_fila f USING ops.importacion i
  WHERE i.id = f.importacion_id AND i.creado_en < now() - make_interval(days => p_dias)
    AND (EXISTS (SELECT 1 FROM ops.movilizacion m WHERE m.importacion_id = i.id)
      OR EXISTS (SELECT 1 FROM ops.servicio_adicional s WHERE s.importacion_id = i.id)
      OR i.procesadas > 0);
  GET DIAGNOSTICS n1 = ROW_COUNT;
  DELETE FROM core.intento_acceso WHERE en < now() - interval '1 day';
  GET DIAGNOSTICS n2 = ROW_COUNT;
  RETURN jsonb_build_object('filas_crudas', n1, 'intentos_acceso', n2);
END $$;


--
-- Name: movilizacion; Type: TABLE; Schema: ops; Owner: -
--

CREATE TABLE ops.movilizacion (
    id bigint NOT NULL,
    importacion_id integer,
    fila integer,
    fecha date NOT NULL,
    regimen text,
    agencia text,
    tipo_raw text,
    tamano smallint,
    contenedor text NOT NULL,
    contenedor_valido boolean NOT NULL,
    operacion text,
    aforo boolean DEFAULT false NOT NULL,
    senasa boolean DEFAULT false NOT NULL,
    bl text,
    orden_trabajo text,
    cliente text,
    cuadrilla boolean DEFAULT false NOT NULL,
    montacarga boolean DEFAULT false NOT NULL,
    montacarga_5tm boolean DEFAULT false NOT NULL,
    antecamara boolean DEFAULT false NOT NULL,
    manipuleo boolean DEFAULT false NOT NULL,
    observaciones text,
    ejecutivo text
);


--
-- Name: es_movilizacion(ops.movilizacion); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.es_movilizacion(m ops.movilizacion) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT m.manipuleo OR (m.operacion IS NOT NULL AND m.operacion !~ '^TRASEG')
$$;


--
-- Name: excel_a_dt(jsonb); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.excel_a_dt(d jsonb) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT jsonb_build_object('hora_ingreso_balanza', '00:00', 'condicion_cnt', 'FCL', 'tipo_servicio', 'IMPO')
         || jsonb_strip_nulls(d)
         || jsonb_strip_nulls(jsonb_build_object(
              'tipo_servicio', upper(d->>'tipo_servicio'),
              'fecha_ingreso_balanza', core.to_fecha(d->>'fecha_ingreso_balanza'),
              'contenedor', upper(regexp_replace(coalesce(d->>'contenedor', ''), '\s', '', 'g')),
              'bk', nullif(upper(trim(coalesce(d->>'bk', ''))), ''),
              'conexion', CASE WHEN d ? 'conexion' AND d->>'conexion' IS NOT NULL
                               THEN lower(d->>'conexion') IN ('true','t','1','si','sí','verdadero') END,
              'tipo_carga', upper(d->>'tipo_carga'), 'clase_cnt', upper(d->>'clase_cnt'),
              'operador_portuario', upper(d->>'operador_portuario'),
              'ruc_cliente', core.digitos(d->>'ruc_cliente'),
              'fuente', 'EXCEL'))
$$;


--
-- Name: procesar_dt(integer, integer, integer, boolean); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.procesar_dt(p_importacion integer, p_desde integer DEFAULT NULL::integer, p_hasta integer DEFAULT NULL::integer, p_cerrar boolean DEFAULT true) RETURNS TABLE(aceptadas integer, rechazadas integer)
    LANGUAGE plpgsql
    AS $_$
DECLARE v_ok int := 0; v_bad int := 0; v_dup int := 0; v_det jsonb; v_res jsonb; v_err jsonb := '[]'; r record; v_tot int;
BEGIN
  CREATE TEMP TABLE _d ON COMMIT DROP AS
  SELECT f.fila, CASE WHEN k.d ? 'bl/booking' THEN ops.fuente_a_dt(k.d) ELSE ops.excel_a_dt(k.d) END AS m,
         NULL::text AS motivo, NULL::text[] AS faltan
  FROM ops.importacion_fila f
  CROSS JOIN LATERAL (SELECT jsonb_object_agg(lower(regexp_replace(trim(e.k), '\s+', '_', 'g')), nullif(trim(e.v), '')) d
                      FROM jsonb_each_text(f.datos) e(k, v) WHERE trim(e.k) <> '') k
  WHERE f.importacion_id = p_importacion
    AND (p_desde IS NULL OR f.fila >= p_desde) AND (p_hasta IS NULL OR f.fila <= p_hasta);
  SELECT count(*) INTO v_tot FROM _d;

  UPDATE _d SET motivo = CASE
      WHEN coalesce(m->>'contenedor', '') !~ '^[A-Z]{4}\d{7}$' THEN 'No es un número de contenedor: ' || coalesce(nullif(m->>'contenedor', ''), 'vacío')
      WHEN m->>'tipo_carga_origen' LIKE 'EMBARQUE%' THEN 'Embarque o descarga directa: no ingresa al depósito'
      WHEN coalesce(m->>'sede', 'CALLAO') <> 'CALLAO' THEN 'Sede ' || (m->>'sede') || ': fuera del DT Callao'
      WHEN m->>'operador_portuario' IS NOT NULL AND m->>'operador_portuario' NOT IN ('APM','DPW','CHANCAY')
        THEN 'Terminal ' || (m->>'operador_portuario') || ': el cotizador cubre APM, DPW y Chancay'
      WHEN m->>'bk' IS NULL THEN 'Sin BL / booking'
    END;

  -- Lo que ya se completó a mano (clase IMO, isotype, temperatura) no se pierde al recargar
  UPDATE _d SET m = jsonb_strip_nulls(jsonb_build_object(
           'clase_imo', CASE WHEN _d.m->>'tipo_carga' = 'IMO' THEN c.clase_imo END, 'isotype', c.isotype,
           'temperatura', CASE WHEN (_d.m->>'conexion')::boolean THEN c.temperatura END)) || m
  FROM dt.contenedor c
  WHERE _d.motivo IS NULL AND c.bk = _d.m->>'bk' AND c.contenedor = _d.m->>'contenedor' AND c.tipo_servicio = _d.m->>'tipo_servicio'
    AND (NOT _d.m ? 'clase_imo' OR NOT _d.m ? 'isotype');
  UPDATE _d SET m = m - 'clase_imo' WHERE m ? 'clase_imo' AND NOT EXISTS (SELECT 1 FROM tarifas.imo_clase i WHERE i.clase = m->>'clase_imo');
  UPDATE _d SET m = m - 'isotype' WHERE m ? 'isotype' AND NOT EXISTS (SELECT 1 FROM dt.isotype_catalogo i WHERE i.isotype = m->>'isotype');
  UPDATE _d SET faltan = dt.campos_faltantes(m) WHERE motivo IS NULL;

  CREATE TEMP TABLE _ok ON COMMIT DROP AS
  SELECT DISTINCT ON (m->>'tipo_servicio', m->>'bk', m->>'contenedor') fila, m FROM _d
  WHERE motivo IS NULL AND cardinality(faltan) = 0
  ORDER BY m->>'tipo_servicio', m->>'bk', m->>'contenedor', (m->>'fecha_ingreso_balanza') DESC, fila DESC;
  SELECT count(*) FILTER (WHERE motivo IS NULL AND cardinality(faltan) = 0) - (SELECT count(*) FROM _ok) INTO v_dup FROM _d;

  BEGIN
    INSERT INTO dt.contenedor AS c
    SELECT x.* FROM _ok, LATERAL jsonb_populate_record(NULL::dt.contenedor, _ok.m || jsonb_build_object('actualizado_en', now())) x
    ON CONFLICT (tipo_servicio, bk, contenedor) DO UPDATE SET
      orden_servicio = coalesce(EXCLUDED.orden_servicio, c.orden_servicio), linea_maritima = coalesce(EXCLUDED.linea_maritima, c.linea_maritima),
      nave = coalesce(EXCLUDED.nave, c.nave), agencia_aduana = coalesce(EXCLUDED.agencia_aduana, c.agencia_aduana),
      ruc_agencia_aduana = coalesce(EXCLUDED.ruc_agencia_aduana, c.ruc_agencia_aduana), cod_agencia = coalesce(EXCLUDED.cod_agencia, c.cod_agencia),
      puerto_destino = coalesce(EXCLUDED.puerto_destino, c.puerto_destino), puerto_origen = coalesce(EXCLUDED.puerto_origen, c.puerto_origen),
      sede = coalesce(EXCLUDED.sede, c.sede), clase_cnt = EXCLUDED.clase_cnt, tamano_cnt = EXCLUDED.tamano_cnt,
      isotype = coalesce(EXCLUDED.isotype, c.isotype), condicion_cnt = EXCLUDED.condicion_cnt, tipo_carga = EXCLUDED.tipo_carga,
      clase_imo = CASE WHEN EXCLUDED.tipo_carga = 'IMO' THEN coalesce(EXCLUDED.clase_imo, c.clase_imo) END, fecha_ingreso_balanza = EXCLUDED.fecha_ingreso_balanza,
      hora_ingreso_balanza = EXCLUDED.hora_ingreso_balanza, cliente = EXCLUDED.cliente, ruc_cliente = coalesce(EXCLUDED.ruc_cliente, c.ruc_cliente),
      mercaderia = coalesce(EXCLUDED.mercaderia, c.mercaderia), operador_portuario = EXCLUDED.operador_portuario,
      conexion = EXCLUDED.conexion, temperatura = CASE WHEN EXCLUDED.conexion THEN coalesce(EXCLUDED.temperatura, c.temperatura) END,
      tipo_inspeccion = coalesce(EXCLUDED.tipo_inspeccion, c.tipo_inspeccion),
      fecha_salida_balanza = coalesce(EXCLUDED.fecha_salida_balanza, c.fecha_salida_balanza),
      hora_salida_balanza = coalesce(EXCLUDED.hora_salida_balanza, c.hora_salida_balanza),
      bl_padre = coalesce(EXCLUDED.bl_padre, c.bl_padre), tipo_mercaderia = coalesce(EXCLUDED.tipo_mercaderia, c.tipo_mercaderia),
      ejecutivo_atc = coalesce(EXCLUDED.ejecutivo_atc, c.ejecutivo_atc), unidad_operacion = coalesce(EXCLUDED.unidad_operacion, c.unidad_operacion),
      iqbf = EXCLUDED.iqbf, fuente = EXCLUDED.fuente, actualizado_en = now();
    GET DIAGNOSTICS v_ok = ROW_COUNT;
  EXCEPTION WHEN others THEN
    -- Si algo no encaja en bloque, se carga fila por fila para identificar cuál falla
    v_ok := 0;
    FOR r IN SELECT * FROM _ok ORDER BY fila LOOP
      BEGIN
        INSERT INTO dt.contenedor AS c
        SELECT x.* FROM jsonb_populate_record(NULL::dt.contenedor, r.m || jsonb_build_object('actualizado_en', now())) x
        ON CONFLICT (tipo_servicio, bk, contenedor) DO UPDATE SET
          clase_cnt = EXCLUDED.clase_cnt, tamano_cnt = EXCLUDED.tamano_cnt, tipo_carga = EXCLUDED.tipo_carga,
          fecha_ingreso_balanza = EXCLUDED.fecha_ingreso_balanza, hora_ingreso_balanza = EXCLUDED.hora_ingreso_balanza,
          cliente = EXCLUDED.cliente, ruc_cliente = coalesce(EXCLUDED.ruc_cliente, c.ruc_cliente),
          operador_portuario = EXCLUDED.operador_portuario, conexion = EXCLUDED.conexion,
          temperatura = CASE WHEN EXCLUDED.conexion THEN c.temperatura END,
          clase_imo = CASE WHEN EXCLUDED.tipo_carga = 'IMO' THEN coalesce(EXCLUDED.clase_imo, c.clase_imo) END,
          fecha_salida_balanza = coalesce(EXCLUDED.fecha_salida_balanza, c.fecha_salida_balanza), iqbf = EXCLUDED.iqbf, fuente = EXCLUDED.fuente, actualizado_en = now();
        v_ok := v_ok + 1;
      EXCEPTION WHEN others THEN
        UPDATE _d SET motivo = (r.m->>'contenedor') || ': ' || SQLERRM WHERE fila = r.fila;
      END;
    END LOOP;
  END;

  -- Lo que no se cotiza todavía (Paita, Chancay, embarque directo, sin número válido) se guarda en stand by
  INSERT INTO dt.contenedor_standby (tipo_servicio, bk, contenedor, motivo, cliente, ruc_cliente, sede, operador_portuario,
                                     fecha_ingreso_balanza, fecha_salida_balanza, datos)
  SELECT DISTINCT ON (k_ts, k_bk, k_cnt) k_ts, k_bk, k_cnt, motivo, m->>'cliente', core.digitos(m->>'ruc_cliente')::bigint,
         m->>'sede', m->>'operador_portuario', (m->>'fecha_ingreso_balanza')::date, (m->>'fecha_salida_balanza')::date, m
  FROM (SELECT _d.*, coalesce(m->>'tipo_servicio', 'IMPO') k_ts, coalesce(m->>'bk', '(sin BL)') k_bk,
               coalesce(nullif(m->>'contenedor', ''), '(fila ' || fila || ')') k_cnt FROM _d WHERE motivo IS NOT NULL) s
  ORDER BY k_ts, k_bk, k_cnt, fila DESC
  ON CONFLICT (tipo_servicio, bk, contenedor) DO UPDATE SET motivo = EXCLUDED.motivo, cliente = EXCLUDED.cliente,
    ruc_cliente = EXCLUDED.ruc_cliente, sede = EXCLUDED.sede, operador_portuario = EXCLUDED.operador_portuario,
    fecha_ingreso_balanza = EXCLUDED.fecha_ingreso_balanza, fecha_salida_balanza = EXCLUDED.fecha_salida_balanza,
    datos = EXCLUDED.datos, actualizado_en = now();
  DELETE FROM dt.contenedor_standby s USING dt.contenedor c WHERE s.contenedor = c.contenedor AND s.bk = c.bk AND s.tipo_servicio = c.tipo_servicio;

  INSERT INTO dt.contenedor_pendiente (tipo_servicio, bk, contenedor, cliente, faltan, datos)
  SELECT DISTINCT ON (m->>'tipo_servicio', m->>'bk', m->>'contenedor')
         m->>'tipo_servicio', m->>'bk', m->>'contenedor', m->>'cliente', faltan, m
  FROM _d
  WHERE motivo IS NULL AND cardinality(faltan) > 0
    AND NOT EXISTS (SELECT 1 FROM dt.contenedor c WHERE c.contenedor = _d.m->>'contenedor' AND c.bk = _d.m->>'bk')
  ORDER BY m->>'tipo_servicio', m->>'bk', m->>'contenedor', fila DESC
  ON CONFLICT (tipo_servicio, bk, contenedor) DO UPDATE SET cliente = EXCLUDED.cliente, faltan = EXCLUDED.faltan,
    datos = EXCLUDED.datos, actualizado_en = now();
  DELETE FROM dt.contenedor_pendiente p USING dt.contenedor c WHERE p.contenedor = c.contenedor AND p.bk = c.bk;

  -- Lo que no entró se registra (para el resumen al cerrar) y las filas crudas procesadas se borran
  INSERT INTO ops.importacion_problema (importacion_id, fila, contenedor, motivo)
  SELECT p_importacion, fila, m->>'contenedor', coalesce(motivo, '#' || array_to_string(faltan, ', '))
  FROM _d WHERE motivo IS NOT NULL OR cardinality(faltan) > 0
  ON CONFLICT (importacion_id, fila) DO UPDATE SET motivo = EXCLUDED.motivo;
  SELECT count(*) INTO v_bad FROM _d WHERE motivo IS NOT NULL OR cardinality(faltan) > 0;
  UPDATE ops.importacion SET repetidas = repetidas + v_dup, procesadas = procesadas + v_tot WHERE id = p_importacion;
  DELETE FROM ops.importacion_fila f WHERE f.importacion_id = p_importacion
    AND (p_desde IS NULL OR f.fila >= p_desde) AND (p_hasta IS NULL OR f.fila <= p_hasta);
  IF NOT p_cerrar THEN
    RETURN QUERY SELECT v_tot - v_bad, v_bad;
    RETURN;
  END IF;

  -- Cierre: resumen de toda la carga
  SELECT i.procesadas, i.repetidas INTO v_tot, v_dup FROM ops.importacion i WHERE i.id = p_importacion;
  SELECT count(*) INTO v_bad FROM ops.importacion_problema p WHERE p.importacion_id = p_importacion;
  SELECT coalesce(jsonb_agg(jsonb_build_object('fila', 'Resumen', 'motivo', n || ' fila(s): ' || mot) ORDER BY n DESC), '[]'::jsonb) INTO v_res
  FROM (SELECT CASE WHEN p.motivo LIKE 'No es un número%' THEN 'en stand by, sin número de contenedor válido'
                    WHEN p.motivo LIKE '#%' THEN 'quedan en pendientes, falta ' || substr(p.motivo, 2)
                    ELSE 'en stand by, ' || p.motivo END mot, count(*) n
        FROM ops.importacion_problema p WHERE p.importacion_id = p_importacion GROUP BY 1) g;
  IF v_dup > 0 THEN
    v_res := jsonb_build_array(jsonb_build_object('fila', 'Resumen', 'motivo',
               v_dup || ' fila(s) repetidas del mismo BL y contenedor: se tomó la más reciente')) || v_res;
  END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('fila', x.fila, 'motivo', x.mot) ORDER BY x.fila), '[]'::jsonb) INTO v_det
  FROM (SELECT p.fila, CASE WHEN p.motivo LIKE '#%' THEN p.contenedor || ': falta ' || substr(p.motivo, 2) ELSE p.motivo END mot
        FROM ops.importacion_problema p WHERE p.importacion_id = p_importacion ORDER BY p.fila LIMIT 400) x;
  UPDATE ops.importacion SET aceptadas = v_tot - v_bad, rechazadas = v_bad, detalle = v_res || v_det WHERE id = p_importacion;
  RETURN QUERY SELECT v_tot - v_bad, v_bad;
END $_$;


--
-- Name: procesar_movilizaciones(integer); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.procesar_movilizaciones(p_importacion integer) RETURNS TABLE(aceptadas integer, rechazadas integer)
    LANGUAGE plpgsql
    AS $_$
DECLARE v_ok int; v_bad int; v_det jsonb;
BEGIN
  CREATE TEMP TABLE _m ON COMMIT DROP AS
  SELECT f.fila,
         core.to_fecha(f.datos->>'FECHA')                         AS fecha,
         core.norm(f.datos->>'REGIMEN')                           AS regimen,
         core.norm(coalesce(f.datos->>'tien', f.datos->>'AGENCIA')) AS agencia,
         core.norm(f.datos->>'TIPO')                              AS tipo_raw,
         upper(regexp_replace(coalesce(f.datos->>'CTN',''), '[\s.,/-]', '', 'g')) AS contenedor,
         core.norm(f.datos->>'OPERACION')                         AS operacion,
         core.norm(f.datos->>'BL/BK')                             AS bl,
         core.norm(f.datos->>'ORDEN DE TRABAJO')                  AS orden_trabajo,
         core.norm(f.datos->>'CLIENTE')                           AS cliente,
         core.norm(f.datos->>'MONTACARGA')                        AS col_montacarga,
         core.norm(f.datos->>'MONTACARGA 5TM')                    AS col_montacarga5,
         core.norm(f.datos->>'CUADRILLA')                         AS col_cuadrilla,
         core.norm(f.datos->>'ANTECAMARA')                        AS col_antecamara,
         core.norm(f.datos->>'OBSERVACIONES')                     AS observaciones,
         core.norm(f.datos->>'EJECUTIVO')                         AS ejecutivo
  FROM ops.importacion_fila f
  WHERE f.importacion_id = p_importacion;

  SELECT coalesce(jsonb_agg(jsonb_build_object('fila', fila, 'motivo',
           CASE WHEN fecha IS NULL THEN 'Fecha no reconocida'
                ELSE 'No es un número de contenedor (' || coalesce(contenedor,'vacío') || ')' END)
           ORDER BY fila) FILTER (WHERE fila IS NOT NULL), '[]'::jsonb)
  INTO v_det
  FROM (SELECT * FROM _m WHERE fecha IS NULL OR contenedor !~ '^[A-Z]{4}\d{7}$' LIMIT 2000) x;

  DELETE FROM ops.movilizacion;

  INSERT INTO ops.movilizacion (importacion_id, fila, fecha, regimen, agencia, tipo_raw, tamano, contenedor,
         contenedor_valido, operacion, aforo, senasa, bl, orden_trabajo, cliente, cuadrilla, montacarga,
         montacarga_5tm, antecamara, manipuleo, observaciones, ejecutivo)
  SELECT p_importacion, fila, fecha, regimen, agencia, tipo_raw,
         nullif(substring(tipo_raw from '(20|40|45)'), '')::smallint,
         contenedor, core.iso6346_valido(contenedor), operacion,
         coalesce(operacion LIKE '%AFORO%', false),
         coalesce(operacion LIKE '%SENASA%', false),
         bl, orden_trabajo, cliente,
         col_cuadrilla IS NOT NULL OR coalesce(observaciones LIKE '%CUADRILLA%', false),
         col_montacarga IS NOT NULL OR coalesce(observaciones LIKE '%MONTACARGA%', false),
         col_montacarga5 IS NOT NULL,
         col_antecamara IS NOT NULL,
         coalesce(observaciones ~ '(MANIPULEO|MANIP\.|POSIC)', false),
         observaciones, ejecutivo
  FROM _m
  WHERE fecha IS NOT NULL AND contenedor ~ '^[A-Z]{4}\d{7}$';
  GET DIAGNOSTICS v_ok = ROW_COUNT;

  SELECT count(*) - v_ok INTO v_bad FROM _m;
  UPDATE ops.importacion SET aceptadas = v_ok, rechazadas = v_bad, detalle = v_det WHERE id = p_importacion;
  RETURN QUERY SELECT v_ok, v_bad;
END $_$;


--
-- Name: procesar_programacion(integer, integer); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.procesar_programacion(p_importacion integer, p_cliente integer) RETURNS TABLE(aceptadas integer, rechazadas integer)
    LANGUAGE plpgsql
    AS $_$
DECLARE v_ok int; v_bad int; v_det jsonb;
BEGIN
  CREATE TEMP TABLE _p ON COMMIT DROP AS
  SELECT f.fila, f.datos d,
         CASE WHEN (f.datos->>'SEM') ~ '^\d+$' THEN (f.datos->>'SEM')::int END AS semana,
         upper(regexp_replace(coalesce(f.datos->>'CONTAINER', f.datos->>'CONTENEDOR', ''), '\s', '', 'g')) AS contenedor
  FROM ops.importacion_fila f WHERE f.importacion_id = p_importacion;

  SELECT coalesce(jsonb_agg(jsonb_build_object('fila', fila, 'motivo',
           'No es un contenedor (' || coalesce(nullif(contenedor,''),'vacío') || '), p. ej. carga suelta o inmovilizada') ORDER BY fila), '[]'::jsonb)
  INTO v_det FROM (SELECT * FROM _p WHERE contenedor !~ '^[A-Z]{4}\d{7}$' LIMIT 500) x;

  DELETE FROM ops.programacion WHERE cliente_id = p_cliente;

  INSERT INTO ops.programacion (importacion_id, fila, cliente_id, semana, agencia, regimen, bl, contenedor, ap_reference,
         shipment, fecha_retiro, fecha_devolucion, dam, almacen, cita, aforo, linea, depot, observaciones)
  SELECT p_importacion, fila, p_cliente, semana, core.norm(d->>'AGENCIA'), core.norm(d->>'REG'), core.norm(d->>'BL'),
         contenedor, core.norm(d->>'AP REFERENCE'), core.norm(d->>'SHIPMENT'),
         core.to_fecha_semana(d->>'RETIRO', semana), core.to_fecha_semana(d->>'DEVOLUCIÓN VACÍO', semana),
         core.norm(d->>'DAM'), core.norm(coalesce(d->>'Columna1', d->>'ALMACEN')), core.norm(d->>'CITA'),
         core.norm(d->>'AFORO'), core.norm(d->>'LINEA'), core.norm(d->>'DEPOT'), core.norm(d->>'OBSERVACIONES')
  FROM _p WHERE contenedor ~ '^[A-Z]{4}\d{7}$';
  GET DIAGNOSTICS v_ok = ROW_COUNT;

  SELECT count(*) - v_ok INTO v_bad FROM _p;
  UPDATE ops.importacion SET aceptadas = v_ok, rechazadas = v_bad, detalle = v_det WHERE id = p_importacion;
  RETURN QUERY SELECT v_ok, v_bad;
END $_$;


--
-- Name: procesar_servicios_adicionales(integer); Type: FUNCTION; Schema: ops; Owner: -
--

CREATE FUNCTION ops.procesar_servicios_adicionales(p_importacion integer) RETURNS TABLE(aceptadas integer, rechazadas integer)
    LANGUAGE plpgsql
    AS $_$
DECLARE v_ok int; v_bad int; v_det jsonb; v_con int; v_cnt int; v_cols text;
BEGIN
  CREATE TEMP TABLE _s ON COMMIT DROP AS
  SELECT f.fila, n,
         upper(regexp_replace(coalesce(n->>'CONTENEDOR', n->>'CTN', n->>'CONTAINER', n->>'NROCONTENEDOR',
               n->>'NCONTENEDOR', n->>'NUMEROCONTENEDOR', n->>'NRODECONTENEDOR', n->>'NDECONTENEDOR', ''), '\s', '', 'g')) AS contenedor,
         core.norm(n->>'CONCEPTO') AS concepto
  FROM ops.importacion_fila f,
       LATERAL (SELECT jsonb_object_agg(ops.clave(k), v) AS n FROM jsonb_each_text(f.datos) e(k, v)) x
  WHERE f.importacion_id = p_importacion;

  SELECT count(*) FILTER (WHERE concepto IS NOT NULL),
         count(*) FILTER (WHERE concepto IS NOT NULL AND contenedor ~ '^[A-Z]{4}\d{7}$')
  INTO v_cnt, v_con FROM _s;

  -- Sin contenedores no se puede atribuir el cobro del puerto: se detiene sin tocar la data vigente
  IF v_cnt > 0 AND v_con = 0 THEN
    SELECT string_agg(k, ', ' ORDER BY k) INTO v_cols
    FROM (SELECT DISTINCT jsonb_object_keys(datos) k FROM ops.importacion_fila WHERE importacion_id = p_importacion) c;
    RAISE EXCEPTION 'El archivo no trae el número de contenedor (columna "Contenedor"). No se reemplazó la data vigente. Columnas recibidas: %', v_cols;
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object('fila', fila, 'motivo', 'Sin concepto') ORDER BY fila), '[]'::jsonb)
  INTO v_det FROM (SELECT fila FROM _s WHERE concepto IS NULL LIMIT 500) x;

  DELETE FROM ops.servicio_adicional;

  INSERT INTO ops.servicio_adicional (importacion_id, fila, gkey, contenedor, fecha_desde, fecha_hasta, fecha_recepcion,
         concepto, descripcion, cantidad, tarifa, monto, moneda, monto_usd, proveedor, regimen, bl, bl_master,
         factura_proveedor, cliente, cliente_facturar, ejecutivo, status_ops, area)
  SELECT p_importacion, fila, n->>'GKEY',
         CASE WHEN contenedor ~ '^[A-Z]{4}\d{7}$' THEN contenedor END,
         core.to_fecha(n->>'FECHADESDE'), core.to_fecha(n->>'FECHAHASTA'), core.to_fecha(n->>'FECHARECEPCION'),
         concepto, n->>'DESCRIPCION',
         core.to_num(n->>'CANTIDADDIAS'), core.to_num(n->>'TARIFA'), core.to_num(n->>'ITMONTO'),
         core.norm(n->>'MONEDA'),
         coalesce(core.to_num(n->>'MONTOUSD'), CASE WHEN core.norm(n->>'MONEDA') = 'USD' THEN core.to_num(n->>'ITMONTO') END),
         core.norm(n->>'PROVEEDOR'), core.norm(n->>'REGIMEN'),
         core.norm(coalesce(n->>'BOOKINGBL', n->>'BLBK', n->>'BL')), core.norm(n->>'BLMASTER'), core.norm(n->>'FACTURAPROVEEDOR'),
         core.norm(n->>'CLIENTE'), core.norm(n->>'CLIENTEFACTURAR'), core.norm(n->>'EJECUTIVO'),
         core.norm(n->>'STATUSOPS'), core.norm(n->>'AREA')
  FROM _s
  WHERE concepto IS NOT NULL;
  GET DIAGNOSTICS v_ok = ROW_COUNT;

  SELECT count(*) - v_ok INTO v_bad FROM _s;
  UPDATE ops.importacion SET aceptadas = v_ok, rechazadas = v_bad, detalle = v_det WHERE id = p_importacion;
  RETURN QUERY SELECT v_ok, v_bad;
END $_$;


--
-- Name: aplica_mercaderia(tarifas.tarifario, text); Type: FUNCTION; Schema: tarifas; Owner: -
--

CREATE FUNCTION tarifas.aplica_mercaderia(p_tar tarifas.tarifario, p_mercaderia text) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT p_tar.mercaderia IS NULL
      OR EXISTS (SELECT 1 FROM unnest(p_tar.mercaderia) m WHERE core.norm(coalesce(p_mercaderia, '')) LIKE '%' || core.norm(m) || '%')
$$;


--
-- Name: cargar_ficha(jsonb, text, text); Type: FUNCTION; Schema: tarifas; Owner: -
--

CREATE FUNCTION tarifas.cargar_ficha(p jsonb, p_usuario text DEFAULT NULL::text, p_archivo text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE
  a       jsonb := p->'acuerdo';
  v_ruc   bigint := nullif(a->>'ruc', '')::bigint;
  v_tipo  text := upper(coalesce(a->>'tipo_parte', 'CLIENTE'));
  v_razon text := trim(a->>'razon_social');
  v_corto text := coalesce(nullif(trim(a->>'nombre_corto'), ''), trim(a->>'razon_social'));
  v_op    text := upper(a->>'operacion');
  v_desde date := (a->>'vigente_desde')::date;
  v_hasta date := nullif(a->>'vigente_hasta', '')::date;
  v_cod   text := upper(nullif(trim(a->>'codigo'), ''));
  v_alias text[];
  v_cli   core.cliente;
  v_nuevo boolean := false;
  v_tar   int;
  v_prev  tarifas.tarifario;
  v_cerro text;
  v_nreg  int;
  v_nper  int := 0;
  v_term  text := CASE WHEN upper(coalesce(p#>>'{acuerdo,terminal}', '')) LIKE '%CHANCAY%' THEN 'CHANCAY' ELSE 'CALLAO' END;
  v_merc  text[] := (SELECT nullif(array_agg(DISTINCT upper(trim(x))), '{}') FROM jsonb_array_elements_text(
                      CASE jsonb_typeof(p#>'{acuerdo,mercaderia}') WHEN 'array' THEN p#>'{acuerdo,mercaderia}'
                           WHEN 'string' THEN to_jsonb(regexp_split_to_array(p#>>'{acuerdo,mercaderia}', '[;,]'))
                           ELSE '[]'::jsonb END) x WHERE trim(x) <> '');
BEGIN
  IF coalesce(v_razon, '') = '' THEN RAISE EXCEPTION 'Falta la razón social'; END IF;
  IF v_desde IS NULL THEN RAISE EXCEPTION 'Falta la fecha de inicio de vigencia'; END IF;
  SELECT coalesce(array_agg(DISTINCT upper(trim(x))) FILTER (WHERE trim(x) <> ''), '{}') INTO v_alias
  FROM jsonb_array_elements_text(coalesce(a->'alias', '[]'::jsonb)) x;
  v_alias := array(SELECT DISTINCT unnest(v_alias || upper(v_corto)));

  -- Cliente o agencia: primero por RUC, luego por nombre
  IF v_ruc IS NOT NULL THEN SELECT * INTO v_cli FROM core.cliente WHERE ruc = v_ruc; END IF;
  IF v_cli.id IS NULL THEN
    SELECT * INTO v_cli FROM core.cliente
    WHERE core.norm(razon_social) = core.norm(v_razon) OR core.norm(nombre_corto) = core.norm(v_corto) LIMIT 1;
  END IF;
  IF v_cli.id IS NULL THEN
    INSERT INTO core.cliente (ruc, razon_social, nombre_corto, alias, tipo)
    VALUES (v_ruc, v_razon, v_corto, v_alias, v_tipo) RETURNING * INTO v_cli;
    v_nuevo := true;
  ELSE
    IF v_cli.tipo <> v_tipo THEN
      RAISE EXCEPTION '% ya está registrado como %, no como %', v_cli.razon_social, v_cli.tipo, v_tipo;
    END IF;
    IF v_cli.ruc IS NOT NULL AND v_ruc IS NOT NULL AND v_cli.ruc <> v_ruc THEN
      RAISE EXCEPTION '% ya está registrado con el RUC %', v_cli.razon_social, v_cli.ruc;
    END IF;
    UPDATE core.cliente SET ruc = coalesce(ruc, v_ruc),
           alias = array(SELECT DISTINCT unnest(alias || v_alias)) WHERE id = v_cli.id;
  END IF;

  -- Código del tarifario
  IF v_cod IS NULL THEN
    v_cod := regexp_replace(upper(core.norm(v_corto)), '[^A-Z0-9]+', '', 'g') || '-' ||
             CASE v_op WHEN 'CARGA_SUELTA' THEN 'CS' ELSE replace(v_op, '_', '-') END || '-' || to_char(v_desde, 'YYYY-MM');
  END IF;
  IF v_term = 'CHANCAY' AND nullif(trim(a->>'codigo'), '') IS NULL THEN
    v_cod := v_cod || '-CHANCAY';
  END IF;
  IF v_term = 'CHANCAY' AND EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(p->'conceptos', '[]'::jsonb)) x WHERE upper(x->>'puerto') IN ('APM','DPW')) THEN
    RAISE EXCEPTION 'Ficha de Chancay con conceptos de APM o DPW: usa puerto TODOS o CHANCAY';
  END IF;
  IF v_merc IS NOT NULL AND nullif(trim(a->>'codigo'), '') IS NULL THEN
    v_cod := v_cod || '-' || regexp_replace(core.norm(v_merc[1]), '[^A-Z0-9]+', '', 'g');
  END IF;
  IF EXISTS (SELECT 1 FROM tarifas.tarifario WHERE codigo = v_cod) THEN
    RAISE EXCEPTION 'Ya existe un tarifario con el código %. Cambia la vigencia o el código en la ficha.', v_cod;
  END IF;

  -- Vigencias: la nueva ficha cierra la anterior; no se permite cargar una vigencia hacia atrás
  FOR v_prev IN SELECT * FROM tarifas.tarifario
                WHERE cliente_id = v_cli.id AND operacion = v_op AND mercaderia IS NOT DISTINCT FROM v_merc AND terminal = v_term
                  AND (vigente_hasta IS NULL OR vigente_hasta >= v_desde)
                  AND (v_hasta IS NULL OR vigente_desde <= v_hasta) LOOP
    IF v_prev.vigente_desde >= v_desde THEN
      RAISE EXCEPTION 'El tarifario % ya rige desde el %. La nueva ficha debe empezar después de esa fecha.',
        v_prev.codigo, to_char(v_prev.vigente_desde, 'DD/MM/YYYY');
    END IF;
    UPDATE tarifas.tarifario SET vigente_hasta = v_desde - 1 WHERE id = v_prev.id;
    v_cerro := concat_ws(', ', v_cerro, v_prev.codigo || ' (hasta el ' || to_char(v_desde - 1, 'DD/MM/YYYY') || ')');
  END LOOP;

  INSERT INTO tarifas.tarifario (cliente_id, codigo, nombre, operacion, vigente_desde, vigente_hasta, dias_libres,
                                 umbral_kg, documento, notas, cargado_por, archivo, mercaderia, terminal)
  VALUES (v_cli.id, v_cod, coalesce(nullif(trim(a->>'nombre'), ''), v_op), v_op, v_desde, v_hasta,
          coalesce(nullif(a->>'dias_libres', '')::int, 0), nullif(a->>'umbral_kg', '')::numeric,
          nullif(trim(a->>'documento'), ''),
          nullif(concat_ws(' · ', nullif(trim(a->>'notas'), ''), 'Negociado por ' || nullif(trim(a->>'negociado_por'), '')), ''),
          p_usuario, p_archivo, v_merc, v_term)
  RETURNING id INTO v_tar;

  INSERT INTO tarifas.regla (tarifario_id, codigo_rubro, concepto, unidad_negocio, puerto, tipo_carga, tamano, grupo_imo,
                             monto, unidad, disparador, orden, removible, pendiente, linea, rango_tipo, rango_desde, rango_hasta)
  SELECT v_tar, nullif(x->>'rubro', '')::int, upper(trim(x->>'concepto')), coalesce(nullif(x->>'unidad_negocio', ''), 'DT'),
         coalesce(nullif(x->>'puerto', ''), 'TODOS'), coalesce(nullif(x->>'tipo_carga', ''), 'TODOS'),
         coalesce(nullif(x->>'tamano', ''), 'TODOS'), nullif(x->>'grupo_imo', '')::char(1),
         (x->>'monto')::numeric, coalesce(nullif(x->>'unidad', ''), 'CONTENEDOR'), x->>'disparador',
         (row_number() OVER ())::int * 10, coalesce((x->>'removible')::boolean, false), nullif(trim(x->>'pendiente'), ''),
         coalesce(nullif(upper(trim(x->>'linea')), ''), 'TODAS'), nullif(x->>'rango_tipo', ''),
         nullif(x->>'rango_desde', '')::numeric, nullif(x->>'rango_hasta', '')::numeric
  FROM jsonb_array_elements(coalesce(p->'conceptos', '[]'::jsonb)) x;
  GET DIAGNOSTICS v_nreg = ROW_COUNT;

  IF v_op = 'CARGA_SUELTA' THEN
    INSERT INTO tarifas.cs_periodo (tarifario_id, periodo, dia_desde, dia_hasta, codigo_rubro, tarifa_menor, tarifa_mayor)
    SELECT v_tar, (x->>'periodo')::int, (x->>'dia_desde')::int, nullif(x->>'dia_hasta', '')::int,
           coalesce(nullif(x->>'rubro', '')::int, 801), (x->>'tarifa_menor')::numeric, (x->>'tarifa_mayor')::numeric
    FROM jsonb_array_elements(coalesce(p->'periodos', '[]'::jsonb)) x;
    GET DIAGNOSTICS v_nper = ROW_COUNT;
  END IF;

  RETURN jsonb_build_object('tarifario_id', v_tar, 'codigo', v_cod, 'cliente_id', v_cli.id, 'cliente', v_cli.razon_social,
                            'cliente_nuevo', v_nuevo, 'conceptos', v_nreg, 'periodos', v_nper, 'cerro', v_cerro);
END $$;


--
-- Name: codigo_facturacion; Type: TABLE; Schema: tarifas; Owner: -
--

CREATE TABLE tarifas.codigo_facturacion (
    rubro integer NOT NULL,
    puerto text DEFAULT 'TODOS'::text NOT NULL,
    codigo_material text,
    descripcion text,
    categoria text DEFAULT 'DT'::text NOT NULL,
    subtipo text,
    actualizado_por text,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT codigo_facturacion_categoria_check CHECK ((categoria = ANY (ARRAY['DT'::text, 'TRANSPORTE'::text, 'ALMACENAJE'::text, 'RECURSOS'::text, 'PUERTO'::text, 'ADMINISTRATIVO'::text]))),
    CONSTRAINT codigo_facturacion_puerto_check CHECK ((puerto = ANY (ARRAY['TODOS'::text, 'APM'::text, 'DPW'::text]))),
    CONSTRAINT codigo_facturacion_subtipo_check CHECK ((subtipo = ANY (ARRAY['DRY'::text, 'IMO'::text, 'REEFER'::text])))
);


--
-- Name: codigo_de(integer, text); Type: FUNCTION; Schema: tarifas; Owner: -
--

CREATE FUNCTION tarifas.codigo_de(p_rubro integer, p_puerto text DEFAULT 'TODOS'::text) RETURNS tarifas.codigo_facturacion
    LANGUAGE sql STABLE
    AS $$
  SELECT * FROM tarifas.codigo_facturacion
  WHERE rubro = p_rubro AND puerto IN (coalesce(p_puerto, 'TODOS'), 'TODOS')
  ORDER BY (puerto = 'TODOS') LIMIT 1
$$;


--
-- Name: naviera_de(text); Type: FUNCTION; Schema: tarifas; Owner: -
--

CREATE FUNCTION tarifas.naviera_de(p_linea text) RETURNS text
    LANGUAGE sql STABLE
    AS $$
  SELECT n.codigo FROM tarifas.naviera n, unnest(n.patrones) pat
  WHERE core.norm(p_linea) LIKE '%' || pat || '%' ORDER BY n.orden LIMIT 1
$$;


--
-- Name: terminal_de(text); Type: FUNCTION; Schema: tarifas; Owner: -
--

CREATE FUNCTION tarifas.terminal_de(p_operador text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$ SELECT CASE WHEN upper(p_operador) = 'CHANCAY' THEN 'CHANCAY' ELSE 'CALLAO' END $$;


--
-- Name: tg_regla_clase(); Type: FUNCTION; Schema: tarifas; Owner: -
--

CREATE FUNCTION tarifas.tg_regla_clase() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF core.norm(NEW.concepto) LIKE '%ALTO CUBICAJE%' AND coalesce(NEW.clase_cnt, 'TODOS') = 'TODOS' THEN NEW.clase_cnt := 'HC'; END IF;
  RETURN NEW;
END $$;


--
-- Name: servicio; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.servicio (
    id integer NOT NULL,
    operacion text NOT NULL,
    bk text NOT NULL,
    contenedor text,
    cliente_id integer NOT NULL,
    naviera text,
    tamano text NOT NULL,
    tipo_carga text NOT NULL,
    direccion_id integer NOT NULL,
    zona text NOT NULL,
    fecha_cita date NOT NULL,
    turno text NOT NULL,
    deposito_retiro text,
    deposito_entrega text,
    fecha_sobreestadia date,
    resguardo boolean DEFAULT false NOT NULL,
    facturar_a text DEFAULT 'DT'::text NOT NULL,
    referencia text,
    comentarios text,
    estado text DEFAULT 'REGISTRADO'::text NOT NULL,
    sobre_cupo boolean DEFAULT false NOT NULL,
    placa text,
    conductor text,
    fuente text DEFAULT 'DATA_DT'::text NOT NULL,
    origen text DEFAULT 'EJECUTIVO'::text NOT NULL,
    registrado_por text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT servicio_contenedor_check CHECK (((contenedor IS NULL) OR (contenedor ~ '^[A-Z]{4}\d{7}$'::text))),
    CONSTRAINT servicio_estado_check CHECK ((estado = ANY (ARRAY['POR_CONFIRMAR'::text, 'REGISTRADO'::text, 'ASIGNADO'::text, 'RETIRADO'::text, 'EN_PLANTA'::text, 'SALIO_PLANTA'::text, 'ENTREGADO'::text, 'CANCELADO'::text]))),
    CONSTRAINT servicio_facturar_a_check CHECK ((facturar_a = ANY (ARRAY['DT'::text, 'SILE'::text, 'CLIENTE'::text]))),
    CONSTRAINT servicio_fuente_check CHECK ((fuente = ANY (ARRAY['DATA_DT'::text, 'MANUAL'::text]))),
    CONSTRAINT servicio_operacion_check CHECK ((operacion = ANY (ARRAY['IMPO'::text, 'EXPO'::text]))),
    CONSTRAINT servicio_origen_check CHECK ((origen = ANY (ARRAY['EJECUTIVO'::text, 'CLIENTE'::text]))),
    CONSTRAINT servicio_tipo_carga_check CHECK ((tipo_carga = ANY (ARRAY['GENERAL'::text, 'IMO'::text, 'IQBF'::text, 'REFRIGERADOS'::text, 'REFRIGERADOS - COLD TREATMENT'::text, 'SOBREDIMENSIONADA'::text, 'SUELTA'::text])))
);


--
-- Name: actualizar(integer, jsonb, text); Type: FUNCTION; Schema: tr; Owner: -
--

CREATE FUNCTION tr.actualizar(p_id integer, p jsonb, p_usuario text) RETURNS tr.servicio
    LANGUAGE plpgsql
    AS $$
DECLARE
  s tr.servicio;
  v_est text := upper(coalesce(p->>'estado', ''));
  v_mom timestamptz := coalesce(nullif(p->>'momento', '')::timestamptz, now());
  ORDEN constant text[] := ARRAY['POR_CONFIRMAR','REGISTRADO','ASIGNADO','RETIRADO','EN_PLANTA','SALIO_PLANTA','ENTREGADO'];
  v_cupo int; v_ocup int;
BEGIN
  SELECT * INTO s FROM tr.servicio WHERE id = p_id FOR UPDATE;
  IF s.id IS NULL THEN RAISE EXCEPTION 'No existe el RQ %', p_id; END IF;
  IF s.estado IN ('CANCELADO','ENTREGADO') AND v_est <> 'REABRIR' THEN RAISE EXCEPTION 'El RQ % está %', p_id, lower(s.estado); END IF;

  IF v_est = 'REPROGRAMAR' THEN
    IF s.estado NOT IN ('POR_CONFIRMAR','REGISTRADO','ASIGNADO') THEN RAISE EXCEPTION 'Solo se reprograma antes del retiro'; END IF;
    PERFORM pg_advisory_xact_lock(hashtext('tr.cupo:' || (p->>'fecha_cita') || s.operacion || (p->>'turno')));
    UPDATE tr.servicio SET fecha_cita = (p->>'fecha_cita')::date, turno = p->>'turno', estado = 'REGISTRADO' WHERE id = p_id;
    SELECT cupo, ocupados INTO v_cupo, v_ocup FROM tr.cupos((p->>'fecha_cita')::date, s.operacion) WHERE turno = p->>'turno';
    IF v_cupo IS NULL THEN RAISE EXCEPTION 'Turno % no existe', p->>'turno'; END IF;
    UPDATE tr.servicio SET estado = CASE WHEN v_ocup > v_cupo THEN 'POR_CONFIRMAR' ELSE 'REGISTRADO' END,
           sobre_cupo = v_ocup > v_cupo, placa = NULL, conductor = NULL, actualizado_en = now() WHERE id = p_id RETURNING * INTO s;
    INSERT INTO tr.evento (servicio_id, estado, momento, usuario, nota)
    VALUES (p_id, 'REPROGRAMADO', v_mom, p_usuario, concat_ws(' · ', 'Nueva cita ' || to_char(s.fecha_cita, 'DD/MM/YYYY') || ' ' || s.turno, nullif(p->>'nota', '')));
    RETURN s;
  END IF;

  IF v_est = 'CONFIRMAR' THEN
    IF s.estado <> 'POR_CONFIRMAR' THEN RAISE EXCEPTION 'El RQ % no está por confirmar', p_id; END IF;
    v_est := 'REGISTRADO';
  ELSIF v_est = 'CANCELADO' THEN
    IF coalesce(trim(p->>'nota'), '') = '' THEN RAISE EXCEPTION 'Indica el motivo de la cancelación'; END IF;
  ELSIF v_est = 'ASIGNADO' THEN
    IF coalesce(trim(p->>'placa'), '') = '' OR coalesce(trim(p->>'conductor'), '') = '' THEN RAISE EXCEPTION 'Indica la placa y el conductor'; END IF;
    IF s.estado = 'POR_CONFIRMAR' THEN RAISE EXCEPTION 'Primero confirma el servicio (está sobre el cupo del turno)'; END IF;
  ELSIF v_est = 'REABRIR' THEN
    v_est := 'REGISTRADO';
  ELSIF NOT v_est = ANY (ORDEN) THEN
    RAISE EXCEPTION 'Estado % no válido', v_est;
  ELSIF array_position(ORDEN, v_est) <= array_position(ORDEN, s.estado) THEN
    RAISE EXCEPTION 'El RQ % ya está en %', p_id, lower(replace(s.estado, '_', ' '));
  ELSIF v_est IN ('RETIRADO','EN_PLANTA','SALIO_PLANTA','ENTREGADO') AND s.placa IS NULL THEN
    RAISE EXCEPTION 'Asigna la placa y el conductor antes de registrar el avance';
  END IF;

  UPDATE tr.servicio SET estado = v_est,
         placa = CASE WHEN v_est = 'ASIGNADO' THEN upper(trim(p->>'placa')) ELSE placa END,
         conductor = CASE WHEN v_est = 'ASIGNADO' THEN upper(trim(p->>'conductor')) ELSE conductor END,
         actualizado_en = now()
  WHERE id = p_id RETURNING * INTO s;
  INSERT INTO tr.evento (servicio_id, estado, momento, usuario, nota)
  VALUES (p_id, CASE WHEN upper(p->>'estado') IN ('CONFIRMAR','REABRIR') THEN upper(p->>'estado') ELSE v_est END, v_mom, p_usuario,
          concat_ws(' · ', CASE WHEN v_est = 'ASIGNADO' THEN 'Placa ' || s.placa || ' · ' || s.conductor END, nullif(trim(p->>'nota'), '')));
  RETURN s;
END $$;


--
-- Name: cliente_de(bigint, text); Type: FUNCTION; Schema: tr; Owner: -
--

CREATE FUNCTION tr.cliente_de(p_ruc bigint, p_nombre text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
DECLARE v int;
BEGIN
  IF p_ruc IS NOT NULL THEN SELECT id INTO v FROM core.cliente WHERE ruc = p_ruc; END IF;
  IF v IS NULL AND coalesce(trim(p_nombre), '') <> '' THEN
    SELECT id INTO v FROM core.cliente
    WHERE core.norm(razon_social) = core.norm(p_nombre) OR core.norm(p_nombre) = ANY (SELECT core.norm(a) FROM unnest(alias) a)
    ORDER BY (tipo = 'CLIENTE') DESC LIMIT 1;
  END IF;
  IF v IS NULL THEN
    IF coalesce(trim(p_nombre), '') = '' THEN RAISE EXCEPTION 'Falta el cliente'; END IF;
    INSERT INTO core.cliente (ruc, razon_social, nombre_corto, alias, tipo)
    VALUES (p_ruc, upper(trim(p_nombre)), upper(trim(p_nombre)), ARRAY[upper(trim(p_nombre))], 'CLIENTE') RETURNING id INTO v;
  ELSIF p_ruc IS NOT NULL THEN
    UPDATE core.cliente SET ruc = coalesce(ruc, p_ruc) WHERE id = v AND ruc IS NULL
      AND NOT EXISTS (SELECT 1 FROM core.cliente WHERE ruc = p_ruc);
  END IF;
  RETURN v;
END $$;


--
-- Name: contenedores_de_bl(text, text); Type: FUNCTION; Schema: tr; Owner: -
--

CREATE FUNCTION tr.contenedores_de_bl(p_bl text, p_operacion text DEFAULT NULL::text) RETURNS TABLE(contenedor text, bk text, operacion text, ruc bigint, cliente text, cliente_id integer, naviera text, tamano text, tipo_carga text, operador_portuario text, fecha_ingreso date, fecha_salida date, servicio_id integer, servicio_estado text)
    LANGUAGE sql STABLE
    AS $$
  SELECT c.contenedor, c.bk, c.tipo_servicio, c.ruc_cliente, c.cliente,
         (SELECT id FROM core.cliente k WHERE k.ruc = c.ruc_cliente LIMIT 1),
         c.linea_maritima, tr.tamano_de(c.clase_cnt, c.tamano_cnt), tr.tipo_carga_de(c), c.operador_portuario,
         c.fecha_ingreso_balanza, c.fecha_salida_balanza, s.id, s.estado
  FROM liq.contenedores_de_bl(p_bl) x
  JOIN LATERAL (SELECT * FROM dt.contenedor d WHERE d.contenedor = x.contenedor
                  AND (p_operacion IS NULL OR d.tipo_servicio = p_operacion)
                ORDER BY (d.bk = upper(trim(p_bl))) DESC, d.fecha_ingreso_balanza DESC LIMIT 1) c ON true
  LEFT JOIN LATERAL (SELECT s.id, s.estado FROM tr.servicio s
                     WHERE s.contenedor = c.contenedor AND s.bk = c.bk AND s.operacion = c.tipo_servicio AND s.estado <> 'CANCELADO'
                     ORDER BY s.id DESC LIMIT 1) s ON true
  ORDER BY c.contenedor
$$;


--
-- Name: cupos(date, text); Type: FUNCTION; Schema: tr; Owner: -
--

CREATE FUNCTION tr.cupos(p_fecha date, p_operacion text) RETURNS TABLE(turno text, orden integer, cupo integer, cupo_base integer, ajustado boolean, ocupados integer, por_confirmar integer)
    LANGUAGE sql STABLE
    AS $$
  SELECT t.turno, t.orden, coalesce(k.cupo, t.cupo_base), t.cupo_base, k.cupo IS NOT NULL,
         (SELECT count(*)::int FROM tr.servicio s WHERE s.fecha_cita = p_fecha AND s.operacion = t.operacion AND s.turno = t.turno
            AND s.estado NOT IN ('CANCELADO','POR_CONFIRMAR')),
         (SELECT count(*)::int FROM tr.servicio s WHERE s.fecha_cita = p_fecha AND s.operacion = t.operacion AND s.turno = t.turno
            AND s.estado = 'POR_CONFIRMAR')
  FROM tr.turno t
  LEFT JOIN tr.cupo k ON k.fecha = p_fecha AND k.operacion = t.operacion AND k.turno = t.turno
  WHERE t.operacion = p_operacion
  ORDER BY t.orden
$$;


--
-- Name: registrar(jsonb, text, integer); Type: FUNCTION; Schema: tr; Owner: -
--

CREATE FUNCTION tr.registrar(p jsonb, p_usuario text, p_cliente_portal integer DEFAULT NULL::integer) RETURNS jsonb
    LANGUAGE plpgsql
    AS $$
DECLARE
  v_op   text := upper(coalesce(p->>'operacion', ''));
  v_bk   text := upper(trim(coalesce(p->>'bk', '')));
  v_cli  int := coalesce(p_cliente_portal, nullif(p->>'cliente_id', '')::int);
  v_dir  int := nullif(p->>'direccion_id', '')::int;
  v_zona text;
  v_fecha date := nullif(p->>'fecha_cita', '')::date;
  v_turno text := p->>'turno';
  v_ret  text := nullif(upper(trim(coalesce(p->>'deposito_retiro', ''))), '');
  v_ent  text := nullif(upper(trim(coalesce(p->>'deposito_entrega', ''))), '');
  v_sob  date := nullif(p->>'fecha_sobreestadia', '')::date;
  v_cupo int; v_ocup int; v_estado text; v_id int; v_out jsonb := '[]'; x jsonb; v_cnt text;
BEGIN
  IF v_op NOT IN ('IMPO','EXPO') THEN RAISE EXCEPTION 'Indica si es importación o exportación'; END IF;
  IF v_bk = '' THEN RAISE EXCEPTION 'Falta el BL / booking'; END IF;
  IF v_fecha IS NULL OR v_turno IS NULL THEN RAISE EXCEPTION 'Falta la fecha y el turno de la cita'; END IF;
  IF NOT EXISTS (SELECT 1 FROM tr.turno WHERE operacion = v_op AND turno = v_turno) THEN RAISE EXCEPTION 'Turno % no existe para %', v_turno, v_op; END IF;
  IF v_fecha < current_date - 1 THEN RAISE EXCEPTION 'La fecha de la cita ya pasó'; END IF;
  IF jsonb_array_length(coalesce(p->'contenedores', '[]')) = 0 THEN RAISE EXCEPTION 'Marca al menos un contenedor'; END IF;
  IF v_op = 'IMPO' AND (v_ent IS NULL OR v_sob IS NULL) THEN
    RAISE EXCEPTION 'En importación son obligatorios el depósito de devolución del vacío y la fecha de sobreestadía (vienen en el memo)';
  END IF;
  IF v_op = 'EXPO' AND v_ret IS NULL THEN RAISE EXCEPTION 'En exportación indica el depósito de retiro del vacío'; END IF;
  IF v_ret IS NOT NULL AND NOT EXISTS (SELECT 1 FROM tr.deposito WHERE codigo = v_ret) THEN RAISE EXCEPTION 'Depósito % no está en la lista', v_ret; END IF;
  IF v_ent IS NOT NULL AND NOT EXISTS (SELECT 1 FROM tr.deposito WHERE codigo = v_ent) THEN RAISE EXCEPTION 'Depósito % no está en la lista', v_ent; END IF;

  IF v_cli IS NULL THEN v_cli := tr.cliente_de(nullif(p->>'ruc', '')::bigint, p->>'cliente'); END IF;
  IF p_cliente_portal IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM tr.contenedores_de_bl(v_bk, v_op) c JOIN core.cliente k ON k.id = p_cliente_portal AND k.ruc = c.ruc) THEN
    RAISE EXCEPTION 'El BL % no figura a nombre de tu empresa en el Depósito Temporal. Coordina con tu ejecutivo.', v_bk;
  END IF;

  IF v_dir IS NULL THEN
    IF coalesce(trim(p->>'direccion'), '') = '' OR coalesce(p->>'zona', '') = '' THEN RAISE EXCEPTION 'Falta la dirección y su zona'; END IF;
    INSERT INTO tr.direccion (cliente_id, nombre, direccion, zona)
    VALUES (v_cli, coalesce(trim(p->>'direccion_nombre'), ''), upper(trim(p->>'direccion')), upper(p->>'zona'))
    ON CONFLICT (cliente_id, nombre, direccion) DO UPDATE SET activo = true, zona = EXCLUDED.zona
    RETURNING id INTO v_dir;
  END IF;
  SELECT zona INTO v_zona FROM tr.direccion WHERE id = v_dir AND cliente_id = v_cli;
  IF v_zona IS NULL THEN RAISE EXCEPTION 'La dirección no es de este cliente'; END IF;

  PERFORM pg_advisory_xact_lock(hashtext('tr.cupo:' || v_fecha || v_op || v_turno));
  FOR x IN SELECT * FROM jsonb_array_elements(p->'contenedores') LOOP
    v_cnt := nullif(upper(trim(coalesce(x->>'contenedor', ''))), '');
    IF v_cnt IS NOT NULL AND EXISTS (SELECT 1 FROM tr.servicio WHERE operacion = v_op AND bk = v_bk AND contenedor = v_cnt AND estado <> 'CANCELADO') THEN
      RAISE EXCEPTION 'El contenedor % ya tiene un servicio de transporte activo (RQ %)', v_cnt,
        (SELECT id FROM tr.servicio WHERE operacion = v_op AND bk = v_bk AND contenedor = v_cnt AND estado <> 'CANCELADO' LIMIT 1);
    END IF;
    SELECT cupo, ocupados INTO v_cupo, v_ocup FROM tr.cupos(v_fecha, v_op) WHERE turno = v_turno;
    v_estado := CASE WHEN v_ocup >= v_cupo THEN 'POR_CONFIRMAR' ELSE 'REGISTRADO' END;
    INSERT INTO tr.servicio (operacion, bk, contenedor, cliente_id, naviera, tamano, tipo_carga, direccion_id, zona, fecha_cita, turno,
                             deposito_retiro, deposito_entrega, fecha_sobreestadia, resguardo, facturar_a, referencia, comentarios,
                             estado, sobre_cupo, fuente, origen, registrado_por)
    VALUES (v_op, v_bk, v_cnt, v_cli, nullif(upper(trim(coalesce(x->>'naviera', ''))), ''), upper(x->>'tamano'), upper(coalesce(x->>'tipo_carga', 'GENERAL')),
            v_dir, v_zona, v_fecha, v_turno, v_ret, v_ent, v_sob, coalesce((p->>'resguardo')::boolean, false),
            coalesce(nullif(p->>'facturar_a', ''), 'DT'), nullif(trim(p->>'referencia'), ''), nullif(trim(p->>'comentarios'), ''),
            v_estado, v_estado = 'POR_CONFIRMAR', coalesce(nullif(x->>'fuente', ''), p->>'fuente', 'DATA_DT'),
            CASE WHEN p_cliente_portal IS NULL THEN 'EJECUTIVO' ELSE 'CLIENTE' END, p_usuario)
    RETURNING id INTO v_id;
    INSERT INTO tr.evento (servicio_id, estado, usuario, nota)
    VALUES (v_id, v_estado, p_usuario, CASE WHEN v_estado = 'POR_CONFIRMAR' THEN 'Turno sin cupo: espera confirmación de transporte' END);
    v_out := v_out || jsonb_build_object('id', v_id, 'contenedor', v_cnt, 'estado', v_estado);
  END LOOP;
  RETURN v_out;
END $$;


--
-- Name: tamano_de(text, integer); Type: FUNCTION; Schema: tr; Owner: -
--

CREATE FUNCTION tr.tamano_de(p_clase text, p_tamano integer) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  SELECT CASE upper(coalesce(p_clase, ''))
    WHEN 'HC' THEN 'HIGH CUBE ' || p_tamano
    WHEN 'RH' THEN CASE WHEN p_tamano = 40 THEN 'REEFER HIGH CUBE 40' ELSE 'REEFER ' || p_tamano END
    WHEN 'OT' THEN 'OPEN TOP ' || p_tamano
    WHEN 'OH' THEN 'OPEN TOP ' || p_tamano
    WHEN 'FR' THEN 'FLAT RACK ' || p_tamano
    WHEN 'TK' THEN 'ISOTANQUE ' || p_tamano
    ELSE 'STANDARD ' || p_tamano END
$$;


--
-- Name: tipo_carga_de(dt.contenedor); Type: FUNCTION; Schema: tr; Owner: -
--

CREATE FUNCTION tr.tipo_carga_de(c dt.contenedor) RETURNS text
    LANGUAGE sql STABLE
    AS $$
  SELECT CASE WHEN c.tipo_carga = 'IMO' THEN 'IMO'
              WHEN c.iqbf THEN 'IQBF'
              WHEN c.clase_cnt = 'RH' OR c.conexion THEN 'REFRIGERADOS'
              WHEN c.clase_cnt IN ('OT','FR','OH') THEN 'SOBREDIMENSIONADA'
              ELSE 'GENERAL' END
$$;


--
-- Name: cliente_id_seq; Type: SEQUENCE; Schema: core; Owner: -
--

CREATE SEQUENCE core.cliente_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: cliente_id_seq; Type: SEQUENCE OWNED BY; Schema: core; Owner: -
--

ALTER SEQUENCE core.cliente_id_seq OWNED BY core.cliente.id;


--
-- Name: intento_acceso; Type: TABLE; Schema: core; Owner: -
--

CREATE TABLE core.intento_acceso (
    id bigint NOT NULL,
    ip text NOT NULL,
    en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: intento_acceso_id_seq; Type: SEQUENCE; Schema: core; Owner: -
--

CREATE SEQUENCE core.intento_acceso_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: intento_acceso_id_seq; Type: SEQUENCE OWNED BY; Schema: core; Owner: -
--

ALTER SEQUENCE core.intento_acceso_id_seq OWNED BY core.intento_acceso.id;


--
-- Name: parametro; Type: TABLE; Schema: core; Owner: -
--

CREATE TABLE core.parametro (
    clave text NOT NULL,
    valor numeric NOT NULL,
    descripcion text
);


--
-- Name: carga_id_seq; Type: SEQUENCE; Schema: cs; Owner: -
--

CREATE SEQUENCE cs.carga_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: carga_id_seq; Type: SEQUENCE OWNED BY; Schema: cs; Owner: -
--

ALTER SEQUENCE cs.carga_id_seq OWNED BY cs.carga.id;


--
-- Name: evento; Type: TABLE; Schema: cs; Owner: -
--

CREATE TABLE cs.evento (
    id bigint NOT NULL,
    carga_id integer NOT NULL,
    tipo text NOT NULL,
    detalle jsonb,
    usuario text,
    en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT evento_tipo_check CHECK ((tipo = ANY (ARRAY['INGRESO'::text, 'SALIDA'::text, 'CAMBIO'::text, 'SALIDA_REVERTIDA'::text])))
);


--
-- Name: evento_id_seq; Type: SEQUENCE; Schema: cs; Owner: -
--

CREATE SEQUENCE cs.evento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: evento_id_seq; Type: SEQUENCE OWNED BY; Schema: cs; Owner: -
--

ALTER SEQUENCE cs.evento_id_seq OWNED BY cs.evento.id;


--
-- Name: v_carga; Type: VIEW; Schema: cs; Owner: -
--

CREATE VIEW cs.v_carga AS
 SELECT c.id,
    c.cliente_id,
    c.bl,
    c.modalidad,
    c.cobra_almacenaje,
    c.nave,
    c.orden_servicio,
    c.bultos,
    c.unidad_bulto,
    c.peso_kg,
    c.m2,
    c.ubicacion,
    c.fecha_ingreso,
    c.horas_montacarga,
    c.horas_cuadrilla,
    c.observacion,
    c.fecha_salida,
    c.motivo_salida,
    c.detalle_salida,
    c.creado_por,
    c.creado_en,
    cl.ruc,
    cl.nombre_corto AS cliente,
        CASE
            WHEN (c.fecha_ingreso IS NOT NULL) THEN (COALESCE(c.fecha_salida, CURRENT_DATE) - c.fecha_ingreso)
            ELSE NULL::integer
        END AS dias,
    ( SELECT jsonb_build_object('id', l.id, 'estado', l.estado, 'total', l.total) AS jsonb_build_object
           FROM liq.liquidacion l
          WHERE ((l.tipo = 'CS_DEPOSITO'::text) AND (l.bl = c.bl) AND (l.estado = ANY (ARRAY['EMITIDA'::text, 'FACTURADA'::text])))
          ORDER BY l.id DESC
         LIMIT 1) AS liquidacion
   FROM (cs.carga c
     JOIN core.cliente cl ON ((cl.id = c.cliente_id)));


--
-- Name: sugerencia; Type: TABLE; Schema: demo; Owner: -
--

CREATE TABLE demo.sugerencia (
    id integer NOT NULL,
    operacion text NOT NULL,
    bl text NOT NULL,
    contenedores text[] NOT NULL,
    cliente text,
    agencia text,
    fecha date,
    nota text
);


--
-- Name: sugerencia_id_seq; Type: SEQUENCE; Schema: demo; Owner: -
--

CREATE SEQUENCE demo.sugerencia_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sugerencia_id_seq; Type: SEQUENCE OWNED BY; Schema: demo; Owner: -
--

ALTER SEQUENCE demo.sugerencia_id_seq OWNED BY demo.sugerencia.id;


--
-- Name: contenedor_pendiente; Type: TABLE; Schema: dt; Owner: -
--

CREATE TABLE dt.contenedor_pendiente (
    tipo_servicio text DEFAULT 'IMPO'::text NOT NULL,
    bk text NOT NULL,
    contenedor text NOT NULL,
    cliente text,
    faltan text[] NOT NULL,
    datos jsonb,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: contenedor_standby; Type: TABLE; Schema: dt; Owner: -
--

CREATE TABLE dt.contenedor_standby (
    tipo_servicio text NOT NULL,
    bk text NOT NULL,
    contenedor text NOT NULL,
    motivo text NOT NULL,
    cliente text,
    ruc_cliente bigint,
    sede text,
    operador_portuario text,
    fecha_ingreso_balanza date,
    fecha_salida_balanza date,
    datos jsonb NOT NULL,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: isotype_catalogo; Type: TABLE; Schema: dt; Owner: -
--

CREATE TABLE dt.isotype_catalogo (
    isotype character varying NOT NULL,
    tamano_cnt smallint NOT NULL,
    clase_cnt character varying NOT NULL
);


--
-- Name: data_dt; Type: TABLE; Schema: ingesta; Owner: -
--

CREATE TABLE ingesta.data_dt (
    lote text NOT NULL,
    fila integer,
    tipo text,
    bl_booking text,
    bl_padre text,
    orden_servicio text,
    nombre_nave text,
    contenedor text,
    clase_cnt text,
    tamano_cnt text,
    condicion_cnt text,
    tipo_carga text,
    tipo_mercaderia text,
    mercaderia text,
    consignatario text,
    ruc_consignatario text,
    agencia_aduana text,
    linea_naviera text,
    operador_portuario text,
    fecha_ingreso_balanza text,
    hora_ingreso_balanza text,
    fecha_salida_balanza text,
    hora_salida_balanza text,
    puerto_origen text,
    puerto_destino text,
    sede text,
    ejecutivo_atc text,
    ejecutivo_operacion text,
    recibido_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE data_dt; Type: COMMENT; Schema: ingesta; Owner: -
--

COMMENT ON TABLE ingesta.data_dt IS 'Data del DT consolidada (una fila por contenedor y BL/booking). Formatos: fechas AAAA-MM-DD o DD/MM/AAAA, horas HH:MM.';


--
-- Name: movilizacion; Type: TABLE; Schema: ingesta; Owner: -
--

CREATE TABLE ingesta.movilizacion (
    lote text NOT NULL,
    fila integer,
    fecha text,
    regimen text,
    agencia text,
    tipo text,
    contenedor text,
    operacion text,
    bl_bk text,
    orden_trabajo text,
    cliente text,
    cuadrilla text,
    montacarga text,
    montacarga_5tm text,
    antecamara text,
    observaciones text,
    ejecutivo text,
    recibido_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE movilizacion; Type: COMMENT; Schema: ingesta; Owner: -
--

COMMENT ON TABLE ingesta.movilizacion IS 'Control de Movilizaciones. cuadrilla/montacarga/montacarga_5tm/antecamara: cualquier valor = sí, vacío = no.';


--
-- Name: servicio_adicional; Type: TABLE; Schema: ingesta; Owner: -
--

CREATE TABLE ingesta.servicio_adicional (
    lote text NOT NULL,
    fila integer,
    gkey text,
    contenedor text,
    bl_master text,
    booking_bl text,
    regimen text,
    cliente text,
    cliente_facturar text,
    concepto text,
    descripcion text,
    tarifa text,
    cantidad_dias text,
    fecha_desde text,
    fecha_hasta text,
    monto_usd text,
    it_monto text,
    moneda text,
    proveedor text,
    factura_proveedor text,
    fecha_recepcion text,
    status_ops text,
    area text,
    ejecutivo text,
    recibido_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE servicio_adicional; Type: COMMENT; Schema: ingesta; Owner: -
--

COMMENT ON TABLE ingesta.servicio_adicional IS 'Facturación del puerto. Cada carga REEMPLAZA la anterior: enviar siempre el periodo completo.';


--
-- Name: tarifa; Type: TABLE; Schema: legado; Owner: -
--

CREATE TABLE legado.tarifa (
    id integer NOT NULL,
    codigo_rubro integer,
    concepto character varying NOT NULL,
    puerto character varying NOT NULL,
    tipo_carga character varying NOT NULL,
    tamano character varying NOT NULL,
    grupo_imo character(1),
    monto numeric NOT NULL,
    tipo_cobro character varying NOT NULL,
    disparador character varying,
    fecha_inicio date NOT NULL
);


--
-- Name: evento; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.evento (
    id bigint NOT NULL,
    liquidacion_id bigint,
    factura_id bigint,
    accion text NOT NULL,
    de_estado text,
    a_estado text,
    usuario text,
    perfil text,
    comentario text,
    en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: evento_id_seq; Type: SEQUENCE; Schema: liq; Owner: -
--

CREATE SEQUENCE liq.evento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: evento_id_seq; Type: SEQUENCE OWNED BY; Schema: liq; Owner: -
--

ALTER SEQUENCE liq.evento_id_seq OWNED BY liq.evento.id;


--
-- Name: factura; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.factura (
    id bigint NOT NULL,
    tipo text DEFAULT 'FACTURA'::text NOT NULL,
    numero text NOT NULL,
    referencia_id bigint,
    cliente_ruc bigint,
    cliente_razon text,
    fecha_emision date NOT NULL,
    moneda text DEFAULT 'USD'::text NOT NULL,
    neto numeric(12,2) NOT NULL,
    igv numeric(12,2) NOT NULL,
    total numeric(12,2) NOT NULL,
    estado text DEFAULT 'EMITIDA'::text NOT NULL,
    pagado_en date,
    anulado_motivo text,
    origen text DEFAULT 'MANUAL'::text NOT NULL,
    observacion text,
    registrado_por text,
    registrado_en timestamp with time zone DEFAULT now() NOT NULL,
    xml text,
    xml_hash text,
    fecha_vencimiento date,
    envio text,
    CONSTRAINT factura_estado_check CHECK ((estado = ANY (ARRAY['EMITIDA'::text, 'PAGADA'::text, 'ANULADA'::text]))),
    CONSTRAINT factura_origen_check CHECK ((origen = ANY (ARRAY['MANUAL'::text, 'IMPORTADO'::text, 'EMITIDO'::text]))),
    CONSTRAINT factura_tipo_check CHECK ((tipo = ANY (ARRAY['FACTURA'::text, 'NOTA_CREDITO'::text])))
);


--
-- Name: factura_id_seq; Type: SEQUENCE; Schema: liq; Owner: -
--

CREATE SEQUENCE liq.factura_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: factura_id_seq; Type: SEQUENCE OWNED BY; Schema: liq; Owner: -
--

ALTER SEQUENCE liq.factura_id_seq OWNED BY liq.factura.id;


--
-- Name: factura_liquidacion; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.factura_liquidacion (
    factura_id bigint NOT NULL,
    liquidacion_id bigint NOT NULL
);


--
-- Name: liquidacion_contenedor; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.liquidacion_contenedor (
    liquidacion_id bigint NOT NULL,
    contenedor text NOT NULL
);


--
-- Name: liquidacion_id_seq; Type: SEQUENCE; Schema: liq; Owner: -
--

CREATE SEQUENCE liq.liquidacion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: liquidacion_id_seq; Type: SEQUENCE OWNED BY; Schema: liq; Owner: -
--

ALTER SEQUENCE liq.liquidacion_id_seq OWNED BY liq.liquidacion.id;


--
-- Name: liquidacion_linea; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.liquidacion_linea (
    liquidacion_id bigint NOT NULL,
    item integer NOT NULL,
    codigo_rubro integer,
    concepto text NOT NULL,
    unidad_negocio text NOT NULL,
    origen text NOT NULL,
    tarifa numeric(12,2) NOT NULL,
    cantidad numeric(12,2) NOT NULL,
    neto numeric(12,2) NOT NULL,
    igv numeric(12,2) NOT NULL,
    total numeric(12,2) NOT NULL,
    moneda text DEFAULT 'USD'::text NOT NULL
);


--
-- Name: solicitante; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.solicitante (
    bl text NOT NULL,
    parte_id integer NOT NULL,
    motivo text,
    registrado_por text,
    registrado_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: TABLE solicitante; Type: COMMENT; Schema: liq; Owner: -
--

COMMENT ON TABLE liq.solicitante IS 'BL cuyo servicio lo solicitó otro cliente/agencia (no figura en la data del DT): se cotiza con su tarifa y se le factura.';


--
-- Name: uso_area_item; Type: TABLE; Schema: liq; Owner: -
--

CREATE TABLE liq.uso_area_item (
    servicio_id bigint NOT NULL,
    liquidacion_id bigint NOT NULL
);


--
-- Name: v_contenedor_pendiente; Type: VIEW; Schema: liq; Owner: -
--

CREATE VIEW liq.v_contenedor_pendiente AS
 SELECT bk AS bl,
    contenedor,
    cliente,
    ruc_cliente,
    tamano_cnt,
    clase_cnt,
    tipo_carga,
    operador_portuario,
    fecha_ingreso_balanza,
    (COALESCE(fecha_salida_balanza, CURRENT_DATE) - fecha_ingreso_balanza) AS dias_en_deposito,
    fecha_salida_balanza
   FROM dt.contenedor c
  WHERE (((tipo_servicio)::text = 'IMPO'::text) AND ((fecha_salida_balanza IS NULL) OR (fecha_salida_balanza >= (CURRENT_DATE - 30))) AND (NOT (EXISTS ( SELECT 1
           FROM liq.liquidacion l
          WHERE ((l.bl = (c.bk)::text) AND (l.contenedor = (c.contenedor)::text) AND (l.estado = ANY (ARRAY['EMITIDA'::text, 'EN_REVISION'::text, 'OBSERVADA'::text, 'FACTURADA'::text])))))));


--
-- Name: v_seguimiento; Type: VIEW; Schema: liq; Owner: -
--

CREATE VIEW liq.v_seguimiento AS
 WITH fl AS (
         SELECT fl.liquidacion_id,
            f_1.id AS factura_id,
            f_1.numero,
            f_1.moneda,
            f_1.fecha_emision,
            f_1.estado,
            f_1.pagado_en,
            f_1.total,
            f_1.registrado_en,
            liq.monto_en(l_1.*, f_1.moneda) AS propio,
            sum(liq.monto_en(l_1.*, f_1.moneda)) OVER (PARTITION BY f_1.id) AS base
           FROM ((liq.factura_liquidacion fl
             JOIN liq.factura f_1 ON ((f_1.id = fl.factura_id)))
             JOIN liq.liquidacion l_1 ON ((l_1.id = fl.liquidacion_id)))
          WHERE (f_1.tipo = 'FACTURA'::text)
        ), fac AS (
         SELECT fl.liquidacion_id,
            max(fl.factura_id) AS factura_id,
            string_agg(fl.numero, ' / '::text ORDER BY fl.moneda DESC, fl.factura_id) AS numero,
            max(fl.fecha_emision) AS fecha_emision,
                CASE
                    WHEN bool_and((fl.estado = 'ANULADA'::text)) THEN 'ANULADA'::text
                    WHEN bool_and((fl.estado = ANY (ARRAY['PAGADA'::text, 'ANULADA'::text]))) THEN 'PAGADA'::text
                    ELSE 'EMITIDA'::text
                END AS estado_factura,
            max(fl.pagado_en) AS pagado_en,
            max(fl.registrado_en) AS registrado_en,
            sum(
                CASE
                    WHEN (fl.base = (0)::numeric) THEN (0)::numeric
                    ELSE round(((fl.total * fl.propio) / fl.base), 2)
                END) FILTER (WHERE (fl.moneda = 'USD'::text)) AS fact_usd,
            sum(
                CASE
                    WHEN (fl.base = (0)::numeric) THEN (0)::numeric
                    ELSE round(((fl.total * fl.propio) / fl.base), 2)
                END) FILTER (WHERE (fl.moneda = 'PEN'::text)) AS fact_pen
           FROM fl
          GROUP BY fl.liquidacion_id
        )
 SELECT l.id,
    ('LQ-'::text || lpad((l.id)::text, 6, '0'::text)) AS codigo,
    l.tipo,
    l.origen,
    l.version,
    l.estado,
    COALESCE(l.facturar_ruc, c.ruc) AS cliente_ruc,
    COALESCE(l.facturar_razon, c.razon_social) AS cliente,
        CASE
            WHEN (c.tipo = 'AGENCIA'::text) THEN c.nombre_corto
            ELSE NULL::text
        END AS acuerdo_agencia,
    l.bl,
        CASE
            WHEN (l.tipo = 'FCL'::text) THEN l.contenedor
            ELSE NULL::text
        END AS contenedor,
    l.fecha_retiro,
    l.neto,
    l.igv,
    l.total,
    l.emitido_en,
    l.emitido_por,
    (((l.emitido_en AT TIME ZONE 'America/Lima'::text))::date - l.fecha_retiro) AS dias_retiro_a_emision,
    l.observado_motivo,
    ( SELECT count(*) AS count
           FROM (liq.evento e
             JOIN liq.liquidacion v ON ((v.id = e.liquidacion_id)))
          WHERE ((v.bl = l.bl) AND (v.contenedor = l.contenedor) AND (e.accion = 'OBSERVAR'::text))) AS veces_observada,
    f.numero AS factura,
    f.fecha_emision AS factura_fecha,
    f.estado_factura,
    f.pagado_en,
        CASE
            WHEN (f.factura_id IS NULL) THEN NULL::numeric
            WHEN (l.total = (0)::numeric) THEN (0)::numeric
            ELSE f.fact_usd
        END AS total_facturado,
        CASE
            WHEN ((f.factura_id IS NULL) OR ((l.total <> (0)::numeric) AND (f.fact_usd IS NULL))) THEN NULL::numeric
            ELSE (
            CASE
                WHEN (l.total = (0)::numeric) THEN (0)::numeric
                ELSE f.fact_usd
            END - l.total)
        END AS diferencia,
        CASE
            WHEN ((f.factura_id IS NOT NULL) AND (l.estado <> 'EN_REVISION'::text)) THEN GREATEST(0, (f.fecha_emision - ((l.emitido_en AT TIME ZONE 'America/Lima'::text))::date))
            ELSE NULL::integer
        END AS dias_atencion,
        CASE
            WHEN ((f.factura_id IS NOT NULL) AND (l.estado <> 'EN_REVISION'::text)) THEN round((EXTRACT(epoch FROM (f.registrado_en - l.emitido_en)) / 3600.0), 1)
            ELSE NULL::numeric
        END AS horas_atencion,
        CASE
            WHEN (l.estado = ANY (ARRAY['EMITIDA'::text, 'EN_REVISION'::text, 'OBSERVADA'::text])) THEN (CURRENT_DATE - ((l.emitido_en AT TIME ZONE 'America/Lima'::text))::date)
            ELSE NULL::integer
        END AS dias_pendiente,
    l.anulado_motivo,
    l.neto_pen,
    l.igv_pen,
    l.total_pen,
    f.fact_pen AS total_facturado_pen,
        CASE
            WHEN (f.fact_pen IS NOT NULL) THEN (f.fact_pen - l.total_pen)
            ELSE NULL::numeric
        END AS diferencia_pen
   FROM ((liq.liquidacion l
     JOIN core.cliente c ON ((c.id = l.cliente_id)))
     LEFT JOIN fac f ON ((f.liquidacion_id = l.id)))
  WHERE (l.estado <> 'REEMPLAZADA'::text);


--
-- Name: importacion; Type: TABLE; Schema: ops; Owner: -
--

CREATE TABLE ops.importacion (
    id integer NOT NULL,
    tipo text NOT NULL,
    archivo text,
    filas integer DEFAULT 0 NOT NULL,
    aceptadas integer DEFAULT 0 NOT NULL,
    rechazadas integer DEFAULT 0 NOT NULL,
    detalle jsonb DEFAULT '[]'::jsonb NOT NULL,
    creado_por text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL,
    procesadas integer DEFAULT 0 NOT NULL,
    repetidas integer DEFAULT 0 NOT NULL,
    CONSTRAINT importacion_tipo_check CHECK ((tipo = ANY (ARRAY['MOVILIZACIONES'::text, 'SERV_ADICIONALES'::text, 'PROGRAMACION'::text, 'DT'::text])))
);


--
-- Name: importacion_fila; Type: TABLE; Schema: ops; Owner: -
--

CREATE TABLE ops.importacion_fila (
    importacion_id integer NOT NULL,
    fila integer NOT NULL,
    datos jsonb NOT NULL
);


--
-- Name: importacion_id_seq; Type: SEQUENCE; Schema: ops; Owner: -
--

CREATE SEQUENCE ops.importacion_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: importacion_id_seq; Type: SEQUENCE OWNED BY; Schema: ops; Owner: -
--

ALTER SEQUENCE ops.importacion_id_seq OWNED BY ops.importacion.id;


--
-- Name: importacion_problema; Type: TABLE; Schema: ops; Owner: -
--

CREATE TABLE ops.importacion_problema (
    importacion_id integer NOT NULL,
    fila integer NOT NULL,
    contenedor text,
    motivo text NOT NULL
);


--
-- Name: movilizacion_id_seq; Type: SEQUENCE; Schema: ops; Owner: -
--

CREATE SEQUENCE ops.movilizacion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: movilizacion_id_seq; Type: SEQUENCE OWNED BY; Schema: ops; Owner: -
--

ALTER SEQUENCE ops.movilizacion_id_seq OWNED BY ops.movilizacion.id;


--
-- Name: programacion; Type: TABLE; Schema: ops; Owner: -
--

CREATE TABLE ops.programacion (
    id bigint NOT NULL,
    importacion_id integer,
    fila integer,
    cliente_id integer,
    semana integer,
    agencia text,
    regimen text,
    bl text,
    contenedor text NOT NULL,
    ap_reference text,
    shipment text,
    fecha_retiro date,
    fecha_devolucion date,
    dam text,
    almacen text,
    cita text,
    aforo text,
    linea text,
    depot text,
    observaciones text
);


--
-- Name: programacion_id_seq; Type: SEQUENCE; Schema: ops; Owner: -
--

CREATE SEQUENCE ops.programacion_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: programacion_id_seq; Type: SEQUENCE OWNED BY; Schema: ops; Owner: -
--

ALTER SEQUENCE ops.programacion_id_seq OWNED BY ops.programacion.id;


--
-- Name: servicio_adicional_id_seq; Type: SEQUENCE; Schema: ops; Owner: -
--

CREATE SEQUENCE ops.servicio_adicional_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: servicio_adicional_id_seq; Type: SEQUENCE OWNED BY; Schema: ops; Owner: -
--

ALTER SEQUENCE ops.servicio_adicional_id_seq OWNED BY ops.servicio_adicional.id;


--
-- Name: cs_periodo; Type: TABLE; Schema: tarifas; Owner: -
--

CREATE TABLE tarifas.cs_periodo (
    tarifario_id integer NOT NULL,
    periodo integer NOT NULL,
    dia_desde integer NOT NULL,
    dia_hasta integer,
    codigo_rubro integer DEFAULT 801 NOT NULL,
    tarifa_menor numeric(12,4) NOT NULL,
    tarifa_mayor numeric(12,4) NOT NULL
);


--
-- Name: imo_clase; Type: TABLE; Schema: tarifas; Owner: -
--

CREATE TABLE tarifas.imo_clase (
    clase character varying NOT NULL,
    grupo character(1) NOT NULL,
    CONSTRAINT imo_clase_grupo_check CHECK ((grupo = ANY (ARRAY['A'::bpchar, 'B'::bpchar, 'C'::bpchar])))
);


--
-- Name: naviera; Type: TABLE; Schema: tarifas; Owner: -
--

CREATE TABLE tarifas.naviera (
    codigo text NOT NULL,
    patrones text[] NOT NULL,
    orden integer DEFAULT 100 NOT NULL
);


--
-- Name: recupero_concepto; Type: TABLE; Schema: tarifas; Owner: -
--

CREATE TABLE tarifas.recupero_concepto (
    concepto text NOT NULL,
    tratamiento text NOT NULL,
    nota text,
    CONSTRAINT recupero_concepto_tratamiento_check CHECK ((tratamiento = ANY (ARRAY['CUBIERTO_TARIFA'::text, 'DISPARA_SINI'::text, 'REFACTURAR'::text, 'NO_APLICA'::text, 'STAND_BY'::text, 'LIQUIDACION_APARTE'::text])))
);


--
-- Name: regla; Type: TABLE; Schema: tarifas; Owner: -
--

CREATE TABLE tarifas.regla (
    id integer NOT NULL,
    tarifario_id integer NOT NULL,
    codigo_rubro integer,
    concepto text NOT NULL,
    unidad_negocio text DEFAULT 'DT'::text NOT NULL,
    puerto text DEFAULT 'TODOS'::text NOT NULL,
    tipo_carga text DEFAULT 'TODOS'::text NOT NULL,
    tamano text DEFAULT 'TODOS'::text NOT NULL,
    grupo_imo character(1),
    monto numeric(12,2) NOT NULL,
    unidad text DEFAULT 'CONTENEDOR'::text NOT NULL,
    disparador text NOT NULL,
    orden integer DEFAULT 100 NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    removible boolean DEFAULT false NOT NULL,
    sugerir_si text,
    pendiente text,
    origen_id integer,
    clase_cnt text DEFAULT 'TODOS'::text NOT NULL,
    linea text DEFAULT 'TODAS'::text NOT NULL,
    rango_tipo text,
    rango_desde numeric,
    rango_hasta numeric,
    CONSTRAINT regla_disparador_check CHECK ((disparador = ANY (ARRAY['SIEMPRE'::text, 'CONEXION'::text, 'DPW'::text, 'IMO'::text, 'IQBF'::text, 'CUADRILLA'::text, 'MONTACARGA'::text, 'MANIPULEO'::text, 'SINI'::text, 'ALMACENAJE'::text, 'RECUPERO_ADMIN'::text, 'MANUAL'::text, 'CS_INGRESO'::text, 'CS_TRANSPORTE'::text, 'CS_MONTACARGA'::text, 'CS_CUADRILLA'::text, 'PORCENTAJE'::text]))),
    CONSTRAINT regla_grupo_imo_check CHECK ((grupo_imo = ANY (ARRAY['A'::bpchar, 'B'::bpchar, 'C'::bpchar]))),
    CONSTRAINT regla_monto_check CHECK ((monto >= (0)::numeric)),
    CONSTRAINT regla_puerto_check CHECK ((puerto = ANY (ARRAY['APM'::text, 'DPW'::text, 'CHANCAY'::text, 'TODOS'::text]))),
    CONSTRAINT regla_rango_check CHECK ((((rango_tipo IS NULL) AND (rango_desde IS NULL) AND (rango_hasta IS NULL)) OR ((rango_tipo = ANY (ARRAY['DIAS'::text, 'PESO_BULTO_KG'::text])) AND (rango_desde IS NOT NULL) AND ((rango_hasta IS NULL) OR (rango_hasta >= rango_desde))))),
    CONSTRAINT regla_sugerir_si_check CHECK ((sugerir_si = 'DEPOT_PUERTO'::text)),
    CONSTRAINT regla_tamano_check CHECK ((tamano = ANY (ARRAY['20'::text, '40'::text, 'TODOS'::text]))),
    CONSTRAINT regla_tipo_carga_check CHECK ((tipo_carga = ANY (ARRAY['DRY'::text, 'RH'::text, 'IMO'::text, 'TODOS'::text]))),
    CONSTRAINT regla_unidad_check CHECK ((unidad = ANY (ARRAY['CONTENEDOR'::text, 'DIA'::text, 'EVENTO'::text, 'HORA'::text, 'NOCHE'::text, 'VUELTA'::text, 'BL'::text, 'PORCENTAJE'::text]))),
    CONSTRAINT regla_unidad_negocio_check CHECK ((unidad_negocio = ANY (ARRAY['DT'::text, 'INLAND'::text])))
);


--
-- Name: COLUMN regla.linea; Type: COMMENT; Schema: tarifas; Owner: -
--

COMMENT ON COLUMN tarifas.regla.linea IS 'Naviera a la que aplica (código de tarifas.naviera) o TODAS';


--
-- Name: COLUMN regla.rango_tipo; Type: COMMENT; Schema: tarifas; Owner: -
--

COMMENT ON COLUMN tarifas.regla.rango_tipo IS 'DIAS: cobra solo los días dentro del rango (automático). PESO_BULTO_KG: el ejecutivo elige el rango';


--
-- Name: regla_id_seq; Type: SEQUENCE; Schema: tarifas; Owner: -
--

CREATE SEQUENCE tarifas.regla_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: regla_id_seq; Type: SEQUENCE OWNED BY; Schema: tarifas; Owner: -
--

ALTER SEQUENCE tarifas.regla_id_seq OWNED BY tarifas.regla.id;


--
-- Name: tarifario_id_seq; Type: SEQUENCE; Schema: tarifas; Owner: -
--

CREATE SEQUENCE tarifas.tarifario_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: tarifario_id_seq; Type: SEQUENCE OWNED BY; Schema: tarifas; Owner: -
--

ALTER SEQUENCE tarifas.tarifario_id_seq OWNED BY tarifas.tarifario.id;


--
-- Name: acceso_cliente; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.acceso_cliente (
    id integer NOT NULL,
    cliente_id integer NOT NULL,
    nombre text NOT NULL,
    clave_hash text NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    creado_por text,
    creado_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: acceso_cliente_id_seq; Type: SEQUENCE; Schema: tr; Owner: -
--

CREATE SEQUENCE tr.acceso_cliente_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: acceso_cliente_id_seq; Type: SEQUENCE OWNED BY; Schema: tr; Owner: -
--

ALTER SEQUENCE tr.acceso_cliente_id_seq OWNED BY tr.acceso_cliente.id;


--
-- Name: cupo; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.cupo (
    fecha date NOT NULL,
    operacion text NOT NULL,
    turno text NOT NULL,
    cupo integer NOT NULL,
    actualizado_por text,
    actualizado_en timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cupo_cupo_check CHECK ((cupo >= 0))
);


--
-- Name: deposito; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.deposito (
    codigo text NOT NULL,
    activo boolean DEFAULT true NOT NULL
);


--
-- Name: direccion; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.direccion (
    id integer NOT NULL,
    cliente_id integer NOT NULL,
    nombre text DEFAULT ''::text NOT NULL,
    direccion text NOT NULL,
    zona text NOT NULL,
    activo boolean DEFAULT true NOT NULL,
    creado_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: direccion_id_seq; Type: SEQUENCE; Schema: tr; Owner: -
--

CREATE SEQUENCE tr.direccion_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: direccion_id_seq; Type: SEQUENCE OWNED BY; Schema: tr; Owner: -
--

ALTER SEQUENCE tr.direccion_id_seq OWNED BY tr.direccion.id;


--
-- Name: evento; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.evento (
    id bigint NOT NULL,
    servicio_id integer NOT NULL,
    estado text NOT NULL,
    momento timestamp with time zone DEFAULT now() NOT NULL,
    usuario text,
    nota text,
    registrado_en timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: evento_id_seq; Type: SEQUENCE; Schema: tr; Owner: -
--

CREATE SEQUENCE tr.evento_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: evento_id_seq; Type: SEQUENCE OWNED BY; Schema: tr; Owner: -
--

ALTER SEQUENCE tr.evento_id_seq OWNED BY tr.evento.id;


--
-- Name: servicio_id_seq; Type: SEQUENCE; Schema: tr; Owner: -
--

CREATE SEQUENCE tr.servicio_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: servicio_id_seq; Type: SEQUENCE OWNED BY; Schema: tr; Owner: -
--

ALTER SEQUENCE tr.servicio_id_seq OWNED BY tr.servicio.id;


--
-- Name: turno; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.turno (
    operacion text NOT NULL,
    turno text NOT NULL,
    orden integer NOT NULL,
    cupo_base integer NOT NULL,
    CONSTRAINT turno_cupo_base_check CHECK ((cupo_base >= 0)),
    CONSTRAINT turno_operacion_check CHECK ((operacion = ANY (ARRAY['IMPO'::text, 'EXPO'::text])))
);


--
-- Name: v_servicio; Type: VIEW; Schema: tr; Owner: -
--

CREATE VIEW tr.v_servicio AS
 SELECT s.id,
    s.operacion,
    s.bk,
    s.contenedor,
    s.cliente_id,
    s.naviera,
    s.tamano,
    s.tipo_carga,
    s.direccion_id,
    s.zona,
    s.fecha_cita,
    s.turno,
    s.deposito_retiro,
    s.deposito_entrega,
    s.fecha_sobreestadia,
    s.resguardo,
    s.facturar_a,
    s.referencia,
    s.comentarios,
    s.estado,
    s.sobre_cupo,
    s.placa,
    s.conductor,
    s.fuente,
    s.origen,
    s.registrado_por,
    s.creado_en,
    s.actualizado_en,
    k.razon_social AS cliente,
    k.ruc,
    d.direccion,
    d.nombre AS direccion_nombre,
    h.asignado,
    h.retirado,
    h.en_planta,
    h.salio_planta,
    h.entregado,
        CASE
            WHEN ((h.en_planta IS NOT NULL) AND (h.salio_planta IS NOT NULL)) THEN round((EXTRACT(epoch FROM (h.salio_planta - h.en_planta)) / 3600.0), 2)
            ELSE NULL::numeric
        END AS horas_en_planta,
        CASE
            WHEN (s.fecha_sobreestadia IS NOT NULL) THEN (s.fecha_sobreestadia - COALESCE((h.entregado)::date, CURRENT_DATE))
            ELSE NULL::integer
        END AS dias_a_sobreestadia
   FROM (((tr.servicio s
     JOIN core.cliente k ON ((k.id = s.cliente_id)))
     JOIN tr.direccion d ON ((d.id = s.direccion_id)))
     LEFT JOIN LATERAL ( SELECT max(e.momento) FILTER (WHERE (e.estado = 'ASIGNADO'::text)) AS asignado,
            max(e.momento) FILTER (WHERE (e.estado = 'RETIRADO'::text)) AS retirado,
            max(e.momento) FILTER (WHERE (e.estado = 'EN_PLANTA'::text)) AS en_planta,
            max(e.momento) FILTER (WHERE (e.estado = 'SALIO_PLANTA'::text)) AS salio_planta,
            max(e.momento) FILTER (WHERE (e.estado = 'ENTREGADO'::text)) AS entregado
           FROM tr.evento e
          WHERE (e.servicio_id = s.id)) h ON (true));


--
-- Name: v_atrasados; Type: VIEW; Schema: tr; Owner: -
--

CREATE VIEW tr.v_atrasados AS
 SELECT id,
    operacion,
    bk,
    contenedor,
    cliente_id,
    naviera,
    tamano,
    tipo_carga,
    direccion_id,
    zona,
    fecha_cita,
    turno,
    deposito_retiro,
    deposito_entrega,
    fecha_sobreestadia,
    resguardo,
    facturar_a,
    referencia,
    comentarios,
    estado,
    sobre_cupo,
    placa,
    conductor,
    fuente,
    origen,
    registrado_por,
    creado_en,
    actualizado_en,
    cliente,
    ruc,
    direccion,
    direccion_nombre,
    asignado,
    retirado,
    en_planta,
    salio_planta,
    entregado,
    horas_en_planta,
    dias_a_sobreestadia,
    ((timezone('America/Lima'::text, now()))::date - fecha_cita) AS dias_atraso,
        CASE
            WHEN (estado = ANY (ARRAY['POR_CONFIRMAR'::text, 'REGISTRADO'::text])) THEN 'Cita pasada sin unidad asignada'::text
            WHEN (estado = 'ASIGNADO'::text) THEN 'Cita pasada sin retiro registrado'::text
            ELSE 'Exportación sin entrega registrada'::text
        END AS motivo
   FROM tr.v_servicio v
  WHERE ((fecha_cita < (timezone('America/Lima'::text, now()))::date) AND ((estado = ANY (ARRAY['POR_CONFIRMAR'::text, 'REGISTRADO'::text, 'ASIGNADO'::text])) OR ((operacion = 'EXPO'::text) AND (estado = ANY (ARRAY['RETIRADO'::text, 'EN_PLANTA'::text, 'SALIO_PLANTA'::text])))));


--
-- Name: v_vacios_pendientes; Type: VIEW; Schema: tr; Owner: -
--

CREATE VIEW tr.v_vacios_pendientes AS
 SELECT id,
    operacion,
    bk,
    contenedor,
    cliente_id,
    naviera,
    tamano,
    tipo_carga,
    direccion_id,
    zona,
    fecha_cita,
    turno,
    deposito_retiro,
    deposito_entrega,
    fecha_sobreestadia,
    resguardo,
    facturar_a,
    referencia,
    comentarios,
    estado,
    sobre_cupo,
    placa,
    conductor,
    fuente,
    origen,
    registrado_por,
    creado_en,
    actualizado_en,
    cliente,
    ruc,
    direccion,
    direccion_nombre,
    asignado,
    retirado,
    en_planta,
    salio_planta,
    entregado,
    horas_en_planta,
    dias_a_sobreestadia,
        CASE
            WHEN (dias_a_sobreestadia < 0) THEN 'VENCIDO'::text
            WHEN (dias_a_sobreestadia <= 1) THEN 'POR_VENCER'::text
            ELSE 'EN_PLAZO'::text
        END AS semaforo
   FROM tr.v_servicio v
  WHERE ((operacion = 'IMPO'::text) AND (estado = ANY (ARRAY['RETIRADO'::text, 'EN_PLANTA'::text, 'SALIO_PLANTA'::text])));


--
-- Name: zona; Type: TABLE; Schema: tr; Owner: -
--

CREATE TABLE tr.zona (
    codigo text NOT NULL,
    activo boolean DEFAULT true NOT NULL
);


--
-- Name: cliente id; Type: DEFAULT; Schema: core; Owner: -
--

ALTER TABLE ONLY core.cliente ALTER COLUMN id SET DEFAULT nextval('core.cliente_id_seq'::regclass);


--
-- Name: intento_acceso id; Type: DEFAULT; Schema: core; Owner: -
--

ALTER TABLE ONLY core.intento_acceso ALTER COLUMN id SET DEFAULT nextval('core.intento_acceso_id_seq'::regclass);


--
-- Name: carga id; Type: DEFAULT; Schema: cs; Owner: -
--

ALTER TABLE ONLY cs.carga ALTER COLUMN id SET DEFAULT nextval('cs.carga_id_seq'::regclass);


--
-- Name: evento id; Type: DEFAULT; Schema: cs; Owner: -
--

ALTER TABLE ONLY cs.evento ALTER COLUMN id SET DEFAULT nextval('cs.evento_id_seq'::regclass);


--
-- Name: sugerencia id; Type: DEFAULT; Schema: demo; Owner: -
--

ALTER TABLE ONLY demo.sugerencia ALTER COLUMN id SET DEFAULT nextval('demo.sugerencia_id_seq'::regclass);


--
-- Name: evento id; Type: DEFAULT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.evento ALTER COLUMN id SET DEFAULT nextval('liq.evento_id_seq'::regclass);


--
-- Name: factura id; Type: DEFAULT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.factura ALTER COLUMN id SET DEFAULT nextval('liq.factura_id_seq'::regclass);


--
-- Name: liquidacion id; Type: DEFAULT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion ALTER COLUMN id SET DEFAULT nextval('liq.liquidacion_id_seq'::regclass);


--
-- Name: importacion id; Type: DEFAULT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.importacion ALTER COLUMN id SET DEFAULT nextval('ops.importacion_id_seq'::regclass);


--
-- Name: movilizacion id; Type: DEFAULT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.movilizacion ALTER COLUMN id SET DEFAULT nextval('ops.movilizacion_id_seq'::regclass);


--
-- Name: programacion id; Type: DEFAULT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.programacion ALTER COLUMN id SET DEFAULT nextval('ops.programacion_id_seq'::regclass);


--
-- Name: servicio_adicional id; Type: DEFAULT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.servicio_adicional ALTER COLUMN id SET DEFAULT nextval('ops.servicio_adicional_id_seq'::regclass);


--
-- Name: regla id; Type: DEFAULT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.regla ALTER COLUMN id SET DEFAULT nextval('tarifas.regla_id_seq'::regclass);


--
-- Name: tarifario id; Type: DEFAULT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.tarifario ALTER COLUMN id SET DEFAULT nextval('tarifas.tarifario_id_seq'::regclass);


--
-- Name: acceso_cliente id; Type: DEFAULT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.acceso_cliente ALTER COLUMN id SET DEFAULT nextval('tr.acceso_cliente_id_seq'::regclass);


--
-- Name: direccion id; Type: DEFAULT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.direccion ALTER COLUMN id SET DEFAULT nextval('tr.direccion_id_seq'::regclass);


--
-- Name: evento id; Type: DEFAULT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.evento ALTER COLUMN id SET DEFAULT nextval('tr.evento_id_seq'::regclass);


--
-- Name: servicio id; Type: DEFAULT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio ALTER COLUMN id SET DEFAULT nextval('tr.servicio_id_seq'::regclass);


--
-- Data for Name: cliente; Type: TABLE DATA; Schema: core; Owner: -
--

COPY core.cliente (id, ruc, razon_social, nombre_corto, alias, activo, creado_en, tipo) FROM stdin;
1	20220476244	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA	{"DISTRIBUIDORA BUENAVENTURA S.A.C.","DISTRIBUIDORA BUENAVENTURA"}	t	2026-11-19 22:36:15.263474+00	CLIENTE
2	20107477064	AGENCIA DE ADUANAS ALFA S.A.C.	AGENCIA DE ADUANAS ALFA	{"AGENCIA DE ADUANAS ALFA S.A.C.","AGENCIA DE ADUANAS ALFA"}	t	2026-11-23 15:59:37.031352+00	AGENCIA
3	20285593361	IMPORTADORA SANTA ROSA S.A.	IMPORTADORA SANTA ROSA	{"IMPORTADORA SANTA ROSA S.A.","IMPORTADORA SANTA ROSA"}	t	2026-12-02 16:03:44.94568+00	CLIENTE
4	20510463928	TEXTILES LA ESPERANZA S.A.	TEXTILES LA ESPERANZA	{"TEXTILES LA ESPERANZA S.A.","TEXTILES LA ESPERANZA"}	t	2026-12-02 16:07:57.269593+00	CLIENTE
5	20040805428	INDUSTRIAS LA CUMBRE S.A.C.	INDUSTRIAS LA CUMBRE	{"INDUSTRIAS LA CUMBRE S.A.C.","INDUSTRIAS LA CUMBRE"}	t	2026-12-02 16:07:57.841234+00	CLIENTE
6	20099986612	DISTRIBUIDORA SAN MARTIN S.A.C.	DISTRIBUIDORA SAN MARTIN	{"DISTRIBUIDORA SAN MARTIN S.A.C.","DISTRIBUIDORA SAN MARTIN"}	t	2026-12-02 16:07:57.91893+00	CLIENTE
7	20207148751	AGENCIA DE ADUANAS BETA S.A.C.	AGENCIA DE ADUANAS BETA	{"AGENCIA DE ADUANAS BETA S.A.C.","AGENCIA DE ADUANAS BETA"}	t	2026-12-02 16:07:58.043733+00	AGENCIA
8	20462522551	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES	{"COMERCIALIZADORA LOS ANDES S.A.C.","COMERCIALIZADORA LOS ANDES"}	t	2026-12-02 16:07:58.096448+00	CLIENTE
9	20629979388	AGENCIA DE ADUANAS GAMMA S.A.C.	AGENCIA DE ADUANAS GAMMA	{"AGENCIA DE ADUANAS GAMMA S.A.C.","AGENCIA DE ADUANAS GAMMA"}	t	2026-12-02 16:07:58.1743+00	AGENCIA
14	20661709651	CORPORACION MIRAFLORES S.A.C.	CORPORACION MIRAFLORES	{"CORPORACION MIRAFLORES S.A.C.","CORPORACION MIRAFLORES"}	t	2026-12-02 20:35:42.066548+00	CLIENTE
15	20648741511	IMPORTADORA BELLAVISTA S.A.C.	IMPORTADORA BELLAVISTA	{"IMPORTADORA BELLAVISTA S.A.C.","IMPORTADORA BELLAVISTA"}	t	2026-12-02 20:41:55.580331+00	CLIENTE
16	20534301198	IMPORTADORA DEL NORTE S.A.C.	IMPORTADORA DEL NORTE	{"IMPORTADORA DEL NORTE S.A.C.","IMPORTADORA DEL NORTE"}	t	2026-12-02 22:38:54.36433+00	CLIENTE
17	20236802711	COMERCIALIZADORA ORIENTE S.A.C.	COMERCIALIZADORA ORIENTE	{"COMERCIALIZADORA ORIENTE S.A.C.","COMERCIALIZADORA ORIENTE"}	t	2026-12-02 22:38:54.865771+00	CLIENTE
13	20130121676	EXPORTADORA EL PACIFICO S.A.	EXPORTADORA EL PACIFICO	{"EXPORTADORA EL PACIFICO S.A.","EXPORTADORA EL PACIFICO"}	t	2026-12-02 20:35:41.381492+00	CLIENTE
\.


--
-- Data for Name: intento_acceso; Type: TABLE DATA; Schema: core; Owner: -
--

COPY core.intento_acceso (id, ip, en) FROM stdin;
\.


--
-- Data for Name: parametro; Type: TABLE DATA; Schema: core; Owner: -
--

COPY core.parametro (clave, valor, descripcion) FROM stdin;
IGV	0.18	Tasa de IGV aplicada a cada línea
CARGA_MANUAL	1	1 = se pueden subir archivos en /cargar; 0 = la data llega solo por la bandeja ingesta.* (conexión directa de TI)
\.


--
-- Data for Name: carga; Type: TABLE DATA; Schema: cs; Owner: -
--

COPY cs.carga (id, cliente_id, bl, modalidad, cobra_almacenaje, nave, orden_servicio, bultos, unidad_bulto, peso_kg, m2, ubicacion, fecha_ingreso, horas_montacarga, horas_cuadrilla, observacion, fecha_salida, motivo_salida, detalle_salida, creado_por, creado_en) FROM stdin;
1	1	00CLO76057772.0	ALMACEN	t	S.BEAUTY	322348	28.00	CRTS	194.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
2	1	00CLO71007733.3	ALMACEN	t	YM UTILITY	328046	1.00	CRTS	17.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
3	1	1207-7969-379.735.3	ALMACEN	t	CONCORD	326899	21.00	CRTS	279.00	\N	TRIU9168560 40'	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
4	1	CVR7379428.3	ALMACEN	t	EVER LEGEND	321815	43.00	CRTS	163.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
5	1	CVR7379135.3	ALMACEN	t	EVER ENVOY	321297	11.00	CRTS	49.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
6	1	CVR7379196.3	ALMACEN	t	EVER ENVOY	321297	5.00	CRTS	50.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
7	1	CVR7379873.3	ALMACEN	t	XIN YA ZHOU	321215	44.00	CRTS	88.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
8	1	CVR7379863.3	ALMACEN	t	XIN YA ZHOU	321215	1.00	CRTS	5.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
9	1	CVR7379258.3	ALMACEN	t	EVER LEARNED	321151	9.00	CRTS	31.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
10	1	CVR7374635.3	ALMACEN	t	ALGOL	328350	32.00	CRTS	304.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
11	1	CVR7374225.3	ALMACEN	t	HO CHI MINH	328044	2.00	CRTS	3.15	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
12	1	CVR7371322.3	ALMACEN	t	ANTHEAY	328926	48.00	CRTS	273.00	\N	NYKU5505268 40'	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
13	1	CVR7371018.0	ALMACEN	t	TUTICORIN	328494	10.00	CRTS	66.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
14	1	CVR7371910.5	ALMACEN	t	ERVING	328465	27.00	CRTS	121.50	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
15	1	CVR7371209.3	ALMACEN	t	EVER LUCID	328631	40.00	CRTS	176.00	\N	NYKU5505268 40'	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
16	1	SAL7777307.3	ALMACEN	t	ARKANSAS	326951	9.00	CRTS	77.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
17	1	SAL7777582.3	ALMACEN	t	WAN HAI	326638	4.00	CRTS	55.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
18	1	SUDU05SVC777830X.3	ALMACEN	t	MSK BRATAN	322031	1.00	CRTS	8.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
19	1	SUDU05SVC777835X.3	ALMACEN	t	MSK BRATAN	322031	84.00	CRTS	316.00	\N	TGHU7336020 40'	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
20	1	SUDU05SVC777835X.0	ALMACEN	t	MSK BRATAN	322031	28.00	CRTS	84.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
21	1	YYZ033542100.3	ALMACEN	t	V.EXPRESS	321548	42.00	CRTS	165.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
22	1	YYZ007770465.3	ALMACEN	t	C C ARKANSAS	321107	22.00	CRTS	86.00	\N	ALMACEN	\N	0.00	0.00	\N	\N	\N	\N	Ana Torres	2026-11-22 03:06:15.627631+00
23	1	00CLO79057778.0	ALMACEN	t	COYAIQUE	322777	27.00	CRTS	99.90	\N	ALMACEN	\N	0.00	0.00	\N	2026-07-16	DESTRUCCION_SUNAT	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
24	1	00CLO79057778.5	ALMACEN	t	COYHAIQUE	322777	28.00	CRTS	346.50	\N	NYKU5505268 40'	\N	0.00	0.00	\N	2026-07-16	DESTRUCCION_SUNAT	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
25	1	00CLO37007772.3	ALMACEN	t	MSC ANTONELLA	328986	505.00	CRTS	7235.00	\N	TGHU7336020 40'	\N	0.00	0.00	\N	2026-07-16	DESTRUCCION_SUNAT	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
26	1	1207-7969-371.734.3	ALMACEN	t	C.CHENNAI	321742	6.00	CRTS	131.00	\N	GAZU6204285 40'	\N	0.00	0.00	\N	2026-07-16	DESTRUCCION_SUNAT	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
27	1	CVR7379362.0	ALMACEN	t	EVER LEGEND	321649	6.00	CRTS	66.00	\N	ALMACEN	\N	0.00	0.00	\N	2026-07-16	DESTRUCCION_SUNAT	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
28	1	CVR7379278.0	ALMACEN	t	EVER LIVEN	321170	21.00	CRTS	231.00	\N	ALMACEN	\N	0.00	0.00	\N	2026-07-16	DESTRUCCION_SUNAT	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
29	1	CVR7378350.3	ALMACEN	t	HO CHI MINH	328692	17.00	CRTS	107.95	\N	ALMACEN	\N	0.00	0.00	\N	2026-07-08	ADJUDICACION_SUNAT	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
30	1	CRT-DEMO-30	DEPOSITO_SIMPLE	f	VIA TERRESTRE	070275	42.00	PALETAS	\N	50.40	ALMACEN	2026-11-04	3.00	3.00	\N	2026-11-18	RETIRO	Salida registrada	Ana Torres	2026-11-22 03:06:15.627631+00
\.


--
-- Data for Name: evento; Type: TABLE DATA; Schema: cs; Owner: -
--

COPY cs.evento (id, carga_id, tipo, detalle, usuario, en) FROM stdin;
\.


--
-- Data for Name: sugerencia; Type: TABLE DATA; Schema: demo; Owner: -
--

COPY demo.sugerencia (id, operacion, bl, contenedores, cliente, agencia, fecha, nota) FROM stdin;
1	EXPO	012684870	{MRSU0574638,MRSU1167299}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
2	EXPO	01572066	{HLBU6533573,SEKU1490462}	CORPORACION MIRAFLORES S.A.C.	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N
3	EXPO	04979445	{HAMU3732308,SEKU6755939}	COMERCIALIZADORA CRUZ DEL SUR S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	\N	\N
4	EXPO	087031876	{HASU5934059,MRKU7361056}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
5	EXPO	087552532	{CAAU8594340,GCXU6579994,MRSU5815466}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
6	EXPO	34255863	{FANU5371470,HLBU1879075,HLBU9502637}	CORPORACION MIRAFLORES S.A.C.	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N
7	EXPO	55650611	{FANU4587232,HAMU2967817,HLBU2854929}	CORPORACION MIRAFLORES S.A.C.	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N
8	EXPO	6910776017	{CCLU7489750,CSLU6123601,OOCU8017382}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
9	EXPO	6910874517	{CSNU1741498,OOCU5548235,OOCU5627735}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
10	EXPO	EBKG32911153	{GAOU7463353,MSMU7096844}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
11	EXPO	EBKG38263063	{MSBU5122447,MSBU8306849}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
12	EXPO	EBKG38263095	{CAAU9947150,MSNU7238813,UETU7593276}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
13	EXPO	LIMG00207277	{BEAU5303732,TRHU7929223}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
14	EXPO	LIMG00232577	{ONEU5335338,ONEU5841634}	EXPORTADORA EL PACIFICO S.A.	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N
15	EXPO	LIMG32205977	{GCXU2515728,ONEU2016595}	INDUSTRIAS SAN MIGUEL S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	\N	\N
16	IMPO	3711560520	{MIEU3496536,MRSU2305690,MRSU9728101}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-11-07	\N
17	IMPO	3711641424	{GAOU7653498,MRSU0382492,MRSU6809149}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-11-27	\N
18	IMPO	3711641427	{MRSU2231290,MRSU2386326,UETU8142929}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-10-31	\N
19	IMPO	3711641675	{FANU3992122,HAMU9405257,TLLU2513251}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-11-26	\N
20	IMPO	3711648366	{FANU3593570,HAMU2911654}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-11-02	\N
21	IMPO	CHN5284925	{TCNU2624399,TIIU4338114}	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-22	\N
22	IMPO	CLO7753151	{BMOU5498599,HLBU2831950,HLXU8621433}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-11-19	\N
23	IMPO	CLO7753152	{EITU8066630,EITU8210809}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-11-18	\N
24	IMPO	CLO7753914	{BEAU4657840,HLBU2456355,UACU6066316}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-10-20	\N
25	IMPO	CLO7753919	{FANU1813130,NIDU7218989,TXGU6226349}	IMPORTADORA SANTA ROSA S.A.	AGENCIA DE ADUANAS THETA S.A.C.	2026-10-27	\N
26	IMPO	COSU6961902407	{FBIU5311683,OERU4320341}	EXPORTADORA BELLAVISTA S.A.C.	AGENCIA DE ADUANAS ALFA S.A.C.	2026-11-14	\N
27	IMPO	DE0BRE777754435	{FCIU6287290,TGBU5242701}	TEXTILES LA ESPERANZA S.A.	AGENCIA DE ADUANAS KAPPA S.A.C.	2026-11-11	\N
28	IMPO	DE0BRE777754979	{CAIU3375640,HLBU2641245}	TEXTILES LA ESPERANZA S.A.	AGENCIA DE ADUANAS KAPPA S.A.C.	2026-11-04	\N
29	IMPO	EGLV397670214520	{EGSU0259298,EGSU6629614,EGSU6634138}	IMPORTADORA DEL NORTE S.A.C.	AGENCIA DE ADUANAS EPSILON S.A.C.	2026-11-25	\N
30	IMPO	EGLV397670214593	{EMCU0041840,EMCU0135662}	IMPORTADORA DEL NORTE S.A.C.	AGENCIA DE ADUANAS EPSILON S.A.C.	2026-11-25	\N
31	IMPO	EGLV397670483491	{EITU0546546,EITU9534037,EMCU6071919}	IMPORTADORA DEL NORTE S.A.C.	AGENCIA DE ADUANAS EPSILON S.A.C.	2026-10-21	\N
32	IMPO	HLCUGY5063737277	{FFAU8424651,TCNU3760661}	COMERCIALIZADORA LOS ANDES S.A.C.	AGENCIA DE ADUANAS ZETA S.A.C.	2026-11-11	\N
33	IMPO	JHNB0673462	{TCLU3130881,TCLU5035271}	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-02	\N
34	IMPO	LZSK070672584	{MRKU4391709,MSKU1085137}	IMPORTADORA BELLAVISTA S.A.C.	AGENCIA DE ADUANAS IOTA S.A.C.	2026-11-24	\N
35	IMPO	LZSK070678078	{MRSU3829959,MRSU5780760}	IMPORTADORA BELLAVISTA S.A.C.	AGENCIA DE ADUANAS IOTA S.A.C.	2026-10-25	\N
36	IMPO	LZSK070678911	{MRKU9243221,MRSU3432468}	IMPORTADORA BELLAVISTA S.A.C.	AGENCIA DE ADUANAS IOTA S.A.C.	2026-10-24	\N
37	IMPO	MAEU011952758	{MRSU1296660,MRSU7678700}	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-19	\N
38	IMPO	MAEU014117860	{MRKU4136719,MRKU9997710,MRSU8117366}	NEGOCIACIONES SANTA CLARA S.A.C.	AGENCIA DE ADUANAS BETA S.A.C.	2026-11-03	\N
39	IMPO	MAEU014674010	{MRKU2623050,MTSU1625918}	NEGOCIACIONES ANDINA S.A.C.	AGENCIA DE ADUANAS BETA S.A.C.	2026-11-25	\N
40	IMPO	MAEU014674029	{MRSU2456110,MRSU2616012,MRSU2851095}	IMPORTADORA LOS PINOS S.A.C.	AGENCIA DE ADUANAS BETA S.A.C.	2026-11-25	\N
41	IMPO	MAEU014922093	{MIEU3362650,MRSU4208128}	NEGOCIACIONES LOS JARDINES S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-10-25	\N
42	IMPO	MAEU014922849	{MRKU4096489,MSKU0986845,TGHU8493636}	NEGOCIACIONES LOS JARDINES S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-10-25	\N
43	IMPO	MAEU019601743	{MRSU4930850,TGBU6760500}	CORPORACION EL MIRADOR S.A.C.	AGENCIA DE ADUANAS ALFA S.A.C.	2026-11-05	\N
44	IMPO	MDE7755551	{FFAU7217726,OOCU7545512}	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-10	\N
45	IMPO	MEDUAFV06284	{MSMU4904091,MSNU1718353}	NEGOCIACIONES LA UNION S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-13	\N
46	IMPO	NSHEC067269390	{EGSU9705723,TXGU6817444}	DISTRIBUIDORA LOS OLIVOS S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-25	\N
47	IMPO	PRUMI0673194	{CAXU1563830,MAEU6454883}	DISTRIBUIDORA LA ESPERANZA S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-05	\N
48	IMPO	SDB73S415547	{MEDU3549403,SEKU1304974}	INDUSTRIAS LA CUMBRE S.A.C.	AGENCIA DE ADUANAS OMICRON S.A.C.	2026-11-22	\N
49	IMPO	SDB73S417304	{MEDU5485606,MEDU9493575,MSMU3861816}	INDUSTRIAS LA CUMBRE S.A.C.	AGENCIA DE ADUANAS OMICRON S.A.C.	2026-09-15	\N
50	IMPO	SDB73S418640	{MSGU1135336,MSNU2633369,UETU7316306}	INDUSTRIAS LA CUMBRE S.A.C.	\N	2026-12-05	\N
51	IMPO	SMX06C37342	{FANU1339130,HLBU3447912}	COMERCIALIZADORA LOS ANDES S.A.C.	AGENCIA DE ADUANAS ZETA S.A.C.	2026-10-28	\N
52	IMPO	SMX06C37360	{CAIU3875219,HLBU4012750}	COMERCIALIZADORA LOS ANDES S.A.C.	AGENCIA DE ADUANAS ZETA S.A.C.	2026-10-28	\N
53	IMPO	SMX06C37363	{CAAU2113108,HLBU2342291}	COMERCIALIZADORA LOS ANDES S.A.C.	AGENCIA DE ADUANAS ZETA S.A.C.	2026-10-29	\N
54	IMPO	SMX06C37367	{HLXU1250095,TGBU2623392}	COMERCIALIZADORA LOS ANDES S.A.C.	AGENCIA DE ADUANAS ZETA S.A.C.	2026-10-29	\N
55	IMPO	TAOG67985177	{BSIU8073248,GCXU5067988,PCIU9199001}	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-12-03	\N
56	IMPO	TJN3733797	{CMAU0569394,GLDU9558801,TCKU3563565}	DISTRIBUIDORA BUENAVENTURA S.A.C.	AGENCIA DE ADUANAS DELTA S.A.C.	2026-11-30	\N
57	IMPO	TJN7124150	{CAIU3855280,ECMU2875903,TEMU1078673}	DISTRIBUIDORA BUENAVENTURA S.A.C.	AGENCIA DE ADUANAS DELTA S.A.C.	2026-11-11	\N
58	IMPO	WLC67203313	{GESU9195607,SZLU9082532}	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	2026-11-08	\N
\.


--
-- Data for Name: contenedor; Type: TABLE DATA; Schema: dt; Owner: -
--

COPY dt.contenedor (tipo_servicio, bk, orden_servicio, cod_linea, linea_maritima, codigo_nave, nave, numero_viaje, cod_agen_maritimo, agente_maritimo, cod_agencia, agencia_aduana, ruc_agencia_aduana, codigo_puerto_destino, puerto_destino, codigo_puerto_origen, puerto_origen, sede, lugar_llenado, contenedor, clase_cnt, tamano_cnt, isotype, condicion_cnt, tipo_carga, clase_imo, fecha_ingreso_balanza, hora_ingreso_balanza, cliente, ruc_cliente, mercaderia, operador_portuario, conexion, temperatura, tipo_inspeccion, zona, balancero, guia_ingreso, nro_mercaderia, fecha_salida_balanza, hora_salida_balanza, bl_padre, tipo_mercaderia, ejecutivo_atc, unidad_operacion, fuente, actualizado_en, iqbf) FROM stdin;
IMPO	XIA3282099	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	FFAU4896578	HC	40	40HC	FCL	DRY	\N	2026-11-18	16:34:43	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	09:13:04	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	011386749	548978	7722	MAERSK	R00085	MAERKS JALAN	2652	5059	MERCATOR PERU - OPER.LOG. SAC	8185	AGENCIA DE ADUANAS DELTA S.A.C.	20418983133	CNFZH	FUZHOU	PECLL	CALLAO	CALLAO	C	GCXU9704390	HC	40	40HC	FCL	DRY	\N	2026-10-22	03:35:18	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	aforo + senasa	B14	Luis Paredes	617595	15	\N	\N	\N	\N	\N	\N	demo	2026-12-01 20:37:59.252308+00	f
IMPO	016127050	\N	\N	MAERSK	\N	\N	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	\N	\N	\N	\N	\N	MRSU4037811	HC	40	40HC	FCL	IMO	Clase 9	2026-11-08	09:00:00	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	demo	2026-12-01 20:37:59.252308+00	f
IMPO	631550106	581121	7721	ZIM INTEGRATED SHIPPING SERVIC	R00077	ST. JOHN	2652	5059	MERCATOR PERU - OPER.LOG. SAC	8185	AGENCIA DE ADUANAS DELTA S.A.C.	20418983133	HKHKG	CALLAO	PECLL	HALIFAX (ACTUAL)	CALLAO	C	ZCSU6817615	HC	40	40HC	FCL	DRY	\N	2026-10-16	00:28:09	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	senasa	C08	Ana Torres	899048	25	2026-10-19	23:36:43	ZIMUMTL290864	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	COSU6964130597	778476	\N	COSCO SHIPPING LINES CO.	\N	CSCL SPRING	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	DFSU1548939	ST	20	\N	FCL	IMO	\N	2026-10-26	15:29:28	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	08:25:55	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	COSU6961902407	908488	\N	COSCO SHIPPING LINES CO.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	SHEKOU	CALLAO	\N	FBIU5311683	RH	40	\N	FCL	IMO	\N	2026-11-09	05:54:18	EXPORTADORA BELLAVISTA S.A.C.	20842837597	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	COSU6961902407	908488	\N	COSCO SHIPPING LINES CO.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	SHEKOU	CALLAO	\N	OERU4320341	RH	40	\N	FCL	IMO	\N	2026-11-10	01:35:01	EXPORTADORA BELLAVISTA S.A.C.	20842837597	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV390675803190	954511	\N	EVERGREEN MARINE CORP.	\N	EVER FOND	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	EMCU1591311	HC	40	\N	FCL	IMO	\N	2026-11-27	14:14:37	EXPORTADORA BELLAVISTA S.A.C.	20842837597	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392676465905	274016	\N	EVERGREEN MARINE CORP.	\N	EVER LUCENT	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	HONG KONG (ACTUAL)	CALLAO	\N	EMCU0058400	HC	40	\N	FCL	IMO	\N	2026-10-15	11:13:47	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-21	06:21:09	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671376675	998961	\N	EVERGREEN MARINE CORP.	\N	EVER LAWFUL	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EGHU9447332	HC	40	\N	FCL	IMO	\N	2026-10-23	04:06:45	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-02	05:07:47	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671376675	998961	\N	EVERGREEN MARINE CORP.	\N	EVER LAWFUL	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EGSU0191752	HC	40	\N	FCL	IMO	\N	2026-10-23	02:55:37	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-02	03:43:47	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671376675	998961	\N	EVERGREEN MARINE CORP.	\N	EVER LAWFUL	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EGSU1486362	HC	40	\N	FCL	IMO	\N	2026-10-23	05:48:20	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	03:39:35	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671945708	854020	\N	EVERGREEN MARINE CORP.	\N	EVER LISSOME	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	EGSU8187018	HC	40	\N	FCL	IMO	\N	2026-10-29	08:31:08	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	04:48:03	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671945708	854020	\N	EVERGREEN MARINE CORP.	\N	EVER LISSOME	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	EISU8435191	HC	40	\N	FCL	IMO	\N	2026-10-29	06:23:26	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	06:34:55	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671945708	854020	\N	EVERGREEN MARINE CORP.	\N	EVER LISSOME	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	TRHU6102312	HC	40	\N	FCL	IMO	\N	2026-10-29	06:39:02	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	06:45:22	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671650191	377052	\N	EVERGREEN MARINE CORP.	\N	EVER FRONT	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TGBU4342732	HC	40	\N	FCL	IMO	\N	2026-11-21	08:45:11	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671822298	377052	\N	EVERGREEN MARINE CORP.	\N	EVER FRONT	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EGSU4645200	HC	40	\N	FCL	IMO	\N	2026-11-21	03:32:28	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671822298	377052	\N	EVERGREEN MARINE CORP.	\N	EVER FRONT	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EITU3307720	HC	40	\N	FCL	IMO	\N	2026-11-21	06:01:07	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392671822298	377052	\N	EVERGREEN MARINE CORP.	\N	EVER FRONT	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TGBU4943250	HC	40	\N	FCL	IMO	\N	2026-11-21	06:15:37	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	HDMUSHAZG4M61677	630292	\N	HYUNDAI MERCHANT MARINE CO.LTD	\N	HYUNDAI COURAGE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	HMMU2908825	ST	20	\N	FCL	IMO	\N	2026-11-01	11:09:08	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-09	05:39:25	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	MAEU016127050	320908	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MRSU4037811	HC	40	\N	FCL	IMO	\N	2026-11-05	21:39:04	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-16	18:16:28	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	MAEU018824849	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MIEU3363030	HC	40	\N	FCL	IMO	\N	2026-10-21	04:44:16	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-29	05:07:31	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	00CLO37067770	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MRKU4978574	HC	40	\N	FCL	IMO	\N	2026-11-27	23:18:01	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU012860394	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	00CLO37067779	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	FFAU2582710	HC	40	\N	FCL	IMO	\N	2026-11-27	18:27:18	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU012867893	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	00CLO37067774	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	HASU4614472	HC	40	\N	FCL	IMO	\N	2026-11-27	18:12:07	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU012435882	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	00CLO37067731	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	TRHU7007808	HC	40	\N	FCL	IMO	\N	2026-11-27	20:16:11	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU087183973	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	00CLO37067738	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MRSU4166721	HC	40	\N	FCL	IMO	\N	2026-11-27	17:40:39	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU087900796	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	MEX462620	472575	\N	HAPAG-LLOYD AG.	\N	MANZANILLO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU3967956	HC	40	\N	FCL	IMO	\N	2026-10-20	18:18:55	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-26	08:46:32	HLCUME5067252848	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	MEX462626	472575	\N	HAPAG-LLOYD AG.	\N	MANZANILLO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU3953850	HC	40	\N	FCL	IMO	\N	2026-10-20	16:14:31	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-26	12:45:46	HLCUME5067293248	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	MEX462106	472575	\N	HAPAG-LLOYD AG.	\N	MANZANILLO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TGBU9889147	HC	40	\N	FCL	IMO	\N	2026-10-20	15:37:53	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-26	11:02:19	HLCUME5067297727	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	ONEYSELGJ9151977	743814	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	EMERALD TOWER	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU0752998	ST	20	\N	FCL	DRY	\N	2026-11-16	23:05:44	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	00:37:16	\N	IQBF	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	t
IMPO	ONEYSELGJ2231277	743814	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	EMERALD TOWER	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU3916605	ST	20	\N	FCL	DRY	\N	2026-11-17	05:13:09	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	IQBF	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	t
IMPO	ONEYSELGJ2238577	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU2910074	ST	20	\N	FCL	DRY	\N	2026-11-30	23:34:57	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	IQBF	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	t
IMPO	ONEYSELGK5990977	743814	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	EMERALD TOWER	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU3537216	ST	20	\N	FCL	DRY	\N	2026-11-16	22:28:48	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	22:17:19	\N	IQBF	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	t
EXPO	6915314797	498600	\N	COSCO SHIPPING LINES (PERU) S.A	\N	JULIUS SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	SHANGHAI (ACTUAL)	\N	CHANCAY	CALLAO	\N	FFAU8272688	HC	40	\N	FCL	DRY	\N	2026-10-31	17:41:15	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-04	19:03:41	\N	\N	Ana Torres	DT	demo	2026-12-02 22:37:57.123181+00	f
EXPO	6915314747	498600	\N	COSCO SHIPPING LINES (PERU) S.A	\N	JULIUS SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	SHANGHAI (ACTUAL)	\N	CHANCAY	CALLAO	\N	CSNU8289100	HC	40	\N	FCL	DRY	\N	2026-10-31	15:29:25	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-04	19:21:28	\N	\N	Ana Torres	DT	demo	2026-12-02 22:37:57.123181+00	f
EXPO	6915314747	498600	\N	COSCO SHIPPING LINES (PERU) S.A	\N	JULIUS SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	SHANGHAI (ACTUAL)	\N	CHANCAY	CALLAO	\N	OOCU9428198	HC	40	\N	FCL	DRY	\N	2026-10-31	15:06:04	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-04	17:18:24	\N	\N	Ana Torres	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	COSU6965291517	958587	\N	COSCO SHIPPING LINES CO.	\N	COSCO SHIPPING THAMES	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	CSGU6025964	HC	40	\N	FCL	DRY	\N	2026-10-21	23:01:29	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-02	10:33:03	\N	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670483491	958587	\N	EVERGREEN MARINE CORP.	\N	COSCO SHIPPING THAMES	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EITU9534037	HC	40	\N	FCL	IMO	\N	2026-10-17	07:52:08	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-10-21	04:32:11	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670483491	958587	\N	EVERGREEN MARINE CORP.	\N	COSCO SHIPPING THAMES	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EITU0546546	HC	40	\N	FCL	IMO	\N	2026-10-17	07:54:55	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-10-22	06:38:00	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670483491	958587	\N	EVERGREEN MARINE CORP.	\N	COSCO SHIPPING THAMES	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EMCU6071919	HC	40	\N	FCL	IMO	\N	2026-10-17	08:02:31	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-10-22	04:31:50	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670144330	858486	\N	EVERGREEN MARINE CORP.	\N	BEIJING	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	EGSU6503966	HC	40	\N	FCL	IMO	\N	2026-11-09	03:28:12	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-12	04:23:19	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670214593	268724	\N	EVERGREEN MARINE CORP.	\N	OOCL CHANCAY	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EMCU0041840	HC	40	\N	FCL	IMO	\N	2026-11-21	01:28:12	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-25	04:24:19	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670214593	268724	\N	EVERGREEN MARINE CORP.	\N	OOCL CHANCAY	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EMCU0135662	HC	40	\N	FCL	IMO	\N	2026-11-21	01:58:31	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-26	05:44:48	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670214520	268724	\N	EVERGREEN MARINE CORP.	\N	OOCL CHANCAY	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EGSU0259298	HC	40	\N	FCL	IMO	\N	2026-11-21	00:27:47	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-24	09:06:28	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670214520	268724	\N	EVERGREEN MARINE CORP.	\N	OOCL CHANCAY	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EGSU6634138	HC	40	\N	FCL	IMO	\N	2026-11-20	21:38:56	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-24	09:10:57	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670214520	268724	\N	EVERGREEN MARINE CORP.	\N	OOCL CHANCAY	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	EGSU6629614	HC	40	\N	FCL	IMO	\N	2026-11-20	22:26:39	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-11-25	04:14:22	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
EXPO	04979445	466071	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	CAPE BRUNO	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	ARICA (ACTUAL)	\N	CALLAO	CALLAO	\N	HAMU3732308	HC	40	\N	FCL	DRY	\N	2026-10-16	16:05:25	COMERCIALIZADORA CRUZ DEL SUR S.A.C.	20791968055	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-23	16:57:01	\N	\N	Luis Paredes	SILE	demo	2026-12-01 21:34:34.727623+00	f
EXPO	04979445	466071	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	CAPE BRUNO	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	ARICA (ACTUAL)	\N	CALLAO	CALLAO	\N	SEKU6755939	HC	40	\N	FCL	DRY	\N	2026-10-16	16:14:33	COMERCIALIZADORA CRUZ DEL SUR S.A.C.	20791968055	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-23	16:57:02	\N	\N	Luis Paredes	SILE	demo	2026-12-01 21:34:34.727623+00	f
EXPO	52746635	343231	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	HAMU1441221	HC	40	\N	FCL	DRY	\N	2026-10-24	20:39:56	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	00:40:51	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	97552121	284514	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	LITTLE ATHINA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN VICENTE (ACTUAL)	\N	CALLAO	CALLAO	\N	GCXU5946040	HC	40	\N	FCL	DRY	\N	2026-10-21	20:28:15	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	16:30:22	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	087031876	217537	\N	MAERSK INC. .	\N	SEASPAN EMPIRE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	HASU5934059	HC	40	\N	FCL	DRY	\N	2026-10-29	23:13:59	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	17:30:15	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	087031876	217537	\N	MAERSK INC. .	\N	SEASPAN EMPIRE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	MRKU7361056	HC	40	\N	FCL	DRY	\N	2026-10-29	18:46:13	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	14:04:38	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910776357	470411	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO SIROCCO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	CSLU6011767	HC	40	\N	FCL	DRY	\N	2026-10-19	22:47:44	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-23	23:54:34	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910776357	470411	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO SIROCCO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	FSCU8833960	HC	40	\N	FCL	DRY	\N	2026-10-19	23:05:42	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	00:08:19	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910776357	470411	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO SIROCCO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	TCLU8677505	HC	40	\N	FCL	DRY	\N	2026-10-19	20:45:20	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	00:18:11	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910972037	248503	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO SIROCCO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	CSNU6078984	HC	40	\N	FCL	DRY	\N	2026-10-29	19:33:30	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-07	06:04:56	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910936277	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	BSIU8474913	HC	40	\N	FCL	DRY	\N	2026-10-27	19:55:40	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	19:55:13	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910936277	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU7626529	HC	40	\N	FCL	DRY	\N	2026-10-27	19:53:08	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	20:16:21	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910936277	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU5643173	HC	40	\N	FCL	DRY	\N	2026-10-26	21:21:25	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	21:00:38	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910936277	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU9262574	HC	40	\N	FCL	DRY	\N	2026-10-26	18:14:40	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	23:02:12	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910874517	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	CSNU1741498	HC	40	\N	FCL	DRY	\N	2026-10-29	20:42:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	21:20:51	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910874517	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU5548235	HC	40	\N	FCL	DRY	\N	2026-10-30	02:36:57	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	20:25:12	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910874517	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU5627735	HC	40	\N	FCL	DRY	\N	2026-10-30	00:00:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	20:36:20	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910215007	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU8915231	HC	40	\N	FCL	DRY	\N	2026-10-27	20:58:54	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	19:49:59	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6916797687	267942	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	TLLU7785545	HC	40	\N	FCL	DRY	\N	2026-11-21	14:40:37	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	05:07:05	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG38263095	836866	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	CAAU9947150	HC	40	\N	FCL	DRY	\N	2026-10-28	19:44:42	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	17:05:45	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG38263095	836866	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSNU7238813	HC	40	\N	FCL	DRY	\N	2026-10-28	19:26:30	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	17:54:44	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG38263095	836866	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	UETU7593276	HC	40	\N	FCL	DRY	\N	2026-10-28	21:43:17	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	16:59:14	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG38263063	836866	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSBU5122447	HC	40	\N	FCL	DRY	\N	2026-10-22	21:20:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	10:42:30	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG38263063	836866	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSBU8306849	HC	40	\N	FCL	DRY	\N	2026-10-22	20:06:14	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	10:56:27	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG32911153	337234	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	GAOU7463353	HC	40	\N	FCL	DRY	\N	2026-11-17	17:40:50	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	10:47:51	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG32911153	337234	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSMU7096844	HC	40	\N	FCL	DRY	\N	2026-11-17	21:24:43	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	10:48:39	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	93519995	343231	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU8565351	HC	40	\N	FCL	DRY	\N	2026-10-24	20:28:34	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	00:39:47	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	49734609	836866	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	HAMU4599627	HC	40	\N	FCL	DRY	\N	2026-10-30	23:53:29	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-12	04:11:44	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	26807638	343231	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	HAMU2626615	HC	40	\N	FCL	DRY	\N	2026-10-24	18:42:02	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	22:47:28	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	21898126	801403	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CARTAGENA (ACTUAL)	\N	CALLAO	CALLAO	\N	TCLU4124097	HC	40	\N	FCL	DRY	\N	2026-11-12	12:11:46	DISTRIBUIDORA VILLA RICA S.A.C.	20135768708	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-15	21:19:41	\N	\N	Luis Paredes	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	21820213	642766	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	LITTLE ATHINA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN VICENTE (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU1782552	HC	40	\N	FCL	DRY	\N	2026-11-25	15:46:25	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:34.727623+00	f
IMPO	754GX40365	797962	\N	WAN HAI LINES LTD.	\N	WAN HAI A02	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	CHENNNAI	CALLAO	\N	WHSU8657071	HC	40	\N	FCL	DRY	\N	2026-10-18	05:10:07	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-28	05:40:52	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:40.83576+00	f
IMPO	COSU6965801847	808951	\N	COSCO SHIPPING LINES CO.	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	CSNU7985932	HC	40	\N	FCL	DRY	\N	2026-10-28	23:15:56	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	10:29:07	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUANR063734991	924861	\N	HAPAG-LLOYD AG.	\N	COSCO SHIPPING SEINE	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	ROTTERDAM (ACTUAL)	CALLAO	\N	FANU3484986	HC	40	\N	FCL	DRY	\N	2026-11-23	11:18:31	DISTRIBUIDORA BELLAVISTA S.A.C.	20121767229	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	06:44:03	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUGY5067206627	110052	\N	HAPAG-LLOYD AG.	\N	SANTOS EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LEIXOES (ACTUAL)	CALLAO	\N	FFAU8821026	HC	40	\N	FCL	DRY	\N	2026-10-17	21:15:19	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-27	03:14:27	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUGY5067255285	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	CAJU5872655	HC	40	\N	FCL	DRY	\N	2026-11-06	19:24:09	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	21:45:16	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUGY5063770687	110052	\N	HAPAG-LLOYD AG.	\N	SANTOS EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	LEIXOES (ACTUAL)	CALLAO	\N	FFAU8330995	HC	40	\N	FCL	DRY	\N	2026-10-17	18:54:20	IMPORTADORA DEL SUR S.A.C.	20323958271	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-20	05:47:41	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUGY5063778434	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FANU7079045	HC	40	\N	FCL	DRY	\N	2026-11-06	22:25:49	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	02:54:12	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	CAAU6920237	HC	40	\N	FCL	DRY	\N	2026-11-06	22:37:09	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	11:04:09	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUGY5063737277	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FFAU8424651	HC	40	\N	FCL	DRY	\N	2026-11-06	23:10:47	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	16:46:51	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUGY5063734527	512495	\N	HAPAG-LLOYD AG.	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	ENNORE	CALLAO	\N	FANU3550429	HC	40	\N	FCL	DRY	\N	2026-11-15	18:05:52	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	01:37:06	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCURTM063732449	924861	\N	HAPAG-LLOYD AG.	\N	COSCO SHIPPING SEINE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	ROTTERDAM (ACTUAL)	CALLAO	\N	FANU6558887	HC	40	\N	FCL	DRY	\N	2026-11-21	04:55:08	CORPORACION CRUZ DEL SUR S.A.C.	20626761705	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	18:01:47	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU014674057	791464	\N	MAERSK LINE	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MRSU2859291	HC	40	\N	FCL	DRY	\N	2026-10-24	19:57:09	INVERSIONES COSTA AZUL S.A.C.	20213701658	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-28	04:40:35	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU014674010	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MTSU1625918	HC	40	\N	FCL	DRY	\N	2026-11-20	05:42:50	NEGOCIACIONES ANDINA S.A.C.	20934995008	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	23:29:25	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU014674029	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRSU2616012	HC	40	\N	FCL	DRY	\N	2026-11-20	12:58:15	IMPORTADORA LOS PINOS S.A.C.	20502119134	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	10:03:06	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU014674992	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	HASU4345630	HC	40	\N	FCL	DRY	\N	2026-11-21	04:03:54	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	12:54:34	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU014117860	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	MRKU4136719	HC	40	\N	FCL	DRY	\N	2026-10-30	20:48:49	NEGOCIACIONES SANTA CLARA S.A.C.	20260368576	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	03:16:29	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU014117279	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	MRSU3261344	HC	40	\N	FCL	DRY	\N	2026-10-30	15:28:15	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	12:55:23	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU014888699	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	CAAU9368883	HC	40	\N	FCL	DRY	\N	2026-11-21	16:36:05	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	10:14:02	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU016074957	791464	\N	MAERSK LINE	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	HASU4189331	HC	40	\N	FCL	DRY	\N	2026-10-25	15:38:45	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	09:50:39	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSDU5045224	HC	40	\N	FCL	DRY	\N	2026-11-08	23:16:12	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	07:11:06	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYNB6BDCS52577	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	TRHU6028257	HC	40	\N	FCL	DRY	\N	2026-11-24	22:18:21	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	10:53:22	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCS97277	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	TLLU5580063	HC	40	\N	FCL	DRY	\N	2026-11-24	16:32:48	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	10:50:53	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCS93577	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	TCNU4403864	HC	40	\N	FCL	DRY	\N	2026-11-24	17:34:25	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	18:47:36	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCS94177	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	DFSU7603709	HC	40	\N	FCL	DRY	\N	2026-11-24	15:11:53	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	11:27:06	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCS96877	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	ONEU4433690	HC	40	\N	FCL	DRY	\N	2026-11-24	16:59:30	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	09:25:45	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCS91277	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	ONEU5908002	HC	40	\N	FCL	DRY	\N	2026-11-24	17:31:31	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	08:52:36	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCS98577	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	ONEU5487670	HC	40	\N	FCL	DRY	\N	2026-11-24	22:23:15	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	00:37:16	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
EXPO	91937953	217537	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	SEASPAN EMPIRE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	UACU4052890	ST	20	\N	FCL	DRY	\N	2026-10-29	23:11:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	08:21:41	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.027669+00	f
IMPO	ONEYSHAGCS309577	199406	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	LIANYUNGANG (ACTUAL)	CALLAO	\N	KKFU7915830	HC	40	\N	FCL	DRY	\N	2026-11-14	16:11:26	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	17:30:43	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYSHAGCS304977	199406	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	LIANYUNGANG (ACTUAL)	CALLAO	\N	TLLU5670444	HC	40	\N	FCL	DRY	\N	2026-11-14	20:19:18	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	13:41:37	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYSHAGZ1194177	630292	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	HYUNDAI COURAGE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU0136061	HC	40	\N	FCL	DRY	\N	2026-11-01	15:24:09	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	13:44:43	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYSZPGQ9277577	604366	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	SAPPHIRE TOWER	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	TRHU8467768	HC	40	\N	FCL	DRY	\N	2026-11-07	22:15:00	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	11:51:59	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYTA6DB4097577	513228	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ITAJAI EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	ONEU4853688	HC	40	\N	FCL	DRY	\N	2026-11-03	05:11:05	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	18:29:54	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	QGD5597470	808951	\N	CMA - CGM	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	CMAU6152242	HC	40	\N	FCL	DRY	\N	2026-10-29	03:23:03	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-02	07:59:36	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	SHZ8434640	799337	\N	CMA - CGM	\N	CMA CGM KIMBERLEY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TCNU5333930	HC	40	\N	FCL	DRY	\N	2026-11-26	15:23:57	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	08:02:29	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	SHZ8463909	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TCNU6378837	HC	40	\N	FCL	DRY	\N	2026-11-20	10:06:25	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	05:20:49	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	XIA0700308	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TLLU9870266	HC	40	\N	FCL	DRY	\N	2026-11-18	21:17:49	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	18:38:15	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
EXPO	25864895	677397	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TEMU4975108	ST	20	\N	FCL	DRY	\N	2026-10-17	12:21:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-21	08:06:17	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.027669+00	f
EXPO	28273998	976988	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	SEASPAN EMISSARY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	GCXU2893224	ST	20	\N	FCL	DRY	\N	2026-10-16	23:58:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-23	06:20:26	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.027669+00	f
EXPO	28518637	204458	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	CAPE SKAGEN	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	VALENCIA (ACTUAL)	\N	CALLAO	CALLAO	\N	SEGU9114580	RH	40	\N	FCL	REFRIGERADA	\N	2026-10-30	15:22:05	GRUPO LOS PINOS S.A.C.	20170864469	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-05	06:39:04	\N	\N	\N	\N	demo	2026-12-01 21:34:36.493871+00	f
EXPO	LIM677592677	783851	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	WAN HAI A07	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	NINGBO (ACTUAL)	\N	CALLAO	CALLAO	\N	PCIU3111482	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-24	23:33:28	COMERCIALIZADORA LA UNION S.A.C.	20119766673	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-28	20:48:42	\N	\N	\N	\N	demo	2026-12-01 21:34:36.493871+00	f
EXPO	LIMG00670677	520182	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	HMM IVY	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	PUSAN (ACTUAL)	\N	CALLAO	CALLAO	\N	KKFU6723279	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-19	18:44:07	DISTRIBUIDORA EL MIRADOR S.A.C.	20456788620	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-26	21:49:51	\N	\N	Ana Torres	SILE	demo	2026-12-01 21:34:36.493871+00	f
EXPO	362GA70948	564801	\N	WAN HAI LINES(SINGAPURE) PTE.LTD.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	TIIU7284813	HC	40	\N	FCL	DRY	\N	2026-10-29	02:54:31	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	10:35:26	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	362GA70948	564801	\N	WAN HAI LINES(SINGAPURE) PTE.LTD.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	WHSU8019035	HC	40	\N	FCL	DRY	\N	2026-10-29	03:08:23	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	10:31:43	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	362GA70948	564801	\N	WAN HAI LINES(SINGAPURE) PTE.LTD.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	WHSU9265413	HC	40	\N	FCL	DRY	\N	2026-10-29	03:49:04	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	09:52:03	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	362GA70948	564801	\N	WAN HAI LINES(SINGAPURE) PTE.LTD.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	WHSU8709730	HC	40	\N	FCL	DRY	\N	2026-10-29	03:04:12	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	10:14:10	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	362GA70948	564801	\N	WAN HAI LINES(SINGAPURE) PTE.LTD.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	WHSU8856350	HC	40	\N	FCL	DRY	\N	2026-10-29	06:22:04	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	11:35:43	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	362GA70948	564801	\N	WAN HAI LINES(SINGAPURE) PTE.LTD.	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	WHSU8876207	HC	40	\N	FCL	DRY	\N	2026-10-29	03:00:34	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	10:04:19	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	087552532	448679	\N	MAERSK INC. .	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BALBOA (ACTUAL)	\N	CALLAO	CALLAO	\N	CAAU8594340	HC	40	\N	FCL	DRY	\N	2026-11-13	20:57:48	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-15	09:51:39	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	087552532	448679	\N	MAERSK INC. .	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BALBOA (ACTUAL)	\N	CALLAO	CALLAO	\N	GCXU6579994	HC	40	\N	FCL	DRY	\N	2026-11-13	20:17:31	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-15	09:57:35	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	087552532	448679	\N	MAERSK INC. .	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BALBOA (ACTUAL)	\N	CALLAO	CALLAO	\N	MRSU5815466	HC	40	\N	FCL	DRY	\N	2026-11-13	21:22:10	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-15	09:38:37	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	083350526	193672	\N	MAERSK INC. .	\N	POLAR ARGENTINA	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	BALBOA (ACTUAL)	\N	CALLAO	CALLAO	\N	TCKU6915741	HC	40	\N	FCL	DRY	\N	2026-11-16	11:49:19	DISTRIBUIDORA VILLA RICA S.A.C.	20135768708	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-19	10:20:14	\N	\N	Luis Paredes	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	EBKG38147889	866197	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TIPHAINE II	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	RODMAN	\N	CALLAO	CALLAO	\N	CAAU8971043	HC	40	\N	FCL	DRY	\N	2026-10-28	19:06:21	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-29	21:38:36	\N	\N	Luis Paredes	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	EBKG32376541	836866	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU8952284	HC	40	\N	FCL	DRY	\N	2026-10-31	22:45:33	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	23:57:52	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	PER2013926A	915905	\N	SEABOARD MARINE LTD	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - PANAMA (ACTUAL)	\N	CALLAO	CALLAO	\N	SMLU4812139	HC	40	\N	FCL	DRY	\N	2026-10-15	15:14:00	CORPORACION EL ROBLE S.A.C.	20490362925	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-17	19:21:02	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.232676+00	f
EXPO	6913655457	677397	\N	COSCO SHIPPING LINES (PERU) S.A	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CSLU6116515	HC	40	\N	FCL	DRY	\N	2026-10-17	19:02:33	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-21	22:54:04	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6913833097	345415	\N	COSCO SHIPPING LINES (PERU) S.A	\N	MARTINIQUE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TGBU4582420	HC	40	\N	FCL	DRY	\N	2026-10-19	19:27:27	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	04:54:46	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910776357	470411	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO SIROCCO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	TGBU8688106	HC	40	\N	FCL	DRY	\N	2026-10-20	01:10:13	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	00:24:16	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910776017	677397	\N	COSCO SHIPPING LINES (PERU) S.A	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CCLU7489750	HC	40	\N	FCL	DRY	\N	2026-10-20	00:00:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-21	08:15:33	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910776017	677397	\N	COSCO SHIPPING LINES (PERU) S.A	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CSLU6123601	HC	40	\N	FCL	DRY	\N	2026-10-20	00:00:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-21	08:08:04	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910776017	677397	\N	COSCO SHIPPING LINES (PERU) S.A	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU8017382	HC	40	\N	FCL	DRY	\N	2026-10-20	18:48:14	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-21	11:20:54	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910031317	717463	\N	COSCO SHIPPING LINES (PERU) S.A	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CSNU6405285	HC	40	\N	FCL	DRY	\N	2026-10-21	18:33:37	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-28	02:59:33	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910936277	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	CSGU8831104	HC	40	\N	FCL	DRY	\N	2026-10-26	18:31:44	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	23:03:52	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910936277	458426	\N	COSCO SHIPPING LINES (PERU) S.A	\N	ECO MARIN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	CSNU5756900	HC	40	\N	FCL	DRY	\N	2026-10-27	21:59:27	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	19:50:37	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910607157	373375	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CBHU9567553	HC	40	\N	FCL	DRY	\N	2026-10-24	14:30:22	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	04:55:25	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910607157	373375	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CSLU1138770	HC	40	\N	FCL	DRY	\N	2026-10-26	17:57:10	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	04:32:55	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910607157	373375	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CSNU6265183	HC	40	\N	FCL	DRY	\N	2026-10-24	14:22:28	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	04:49:23	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910607157	373375	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CSNU7343948	HC	40	\N	FCL	DRY	\N	2026-10-26	19:27:26	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	04:34:38	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910607157	373375	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	FSCU8573369	HC	40	\N	FCL	DRY	\N	2026-10-26	17:02:07	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	04:38:49	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6910607157	373375	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU7522137	HC	40	\N	FCL	DRY	\N	2026-10-26	19:30:01	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	04:28:33	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915362287	531551	\N	COSCO SHIPPING LINES (PERU) S.A	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	CAAU6279458	HC	40	\N	FCL	DRY	\N	2026-10-29	18:01:37	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	11:09:59	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915566427	531551	\N	COSCO SHIPPING LINES (PERU) S.A	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TGBU4797460	HC	40	\N	FCL	DRY	\N	2026-10-31	13:19:40	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	10:35:10	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915515607	785710	\N	COSCO SHIPPING LINES (PERU) S.A	\N	MYD SHENZHEN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	DFSU6929603	HC	40	\N	FCL	DRY	\N	2026-10-30	00:00:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-08	18:25:27	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915441767	785710	\N	COSCO SHIPPING LINES (PERU) S.A	\N	MYD SHENZHEN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU5126420	HC	40	\N	FCL	DRY	\N	2026-10-31	15:42:37	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-08	18:19:52	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915165877	370571	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU7991710	HC	40	\N	FCL	DRY	\N	2026-11-19	22:28:49	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	23:06:51	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915165877	370571	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU8675948	HC	40	\N	FCL	DRY	\N	2026-11-19	21:11:58	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	23:13:38	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915165877	370571	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	OOCU8693031	HC	40	\N	FCL	DRY	\N	2026-11-20	20:35:53	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	22:57:45	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6915165877	370571	\N	COSCO SHIPPING LINES (PERU) S.A	\N	LAKONIA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	SELU4512900	HC	40	\N	FCL	DRY	\N	2026-11-20	17:32:42	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	23:01:57	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	6916995547	177754	\N	COSCO SHIPPING LINES (PERU) S.A	\N	CMA CGM ESTELLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	SEGU6469252	HC	40	\N	FCL	DRY	\N	2026-11-21	14:47:34	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	16:11:08	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG32923365	925245	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC PROCIDA	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSBU7353759	HC	40	\N	FCL	DRY	\N	2026-11-21	04:06:52	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG32923365	925245	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC PROCIDA	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSDU5577530	HC	40	\N	FCL	DRY	\N	2026-11-20	17:47:56	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG32923365	925245	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC PROCIDA	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSNU8855975	HC	40	\N	FCL	DRY	\N	2026-11-20	20:43:10	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	EBKG32923365	925245	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC PROCIDA	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	SELU4712745	HC	40	\N	FCL	DRY	\N	2026-11-20	16:44:29	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551977	493169	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	WAN HAI V01	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU4033854	HC	40	\N	FCL	DRY	\N	2026-10-21	15:36:39	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	12:02:28	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551977	493169	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	WAN HAI V01	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU7297906	HC	40	\N	FCL	DRY	\N	2026-10-21	17:48:50	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	13:51:15	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551977	493169	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	WAN HAI V01	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU7609178	HC	40	\N	FCL	DRY	\N	2026-10-21	14:25:56	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	11:56:24	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551977	493169	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	WAN HAI V01	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU7571160	HC	40	\N	FCL	DRY	\N	2026-10-21	14:19:29	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-24	11:54:28	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551477	991096	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	YM ORCHID	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	PCIU9555083	HC	40	\N	FCL	DRY	\N	2026-10-22	17:51:11	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-30	13:49:57	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551477	991096	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	YM ORCHID	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	PIDU4098475	HC	40	\N	FCL	DRY	\N	2026-10-22	21:28:07	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-30	13:15:02	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551477	991096	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	YM ORCHID	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	PIDU4269367	HC	40	\N	FCL	DRY	\N	2026-10-22	21:12:11	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-30	12:02:14	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIM677551477	991096	\N	PACIFIC INTERNATIONAL LINES (PTE) L	\N	YM ORCHID	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	PIDU4533886	HC	40	\N	FCL	DRY	\N	2026-10-22	18:25:24	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-30	14:08:32	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG38838677	105747	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	MATTHEW SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU7582430	HC	40	\N	FCL	DRY	\N	2026-11-01	01:05:59	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	08:24:45	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG38832177	105747	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	MATTHEW SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU7720586	HC	40	\N	FCL	DRY	\N	2026-11-01	02:28:29	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	13:44:23	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG38807677	105747	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	MATTHEW SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU1978568	HC	40	\N	FCL	DRY	\N	2026-11-01	03:05:13	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	12:30:13	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG38803177	105747	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	MATTHEW SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TIIU7480420	HC	40	\N	FCL	DRY	\N	2026-11-01	00:00:00	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	10:29:51	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.71581+00	f
IMPO	GT73495781	797962	\N	PACIFIC INTERNATIONAL LINES LT	\N	WAN HAI A02	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	CHENNNAI	CALLAO	\N	PIDU4686587	HC	40	\N	FCL	DRY	\N	2026-10-18	04:36:24	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	11:40:04	GUA677789177	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	MDE7755537	151759	\N	ORIENT OVERSEAS CONTAINER LINE	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	ENNORE	CALLAO	\N	CSGU7697243	HC	40	\N	FCL	DRY	\N	2026-10-23	19:52:47	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	00:32:39	OOLU9744567467	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	MDE7755551	779106	\N	ORIENT OVERSEAS CONTAINER LINE	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FFAU7217726	HC	40	\N	FCL	DRY	\N	2026-11-06	15:37:57	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-16	04:34:58	OOLU9744560057	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	MDE7755551	779106	\N	ORIENT OVERSEAS CONTAINER LINE	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	OOCU7545512	HC	40	\N	FCL	DRY	\N	2026-11-06	22:51:06	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-16	02:56:29	OOLU9744560057	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SGO06373036-3	777052	\N	MAERSK LINE	\N	SEASPAN EMISSARY	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	ASUNCION	CALLAO	\N	MIEU3722947	HC	40	\N	FCL	DRY	\N	2026-10-26	19:56:45	INVERSIONES SANTA ANITA S.A.C.	20941333703	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	06:33:40	MAEU012577445	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7394956	299686	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	POSORJA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	TRHU5657110	HC	40	\N	FCL	DRY	\N	2026-10-16	15:10:59	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	07:58:47	ONEYBOGG78935877	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7398156	299686	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	POSORJA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	TCNU5327727	HC	40	\N	FCL	DRY	\N	2026-10-16	20:42:16	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	09:04:16	ONEYBOGG78131877	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7398151	299686	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	POSORJA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	ONEU4181881	HC	40	\N	FCL	DRY	\N	2026-10-17	02:10:03	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	07:45:35	ONEYBOGG78132577	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7398152	299686	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	POSORJA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	TCLU9962261	HC	40	\N	FCL	DRY	\N	2026-10-16	20:26:13	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-30	18:39:42	ONEYBOGG78107277	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7342534	199406	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	LIANYUNGANG (ACTUAL)	CALLAO	\N	ONEU7721690	HC	40	\N	FCL	DRY	\N	2026-11-15	05:35:07	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	08:00:14	ONEYBOGG72164477	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7342590	199406	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	LIANYUNGANG (ACTUAL)	CALLAO	\N	ONEU1408570	HC	40	\N	FCL	DRY	\N	2026-11-15	06:03:02	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	18:59:49	ONEYBOGG72161177	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7360881	489741	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU6859113	HC	40	\N	FCL	DRY	\N	2026-11-22	09:29:25	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-30	07:45:50	ONEYBOGG37758977	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7360829	489741	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU5319152	HC	40	\N	FCL	DRY	\N	2026-11-21	15:48:57	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	16:00:41	ONEYBOGG37797977	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7360275	489741	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	TCLU6286414	HC	40	\N	FCL	DRY	\N	2026-11-20	22:56:07	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	18:50:34	ONEYBOGG37790677	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7360237	489741	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU0612620	HC	40	\N	FCL	DRY	\N	2026-11-22	09:14:15	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-30	11:18:55	ONEYBOGG37795177	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP7360232	489741	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	TGBU4134322	HC	40	\N	FCL	DRY	\N	2026-11-21	01:00:03	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-30	10:21:28	ONEYBOGG37799877	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
EXPO	LIMG38296877	343231	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	FFAU6647996	HC	40	\N	FCL	DRY	\N	2026-10-29	02:35:40	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	13:07:27	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG32513877	343231	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU4629066	HC	40	\N	FCL	DRY	\N	2026-10-29	04:22:39	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	01:31:18	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG32640577	105747	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	MATTHEW SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU4830804	HC	40	\N	FCL	DRY	\N	2026-11-01	01:02:46	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	08:33:11	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00356877	452637	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	CMA CGM ALIAGA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TGCU5235753	HC	40	\N	FCL	DRY	\N	2026-11-18	19:48:20	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-21	02:15:36	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00358577	452637	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	CMA CGM ALIAGA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	KKFU7850880	HC	40	\N	FCL	DRY	\N	2026-11-17	17:12:43	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-21	01:55:47	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00358577	452637	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	CMA CGM ALIAGA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU4405446	HC	40	\N	FCL	DRY	\N	2026-11-18	03:59:18	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	23:43:00	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00358577	452637	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	CMA CGM ALIAGA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU6645493	HC	40	\N	FCL	DRY	\N	2026-11-17	20:06:50	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-21	02:06:51	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00358577	452637	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	CMA CGM ALIAGA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU6816739	HC	40	\N	FCL	DRY	\N	2026-11-18	16:50:19	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	23:37:08	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00358577	452637	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	CMA CGM ALIAGA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TCLU9565156	HC	40	\N	FCL	DRY	\N	2026-11-19	00:00:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-21	02:48:33	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00358577	452637	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	CMA CGM ALIAGA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TIIU7068753	HC	40	\N	FCL	DRY	\N	2026-11-17	21:49:31	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-21	02:35:12	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00232577	394118	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	HSL NIKE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU5335338	HC	40	\N	FCL	DRY	\N	2026-11-23	17:01:25	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	14:46:31	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00232577	394118	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	HSL NIKE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU5841634	HC	40	\N	FCL	DRY	\N	2026-11-23	17:57:07	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	15:11:29	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00207277	394118	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	HSL NIKE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	BEAU5303732	HC	40	\N	FCL	DRY	\N	2026-11-24	18:42:00	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	16:31:30	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	LIMG00207277	394118	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	HSL NIKE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	TRHU7929223	HC	40	\N	FCL	DRY	\N	2026-11-24	20:14:49	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	16:20:14	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:37.71581+00	f
EXPO	012752584	708949	\N	MAERSK INC. .	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BALBOA (ACTUAL)	\N	CALLAO	CALLAO	\N	SUDU7685045	ST	20	\N	FCL	DRY	\N	2026-10-23	22:28:39	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-25	20:29:05	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	012684870	976988	\N	MAERSK INC. .	\N	SEASPAN EMISSARY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	MRSU0574638	ST	20	\N	FCL	DRY	\N	2026-10-16	16:07:23	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-23	06:38:17	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	012684870	976988	\N	MAERSK INC. .	\N	SEASPAN EMISSARY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	GUAYAQUIL (ACTUAL)	\N	CALLAO	CALLAO	\N	MRSU1167299	ST	20	\N	FCL	DRY	\N	2026-10-16	16:21:01	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-23	04:11:59	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	EBKG32769595	836866	\N	MEDITERRANEAN SHIPPING COMPANY	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	MSMU3937486	ST	20	\N	FCL	DRY	\N	2026-11-01	08:39:21	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	04:58:32	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	EBKG32306607	866197	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TIPHAINE II	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	IQUIQUE (ACTUAL)	\N	CALLAO	CALLAO	\N	MSNU3114584	ST	20	\N	FCL	DRY	\N	2026-10-23	12:49:34	DISTRIBUIDORA VILLA RICA S.A.C.	20135768708	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-30	14:24:56	\N	\N	Luis Paredes	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	EBKG32308924	365940	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ZIVANA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	RODMAN	\N	CALLAO	CALLAO	\N	MSMU3456536	ST	20	\N	FCL	DRY	\N	2026-10-30	18:06:04	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	14:26:58	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	EBKG32580749	597211	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ANISHA R.	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	RODMAN	\N	CALLAO	CALLAO	\N	MSBU1516376	ST	20	\N	FCL	DRY	\N	2026-11-20	14:51:00	CORPORACION MONTE VERDE S.A.C.	20194394986	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	08:52:54	\N	\N	Luis Paredes	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	LIMG07521877	836866	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	ONE SPARKLE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	BUENAVENTURA (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU2382974	ST	20	\N	FCL	DRY	\N	2026-10-29	16:42:05	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	04:30:15	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:38.147501+00	f
EXPO	LIMG32205977	343231	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	GCXU2515728	ST	20	\N	FCL	DRY	\N	2026-10-23	13:14:07	INDUSTRIAS SAN MIGUEL S.A.C.	20897025702	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	07:54:59	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:38.574792+00	f
EXPO	LIMG32205977	343231	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	MANZANILLO - MEXICO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU2016595	ST	20	\N	FCL	DRY	\N	2026-10-23	13:10:46	INDUSTRIAS SAN MIGUEL S.A.C.	20897025702	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	08:04:42	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:38.574792+00	f
EXPO	LIMG07297277	105747	\N	OCEAN NETWORK EXPRESS (PERU) S.A.C.	\N	MATTHEW SCHULTE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	SAN ANTONIO (ACTUAL)	\N	CALLAO	CALLAO	\N	ONEU6522966	ST	20	\N	FCL	DRY	\N	2026-11-01	04:38:04	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	07:55:28	\N	\N	Ana Torres	DT	demo	2026-12-01 21:34:38.574792+00	f
EXPO	ZIMULMA802350	874586	\N	ZIM INTEGRATED SHIPPING SERVICES	\N	SL FALCON	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	WILLEMSTAD (ACTUAL)	\N	NEW YORK	CALLAO	\N	ZCSU6907410	HC	40	\N	FCL	DRY	\N	2026-11-19	20:13:30	EXPORTADORA EL PACIFICO S.A.	20130121676	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	01:01:04	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	773GAA4591	302735	\N	WAN HAI LINES LTD.	\N	KOTA EMERALD	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	KAOHSIUNG (ACTUAL)	CALLAO	\N	FBIU4387724	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-07	18:36:29	IMPORTADORA DEL SUR S.A.C.	20323958271	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-12	07:45:34	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	773GAA4591	302735	\N	WAN HAI LINES LTD.	\N	KOTA EMERALD	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	KAOHSIUNG (ACTUAL)	CALLAO	\N	SEGU9770716	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-07	16:17:53	IMPORTADORA DEL SUR S.A.C.	20323958271	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-11	05:25:32	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	773GAA4591	302735	\N	WAN HAI LINES LTD.	\N	KOTA EMERALD	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	KAOHSIUNG (ACTUAL)	CALLAO	\N	SEKU1344555	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-07	16:05:39	IMPORTADORA DEL SUR S.A.C.	20323958271	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-12	06:23:18	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	773GAA4591	302735	\N	WAN HAI LINES LTD.	\N	KOTA EMERALD	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	KAOHSIUNG (ACTUAL)	CALLAO	\N	SZLU7083653	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-07	19:19:58	IMPORTADORA DEL SUR S.A.C.	20323958271	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-11	05:59:31	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	CAN3707346	151759	\N	CMA - CGM	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	ENNORE	CALLAO	\N	TIIU5678741	ST	20	\N	FCL	DRY	\N	2026-10-25	18:12:32	CORPORACION EL CONDOR S.A.C.	20127296813	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	06:40:47	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUBC3067216573	535936	\N	HAPAG-LLOYD AG.	\N	ODYSSEUS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	BARCELONA (ACTUAL)	CALLAO	\N	MAGU2270490	ST	20	\N	FCL	DRY	\N	2026-11-15	07:18:25	IMPORTADORA DEL SUR S.A.C.	20323958271	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	04:57:16	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067234597	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	FANU1118885	HC	40	\N	FCL	DRY	\N	2026-10-18	09:16:56	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-22	22:55:15	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067236917	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU2219604	HC	40	\N	FCL	DRY	\N	2026-10-17	21:50:58	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-25	22:50:37	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067207983	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	FANU1998672	HC	40	\N	FCL	DRY	\N	2026-10-18	10:53:29	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	22:59:46	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067253519	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU1697405	HC	40	\N	FCL	DRY	\N	2026-10-23	03:43:59	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	00:20:38	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067255231	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU1230804	HC	40	\N	FCL	DRY	\N	2026-10-21	05:58:48	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	03:49:00	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067255208	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU1939005	HC	40	\N	FCL	DRY	\N	2026-10-22	06:14:17	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	01:20:44	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067255252	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU3018334	HC	40	\N	FCL	DRY	\N	2026-10-22	15:29:01	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-29	23:39:09	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067255297	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU2155201	HC	40	\N	FCL	DRY	\N	2026-10-22	20:02:19	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	01:09:58	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067259301	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU6568139	HC	40	\N	FCL	DRY	\N	2026-10-23	02:47:13	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	01:58:23	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUGY5067259392	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU3002657	HC	40	\N	FCL	DRY	\N	2026-10-23	02:13:14	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	01:47:51	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU019601743	861133	\N	MAERSK LINE	\N	MAERSK BATAM	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MRSU4930850	HC	40	\N	FCL	DRY	\N	2026-11-01	15:53:02	CORPORACION EL MIRADOR S.A.C.	20808210054	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	10:54:48	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU019601743	861133	\N	MAERSK LINE	\N	MAERSK BATAM	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	TGBU6760500	HC	40	\N	FCL	DRY	\N	2026-11-01	15:12:07	CORPORACION EL MIRADOR S.A.C.	20808210054	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	10:21:09	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU014585661	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	MIEU4285374	HC	40	\N	FCL	DRY	\N	2026-10-28	01:27:52	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	05:37:04	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU014922093	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MIEU3362650	HC	40	\N	FCL	DRY	\N	2026-10-21	10:33:55	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	04:57:12	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU014922093	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRSU4208128	HC	40	\N	FCL	DRY	\N	2026-10-21	15:50:34	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	07:14:22	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU014922849	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRKU4096489	HC	40	\N	FCL	DRY	\N	2026-10-19	18:39:20	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	06:05:08	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU014922849	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSKU0986845	HC	40	\N	FCL	DRY	\N	2026-10-19	22:58:14	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	04:20:36	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU014922849	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	TGHU8493636	HC	40	\N	FCL	DRY	\N	2026-10-21	15:23:50	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	05:35:00	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU014279623	193512	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	UETU8187522	HC	40	\N	FCL	DRY	\N	2026-10-15	15:23:50	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-28	00:31:49	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU016151701	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	GCXU5511480	HC	40	\N	FCL	DRY	\N	2026-10-28	05:14:32	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	05:43:24	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU016127326	320908	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	TCKU7761070	HC	40	\N	FCL	DRY	\N	2026-11-05	21:33:04	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-16	22:54:22	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU016127069	320908	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	BEAU5833455	HC	40	\N	FCL	DRY	\N	2026-11-05	23:21:19	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-12	07:27:11	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU011389133	320908	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	HASU4072448	HC	40	\N	FCL	DRY	\N	2026-11-06	02:57:28	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	01:34:01	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU011099379	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	TCNU5451764	HC	40	\N	FCL	DRY	\N	2026-10-27	04:22:53	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	12:48:25	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU011099359	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	GAOU7121134	HC	40	\N	FCL	DRY	\N	2026-10-27	06:21:38	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	08:19:46	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU011952758	846657	\N	MAERSK LINE	\N	MAERSK BOGOR	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MRSU7678700	HC	40	\N	FCL	DRY	\N	2026-11-15	20:22:32	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-18	06:02:17	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU011153661	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSKU1915086	HC	40	\N	FCL	DRY	\N	2026-10-20	00:32:29	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	13:48:24	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012099999	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRSU9228810	HC	40	\N	FCL	DRY	\N	2026-10-19	22:41:35	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-28	18:50:00	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012099913	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MRSU6772667	HC	40	\N	FCL	DRY	\N	2026-11-03	06:14:14	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-12	04:54:54	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012943348	303587	\N	MAERSK LINE	\N	FORT DESAIX	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	HASU0861129	HC	40	\N	FCL	DRY	\N	2026-11-08	13:40:19	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-18	06:45:20	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012191768	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	HASU7399769	HC	40	\N	FCL	DRY	\N	2026-11-03	06:18:29	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	13:17:25	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012145752	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MRSU3329188	HC	40	\N	FCL	DRY	\N	2026-11-03	09:04:55	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	06:12:30	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012145799	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MRKU4231803	HC	40	\N	FCL	DRY	\N	2026-11-03	06:21:16	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	09:01:12	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012145747	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	HASU5949193	HC	40	\N	FCL	DRY	\N	2026-11-03	06:20:43	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	08:10:15	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012145744	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MRKU3917358	HC	40	\N	FCL	DRY	\N	2026-11-03	06:04:01	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	19:42:57	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU012830154	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	HASU8280096	HC	40	\N	FCL	DRY	\N	2026-11-03	09:26:33	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	12:12:51	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU087984312	124387	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALTIMORE	CALLAO	\N	UETU8541087	HC	40	\N	FCL	DRY	\N	2026-11-23	06:12:19	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-23	18:23:39	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU087984555	124387	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALTIMORE	CALLAO	\N	MSKU1042285	HC	40	\N	FCL	DRY	\N	2026-11-23	02:32:31	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	07:10:28	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MAEU087984519	124387	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALTIMORE	CALLAO	\N	MRKU4537542	HC	40	\N	FCL	DRY	\N	2026-11-20	22:12:19	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	11:56:43	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSBU4013312	ST	40	\N	FCL	DRY	\N	2026-11-09	01:07:07	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-23	04:14:41	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSBU4076584	ST	40	\N	FCL	DRY	\N	2026-11-08	20:19:48	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	06:27:41	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSCU4479876	ST	40	\N	FCL	DRY	\N	2026-11-09	01:11:51	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	06:12:20	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSDU4023200	ST	40	\N	FCL	DRY	\N	2026-11-09	02:23:59	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	07:40:08	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSDU4688761	ST	40	\N	FCL	DRY	\N	2026-11-09	03:50:01	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	08:59:24	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	NGP9398000	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	TCLU8417350	HC	40	\N	FCL	DRY	\N	2026-11-06	00:47:45	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	08:44:22	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	NGP9346574	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	TCNU2340319	HC	40	\N	FCL	DRY	\N	2026-11-05	05:06:46	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-13	17:11:42	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDAA47677	518498	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	ONEU4389155	HC	40	\N	FCL	DRY	\N	2026-10-18	05:21:00	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-22	19:47:27	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDAA43177	518498	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	TIIU7499730	HC	40	\N	FCL	DRY	\N	2026-10-18	04:07:53	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	08:35:27	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDAA40877	518498	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	NYKU7708942	HC	40	\N	FCL	DRY	\N	2026-10-18	04:21:11	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	06:13:14	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCF36877	518498	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	ONEU4316035	HC	40	\N	FCL	DRY	\N	2026-10-18	11:45:47	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	02:30:51	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCF31277	518498	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	ONEU4322927	HC	40	\N	FCL	DRY	\N	2026-10-17	22:44:41	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	09:56:34	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDCS92977	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	SEKU4407940	HC	40	\N	FCL	DRY	\N	2026-11-26	23:36:56	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-30	20:16:50	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGA62877	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	TGBU4676051	HC	40	\N	FCL	DRY	\N	2026-10-29	05:29:07	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	11:31:08	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGA17177	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	TCLU8736824	HC	40	\N	FCL	DRY	\N	2026-10-29	04:20:22	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	07:18:28	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGA13877	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	FDCU0326553	HC	40	\N	FCL	DRY	\N	2026-10-28	10:39:31	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	07:57:32	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGD70477	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU5471226	HC	40	\N	FCL	DRY	\N	2026-10-29	06:08:51	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	10:51:57	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGD75677	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU5296355	HC	40	\N	FCL	DRY	\N	2026-10-29	17:05:39	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	10:33:42	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGD71577	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	ONEU1221701	HC	40	\N	FCL	DRY	\N	2026-11-27	05:27:08	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-12-01	05:13:19	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGH26877	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU7608508	HC	40	\N	FCL	DRY	\N	2026-10-29	07:17:21	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	18:30:54	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6BDGH21277	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	KKFU2916686	HC	40	\N	FCL	DRY	\N	2026-10-29	16:22:57	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	07:54:02	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNB6IAU806877	978393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	ONEU3372369	HC	40	\N	FCL	DRY	\N	2026-10-29	08:40:35	COMERCIALIZADORA SAN FRANCISCO S.A.C.	20813848997	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	09:58:40	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNKGG03130177	513228	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ITAJAI EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	FTAU1214943	ST	20	\N	FCL	DRY	\N	2026-11-03	01:22:43	NEGOCIACIONES LA UNION S.A.C.	20484635715	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	10:27:18	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYNKGG00167977	588697	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	LIMA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CAIU3681300	ST	20	\N	FCL	DRY	\N	2026-11-24	20:17:04	NEGOCIACIONES LA UNION S.A.C.	20484635715	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	06:45:06	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYSHAGZ1405877	518498	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	NANSHA	CALLAO	\N	ONEU9988557	HC	40	\N	FCL	DRY	\N	2026-10-18	05:57:29	COMERCIALIZADORA SAN FRANCISCO S.A.C.	20813848997	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	06:26:36	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYSZPGQ6301677	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	NYKU4340501	HC	40	\N	FCL	DRY	\N	2026-11-21	05:39:11	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	08:35:43	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYTAOGK1045477	630292	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	HYUNDAI COURAGE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	SZLU9401964	RH	40	\N	FCL	DRY	\N	2026-11-01	16:39:55	CORPORACION SAN MIGUEL S.A.C.	20853136949	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	06:45:49	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:40.246815+00	f
IMPO	COSU6965801847	808951	\N	COSCO SHIPPING LINES CO.	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	FCIU1092022	HC	40	\N	FCL	DRY	\N	2026-10-28	23:56:30	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	07:14:34	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	ONEYTAOGS3310177	797652	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	HYUNDAI BRAVE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	SEGU9188140	RH	40	\N	FCL	DRY	\N	2026-11-23	22:39:13	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	05:30:23	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYTAOGS3310177	797652	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	HYUNDAI BRAVE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	SEGU2253970	RH	40	\N	FCL	DRY	\N	2026-11-23	22:34:30	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	03:31:52	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYTAOGS3310177	797652	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	HYUNDAI BRAVE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TLLU1108228	RH	40	\N	FCL	DRY	\N	2026-11-22	18:38:10	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	03:44:06	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	ONEYTAOGS3310177	797652	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	HYUNDAI BRAVE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TTNU8760950	RH	40	\N	FCL	DRY	\N	2026-11-22	16:10:24	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	05:12:25	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	QGD5965513	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	CMAU7646445	HC	40	\N	FCL	DRY	\N	2026-11-07	07:37:51	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	08:05:54	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	QGD5965909	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	CMAU3364567	HC	40	\N	FCL	DRY	\N	2026-11-05	14:45:46	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	19:51:11	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	SEL0304869	402802	\N	CMA - CGM	\N	EDISON	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	APZU4552521	ST	40	\N	FCL	DRY	\N	2026-11-12	13:28:27	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	08:17:17	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	SHZ8900329	510609	\N	CMA - CGM	\N	CMA CGM LIBERTY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CGMU6977724	RH	40	\N	FCL	REFRIGERADA	\N	2026-10-20	13:17:00	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-10-23	08:19:58	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	SHZ8980478	402802	\N	CMA - CGM	\N	EDISON	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	FBIU5038603	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-11	15:48:11	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-13	09:39:37	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	SHZ8926074	402802	\N	CMA - CGM	\N	EDISON	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	AMCU9341675	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-11	13:27:23	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-13	04:59:05	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	SHZ8461789	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	SEKU8265587	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-18	15:18:01	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	t	\N	\N	\N	\N	\N	\N	2026-11-28	02:14:22	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	TJN7124150	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	CAIU3855280	ST	20	\N	FCL	DRY	\N	2026-11-07	06:28:51	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	09:25:08	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	TJN7124150	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	ECMU2875903	ST	20	\N	FCL	DRY	\N	2026-11-07	02:11:06	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	17:39:25	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	TJN7124150	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	TEMU1078673	ST	20	\N	FCL	DRY	\N	2026-11-07	03:26:47	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	18:41:26	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	YGG7367550	482835	\N	CMA - CGM	\N	CSCL NEPTUNE	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CHANCAY	\N	CHITTAGONG	CALLAO	\N	TEMU9466700	HC	40	40HC	FCL	DRY	\N	2026-11-05	22:58:26	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	02:58:58	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	CHN5284925	663011	\N	CMA - CGM	\N	CMA CGM COPPER	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	CHITTAGONG	CALLAO	\N	TCNU2624399	HC	40	\N	FCL	DRY	\N	2026-11-18	05:16:51	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	03:18:00	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	CHN5284925	663011	\N	CMA - CGM	\N	CMA CGM COPPER	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	CHITTAGONG	CALLAO	\N	TIIU4338114	HC	40	\N	FCL	DRY	\N	2026-11-18	05:43:14	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	03:21:33	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	CHN9794240	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TGBU5992711	HC	40	\N	FCL	DRY	\N	2026-11-20	02:30:58	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	06:10:35	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	CHN9796702	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	FBLU0137362	HC	40	\N	FCL	DRY	\N	2026-11-20	10:47:59	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	16:39:36	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MAEU012580302	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRSU4639022	HC	40	\N	FCL	DRY	\N	2026-11-21	06:09:50	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	12:55:58	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MEDU4441537	HC	40	\N	FCL	DRY	\N	2026-11-08	23:09:49	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	05:49:51	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MEDU7914295	HC	40	\N	FCL	DRY	\N	2026-11-09	04:39:19	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	05:10:53	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MEDU7581039	HC	40	\N	FCL	DRY	\N	2026-11-08	12:38:59	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-23	03:57:00	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MEDU8998726	HC	40	\N	FCL	DRY	\N	2026-11-09	03:00:52	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	04:25:09	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSBU8619925	HC	40	\N	FCL	DRY	\N	2026-11-08	14:47:43	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	06:45:00	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSDU6938793	HC	40	\N	FCL	DRY	\N	2026-11-08	15:31:12	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	06:14:55	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSDU7770322	HC	40	\N	FCL	DRY	\N	2026-11-09	04:07:22	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	06:11:42	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSMU5830455	HC	40	\N	FCL	DRY	\N	2026-11-09	05:32:22	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	05:07:34	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSNU5795620	HC	40	\N	FCL	DRY	\N	2026-11-09	00:46:03	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	05:43:02	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	TRHU7300483	HC	40	\N	FCL	DRY	\N	2026-11-09	00:55:55	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-23	05:58:20	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	TXGU8904337	HC	40	\N	FCL	DRY	\N	2026-11-08	22:30:30	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	04:17:30	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFU33677	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	UETU6128557	HC	40	\N	FCL	DRY	\N	2026-11-09	03:23:39	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	04:31:18	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFV06284	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSMU4904091	HC	40	\N	FCL	DRY	\N	2026-11-09	00:48:51	NEGOCIACIONES LA UNION S.A.C.	20484635715	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	04:49:17	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFV06284	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MSNU1718353	HC	40	\N	FCL	DRY	\N	2026-11-08	15:40:27	NEGOCIACIONES LA UNION S.A.C.	20484635715	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	05:20:36	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUAFV11961	508776	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC YASHI B	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	FFAU2225879	HC	40	\N	FCL	DRY	\N	2026-11-09	01:21:09	NEGOCIACIONES LA UNION S.A.C.	20484635715	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	06:42:31	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	NGP9747379	806036	\N	CMA - CGM	\N	CMA CGM MERCURY	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	FFAU8093785	HC	40	\N	FCL	DRY	\N	2026-10-15	10:50:31	COMERCIALIZADORA SAN FRANCISCO S.A.C.	20813848997	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-20	06:50:25	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	NGP9720073	808951	\N	CMA - CGM	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	CMAU5715085	HC	40	\N	FCL	DRY	\N	2026-10-29	09:53:58	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-31	15:53:22	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYNB6BDAG92677	472575	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MANZANILLO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	ONEU4104442	HC	40	\N	FCL	DRY	\N	2026-10-18	08:44:36	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-02	04:12:41	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYNB6BDAG47477	472575	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MANZANILLO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	ONEU4693743	HC	40	\N	FCL	DRY	\N	2026-10-20	22:40:30	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-30	19:47:35	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	ONEYNB6BDAG43677	472575	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MANZANILLO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	ONEU1797997	HC	40	\N	FCL	DRY	\N	2026-10-20	23:59:04	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	12:50:22	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	SHZ8469535	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	SEKU6429172	HC	40	\N	FCL	DRY	\N	2026-11-20	04:34:58	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	21:28:50	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	SIN673703577	908488	\N	PACIFIC INTERNATIONAL LINES LT	\N	WAN HAI V02	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHEKOU	CALLAO	\N	PCIU6883509	HC	40	\N	FCL	DRY	\N	2026-11-11	20:19:42	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	03:14:31	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	SWA7964493	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	APHU7992603	HC	40	\N	FCL	DRY	\N	2026-11-20	08:01:18	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-21	09:17:56	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	SWA7964490	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CMAU9549779	HC	40	\N	FCL	DRY	\N	2026-11-19	02:56:49	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	12:40:47	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	XIA3282052	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CMAU6618876	HC	40	\N	FCL	DRY	\N	2026-11-19	04:45:20	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-21	11:10:13	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	XIA3282095	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	BMOU4898060	HC	40	40HC	FCL	DRY	\N	2026-11-19	06:49:27	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	17:29:23	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	XIA0778734	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TCNU5304362	HC	40	\N	FCL	DRY	\N	2026-11-19	10:19:22	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	05:12:56	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	COSU6965801847	808951	\N	COSCO SHIPPING LINES CO.	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	CSNU8401226	HC	40	\N	FCL	DRY	\N	2026-10-29	22:28:28	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	06:03:20	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	COSU6965801847	808951	\N	COSCO SHIPPING LINES CO.	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	FFAU8635401	HC	40	\N	FCL	DRY	\N	2026-10-29	04:29:03	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	05:44:24	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	COSU6965801847	808951	\N	COSCO SHIPPING LINES CO.	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	TIIU4696479	HC	40	\N	FCL	DRY	\N	2026-10-29	03:58:21	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	05:31:41	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014674010	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRKU2623050	HC	40	\N	FCL	DRY	\N	2026-11-21	16:47:49	NEGOCIACIONES ANDINA S.A.C.	20934995008	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	10:28:53	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014674029	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRSU2851095	HC	40	\N	FCL	DRY	\N	2026-11-21	01:17:54	IMPORTADORA LOS PINOS S.A.C.	20502119134	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	06:26:09	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014674029	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRSU2456110	HC	40	\N	FCL	DRY	\N	2026-11-21	12:27:23	IMPORTADORA LOS PINOS S.A.C.	20502119134	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-26	23:14:04	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014674992	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRKU3206771	HC	40	\N	FCL	DRY	\N	2026-11-21	10:18:48	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	11:52:16	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014674992	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRSU9819069	HC	40	\N	FCL	DRY	\N	2026-11-21	09:08:19	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	13:30:17	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014674992	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	TCKU6874874	HC	40	\N	FCL	DRY	\N	2026-11-21	08:17:36	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	12:07:34	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014674992	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	TRHU4765506	HC	40	\N	FCL	DRY	\N	2026-11-20	04:56:18	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	13:29:55	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014117860	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	MRKU9997710	HC	40	\N	FCL	DRY	\N	2026-10-30	11:43:59	NEGOCIACIONES SANTA CLARA S.A.C.	20260368576	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	07:34:59	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014117860	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	MRSU8117366	HC	40	\N	FCL	DRY	\N	2026-10-30	22:57:52	NEGOCIACIONES SANTA CLARA S.A.C.	20260368576	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	08:14:29	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014117279	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	MRSU5326655	HC	40	\N	FCL	DRY	\N	2026-10-30	13:19:01	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-05	12:52:58	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014117279	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	MRSU4824231	HC	40	\N	FCL	DRY	\N	2026-10-30	23:44:43	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	12:22:39	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014117279	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	SEKU6579721	HC	40	\N	FCL	DRY	\N	2026-10-30	13:34:35	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-10	11:01:25	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014117279	465047	\N	MAERSK LINE	\N	MAERSK EVERGLADES	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	TLLU5974750	HC	40	\N	FCL	DRY	\N	2026-10-30	15:26:33	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-09	16:15:13	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014888699	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRKU1063033	HC	40	\N	FCL	DRY	\N	2026-11-22	03:29:50	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-30	09:07:01	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014888699	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	MRSU2273459	HC	40	\N	FCL	DRY	\N	2026-11-21	17:47:26	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	10:12:58	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU014888699	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	UETU8061257	HC	40	\N	FCL	DRY	\N	2026-11-21	06:20:12	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-28	10:15:21	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU016074957	791464	\N	MAERSK LINE	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MRSU0174436	HC	40	\N	FCL	DRY	\N	2026-10-25	02:40:32	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-28	10:52:23	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU016074957	791464	\N	MAERSK LINE	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MRSU7522169	HC	40	\N	FCL	DRY	\N	2026-10-24	23:50:44	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-02	11:08:29	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU011952758	846657	\N	MAERSK LINE	\N	MAERSK BOGOR	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MRSU1296660	HC	40	\N	FCL	DRY	\N	2026-11-15	21:31:20	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-18	01:34:28	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	HLCUGY5067234597	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU0763455	HC	40	\N	FCL	DRY	\N	2026-10-18	10:18:17	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-22	22:56:55	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067234597	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU2974544	HC	40	\N	FCL	DRY	\N	2026-10-18	02:05:14	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-22	21:01:15	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067234597	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	UETU1734145	HC	40	\N	FCL	DRY	\N	2026-10-17	21:28:24	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	00:12:14	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067236917	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU4444559	HC	40	\N	FCL	DRY	\N	2026-10-18	09:10:43	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-25	19:03:56	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067236917	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU4610351	HC	40	\N	FCL	DRY	\N	2026-10-18	09:32:08	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-25	22:51:19	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067236917	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU4656054	HC	40	\N	FCL	DRY	\N	2026-10-18	10:28:15	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-25	19:08:44	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067207983	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU1947360	HC	40	\N	FCL	DRY	\N	2026-10-18	10:33:44	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	23:07:39	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067207983	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU3510949	HC	40	\N	FCL	DRY	\N	2026-10-18	11:05:44	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	23:15:35	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067207983	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HPCU4879716	HC	40	\N	FCL	DRY	\N	2026-10-18	10:46:39	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	23:09:10	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067206627	110052	\N	HAPAG-LLOYD AG.	\N	SANTOS EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LEIXOES (ACTUAL)	CALLAO	\N	GCXU5913366	HC	40	\N	FCL	DRY	\N	2026-10-17	05:08:24	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-27	01:36:10	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067206627	110052	\N	HAPAG-LLOYD AG.	\N	SANTOS EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LEIXOES (ACTUAL)	CALLAO	\N	HLBU1869499	HC	40	\N	FCL	DRY	\N	2026-10-17	03:45:47	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-27	01:29:26	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067206627	110052	\N	HAPAG-LLOYD AG.	\N	SANTOS EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LEIXOES (ACTUAL)	CALLAO	\N	TXGU7162444	HC	40	\N	FCL	DRY	\N	2026-10-17	17:40:10	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-27	01:21:12	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067253519	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU1768739	HC	40	\N	FCL	DRY	\N	2026-10-23	04:50:29	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	00:23:20	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067253519	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU2866832	HC	40	\N	FCL	DRY	\N	2026-10-22	21:31:37	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	21:05:39	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067253519	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	SEGU6530537	HC	40	\N	FCL	DRY	\N	2026-10-23	03:22:06	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	21:01:38	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255231	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU4575414	HC	40	\N	FCL	DRY	\N	2026-10-22	20:39:23	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	01:06:27	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255231	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU4778788	HC	40	\N	FCL	DRY	\N	2026-10-22	18:37:16	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	23:24:17	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255231	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU5041882	HC	40	\N	FCL	DRY	\N	2026-10-22	21:39:48	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	03:47:18	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255208	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU2602953	HC	40	\N	FCL	DRY	\N	2026-10-22	05:55:49	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	00:49:22	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255208	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU3120494	HC	40	\N	FCL	DRY	\N	2026-10-23	02:52:05	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	02:00:43	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255208	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU3870333	HC	40	\N	FCL	DRY	\N	2026-10-21	21:11:09	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	00:34:17	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255252	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU3360326	HC	40	\N	FCL	DRY	\N	2026-10-22	14:34:42	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-28	21:49:29	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255252	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU3502821	HC	40	\N	FCL	DRY	\N	2026-10-22	17:11:29	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-30	00:50:55	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255252	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	UETU5787570	HC	40	\N	FCL	DRY	\N	2026-10-22	15:40:31	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-28	21:45:56	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255297	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU2910832	HC	40	\N	FCL	DRY	\N	2026-10-22	14:18:43	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	23:11:35	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255297	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU2233372	HC	40	\N	FCL	DRY	\N	2026-10-23	04:36:14	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	23:15:44	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255297	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TCNU4239072	HC	40	\N	FCL	DRY	\N	2026-10-22	14:03:58	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	23:05:58	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255285	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FANU3727957	HC	40	\N	FCL	DRY	\N	2026-11-06	22:47:22	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	22:37:48	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255285	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FFAU8452720	HC	40	\N	FCL	DRY	\N	2026-11-07	02:24:36	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	21:36:55	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067255285	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	HAMU0867357	HC	40	\N	FCL	DRY	\N	2026-11-07	00:50:34	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	21:44:50	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067259301	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU2793443	HC	40	\N	FCL	DRY	\N	2026-10-22	14:27:38	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	23:49:28	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067259301	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU3296014	HC	40	\N	FCL	DRY	\N	2026-10-22	15:02:57	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	23:54:45	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067259301	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	SEKU6732635	HC	40	\N	FCL	DRY	\N	2026-10-22	15:42:15	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	20:00:39	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067259392	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	GCXU1929277	HC	40	\N	FCL	DRY	\N	2026-10-22	15:32:28	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	00:24:59	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067259392	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU1884066	HC	40	\N	FCL	DRY	\N	2026-10-21	15:14:47	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	00:32:02	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5067259392	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HAMU3621808	HC	40	\N	FCL	DRY	\N	2026-10-22	04:37:02	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	00:29:34	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778434	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	HAMU1830060	HC	40	\N	FCL	DRY	\N	2026-11-07	04:57:29	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	04:43:30	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778434	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	HAMU4709154	HC	40	\N	FCL	DRY	\N	2026-11-07	00:14:39	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	05:35:44	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778434	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	UETU6313072	HC	40	\N	FCL	DRY	\N	2026-11-07	06:50:41	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	03:02:06	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FANU1062934	HC	40	\N	FCL	DRY	\N	2026-11-07	08:20:37	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	03:10:09	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FANU3806399	HC	40	\N	FCL	DRY	\N	2026-11-06	21:40:11	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	02:03:45	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FFAU8428240	HC	40	\N	FCL	DRY	\N	2026-11-06	19:02:22	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-22	19:20:18	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FFAU8783604	HC	40	\N	FCL	DRY	\N	2026-11-06	19:31:06	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	22:49:29	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	GCXU8964217	HC	40	\N	FCL	DRY	\N	2026-11-07	08:10:27	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	22:54:50	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	HAMU4034852	HC	40	\N	FCL	DRY	\N	2026-11-06	22:29:35	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	22:59:54	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063778442	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	TCNU1017786	HC	40	\N	FCL	DRY	\N	2026-11-06	23:56:20	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-22	19:16:25	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063737277	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	TCNU3760661	HC	40	\N	FCL	DRY	\N	2026-11-07	03:11:06	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	15:36:56	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063734527	512495	\N	HAPAG-LLOYD AG.	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	ENNORE	CALLAO	\N	HAMU3332410	HC	40	\N	FCL	DRY	\N	2026-11-15	16:20:09	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	01:31:50	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063734527	512495	\N	HAPAG-LLOYD AG.	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	ENNORE	CALLAO	\N	HAMU3940723	HC	40	\N	FCL	DRY	\N	2026-11-16	03:32:06	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	01:38:49	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUGY5063734527	512495	\N	HAPAG-LLOYD AG.	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	ENNORE	CALLAO	\N	HAMU4218567	HC	40	\N	FCL	DRY	\N	2026-11-15	10:20:20	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	01:13:30	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	CAN3757921	137635	\N	CMA - CGM	\N	CMA CGM ESTELLE	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	ANTWERPEN (ACTUAL)	CALLAO	\N	SGRU2232505	ST	20	\N	FCL	DRY	\N	2026-11-28	00:43:52	CORPORACION EL CONDOR S.A.C.	20127296813	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	HLCUTA30672GFYH6	924167	\N	HAPAG-LLOYD AG.	\N	BUENOS AIRES EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	TTNU8853306	RH	40	\N	FCL	DRY	\N	2026-11-29	20:35:28	NEGOCIACIONES LOS JARDINES S.A.C.	20875089103	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU014888699	837061	\N	MAERSK LINE	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	HASU4499105	HC	40	\N	FCL	DRY	\N	2026-11-21	18:20:13	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU016074957	791464	\N	MAERSK LINE	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	MRKU6128245	HC	40	\N	FCL	DRY	\N	2026-10-25	00:56:29	INVERSIONES MONTE VERDE S.A.C.	20075271914	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU012632022	135644	\N	MAERSK LINE	\N	MAERSK BULAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MRKU6258660	HC	40	\N	FCL	DRY	\N	2026-11-30	02:30:00	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU087057222	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	FFAU9332890	HC	40	\N	FCL	DRY	\N	2026-11-27	17:36:37	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU087053435	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MRSU4894521	HC	40	\N	FCL	DRY	\N	2026-11-27	19:27:26	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU087856615	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MRSU7128788	HC	40	\N	FCL	DRY	\N	2026-11-27	18:31:01	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU087856164	305421	\N	MAERSK LINE	\N	HALSTED	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MRSU5046248	HC	40	\N	FCL	DRY	\N	2026-11-28	00:36:09	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	NGP9090382	799337	\N	CMA - CGM	\N	CMA CGM KIMBERLEY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	CMAU9857302	HC	40	\N	FCL	DRY	\N	2026-11-26	08:43:35	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDCS90977	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	ONEU6271921	HC	40	\N	FCL	DRY	\N	2026-11-24	23:41:21	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDCS95477	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	ONEU1857329	HC	40	\N	FCL	DRY	\N	2026-11-24	15:44:46	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDCS99677	295258	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC ORSOLA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	XIAMEN	CALLAO	\N	GLDU9992567	HC	40	\N	FCL	DRY	\N	2026-11-25	00:08:07	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGB38577	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU6805082	HC	40	\N	FCL	DRY	\N	2026-11-29	09:49:19	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGB32977	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU1792212	HC	40	\N	FCL	DRY	\N	2026-11-29	16:59:44	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGB07577	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU4506328	HC	40	\N	FCL	DRY	\N	2026-11-29	10:26:27	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGB61177	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TGHU2022855	HC	40	\N	FCL	DRY	\N	2026-11-28	02:27:30	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGB68877	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TCNU2311049	HC	40	\N	FCL	DRY	\N	2026-11-27	22:16:51	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGB62277	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	NYKU5288687	HC	40	\N	FCL	DRY	\N	2026-11-27	13:18:01	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGD76277	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	ONEU1048031	HC	40	\N	FCL	DRY	\N	2026-11-28	03:29:58	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGF84977	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	ONEU4800224	HC	40	\N	FCL	DRY	\N	2026-11-29	14:48:47	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGF86477	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	CRXU9820101	HC	40	\N	FCL	DRY	\N	2026-11-29	11:38:20	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGJ30577	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	TRHU7414974	HC	40	\N	FCL	DRY	\N	2026-11-29	13:06:02	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGJ35977	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	MOTU0419820	HC	40	\N	FCL	DRY	\N	2026-11-29	13:00:24	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGJ03577	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	BEAU5302891	HC	40	\N	FCL	DRY	\N	2026-11-28	01:32:18	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6BDGJ02977	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TLLU5678614	HC	40	\N	FCL	DRY	\N	2026-11-28	03:37:44	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYNB6JJF181277	743616	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	HMM IVY	\N	\N	\N	\N	AGENCIA DE ADUANAS LAMBDA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	ONEU4471622	HC	40	\N	FCL	DRY	\N	2026-11-28	22:22:55	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYSZPGT2348177	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FFAU6864923	HC	40	\N	FCL	DRY	\N	2026-11-27	14:10:02	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYSZPGT2035677	924167	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	BUENOS AIRES EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	TGCU0062064	HC	40	\N	FCL	DRY	\N	2026-11-30	11:57:29	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYSZPGU7155477	375687	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC NOA ARIELA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	BEAU2411311	HC	40	\N	FCL	DRY	\N	2026-11-28	04:18:52	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	ONEYTA6DB4946477	700393	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	ONE SERENITY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	TRHU4221987	HC	40	\N	FCL	DRY	\N	2026-11-29	16:31:42	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	SEL0399734	910491	\N	CMA - CGM	\N	CMA CGM NEVADA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	KAMPONG SAOM	CALLAO	\N	FSCU4610675	ST	40	\N	FCL	DRY	\N	2026-11-26	16:30:01	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	TAOG67985177	565978	\N	PACIFIC INTERNATIONAL LINES LT	\N	YM SUCCESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	BSIU8073248	HC	40	\N	FCL	DRY	\N	2026-11-29	19:40:09	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	TAOG67985177	565978	\N	PACIFIC INTERNATIONAL LINES LT	\N	YM SUCCESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	GCXU5067988	HC	40	\N	FCL	DRY	\N	2026-11-29	20:59:32	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	TAOG67985177	565978	\N	PACIFIC INTERNATIONAL LINES LT	\N	YM SUCCESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	PCIU9199001	HC	40	\N	FCL	DRY	\N	2026-11-29	18:04:22	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	TJN3733797	910491	\N	CMA - CGM	\N	CMA CGM NEVADA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	KAMPONG SAOM	CALLAO	\N	CMAU0569394	ST	20	\N	FCL	DRY	\N	2026-11-26	23:40:52	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	TJN3733797	910491	\N	CMA - CGM	\N	CMA CGM NEVADA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	KAMPONG SAOM	CALLAO	\N	GLDU9558801	ST	20	\N	FCL	DRY	\N	2026-11-26	23:06:12	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	TJN3733797	910491	\N	CMA - CGM	\N	CMA CGM NEVADA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	KAMPONG SAOM	CALLAO	\N	TCKU3563565	ST	20	\N	FCL	DRY	\N	2026-11-26	21:53:28	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	YGG7360594	910491	\N	CMA - CGM	\N	CMA CGM NEVADA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	KAMPONG SAOM	CALLAO	\N	TIIU9654795	HC	40	\N	FCL	DRY	\N	2026-11-26	21:07:26	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	3711641424	124387	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	BALTIMORE	CALLAO	\N	MRSU0382492	ST	20	\N	FCL	DRY	\N	2026-11-20	22:21:57	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	16:19:02	MAEU012372688	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	3711641675	489741	\N	HAPAG-LLOYD AG.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	TLLU2513251	ST	20	\N	FCL	DRY	\N	2026-11-20	13:03:54	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	06:32:57	HLCUBO0067297760	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	3718367180	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	ONEU1081390	ST	20	\N	FCL	DRY	\N	2026-11-21	02:03:19	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	14:10:30	ONEYBOGG72603577	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	834-06-73475-834734	472575	\N	HAPAG-LLOYD AG.	\N	MANZANILLO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	HLBU9382526	RH	40	\N	FCL	DRY	\N	2026-10-20	18:02:27	EXPORTADORA CRUZ DEL SUR S.A.C.	20283946194	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-22	09:15:41	HLCUTS30678AUHM4	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	BREM6815/06	251552	\N	HAPAG-LLOYD AG.	\N	MAERSK ACADIA	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	ASUNCION	CALLAO	\N	CAIU7502975	ST	20	\N	FCL	DRY	\N	2026-10-16	11:35:59	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-27	00:12:35	HLCUSS4067859413	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	BREM6819/06	251552	\N	HAPAG-LLOYD AG.	\N	MAERSK ACADIA	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	ASUNCION	CALLAO	\N	UETU2821964	ST	20	\N	FCL	DRY	\N	2026-10-16	10:53:03	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-28	00:11:02	HLCUSS4067858737	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	DE0BRE777754979	120842	\N	HAPAG-LLOYD AG.	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	CARTAGENA (ACTUAL)	CALLAO	\N	CAIU3375640	ST	20	\N	FCL	DRY	\N	2026-10-31	09:13:58	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	09:23:36	HLCUHAM0671BMPT2	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	DE0BRE777754979	120842	\N	HAPAG-LLOYD AG.	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	CARTAGENA (ACTUAL)	CALLAO	\N	HLBU2641245	ST	20	\N	FCL	DRY	\N	2026-10-31	23:54:33	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	13:21:24	HLCUHAM0671BMPT2	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	DE0BRE777754435	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	FCIU6287290	ST	20	\N	FCL	DRY	\N	2026-11-07	05:15:49	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	11:19:34	HLCUHAM067829937	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	DE0BRE777754435	779106	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	TGBU5242701	ST	20	\N	FCL	DRY	\N	2026-11-07	05:19:18	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	04:46:14	HLCUHAM067829937	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSBU5109300	ST	40	\N	FCL	DRY	\N	2026-11-05	13:33:26	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:19:41	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSBU7532163	ST	40	\N	FCL	DRY	\N	2026-11-05	02:58:05	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-23	04:57:33	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSMU5748732	ST	40	\N	FCL	DRY	\N	2026-11-05	13:54:25	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:29:42	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU5011693	ST	40	\N	FCL	DRY	\N	2026-11-05	07:53:23	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:31:51	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU5190747	ST	40	\N	FCL	DRY	\N	2026-11-05	14:10:30	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:33:13	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU6516247	ST	40	\N	FCL	DRY	\N	2026-11-05	14:08:37	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:35:21	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	MDE7755351	110052	\N	ORIENT OVERSEAS CONTAINER LINE	\N	SANTOS EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	LEIXOES (ACTUAL)	CALLAO	\N	OOLU0795054	ST	20	\N	FCL	DRY	\N	2026-10-17	20:49:46	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-26	00:42:40	OOLU9744088827	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	MDE7755974	120842	\N	ORIENT OVERSEAS CONTAINER LINE	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	CARTAGENA (ACTUAL)	CALLAO	\N	TLLU2708572	ST	20	\N	FCL	DRY	\N	2026-10-31	04:58:50	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-12	02:28:51	OOLU9744517427	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	CXDU2152940	ST	40	\N	FCL	DRY	\N	2026-11-05	11:47:27	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:11:08	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	FFAU2790695	ST	40	\N	FCL	DRY	\N	2026-11-04	17:24:53	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:13:42	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MEDU7292421	ST	40	\N	FCL	DRY	\N	2026-11-04	22:08:17	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	15:14:44	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSDU5426236	ST	40	\N	FCL	DRY	\N	2026-11-04	16:19:50	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:17:50	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSDU8718313	ST	40	\N	FCL	DRY	\N	2026-11-05	08:17:27	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	15:15:59	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSMU5491618	ST	40	\N	FCL	DRY	\N	2026-11-05	08:03:05	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	15:17:18	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	NGB7332677	743814	\N	HYUNDAI MERCHANT MARINE CO.LTD	\N	EMERALD TOWER	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	HMMU5414554	RH	40	\N	FCL	DRY	\N	2026-11-15	08:29:00	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	02:40:25	HDMUNBOZ2RR46777	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	PRUMI0673194	861133	\N	MAERSK LINE	\N	MAERSK BATAM	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	CAXU1563830	FR	40	\N	FCL	DRY	\N	2026-11-01	09:44:45	DISTRIBUIDORA LA ESPERANZA S.A.C.	20948058627	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-12	10:25:56	MAEU016911363	GENERAL	\N	\N	demo	2026-12-01 21:34:42.63424+00	f
IMPO	PRUMI0673194	861133	\N	MAERSK LINE	\N	MAERSK BATAM	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	MAEU6454883	FR	40	\N	FCL	DRY	\N	2026-11-01	09:29:01	DISTRIBUIDORA LA ESPERANZA S.A.C.	20948058627	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-12	10:34:08	MAEU016911363	GENERAL	\N	\N	demo	2026-12-01 21:34:42.63424+00	f
IMPO	RAF7479605	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	QINGXI	CALLAO	\N	MRSU1209732	ST	20	\N	FCL	DRY	\N	2026-10-27	17:52:56	INDUSTRIAS PUERTO NUEVO S.A.C.	20828627920	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-09	06:26:27	MAEU016370096	GENERAL	\N	\N	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S415547	364090	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC DAR ES SALAAM III	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	MEDU3549403	ST	20	\N	FCL	DRY	\N	2026-11-17	15:24:04	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	12:15:43	MEDUAFZ33490	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S415547	364090	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC DAR ES SALAAM III	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	SEKU1304974	ST	20	\N	FCL	DRY	\N	2026-11-18	02:38:25	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	09:39:41	MEDUAFZ33490	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SHP7345425	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	ONEU2226288	ST	20	\N	FCL	DRY	\N	2026-11-21	05:17:12	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	08:38:27	ONEYBOGG72028677	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C72619	364244	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC LEILA	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	JAWAHARLAL NEHRU (NHAVA SHEVA)	CALLAO	\N	TRHU0544174	ST	20	\N	FCL	DRY	\N	2026-11-16	05:05:59	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-23	13:53:44	MEDUFT449406	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C72804	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	HLXU6397807	ST	20	\N	FCL	DRY	\N	2026-10-25	17:38:24	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	01:06:47	HLCUSS4067267657	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37342	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	FANU1339130	ST	20	\N	FCL	DRY	\N	2026-10-24	18:38:26	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-28	21:52:13	HLCUSS4067223456	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37342	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	HLBU3447912	ST	20	\N	FCL	DRY	\N	2026-10-24	23:03:32	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-03	23:55:04	HLCUSS4067223456	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37367	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	HLXU1250095	ST	20	\N	FCL	DRY	\N	2026-10-24	16:40:37	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	23:16:20	HLCUSS40672AQNK3	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37367	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	TGBU2623392	ST	20	\N	FCL	DRY	\N	2026-10-25	18:21:43	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-29	23:03:34	HLCUSS40672AQNK3	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37363	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	CAAU2113108	ST	20	\N	FCL	DRY	\N	2026-10-25	10:13:37	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-01	23:32:09	HLCUSS40672AQNT7	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37363	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	HLBU2342291	ST	20	\N	FCL	DRY	\N	2026-10-25	10:35:27	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-01	21:30:10	HLCUSS40672AQNT7	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37360	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	CAIU3875219	ST	20	\N	FCL	DRY	\N	2026-10-24	16:14:27	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-04	23:38:20	HLCUSS40672AQNU3	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SMX06C37360	791464	\N	HAPAG-LLOYD AG.	\N	TOKYO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	HLBU4012750	ST	20	\N	FCL	DRY	\N	2026-10-24	23:24:04	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-02	23:25:04	HLCUSS40672AQNU3	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SZSD06723326	604366	\N	HYUNDAI MERCHANT MARINE CO.LTD	\N	SAPPHIRE TOWER	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	TEMU9687819	RH	40	\N	FCL	DRY	\N	2026-11-08	09:14:09	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	06:16:01	HDMUSHAM36525377	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	TCSH06727727	275443	\N	HYUNDAI MERCHANT MARINE CO.LTD	\N	RIO DE JANEIRO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	HMMU5010399	RH	40	\N	FCL	DRY	\N	2026-11-09	22:25:38	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-13	05:40:20	HDMUSHAZ7QL66677	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	TCSH06727394	604366	\N	HYUNDAI MERCHANT MARINE CO.LTD	\N	SAPPHIRE TOWER	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	KOCU2231582	ST	20	\N	FCL	DRY	\N	2026-11-08	05:09:00	COMERCIALIZADORA VILLA RICA S.A.C.	20578275747	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-10	05:15:20	HDMUSHAZUAP77377	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	TLEXP6727224	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MSKU8732370	ST	20	\N	FCL	DRY	\N	2026-11-18	05:38:41	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	12:18:47	MAEU012722856	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	WLC67203313	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	XINGANG	CALLAO	\N	GESU9195607	RH	40	\N	FCL	DRY	\N	2026-11-04	14:17:54	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-12	02:31:14	MEDUACK91278	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	WLC67203313	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	XINGANG	CALLAO	\N	SZLU9082532	RH	40	\N	FCL	DRY	\N	2026-11-04	21:22:32	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-12	02:42:56	MEDUACK91278	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	YC04401330	473427	\N	HAPAG-LLOYD AG.	\N	BUENAVENTURA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	CHONGQING - CKG	CALLAO	\N	HLBU9576394	RH	40	\N	FCL	DRY	\N	2026-11-15	05:31:22	INDUSTRIAS LA UNION S.A.C.	20792586121	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	08:54:51	HLCUTA30672FNUM0	GENERAL	\N	\N	demo	2026-12-01 21:34:42.63424+00	f
IMPO	3711560520	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MIEU3496536	HC	40	\N	FCL	DRY	\N	2026-11-03	03:07:46	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	23:27:17	MAEU011381273	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711560520	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MRSU2305690	HC	40	\N	FCL	DRY	\N	2026-11-03	06:07:09	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	06:18:21	MAEU011381273	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711560520	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MRSU9728101	HC	40	\N	FCL	DRY	\N	2026-11-03	06:24:32	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	09:42:24	MAEU011381273	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711641427	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	MRSU2386326	HC	40	\N	FCL	DRY	\N	2026-10-27	04:20:21	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	06:16:46	MAEU012372434	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711641427	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	MRSU2231290	HC	40	\N	FCL	DRY	\N	2026-10-27	05:00:43	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	07:43:48	MAEU012372434	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711641427	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	UETU8142929	HC	40	\N	FCL	DRY	\N	2026-10-27	04:40:27	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	06:07:20	MAEU012372434	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711641424	124387	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	BALTIMORE	CALLAO	\N	GAOU7653498	HC	40	\N	FCL	DRY	\N	2026-11-23	00:29:13	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	12:49:28	MAEU012372688	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711641424	124387	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	BALTIMORE	CALLAO	\N	MRSU6809149	HC	40	\N	FCL	DRY	\N	2026-11-23	03:18:14	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	08:38:29	MAEU012372688	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711648366	978393	\N	HAPAG-LLOYD AG.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	FANU3593570	HC	40	\N	FCL	DRY	\N	2026-10-29	13:47:56	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	06:59:00	HLCUBO0067297341	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711648366	978393	\N	HAPAG-LLOYD AG.	\N	MSC JULIETTE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	PUSAN (ACTUAL)	CALLAO	\N	HAMU2911654	HC	40	\N	FCL	DRY	\N	2026-10-29	02:16:26	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	03:54:10	HLCUBO0067297341	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	00CLO72067730	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRKU4545846	HC	40	\N	FCL	DRY	\N	2026-10-19	23:14:15	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	20:56:39	MAEU012094768	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	00CLO72067735	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	MRSU7222109	HC	40	\N	FCL	DRY	\N	2026-10-27	05:10:10	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	08:16:58	MAEU012372013	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	00CLO37067734	124387	\N	MAERSK LINE	\N	MAERSK JALAN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	BALTIMORE	CALLAO	\N	CAAU9021261	HC	40	\N	FCL	DRY	\N	2026-11-23	02:04:40	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	19:51:51	MAEU087551324	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	06ST37773562	282462	\N	MAERSK LINE	\N	MAERSK BAYETE	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	TANGER MED	CALLAO	\N	MRSU8201538	HC	40	\N	FCL	DRY	\N	2026-10-24	10:50:18	COMERCIALIZADORA EL ROBLE S.A.C.	20433168276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-02	08:56:34	MAEU016545043	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	06ST37773511	303587	\N	MAERSK LINE	\N	FORT DESAIX	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	SEKU6466108	HC	40	\N	FCL	DRY	\N	2026-11-08	10:41:02	COMERCIALIZADORA EL ROBLE S.A.C.	20433168276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	12:53:58	MAEU016565089	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	06ST37773869	846657	\N	MAERSK LINE	\N	MAERSK BOGOR	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MRKU2559291	HC	40	\N	FCL	DRY	\N	2026-11-16	13:13:37	COMERCIALIZADORA EL ROBLE S.A.C.	20433168276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	12:00:22	MAEU011025991	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	633IOA70399	295014	\N	HAPAG-LLOYD AG.	\N	DUSSELDORF EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	FANU1863086	HC	40	\N	FCL	DRY	\N	2026-11-14	16:52:20	DISTRIBUIDORA LA VICTORIA S.A.C.	20624041951	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-19	08:37:31	HLCUIT3063777966	GENERAL	\N	\N	demo	2026-12-01 21:34:43.143361+00	f
IMPO	CLO7753919	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FANU1813130	HC	40	\N	FCL	DRY	\N	2026-10-23	05:24:53	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-24	05:50:11	HLCUBO0067272439	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	CLO7753919	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	NIDU7218989	HC	40	\N	FCL	DRY	\N	2026-10-21	18:43:00	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-24	09:32:07	HLCUBO0067272439	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	CLO7753919	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TXGU6226349	HC	40	\N	FCL	DRY	\N	2026-10-21	05:22:22	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-24	05:58:58	HLCUBO0067272439	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	CLO7753155	421399	\N	HAPAG-LLOYD AG.	\N	MSC VIRGO	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TCLU1702139	HC	40	\N	FCL	DRY	\N	2026-10-23	01:57:46	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-24	07:49:43	HLCUBO0067293696	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	GOSZX06727322	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MEDU7917798	HC	40	\N	FCL	DRY	\N	2026-10-23	08:57:04	NEGOCIACIONES SAN MIGUEL S.A.C.	20068560323	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	09:56:52	MEDUACV46066	GENERAL	\N	\N	demo	2026-12-01 21:34:43.143361+00	f
IMPO	KCSSZP06727318	407817	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC KRYSTAL	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MSNU5082655	HC	40	\N	FCL	DRY	\N	2026-11-22	18:08:19	CORPORACION EL SOL S.A.C.	20330338955	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-28	03:37:32	MEDUAHN16985	GENERAL	\N	\N	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070678078	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRSU3829959	HC	40	\N	FCL	DRY	\N	2026-10-21	11:34:29	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	09:55:02	MAEU014037133	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070678078	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRSU5780760	HC	40	\N	FCL	DRY	\N	2026-10-21	13:52:44	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-23	09:56:15	MAEU014037133	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070678911	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRKU9243221	HC	40	\N	FCL	DRY	\N	2026-10-20	05:07:01	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-28	07:08:16	MAEU014929437	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070678911	878549	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MRSU3432468	HC	40	\N	FCL	DRY	\N	2026-10-20	03:41:16	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-29	06:29:45	MAEU014929437	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672739	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	CAAU4575363	HC	40	\N	FCL	DRY	\N	2026-10-23	06:40:44	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	12:36:35	MEDUACH60399	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672739	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	FFAU1762169	HC	40	\N	FCL	DRY	\N	2026-10-23	03:58:59	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	18:14:17	MEDUACH60399	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672739	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSDU5125952	HC	40	\N	FCL	DRY	\N	2026-10-23	03:30:42	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	18:15:38	MEDUACH60399	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672739	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSDU7974774	HC	40	\N	FCL	DRY	\N	2026-10-22	21:44:39	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	12:38:01	MEDUACH60399	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672739	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSNU6772953	HC	40	\N	FCL	DRY	\N	2026-10-23	02:08:39	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	12:39:27	MEDUACH60399	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672739	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	TGBU7725674	HC	40	\N	FCL	DRY	\N	2026-10-23	02:18:12	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-27	18:18:30	MEDUACH60399	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672584	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MSKU1085137	HC	40	\N	FCL	DRY	\N	2026-11-18	06:29:50	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	11:34:20	MAEUKA7708698	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	FDCU6092010	HC	40	\N	FCL	DRY	\N	2026-11-05	06:04:00	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:18:17	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSBU5149664	HC	40	\N	FCL	DRY	\N	2026-11-05	08:08:17	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:21:28	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSDU5021480	HC	40	\N	FCL	DRY	\N	2026-11-05	12:06:54	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:23:18	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSMU5492147	HC	40	\N	FCL	DRY	\N	2026-11-04	22:23:55	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-18	11:57:40	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU5017686	HC	40	\N	FCL	DRY	\N	2026-11-04	22:13:23	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	18:25:25	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU3092192	HC	40	\N	FCL	DRY	\N	2026-11-04	21:03:33	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-18	07:41:30	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU8422358	HC	40	\N	FCL	DRY	\N	2026-11-05	13:54:17	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-17	10:39:33	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	MEV06/06389	422503	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC MUGE	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	BARCELONA (ACTUAL)	CALLAO	\N	CAIU7754339	HC	40	\N	FCL	DRY	\N	2026-10-16	01:21:45	DISTRIBUIDORA EL SOL S.A.C.	20830504070	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-24	14:39:20	MEDUMD819465	GENERAL	\N	\N	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	FFAU2511358	HC	40	\N	FCL	DRY	\N	2026-11-04	17:35:17	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:12:21	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	GAOU7499649	HC	40	\N	FCL	DRY	\N	2026-11-05	14:03:24	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:14:45	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MEDU7059702	HC	40	\N	FCL	DRY	\N	2026-11-04	19:58:55	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:16:05	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSDU5492958	HC	40	\N	FCL	DRY	\N	2026-11-04	21:13:23	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:19:05	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSMU7031442	HC	40	\N	FCL	DRY	\N	2026-11-04	18:31:54	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:20:29	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU5305928	HC	40	\N	FCL	DRY	\N	2026-11-04	22:18:46	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	15:18:21	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU7255430	HC	40	\N	FCL	DRY	\N	2026-11-05	11:16:27	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:21:42	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU8641850	HC	40	\N	FCL	DRY	\N	2026-11-04	15:16:13	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	15:19:24	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727080	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	MSNU9903656	HC	40	\N	FCL	DRY	\N	2026-11-04	18:38:00	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	14:23:05	MEDUACK93738	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	BMOU3113018	HC	40	\N	FCL	DRY	\N	2026-11-09	13:45:34	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	19:33:51	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	CAIU7240155	HC	40	\N	FCL	DRY	\N	2026-11-09	12:13:00	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-30	18:05:19	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	CXDU0180958	HC	40	\N	FCL	DRY	\N	2026-11-09	11:24:10	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	16:32:04	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	DFSU7744883	HC	40	\N	FCL	DRY	\N	2026-11-09	12:20:35	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	19:34:57	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	FCIU9454581	HC	40	\N	FCL	DRY	\N	2026-11-09	16:11:46	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-30	18:06:23	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	FFAU2277574	HC	40	\N	FCL	DRY	\N	2026-11-09	15:36:35	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-30	18:07:37	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MEDU5286820	HC	40	\N	FCL	DRY	\N	2026-11-09	13:48:23	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	19:36:06	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSDU8607557	HC	40	\N	FCL	DRY	\N	2026-11-09	14:28:56	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-30	18:08:44	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSMU6590019	HC	40	\N	FCL	DRY	\N	2026-11-09	17:48:50	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	16:34:50	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSMU7896636	HC	40	\N	FCL	DRY	\N	2026-11-09	10:30:11	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	16:36:07	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSNU7791500	HC	40	\N	FCL	DRY	\N	2026-11-09	14:21:21	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-30	18:09:44	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSNU8147889	HC	40	\N	FCL	DRY	\N	2026-11-09	10:11:35	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	16:37:22	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSNU9197288	HC	40	\N	FCL	DRY	\N	2026-11-09	10:21:20	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	19:37:18	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	TLLU8739230	HC	40	\N	FCL	DRY	\N	2026-11-09	11:43:30	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	16:38:38	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	NBJH06727491	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	UETU7203254	HC	40	\N	FCL	DRY	\N	2026-11-09	13:38:45	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	19:38:20	MEDUACL72438	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	OP77711930	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	FANU4404542	HC	40	\N	FCL	DRY	\N	2026-10-17	23:30:12	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-21	23:59:18	HLCUGY5067236507	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	OP77711930	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU5089361	HC	40	\N	FCL	DRY	\N	2026-10-18	00:51:51	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-21	23:14:01	HLCUGY5067236507	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	OP77711930	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	SEKU6737956	HC	40	\N	FCL	DRY	\N	2026-10-18	05:16:01	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-21	23:12:44	HLCUGY5067236507	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	OP77711930	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	UETU5897109	HC	40	\N	FCL	DRY	\N	2026-10-17	23:21:41	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-21	23:20:49	HLCUGY5067236507	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	RAF7435444	127159	\N	MAERSK LINE	\N	MAERSK SALINA	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	QINGXI	CALLAO	\N	MRSU6935975	HC	40	\N	FCL	DRY	\N	2026-10-28	01:50:05	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-06	06:21:21	MAEU014478618	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SHP7393497	518498	\N	HAPAG-LLOYD AG.	\N	MSC CHIYO	\N	\N	\N	\N	AGENCIA DE ADUANAS ZETA S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	HAMU4920450	HC	40	\N	FCL	DRY	\N	2026-10-18	10:39:40	COMERCIALIZADORA LOS ANDES S.A.C.	20462522551	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-21	07:49:00	HLCUBO0067276260	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SHP7344779	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	TXGU8360450	HC	40	\N	FCL	DRY	\N	2026-11-22	16:11:09	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	19:12:05	ONEYBOGG72936477	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SHP7344778	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	NYKU4963250	HC	40	\N	FCL	DRY	\N	2026-11-22	01:13:46	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-26	19:41:01	ONEYBOGG72932877	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SHP7344416	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	TCLU6254490	HC	40	\N	FCL	DRY	\N	2026-11-22	02:19:47	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	13:30:32	ONEYBOGG72967977	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SHP7346794	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	NYKU0760851	HC	40	\N	FCL	DRY	\N	2026-11-22	01:43:21	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-27	10:52:50	ONEYBOGG72475277	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SHP7342532	615850	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	NYKU5885002	HC	40	\N	FCL	DRY	\N	2026-11-22	03:31:53	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	12:23:29	ONEYBOGG72169977	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SWOSZX06723288	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS RHO S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	SUDU6035390	RH	40	\N	FCL	DRY	\N	2026-11-21	19:45:49	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-25	06:07:18	MAEU011317117	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	VL/HBL/36555	146846	\N	EVERGREEN MARINE CORP.	\N	TAMPA TRIUMPH	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TIIU4739190	HC	40	\N	FCL	DRY	\N	2026-11-14	02:42:10	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	09:30:51	EGLV370677786475	GENERAL	\N	\N	demo	2026-12-01 21:34:43.143361+00	f
IMPO	WLC67234354	399775	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC BRIDGEPORT	\N	\N	\N	\N	AGENCIA DE ADUANAS RHO S.A.C.	\N	\N	CALLAO	\N	TIANJIN BINHAI INTERNAT. APT	CALLAO	\N	MSNU5087560	HC	40	\N	FCL	DRY	\N	2026-11-09	13:41:01	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-21	12:33:21	MEDUACK70188	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSBU7000556	HC	40	\N	FCL	DRY	\N	2026-10-23	06:05:49	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	06:25:22	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSDU8490060	HC	40	\N	FCL	DRY	\N	2026-10-23	04:56:41	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	05:26:46	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSDU8651797	HC	40	\N	FCL	DRY	\N	2026-10-23	05:15:14	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	10:49:55	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSDU3705885	HC	40	\N	FCL	DRY	\N	2026-10-23	05:06:25	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-30	06:42:08	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSMU0209152	HC	40	\N	FCL	DRY	\N	2026-10-23	05:57:46	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-30	04:46:45	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	TEMU8751554	HC	40	\N	FCL	DRY	\N	2026-10-23	04:46:31	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-05	08:07:58	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	UETU6880224	HC	40	\N	FCL	DRY	\N	2026-10-23	03:10:15	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	04:11:38	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	FFAU3925141	HC	40	\N	FCL	DRY	\N	2026-10-23	09:38:04	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	09:14:18	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSDU5653728	HC	40	\N	FCL	DRY	\N	2026-10-23	06:26:25	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-31	11:27:25	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSMU4812781	HC	40	\N	FCL	DRY	\N	2026-10-23	02:43:24	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-31	11:28:38	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSMU5542762	HC	40	\N	FCL	DRY	\N	2026-10-23	07:57:24	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	09:16:13	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSMU7822063	HC	40	\N	FCL	DRY	\N	2026-10-23	05:01:45	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-31	11:29:53	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	MSNU9004898	HC	40	\N	FCL	DRY	\N	2026-10-23	05:44:06	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-31	11:31:40	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	TCNU1150870	HC	40	\N	FCL	DRY	\N	2026-10-23	07:33:54	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-03	09:18:10	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	ZSSZX06780535	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	TCNU1237559	HC	40	\N	FCL	DRY	\N	2026-10-23	02:22:18	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-31	11:32:57	MEDUACI37129	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	3711641675	489741	\N	HAPAG-LLOYD AG.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	FANU3992122	HC	40	\N	FCL	DRY	\N	2026-11-22	09:18:24	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	03:41:17	HLCUBO0067297760	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	3711641675	489741	\N	HAPAG-LLOYD AG.	\N	ONE SHINE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - MEXICO (ACTUAL)	CALLAO	\N	HAMU9405257	HC	40	\N	FCL	DRY	\N	2026-11-22	08:49:39	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	06:01:38	HLCUBO0067297760	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	631550178	581121	\N	ZIM INTEGRATED SHIPPING SERVIC	\N	ST. JOHN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	HALIFAX (ACTUAL)	CALLAO	\N	UETU5737420	HC	40	\N	FCL	DRY	\N	2026-10-15	21:24:13	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-20	08:21:02	ZIMUMTL290675	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	631550100	581121	\N	ZIM INTEGRATED SHIPPING SERVIC	\N	ST. JOHN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	HALIFAX (ACTUAL)	CALLAO	\N	CAAU9386444	HC	40	\N	FCL	DRY	\N	2026-10-16	00:24:42	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-21	00:05:44	ZIMUMTL290831	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	631550197	704107	\N	ZIM INTEGRATED SHIPPING SERVIC	\N	CONTSHIP CUP	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MIAMI	CALLAO	\N	ZCSU7551751	HC	40	\N	FCL	DRY	\N	2026-11-12	16:41:09	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	20:33:03	ZIMUMTL295763	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	631550193	704107	\N	ZIM INTEGRATED SHIPPING SERVIC	\N	CONTSHIP CUP	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	MIAMI	CALLAO	\N	TLLU4863449	HC	40	\N	FCL	DRY	\N	2026-11-12	14:46:27	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	15:57:57	ZIMUMTL295760	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	631550143	845052	\N	ZIM INTEGRATED SHIPPING SERVIC	\N	ST. JOHN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NEW YORK	CALLAO	\N	ZCSU7184363	HC	40	\N	FCL	DRY	\N	2026-11-20	05:02:58	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-30	15:11:49	ZIMUMTL295060	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	631550140	845052	\N	ZIM INTEGRATED SHIPPING SERVIC	\N	ST. JOHN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NEW YORK	CALLAO	\N	ZCSU7417151	HC	40	\N	FCL	DRY	\N	2026-11-20	00:53:21	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-30	15:55:34	ZIMUMTL295065	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	631550148	845052	\N	ZIM INTEGRATED SHIPPING SERVIC	\N	ST. JOHN	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA S.A.C.	\N	\N	CALLAO	\N	NEW YORK	CALLAO	\N	CAIU4477760	HC	40	\N	FCL	DRY	\N	2026-11-19	22:25:43	DISTRIBUIDORA BUENAVENTURA S.A.C.	20220476244	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-12-01	03:43:12	ZIMUMTL295552	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753914	299686	\N	HAPAG-LLOYD AG.	\N	POSORJA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	BEAU4657840	HC	40	\N	FCL	DRY	\N	2026-10-16	20:33:26	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-20	05:20:22	HLCUBO0067272456	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753914	299686	\N	HAPAG-LLOYD AG.	\N	POSORJA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	HLBU2456355	HC	40	\N	FCL	DRY	\N	2026-10-16	16:21:30	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-20	10:43:43	HLCUBO0067272456	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753914	299686	\N	HAPAG-LLOYD AG.	\N	POSORJA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	UACU6066316	HC	40	\N	FCL	DRY	\N	2026-10-16	17:44:30	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-20	10:39:25	HLCUBO0067272456	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753151	512495	\N	HAPAG-LLOYD AG.	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ENNORE	CALLAO	\N	BMOU5498599	HC	40	\N	FCL	DRY	\N	2026-11-15	12:02:47	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-17	04:45:37	HLCUBO0067293290	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753151	512495	\N	HAPAG-LLOYD AG.	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ENNORE	CALLAO	\N	HLBU2831950	HC	40	\N	FCL	DRY	\N	2026-11-15	22:52:05	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	10:41:48	HLCUBO0067293290	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753151	512495	\N	HAPAG-LLOYD AG.	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ENNORE	CALLAO	\N	HLXU8621433	HC	40	\N	FCL	DRY	\N	2026-11-15	17:26:25	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	10:56:40	HLCUBO0067293290	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753152	146846	\N	EVERGREEN MARINE CORP.	\N	TAMPA TRIUMPH	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EITU8066630	HC	40	\N	FCL	DRY	\N	2026-11-14	02:41:50	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-16	06:21:24	EGLV133677792674	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	CLO7753152	146846	\N	EVERGREEN MARINE CORP.	\N	TAMPA TRIUMPH	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EITU8210809	HC	40	\N	FCL	DRY	\N	2026-11-12	23:30:59	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-16	08:32:52	EGLV133677792674	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	JHNB0673462	808951	\N	CMA - CGM	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	TCLU5035271	HC	40	\N	FCL	DRY	\N	2026-10-29	04:26:44	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-10	03:09:09	NGP9334541	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	JHNB0673462	808951	\N	CMA - CGM	\N	CMA CGM BUZIOS	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	DALIAN (ACTUAL)	CALLAO	\N	TCLU3130881	HC	40	\N	FCL	DRY	\N	2026-10-28	14:31:24	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-10	03:41:48	NGP9334541	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	KLSCL06377758	278239	\N	ORIENT OVERSEAS CONTAINER LINE	\N	CMA CGM CARL ANTOINE	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	CBHU7034616	HC	40	\N	FCL	DRY	\N	2026-11-03	23:42:59	DISTRIBUIDORA BELLAVISTA S.A.C.	20121767229	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-06	08:07:13	OOLU0597227067	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	KLSCL06337737	362145	\N	ORIENT OVERSEAS CONTAINER LINE	\N	CALLAO EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	OOCU7651601	HC	40	\N	FCL	DRY	\N	2026-11-26	18:42:48	DISTRIBUIDORA BELLAVISTA S.A.C.	20121767229	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	OOLU0595069877	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	NPECLL706205	120842	\N	HAPAG-LLOYD AG.	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	CARTAGENA (ACTUAL)	CALLAO	\N	TCKU4564967	HC	40	\N	FCL	DRY	\N	2026-11-01	04:23:33	INDUSTRIAS COSTA AZUL S.A.C.	20995163820	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-11	16:06:59	HLCURTM067274460	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	NSHEC067269390	377052	\N	EVERGREEN MARINE CORP.	\N	EVER FRONT	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EGSU9705723	HC	40	\N	FCL	DRY	\N	2026-11-21	05:06:20	DISTRIBUIDORA LOS OLIVOS S.A.C.	20367041022	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	06:48:30	EGLV390675104453	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	NSHEC067269390	377052	\N	EVERGREEN MARINE CORP.	\N	EVER FRONT	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TXGU6817444	HC	40	\N	FCL	DRY	\N	2026-11-21	04:48:41	DISTRIBUIDORA LOS OLIVOS S.A.C.	20367041022	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-27	16:30:50	EGLV390675104453	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SAOA97535	251552	\N	HAPAG-LLOYD AG.	\N	MAERSK ACADIA	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ASUNCION	CALLAO	\N	FFAU5457559	HC	40	\N	FCL	DRY	\N	2026-10-16	14:08:11	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-20	05:56:21	HLCUSS4067856549	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SAOA97174	463429	\N	HAPAG-LLOYD AG.	\N	SEASPAN EMPIRE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	HAMU2537586	HC	40	\N	FCL	DRY	\N	2026-11-06	04:57:52	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-10	10:00:46	HLCUSS4067241078	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SAOA97178	366407	\N	HAPAG-LLOYD AG.	\N	MAERSK REDWOOD	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	HAMU3085351	HC	40	\N	FCL	DRY	\N	2026-11-28	13:11:19	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-12-01	06:11:32	HLCUSS4067241396	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHCS06377714	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	SEGU5732847	RH	40	\N	FCL	DRY	\N	2026-11-19	20:58:55	EXPORTADORA BELLAVISTA S.A.C.	20842837597	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	CHN9711472	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP77595232	664361	\N	CMA - CGM	\N	HSL NIKE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	NEW YORK	CALLAO	\N	UETU6156538	HC	40	\N	FCL	DRY	\N	2026-10-17	05:19:50	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-23	09:41:36	NAM8196454	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SHP77592254	684945	\N	HAPAG-LLOYD AG.	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	HAMU1645884	HC	40	\N	FCL	DRY	\N	2026-11-11	15:15:20	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-13	15:47:42	HLCUSCL063769162	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	06AMBCLA72623	135644	\N	MAERSK LINE	\N	MAERSK BULAN	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MRSU9946443	HC	40	\N	FCL	DRY	\N	2026-11-30	08:38:29	EXPORTADORA VILLA RICA S.A.C.	20247950312	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU087354459	GENERAL	\N	\N	demo	2026-12-01 21:34:43.996378+00	f
IMPO	06ST37773143	733097	\N	MAERSK LINE	\N	MAERSK BALI	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MRKU0888024	ST	40	\N	FCL	DRY	\N	2026-11-23	13:37:56	COMERCIALIZADORA EL ROBLE S.A.C.	20433168276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU011334954	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	06ST37770327	733097	\N	MAERSK LINE	\N	MAERSK BALI	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	UETU5695875	HC	40	\N	FCL	DRY	\N	2026-11-23	13:50:38	COMERCIALIZADORA EL ROBLE S.A.C.	20433168276	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU012783806	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672584	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MRKU4391709	HC	40	\N	FCL	DRY	\N	2026-11-20	20:52:26	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEUKA7708698	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672588	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	FFAU7227724	HC	40	\N	FCL	DRY	\N	2026-11-18	06:12:35	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU011705603	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672588	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MIEU3374862	HC	40	\N	FCL	DRY	\N	2026-11-18	04:31:04	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU011705603	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672588	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MIEU3335927	HC	40	\N	FCL	DRY	\N	2026-11-18	04:15:40	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU011705603	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672588	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MIEU3636047	HC	40	\N	FCL	DRY	\N	2026-11-20	03:48:29	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU011705603	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672588	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MIEU3357886	HC	40	\N	FCL	DRY	\N	2026-11-20	04:48:53	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU011705603	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672588	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MRSU3165931	HC	40	\N	FCL	DRY	\N	2026-11-20	14:09:02	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MAEU011705603	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	LZSK070672912	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	TRHU5038923	HC	40	\N	FCL	DRY	\N	2026-11-05	08:18:22	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MEDUACK88306	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	SDB73S418640	808279	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC SARY	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	MSGU1135336	ST	20	\N	FCL	DRY	\N	2026-12-01	01:38:00	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MEDUAIU04577	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	SDB73S418640	808279	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC SARY	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	MSNU2633369	ST	20	\N	FCL	DRY	\N	2026-11-30	18:36:40	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MEDUAIU04577	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	SDB73S418640	808279	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC SARY	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	UETU7316306	ST	20	\N	FCL	DRY	\N	2026-11-30	17:32:01	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MEDUAIU04577	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	SZSD06720356A	377052	\N	EVERGREEN MARINE CORP.	\N	EVER FRONT	\N	\N	\N	\N	AGENCIA DE ADUANAS GAMMA S.A.C.	20629979388	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TRHU5779211	HC	40	\N	FCL	DRY	\N	2026-11-21	04:59:39	INVERSIONES NUEVO HORIZONTE S.A.C.	20619643276	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	EGLV395646266274	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	ZSSZX06780384	745004	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC TORONTO VIII	\N	\N	\N	\N	AGENCIA DE ADUANAS IOTA S.A.C.	\N	\N	CALLAO	\N	XINGANG - CHINA	CALLAO	\N	TLLU8548445	HC	40	\N	FCL	DRY	\N	2026-10-23	03:52:03	IMPORTADORA BELLAVISTA S.A.C.	20648741511	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	MEDUACI71700	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.996378+00	f
IMPO	73/06/573111	861133	\N	MAERSK LINE	\N	MAERSK BATAM	\N	\N	\N	\N	AGENCIA DE ADUANAS ALFA S.A.C.	20107477064	\N	CALLAO	\N	BALBOA (ACTUAL)	CALLAO	\N	HASU1379338	ST	20	\N	FCL	DRY	\N	2026-11-01	17:14:56	NEGOCIACIONES EL MIRADOR S.A.C.	20855623642	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-04	08:02:16	MAEU016828161	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	3711560551	956391	\N	MAERSK LINE	\N	GUNVOR MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MRSU4480028	HC	40	\N	FCL	DRY	\N	2026-10-13	23:19:14	IMPORTADORA SANTA ROSA S.A.	20285593361	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-15	08:37:18	MAEU011381875	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	MEDUAFU75095	490006	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC EMILIA	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MSBU4578258	ST	40	\N	FCL	DRY	\N	2026-09-29	00:52:48	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-09	08:44:40	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU75095	490006	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC EMILIA	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MSDU4541533	ST	40	\N	FCL	DRY	\N	2026-09-29	01:25:37	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-09	08:05:31	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU75095	490006	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC EMILIA	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	GESU6662441	ST	40	\N	FCL	DRY	\N	2026-09-29	00:56:41	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-09	08:10:41	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU75095	490006	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC EMILIA	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MSCU4423500	ST	40	\N	FCL	DRY	\N	2026-09-29	03:54:41	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-09	11:32:35	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	MEDUAFU75095	490006	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC EMILIA	\N	\N	\N	\N	AGENCIA DE ADUANAS KAPPA S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MSMU7613320	HC	40	\N	FCL	DRY	\N	2026-09-28	02:18:22	TEXTILES LA ESPERANZA S.A.	20510463928	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-10-14	05:07:30	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	SDB73S462340	889804	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS TAU S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MSDU5816635	HC	40	\N	FCL	DRY	\N	2026-09-11	15:58:35	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-09-22	13:17:52	MEDUWW290719	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	SDB73S417304	889804	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MSMU3861816	ST	20	\N	FCL	DRY	\N	2026-09-11	14:23:09	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-09-23	15:20:59	MEDUWW280726	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S417304	889804	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MEDU9493575	ST	20	\N	FCL	DRY	\N	2026-09-11	13:18:26	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-09-23	10:53:47	MEDUWW280726	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S417304	889804	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	SAVANNAH	CALLAO	\N	MEDU5485606	ST	20	\N	FCL	DRY	\N	2026-09-11	18:20:30	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-09-24	12:53:44	MEDUWW280726	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SHP77555021	298743	\N	HAPAG-LLOYD AG.	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	FCIU8315766	ST	20	\N	FCL	DRY	\N	2026-08-15	04:14:27	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-19	09:03:13	HLCUSCL067115498	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S466548	370310	\N	HAPAG-LLOYD AG.	\N	CAPE SPENCER	\N	\N	\N	\N	AGENCIA DE ADUANAS PHI S.A.C.	\N	\N	CALLAO	\N	ASUNCION	CALLAO	\N	TEMU3767347	ST	20	\N	FCL	DRY	\N	2026-08-02	03:42:03	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-08	08:45:44	HLCUGOA0676BAKB7	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SHP77557507	275761	\N	HAPAG-LLOYD AG.	\N	COSCO SHIPPING SEINE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	HLBU2959323	ST	20	\N	FCL	DRY	\N	2026-07-15	14:54:36	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-07-24	15:47:24	HLCUSCL067613663	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S465778	994218	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS TAU S.A.C.	\N	\N	CALLAO	\N	BILBAO (ACTUAL)	CALLAO	\N	MEDU6265930	ST	20	\N	FCL	DRY	\N	2026-07-05	02:10:07	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-07-08	06:00:50	MEDUWW469829	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	06/7319PCH	530625	\N	HAPAG-LLOYD AG.	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS PHI S.A.C.	\N	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	HLBU4155540	ST	20	\N	FCL	DRY	\N	2026-06-30	15:51:25	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-07-06	06:37:22	HLCUSCL067694890	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S467305	313827	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC SERENA	\N	\N	\N	\N	AGENCIA DE ADUANAS TAU S.A.C.	\N	\N	CALLAO	\N	NEW ORLEANS (ACTUAL)	CALLAO	\N	MEDU6034490	ST	20	\N	FCL	DRY	\N	2026-06-22	17:23:59	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-06-24	13:09:17	MEDUWW957834	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	SDB73S441985	163389	\N	HAPAG-LLOYD AG.	\N	IZMIT EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	GENOVA (ACTUAL)	CALLAO	\N	BEAU2191958	ST	20	\N	FCL	DRY	\N	2026-05-18	00:39:13	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-05-27	07:49:06	HLCUGOA067944011	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	SAICLL0674772	498802	\N	MAERSK LINE	\N	MAERSK REDWOOD	\N	\N	\N	\N	AGENCIA DE ADUANAS PHI S.A.C.	\N	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	MRKU8531326	ST	20	\N	FCL	DRY	\N	2026-05-17	06:45:41	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-05-21	11:45:24	MAEU062621341	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	SDB73S441985	163389	\N	HAPAG-LLOYD AG.	\N	IZMIT EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	GENOVA (ACTUAL)	CALLAO	\N	HLBU3877560	ST	20	\N	FCL	DRY	\N	2026-05-17	11:59:01	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-05-27	11:28:35	HLCUGOA067944011	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	SDB73S449100	960227	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS PHI S.A.C.	\N	\N	CALLAO	\N	BARCELONA (ACTUAL)	CALLAO	\N	CAAU7712351	HC	40	\N	FCL	DRY	\N	2026-04-25	06:48:14	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-04-28	12:40:17	MEDUWW301114	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:41.14853+00	f
IMPO	SDB73S445173	960227	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	BARCELONA (ACTUAL)	CALLAO	\N	TGBU3909061	ST	20	\N	FCL	DRY	\N	2026-04-25	06:34:20	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-05-07	10:39:42	MEDUWW334863	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	SDB73S445173	960227	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	BARCELONA (ACTUAL)	CALLAO	\N	MSNU5454644	ST	20	\N	FCL	DRY	\N	2026-04-25	17:10:20	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-05-07	05:14:46	MEDUWW334863	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	SDB73S445627	960227	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	BARCELONA (ACTUAL)	CALLAO	\N	MSNU3073783	ST	20	\N	FCL	DRY	\N	2026-04-25	04:00:52	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-05-05	05:39:17	MEDUWW740880	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	SDB73S443565	267267	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC PISA	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	ANTWERPEN (ACTUAL)	CALLAO	\N	MSMU2853159	ST	20	\N	FCL	DRY	\N	2026-04-12	04:57:49	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-04-23	06:42:30	MEDUK2254731	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	SHP77530657	775062	\N	HAPAG-LLOYD AG.	\N	LORI	\N	\N	\N	\N	AGENCIA DE ADUANAS PHI S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	BMOU2842268	ST	20	\N	FCL	DRY	\N	2026-03-22	00:31:06	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-03-30	08:17:09	HLCUSCL067579942	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	3452456	148117	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC CASSANDRE	\N	\N	\N	\N	AGENCIA DE ADUANAS TAU S.A.C.	\N	\N	CALLAO	\N	AGADIR	CALLAO	\N	MSBU7431954	ST	40	\N	FCL	DRY	\N	2026-02-10	11:15:55	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-02-20	14:22:33	MEDUK2413909	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	3452456	148117	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC CASSANDRE	\N	\N	\N	\N	AGENCIA DE ADUANAS TAU S.A.C.	\N	\N	CALLAO	\N	AGADIR	CALLAO	\N	TGBU9867512	ST	40	\N	FCL	DRY	\N	2026-02-10	10:26:13	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-02-20	07:53:46	MEDUK2413909	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	3452964	148117	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC CASSANDRE	\N	\N	\N	\N	AGENCIA DE ADUANAS OMICRON S.A.C.	\N	\N	CALLAO	\N	AGADIR	CALLAO	\N	MSMU2869005	ST	20	\N	FCL	DRY	\N	2026-02-08	21:41:13	INDUSTRIAS LA CUMBRE S.A.C.	20040805428	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-02-19	07:18:42	MEDUK2440202	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	759G437027	848829	\N	WAN HAI LINES LTD.	\N	KOTA CAHAYA	\N	\N	\N	\N	AGENCIA DE ADUANAS CHI S.A.C.	\N	\N	CALLAO	\N	PUERTO QUETZAL (ACTUAL)	CALLAO	\N	WHSU7940359	HC	40	\N	FCL	DRY	\N	2026-04-13	03:29:34	DISTRIBUIDORA SAN MARTIN S.A.C.	20099986612	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-05-23	12:14:37	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:42.15751+00	f
IMPO	759F417666	262761	\N	WAN HAI LINES LTD.	\N	KOTA CANTIK	\N	\N	\N	\N	AGENCIA DE ADUANAS CHI S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	WHSU1931637	ST	20	\N	FCL	DRY	\N	2026-01-29	17:39:14	DISTRIBUIDORA SAN MARTIN S.A.C.	20099986612	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-02-02	13:37:26	\N	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:42.15751+00	f
IMPO	MAEU019179955	545305	\N	MAERSK LINE	\N	DUSSELDORF EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS BETA S.A.C.	20207148751	\N	CALLAO	\N	ITAPOA	CALLAO	\N	MRKU2832702	HC	40	\N	FCL	DRY	\N	2026-09-26	12:04:33	DISTRIBUIDORA LOS PINOS S.A.C.	20705282758	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-09-30	08:03:21	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:41.352419+00	f
EXPO	55650611	895082	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	HUMBOLDT EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	HONG KONG (ACTUAL)	\N	CALLAO	CALLAO	\N	HAMU2967817	HC	40	\N	FCL	DRY	\N	2026-08-13	14:34:13	CORPORACION MIRAFLORES S.A.C.	20661709651	HARINA DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	55650611	895082	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	HUMBOLDT EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	HONG KONG (ACTUAL)	\N	CALLAO	CALLAO	\N	FANU4587232	HC	40	\N	FCL	DRY	\N	2026-08-13	09:45:08	CORPORACION MIRAFLORES S.A.C.	20661709651	HARINA DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	55650611	895082	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	HUMBOLDT EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	HONG KONG (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU2854929	HC	40	\N	FCL	DRY	\N	2026-08-13	19:35:31	CORPORACION MIRAFLORES S.A.C.	20661709651	HARINA DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:34.727623+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU4126162	ST	20	\N	FCL	DRY	\N	2026-07-27	13:20:09	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	23:54:53	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3450644	ST	20	\N	FCL	DRY	\N	2026-07-26	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	01:11:50	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU4065719	ST	20	\N	FCL	DRY	\N	2026-07-26	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	02:26:10	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU5168985	ST	20	\N	FCL	DRY	\N	2026-07-26	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	01:08:43	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3476269	ST	20	\N	FCL	DRY	\N	2026-07-26	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	02:31:55	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3723630	ST	20	\N	FCL	DRY	\N	2026-07-26	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	00:34:47	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU4803129	ST	20	\N	FCL	DRY	\N	2026-07-26	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	01:02:42	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3621921	ST	20	\N	FCL	DRY	\N	2026-07-25	23:02:34	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	00:55:01	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3475792	ST	20	\N	FCL	DRY	\N	2026-07-25	03:01:15	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	22:51:21	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3572940	ST	20	\N	FCL	DRY	\N	2026-07-25	19:57:22	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	21:29:35	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3605432	ST	20	\N	FCL	DRY	\N	2026-07-25	23:10:34	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	00:38:25	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU1516188	ST	20	\N	FCL	DRY	\N	2026-07-25	22:26:18	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	20:00:56	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3663640	ST	20	\N	FCL	DRY	\N	2026-07-25	19:50:55	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	19:51:15	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU5993949	ST	20	\N	FCL	DRY	\N	2026-07-25	22:38:12	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	19:20:41	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU4910132	ST	20	\N	FCL	DRY	\N	2026-07-25	03:08:53	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	23:38:41	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3664163	ST	20	\N	FCL	DRY	\N	2026-07-25	02:55:43	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	00:03:24	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	01572066	210810	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	MSC VICTORIA	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	SHANGHAI (ACTUAL)	\N	CALLAO	CALLAO	\N	SEKU1490462	ST	20	\N	FCL	DRY	\N	2026-07-25	19:14:55	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	APM	f	\N	\N	\N	\N	\N	\N	2026-07-28	03:51:38	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3726218	ST	20	\N	FCL	DRY	\N	2026-07-25	22:28:59	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	19:28:44	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3938243	ST	20	\N	FCL	DRY	\N	2026-07-25	02:48:24	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	23:46:12	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3066618	ST	20	\N	FCL	DRY	\N	2026-07-25	02:52:45	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-10	00:10:14	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3080299	ST	20	\N	FCL	DRY	\N	2026-07-25	03:14:18	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	23:02:05	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	CAAU8405616	ST	20	\N	FCL	DRY	\N	2026-07-25	10:25:51	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	21:37:09	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	01572066	210810	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	MSC VICTORIA	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	SHANGHAI (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU6533573	ST	20	\N	FCL	DRY	\N	2026-07-25	18:21:57	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	APM	f	\N	\N	\N	\N	\N	\N	2026-07-28	03:35:05	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	28566004	792576	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	ISTANBUL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	ROTTERDAM (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU3514604	ST	20	\N	FCL	DRY	\N	2026-07-25	02:52:12	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	DPW	f	\N	\N	\N	\N	\N	\N	2026-08-09	23:08:53	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	34255863	210810	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	MSC VICTORIA	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	SHANGHAI (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU9502637	ST	20	\N	FCL	DRY	\N	2026-07-25	01:45:30	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	APM	f	\N	\N	\N	\N	\N	\N	2026-07-27	08:56:44	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	34255863	210810	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	MSC VICTORIA	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	SHANGHAI (ACTUAL)	\N	CALLAO	CALLAO	\N	FANU5371470	ST	20	\N	FCL	DRY	\N	2026-07-25	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	APM	f	\N	\N	\N	\N	\N	\N	2026-07-27	09:03:06	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
EXPO	34255863	210810	\N	HAPAG-LLOYD ( PERU ) S.A.C.	\N	MSC VICTORIA	\N	\N	\N	\N	AGENCIA DE ADUANAS PSI S.A.C.	\N	\N	SHANGHAI (ACTUAL)	\N	CALLAO	CALLAO	\N	HLBU1879075	ST	20	\N	FCL	DRY	\N	2026-07-25	00:00:00	CORPORACION MIRAFLORES S.A.C.	20661709651	ACEITE DE PESCADO	APM	f	\N	\N	\N	\N	\N	\N	2026-07-27	07:31:28	\N	\N	Jorge Salas	DT	demo	2026-12-01 21:34:36.493871+00	f
IMPO	EGLV392674290979	965932	\N	EVERGREEN MARINE CORP.	\N	EVER LIBERAL	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	YANTIAN (ACTUAL)	CALLAO	\N	TGBU8817950	HC	40	\N	FCL	IMO	\N	2026-10-09	06:15:35	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-19	04:57:14	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392674290979	965932	\N	EVERGREEN MARINE CORP.	\N	EVER LIBERAL	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	YANTIAN (ACTUAL)	CALLAO	\N	EITU1660050	HC	40	\N	FCL	IMO	\N	2026-10-09	05:33:05	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-14	05:12:36	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392674290979	965932	\N	EVERGREEN MARINE CORP.	\N	EVER LIBERAL	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	YANTIAN (ACTUAL)	CALLAO	\N	EGSU9087374	HC	40	\N	FCL	IMO	\N	2026-10-09	03:37:43	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-14	06:42:16	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392676682967	375300	\N	EVERGREEN MARINE CORP.	\N	EVER LOADING	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	EMCU8032906	HC	40	\N	FCL	IMO	\N	2026-10-01	14:15:46	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-12	06:28:27	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392676682967	375300	\N	EVERGREEN MARINE CORP.	\N	EVER LOADING	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	EGHU9662799	HC	40	\N	FCL	IMO	\N	2026-10-01	15:14:34	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-12	04:12:32	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392676682967	375300	\N	EVERGREEN MARINE CORP.	\N	EVER LOADING	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	NANSHA	CALLAO	\N	EGHU8262144	HC	40	\N	FCL	IMO	\N	2026-10-01	15:20:52	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-13	02:29:09	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392674290062	340129	\N	EVERGREEN MARINE CORP.	\N	EVER FINE	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	HONG KONG (ACTUAL)	CALLAO	\N	EMCU8511051	HC	40	\N	FCL	IMO	\N	2026-09-17	21:47:34	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-01	07:25:14	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV392674290062	340129	\N	EVERGREEN MARINE CORP.	\N	EVER FINE	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CALLAO	\N	HONG KONG (ACTUAL)	CALLAO	\N	EMCU8636552	HC	40	\N	FCL	IMO	\N	2026-09-17	18:29:55	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-10-01	08:41:52	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 15:16:16.775308+00	f
IMPO	EGLV397670093447	222388	\N	EVERGREEN MARINE CORP.	\N	YANTIAN	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EITU9189563	HC	40	\N	FCL	IMO	\N	2026-09-15	16:56:48	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-10-01	03:25:11	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	EGLV397670745390	283746	\N	EVERGREEN MARINE CORP.	\N	COSCO SHIPPING VOLGA	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON S.A.C.	\N	\N	CHANCAY	\N	SHANGHAI (ACTUAL)	CALLAO	\N	EGSU0110431	HC	40	\N	FCL	IMO	\N	2026-09-09	00:51:23	IMPORTADORA DEL NORTE S.A.C.	20534301198	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-09-15	04:11:41	\N	PELIGROSA	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	TLEXP6717639	922363	\N	COSCO SHIPPING LINES CO.	\N	GLEN CANYON	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	BUENAVENTURA (ACTUAL)	CALLAO	\N	CSGU7329787	HC	40	\N	FCL	DRY	\N	2026-09-28	15:24:26	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-10-15	12:38:29	COSU6478270297	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	COSU6475451907	489994	\N	COSCO SHIPPING LINES CO.	\N	SEASPAN GRANVILLE	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	CSNU7491333	HC	40	\N	FCL	DRY	\N	2026-08-08	00:46:21	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-08-25	17:14:26	\N	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	TLEXP6767175A	324849	\N	COSCO SHIPPING LINES CO.	\N	COSCO PACIFIC	\N	\N	\N	\N	AGENCIA DE ADUANAS ETA S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	DFSU7812083	HC	40	\N	FCL	DRY	\N	2026-08-04	06:00:34	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-08-08	13:18:55	COSU6474239377	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	TLEXP6767175B	324849	\N	COSCO SHIPPING LINES CO.	\N	COSCO PACIFIC	\N	\N	\N	\N	AGENCIA DE ADUANAS ETA S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	OOCU9954171	HC	40	\N	FCL	DRY	\N	2026-08-04	05:32:03	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-08-12	13:35:26	COSU6474239377	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	COSU6475473087	528208	\N	COSCO SHIPPING LINES CO.	\N	BEIJING	\N	\N	\N	\N	AGENCIA DE ADUANAS ETA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	CSGU6811407	HC	40	\N	FCL	DRY	\N	2026-07-22	00:11:59	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-07-31	17:43:52	\N	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW06747727	516199	\N	COSCO SHIPPING LINES CO.	\N	CMA CGM CAPE COD	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	OOCU5566054	HC	40	\N	FCL	DRY	\N	2026-07-21	02:07:24	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-08-04	18:03:09	COSU6470542837	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	TLEXP6747227	593854	\N	COSCO SHIPPING LINES CO.	\N	XIN OU ZHOU	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	CSNU8153984	HC	40	\N	FCL	DRY	\N	2026-07-07	23:39:15	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-07-25	09:40:13	COSU6473220847	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW06797750	121690	\N	WAN HAI LINES LTD.	\N	WAN HAI A06	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	WHSU0128066	ST	20	\N	FCL	DRY	\N	2026-06-21	12:12:11	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-07-07	03:48:11	759G401174	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	KDBW06797783	543951	\N	COSCO SHIPPING LINES CO.	\N	YANTIAN	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NANJING (ACTUAL)	CALLAO	\N	OOCU6388450	HC	40	\N	FCL	DRY	\N	2026-06-11	05:56:21	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-06-26	15:19:05	COSU6943860037	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	TLEXP6797180	495198	\N	MAERSK LINE	\N	SKAGEN MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	MRKU5780006	HC	40	\N	FCL	DRY	\N	2026-06-09	16:14:25	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-06-18	10:37:25	MAEUKA7733077	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.143361+00	f
IMPO	WPTJFESEF06797731	810269	\N	CMA - CGM	\N	CMA CGM NEVADA	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	TLLU5773400	HC	40	\N	FCL	DRY	\N	2026-05-21	21:01:39	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-05-29	08:10:30	QGD0134096	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:42.15751+00	f
IMPO	KDBW06797734	354536	\N	COSCO SHIPPING LINES CO.	\N	COSCO ASIA	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	FFAU6962956	HC	40	\N	FCL	DRY	\N	2026-05-20	04:09:52	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-06-04	14:48:52	COSU6992257037	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	WPTJFESEF06757316	913997	\N	CMA - CGM	\N	APL SALALAH	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	TIANJIN NEW PT	CALLAO	\N	CMAU6653373	HC	40	\N	FCL	DRY	\N	2026-05-16	00:13:40	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-05-26	09:31:43	QGD0164891	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:42.15751+00	f
IMPO	KDBW06757741	188889	\N	COSCO SHIPPING LINES CO.	\N	COSCO SHIPPING VOLGA	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	FCIU9940069	HC	40	\N	FCL	DRY	\N	2026-05-14	03:38:30	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-06-01	15:01:00	COSU6998954577	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	WPTJFESEF06757792	788226	\N	MAERSK LINE	\N	CHASTINE MAERSK	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MSKU5899487	ST	20	\N	FCL	DRY	\N	2026-05-07	02:52:18	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-05-14	07:00:38	MAEU066185744	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	KDBW06757790	614878	\N	COSCO SHIPPING LINES CO.	\N	CSCL ASIA	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	CSNU7341605	HC	40	\N	FCL	DRY	\N	2026-04-25	19:04:00	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-05-15	17:46:54	COSU6991614537	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	QDSM06737511	796548	\N	CMA - CGM	\N	CMA CGM TAGE	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	SGRU2260317	ST	20	\N	FCL	DRY	\N	2026-04-22	10:40:28	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-05-06	07:33:03	QGD0634842	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	KDBW06757771	230542	\N	COSCO SHIPPING LINES CO.	\N	XIN HONG KONG	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	QINGDAO (ACTUAL)	CALLAO	\N	TXGU8087746	HC	40	\N	FCL	DRY	\N	2026-04-14	22:46:26	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-04-29	18:30:14	COSU6996753457	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	QDSM06737512	780170	\N	CMA - CGM	\N	CMA CGM VELA	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	TIANJIN NEW PT	CALLAO	\N	CMAU0956325	ST	20	\N	FCL	DRY	\N	2026-03-23	02:42:45	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-04-08	09:51:48	QGD0442393	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:40.16223+00	f
IMPO	WPTJFESEF06737360	780170	\N	CMA - CGM	\N	CMA CGM VELA	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	TIANJIN NEW PT	CALLAO	\N	TXGU7855731	HC	40	\N	FCL	DRY	\N	2026-03-23	15:21:58	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-04-08	12:41:36	QGD0457385	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:41.14853+00	f
IMPO	QDSM06737578	780170	\N	CMA - CGM	\N	CMA CGM VELA	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CALLAO	\N	TIANJIN NEW PT	CALLAO	\N	CXDU2751697	HC	40	\N	FCL	DRY	\N	2026-03-23	16:57:02	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-04-08	00:30:08	QGD0671305	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:03:41.14853+00	f
IMPO	KDBW06707778	343351	\N	COSCO SHIPPING LINES CO.	\N	COSCO MALAYSIA	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	CSGU6046864	HC	40	\N	FCL	DRY	\N	2026-03-14	04:40:08	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-03-31	14:10:17	COSU6999891187	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW06737789	343351	\N	COSCO SHIPPING LINES CO.	\N	COSCO MALAYSIA	\N	\N	\N	\N	AGENCIA DE ADUANAS SIGMA S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	OOLU8972752	HC	40	\N	FCL	DRY	\N	2026-03-14	04:35:37	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-03-30	16:16:12	COSU6995825517	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW06737740	959062	\N	COSCO SHIPPING LINES CO.	\N	COSCO ASIA	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CHANCAY	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CSNU8367332	HC	40	\N	FCL	DRY	\N	2026-03-04	22:17:01	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-03-17	14:11:21	COSU6990254537	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW06737748	959062	\N	COSCO SHIPPING LINES CO.	\N	COSCO ASIA	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CHANCAY	\N	SHANGHAI (ACTUAL)	CALLAO	\N	OOCU6357721	HC	40	\N	FCL	DRY	\N	2026-03-04	23:06:32	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-03-16	14:19:45	COSU6995789057	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW06737756	348175	\N	COSCO SHIPPING LINES CO.	\N	COSCO AMERICA	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CHANCAY	\N	SHANGHAI (ACTUAL)	CALLAO	\N	OOCU8354423	HC	40	\N	FCL	DRY	\N	2026-02-26	12:09:07	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-03-03	14:13:24	COSU6990949887	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW06737779	199529	\N	COSCO SHIPPING LINES CO.	\N	COSCO PACIFIC	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CHANCAY	\N	SHANGHAI (ACTUAL)	CALLAO	\N	TIIU5782545	HC	40	\N	FCL	DRY	\N	2026-02-18	00:15:33	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-03-04	14:28:44	COSU6993087817	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW04307304	359801	\N	COSCO SHIPPING LINES CO.	\N	OOCL HO CHI MINH CITY	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CHANCAY	\N	ZHONGSHAN (ACTUAL)	CALLAO	\N	FFAU0113946	HC	40	\N	LCL	DRY	\N	2026-02-12	01:24:49	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-03-06	14:09:11	COSU6997600157	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	KDBW04307715	162597	\N	COSCO SHIPPING LINES CO.	\N	SHANGHAI	\N	\N	\N	\N	AGENCIA DE ADUANAS MU S.A.C.	\N	\N	CHANCAY	\N	NINGBO (ACTUAL)	CALLAO	\N	CSLU0170118	HC	40	\N	FCL	DRY	\N	2026-01-26	03:29:28	COMERCIALIZADORA ORIENTE S.A.C.	20236802711	MERCADERIA GENERAL	CHANCAY	f	\N	\N	\N	\N	\N	\N	2026-02-10	15:07:07	COSU6952382537	GENERAL	Luis Paredes	DT	demo	2026-12-02 22:37:57.123181+00	f
IMPO	CTLSE0635757	120842	\N	CMA - CGM	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS NU S.A.C.	\N	\N	CALLAO	\N	CARTAGENA (ACTUAL)	CALLAO	\N	CMAU4885847	HC	40	\N	FCL	DRY	\N	2026-11-01	08:18:16	EXPORTADORA LA VICTORIA S.A.C.	20159484549	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	ISB0794110	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	SSZ3849597	230791	\N	CMA - CGM	\N	CMA CGM FORT ST LOUIS	\N	\N	\N	\N	AGENCIA DE ADUANAS XI S.A.C.	\N	\N	CALLAO	\N	TAURANGA	CALLAO	\N	TEMU8733102	ST	20	\N	FCL	DRY	\N	2026-11-20	05:06:11	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-12-01	00:24:06	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU019126510	866900	\N	MAERSK LINE	\N	SEASPAN GLORY	\N	\N	\N	\N	AGENCIA DE ADUANAS PI S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MRSU5203455	HC	40	\N	FCL	DRY	\N	2026-11-18	04:12:58	INVERSIONES PRIMAVERA S.A.C.	20108434156	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:42.220492+00	f
IMPO	CBLCLL0706-388	149653	\N	COSCO SHIPPING LINES CO.	\N	ECO SIROCCO	\N	\N	\N	\N	AGENCIA DE ADUANAS RHO S.A.C.	\N	\N	CALLAO	\N	MIAMI	CALLAO	\N	CSNU2618488	ST	20	\N	FCL	DRY	\N	2026-11-25	11:38:08	EXPORTADORA SANTA FE S.A.C.	20231575139	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	COSU6962511827	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	MEDUAJA79395	731864	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ALANYA	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ANTWERPEN (ACTUAL)	CALLAO	\N	TCLU9158696	HC	40	\N	FCL	DRY	\N	2026-11-22	22:49:20	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	HLCUBSC0637AXZG2	504618	\N	HAPAG-LLOYD AG.	\N	CAPE SKAGEN	\N	\N	\N	\N	AGENCIA DE ADUANAS OMEGA S.A.C.	\N	\N	CALLAO	\N	GENOVA (ACTUAL)	CALLAO	\N	HAMU3281760	HC	40	\N	FCL	DRY	\N	2026-11-07	22:37:58	NEGOCIACIONES CRUZ DEL SUR S.A.C.	20274155052	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-22	08:43:24	\N	GENERAL	María Quispe	SILE	demo	2026-12-01 21:34:41.788062+00	f
IMPO	HLCUNG30676UIVI1	513228	\N	HAPAG-LLOYD AG.	\N	ITAJAI EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	HAMU1448904	HC	40	\N	FCL	DRY	\N	2026-11-02	15:57:31	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-14	16:14:12	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	MEDUWO225657	808279	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC SARY	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	UETU3250767	ST	20	\N	FCL	DRY	\N	2026-11-30	21:28:30	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	CBLCLL0706-388	149653	\N	COSCO SHIPPING LINES CO.	\N	ECO SIROCCO	\N	\N	\N	\N	AGENCIA DE ADUANAS RHO S.A.C.	\N	\N	CALLAO	\N	MIAMI	CALLAO	\N	CSNU2489740	ST	20	\N	FCL	DRY	\N	2026-11-26	01:37:00	EXPORTADORA SANTA FE S.A.C.	20231575139	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	COSU6962511827	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	NGP9025760	910491	\N	CMA - CGM	\N	CMA CGM NEVADA	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	KAMPONG SAOM	CALLAO	\N	TRHU8159343	HC	40	\N	FCL	DRY	\N	2026-11-26	17:54:49	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MEDUWO128887	364090	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC DAR ES SALAAM III	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	UETU1090839	HC	40	\N	FCL	DRY	\N	2026-11-17	23:23:12	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-29	04:06:36	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU870936312	854291	\N	MAERSK LINE	\N	MAERSK TOKYO	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CAAU8961702	HC	40	\N	FCL	DRY	\N	2026-11-03	11:44:12	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-11	16:56:15	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	BUE063370	684945	\N	HAPAG-LLOYD AG.	\N	GUAYAQUIL EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	SAN ANTONIO (ACTUAL)	CALLAO	\N	HAMU1759254	HC	40	\N	FCL	DRY	\N	2026-11-11	13:37:40	INDUSTRIAS DEL SUR S.A.C.	20848418332	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	06:44:14	HLCUSCL063745134	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	MAEU011680151	308405	\N	MAERSK LINE	\N	MAERSK ESSEX	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	MRSU7749358	HC	40	\N	FCL	DRY	\N	2026-11-27	05:05:10	NEGOCIACIONES PUERTO NUEVO S.A.C.	20624793987	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	MAEU014203165	303587	\N	MAERSK LINE	\N	FORT DESAIX	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	SUDU5231845	RH	40	\N	FCL	DRY	\N	2026-11-08	13:17:07	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-14	04:12:50	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUWO225657	808279	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC SARY	\N	\N	\N	\N	\N	\N	\N	CALLAO	\N	LA SPEZIA (ACTUAL)	CALLAO	\N	MSNU8892264	ST	20	\N	FCL	DRY	\N	2026-11-30	18:45:28	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	KPE7071166	924861	\N	CMA - CGM	\N	COSCO SHIPPING SEINE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ROTTERDAM (ACTUAL)	CALLAO	\N	TIIU6752355	HC	40	\N	FCL	DRY	\N	2026-11-22	06:35:35	INVERSIONES DEL NORTE S.A.C.	20271825642	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-12-01	02:23:23	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	MAEU103179014	303587	\N	MAERSK LINE	\N	FORT DESAIX	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MRSU9279377	HC	40	\N	FCL	DRY	\N	2026-11-08	19:07:04	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-20	05:51:41	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	CBLCLL0706-320	295014	\N	HAPAG-LLOYD AG.	\N	DUSSELDORF EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS RHO S.A.C.	\N	\N	CALLAO	\N	SANTOS (ACTUAL)	CALLAO	\N	GCXU2444202	ST	20	\N	FCL	DRY	\N	2026-11-14	15:30:52	INVERSIONES EL CONDOR S.A.C.	20870106794	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	HLCUMVD063770371	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	MAEU087674123	678673	\N	MAERSK LINE	\N	POLAR COLOMBIA	\N	\N	\N	\N	AGENCIA DE ADUANAS XI S.A.C.	\N	\N	CALLAO	\N	SAN VICENTE (ACTUAL)	CALLAO	\N	MMAU1261723	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-08	09:31:40	CORPORACION NUEVO HORIZONTE S.A.C.	20514667242	MERCADERIA GENERAL	APM	t	\N	\N	\N	\N	\N	\N	2026-11-14	05:42:32	\N	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:40.246815+00	f
IMPO	HLCUTA30674AXZX4	807898	\N	HAPAG-LLOYD AG.	\N	IQUIQUE EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	UETU5732752	ST	20	\N	FCL	DRY	\N	2026-11-07	04:05:14	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-12	13:12:18	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	JNG7541988	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS LAMBDA S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	GESU4327357	ST	20	\N	FCL	DRY	\N	2026-11-19	03:06:45	NEGOCIACIONES PUERTO NUEVO S.A.C.	20624793987	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	21:50:50	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	KPE7071166	924861	\N	CMA - CGM	\N	COSCO SHIPPING SEINE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ROTTERDAM (ACTUAL)	CALLAO	\N	TCNU8635106	HC	40	\N	FCL	DRY	\N	2026-11-22	03:45:32	INVERSIONES DEL NORTE S.A.C.	20271825642	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	GGZ5039096	799337	\N	CMA - CGM	\N	CMA CGM KIMBERLEY	\N	\N	\N	\N	AGENCIA DE ADUANAS XI S.A.C.	\N	\N	CALLAO	\N	NINGBO (ACTUAL)	CALLAO	\N	TEMU3957007	ST	20	\N	FCL	DRY	\N	2026-11-26	16:21:54	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	KPE7071166	924861	\N	CMA - CGM	\N	COSCO SHIPPING SEINE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	ROTTERDAM (ACTUAL)	CALLAO	\N	TIIU8080049	HC	40	\N	FCL	DRY	\N	2026-11-22	04:01:06	INVERSIONES DEL NORTE S.A.C.	20271825642	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-12-01	07:12:49	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	CTLME0670012	779106	\N	CMA - CGM	\N	CMA CGM JACQUES JOSEPH	\N	\N	\N	\N	AGENCIA DE ADUANAS NU S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	CMAU7110920	HC	40	\N	FCL	DRY	\N	2026-11-07	23:30:27	EXPORTADORA LA VICTORIA S.A.C.	20159484549	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	IBC3455409	GENERAL	Luis Paredes	DT	demo	2026-12-01 21:34:43.572374+00	f
IMPO	HLCUSZX0672AVIB9	473427	\N	HAPAG-LLOYD AG.	\N	BUENAVENTURA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	CHONGQING - CKG	CALLAO	\N	HLBU1132259	ST	40	\N	FCL	DRY	\N	2026-11-14	17:54:29	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-20	21:03:44	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	CBDOH0676725	473427	\N	OCEAN NETWORK EXPRESS PTE.LTD.	\N	BUENAVENTURA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	CHONGQING - CKG	CALLAO	\N	NYKU9803152	ST	20	\N	FCL	DRY	\N	2026-11-17	02:46:27	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-23	10:46:13	ONEYRICGEU598177	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	HLCUNG30678SAZW0	588697	\N	HAPAG-LLOYD AG.	\N	LIMA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CAAU6376289	HC	40	\N	FCL	DRY	\N	2026-11-25	03:07:50	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-30	10:57:04	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:41.788062+00	f
IMPO	MAEU011174069	846657	\N	MAERSK LINE	\N	MAERSK BOGOR	\N	\N	\N	\N	AGENCIA DE ADUANAS DELTA 2 S.A.C.	\N	\N	CALLAO	\N	MANZANILLO - PANAMA (ACTUAL)	CALLAO	\N	MNBU4091173	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-15	00:45:28	INDUSTRIAS SAN JUAN S.A.C.	20960632142	MERCADERIA GENERAL	APM	t	\N	\N	\N	\N	\N	\N	2026-11-18	06:06:11	\N	REFRIGERADO	\N	\N	demo	2026-12-01 21:34:40.246815+00	f
IMPO	GOSZX06727256	833200	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ILLINOIS VII	\N	\N	\N	\N	AGENCIA DE ADUANAS EPSILON 2 S.A.C.	\N	\N	CALLAO	\N	XINGANG	CALLAO	\N	TCLU6912204	ST	20	\N	FCL	DRY	\N	2026-11-05	15:35:31	GRUPO BELLAVISTA S.A.C.	20178933214	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-09	00:01:46	MEDUADV32552	GENERAL	Carla Ríos	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	HLCUVL3063779737	210766	\N	HAPAG-LLOYD AG.	\N	CAPE SPENCER	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	VALENCIA (ACTUAL)	CALLAO	\N	FANU3150211	HC	40	\N	FCL	DRY	\N	2026-11-23	19:43:31	EXPORTADORA EL CONDOR S.A.C.	20063313310	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	\N	\N	demo	2026-12-01 21:34:42.220492+00	f
IMPO	HLCUXM3067859534	615850	\N	HAPAG-LLOYD AG.	\N	MSC GIUSY	\N	\N	\N	\N	AGENCIA DE ADUANAS XI S.A.C.	\N	\N	CALLAO	\N	SHEKOU	CALLAO	\N	HLBU9652196	ST	20	\N	FCL	DRY	\N	2026-11-21	06:06:44	NEGOCIACIONES PUERTO NUEVO S.A.C.	20624793987	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-24	03:25:26	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	MEDUWO834967	364244	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC LEILA	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	JAWAHARLAL NEHRU (NHAVA SHEVA)	CALLAO	\N	MSNU2975042	ST	20	\N	FCL	DRY	\N	2026-11-16	19:26:59	GRUPO EL MIRADOR S.A.C.	20735206975	MERCADERIA GENERAL	APM	f	\N	\N	\N	\N	\N	\N	2026-11-23	06:38:05	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.352419+00	f
IMPO	06-77777993	131018	\N	MEDITERRANEAN SHIPPING COMPANY	\N	MSC ZIVANA	\N	\N	\N	\N	AGENCIA DE ADUANAS XI S.A.C.	\N	\N	CALLAO	\N	LE HAVRE (ACTUAL)	CALLAO	\N	SEGU0664884	RH	40	\N	FCL	REFRIGERADA	\N	2026-11-07	11:52:50	IMPORTADORA PUERTO NUEVO S.A.C.	20607073075	MERCADERIA GENERAL	APM	t	\N	\N	\N	\N	\N	\N	2026-11-11	10:29:59	MEDUW2882895	REFRIGERADO	Luis Paredes	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	QGD5469958	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	CMAU6196889	HC	40	\N	FCL	DRY	\N	2026-11-18	21:31:30	NEGOCIACIONES PUERTO NUEVO S.A.C.	20624793987	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-24	02:06:27	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:40.83576+00	f
IMPO	HLCUNG30676UJUN9	588697	\N	HAPAG-LLOYD AG.	\N	LIMA EXPRESS	\N	\N	\N	\N	AGENCIA DE ADUANAS UPSILON S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	UACU8559482	ST	40	\N	FCL	DRY	\N	2026-11-23	17:18:01	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	\N	\N	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	XIA0772989	431738	\N	CMA - CGM	\N	CMA CGM GOLD	\N	\N	\N	\N	AGENCIA DE ADUANAS XI S.A.C.	\N	\N	CALLAO	\N	SHANGHAI (ACTUAL)	CALLAO	\N	GESU1094903	ST	20	\N	FCL	DRY	\N	2026-11-20	18:40:00	COMERCIALIZADORA SANTA ANITA S.A.C.	20253513382	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-25	04:31:22	\N	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:42.220492+00	f
IMPO	SBOG77760713	905100	\N	WAN HAI LINES LTD.	\N	YM ORCHID	\N	\N	\N	\N	AGENCIA DE ADUANAS RHO S.A.C.	\N	\N	CALLAO	\N	QINGDAO (ACTUAL)	CALLAO	\N	WHSU0134541	ST	20	\N	FCL	DRY	\N	2026-11-01	22:28:01	EXPORTADORA SANTA FE S.A.C.	20231575139	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-18	01:15:16	368GA73380	GENERAL	Jorge Salas	DT	demo	2026-12-01 21:34:42.63424+00	f
IMPO	HLCURI9067238597	463429	\N	HAPAG-LLOYD AG.	\N	SEASPAN EMPIRE	\N	\N	\N	\N	AGENCIA DE ADUANAS THETA S.A.C.	\N	\N	CALLAO	\N	MONTEVIDEO (ACTUAL)	CALLAO	\N	HAMU3792185	HC	40	\N	FCL	DRY	\N	2026-11-06	18:19:02	INVERSIONES DEL NORTE S.A.C.	20271825642	MERCADERIA GENERAL	DPW	f	\N	\N	\N	\N	\N	\N	2026-11-09	01:05:49	\N	GENERAL	Ana Torres	DT	demo	2026-12-01 21:34:41.352419+00	f
\.


--
-- Data for Name: contenedor_pendiente; Type: TABLE DATA; Schema: dt; Owner: -
--

COPY dt.contenedor_pendiente (tipo_servicio, bk, contenedor, cliente, faltan, datos, actualizado_en) FROM stdin;
\.


--
-- Data for Name: contenedor_standby; Type: TABLE DATA; Schema: dt; Owner: -
--

COPY dt.contenedor_standby (tipo_servicio, bk, contenedor, motivo, cliente, ruc_cliente, sede, operador_portuario, fecha_ingreso_balanza, fecha_salida_balanza, datos, actualizado_en) FROM stdin;
\.


--
-- Data for Name: isotype_catalogo; Type: TABLE DATA; Schema: dt; Owner: -
--

COPY dt.isotype_catalogo (isotype, tamano_cnt, clase_cnt) FROM stdin;
20ST	20	ST
40ST	40	ST
40HC	40	HC
20RH	20	RH
40RH	40	RH
20OT	20	OT
40OT	40	OT
\.


--
-- Data for Name: data_dt; Type: TABLE DATA; Schema: ingesta; Owner: -
--

COPY ingesta.data_dt (lote, fila, tipo, bl_booking, bl_padre, orden_servicio, nombre_nave, contenedor, clase_cnt, tamano_cnt, condicion_cnt, tipo_carga, tipo_mercaderia, mercaderia, consignatario, ruc_consignatario, agencia_aduana, linea_naviera, operador_portuario, fecha_ingreso_balanza, hora_ingreso_balanza, fecha_salida_balanza, hora_salida_balanza, puerto_origen, puerto_destino, sede, ejecutivo_atc, ejecutivo_operacion, recibido_en) FROM stdin;
\.


--
-- Data for Name: movilizacion; Type: TABLE DATA; Schema: ingesta; Owner: -
--

COPY ingesta.movilizacion (lote, fila, fecha, regimen, agencia, tipo, contenedor, operacion, bl_bk, orden_trabajo, cliente, cuadrilla, montacarga, montacarga_5tm, antecamara, observaciones, ejecutivo, recibido_en) FROM stdin;
\.


--
-- Data for Name: servicio_adicional; Type: TABLE DATA; Schema: ingesta; Owner: -
--

COPY ingesta.servicio_adicional (lote, fila, gkey, contenedor, bl_master, booking_bl, regimen, cliente, cliente_facturar, concepto, descripcion, tarifa, cantidad_dias, fecha_desde, fecha_hasta, monto_usd, it_monto, moneda, proveedor, factura_proveedor, fecha_recepcion, status_ops, area, ejecutivo, recibido_en) FROM stdin;
\.


--
-- Data for Name: tarifa; Type: TABLE DATA; Schema: legado; Owner: -
--

COPY legado.tarifa (id, codigo_rubro, concepto, puerto, tipo_carga, tamano, grupo_imo, monto, tipo_cobro, disparador, fecha_inicio) FROM stdin;
\.


--
-- Data for Name: evento; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.evento (id, liquidacion_id, factura_id, accion, de_estado, a_estado, usuario, perfil, comentario, en) FROM stdin;
1	1	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
2	2	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
3	3	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
4	4	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
5	5	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
6	6	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
7	7	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
8	8	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
9	9	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
10	10	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
11	11	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
12	1	1	FACTURAR	EMITIDA	FACTURADA	Luis Paredes	FACTURACION	Factura F001-002101	2026-12-10 22:13:22.417459+00
13	1	1	PAGO	FACTURADA	FACTURADA	Luis Paredes	FACTURACION	Factura cancelada (pagada) el 08/12/2026	2026-12-10 22:13:22.417459+00
14	2	2	FACTURAR	EMITIDA	FACTURADA	Luis Paredes	FACTURACION	Factura F001-002102	2026-12-10 22:13:22.417459+00
15	2	2	PAGO	FACTURADA	FACTURADA	Luis Paredes	FACTURACION	Factura cancelada (pagada) el 08/12/2026	2026-12-10 22:13:22.417459+00
16	3	3	FACTURAR	EMITIDA	FACTURADA	Luis Paredes	FACTURACION	Factura F001-002103	2026-12-10 22:13:22.417459+00
17	4	4	FACTURAR	EMITIDA	FACTURADA	Luis Paredes	FACTURACION	Factura F001-002104	2026-12-10 22:13:22.417459+00
18	5	\N	TOMAR	EMITIDA	EN_REVISION	Luis Paredes	FACTURACION	\N	2026-12-10 22:13:22.417459+00
19	6	\N	OBSERVAR	EMITIDA	OBSERVADA	Luis Paredes	FACTURACION	Ejemplo: confirmar la fecha de retiro con el cliente	2026-12-10 22:13:22.417459+00
20	7	\N	ANULAR	EMITIDA	ANULADA	Ana Torres	\N	Ejemplo: cambio de fecha de retiro	2026-12-10 22:13:22.417459+00
21	12	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
22	13	\N	EMITIR	\N	EMITIDA	Ana Torres	EJECUTIVO	\N	2026-12-10 22:13:22.417459+00
\.


--
-- Data for Name: factura; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.factura (id, tipo, numero, referencia_id, cliente_ruc, cliente_razon, fecha_emision, moneda, neto, igv, total, estado, pagado_en, anulado_motivo, origen, observacion, registrado_por, registrado_en, xml, xml_hash, fecha_vencimiento, envio) FROM stdin;
1	FACTURA	F001-002101	\N	20808210054	CORPORACION EL MIRADOR S.A.C.	2026-12-01	USD	712.50	128.25	840.75	PAGADA	2026-12-08	\N	EMITIDO	\N	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N
2	FACTURA	F001-002102	\N	20648741511	IMPORTADORA BELLAVISTA S.A.C.	2026-12-02	USD	583.00	104.94	687.94	PAGADA	2026-12-08	\N	EMITIDO	\N	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N
3	FACTURA	F001-002103	\N	20075271914	INVERSIONES MONTE VERDE S.A.C.	2026-12-03	USD	534.50	96.21	630.71	EMITIDA	\N	\N	EMITIDO	\N	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N
4	FACTURA	F001-002104	\N	20220476244	DISTRIBUIDORA BUENAVENTURA S.A.C.	2026-12-04	USD	842.00	151.56	993.56	EMITIDA	\N	\N	EMITIDO	\N	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N
\.


--
-- Data for Name: factura_liquidacion; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.factura_liquidacion (factura_id, liquidacion_id) FROM stdin;
1	1
2	2
3	3
4	4
\.


--
-- Data for Name: liquidacion; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.liquidacion (id, cliente_id, tarifario_id, bl, contenedor, fecha_retiro, version, estado, origen, neto, igv, total, json, hash, emitido_por, emitido_en, factura_numero, facturado_por, facturado_en, anulado_motivo, anulado_en, tipo, facturar_ruc, facturar_razon, observado_motivo, revision_por, revision_en, factura_id, neto_pen, igv_pen, total_pen) FROM stdin;
8	8	10	HLCUGY5063734527	HAMU3332410	2026-11-27	1	EMITIDA	REAL	556.00	100.08	656.08	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 71.55, "item": 1, "neto": 397.50, "rubro": 784, "total": 469.05, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 397.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 5.04, "item": 2, "neto": 28.00, "rubro": 944, "total": 33.04, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 28.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "MOVILIZACION PARA SERVICIOS - USO DE GRUA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 5.94, "item": 3, "neto": 33.00, "rubro": 831, "total": 38.94, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 33.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "EST/DESES CONT 40 - CUADRILLA (1 HORA)", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 5.94, "item": 4, "neto": 33.00, "rubro": 836, "total": 38.94, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 33.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "EST/DES 40 - MONTACARGAS 3TM (1 HORA)", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 5.22, "item": 5, "neto": 29.00, "rubro": 144, "total": 34.22, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 29.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "CONTENEDORES ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 6.39, "item": 6, "neto": 35.50, "rubro": 790, "total": 41.89, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 35.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "VERIFICACION DE DATOS", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20462522551, "tipo": "CLIENTE", "nombre": "COMERCIALIZADORA LOS ANDES", "razon_social": "COMERCIALIZADORA LOS ANDES S.A.C."}, "alertas": [{"nivel": "info", "mensaje": "DERECHO A LA DESCARGA: Incluye tracción, manipuleo y gastos administrativos"}], "cliente": {"ruc": 20462522551, "razon_social": "COMERCIALIZADORA LOS ANDES S.A.C."}, "monedas": ["USD"], "totales": {"igv": 100.08, "neto": 556.00, "total": 656.08}, "igv_tasa": 0.18, "servicio": {"bl": "HLCUGY5063734527", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "HAPAG LLOYD", "clase_imo": null, "operacion": "IMPO", "contenedor": "HAMU3332410", "tipo_carga": "DRY", "fecha_retiro": "2026-11-27", "fecha_ingreso": "2026-11-15", "linea_naviera": "HAPAG-LLOYD AG.", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS ZETA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 12, "fecha_salida_dt": "2026-11-27", "operador_portuario": "DPW"}, "tarifario": {"codigo": "LOSANDES-IMPO-FCL-2026-09", "mercaderia": null, "vigente_desde": "2026-09-03"}, "elecciones": [], "liquidacion": {"id": 8, "codigo": "LQ-000008", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [{"fecha": "2026-11-20", "cuadrilla": true, "manipuleo": true, "operacion": "SENASA", "montacarga": true, "observaciones": null}], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 100.08, "neto": 556.00, "total": 656.08}}, "totales_por_unidad": {"DT": 656.08}}	a7dd5360609efcd07a77e57a97b62600b7c2f56cb6ba4e4a3ba754f7a1847625	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	FCL	20462522551	COMERCIALIZADORA LOS ANDES S.A.C.	\N	\N	\N	\N	0.00	0.00	0.00
9	17	44	COSU6965291517	CSGU6025964	2026-11-02	1	EMITIDA	REAL	913.00	164.34	1077.34	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 116.55, "item": 1, "neto": 647.50, "rubro": null, "total": 764.05, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 647.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA VIA CHANCAY", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 16.65, "item": 2, "neto": 92.50, "rubro": null, "total": 109.15, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 92.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "TRASLADO DE CONTENEDOR VACIO A DT VACIOS CALLAO", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 4.86, "item": 3, "neto": 27.00, "rubro": 944, "total": 31.86, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 27.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "MOVILIZACION PARA SERVICIOS - USO DE GRUA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 9.72, "item": 4, "neto": 54.00, "rubro": 831, "total": 63.72, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 27.00, "unidad": "EVENTO", "cantidad": 2, "concepto": "EST/DESES CONT - CUADRILLA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 9.72, "item": 5, "neto": 54.00, "rubro": 836, "total": 63.72, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 27.00, "unidad": "EVENTO", "cantidad": 2, "concepto": "EST/DES - MONTACARGAS 3TM", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 3.96, "item": 6, "neto": 22.00, "rubro": 790, "total": 25.96, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 22.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "VERIFICACION DE DATOS CHANCAY", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 2.88, "item": 7, "neto": 16.00, "rubro": 144, "total": 18.88, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 16.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20236802711, "tipo": "CLIENTE", "nombre": "COMERCIALIZADORA ORIENTE", "razon_social": "COMERCIALIZADORA ORIENTE S.A.C."}, "alertas": [{"nivel": "medio", "mensaje": "Hay conceptos sin código de rubro en Confac"}, {"nivel": "info", "mensaje": "DERECHO A LA DESCARGA VIA CHANCAY: REVISAR: Rubro de facturación por confirmar (descarga vía Chancay)"}, {"nivel": "info", "mensaje": "TRASLADO DE CONTENEDOR VACIO A DT VACIOS CALLAO: Predeterminado en impo; se quita si el vacío va a Chancay u otro destino"}], "cliente": {"ruc": 20236802711, "razon_social": "COMERCIALIZADORA ORIENTE S.A.C."}, "monedas": ["USD"], "totales": {"igv": 164.34, "neto": 913.00, "total": 1077.34}, "igv_tasa": 0.18, "servicio": {"bl": "COSU6965291517", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "COSCO", "clase_imo": null, "operacion": "IMPO", "contenedor": "CSGU6025964", "tipo_carga": "DRY", "fecha_retiro": "2026-11-02", "fecha_ingreso": "2026-10-21", "linea_naviera": "COSCO SHIPPING LINES CO.", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS SIGMA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 12, "fecha_salida_dt": "2026-11-02", "operador_portuario": "CHANCAY"}, "tarifario": {"codigo": "ORIENTE-IMPO-FCL-2026-08", "mercaderia": null, "vigente_desde": "2026-08-31"}, "elecciones": [], "liquidacion": {"id": 9, "codigo": "LQ-000009", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [{"fecha": "2026-10-23", "cuadrilla": true, "manipuleo": true, "operacion": "AFORO FISICO", "montacarga": true, "observaciones": null}, {"fecha": "2026-11-02", "cuadrilla": true, "manipuleo": false, "operacion": "TRASEGADO", "montacarga": true, "observaciones": null}], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 164.34, "neto": 913.00, "total": 1077.34}}, "totales_por_unidad": {"DT": 1077.34}}	67cf7c548cf29dec2e3ca7aaff52882782cde8aed1a46f2620e078c5ed1815a5	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	FCL	20236802711	COMERCIALIZADORA ORIENTE S.A.C.	\N	\N	\N	\N	0.00	0.00	0.00
10	6	7	759G437027	WHSU7940359	2026-05-23	1	EMITIDA	REAL	722.00	129.96	851.96	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 2.70, "item": 1, "neto": 15.00, "rubro": 400, "total": 17.70, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 15.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "RECARGO DT (COMBUSTIBLE)", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 57.42, "item": 2, "neto": 319.00, "rubro": 784, "total": 376.42, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 319.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 4.77, "item": 3, "neto": 26.50, "rubro": 790, "total": 31.27, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 26.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "VERIFICACION DE DATOS", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 3.87, "item": 4, "neto": 21.50, "rubro": 144, "total": 25.37, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 21.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "CONTENEDORES ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 61.20, "item": 5, "neto": 340.00, "rubro": null, "total": 401.20, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 34.00, "unidad": "DIA", "cantidad": 10, "concepto": "ALMACENAJE DESDE EL DIA 31 - CNT 40", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20099986612, "tipo": "CLIENTE", "nombre": "DISTRIBUIDORA SAN MARTIN", "razon_social": "DISTRIBUIDORA SAN MARTIN S.A.C."}, "alertas": [{"nivel": "medio", "mensaje": "Hay conceptos sin código de rubro en Confac"}, {"nivel": "medio", "mensaje": "40 días en depósito: supera los 30 días libres, se cobran 10 días de almacenaje"}, {"nivel": "info", "mensaje": "DERECHO A LA DESCARGA: Incluye tracción, manipuleo, 30 días libres"}], "cliente": {"ruc": 20099986612, "razon_social": "DISTRIBUIDORA SAN MARTIN S.A.C."}, "monedas": ["USD"], "totales": {"igv": 129.96, "neto": 722.00, "total": 851.96}, "igv_tasa": 0.18, "servicio": {"bl": "759G437027", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "WAN HAI", "clase_imo": null, "operacion": "IMPO", "contenedor": "WHSU7940359", "tipo_carga": "DRY", "fecha_retiro": "2026-05-23", "fecha_ingreso": "2026-04-13", "linea_naviera": "WAN HAI LINES LTD.", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS CHI S.A.C.", "conexion_reefer": false, "dias_en_deposito": 40, "fecha_salida_dt": "2026-05-23", "operador_portuario": "DPW"}, "tarifario": {"codigo": "SANMARTIN-IMPO-FCL-2026-01", "mercaderia": null, "vigente_desde": "2026-01-12"}, "elecciones": [], "liquidacion": {"id": 10, "codigo": "LQ-000010", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 129.96, "neto": 722.00, "total": 851.96}}, "totales_por_unidad": {"DT": 851.96}}	f02684b74ac5b00f4aa7c9600b94bf0cb0ba74c751e9fd219483bb117985ab78	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	FCL	20099986612	DISTRIBUIDORA SAN MARTIN S.A.C.	\N	\N	\N	\N	0.00	0.00	0.00
7	4	5	MEDUAFU33677	MSDU7770322	2026-11-26	1	ANULADA	REAL	562.80	101.30	664.10	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 64.80, "item": 1, "neto": 360.00, "rubro": 968, "total": 424.80, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 360.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 10.26, "item": 2, "neto": 57.00, "rubro": null, "total": 67.26, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 57.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "TRACCION", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 6.30, "item": 3, "neto": 35.00, "rubro": 774, "total": 41.30, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 35.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "RECARGO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 4.82, "item": 4, "neto": 26.80, "rubro": null, "total": 31.62, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 26.80, "unidad": "PORCENTAJE", "cantidad": 1, "concepto": "GASTOS ADMINISTRATIVOS (5%)", "eleccion": null, "porcentaje": 5.00, "unidad_negocio": "DT"}, {"igv": 5.04, "item": 5, "neto": 28.00, "rubro": 944, "total": 33.04, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 28.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "MOVILIZACION PARA SERVICIOS - USO DE GRUA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 5.04, "item": 6, "neto": 28.00, "rubro": 831, "total": 33.04, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 28.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "EST/DESES CONT 40 - CUADRILLA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 5.04, "item": 7, "neto": 28.00, "rubro": 836, "total": 33.04, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 28.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "EST/DES 40 - MONTACARGAS 3TM", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20510463928, "tipo": "CLIENTE", "nombre": "TEXTILES LA ESPERANZA", "razon_social": "TEXTILES LA ESPERANZA S.A."}, "alertas": [{"nivel": "medio", "mensaje": "Hay conceptos sin código de rubro en Confac"}, {"nivel": "info", "mensaje": "GASTOS ADMINISTRATIVOS: 5% del total facturado (DT). Rubro por confirmar"}, {"nivel": "info", "mensaje": "RECARGO A LA DESCARGA: Sujeto a variación vía comunicado"}, {"nivel": "info", "mensaje": "TRACCION: REVISAR: Falta el código de rubro de la tracción"}], "cliente": {"ruc": 20510463928, "razon_social": "TEXTILES LA ESPERANZA S.A."}, "monedas": ["USD"], "totales": {"igv": 101.30, "neto": 562.80, "total": 664.10}, "igv_tasa": 0.18, "servicio": {"bl": "MEDUAFU33677", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "MSC", "clase_imo": null, "operacion": "IMPO", "contenedor": "MSDU7770322", "tipo_carga": "DRY", "fecha_retiro": "2026-11-26", "fecha_ingreso": "2026-11-09", "linea_naviera": "MEDITERRANEAN SHIPPING COMPANY", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS KAPPA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 17, "fecha_salida_dt": "2026-11-26", "operador_portuario": "APM"}, "tarifario": {"codigo": "LAESPERANZA-IMPO-FCL-2025-09", "mercaderia": null, "vigente_desde": "2025-09-01"}, "elecciones": [], "liquidacion": {"id": 7, "codigo": "LQ-000007", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [{"fecha": "2026-11-17", "cuadrilla": true, "manipuleo": true, "operacion": "SENASA", "montacarga": true, "observaciones": null}], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 101.30, "neto": 562.80, "total": 664.10}}, "totales_por_unidad": {"DT": 664.10}}	7905bf22b1fde559c1e63a7f29d6e6388a635ddfa9014e1bbde1fff530fe14c9	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	Ejemplo: cambio de fecha de retiro (Ana Torres)	2026-12-10 22:13:22.417459+00	FCL	20510463928	TEXTILES LA ESPERANZA S.A.	\N	\N	\N	\N	0.00	0.00	0.00
11	3	4	SAOA97178	HAMU3085351	2026-12-01	1	EMITIDA	REAL	1145.00	206.10	1351.10	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 192.87, "item": 1, "neto": 1071.50, "rubro": 784, "total": 1264.37, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 1071.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "SERVICIO INTEGRAL DE DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 6.57, "item": 2, "neto": 36.50, "rubro": 144, "total": 43.07, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 36.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "CONTENEDORES ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 6.66, "item": 3, "neto": 37.00, "rubro": 774, "total": 43.66, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 37.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "RECARGO A LA DESCARGA (SUJETO A COYUNTURA)", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20285593361, "tipo": "CLIENTE", "nombre": "IMPORTADORA SANTA ROSA", "razon_social": "IMPORTADORA SANTA ROSA S.A."}, "alertas": [{"nivel": "info", "mensaje": "SERVICIO INTEGRAL DE DESCARGA: Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos"}], "cliente": {"ruc": 20285593361, "razon_social": "IMPORTADORA SANTA ROSA S.A."}, "monedas": ["USD"], "totales": {"igv": 206.10, "neto": 1145.00, "total": 1351.10}, "igv_tasa": 0.18, "servicio": {"bl": "SAOA97178", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "HAPAG LLOYD", "clase_imo": null, "operacion": "IMPO", "contenedor": "HAMU3085351", "tipo_carga": "DRY", "fecha_retiro": "2026-12-01", "fecha_ingreso": "2026-11-28", "linea_naviera": "HAPAG-LLOYD AG.", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS THETA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 3, "fecha_salida_dt": "2026-12-01", "operador_portuario": "DPW"}, "tarifario": {"codigo": "SANTAROSA-IMPO-FCL-2026-09", "mercaderia": null, "vigente_desde": "2026-09-03"}, "elecciones": [], "liquidacion": {"id": 11, "codigo": "LQ-000011", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 206.10, "neto": 1145.00, "total": 1351.10}}, "totales_por_unidad": {"DT": 1351.10}}	2fcf8cb10d98d65f57116b53abf33af56d3092ac4d70c35df0c5241a5b3e75ec	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	FCL	20285593361	IMPORTADORA SANTA ROSA S.A.	\N	\N	\N	\N	0.00	0.00	0.00
1	2	3	MAEU019601743	MRSU4930850	2026-11-27	1	FACTURADA	REAL	712.50	128.25	840.75	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 77.49, "item": 1, "neto": 430.50, "rubro": 968, "total": 507.99, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 430.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 36.90, "item": 2, "neto": 205.00, "rubro": 138, "total": 241.90, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 205.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "SERVICIO DE TERMINAL", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 7.38, "item": 3, "neto": 41.00, "rubro": 774, "total": 48.38, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 41.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "RECARGO A LA DESCARGA (20% SERV. TERMINAL)", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 2.97, "item": 4, "neto": 16.50, "rubro": 400, "total": 19.47, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 16.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "RECARGO DT (COMBUSTIBLE)", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 3.51, "item": 5, "neto": 19.50, "rubro": 144, "total": 23.01, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 19.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "CONTENEDORES ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20107477064, "tipo": "AGENCIA", "nombre": "AGENCIA DE ADUANAS ALFA", "razon_social": "AGENCIA DE ADUANAS ALFA S.A.C."}, "alertas": [{"nivel": "info", "mensaje": "Tarifario del acuerdo con la agencia AGENCIA DE ADUANAS ALFA; se factura al cliente CORPORACION EL MIRADOR S.A.C."}], "cliente": {"ruc": 20808210054, "razon_social": "CORPORACION EL MIRADOR S.A.C."}, "monedas": ["USD"], "totales": {"igv": 128.25, "neto": 712.50, "total": 840.75}, "igv_tasa": 0.18, "servicio": {"bl": "MAEU019601743", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "MAERSK", "clase_imo": null, "operacion": "IMPO", "contenedor": "MRSU4930850", "tipo_carga": "DRY", "fecha_retiro": "2026-11-27", "fecha_ingreso": "2026-11-01", "linea_naviera": "MAERSK LINE", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS ALFA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 26, "fecha_salida_dt": "2026-11-27", "operador_portuario": "APM"}, "tarifario": {"codigo": "ALFA-IMPO-FCL-2025-12", "mercaderia": null, "vigente_desde": "2025-12-17"}, "elecciones": [], "liquidacion": {"id": 1, "codigo": "LQ-000001", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 128.25, "neto": 712.50, "total": 840.75}}, "totales_por_unidad": {"DT": 840.75}}	150eff548ba02894e6e8429623dc5942d8188a4cd7787b78189222138000e163	Ana Torres	2026-12-10 22:13:22.417459+00	F001-002101	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	FCL	20808210054	CORPORACION EL MIRADOR S.A.C.	\N	\N	\N	1	0.00	0.00	0.00
2	15	42	NBJH06727491	FCIU9454581	2026-11-30	1	FACTURADA	REAL	583.00	104.94	687.94	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 95.94, "item": 1, "neto": 533.00, "rubro": 968, "total": 628.94, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 533.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 3.60, "item": 2, "neto": 20.00, "rubro": 144, "total": 23.60, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 20.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 5.40, "item": 3, "neto": 30.00, "rubro": 944, "total": 35.40, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 30.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "MOVILIZACION PARA SERVICIOS - USO DE GRUA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20648741511, "tipo": "CLIENTE", "nombre": "IMPORTADORA BELLAVISTA", "razon_social": "IMPORTADORA BELLAVISTA S.A.C."}, "alertas": [{"nivel": "info", "mensaje": "DERECHO A LA DESCARGA: Incluye verificación de datos, tracción, manipuleos y 30 días libres"}], "cliente": {"ruc": 20648741511, "razon_social": "IMPORTADORA BELLAVISTA S.A.C."}, "monedas": ["USD"], "totales": {"igv": 104.94, "neto": 583.00, "total": 687.94}, "igv_tasa": 0.18, "servicio": {"bl": "NBJH06727491", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "MSC", "clase_imo": null, "operacion": "IMPO", "contenedor": "FCIU9454581", "tipo_carga": "DRY", "fecha_retiro": "2026-11-30", "fecha_ingreso": "2026-11-09", "linea_naviera": "MEDITERRANEAN SHIPPING COMPANY", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS IOTA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 21, "fecha_salida_dt": "2026-11-30", "operador_portuario": "APM"}, "tarifario": {"codigo": "BELLAVISTA-IMPO-FCL-2026-01", "mercaderia": null, "vigente_desde": "2026-01-01"}, "elecciones": [], "liquidacion": {"id": 2, "codigo": "LQ-000002", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [{"fecha": "2026-11-11", "cuadrilla": false, "manipuleo": true, "operacion": "AFORO FISICO", "montacarga": false, "observaciones": null}, {"fecha": "2026-11-25", "cuadrilla": false, "manipuleo": false, "operacion": "TRASEGADO", "montacarga": false, "observaciones": null}, {"fecha": "2026-11-26", "cuadrilla": false, "manipuleo": false, "operacion": "TRASEGADO", "montacarga": false, "observaciones": null}], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 104.94, "neto": 583.00, "total": 687.94}}, "totales_por_unidad": {"DT": 687.94}}	6cc25f49a781a37e26e6cef4629e94fcd4609a06d46d47772435b0c9342e3c48	Ana Torres	2026-12-10 22:13:22.417459+00	F001-002102	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	FCL	20648741511	IMPORTADORA BELLAVISTA S.A.C.	\N	\N	\N	2	0.00	0.00	0.00
3	7	9	MAEU014888699	MRKU1063033	2026-11-30	1	FACTURADA	REAL	534.50	96.21	630.71	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 83.79, "item": 1, "neto": 465.50, "rubro": 784, "total": 549.29, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 465.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 12.42, "item": 2, "neto": 69.00, "rubro": 836, "total": 81.42, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 34.50, "unidad": "EVENTO", "cantidad": 2, "concepto": "EST/DES 40 - MONTACARGAS 3TM", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20207148751, "tipo": "AGENCIA", "nombre": "AGENCIA DE ADUANAS BETA", "razon_social": "AGENCIA DE ADUANAS BETA S.A.C."}, "alertas": [{"nivel": "info", "mensaje": "Tiene uso de área del puerto (PEN 580.00): no se suma aquí, se liquida aparte en la pestaña Uso de área (pendiente)"}, {"nivel": "info", "mensaje": "Tarifario del acuerdo con la agencia AGENCIA DE ADUANAS BETA; se factura al cliente INVERSIONES MONTE VERDE S.A.C."}, {"nivel": "info", "mensaje": "DERECHO A LA DESCARGA: Incluye alto cubicaje y verificación de datos DPW"}], "cliente": {"ruc": 20075271914, "razon_social": "INVERSIONES MONTE VERDE S.A.C."}, "monedas": ["USD"], "totales": {"igv": 96.21, "neto": 534.50, "total": 630.71}, "igv_tasa": 0.18, "servicio": {"bl": "MAEU014888699", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "MAERSK", "clase_imo": null, "operacion": "IMPO", "contenedor": "MRKU1063033", "tipo_carga": "DRY", "fecha_retiro": "2026-11-30", "fecha_ingreso": "2026-11-22", "linea_naviera": "MAERSK LINE", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS BETA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 8, "fecha_salida_dt": "2026-11-30", "operador_portuario": "DPW"}, "tarifario": {"codigo": "BETA-IMPO-FCL-2026-08", "mercaderia": null, "vigente_desde": "2026-08-24"}, "elecciones": [], "liquidacion": {"id": 3, "codigo": "LQ-000003", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [{"fecha": "2026-11-27", "cuadrilla": false, "manipuleo": false, "operacion": "TRASEGADO", "montacarga": true, "observaciones": null}, {"fecha": "2026-11-30", "cuadrilla": false, "manipuleo": false, "operacion": "TRASEGADO", "montacarga": true, "observaciones": null}], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 96.21, "neto": 534.50, "total": 630.71}}, "totales_por_unidad": {"DT": 630.71}}	bb43990e384b8df32f15805e167308e3d91c104b4d0ce4c458aa749fd1bfae55	Ana Torres	2026-12-10 22:13:22.417459+00	F001-002103	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	FCL	20075271914	INVERSIONES MONTE VERDE S.A.C.	\N	\N	\N	3	0.00	0.00	0.00
4	1	1	631550148	CAIU4477760	2026-12-01	1	FACTURADA	REAL	842.00	151.56	993.56	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 100.98, "item": 1, "neto": 561.00, "rubro": 784, "total": 661.98, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 561.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 6.84, "item": 2, "neto": 38.00, "rubro": 144, "total": 44.84, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 38.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "CONTENEDORES ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 8.28, "item": 3, "neto": 46.00, "rubro": 790, "total": 54.28, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 46.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "VERIFICACION DE DATOS", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 35.46, "item": 4, "neto": 197.00, "rubro": 865, "total": 232.46, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 197.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "TRANSPORTE ZONA 1", "eleccion": null, "porcentaje": null, "unidad_negocio": "INLAND"}], "moneda": "USD", "acuerdo": {"ruc": 20220476244, "tipo": "CLIENTE", "nombre": "DISTRIBUIDORA BUENAVENTURA", "razon_social": "DISTRIBUIDORA BUENAVENTURA S.A.C."}, "alertas": [], "cliente": {"ruc": 20220476244, "razon_social": "DISTRIBUIDORA BUENAVENTURA S.A.C."}, "monedas": ["USD"], "totales": {"igv": 151.56, "neto": 842.00, "total": 993.56}, "igv_tasa": 0.18, "servicio": {"bl": "631550148", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "ZIM", "clase_imo": null, "operacion": "IMPO", "contenedor": "CAIU4477760", "tipo_carga": "DRY", "fecha_retiro": "2026-12-01", "fecha_ingreso": "2026-11-19", "linea_naviera": "ZIM INTEGRATED SHIPPING SERVIC", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS DELTA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 12, "fecha_salida_dt": "2026-12-01", "operador_portuario": "DPW"}, "tarifario": {"codigo": "BUENAVENTURA-IMPO-FCL-2026-10", "mercaderia": null, "vigente_desde": "2026-10-14"}, "elecciones": [], "liquidacion": {"id": 4, "codigo": "LQ-000004", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 151.56, "neto": 842.00, "total": 993.56}}, "totales_por_unidad": {"DT": 761.10, "INLAND": 232.46}}	903780902fbdbe309e13a5e2da34170c8966a237ff7a977d60e7908467350202	Ana Torres	2026-12-10 22:13:22.417459+00	F001-002104	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	\N	FCL	20220476244	DISTRIBUIDORA BUENAVENTURA S.A.C.	\N	\N	\N	4	0.00	0.00	0.00
5	9	11	KCSSZP06727318	MSNU5082655	2026-11-28	1	EN_REVISION	REAL	564.50	101.61	666.11	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 94.77, "item": 1, "neto": 526.50, "rubro": 968, "total": 621.27, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 526.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 3.96, "item": 2, "neto": 22.00, "rubro": 144, "total": 25.96, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 22.00, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "CONTENEDORES ALTO CUBICAJE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 1.71, "item": 3, "neto": 9.50, "rubro": 774, "total": 11.21, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 9.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "RECARGO A LA DESCARGA (CONCESIÓN COMERCIAL)", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}, {"igv": 1.17, "item": 4, "neto": 6.50, "rubro": 400, "total": 7.67, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 6.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "RECARGO POR INCREMENTO DE COMBUSTIBLE", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20629979388, "tipo": "AGENCIA", "nombre": "AGENCIA DE ADUANAS GAMMA", "razon_social": "AGENCIA DE ADUANAS GAMMA S.A.C."}, "alertas": [{"nivel": "info", "mensaje": "Tiene uso de área del puerto (USD 260.00 + USD 180.00): no se suma aquí, se liquida aparte en la pestaña Uso de área (pendiente)"}, {"nivel": "info", "mensaje": "Tarifario del acuerdo con la agencia AGENCIA DE ADUANAS GAMMA; se factura al cliente CORPORACION EL SOL S.A.C."}], "cliente": {"ruc": 20330338955, "razon_social": "CORPORACION EL SOL S.A.C."}, "monedas": ["USD"], "totales": {"igv": 101.61, "neto": 564.50, "total": 666.11}, "igv_tasa": 0.18, "servicio": {"bl": "KCSSZP06727318", "iqbf": false, "clase": "HC", "en_dt": false, "tamano": 40, "isotype": null, "naviera": "MSC", "clase_imo": null, "operacion": "IMPO", "contenedor": "MSNU5082655", "tipo_carga": "DRY", "fecha_retiro": "2026-11-28", "fecha_ingreso": "2026-11-22", "linea_naviera": "MEDITERRANEAN SHIPPING COMPANY", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS GAMMA S.A.C.", "conexion_reefer": false, "dias_en_deposito": 6, "fecha_salida_dt": "2026-11-28", "operador_portuario": "APM"}, "tarifario": {"codigo": "GAMMA-IMPO-FCL-2026-09", "mercaderia": null, "vigente_desde": "2026-09-03"}, "elecciones": [], "liquidacion": {"id": 5, "codigo": "LQ-000005", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 101.61, "neto": 564.50, "total": 666.11}}, "totales_por_unidad": {"DT": 666.11}}	e43a05f84153baf618b62cde72322d90682c09ed8eb46a0cf8bc26d4d2ecc121	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	FCL	20330338955	CORPORACION EL SOL S.A.C.	\N	Luis Paredes	2026-12-10 22:13:22.417459+00	\N	0.00	0.00	0.00
6	5	6	SDB73S415547	MEDU3549403	2026-11-27	1	OBSERVADA	REAL	666.50	119.97	786.47	{"emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 119.97, "item": 1, "neto": 666.50, "rubro": 967, "total": 786.47, "moneda": "USD", "origen": "TARIFARIO", "tarifa": 666.50, "unidad": "CONTENEDOR", "cantidad": 1, "concepto": "DERECHO A LA DESCARGA", "eleccion": null, "porcentaje": null, "unidad_negocio": "DT"}], "moneda": "USD", "acuerdo": {"ruc": 20040805428, "tipo": "CLIENTE", "nombre": "INDUSTRIAS LA CUMBRE", "razon_social": "INDUSTRIAS LA CUMBRE S.A.C."}, "alertas": [{"nivel": "info", "mensaje": "DERECHO A LA DESCARGA: Incluye tracción, manipuleo, 30 días libres y verificación de datos DPW"}], "cliente": {"ruc": 20040805428, "razon_social": "INDUSTRIAS LA CUMBRE S.A.C."}, "monedas": ["USD"], "totales": {"igv": 119.97, "neto": 666.50, "total": 786.47}, "igv_tasa": 0.18, "servicio": {"bl": "SDB73S415547", "iqbf": false, "clase": "ST", "en_dt": false, "tamano": 20, "isotype": null, "naviera": "MSC", "clase_imo": null, "operacion": "IMPO", "contenedor": "MEDU3549403", "tipo_carga": "DRY", "fecha_retiro": "2026-11-27", "fecha_ingreso": "2026-11-17", "linea_naviera": "MEDITERRANEAN SHIPPING COMPANY", "tipo_servicio": "IMPO", "agencia_aduana": "AGENCIA DE ADUANAS OMICRON S.A.C.", "conexion_reefer": false, "dias_en_deposito": 10, "fecha_salida_dt": "2026-11-27", "operador_portuario": "APM"}, "tarifario": {"codigo": "LACUMBRE-IMPO-FCL-2026-09", "mercaderia": null, "vigente_desde": "2026-09-02"}, "elecciones": [], "liquidacion": {"id": 6, "codigo": "LQ-000006", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "movilizaciones": [], "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 119.97, "neto": 666.50, "total": 786.47}}, "totales_por_unidad": {"DT": 786.47}}	4b777a5b9e152fbda04f943b8c9140161ebb87eed4b6cf2c87695fb0058f7193	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	FCL	20040805428	INDUSTRIAS LA CUMBRE S.A.C.	Ejemplo: confirmar la fecha de retiro con el cliente	\N	\N	\N	0.00	0.00	0.00
12	1	2	ALMACEN CS 2026-11	CARGA SUELTA	2026-11-30	1	EMITIDA	REAL	990.00	178.20	1168.20	{"tipo": "CS_MENSUAL", "emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 8.10, "item": 1, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL 00CLO71007733.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 2, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL 00CLO76057772.0 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 3, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL 1207-7969-379.735.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 4, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7371018.0 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 5, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7371209.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 6, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7371322.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 7, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7371910.5 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 8, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7374225.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 9, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7374635.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 10, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7379135.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 11, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7379196.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 12, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7379258.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 13, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7379428.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 14, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7379863.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 15, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL CVR7379873.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 16, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL SAL7777307.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 17, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL SAL7777582.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 18, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL SUDU05SVC777830X.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 19, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL SUDU05SVC777835X.0 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 20, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL SUDU05SVC777835X.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 21, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL YYZ007770465.3 (30 días)", "unidad_negocio": "DT"}, {"igv": 8.10, "item": 22, "neto": 45.00, "rubro": 801, "total": 53.10, "origen": "ALMACENAJE_CS", "tarifa": 45.00, "unidad": "BL", "cantidad": 1, "concepto": "ALMACENAJE CS - BL YYZ033542100.3 (30 días)", "unidad_negocio": "DT"}], "moneda": "USD", "alertas": [], "cliente": {"ruc": 20220476244, "razon_social": "DISTRIBUIDORA BUENAVENTURA S.A.C."}, "detalle": [{"bl": "00CLO71007733.3", "dias": 30, "nave": "YM UTILITY", "bultos": 1.00, "importe": 45.00, "peso_kg": 17.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "328046", "tarifa_por_tonelada": false}, {"bl": "00CLO76057772.0", "dias": 30, "nave": "S.BEAUTY", "bultos": 28.00, "importe": 45.00, "peso_kg": 194.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "322348", "tarifa_por_tonelada": false}, {"bl": "1207-7969-379.735.3", "dias": 30, "nave": "CONCORD", "bultos": 21.00, "importe": 45.00, "peso_kg": 279.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "TRIU9168560 40'", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "326899", "tarifa_por_tonelada": false}, {"bl": "CVR7371018.0", "dias": 30, "nave": "TUTICORIN", "bultos": 10.00, "importe": 45.00, "peso_kg": 66.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "328494", "tarifa_por_tonelada": false}, {"bl": "CVR7371209.3", "dias": 30, "nave": "EVER LUCID", "bultos": 40.00, "importe": 45.00, "peso_kg": 176.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "NYKU5505268 40'", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "328631", "tarifa_por_tonelada": false}, {"bl": "CVR7371322.3", "dias": 30, "nave": "ANTHEAY", "bultos": 48.00, "importe": 45.00, "peso_kg": 273.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "NYKU5505268 40'", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "328926", "tarifa_por_tonelada": false}, {"bl": "CVR7371910.5", "dias": 30, "nave": "ERVING", "bultos": 27.00, "importe": 45.00, "peso_kg": 121.50, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "328465", "tarifa_por_tonelada": false}, {"bl": "CVR7374225.3", "dias": 30, "nave": "HO CHI MINH", "bultos": 2.00, "importe": 45.00, "peso_kg": 3.15, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "328044", "tarifa_por_tonelada": false}, {"bl": "CVR7374635.3", "dias": 30, "nave": "ALGOL", "bultos": 32.00, "importe": 45.00, "peso_kg": 304.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "328350", "tarifa_por_tonelada": false}, {"bl": "CVR7379135.3", "dias": 30, "nave": "EVER ENVOY", "bultos": 11.00, "importe": 45.00, "peso_kg": 49.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321297", "tarifa_por_tonelada": false}, {"bl": "CVR7379196.3", "dias": 30, "nave": "EVER ENVOY", "bultos": 5.00, "importe": 45.00, "peso_kg": 50.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321297", "tarifa_por_tonelada": false}, {"bl": "CVR7379258.3", "dias": 30, "nave": "EVER LEARNED", "bultos": 9.00, "importe": 45.00, "peso_kg": 31.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321151", "tarifa_por_tonelada": false}, {"bl": "CVR7379428.3", "dias": 30, "nave": "EVER LEGEND", "bultos": 43.00, "importe": 45.00, "peso_kg": 163.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321815", "tarifa_por_tonelada": false}, {"bl": "CVR7379863.3", "dias": 30, "nave": "XIN YA ZHOU", "bultos": 1.00, "importe": 45.00, "peso_kg": 5.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321215", "tarifa_por_tonelada": false}, {"bl": "CVR7379873.3", "dias": 30, "nave": "XIN YA ZHOU", "bultos": 44.00, "importe": 45.00, "peso_kg": 88.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321215", "tarifa_por_tonelada": false}, {"bl": "SAL7777307.3", "dias": 30, "nave": "ARKANSAS", "bultos": 9.00, "importe": 45.00, "peso_kg": 77.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "326951", "tarifa_por_tonelada": false}, {"bl": "SAL7777582.3", "dias": 30, "nave": "WAN HAI", "bultos": 4.00, "importe": 45.00, "peso_kg": 55.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "326638", "tarifa_por_tonelada": false}, {"bl": "SUDU05SVC777830X.3", "dias": 30, "nave": "MSK BRATAN", "bultos": 1.00, "importe": 45.00, "peso_kg": 8.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "322031", "tarifa_por_tonelada": false}, {"bl": "SUDU05SVC777835X.0", "dias": 30, "nave": "MSK BRATAN", "bultos": 28.00, "importe": 45.00, "peso_kg": 84.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "322031", "tarifa_por_tonelada": false}, {"bl": "SUDU05SVC777835X.3", "dias": 30, "nave": "MSK BRATAN", "bultos": 84.00, "importe": 45.00, "peso_kg": 316.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "TGHU7336020 40'", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "322031", "tarifa_por_tonelada": false}, {"bl": "YYZ007770465.3", "dias": 30, "nave": "C C ARKANSAS", "bultos": 22.00, "importe": 45.00, "peso_kg": 86.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321107", "tarifa_por_tonelada": false}, {"bl": "YYZ033542100.3", "dias": 30, "nave": "V.EXPRESS", "bultos": 42.00, "importe": 45.00, "peso_kg": 165.00, "periodos": [{"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 1, "factor_tn": 1.000}, {"dias": 5, "tarifa": 1.0000, "importe": 5.0000, "periodo": 2, "factor_tn": 1.000}, {"dias": 10, "tarifa": 1.5000, "importe": 15.0000, "periodo": 3, "factor_tn": 1.000}, {"dias": 10, "tarifa": 2.0000, "importe": 20.0000, "periodo": 4, "factor_tn": 1.000}], "ubicacion": "ALMACEN", "fecha_salida": null, "unidad_bulto": "CRTS", "fecha_ingreso": null, "motivo_salida": null, "orden_servicio": "321548", "tarifa_por_tonelada": false}], "monedas": ["USD"], "totales": {"igv": 178.20, "neto": 990.00, "total": 1168.20}, "igv_tasa": 0.18, "servicio": {"bl": "ALMACEN CS 2026-11", "bls": 22, "desde": "2026-11-01", "hasta": "2026-11-30", "periodo": "2026-11", "contenedor": "CARGA SUELTA", "descripcion": "Almacenaje de carga suelta en stock", "fecha_retiro": "2026-11-30"}, "tarifario": {"codigo": "BUENAVENTURA-CARGA-SUELTA-2026-01", "vigente_desde": "2026-01-01"}, "liquidacion": {"id": 12, "codigo": "LQ-000012", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 178.20, "neto": 990.00, "total": 1168.20}}, "totales_por_unidad": {"DT": 1168.20}}	a458d5a73ed221a9a4a556cc031b4f2c19dbe024dd23896277075473fbe65adc	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	CS_MENSUAL	\N	\N	\N	\N	\N	\N	0.00	0.00	0.00
13	1	2	CRT-DEMO-30	CARGA SUELTA	2026-11-18	1	EMITIDA	REAL	1105.00	198.90	1303.90	{"tipo": "CS_DEPOSITO", "emisor": {"sede": "DT CALLAO", "empresa": "DEPOSITO TEMPORAL DEMO S.A.C."}, "lineas": [{"igv": 71.10, "item": 1, "neto": 395.00, "rubro": 138, "total": 466.10, "origen": "TARIFARIO", "tarifa": 395.00, "unidad": "EVENTO", "cantidad": 1, "concepto": "SERVICIO DE TERMINAL (INGRESO)", "unidad_negocio": "DT"}, {"igv": 57.60, "item": 2, "neto": 320.00, "rubro": 865, "total": 377.60, "origen": "TARIFARIO", "tarifa": 160.00, "unidad": "VUELTA", "cantidad": 2, "concepto": "TRANSPORTE", "unidad_negocio": "INLAND"}, {"igv": 32.40, "item": 3, "neto": 180.00, "rubro": 29, "total": 212.40, "origen": "TARIFARIO", "tarifa": 30.00, "unidad": "HORA", "cantidad": 6.00, "concepto": "MANIPULEO MONTACARGA DEP SIMPLE (HORAS)", "unidad_negocio": "DT"}, {"igv": 37.80, "item": 4, "neto": 210.00, "rubro": 9, "total": 247.80, "origen": "TARIFARIO", "tarifa": 35.00, "unidad": "HORA", "cantidad": 6.00, "concepto": "CUADRILLA (HORAS)", "unidad_negocio": "DT"}], "moneda": "USD", "alertas": [], "cliente": {"ruc": 20220476244, "razon_social": "DISTRIBUIDORA BUENAVENTURA S.A.C."}, "monedas": ["USD"], "totales": {"igv": 198.90, "neto": 1105.00, "total": 1303.90}, "igv_tasa": 0.18, "servicio": {"bl": "CRT-DEMO-30", "m2": 50.40, "nave": "VIA TERRESTRE", "bultos": 42.00, "peso_kg": null, "carga_id": 30, "ubicacion": "ALMACEN", "contenedor": "CARGA SUELTA", "descripcion": "Carga suelta en depósito simple", "dias_libres": 30, "fecha_retiro": "2026-11-18", "unidad_bulto": "PALETAS", "fecha_ingreso": "2026-11-04", "orden_servicio": "070275", "dias_en_deposito": 14, "horas_cuadrilla_ingreso": 3.00, "horas_montacarga_ingreso": 3.00}, "tarifario": {"codigo": "BUENAVENTURA-CARGA-SUELTA-2026-01", "vigente_desde": "2026-01-01"}, "liquidacion": {"id": 13, "codigo": "LQ-000013", "origen": "REAL", "version": 1, "emitido_en": "2026-12-10T22:13:22.417459+00:00", "emitido_por": "Ana Torres"}, "version_formato": 1, "totales_por_moneda": {"USD": {"igv": 198.90, "neto": 1105.00, "total": 1303.90}}, "totales_por_unidad": {"DT": 926.30, "INLAND": 377.60}}	7d13cc55dea9a11d130c84fb416c99aa8dd29e098e0ae0c8d4fed3cbcd01915e	Ana Torres	2026-12-10 22:13:22.417459+00	\N	\N	\N	\N	\N	CS_DEPOSITO	\N	\N	\N	\N	\N	\N	0.00	0.00	0.00
\.


--
-- Data for Name: liquidacion_contenedor; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.liquidacion_contenedor (liquidacion_id, contenedor) FROM stdin;
\.


--
-- Data for Name: liquidacion_linea; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.liquidacion_linea (liquidacion_id, item, codigo_rubro, concepto, unidad_negocio, origen, tarifa, cantidad, neto, igv, total, moneda) FROM stdin;
1	1	968	DERECHO A LA DESCARGA	DT	TARIFARIO	430.50	1.00	430.50	77.49	507.99	USD
1	2	138	SERVICIO DE TERMINAL	DT	TARIFARIO	205.00	1.00	205.00	36.90	241.90	USD
1	3	774	RECARGO A LA DESCARGA (20% SERV. TERMINAL)	DT	TARIFARIO	41.00	1.00	41.00	7.38	48.38	USD
1	4	400	RECARGO DT (COMBUSTIBLE)	DT	TARIFARIO	16.50	1.00	16.50	2.97	19.47	USD
1	5	144	CONTENEDORES ALTO CUBICAJE	DT	TARIFARIO	19.50	1.00	19.50	3.51	23.01	USD
2	1	968	DERECHO A LA DESCARGA	DT	TARIFARIO	533.00	1.00	533.00	95.94	628.94	USD
2	2	144	ALTO CUBICAJE	DT	TARIFARIO	20.00	1.00	20.00	3.60	23.60	USD
2	3	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TARIFARIO	30.00	1.00	30.00	5.40	35.40	USD
3	1	784	DERECHO A LA DESCARGA	DT	TARIFARIO	465.50	1.00	465.50	83.79	549.29	USD
3	2	836	EST/DES 40 - MONTACARGAS 3TM	DT	TARIFARIO	34.50	2.00	69.00	12.42	81.42	USD
4	1	784	DERECHO A LA DESCARGA	DT	TARIFARIO	561.00	1.00	561.00	100.98	661.98	USD
4	2	144	CONTENEDORES ALTO CUBICAJE	DT	TARIFARIO	38.00	1.00	38.00	6.84	44.84	USD
4	3	790	VERIFICACION DE DATOS	DT	TARIFARIO	46.00	1.00	46.00	8.28	54.28	USD
4	4	865	TRANSPORTE ZONA 1	INLAND	TARIFARIO	197.00	1.00	197.00	35.46	232.46	USD
5	1	968	DERECHO A LA DESCARGA	DT	TARIFARIO	526.50	1.00	526.50	94.77	621.27	USD
5	2	144	CONTENEDORES ALTO CUBICAJE	DT	TARIFARIO	22.00	1.00	22.00	3.96	25.96	USD
5	3	774	RECARGO A LA DESCARGA (CONCESIÓN COMERCIAL)	DT	TARIFARIO	9.50	1.00	9.50	1.71	11.21	USD
5	4	400	RECARGO POR INCREMENTO DE COMBUSTIBLE	DT	TARIFARIO	6.50	1.00	6.50	1.17	7.67	USD
6	1	967	DERECHO A LA DESCARGA	DT	TARIFARIO	666.50	1.00	666.50	119.97	786.47	USD
7	1	968	DERECHO A LA DESCARGA	DT	TARIFARIO	360.00	1.00	360.00	64.80	424.80	USD
7	2	\N	TRACCION	DT	TARIFARIO	57.00	1.00	57.00	10.26	67.26	USD
7	3	774	RECARGO A LA DESCARGA	DT	TARIFARIO	35.00	1.00	35.00	6.30	41.30	USD
7	4	\N	GASTOS ADMINISTRATIVOS (5%)	DT	TARIFARIO	26.80	1.00	26.80	4.82	31.62	USD
7	5	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TARIFARIO	28.00	1.00	28.00	5.04	33.04	USD
7	6	831	EST/DESES CONT 40 - CUADRILLA	DT	TARIFARIO	28.00	1.00	28.00	5.04	33.04	USD
7	7	836	EST/DES 40 - MONTACARGAS 3TM	DT	TARIFARIO	28.00	1.00	28.00	5.04	33.04	USD
8	1	784	DERECHO A LA DESCARGA	DT	TARIFARIO	397.50	1.00	397.50	71.55	469.05	USD
8	2	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TARIFARIO	28.00	1.00	28.00	5.04	33.04	USD
8	3	831	EST/DESES CONT 40 - CUADRILLA (1 HORA)	DT	TARIFARIO	33.00	1.00	33.00	5.94	38.94	USD
8	4	836	EST/DES 40 - MONTACARGAS 3TM (1 HORA)	DT	TARIFARIO	33.00	1.00	33.00	5.94	38.94	USD
8	5	144	CONTENEDORES ALTO CUBICAJE	DT	TARIFARIO	29.00	1.00	29.00	5.22	34.22	USD
8	6	790	VERIFICACION DE DATOS	DT	TARIFARIO	35.50	1.00	35.50	6.39	41.89	USD
9	1	\N	DERECHO A LA DESCARGA VIA CHANCAY	DT	TARIFARIO	647.50	1.00	647.50	116.55	764.05	USD
9	2	\N	TRASLADO DE CONTENEDOR VACIO A DT VACIOS CALLAO	DT	TARIFARIO	92.50	1.00	92.50	16.65	109.15	USD
9	3	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TARIFARIO	27.00	1.00	27.00	4.86	31.86	USD
9	4	831	EST/DESES CONT - CUADRILLA	DT	TARIFARIO	27.00	2.00	54.00	9.72	63.72	USD
9	5	836	EST/DES - MONTACARGAS 3TM	DT	TARIFARIO	27.00	2.00	54.00	9.72	63.72	USD
9	6	790	VERIFICACION DE DATOS CHANCAY	DT	TARIFARIO	22.00	1.00	22.00	3.96	25.96	USD
9	7	144	ALTO CUBICAJE	DT	TARIFARIO	16.00	1.00	16.00	2.88	18.88	USD
10	1	400	RECARGO DT (COMBUSTIBLE)	DT	TARIFARIO	15.00	1.00	15.00	2.70	17.70	USD
10	2	784	DERECHO A LA DESCARGA	DT	TARIFARIO	319.00	1.00	319.00	57.42	376.42	USD
10	3	790	VERIFICACION DE DATOS	DT	TARIFARIO	26.50	1.00	26.50	4.77	31.27	USD
10	4	144	CONTENEDORES ALTO CUBICAJE	DT	TARIFARIO	21.50	1.00	21.50	3.87	25.37	USD
10	5	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TARIFARIO	34.00	10.00	340.00	61.20	401.20	USD
11	1	784	SERVICIO INTEGRAL DE DESCARGA	DT	TARIFARIO	1071.50	1.00	1071.50	192.87	1264.37	USD
11	2	144	CONTENEDORES ALTO CUBICAJE	DT	TARIFARIO	36.50	1.00	36.50	6.57	43.07	USD
11	3	774	RECARGO A LA DESCARGA (SUJETO A COYUNTURA)	DT	TARIFARIO	37.00	1.00	37.00	6.66	43.66	USD
12	1	801	ALMACENAJE CS - BL 00CLO71007733.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	2	801	ALMACENAJE CS - BL 00CLO76057772.0 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	3	801	ALMACENAJE CS - BL 1207-7969-379.735.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	4	801	ALMACENAJE CS - BL CVR7371018.0 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	5	801	ALMACENAJE CS - BL CVR7371209.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	6	801	ALMACENAJE CS - BL CVR7371322.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	7	801	ALMACENAJE CS - BL CVR7371910.5 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	8	801	ALMACENAJE CS - BL CVR7374225.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	9	801	ALMACENAJE CS - BL CVR7374635.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	10	801	ALMACENAJE CS - BL CVR7379135.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	11	801	ALMACENAJE CS - BL CVR7379196.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	12	801	ALMACENAJE CS - BL CVR7379258.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	13	801	ALMACENAJE CS - BL CVR7379428.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	14	801	ALMACENAJE CS - BL CVR7379863.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	15	801	ALMACENAJE CS - BL CVR7379873.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	16	801	ALMACENAJE CS - BL SAL7777307.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	17	801	ALMACENAJE CS - BL SAL7777582.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	18	801	ALMACENAJE CS - BL SUDU05SVC777830X.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	19	801	ALMACENAJE CS - BL SUDU05SVC777835X.0 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	20	801	ALMACENAJE CS - BL SUDU05SVC777835X.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	21	801	ALMACENAJE CS - BL YYZ007770465.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
12	22	801	ALMACENAJE CS - BL YYZ033542100.3 (30 días)	DT	ALMACENAJE_CS	45.00	1.00	45.00	8.10	53.10	USD
13	1	138	SERVICIO DE TERMINAL (INGRESO)	DT	TARIFARIO	395.00	1.00	395.00	71.10	466.10	USD
13	2	865	TRANSPORTE	INLAND	TARIFARIO	160.00	2.00	320.00	57.60	377.60	USD
13	3	29	MANIPULEO MONTACARGA DEP SIMPLE (HORAS)	DT	TARIFARIO	30.00	6.00	180.00	32.40	212.40	USD
13	4	9	CUADRILLA (HORAS)	DT	TARIFARIO	35.00	6.00	210.00	37.80	247.80	USD
\.


--
-- Data for Name: solicitante; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.solicitante (bl, parte_id, motivo, registrado_por, registrado_en) FROM stdin;
\.


--
-- Data for Name: uso_area_item; Type: TABLE DATA; Schema: liq; Owner: -
--

COPY liq.uso_area_item (servicio_id, liquidacion_id) FROM stdin;
\.


--
-- Data for Name: importacion; Type: TABLE DATA; Schema: ops; Owner: -
--

COPY ops.importacion (id, tipo, archivo, filas, aceptadas, rechazadas, detalle, creado_por, creado_en, procesadas, repetidas) FROM stdin;
1	MOVILIZACIONES	demo	0	0	0	[]	Ana Torres	2026-12-10 22:13:22.332752+00	0	0
2	SERV_ADICIONALES	demo	0	0	0	[]	Ana Torres	2026-12-10 22:13:22.334153+00	0	0
3	DT	demo	0	0	0	[]	Ana Torres	2026-12-10 22:13:22.334699+00	0	0
\.


--
-- Data for Name: importacion_fila; Type: TABLE DATA; Schema: ops; Owner: -
--

COPY ops.importacion_fila (importacion_id, fila, datos) FROM stdin;
\.


--
-- Data for Name: importacion_problema; Type: TABLE DATA; Schema: ops; Owner: -
--

COPY ops.importacion_problema (importacion_id, fila, contenedor, motivo) FROM stdin;
\.


--
-- Data for Name: movilizacion; Type: TABLE DATA; Schema: ops; Owner: -
--

COPY ops.movilizacion (id, importacion_id, fila, fecha, regimen, agencia, tipo_raw, tamano, contenedor, contenedor_valido, operacion, aforo, senasa, bl, orden_trabajo, cliente, cuadrilla, montacarga, montacarga_5tm, antecamara, manipuleo, observaciones, ejecutivo) FROM stdin;
77394	1	10985	2026-01-29	IMPORTACION	AGENCIA DE ADUANAS MU S.A.C.	HC40	40	CSLU0170118	t	AFORO	t	f	KDBW04307715	377074392	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
77724	1	11313	2026-02-10	IMPORTACION	\N	HC40	40	CSLU0170118	t	TRASEGADO	f	f	KDBW04307715	377074095	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
77992	1	11585	2026-02-19	IMPORTACION	AGENCIA DE ADUANAS MU S.A.C.	HC40	40	TIIU5782545	t	AFORO FISICO	t	f	KDBW06737779	377074532	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
77993	1	11586	2026-02-19	IMPORTACION	AGENCIA DE ADUANAS MU S.A.C.	HC40	40	FFAU0113946	t	AFORO FISICO	t	f	KDBW04307304	377074538	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
78349	1	11959	2026-03-03	IMPORTACION	\N	HC40	40	OOCU8354423	t	VENTILACION	f	f	KDBW06737756	377074932	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
78393	1	12002	2026-03-04	IMPORTACION	\N	HC40	40	TIIU5782545	t	TRASEGADO	f	f	KDBW06737779	377074901	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
78529	1	12152	2026-03-06	IMPORTACION	\N	HC40	40	CSNU8367332	t	AFORO FISICO	t	f	KDBW06737740	377074967	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	t	\N	\N
78530	1	12153	2026-03-06	IMPORTACION	\N	HC40	40	OOCU6357721	t	AFORO FISICO	t	f	KDBW06737748	377074963	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
78830	1	12481	2026-03-16	IMPORTACION	\N	HC40	40	OOCU6357721	t	TRASEGADO	f	f	KDBW06737748	377074454	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
78883	1	12535	2026-03-17	IMPORTACION	\N	HC40	40	CSNU8367332	t	TRASEGADO	f	f	KDBW06737740	377074456	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
79106	1	12759	2026-03-20	IMPORTACION	\N	HC40	40	CSGU6046864	t	AFORO FISICO	t	f	KDBW06707778	PENDIENTE	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
79107	1	12760	2026-03-20	IMPORTACION	\N	HC40	40	OOLU8972752	t	AFORO FISICO	t	f	KDBW06737789	PENDIENTE	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
79350	1	13008	2026-03-30	IMPORTACION	\N	HC40	40	CSGU6046864	t	TRASEGADO	f	f	KDBW06707778	377074174	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
79983	1	13649	2026-04-17	IMPORTACION	\N	HC40	40	TXGU8087746	t	AFORO FISICO	t	f	KDBW06757771	377074814	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
80249	1	13920	2026-04-28	IMPORTACION	\N	HC40	40	TXGU8087746	t	TRASEGADO	f	f	KDBW06757771	377074268	COMERCIALIZADORA ORIENTE S.A.C.	t	f	f	f	f	\N	\N
80277	1	13948	2026-04-29	IMPORTACION	\N	HC40	40	TXGU8087746	t	TRASEGADO	f	f	KDBW06757771	377074210	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
80315	1	13987	2026-04-30	IMPORTACION	\N	HC40	40	CSNU7341605	t	PREVIO	f	f	KDBW06757790	377074288	COMERCIALIZADORA ORIENTE S.A.C.	t	f	f	f	f	\N	\N
80891	1	14570	2026-05-15	IMPORTACION	\N	HC40	40	CSNU7341605	t	TRASEGADO	f	f	KDBW06757790	377076345	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
81073	1	14752	2026-05-20	IMPORTACION	\N	HC40	40	FCIU9940069	t	AFORO FISICO	t	f	KDBW06757741	377076320	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
81168	1	14847	2026-05-22	IMPORTACION	\N	HC40	40	FCIU9940069	t	AFORO FISICO	t	f	KDBW06757741	377076320 PENDIENTE DE AYER	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
81564	1	15279	2026-05-30	IMPORTACION	\N	HC40	40	FCIU9940069	t	TRASEGADO	f	f	KDBW06757741	377076579	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
81691	1	15409	2026-06-04	IMPORTACION	\N	HC40	40	FFAU6962956	t	TRASEGADO	f	f	KDBW06797734	377076543	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
82074	1	15802	2026-06-12	IMPORTACION	\N	HC40	40	OOCU6388450	t	TRASEGADO	f	f	KDBW06797783	377076966	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
82592	1	16328	2026-06-26	IMPORTACION	\N	HC40	40	OOCU6388450	t	TRASEGADO	f	f	KDBW06797783	377076651	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	t	\N	\N
83118	1	16862	2026-07-10	IMPORTACION	\N	HC40	40	CSNU8153984	t	AFORO FISICO	t	f	TLEXP6747227	377076839	COMERCIALIZADORA ORIENTE S.A.C.	t	f	f	f	f	\N	\N
83607	1	17371	2026-07-22	IMPORTACION	\N	HC40	40	OOCU5566054	t	AFORO FISICO	t	f	KDBW06747727	377076286	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
83682	1	17461	2026-07-24	IMPORTACION	\N	HC40	40	CSGU6811407	t	PENDIENTE	f	f	COSU6475473087	377071738	COMERCIALIZADORA ORIENTE S.A.C.	t	f	f	f	t	\N	\N
83698	1	17477	2026-07-24	IMPORTACION	\N	HC40	40	CSNU8153984	t	TRASEGADO	f	f	TLEXP6747227	377071705	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	t	\N	\N
83829	1	17613	2026-07-31	IMPORTACION	COMERCIALIZADORA ORIENTE S.A.C.	HC40	40	CSGU6811407	t	TRASEGADO	f	f	COSU6475473087	377071789	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
83965	1	17753	2026-08-04	IMPORTACION	\N	HC40	40	OOCU5566054	t	TRASEGADO	f	f	KDBW06747727	377071303	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
84140	1	17930	2026-08-08	IMPORTACION	\N	HC40	40	DFSU7812083	t	TRASEGADO	f	f	TLEXP6767175A	377071328	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
84217	1	18006	2026-08-10	IMPORTACION	\N	HC40	40	CSNU7491333	t	PREVIO	f	f	COSU6475451907	377071036	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
84292	1	18080	2026-08-12	IMPORTACION	\N	HC40	40	OOCU9954171	t	TRASEGADO	f	f	TLEXP6767175B	377071058	COMERCIALIZADORA ORIENTE S.A.C.	f	f	f	f	f	\N	\N
84525	1	18313	2026-08-15	EXPORTACION	\N	HC40	40	HAMU5041882	t	VEVNTILACION	f	f	37116328	077332081	COMERCIALIZADORA CRUZ DEL SUR S.A.C.	f	f	f	f	t	\N	\N
84632	1	18421	2026-08-18	IMPORTACION	\N	HC40	40	CSNU7491333	t	AFORO FISICO	t	f	COSU6475451907	377071503	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
84832	1	18624	2026-08-21	IMPORTACION	\N	HC40	40	HAMU4034852	t	TRASEGADO	f	f	SZES06767533	377071976	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
84850	1	18642	2026-08-21	IMPORTACION	\N	HC40	40	CSNU7491333	t	AFORO FISICO	t	f	COSU6475451907	377071930	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	María Quispe
84927	1	18722	2026-08-25	IMPORTACION	\N	HC40	40	CSNU7491333	t	TRASEGADO	f	f	COSU6475451907	377071904	COMERCIALIZADORA ORIENTE S.A.C.	f	t	f	f	f	\N	\N
85190	1	18990	2026-08-31	EXPORTACION	\N	HC40	40	HAMU1230804	t	VENTILACION	f	f	02284161	077332680	COMERCIALIZADORA CRUZ DEL SUR S.A.C.	f	f	f	f	t	\N	\N
86343	1	20185	2026-09-30	IMPORTACION	\N	HC40	40	CSGU7329787	t	PREVIO	f	f	TLEXP6717639	377071801	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
86544	1	20391	2026-10-07	IMPORTACION	\N	HC40	40	MSMU7613320	t	SENASA	f	t	MEDUAFU75095	377071203	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
86545	1	20392	2026-10-07	IMPORTACION	\N	ST40	40	MSDU4541533	t	SENASA	f	t	MEDUAFU75095	377071203	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
86546	1	20393	2026-10-07	IMPORTACION	\N	ST40	40	MSBU4578258	t	SENASA	f	t	MEDUAFU75095	377071203	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
86557	1	20403	2026-10-07	IMPORTACION	\N	ST40	40	GESU6662441	t	SENASA	f	t	MEDUAFU75095	377071203	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
86558	1	20404	2026-10-07	IMPORTACION	\N	ST40	40	MSCU4423500	t	SENASA	f	t	MEDUAFU75095	377071203	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
86672	1	20520	2026-10-09	IMPORTACION	\N	HC40	40	CSGU7329787	t	AFORO FISICO	t	f	TLEXP6717639	377071295	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
86792	1	20643	2026-10-15	IMPORTACION	\N	HC40	40	CSGU7329787	t	TRASEGADO	f	f	TLEXP6717639	377071280	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
86825	1	20676	2026-10-16	EXPORTACION	AGENCIA DE ADUANAS GAMMA S.A.C.	HC40	40	SMLU4812139	t	SERFOR	f	f	016840989	077307675	CORPORACION EL ROBLE S.A.C.	t	t	f	f	f	\N	\N
86898	1	20751	2026-10-20	IMPORTACION	\N	HC40	40	NYKU7708942	t	SENASA	f	t	ONEYNB6BDAA40877	377078706	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
86900	1	20753	2026-10-20	IMPORTACION	\N	HC40	40	FANU1998672	t	SENASA	f	t	HLCUGY5067207983	377078708	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86901	1	20754	2026-10-20	IMPORTACION	\N	HC40	40	HAMU1947360	t	SENASA	f	t	HLCUGY5067207983	377078708	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86902	1	20755	2026-10-20	IMPORTACION	\N	HC40	40	HAMU3510949	t	SENASA	f	t	HLCUGY5067207983	377078708	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86903	1	20756	2026-10-20	IMPORTACION	\N	HC40	40	HPCU4879716	t	SENASA	f	t	HLCUGY5067207983	377078708	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86909	1	20763	2026-10-20	IMPORTACION	\N	ST20	20	OOLU0795054	t	AFORO FISICO	t	f	MDE7755351	377078759	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
86917	1	20771	2026-10-20	IMPORTACION	\N	HC40	40	FANU1118885	t	SENASA	f	t	HLCUGY5067234597	377078751	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86918	1	20772	2026-10-20	IMPORTACION	\N	HC40	40	HAMU0763455	t	SENASA	f	t	HLCUGY5067234597	377078751	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86919	1	20773	2026-10-20	IMPORTACION	\N	HC40	40	HAMU2974544	t	SENASA	f	t	HLCUGY5067234597	377078751	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86920	1	20774	2026-10-20	IMPORTACION	\N	HC40	40	UETU1734145	t	SENASA	f	t	HLCUGY5067234597	377078751	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86921	1	20775	2026-10-20	IMPORTACION	\N	HC40	40	HAMU2219604	t	SENASA	f	t	HLCUGY5067236917	377078758	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86922	1	20776	2026-10-20	IMPORTACION	\N	HC40	40	HAMU4444559	t	SENASA	f	t	HLCUGY5067236917	377078758	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86923	1	20777	2026-10-20	IMPORTACION	\N	HC40	40	HAMU4610351	t	SENASA	f	t	HLCUGY5067236917	377078758	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86924	1	20778	2026-10-20	IMPORTACION	\N	HC40	40	HAMU4656054	t	SENASA	f	t	HLCUGY5067236917	377078758	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86925	1	20779	2026-10-20	IMPORTACION	\N	HC40	40	FANU4404542	t	SENASA	f	t	OP77711930	377078752	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86926	1	20780	2026-10-20	IMPORTACION	\N	HC40	40	HAMU5089361	t	SENASA	f	t	OP77711930	377078752	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86927	1	20781	2026-10-20	IMPORTACION	\N	HC40	40	SEKU6737956	t	SENASA	f	t	OP77711930	377078752	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86928	1	20782	2026-10-20	IMPORTACION	\N	HC40	40	UETU5897109	t	SENASA	f	t	OP77711930	377078752	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86954	1	20811	2026-10-21	IMPORTACION	\N	ST20	20	UETU2821964	t	SENASA	f	t	BREM6819/06	377078794	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86955	1	20812	2026-10-21	IMPORTACION	\N	HC40	40	FFAU8821026	t	SENASA	f	t	HLCUGY5067206627	377078796	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86956	1	20813	2026-10-21	IMPORTACION	\N	HC40	40	GCXU5913366	t	SENASA	f	t	HLCUGY5067206627	377078796	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86957	1	20814	2026-10-21	IMPORTACION	\N	HC40	40	HLBU1869499	t	SENASA	f	t	HLCUGY5067206627	377078796	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86958	1	20815	2026-10-21	IMPORTACION	\N	HC40	40	TXGU7162444	t	SENASA	f	t	HLCUGY5067206627	377078796	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86983	1	20840	2026-10-22	IMPORTACION	\N	ST20	20	CAIU7502975	t	SENASA	f	t	BREM6815/06	377078741	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
86984	1	20841	2026-10-22	IMPORTACION	\N	HC40	40	MRKU9243221	t	AFORO FISICO	t	f	LZSK070678911	377078748	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	t	\N	\N
86985	1	20842	2026-10-22	IMPORTACION	\N	HC40	40	MRSU3432468	t	AFORO FISICO	t	f	LZSK070678911	377078748	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	t	\N	\N
87016	1	20873	2026-10-23	IMPORTACION	\N	HC40	40	MRSU5780760	t	TRASEGADO	f	f	LZSK070678078	377078710	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87017	1	20874	2026-10-23	IMPORTACION	\N	HC40	40	MRSU3829959	t	TRASEGADO	f	f	LZSK070678078	377078710	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87019	1	20876	2026-10-23	IMPORTACION	\N	HC40	40	MIEU3363030	t	SENASA	f	t	MAEU018824849	377078715	NEGOCIACIONES LOS JARDINES S.A.C.	t	f	f	f	t	\N	\N
87027	1	20884	2026-10-23	IMPORTACION	\N	HC40	40	CSGU6025964	t	AFORO FISICO	t	f	COSU6965291517	377078718	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
87107	1	20965	2026-10-26	IMPORTACION	\N	HC40	40	HAMU1884066	t	SENASA	f	t	HLCUGY5067259392	377078721	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87108	1	20966	2026-10-26	IMPORTACION	\N	HC40	40	HAMU3621808	t	SENASA	f	t	HLCUGY5067259392	377078721	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87109	1	20967	2026-10-26	IMPORTACION	\N	HC40	40	GCXU1929277	t	SENASA	f	t	HLCUGY5067259392	377078721	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87110	1	20968	2026-10-26	IMPORTACION	\N	HC40	40	FANU3002657	t	SENASA	f	t	HLCUGY5067259392	377078721	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87111	1	20969	2026-10-26	IMPORTACION	\N	HC40	40	FANU1697405	t	SENASA	f	t	HLCUGY5067253519	377078728	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87112	1	20970	2026-10-26	IMPORTACION	\N	HC40	40	SEGU6530537	t	SENASA	f	t	HLCUGY5067253519	377078728	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87113	1	20971	2026-10-26	IMPORTACION	\N	HC40	40	HAMU2866832	t	SENASA	f	t	HLCUGY5067253519	377078728	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87114	1	20972	2026-10-26	IMPORTACION	\N	HC40	40	HAMU1768739	t	SENASA	f	t	HLCUGY5067253519	377078728	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87115	1	20973	2026-10-26	IMPORTACION	\N	HC40	40	FANU1939005	t	SENASA	f	t	HLCUGY5067255208	377078722	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87116	1	20974	2026-10-26	IMPORTACION	\N	HC40	40	HAMU3120494	t	SENASA	f	t	HLCUGY5067255208	377078722	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87117	1	20975	2026-10-26	IMPORTACION	\N	HC40	40	HAMU3870333	t	SENASA	f	t	HLCUGY5067255208	377078722	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87118	1	20976	2026-10-26	IMPORTACION	\N	HC40	40	HAMU2602953	t	SENASA	f	t	HLCUGY5067255208	377078722	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87119	1	20977	2026-10-26	IMPORTACION	\N	HC40	40	HAMU2793443	t	SENASA	f	t	HLCUGY5067259301	377078377	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87120	1	20978	2026-10-26	IMPORTACION	\N	HC40	40	FANU6568139	t	SENASA	f	t	HLCUGY5067259301	377078377	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87121	1	20979	2026-10-26	IMPORTACION	\N	HC40	40	SEKU6732635	t	SENASA	f	t	HLCUGY5067259301	377078377	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87122	1	20980	2026-10-26	IMPORTACION	\N	HC40	40	HAMU3296014	t	SENASA	f	t	HLCUGY5067259301	377078377	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87123	1	20981	2026-10-26	IMPORTACION	\N	HC40	40	HAMU4778788	t	SENASA	f	t	HLCUGY5067255231	377078373	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87124	1	20982	2026-10-26	IMPORTACION	\N	HC40	40	HAMU4575414	t	SENASA	f	t	HLCUGY5067255231	377078373	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87125	1	20983	2026-10-26	IMPORTACION	\N	HC40	40	HAMU1230804	t	SENASA	f	t	HLCUGY5067255231	377078373	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87126	1	20984	2026-10-26	IMPORTACION	\N	HC40	40	HAMU5041882	t	SENASA	f	t	HLCUGY5067255231	377078373	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87127	1	20985	2026-10-26	IMPORTACION	\N	HC40	40	UETU5787570	t	SENASA	f	t	HLCUGY5067255252	377078370	COMERCIALIZADORA LOS ANDES S.A.C.	f	t	f	f	t	\N	\N
87128	1	20986	2026-10-26	IMPORTACION	\N	HC40	40	FANU3360326	t	SENASA	f	t	HLCUGY5067255252	377078370	COMERCIALIZADORA LOS ANDES S.A.C.	f	t	f	f	t	\N	\N
87129	1	20987	2026-10-26	IMPORTACION	\N	HC40	40	FANU3018334	t	SENASA	f	t	HLCUGY5067255252	377078370	COMERCIALIZADORA LOS ANDES S.A.C.	f	t	f	f	t	\N	\N
87130	1	20988	2026-10-26	IMPORTACION	\N	HC40	40	FANU3502821	t	SENASA	f	t	HLCUGY5067255252	377078370	COMERCIALIZADORA LOS ANDES S.A.C.	f	t	f	f	t	\N	\N
87131	1	20989	2026-10-26	IMPORTACION	\N	HC40	40	HAMU2155201	t	SENASA	f	t	HLCUGY5067255297	377078375	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87132	1	20990	2026-10-26	IMPORTACION	\N	HC40	40	HAMU2233372	t	SENASA	f	t	HLCUGY5067255297	377078375	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87133	1	20991	2026-10-26	IMPORTACION	\N	HC40	40	HAMU2910832	t	SENASA	f	t	HLCUGY5067255297	377078375	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87134	1	20992	2026-10-26	IMPORTACION	\N	HC40	40	TCNU4239072	t	SENASA	f	t	HLCUGY5067255297	377078375	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87171	1	21030	2026-10-27	IMPORTACION	\N	HC40	40	MSNU6772953	t	TRASEGADO	f	f	LZSK070672739	377078335	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87172	1	21031	2026-10-27	IMPORTACION	\N	HC40	40	FFAU1762169	t	TRASEGADO	f	f	LZSK070672739	377078335	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87173	1	21032	2026-10-27	IMPORTACION	\N	HC40	40	MSDU5125952	t	TRASEGADO	f	f	LZSK070672739	377078335	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87174	1	21033	2026-10-27	IMPORTACION	\N	HC40	40	TGBU7725674	t	TRASEGADO	f	f	LZSK070672739	377078335	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87175	1	21034	2026-10-27	IMPORTACION	\N	HC40	40	CAAU4575363	t	TRASEGADO	f	f	LZSK070672739	377078335	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87176	1	21035	2026-10-27	IMPORTACION	\N	HC40	40	MSDU7974774	t	TRASEGADO	f	f	LZSK070672739	377078335	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87177	1	21036	2026-10-27	IMPORTACION	\N	HC40	40	CSGU7697243	t	AFORO FISICO	t	f	MDE7755537	377078334	INVERSIONES NUEVO HORIZONTE S.A.C.	t	f	f	f	t	\N	\N
87182	1	21041	2026-10-27	IMPORTACION	\N	ST20	20	HLXU6397807	t	SENASA	f	t	SMX06C72804	377078307	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87183	1	21042	2026-10-27	IMPORTACION	\N	ST20	20	HLXU1250095	t	SENASA	f	t	SMX06C37367	377078303	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87184	1	21043	2026-10-27	IMPORTACION	\N	ST20	20	TGBU2623392	t	SENASA	f	t	SMX06C37367	377078303	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87185	1	21044	2026-10-27	IMPORTACION	\N	ST20	20	FANU1339130	t	SENASA	f	t	SMX06C37342	377078300	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87186	1	21045	2026-10-27	IMPORTACION	\N	ST20	20	HLBU3447912	t	SENASA	f	t	SMX06C37342	377078300	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87187	1	21046	2026-10-27	IMPORTACION	\N	ST20	20	CAAU2113108	t	SENASA	f	t	SMX06C37363	377078305	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87188	1	21047	2026-10-27	IMPORTACION	\N	ST20	20	HLBU2342291	t	SENASA	f	t	SMX06C37363	377078305	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87202	1	21061	2026-10-27	IMPORTACION	\N	HC40	40	MSBU7000556	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87203	1	21062	2026-10-27	IMPORTACION	\N	HC40	40	MSDU8490060	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87204	1	21063	2026-10-27	IMPORTACION	\N	HC40	40	MSDU8651797	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87205	1	21064	2026-10-27	IMPORTACION	\N	HC40	40	MSDU3705885	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87206	1	21065	2026-10-27	IMPORTACION	\N	HC40	40	MSMU0209152	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87207	1	21066	2026-10-27	IMPORTACION	\N	HC40	40	TEMU8751554	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87208	1	21067	2026-10-27	IMPORTACION	\N	HC40	40	TLLU8548445	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87209	1	21068	2026-10-27	IMPORTACION	\N	HC40	40	UETU6880224	t	RECONOCIMIENTO FISICO	f	f	ZSSZX06780384	377078306	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87274	1	21134	2026-10-28	IMPORTACION	\N	HC40	40	MRSU8201538	t	SENASA	f	t	06ST37773562	377078356	COMERCIALIZADORA EL ROBLE S.A.C.	t	t	f	f	f	\N	\N
87277	1	21137	2026-10-28	IMPORTACION	\N	ST40	40	HLBU1782552	t	ROTULADO	f	f	HLCUSZX0671EWWN3	377078351	NEGOCIACIONES PUERTO NUEVO S.A.C.	f	f	f	f	t	\N	\N
87285	1	21145	2026-10-28	IMPORTACION	\N	ST20	20	CAIU3875219	t	SENASA	f	t	SMX06C37360	377078393	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87286	1	21146	2026-10-28	IMPORTACION	\N	ST20	20	HLBU4012750	t	SENASA	f	t	SMX06C37360	377078393	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87287	1	21147	2026-10-28	IMPORTACION	\N	HC40	40	MRSU0174436	t	TRASEGADO	f	f	MAEU016074957	377078390	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87306	1	21166	2026-10-28	IMPORTACION	\N	ST20	20	DFSU1548939	t	SENASA	f	t	COSU6964130597	377078396	NEGOCIACIONES LOS JARDINES S.A.C.	t	f	f	f	t	\N	\N
87324	1	21184	2026-10-29	IMPORTACION	\N	HC40	40	HASU4189331	t	TRASEGADO	f	f	MAEU016074957	377078367	INVERSIONES MONTE VERDE S.A.C.	f	f	f	f	f	\N	\N
87346	1	21206	2026-10-30	IMPORTACION	\N	ST20	20	TIIU5678741	t	SENASA	f	t	CAN3707346	377078319	CORPORACION EL CONDOR S.A.C.	t	t	f	f	t	\N	\N
87348	1	21208	2026-10-30	IMPORTACION	\N	HC40	40	CMAU6152242	t	SENASA	f	t	QGD5597470	377078361	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
87350	1	21210	2026-10-30	IMPORTACION	\N	HC40	40	MRKU6128245	t	TRASEGADO	f	f	MAEU016074957	377078368	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87351	1	21211	2026-10-30	IMPORTACION	\N	HC40	40	TCLU5035271	t	AFORO FISICO	t	f	JHNB0673462	377078362	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
87352	1	21212	2026-10-30	IMPORTACION	\N	HC40	40	TCLU3130881	t	AFORO FISICO	t	f	JHNB0673462	377078362	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
87361	1	21220	2026-10-31	IMPORTACION	\N	HC40	40	MSMU7822063	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87362	1	21221	2026-10-31	IMPORTACION	\N	HC40	40	TCNU1237559	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87363	1	21222	2026-10-31	IMPORTACION	\N	HC40	40	MSMU4812781	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87364	1	21223	2026-10-31	IMPORTACION	\N	HC40	40	MSMU5542762	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87365	1	21224	2026-10-31	IMPORTACION	\N	HC40	40	FFAU3925141	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87366	1	21225	2026-10-31	IMPORTACION	\N	HC40	40	TCNU1150870	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87367	1	21226	2026-10-31	IMPORTACION	\N	HC40	40	MSDU5653728	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87368	1	21227	2026-10-31	IMPORTACION	\N	HC40	40	MSNU9004898	t	TRASEGADO	f	f	ZSSZX06780535	377078318	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
87371	1	21230	2026-11-02	EXPORTACION	AGENCIA DE ADUANAS DELTA S.A.C.	HC40	40	ONEU7608508	t	SENASA	f	t	ONEYNB6BDGH26877	377078326	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
87400	1	21257	2026-11-02	IMPORTACION	AGENCIA DE ADUANAS BETA S.A.C.	HC40	40	MRSU7522169	t	TRASEGADO	f	f	MAEU016074957	377078381	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87401	1	21258	2026-11-02	IMPORTACION	AGENCIA DE ADUANAS BETA S.A.C.	HC40	40	MRKU6128245	t	TRASEGADO	f	f	MAEU016074957	377078381	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87422	1	21279	2026-11-02	IMPORTACION	\N	HC40	40	CSGU6025964	t	TRASEGADO	f	f	COSU6965291517	377078380	COMERCIALIZADORA ORIENTE S.A.C.	t	t	f	f	f	\N	\N
87479	1	21339	2026-11-04	IMPORTACION	\N	ST20	20	HMMU2908825	t	SENASA	f	t	HDMUSHAZG4M61677	377078072	NEGOCIACIONES LOS JARDINES S.A.C.	t	f	f	f	t	\N	\N
87481	1	21341	2026-11-04	IMPORTACION	\N	ST20	20	TLLU2708572	t	AFORO FISICO	t	f	MDE7755974	377078037	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
87483	1	21343	2026-11-04	IMPORTACION	\N	HC40	40	MRSU3261344	t	TRASEGADO	f	f	MAEU014117279	377078030	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87484	1	21344	2026-11-04	IMPORTACION	\N	HC40	40	MRSU5326655	t	TRASEGADO	f	f	MAEU014117279	377078030	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87546	1	21406	2026-11-04	IMPORTACION	\N	HC40	40	TCKU4564967	t	AFORO FISICO	t	f	NPECLL706205	377078031	INDUSTRIAS COSTA AZUL S.A.C.	t	t	f	f	f	\N	\N
87593	1	21455	2026-11-05	IMPORTACION	\N	HC40	40	MRSU3261344	t	TRASEGADO	f	f	MAEU014117279	377078001	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87594	1	21456	2026-11-05	IMPORTACION	\N	HC40	40	MRSU5326655	t	TRASEGADO	f	f	MAEU014117279	377078001	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87642	1	21504	2026-11-06	IMPORTACION	\N	RH40	40	SZLU9082532	t	AFORO FISICO	t	f	WLC67203313	377078051	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
87643	1	21505	2026-11-06	IMPORTACION	\N	RH40	40	GESU9195607	t	AFORO FISICO	t	f	WLC67203313	377078051	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
87659	1	21521	2026-11-06	IMPORTACION	\N	HC40	40	MRSU4824231	t	TRASEGADO	f	f	MAEU014117279	377078093	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87660	1	21522	2026-11-06	IMPORTACION	\N	HC40	40	TLLU5974750	t	TRASEGADO	f	f	MAEU014117279	377078093	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87692	1	21554	2026-11-09	IMPORTACION	\N	ST40	40	MSNU5190747	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87693	1	21555	2026-11-09	IMPORTACION	\N	HC40	40	MSNU5017686	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87694	1	21556	2026-11-09	IMPORTACION	\N	HC40	40	MSDU5021480	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87695	1	21557	2026-11-09	IMPORTACION	\N	HC40	40	MSBU5149664	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87696	1	21558	2026-11-09	IMPORTACION	\N	HC40	40	MSNU8422358	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87697	1	21559	2026-11-09	IMPORTACION	\N	ST40	40	MSNU5011693	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87698	1	21560	2026-11-09	IMPORTACION	\N	HC40	40	MSNU3092192	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87699	1	21561	2026-11-09	IMPORTACION	\N	ST40	40	MSBU7532163	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87700	1	21562	2026-11-09	IMPORTACION	\N	HC40	40	TRHU5038923	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87701	1	21563	2026-11-09	IMPORTACION	\N	ST40	40	MSMU5748732	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87702	1	21564	2026-11-09	IMPORTACION	\N	HC40	40	FDCU6092010	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87703	1	21565	2026-11-09	IMPORTACION	\N	ST40	40	MSNU6516247	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87704	1	21566	2026-11-09	IMPORTACION	\N	HC40	40	MSMU5492147	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87705	1	21567	2026-11-09	IMPORTACION	\N	ST40	40	MSBU5109300	t	TRASEGADO	f	f	LZSK070672912	377078092	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87706	1	21568	2026-11-09	IMPORTACION	\N	ST40	40	MSDU8718313	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87707	1	21569	2026-11-09	IMPORTACION	\N	HC40	40	MSNU8641850	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87708	1	21570	2026-11-09	IMPORTACION	\N	HC40	40	GAOU7499649	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87709	1	21571	2026-11-09	IMPORTACION	\N	ST40	40	MEDU7292421	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87710	1	21572	2026-11-09	IMPORTACION	\N	HC40	40	MSNU7255430	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87711	1	21573	2026-11-09	IMPORTACION	\N	ST40	40	FFAU2790695	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87712	1	21574	2026-11-09	IMPORTACION	\N	HC40	40	MSNU5305928	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87713	1	21575	2026-11-09	IMPORTACION	\N	HC40	40	MEDU7059702	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87714	1	21576	2026-11-09	IMPORTACION	\N	HC40	40	FFAU2511358	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87715	1	21577	2026-11-09	IMPORTACION	\N	ST40	40	MSMU5491618	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87716	1	21578	2026-11-09	IMPORTACION	\N	HC40	40	MSNU9903656	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87717	1	21579	2026-11-09	IMPORTACION	\N	ST40	40	CXDU2152940	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87718	1	21580	2026-11-09	IMPORTACION	\N	HC40	40	MSDU5492958	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87719	1	21581	2026-11-09	IMPORTACION	\N	ST40	40	MSDU5426236	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87720	1	21582	2026-11-09	IMPORTACION	\N	HC40	40	MSMU7031442	t	AFORO FISICO	t	f	NBJH06727080	377078047	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87728	1	21589	2026-11-09	IMPORTACION	\N	HC40	40	TLLU5974750	t	TRASEGADO	f	f	MAEU014117279	377078044	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87729	1	21590	2026-11-09	IMPORTACION	\N	HC40	40	SEKU6579721	t	TRASEGADO	f	f	MAEU014117279	377078044	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87744	1	21764	2026-11-11	IMPORTACION	\N	HC40	40	BMOU3113018	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87745	1	21605	2026-11-10	IMPORTACION	\N	HC40	40	FFAU7217726	t	AFORO FISICO	t	f	MDE7755551	377078067	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
87746	1	21606	2026-11-10	IMPORTACION	\N	HC40	40	OOCU7545512	t	AFORO FISICO	t	f	MDE7755551	377078067	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
87752	1	21612	2026-11-10	IMPORTACION	\N	HC40	40	FANU3727957	t	SENASA	f	t	HLCUGY5067255285	377078065	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87753	1	21613	2026-11-10	IMPORTACION	\N	HC40	40	FFAU8452720	t	SENASA	f	t	HLCUGY5067255285	377078065	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87754	1	21614	2026-11-10	IMPORTACION	\N	HC40	40	HAMU0867357	t	SENASA	f	t	HLCUGY5067255285	377078065	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87755	1	21615	2026-11-10	IMPORTACION	\N	HC40	40	CAJU5872655	t	SENASA	f	t	HLCUGY5067255285	377078065	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87756	1	21616	2026-11-10	IMPORTACION	\N	HC40	40	TCNU3760661	t	SENASA	f	t	HLCUGY5063737277	377078069	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87757	1	21617	2026-11-10	IMPORTACION	\N	HC40	40	FFAU8424651	t	SENASA	f	t	HLCUGY5063737277	377078069	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87758	1	21618	2026-11-10	IMPORTACION	\N	HC40	40	UETU6313072	t	SENASA	f	t	HLCUGY5063778434	377078064	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87759	1	21619	2026-11-10	IMPORTACION	\N	HC40	40	HAMU4709154	t	SENASA	f	t	HLCUGY5063778434	377078064	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87760	1	21620	2026-11-10	IMPORTACION	\N	HC40	40	HAMU1830060	t	SENASA	f	t	HLCUGY5063778434	377078064	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87761	1	21621	2026-11-10	IMPORTACION	\N	HC40	40	FANU7079045	t	SENASA	f	t	HLCUGY5063778434	377078064	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87762	1	21622	2026-11-10	IMPORTACION	\N	HC40	40	GCXU8964217	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87763	1	21623	2026-11-10	IMPORTACION	\N	HC40	40	HAMU4034852	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87764	1	21624	2026-11-10	IMPORTACION	\N	HC40	40	FFAU8783604	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87765	1	21625	2026-11-10	IMPORTACION	\N	HC40	40	FANU3806399	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87766	1	21626	2026-11-10	IMPORTACION	\N	HC40	40	TCNU1017786	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87767	1	21627	2026-11-10	IMPORTACION	\N	HC40	40	CAAU6920237	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87768	1	21628	2026-11-10	IMPORTACION	\N	HC40	40	FFAU8428240	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87769	1	21629	2026-11-10	IMPORTACION	\N	HC40	40	FANU1062934	t	SENASA	f	t	HLCUGY5063778442	377078066	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
87799	1	21659	2026-11-10	IMPORTACION	\N	RH40	40	TEMU9687819	t	AFORO FISICO	t	f	SZSD06723326	377078013	INVERSIONES NUEVO HORIZONTE S.A.C.	t	f	f	f	t	\N	\N
87802	1	21662	2026-11-10	IMPORTACION	\N	HC40	40	TEMU9466700	t	SENASA	f	t	YGG7367550	377078019	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
87803	1	21663	2026-11-10	IMPORTACION	\N	HC40	40	TCLU8417350	t	SENASA	f	t	NGP9398000	377078014	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
87815	1	21675	2026-11-10	IMPORTACION	\N	HC40	40	SEKU6579721	t	TRASEGADO	f	f	MAEU014117279	377078012	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
87822	1	21765	2026-11-11	IMPORTACION	\N	HC40	40	CAIU7240155	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87826	1	21685	2026-11-10	IMPORTACION	\N	ST40	40	MSDU8718313	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87827	1	21686	2026-11-10	IMPORTACION	\N	HC40	40	MSNU8641850	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87828	1	21687	2026-11-10	IMPORTACION	\N	HC40	40	GAOU7499649	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87829	1	21688	2026-11-10	IMPORTACION	\N	ST40	40	MEDU7292421	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87830	1	21689	2026-11-10	IMPORTACION	\N	HC40	40	MSNU7255430	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87831	1	21690	2026-11-10	IMPORTACION	\N	ST40	40	FFAU2790695	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87832	1	21691	2026-11-10	IMPORTACION	\N	HC40	40	MSNU5305928	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87833	1	21692	2026-11-10	IMPORTACION	\N	HC40	40	MEDU7059702	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87834	1	21693	2026-11-10	IMPORTACION	\N	HC40	40	FFAU2511358	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87835	1	21694	2026-11-10	IMPORTACION	\N	ST40	40	MSMU5491618	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87836	1	21695	2026-11-10	IMPORTACION	\N	HC40	40	MSNU9903656	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87837	1	21696	2026-11-10	IMPORTACION	\N	ST40	40	CXDU2152940	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87838	1	21697	2026-11-10	IMPORTACION	\N	HC40	40	MSDU5492958	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87839	1	21698	2026-11-10	IMPORTACION	\N	ST40	40	MSDU5426236	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87840	1	21699	2026-11-10	IMPORTACION	\N	HC40	40	MSMU7031442	t	AFORO FISICO	t	f	NBJH06727080	377078085	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87846	1	21705	2026-11-11	IMPORTACION	\N	HC40	40	SEKU6466108	t	SENASA	f	t	06ST37773511	377078081	COMERCIALIZADORA EL ROBLE S.A.C.	t	t	f	f	f	\N	\N
87885	1	21744	2026-11-11	IMPORTACION	\N	HC40	40	MRSU9279377	t	SENASA	f	t	MAEU103179014	377078026	GRUPO EL MIRADOR S.A.C.	t	f	f	f	t	\N	\N
87905	1	21766	2026-11-11	IMPORTACION	\N	HC40	40	CXDU0180958	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87906	1	21767	2026-11-11	IMPORTACION	\N	HC40	40	DFSU7744883	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87907	1	21768	2026-11-11	IMPORTACION	\N	HC40	40	FCIU9454581	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87908	1	21769	2026-11-11	IMPORTACION	\N	HC40	40	FFAU2277574	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87909	1	21770	2026-11-11	IMPORTACION	\N	HC40	40	MEDU5286820	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87910	1	21771	2026-11-11	IMPORTACION	\N	HC40	40	MSDU8607557	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87911	1	21772	2026-11-11	IMPORTACION	\N	HC40	40	MSMU6590019	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87912	1	21773	2026-11-11	IMPORTACION	\N	HC40	40	MSMU7896636	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87913	1	21774	2026-11-11	IMPORTACION	\N	HC40	40	MSNU7791500	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87914	1	21775	2026-11-11	IMPORTACION	\N	HC40	40	MSNU8147889	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87915	1	21776	2026-11-11	IMPORTACION	\N	HC40	40	MSNU9197288	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87916	1	21777	2026-11-11	IMPORTACION	\N	HC40	40	TLLU8739230	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87917	1	21778	2026-11-11	IMPORTACION	\N	HC40	40	UETU7203254	t	AFORO FISICO	t	f	NBJH06727491	377078573	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	t	\N	\N
87996	1	21857	2026-11-13	IMPORTACION	\N	HC40	40	PCIU6883509	t	AFORO FISICO	t	f	SIN673703577	377078500	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
88001	1	21862	2026-11-14	IMPORTACION	\N	HC40	40	MSMU5492147	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88002	1	21863	2026-11-14	IMPORTACION	\N	HC40	40	MSNU8422358	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88003	1	21864	2026-11-14	IMPORTACION	\N	ST40	40	MSNU6516247	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88004	1	21865	2026-11-14	IMPORTACION	\N	HC40	40	MSDU5021480	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88005	1	21866	2026-11-14	IMPORTACION	\N	HC40	40	FDCU6092010	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88007	1	21867	2026-11-14	IMPORTACION	\N	HC40	40	MSBU5149664	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88008	1	21868	2026-11-14	IMPORTACION	\N	ST40	40	MSMU5748732	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88009	1	21869	2026-11-14	IMPORTACION	\N	ST40	40	MSNU5011693	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88010	1	21870	2026-11-14	IMPORTACION	\N	HC40	40	TRHU5038923	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88011	1	21871	2026-11-14	IMPORTACION	\N	HC40	40	MSNU5017686	t	TRASEGADO	f	f	LZSK070672912	377078506	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88015	1	21875	2026-11-16	IMPORTACION	\N	HC40	40	PCIU6883509	t	AFORO FISICO	t	f	SIN673703577	377078553	INVERSIONES NUEVO HORIZONTE S.A.C.	t	f	f	f	t	\N	\N
88020	1	21880	2026-11-17	IMPORTACION	\N	RH40	40	HMMU5414554	t	AFORO FISICO	t	f	NGB7332677	377078591	INVERSIONES NUEVO HORIZONTE S.A.C.	t	f	f	f	t	\N	\N
88021	1	21881	2026-11-17	IMPORTACION	\N	HC40	40	MSNU5087560	t	TRASEGADO	f	f	WLC67234354	377078598	IMPORTADORA BELLAVISTA S.A.C.	t	f	f	f	f	\N	\N
88039	1	21901	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MEDU7581039	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88040	1	21902	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MEDU8998726	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88041	1	21903	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	ST40	40	MSBU4013312	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88042	1	21904	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	ST40	40	MSDU4688761	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88043	1	21905	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MSNU5795620	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88044	1	21906	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	TXGU8904337	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88045	1	21907	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MSMU5830455	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88046	1	21908	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	TRHU7300483	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88047	1	21909	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	ST40	40	MSBU4076584	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88048	1	21910	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MSDU6938793	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88049	1	21911	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MSBU8619925	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88050	1	21912	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MEDU7914295	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88051	1	21913	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MSDU5045224	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88052	1	21914	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	UETU6128557	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88053	1	21915	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	ST40	40	MSCU4479876	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88054	1	21916	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	ST40	40	MSDU4023200	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88055	1	21917	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MSDU7770322	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88056	1	21918	2026-11-17	IMPORTACION	AGENCIA DE ADUANAS ZETA 2 S.A.C.	HC40	40	MEDU4441537	t	SENASA	f	t	MEDUAFU33677	377078563	TEXTILES LA ESPERANZA S.A.	t	t	f	f	t	\N	\N
88078	1	21940	2026-11-17	IMPORTACION	\N	ST20	20	WHSU0134541	t	SENASA	f	t	SBOG77760713	377078501	EXPORTADORA SANTA FE S.A.C.	t	f	f	f	t	\N	\N
88083	1	21945	2026-11-17	IMPORTACION	\N	ST40	40	CXDU2152940	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88084	1	21946	2026-11-17	IMPORTACION	\N	ST40	40	MSDU5426236	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88085	1	21947	2026-11-17	IMPORTACION	\N	HC40	40	MEDU7059702	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88086	1	21948	2026-11-17	IMPORTACION	\N	HC40	40	MSNU5305928	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88087	1	21949	2026-11-17	IMPORTACION	\N	HC40	40	MSNU8641850	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88088	1	21950	2026-11-17	IMPORTACION	\N	ST40	40	MEDU7292421	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88089	1	21951	2026-11-17	IMPORTACION	\N	HC40	40	MSNU9903656	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88090	1	21952	2026-11-17	IMPORTACION	\N	HC40	40	GAOU7499649	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88091	1	21953	2026-11-17	IMPORTACION	\N	ST40	40	MSMU5491618	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88092	1	21954	2026-11-17	IMPORTACION	\N	HC40	40	MSNU7255430	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88093	1	21955	2026-11-17	IMPORTACION	\N	ST40	40	MSDU8718313	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88094	1	21956	2026-11-17	IMPORTACION	\N	HC40	40	MSMU7031442	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88095	1	21957	2026-11-17	IMPORTACION	\N	HC40	40	MSDU5492958	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88096	1	21958	2026-11-17	IMPORTACION	\N	HC40	40	FFAU2511358	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88097	1	21959	2026-11-17	IMPORTACION	\N	ST40	40	FFAU2790695	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88149	1	22012	2026-11-18	IMPORTACION	\N	ST20	20	NYKU9803152	t	SENASA	f	t	CBDOH0676725	377078515	GRUPO EL MIRADOR S.A.C.	t	f	f	f	t	\N	\N
88256	1	22119	2026-11-19	IMPORTACION	\N	HC40	40	CMAU7110920	t	SENASA	f	t	CTLME0670012	377078584	EXPORTADORA LA VICTORIA S.A.C.	t	f	f	f	t	\N	\N
88258	1	22121	2026-11-19	IMPORTACION	\N	HC40	40	TCNU2624399	t	AFORO FISICO	t	f	CHN5284925	377078586	INVERSIONES NUEVO HORIZONTE S.A.C.	t	f	f	f	t	\N	\N
88259	1	22122	2026-11-19	IMPORTACION	\N	HC40	40	TIIU4338114	t	AFORO FISICO	t	f	CHN5284925	377078586	INVERSIONES NUEVO HORIZONTE S.A.C.	t	f	f	f	t	\N	\N
88262	1	22125	2026-11-19	IMPORTACION	\N	RH40	40	HMMU5414554	t	AFORO FISICO	t	f	NGB7332677	377078527	INVERSIONES NUEVO HORIZONTE S.A.C.	t	f	f	f	t	\N	\N
88283	1	22146	2026-11-19	EXPORTACION	\N	HC40	40	GCXU1929277	t	SENASA	f	t	30997261	077303095	GRUPO LOS JARDINES S.A.C.	t	f	f	f	t	\N	\N
88304	1	22167	2026-11-20	IMPORTACION	\N	HC40	40	MRKU2559291	t	SENASA	f	t	06ST37773869	377078525	COMERCIALIZADORA EL ROBLE S.A.C.	t	t	f	f	f	\N	\N
88307	1	22170	2026-11-20	IMPORTACION	\N	HC40	40	HAMU4218567	t	SENASA	f	t	HLCUGY5063734527	377078529	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
88308	1	22171	2026-11-20	IMPORTACION	\N	HC40	40	FANU3550429	t	SENASA	f	t	HLCUGY5063734527	377078529	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
88309	1	22172	2026-11-20	IMPORTACION	\N	HC40	40	HAMU3940723	t	SENASA	f	t	HLCUGY5063734527	377078529	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
88310	1	22173	2026-11-20	IMPORTACION	\N	HC40	40	HAMU3332410	t	SENASA	f	t	HLCUGY5063734527	377078529	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
88314	1	22177	2026-11-20	IMPORTACION	\N	ST20	20	TRHU0544174	t	SENASA	f	t	SMX06C72619	377078521	COMERCIALIZADORA LOS ANDES S.A.C.	t	t	f	f	t	\N	\N
88346	1	22209	2026-11-20	IMPORTACION	\N	HC40	40	HAMU1759254	t	SENASA	f	t	BUE063370	377078974	INDUSTRIAS DEL SUR S.A.C.	t	f	f	f	t	\N	\N
88355	1	22218	2026-11-21	IMPORTACION	\N	HC40	40	MSNU5017686	t	TRASEGADO	f	f	LZSK070672912	377078903	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88357	1	22220	2026-11-21	IMPORTACION	\N	ST40	40	CXDU2152940	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88358	1	22221	2026-11-21	IMPORTACION	\N	ST40	40	MSDU5426236	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88359	1	22222	2026-11-21	IMPORTACION	\N	HC40	40	MEDU7059702	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88360	1	22223	2026-11-21	IMPORTACION	\N	HC40	40	MSNU5305928	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88361	1	22224	2026-11-21	IMPORTACION	\N	HC40	40	MSNU8641850	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88362	1	22225	2026-11-21	IMPORTACION	\N	ST40	40	MEDU7292421	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88363	1	22226	2026-11-21	IMPORTACION	\N	HC40	40	MSNU9903656	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88364	1	22227	2026-11-21	IMPORTACION	\N	HC40	40	GAOU7499649	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88365	1	22228	2026-11-21	IMPORTACION	\N	ST40	40	MSMU5491618	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88366	1	22229	2026-11-21	IMPORTACION	\N	HC40	40	MSNU7255430	t	TRASEGADO	f	f	NBJH06727080	377078508	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88396	1	22259	2026-11-23	IMPORTACION	\N	HC40	40	TGBU5992711	t	AFORO FISICO	t	f	CHN9794240	377078933	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
88427	1	22290	2026-11-24	IMPORTACION	\N	HC40	40	NYKU4340501	t	SENASA	f	t	ONEYSZPGQ6301677	377078956	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
88428	1	22291	2026-11-24	IMPORTACION	\N	HC40	40	MRSU9819069	t	TRASEGADO	f	f	MAEU014674992	377078951	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88429	1	22292	2026-11-24	IMPORTACION	\N	HC40	40	TRHU4765506	t	TRASEGADO	f	f	MAEU014674992	377078951	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88430	1	22293	2026-11-24	IMPORTACION	\N	RH40	40	FBIU5311683	t	SENASA	f	t	COSU6961902407	377078958	EXPORTADORA BELLAVISTA S.A.C.	t	t	f	f	t	\N	\N
88431	1	22294	2026-11-24	IMPORTACION	\N	RH40	40	OERU4320341	t	SENASA	f	t	COSU6961902407	377078958	EXPORTADORA BELLAVISTA S.A.C.	t	t	f	f	t	\N	\N
88463	1	22326	2026-11-24	IMPORTACION	\N	HC40	40	UETU1090839	t	SENASA	f	t	MEDUWO128887	377078993	GRUPO EL MIRADOR S.A.C.	t	f	f	f	t	\N	\N
88509	1	22373	2026-11-25	IMPORTACION	\N	HC40	40	TRHU5779211	t	AFORO FISICO	t	f	SZSD06720356A	377078991	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	f	t	\N	\N
88512	1	22376	2026-11-25	IMPORTACION	\N	HC40	40	TCKU6874874	t	TRASEGADO	f	f	MAEU014674992	377078992	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88513	1	22377	2026-11-25	IMPORTACION	\N	HC40	40	MRKU3206771	t	TRASEGADO	f	f	MAEU014674992	377078992	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88547	1	22410	2026-11-25	IMPORTACION	\N	HC40	40	CXDU0180958	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88548	1	22411	2026-11-25	IMPORTACION	\N	HC40	40	MSNU9197288	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88549	1	22412	2026-11-25	IMPORTACION	\N	HC40	40	FCIU9454581	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88550	1	22413	2026-11-25	IMPORTACION	\N	HC40	40	TLLU8739230	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88551	1	22414	2026-11-25	IMPORTACION	\N	HC40	40	UETU7203254	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88552	1	22415	2026-11-25	IMPORTACION	\N	HC40	40	CAIU7240155	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88553	1	22416	2026-11-25	IMPORTACION	\N	HC40	40	MSMU7896636	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88554	1	22417	2026-11-25	IMPORTACION	\N	HC40	40	MEDU5286820	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88555	1	22418	2026-11-25	IMPORTACION	\N	HC40	40	DFSU7744883	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88556	1	22419	2026-11-25	IMPORTACION	\N	HC40	40	MSNU7791500	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88557	1	22420	2026-11-25	IMPORTACION	\N	HC40	40	MSMU6590019	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88558	1	22421	2026-11-25	IMPORTACION	\N	HC40	40	BMOU3113018	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88559	1	22422	2026-11-25	IMPORTACION	\N	HC40	40	MSNU8147889	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88560	1	22423	2026-11-25	IMPORTACION	\N	HC40	40	MSDU8607557	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88561	1	22424	2026-11-25	IMPORTACION	\N	HC40	40	FFAU2277574	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88577	1	22440	2026-11-26	IMPORTACION	\N	HC40	40	MRSU4639022	t	TRASEGADO	f	f	MAEU012580302	377078919	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88579	1	22442	2026-11-26	IMPORTACION	\N	HC40	40	HASU4345630	t	TRASEGADO	f	f	MAEU014674992	377078911	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88585	1	22448	2026-11-26	IMPORTACION	\N	HC40	40	UETU5695875	t	SENASA	f	t	06ST37770327	377078983	COMERCIALIZADORA EL ROBLE S.A.C.	t	t	f	f	f	\N	\N
88586	1	22449	2026-11-26	IMPORTACION	\N	ST40	40	MRKU0888024	t	SENASA	f	t	06ST37773143	377078980	COMERCIALIZADORA EL ROBLE S.A.C.	t	t	f	f	f	\N	\N
88605	1	22468	2026-11-26	IMPORTACION	\N	HC40	40	CXDU0180958	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88606	1	22469	2026-11-26	IMPORTACION	\N	HC40	40	MSNU9197288	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88607	1	22470	2026-11-26	IMPORTACION	\N	HC40	40	FCIU9454581	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88608	1	22471	2026-11-26	IMPORTACION	\N	HC40	40	TLLU8739230	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88609	1	22472	2026-11-26	IMPORTACION	\N	HC40	40	UETU7203254	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88610	1	22473	2026-11-26	IMPORTACION	\N	HC40	40	CAIU7240155	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88611	1	22474	2026-11-26	IMPORTACION	\N	HC40	40	MSMU7896636	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88612	1	22475	2026-11-26	IMPORTACION	\N	HC40	40	MEDU5286820	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88613	1	22476	2026-11-26	IMPORTACION	\N	HC40	40	DFSU7744883	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88614	1	22477	2026-11-26	IMPORTACION	\N	HC40	40	MSNU7791500	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88620	1	22483	2026-11-27	IMPORTACION	\N	HC40	40	HASU4499105	t	TRASEGADO	f	f	MAEU014888699	377078920	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88621	1	22484	2026-11-27	IMPORTACION	\N	HC40	40	MRKU1063033	t	TRASEGADO	f	f	MAEU014888699	377078920	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88624	1	22487	2026-11-27	IMPORTACION	\N	ST20	20	CSNU2489740	t	SENASA	f	t	CBLCLL0706-388	377078925	EXPORTADORA SANTA FE S.A.C.	t	f	f	f	t	\N	\N
88625	1	22488	2026-11-27	IMPORTACION	\N	ST20	20	CSNU2618488	t	SENASA	f	t	CBLCLL0706-388	377078925	EXPORTADORA SANTA FE S.A.C.	t	f	f	f	t	\N	\N
88634	1	22498	2026-11-27	IMPORTACION	\N	RH40	40	SEGU5732847	t	SENASA	f	t	SHCS06377714	377078921	EXPORTADORA BELLAVISTA S.A.C.	t	t	f	f	t	\N	\N
88669	1	22534	2026-11-27	IMPORTACION	\N	HC40	40	CAIU7240155	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88670	1	22535	2026-11-27	IMPORTACION	\N	HC40	40	MSMU7896636	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88671	1	22536	2026-11-27	IMPORTACION	\N	HC40	40	MEDU5286820	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88672	1	22537	2026-11-27	IMPORTACION	\N	HC40	40	DFSU7744883	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88673	1	22538	2026-11-27	IMPORTACION	\N	HC40	40	MSNU7791500	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88674	1	22539	2026-11-27	IMPORTACION	\N	HC40	40	TLLU8739230	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88675	1	22540	2026-11-27	IMPORTACION	\N	HC40	40	UETU7203254	t	TRASEGADO	f	f	NBJH06727491	377078502	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88677	1	22542	2026-11-28	IMPORTACION	\N	HC40	40	UETU8061257	t	TRASEGADO	f	f	MAEU014888699	377078474	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88678	1	22543	2026-11-28	IMPORTACION	\N	HC40	40	MRSU2273459	t	TRASEGADO	f	f	MAEU014888699	377078474	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88690	1	22556	2026-11-30	IMPORTACION	\N	HC40	40	CMAU9857302	t	AFORO FISICO	t	f	NGP9090382	377078479	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
88694	1	22561	2026-11-30	IMPORTACION	\N	HC40	40	MRKU1063033	t	TRASEGADO	f	f	MAEU014888699	377078431	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88695	1	22562	2026-11-30	IMPORTACION	\N	HC40	40	HASU4499105	t	TRASEGADO	f	f	MAEU014888699	377078431	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88711	1	22578	2026-12-01	IMPORTACION	\N	HC40	40	HASU4499105	t	TRASEGADO	f	f	MAEU014888699	377078406	INVERSIONES MONTE VERDE S.A.C.	f	t	t	f	f	\N	\N
88720	1	22587	2026-12-01	IMPORTACION	\N	HC40	40	FFAU7227724	t	TRASEGADO	f	f	LZSK070672588	377078917	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88721	1	22588	2026-12-01	IMPORTACION	\N	HC40	40	MIEU3374862	t	TRASEGADO	f	f	LZSK070672588	377078917	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88722	1	22589	2026-12-01	IMPORTACION	\N	HC40	40	MIEU3335927	t	TRASEGADO	f	f	LZSK070672588	377078917	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88723	1	22590	2026-12-01	IMPORTACION	\N	HC40	40	MIEU3636047	t	TRASEGADO	f	f	LZSK070672588	377078917	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88724	1	22591	2026-12-01	IMPORTACION	\N	HC40	40	MIEU3357886	t	TRASEGADO	f	f	LZSK070672588	377078917	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88725	1	22592	2026-12-01	IMPORTACION	\N	HC40	40	MRSU3165931	t	TRASEGADO	f	f	LZSK070672588	377078917	IMPORTADORA BELLAVISTA S.A.C.	f	f	f	f	f	\N	\N
88738	1	22605	2026-12-02	IMPORTACION	\N	HC40	40	BSIU8073248	t	AFORO FISICO	t	f	TAOG67985177	377078452	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	t	t	\N	\N
88739	1	22606	2026-12-02	IMPORTACION	\N	HC40	40	GCXU5067988	t	AFORO FISICO	t	f	TAOG67985177	377078452	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	t	t	\N	\N
88740	1	22607	2026-12-02	IMPORTACION	\N	HC40	40	PCIU9199001	t	AFORO FISICO	t	f	TAOG67985177	377078452	INVERSIONES NUEVO HORIZONTE S.A.C.	t	t	f	t	t	\N	\N
88741	1	22608	2026-12-02	IMPORTACION	\N	HC40	40	ONEU1792212	t	SENASA	f	t	ONEYNB6BDGB32977	377078497	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
88742	1	22609	2026-12-02	IMPORTACION	\N	HC40	40	BEAU5302891	t	SENASA	f	t	ONEYNB6BDGJ03577	377078493	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
88745	1	22612	2026-12-02	IMPORTACION	\N	HC40	40	EMCU1591311	t	SENASA	f	t	EGLV390675803190	377078495	EXPORTADORA BELLAVISTA S.A.C.	t	t	f	f	t	\N	\N
88773	1	22640	2026-12-02	IMPORTACION	\N	HC40	40	MOTU0419820	t	SENASA	f	t	ONEYNB6BDGJ35977	377078449	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
88775	1	22642	2026-12-02	IMPORTACION	\N	HC40	40	NYKU5288687	t	SENASA	f	t	ONEYNB6BDGB62277	377078446	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
88788	1	22655	2026-12-03	IMPORTACION	\N	HC40	40	TCLU9158696	t	SENASA	f	t	MEDUAJA79395	377078441	GRUPO EL MIRADOR S.A.C.	t	f	f	f	t	\N	\N
88791	1	22658	2026-12-03	IMPORTACION	\N	ST20	20	SGRU2232505	t	SENASA	f	t	CAN3757921	377078467	CORPORACION EL CONDOR S.A.C.	t	t	f	f	t	\N	\N
88797	1	22664	2026-12-03	IMPORTACION	\N	ST20	20	GCXU2444202	t	SENASA	f	t	CBLCLL0706-320	377078463	INVERSIONES EL CONDOR S.A.C.	t	f	f	f	t	\N	\N
88854	1	22720	2026-12-04	IMPORTACION	\N	HC40	40	CRXU9820101	t	SENASA	f	t	ONEYNB6BDGF86477	377078485	DISTRIBUIDORA BUENAVENTURA S.A.C.	t	f	f	f	t	\N	\N
\.


--
-- Data for Name: programacion; Type: TABLE DATA; Schema: ops; Owner: -
--

COPY ops.programacion (id, importacion_id, fila, cliente_id, semana, agencia, regimen, bl, contenedor, ap_reference, shipment, fecha_retiro, fecha_devolucion, dam, almacen, cita, aforo, linea, depot, observaciones) FROM stdin;
\.


--
-- Data for Name: servicio_adicional; Type: TABLE DATA; Schema: ops; Owner: -
--

COPY ops.servicio_adicional (id, importacion_id, fila, gkey, contenedor, fecha_desde, fecha_hasta, fecha_recepcion, concepto, descripcion, cantidad, tarifa, monto, moneda, monto_usd, proveedor, regimen, bl, bl_master, factura_proveedor, cliente, cliente_facturar, ejecutivo, status_ops, area) FROM stdin;
49569	2	16245	\N	MRSU7749358	\N	\N	2026-11-27	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	MAEU011680151	\N	F770-73496900	NEGOCIACIONES PUERTO NUEVO S.A.C.	NEGOCIACIONES PUERTO NUEVO S.A.C.	Jorge Salas	\N	DT
49601	2	16277	\N	SEKU4407940	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	ONEYNB6BDCS92977	\N	F770-73494252	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49602	2	16278	\N	SEKU4407940	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	1	180	180	USD	180	APM	IMPORTACION	ONEYNB6BDCS92977	\N	F770-73494252	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
42414	2	9090	\N	MEDU6034490	\N	\N	2026-06-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	65	130	USD	130	APM	IMPORTACION	MEDUWW957834	\N	F770-73962635	INDUSTRIAS LA CUMBRE S.A.C.	INDUSTRIAS LA CUMBRE S.A.C.	Luis Paredes	\N	DT
49630	2	16306	\N	TGHU2022855	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	ONEYNB6BDGB61177	\N	F770-73496629	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49631	2	16307	\N	ONEU1048031	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	ONEYNB6BDGD76277	\N	F770-73496629	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49632	2	16308	\N	BEAU5302891	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	1	130	130	USD	130	APM	IMPORTACION	ONEYNB6BDGJ03577	\N	F770-73496629	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
45888	2	12564	\N	HLBU2854929	\N	\N	2026-09-02	CAMBIO DE CONDICION	CAMBIO DE CONDICION (Contenedores Llenos) / Change of Status (Full Containers)	1	45	45	USD	45	DPW	EXPORTACION	55650611	\N	F770-77543246	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
45889	2	12565	\N	HAMU2967817	\N	\N	2026-09-02	CAMBIO DE CONDICION	CAMBIO DE CONDICION (Contenedores Llenos) / Change of Status (Full Containers)	1	45	45	USD	45	DPW	EXPORTACION	55650611	\N	F770-77543246	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
45890	2	12566	\N	FANU4587232	\N	\N	2026-09-02	CAMBIO DE CONDICION	CAMBIO DE CONDICION (Contenedores Llenos) / Change of Status (Full Containers)	1	45	45	USD	45	DPW	EXPORTACION	55650611	\N	F770-77543246	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
45891	2	12567	\N	FANU4587232	\N	\N	2026-09-02	MOVIMIENTOS EXTRAS EN EL PATIO	MOVIMIENTOS EXTRAS EN EL PATIO (Porción Tierra) / Extra Yard Moves in Yard (Landside Portion)	1	52	52	USD	52	DPW	EXPORTACION	55650611	\N	F770-77543246	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
45892	2	12568	\N	HAMU2967817	\N	\N	2026-09-02	MOVIMIENTOS EXTRAS EN EL PATIO	MOVIMIENTOS EXTRAS EN EL PATIO (Porción Tierra) / Extra Yard Moves in Yard (Landside Portion)	1	52	52	USD	52	DPW	EXPORTACION	55650611	\N	F770-77543246	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
45893	2	12569	\N	HLBU2854929	\N	\N	2026-09-02	MOVIMIENTOS EXTRAS EN EL PATIO	MOVIMIENTOS EXTRAS EN EL PATIO (Porción Tierra) / Extra Yard Moves in Yard (Landside Portion)	1	52	52	USD	52	DPW	EXPORTACION	55650611	\N	F770-77543246	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
46153	2	12829	\N	HAMU2967817	\N	\N	2026-09-09	USO DE AREA OPERATIVA	Uso de Área Operativa - Exp. (Embarque Directo)	8	108.9	871.2	PEN	232.32	DPW	EXPORTACION	55650611	\N	F773-73153072	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
46154	2	12830	\N	HAMU2967817	\N	\N	2026-09-09	USO DE AREA OPERATIVA	Uso de Área Operativa - Exp. (Embarque Directo)	4	150	600	PEN	160	DPW	EXPORTACION	55650611	\N	F773-73153072	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
46155	2	12831	\N	FANU4587232	\N	\N	2026-09-09	USO DE AREA OPERATIVA	Uso de Área Operativa - Exp. (Embarque Directo)	8	108.9	871.2	PEN	232.32	DPW	EXPORTACION	55650611	\N	F773-73153072	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
46156	2	12832	\N	FANU4587232	\N	\N	2026-09-09	USO DE AREA OPERATIVA	Uso de Área Operativa - Exp. (Embarque Directo)	4	150	600	PEN	160	DPW	EXPORTACION	55650611	\N	F773-73153072	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
46157	2	12833	\N	HLBU2854929	\N	\N	2026-09-09	USO DE AREA OPERATIVA	Uso de Área Operativa - Exp. (Embarque Directo)	8	108.9	871.2	PEN	232.32	DPW	EXPORTACION	55650611	\N	F773-73153072	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
46158	2	12834	\N	HLBU2854929	\N	\N	2026-09-09	USO DE AREA OPERATIVA	Uso de Área Operativa - Exp. (Embarque Directo)	4	150	600	PEN	160	DPW	EXPORTACION	55650611	\N	F773-73153072	CORPORACION MIRAFLORES S.A.C.	IMPORTADORA NUEVO HORIZONTE S.A.C.	Jorge Salas	INFORMADO	DT
46769	2	13445	\N	EMCU8511051	\N	\N	2026-09-17	CARGA IMO	Movilización para BOE / Mobilization for BOE	1	370	370	USD	370	DPW	IMPORTACION	EGLV392674290062	\N	F773-73151131	IMPORTADORA DEL NORTE S.A.C.	AGENCIA DE ADUANAS EPSILON S.A.C.	Luis Paredes	FACTURADO	DT
46770	2	13446	\N	EMCU8636552	\N	\N	2026-09-17	CARGA IMO	IMO-DG CLASE 2 (Descarga) - 40 Pies / IMO-DG CLASS 2 (Discharge) - 40 Feet	1	370	370	USD	370	DPW	IMPORTACION	EGLV392674290062	\N	F773-73151131	IMPORTADORA DEL NORTE S.A.C.	AGENCIA DE ADUANAS EPSILON S.A.C.	Luis Paredes	FACTURADO	DT
47300	2	13976	\N	EITU1660050	\N	\N	2026-10-12	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	EGLV392674290979	\N	F773-73145311	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
47522	2	14198	\N	TGBU9889147	\N	\N	2026-10-19	CARGA IMO	IMO-DG CLASE 2 (Descarga) - 40 Pies/IMO-DG CLASS 2 (Discharge) - 40 Feet	1	370	370	USD	370	DPW	IMPORTACION	MEX462106	\N	F773-73148118	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	FACTURADO	DT
47523	2	14199	\N	HAMU3953850	\N	\N	2026-10-19	CARGA IMO	IMO-DG CLASE 2 (Descarga) - 40 Pies/IMO-DG CLASS 2 (Discharge) - 40 Feet	1	370	370	USD	370	DPW	IMPORTACION	MEX462626	\N	F773-73148118	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	FACTURADO	DT
47524	2	14200	\N	HAMU3967956	\N	\N	2026-10-19	CARGA IMO	IMO-DG CLASE 2 (Descarga) - 40 Pies/IMO-DG CLASS 2 (Discharge) - 40 Feet	1	370	370	USD	370	DPW	IMPORTACION	MEX462620	\N	F773-73148118	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	FACTURADO	DT
47553	2	14229	\N	HAMU1768739	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUGY5067253519	\N	F770-73408191	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	INFORMADO AL CLIENTE	DT
47554	2	14230	\N	HAMU2233372	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUGY5067255297	\N	F770-73408191	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	\N	DT
47556	2	14232	\N	FANU1697405	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUGY5067253519	\N	F770-73408191	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	INFORMADO AL CLIENTE	DT
47559	2	14235	\N	FANU1813130	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUBO0067272439	\N	F770-73408191	IMPORTADORA SANTA ROSA S.A.	IMPORTADORA SANTA ROSA S.A.	Ana Torres	\N	DT
47560	2	14236	\N	HAMU3120494	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUGY5067255208	\N	F770-73408191	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	\N	DT
47563	2	14239	\N	SEGU6530537	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUGY5067253519	\N	F770-73408191	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	INFORMADO AL CLIENTE	DT
47565	2	14241	\N	TCLU1702139	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUBO0067293696	\N	F770-73408191	IMPORTADORA SANTA ROSA S.A.	IMPORTADORA SANTA ROSA S.A.	Ana Torres	\N	DT
47566	2	14242	\N	FANU6568139	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUGY5067259301	\N	F770-73408191	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	\N	DT
47567	2	14243	\N	FANU3002657	\N	\N	2026-10-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	130	130	USD	130	APM	IMPORTACION	HLCUGY5067259392	\N	F770-73408191	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	\N	DT
48032	2	14708	\N	TCLU3130881	\N	\N	2026-10-28	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	JHNB0673462	\N	F773-73166754	INVERSIONES NUEVO HORIZONTE S.A.C.	INVERSIONES NUEVO HORIZONTE S.A.C.	Ana Torres	\N	DT
48033	2	14709	\N	TCLU5035271	\N	\N	2026-10-28	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	JHNB0673462	\N	F773-73166754	INVERSIONES NUEVO HORIZONTE S.A.C.	INVERSIONES NUEVO HORIZONTE S.A.C.	Ana Torres	\N	DT
48101	2	14777	\N	MAEU6454883	\N	\N	2026-11-01	USO DE AREA OPERATIVA	1.5.1.7 Contenedores con carga sobredimensionada - uso de área Periodo 1	3	40	120	USD	120	APM	IMPORTACION	MAEU016911363	\N	F770-73450118	DISTRIBUIDORA LA ESPERANZA S.A.C.	DISTRIBUIDORA LA ESPERANZA S.A.C.	Ana Torres	\N	DT
48102	2	14778	\N	CAXU1563830	\N	\N	2026-11-01	USO DE AREA OPERATIVA	1.5.1.7 Contenedores con carga sobredimensionada - uso de área Periodo 1	3	40	120	USD	120	APM	IMPORTACION	MAEU016911363	\N	F770-73450118	DISTRIBUIDORA LA ESPERANZA S.A.C.	DISTRIBUIDORA LA ESPERANZA S.A.C.	Ana Torres	\N	DT
48103	2	14779	\N	MAEU6454883	\N	\N	2026-11-01	SUMINISTRO DE EQUIPOS ESPECIALES PARA CARGA SOBREDIMENSIONADA	1.5.1.6 Suministro de equipos especiales para el manipuleo de CTN 40 pies con ca	1	343	343	USD	343	APM	IMPORTACION	MAEU016911363	\N	F770-73455588	DISTRIBUIDORA LA ESPERANZA S.A.C.	DISTRIBUIDORA LA ESPERANZA S.A.C.	Ana Torres	\N	DT
48104	2	14780	\N	CAXU1563830	\N	\N	2026-11-01	SUMINISTRO DE EQUIPOS ESPECIALES PARA CARGA SOBREDIMENSIONADA	1.5.1.6 Suministro de equipos especiales para el manipuleo de CTN 40 pies con ca	1	343	343	USD	343	APM	IMPORTACION	MAEU016911363	\N	F770-73455588	DISTRIBUIDORA LA ESPERANZA S.A.C.	DISTRIBUIDORA LA ESPERANZA S.A.C.	Ana Torres	\N	DT
48178	2	14854	\N	HMMU2908825	\N	\N	2026-11-03	CARGA IMO	IMO-DG CLASE 6.1 (Descarga) / IMO-DG CLASS 6.1 (Discharge)	1	185	185	USD	185	DPW	IMPORTACION	HDMUSHAZG4M61677	\N	F770-77545594	NEGOCIACIONES LOS JARDINES S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	Ana Torres	\N	DT
48302	2	14978	\N	SEGU9114580	\N	\N	2026-11-09	MONITOREO DE REEFERS	\N	1	18	18	USD	18	DPW	IMPORTACION	28518637	\N	F773-73119028	GRUPO LOS PINOS S.A.C.	GRUPO LOS PINOS S.A.C.	Ana Torres	\N	DT
48309	2	14985	\N	SEGU9114580	\N	\N	2026-11-09	ENERGIA	\N	1	60	60	USD	60	DPW	IMPORTACION	28518637	\N	F773-73119028	GRUPO LOS PINOS S.A.C.	GRUPO LOS PINOS S.A.C.	Ana Torres	\N	DT
48349	2	15025	\N	HAMU2626615	\N	\N	2026-11-09	CARGO POR CITA NO UTILIZADA	\N	1	15	15	USD	15	DPW	EXPORTACION	26807638	\N	F773-73119544	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	ASUME DEPOSITO	ASUME DEPOSITO
48361	2	15037	\N	TEMU9687819	\N	\N	2026-11-09	CARGO POR CITA NO UTILIZADA	\N	1	15	15	USD	15	DPW	IMPORTACION	SZSD06723326	\N	F773-73119546	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48367	2	15043	\N	HLBU4155540	\N	\N	2026-11-09	CARGO POR CITA NO UTILIZADA	\N	1	15	15	USD	15	DPW	IMPORTACION	HLCUHAM0672BCRT6	\N	F773-73119546	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48370	2	15046	\N	CMAU7110920	\N	\N	2026-11-09	CARGO POR CITA NO UTILIZADA	\N	1	15	15	USD	15	DPW	IMPORTACION	CTLME0670012	\N	F773-73119546	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48375	2	15051	\N	FFAU7217726	\N	\N	2026-11-09	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	MDE7755551	\N	F773-73110804	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	Ana Torres	\N	DT
48376	2	15052	\N	OOCU7545512	\N	\N	2026-11-09	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	MDE7755551	\N	F773-73110804	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	Ana Torres	\N	DT
48380	2	15056	\N	CMAU7110920	\N	\N	2026-11-09	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	CTLME0670012	\N	F773-73110804	EXPORTADORA LA VICTORIA S.A.C.	INDUSTRIAS SANTA ANITA S.A.C.	Luis Paredes	FACTURADO	DT
48511	2	15187	\N	WHSU8709730	\N	\N	2026-11-10	MOVILIZACION PARA BOE	Movilización para BOE / Mobilization for BOE	1	69.9	69.9	USD	69.9	DPW	EXPORTACION	362GA70948	\N	F770-77545474	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	\N	DT
48706	2	15382	\N	EGSU9705723	\N	\N	2026-11-20	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	NSHEC067269390	\N	F773-73185291	DISTRIBUIDORA LOS OLIVOS S.A.C.	DISTRIBUIDORA LOS OLIVOS S.A.C.	Ana Torres	\N	DT
49007	2	15683	\N	NYKU5885002	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	ONEYBOGG72169977	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
48707	2	15383	\N	TXGU6817444	\N	\N	2026-11-20	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	NSHEC067269390	\N	F773-73185291	DISTRIBUIDORA LOS OLIVOS S.A.C.	DISTRIBUIDORA LOS OLIVOS S.A.C.	Ana Torres	\N	DT
48715	2	15391	\N	FANU6558887	\N	\N	2026-11-23	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	HLCURTM063732449	\N	F773-73184633	CORPORACION CRUZ DEL SUR S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	Ana Torres	\N	DT
48735	2	15411	\N	MSMU7096844	\N	\N	2026-11-23	LAR	Cargo por Arribo Tardío - Solicitud del Cliente después del "Cut Off"/Late Receival Charge - Customer Request After Vessel Cut Off	1	250	250	USD	250	DPW	EXPORTACION	EBKG32911153	\N	F773-73184809	EXPORTADORA EL PACIFICO S.A.	EXPORTADORA EL PACIFICO S.A.	Jorge Salas	\N	DT
48736	2	15412	\N	GAOU7463353	\N	\N	2026-11-23	LAR	Cargo por Arribo Tardío - Solicitud del Cliente después del "Cut Off"/Late Receival Charge - Customer Request After Vessel Cut Off	1	250	250	USD	250	DPW	EXPORTACION	EBKG32911153	\N	F773-73184809	EXPORTADORA EL PACIFICO S.A.	EXPORTADORA EL PACIFICO S.A.	Jorge Salas	\N	DT
48820	2	15496	\N	FANU3992122	\N	\N	2026-11-23	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	3711641675	\N	F773-73186931	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48821	2	15497	\N	FANU3484986	\N	\N	2026-11-23	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	HLCUANR063734991	\N	F773-73186931	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48853	2	15529	\N	SEGU9188140	\N	\N	2026-11-23	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	ONEYTAOGS3310177	\N	F773-73186931	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48854	2	15530	\N	SEGU2253970	\N	\N	2026-11-23	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	ONEYTAOGS3310177	\N	F773-73186931	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48863	2	15539	\N	TCNU5304362	\N	\N	2026-11-23	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	XIA0778734	\N	F773-73186931	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48871	2	15547	\N	TIIU4338114	\N	\N	2026-11-23	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	CHN5284925	\N	F773-73186931	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48881	2	15557	\N	ZCSU7184363	\N	\N	2026-11-23	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	631550143	\N	F773-73186931	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
48883	2	15559	\N	MIEU3357886	\N	\N	2026-11-20	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	MAEU011705603	\N	F770-73493213	IMPORTADORA BELLAVISTA S.A.C.	IMPORTADORA BELLAVISTA S.A.C.	Luis Paredes	\N	DT
48884	2	15560	\N	MIEU3636047	\N	\N	2026-11-20	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	MAEU011705603	\N	F770-73493213	IMPORTADORA BELLAVISTA S.A.C.	IMPORTADORA BELLAVISTA S.A.C.	Luis Paredes	\N	DT
48895	2	15571	\N	MRKU4391709	\N	\N	2026-11-20	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	MAEUKA7708698	\N	F770-73490449	IMPORTADORA BELLAVISTA S.A.C.	IMPORTADORA BELLAVISTA S.A.C.	Luis Paredes	\N	DT
48906	2	15582	\N	MRSU3165931	\N	\N	2026-11-20	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	MAEU011705603	\N	F770-73490449	IMPORTADORA BELLAVISTA S.A.C.	IMPORTADORA BELLAVISTA S.A.C.	Luis Paredes	\N	DT
48927	2	15603	\N	ONEU1081390	\N	\N	2026-11-21	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	65	130	USD	130	APM	IMPORTACION	ONEYBOGG72603577	\N	F770-73490872	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	\N	DT
48928	2	15604	\N	ONEU1081390	\N	\N	2026-11-21	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 2	1	90	90	USD	90	APM	IMPORTACION	ONEYBOGG72603577	\N	F770-73490872	COMERCIALIZADORA LOS ANDES S.A.C.	COMERCIALIZADORA LOS ANDES S.A.C.	Ana Torres	\N	DT
48960	2	15636	\N	SUDU6035390	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	MAEU011317117	\N	F770-73495071	IMPORTADORA BELLAVISTA S.A.C.	INDUSTRIAS EL MIRADOR S.A.C.	Jorge Salas	\N	DT
48961	2	15637	\N	SUDU6035390	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 2	1	180	180	USD	180	APM	IMPORTACION	MAEU011317117	\N	F770-73495071	IMPORTADORA BELLAVISTA S.A.C.	INDUSTRIAS EL MIRADOR S.A.C.	Jorge Salas	\N	DT
48978	2	15654	\N	HLBU9652196	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN	2	65	130	USD	130	APM	IMPORTACION	HLCUXM3067859534	\N	F770-73495034	NEGOCIACIONES PUERTO NUEVO S.A.C.	NEGOCIACIONES PUERTO NUEVO S.A.C.	Jorge Salas	INFORMADO CLIENTE 30/11	DT
48979	2	15655	\N	HLBU9652196	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN	1	90	90	USD	90	APM	IMPORTACION	HLCUXM3067859534	\N	F770-73495034	NEGOCIACIONES PUERTO NUEVO S.A.C.	NEGOCIACIONES PUERTO NUEVO S.A.C.	Jorge Salas	INFORMADO CLIENTE 30/11	DT
48988	2	15664	\N	ONEU2226288	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN	2	65	130	USD	130	APM	IMPORTACION	ONEYBOGG72028677	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
48989	2	15665	\N	ONEU2226288	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN	1	90	90	USD	90	APM	IMPORTACION	ONEYBOGG72028677	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49004	2	15680	\N	NYKU4340501	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	ONEYSZPGQ6301677	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49005	2	15681	\N	NYKU4340501	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	180	180	USD	180	APM	IMPORTACION	ONEYSZPGQ6301677	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49006	2	15682	\N	NYKU5885002	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	ONEYBOGG72169977	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49014	2	15690	\N	NYKU0760851	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	ONEYBOGG72475277	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49015	2	15691	\N	NYKU0760851	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	ONEYBOGG72475277	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49016	2	15692	\N	NYKU4963250	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	ONEYBOGG72932877	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49017	2	15693	\N	NYKU4963250	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	ONEYBOGG72932877	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49018	2	15694	\N	TCLU6254490	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	ONEYBOGG72967977	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49019	2	15695	\N	TCLU6254490	\N	\N	2026-11-22	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	ONEYBOGG72967977	\N	F770-73495034	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49309	2	15985	\N	TXGU8360450	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	ONEYBOGG72936477	\N	F770-73495957	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49310	2	15986	\N	TXGU8360450	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	ONEYBOGG72936477	\N	F770-73495957	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49333	2	16009	\N	MRSU6809149	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	MAEU012372688	\N	F770-73495959	IMPORTADORA SANTA ROSA S.A.	IMPORTADORA SANTA ROSA S.A.	Ana Torres	INFORMADO AL CLIENTE	DT
49334	2	16010	\N	MRSU6809149	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	MAEU012372688	\N	F770-73495959	IMPORTADORA SANTA ROSA S.A.	IMPORTADORA SANTA ROSA S.A.	Ana Torres	INFORMADO AL CLIENTE	DT
49335	2	16011	\N	MSKU1042285	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	MAEU087984555	\N	F770-73495959	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49336	2	16012	\N	MSKU1042285	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	MAEU087984555	\N	F770-73495959	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49337	2	16013	\N	GAOU7653498	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	MAEU012372688	\N	F770-73495959	IMPORTADORA SANTA ROSA S.A.	IMPORTADORA SANTA ROSA S.A.	Ana Torres	INFORMADO AL CLIENTE	DT
49338	2	16014	\N	GAOU7653498	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	180	180	USD	180	APM	IMPORTACION	MAEU012372688	\N	F770-73495959	IMPORTADORA SANTA ROSA S.A.	IMPORTADORA SANTA ROSA S.A.	Ana Torres	INFORMADO AL CLIENTE	DT
49339	2	16015	\N	CAAU9021261	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	MAEU087551324	\N	F770-73495959	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49340	2	16016	\N	CAAU9021261	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	180	360	USD	360	APM	IMPORTACION	MAEU087551324	\N	F770-73495959	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49361	2	16037	\N	MSNU5082655	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	2	130	260	USD	260	APM	IMPORTACION	MEDUAHN16985	\N	F770-73495993	CORPORACION EL SOL S.A.C.	IMPORTADORA ANDINA S.A.C.	Carla Ríos	\N	DT
49362	2	16038	\N	MSNU5082655	\N	\N	2026-11-23	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN	1	180	180	USD	180	APM	IMPORTACION	MEDUAHN16985	\N	F770-73495993	CORPORACION EL SOL S.A.C.	IMPORTADORA ANDINA S.A.C.	Carla Ríos	\N	DT
49383	2	16059	\N	UETU8541087	\N	\N	2026-11-24	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	MAEU087984312	\N	F770-73499326	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49384	2	16060	\N	UETU8541087	\N	\N	2026-11-24	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTNFull Periodo 2	2	180	360	USD	360	APM	IMPORTACION	MAEU087984312	\N	F770-73499326	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49431	2	16107	\N	TRHU6028257	\N	\N	2026-11-25	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	1	130	130	USD	130	APM	IMPORTACION	ONEYNB6BDCS52577	\N	F770-73499155	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49432	2	16108	\N	ONEU5487670	\N	\N	2026-11-25	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	1	130	130	USD	130	APM	IMPORTACION	ONEYNB6BDCS98577	\N	F770-73499155	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49433	2	16109	\N	GLDU9992567	\N	\N	2026-11-25	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	1	130	130	USD	130	APM	IMPORTACION	ONEYNB6BDCS99677	\N	F770-73499155	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49434	2	16110	\N	ONEU6271921	\N	\N	2026-11-25	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 40 CTN Full Periodo 1	1	130	130	USD	130	APM	IMPORTACION	ONEYNB6BDCS90977	\N	F770-73499155	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49493	2	16169	\N	NYKU9803152	\N	\N	2026-11-27	CAMBIO DE ESTADO	Cambio de Estado (Contenedores Llenos)/Change of Status (Full Containers)	1	50	50	USD	50	DPW	IMPORTACION	ONEYRICGEU598177	\N	F770-77545293	GRUPO EL MIRADOR S.A.C.	GRUPO EL MIRADOR S.A.C.	Ana Torres	INSTRUIDO 30	DT
49496	2	16172	\N	PCIU6883509	\N	\N	2026-11-27	SERVICIO DE GESTION DE EXPEDIENTE	Servicio de Gestión de Expediente Especial en Aduanas/Special Customs File	1	28	28	USD	28	DPW	IMPORTACION	SIN673703577	\N	F770-77545295	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	Ana Torres	\N	DT
49497	2	16173	\N	PCIU6883509	\N	\N	2026-11-27	SERVICIO DE GESTION DE EXPEDIENTE	Servicio de Gestión de Expediente Especial en Aduanas/Special Customs File	1	28	28	USD	28	DPW	IMPORTACION	SIN673703577	\N	F770-77545295	INVERSIONES NUEVO HORIZONTE S.A.C.	AGENCIA DE ADUANAS GAMMA S.A.C.	Ana Torres	\N	DT
49515	2	16191	\N	CMAU0569394	\N	\N	2026-11-29	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	TJN3733797	\N	F773-73123207	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49516	2	16192	\N	TCKU3563565	\N	\N	2026-11-29	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	TJN3733797	\N	F773-73123207	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49517	2	16193	\N	GLDU9558801	\N	\N	2026-11-29	MOVILIZACION PARA INSPECCION NO INTRUSIVA	Movilización para Inspección no intrusiva/Mobilization for Non-intrusive Inspection	1	180	180	USD	180	DPW	IMPORTACION	TJN3733797	\N	F773-73123207	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49629	2	16305	\N	TLLU5678614	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	ONEYNB6BDGJ02977	\N	F770-73496629	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49634	2	16310	\N	TCNU2311049	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	1	130	130	USD	130	APM	IMPORTACION	ONEYNB6BDGB68877	\N	F770-73496629	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
49635	2	16311	\N	BEAU2411311	\N	\N	2026-11-28	USO DE AREA OPERATIVA	1.3.1 Uso de Area Operativa-Import 20 CTN Full Periodo 1	2	130	260	USD	260	APM	IMPORTACION	ONEYSZPGU7155477	\N	F770-73496629	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
50112	2	16788	\N	ONEU5335338	\N	\N	2026-11-30	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	EXPORTACION	LIMG00232577	\N	F773-73120673	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50113	2	16789	\N	ONEU5335338	\N	\N	2026-11-30	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	EXPORTACION	LIMG00232577	\N	F773-73120673	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50114	2	16790	\N	TRHU7929223	\N	\N	2026-11-30	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	EXPORTACION	LIMG00207277	\N	F773-73120673	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50115	2	16791	\N	TRHU7929223	\N	\N	2026-11-30	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	EXPORTACION	LIMG00207277	\N	F773-73120673	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50184	2	16860	\N	TEMU3957007	\N	\N	2026-11-27	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	GGZ5039096	\N	F773-73127133	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50211	2	16887	\N	HAMU3085351	\N	\N	2026-11-27	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	SAOA97178	\N	F773-73127133	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50215	2	16891	\N	TCNU5333930	\N	\N	2026-11-27	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	SHZ8434640	\N	F773-73127133	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50218	2	16894	\N	TCKU3563565	\N	\N	2026-11-27	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	TJN3733797	\N	F773-73127133	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50219	2	16895	\N	GLDU9558801	\N	\N	2026-11-27	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	TJN3733797	\N	F773-73127133	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50220	2	16896	\N	TIIU9654795	\N	\N	2026-11-27	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	IMPORTACION	YGG7360594	\N	F773-73127133	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50246	2	16922	\N	MSNU8855975	\N	\N	2026-11-27	CARGO POR CITA NO UTILIZADA	Cargo por cita no utilizada/Cargo por cita no utilizada	1	15	15	USD	15	DPW	EXPORTACION	EBKG32923365	\N	F773-73127173	IMPORTADORA MONTE VERDE S.A.C.	IMPORTADORA MONTE VERDE S.A.C.	Jorge Salas	\N	ASUME DEPOSITO
50286	2	16962	\N	NYKU9803152	\N	\N	2026-11-27	USO DE AREA OPERATIVA	Uso de Área Operativa - Imp. SADA - Días: 03 - 07/Container Storage - Imp. SADA - Days: 03 - 07	2	290	580	PEN	154.67	DPW	IMPORTACION	CBDOH0676725	\N	F773-73127164	GRUPO EL MIRADOR S.A.C.	GRUPO SAN FRANCISCO S.A.C.	Ana Torres	\N	DT
50298	2	16974	\N	CSNU2618488	\N	\N	2026-11-27	USO DE AREA OPERATIVA	Uso de Área Operativa - Imp. SADA - Días: 03 - 07/Container Storage - Imp. SADA - Days: 03 - 07	1	290	290	PEN	77.34	DPW	IMPORTACION	CBLCLL0706-388	\N	F773-73127164	EXPORTADORA SANTA FE S.A.C.	INVERSIONES ANDINA S.A.C.	Jorge Salas	\N	DT
50299	2	16975	\N	CSNU2489740	\N	\N	2026-11-27	USO DE AREA OPERATIVA	Uso de Área Operativa - Imp. SADA - Días: 03 - 07/Container Storage - Imp. SADA - Days: 03 - 07	2	290	580	PEN	154.67	DPW	IMPORTACION	CBLCLL0706-388	\N	F773-73127164	EXPORTADORA SANTA FE S.A.C.	INVERSIONES ANDINA S.A.C.	Jorge Salas	\N	DT
50338	2	17014	\N	TEMU3957007	\N	\N	2026-11-27	USO DE AREA OPERATIVA	Uso de Área Operativa - Imp. SADA - Días: 03 - 07/Container Storage - Imp. SADA - Days: 03 - 07	1	290	290	PEN	77.34	DPW	IMPORTACION	GGZ5039096	\N	F773-73127164	COMERCIALIZADORA SANTA ANITA S.A.C.	COMERCIALIZADORA SANTA ANITA S.A.C.	Jorge Salas	\N	DT
50361	2	17037	\N	MRKU1063033	\N	\N	2026-11-27	USO DE AREA OPERATIVA	Uso de Área Operativa - Imp. SADA - Días: 03 - 07/Container Storage - Imp. SADA - Days: 03 - 07	2	290	580	PEN	154.67	DPW	IMPORTACION	MAEU014888699	\N	F773-73127164	INVERSIONES MONTE VERDE S.A.C.	CORPORACION COSTA AZUL S.A.C.	Luis Paredes	\N	DT
50372	2	17048	\N	CMAU9857302	\N	\N	2026-11-27	USO DE AREA OPERATIVA	Uso de Área Operativa - Imp. SADA - Días: 03 - 07/Container Storage - Imp. SADA - Days: 03 - 07	2	290	580	PEN	154.67	DPW	IMPORTACION	NGP9090382	\N	F773-73127164	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
50380	2	17056	\N	TCNU5333930	\N	\N	2026-11-27	USO DE AREA OPERATIVA	Uso de Área Operativa - Imp. SADA - Días: 03 - 07/Container Storage - Imp. SADA - Days: 03 - 07	2	290	580	PEN	154.67	DPW	IMPORTACION	SHZ8434640	\N	F773-73127164	DISTRIBUIDORA BUENAVENTURA S.A.C.	DISTRIBUIDORA BUENAVENTURA S.A.C.	Luis Paredes	\N	DT
\.


--
-- Data for Name: codigo_facturacion; Type: TABLE DATA; Schema: tarifas; Owner: -
--

COPY tarifas.codigo_facturacion (rubro, puerto, codigo_material, descripcion, categoria, subtipo, actualizado_por, actualizado_en) FROM stdin;
4	TODOS	900001	PERNOCTE	TRANSPORTE	\N	Demo	2026-11-30 22:49:53.709946+00
9	TODOS	900002	CUADRILLA (HORAS)	RECURSOS	\N	Demo	2026-11-30 22:49:53.709946+00
29	TODOS	900003	MANIPULEO MONTACARGA DEP SIMPLE (HORAS)	RECURSOS	\N	Demo	2026-11-30 22:49:53.709946+00
108	TODOS	900004	MONITOREO DE CARGA RH	DT	\N	Demo	2026-11-30 22:49:53.709946+00
138	TODOS	900005	SERVICIO DE TERMINAL (INGRESO)	DT	\N	Demo	2026-11-30 22:49:53.709946+00
144	TODOS	900006	CONTENEDORES ALTO CUBICAJE	DT	\N	Demo	2026-11-30 22:49:53.709946+00
215	TODOS	900007	SINI - INSPECCION NO INTRUSIVA	PUERTO	\N	Demo	2026-11-30 22:49:53.709946+00
400	TODOS	900008	RECARGO DT (COMBUSTIBLE)	DT	\N	Demo	2026-11-30 22:49:53.709946+00
774	TODOS	900009	RECARGO A LA DESCARGA (CONGESTION PORTUARIA)	DT	\N	Demo	2026-11-30 22:49:53.709946+00
782	TODOS	900010	TRACCION IMO	DT	\N	Demo	2026-11-30 22:49:53.709946+00
783	TODOS	900011	DERECHO A LA DESCARGA	DT	\N	Demo	2026-11-30 22:49:53.709946+00
787	TODOS	900012	RECEPCION CONT. REEFER	DT	\N	Demo	2026-11-30 22:49:53.709946+00
792	TODOS	900013	SEGREGACION CARGA PELIGROSA	DT	\N	Demo	2026-11-30 22:49:53.709946+00
805	TODOS	900014	SUMINISTRO DE ENERGIA RH	DT	\N	Demo	2026-11-30 22:49:53.709946+00
830	TODOS	900015	EST/DESES CONT 20 - CUADRILLA	RECURSOS	\N	Demo	2026-11-30 22:49:53.709946+00
831	TODOS	900016	EST/DESES CONT 40 - CUADRILLA	RECURSOS	\N	Demo	2026-11-30 22:49:53.709946+00
835	TODOS	900017	EST/DES 20 - MONTACARGAS 3TM	RECURSOS	\N	Demo	2026-11-30 22:49:53.709946+00
836	TODOS	900018	EST/DES 40 - MONTACARGAS 3TM	RECURSOS	\N	Demo	2026-11-30 22:49:53.709946+00
865	TODOS	900019	TRANSPORTE ZONA 1	TRANSPORTE	DRY	Demo	2026-11-30 22:49:53.709946+00
871	TODOS	900020	GASTOS ADMIN X BL	ADMINISTRATIVO	\N	Demo	2026-11-30 22:49:53.709946+00
944	TODOS	900021	MANIPULEO DE CARGA - POSICIONAMIENTO 20	RECURSOS	\N	Demo	2026-11-30 22:49:53.709946+00
967	TODOS	900022	DERECHO A LA DESCARGA	DT	\N	Demo	2026-11-30 22:49:53.709946+00
968	TODOS	900023	DERECHO A LA DESCARGA	DT	\N	Demo	2026-11-30 22:49:53.709946+00
991	TODOS	900024	DSC C/S NO CONS	DT	\N	Demo	2026-11-30 22:49:53.709946+00
801	TODOS	900025	ALMACENAJE CARGA SUELTA	ALMACENAJE	\N	Demo	2026-11-30 22:49:53.709946+00
790	TODOS	900026	VERIFICACION DE DATOS	DT	\N	Demo	2026-11-30 22:49:53.709946+00
144	DPW	900027	CONTENED ALTO CUBICAJE(HC) DPW	DT	\N	Demo	2026-11-30 22:49:53.709946+00
784	TODOS	900028	DERECHO DESCARGA LL 40" DPW	DT	\N	Demo	2026-11-30 22:49:53.709946+00
\.


--
-- Data for Name: cs_periodo; Type: TABLE DATA; Schema: tarifas; Owner: -
--

COPY tarifas.cs_periodo (tarifario_id, periodo, dia_desde, dia_hasta, codigo_rubro, tarifa_menor, tarifa_mayor) FROM stdin;
2	1	1	5	801	1.0000	1.0000
2	2	6	10	801	1.0000	1.0000
2	3	11	20	801	1.5000	1.5000
2	4	21	\N	801	2.0000	2.0000
\.


--
-- Data for Name: imo_clase; Type: TABLE DATA; Schema: tarifas; Owner: -
--

COPY tarifas.imo_clase (clase, grupo) FROM stdin;
Clase 1	A
Clase 5.2	A
Clase 6.2	A
Clase 7	A
Clase 9	B
Clase 2	C
Clase 3	C
Clase 4	C
Clase 5.1	C
Clase 6.1	C
Clase 8	C
\.


--
-- Data for Name: naviera; Type: TABLE DATA; Schema: tarifas; Owner: -
--

COPY tarifas.naviera (codigo, patrones, orden) FROM stdin;
HAPAG LLOYD	{HAPAG}	10
MSC	{"MEDITERRANEAN SHIPPING",MSC}	20
CMA	{CMA}	30
MAERSK	{MAERSK,SEALAND}	40
ONE	{"OCEAN NETWORK EXPRESS"}	50
COSCO	{COSCO}	60
EVERGREEN	{EVERGREEN}	70
ZIM	{"ZIM INTEGRATED","ZIM "}	80
WAN HAI	{"WAN HAI"}	90
PIL	{"PACIFIC INTERNATIONAL LINES"}	100
SEABOARD	{SEABOARD}	110
YANG MING	{"YANG MING"}	120
HMM	{"HYUNDAI MERCHANT",HMM}	130
OOCL	{"ORIENT OVERSEAS",OOCL}	140
KING OCEAN	{"KING OCEAN"}	150
\.


--
-- Data for Name: recupero_concepto; Type: TABLE DATA; Schema: tarifas; Owner: -
--

COPY tarifas.recupero_concepto (concepto, tratamiento, nota) FROM stdin;
CARGA IMO	CUBIERTO_TARIFA	La segregación IMO ya se cobra por tarifario
RECARGO POR CARGA PELIGROSA	CUBIERTO_TARIFA	La segregación IMO ya se cobra por tarifario
CONTENEDOR DE ALTO CUBICAJE	CUBIERTO_TARIFA	Alto cubicaje ya se cobra por tarifario
MOVILIZACION PARA INSPECCION NO INTRUSIVA	DISPARA_SINI	Se cobra la tarifa SINI del tarifario
MONITOREO DE REEFERS	CUBIERTO_TARIFA	Monitoreo RH ya se cobra por día
MONITOREO REEFER	CUBIERTO_TARIFA	Monitoreo RH ya se cobra por día
ENERGIA	CUBIERTO_TARIFA	Energía RH ya se cobra por día
LAR	REFACTURAR	LAR: se traslada al cliente
CITA NO UTILIZADA	STAND_BY	Por ahora no se cobra al cliente: pendiente de definición comercial
CARGO POR CITA NO UTILIZADA	STAND_BY	Por ahora no se cobra al cliente: pendiente de definición comercial
CARGO POR NO PRESENTACION A CITA	STAND_BY	Por ahora no se cobra al cliente: pendiente de definición comercial
CARGO POR CANCELACION O REPROGRAMACION DE CITA	STAND_BY	Por ahora no se cobra al cliente: pendiente de definición comercial
CAMBIO DE CONDICION	REFACTURAR	Servicio del puerto (026)
MOVIMIENTOS EXTRAS EN EL PATIO	REFACTURAR	Servicio del puerto (026)
CUADRILLA EN PUERTO	REFACTURAR	Servicio del puerto: aforo / inspección en puerto (026)
USO DE CUADRILLAS	REFACTURAR	Servicio del puerto: aforo / inspección en puerto (026)
MONTACARGA EN PUERTO	REFACTURAR	Servicio del puerto: aforo / inspección en puerto (026)
MOVILIZACION PARA BOE	REFACTURAR	Servicio del puerto: inspección en puerto (026)
INSPECCION	REFACTURAR	Servicio del puerto: inspección en puerto (026)
MOVILIZACION PARA INSPECCION DE PRECINTOS	REFACTURAR	Servicio del puerto: inspección en puerto (026)
APERTURA DE CONTENEDOR SIN MANIPULEO DE CARGA	REFACTURAR	Servicio del puerto: inspección en puerto (026)
CAMBIO DE ESTADO	REFACTURAR	Servicio del puerto (026)
CAMBIO STATUS DEL CONTENEDOR	REFACTURAR	Servicio del puerto (026)
MANIPULEO CTN SOBREDIMENSIONADA	REFACTURAR	Servicio del puerto: carga OOG según liquidación del puerto (026)
SUMINISTRO DE EQUIPOS ESPECIALES PARA CARGA SOBREDIMENSIONADA	REFACTURAR	Servicio del puerto: carga OOG (026)
FALSO EMBARQUE	REFACTURAR	Servicio del puerto (026)
CANCELACION DE EMBARQUE Y RETIRO DEL CONTENEDOR	REFACTURAR	Servicio del puerto (026)
PRESENTACION DE EXPEDIENTE	REFACTURAR	Servicio del puerto (026)
SERVICIO DE GESTION DE EXPEDIENTE	REFACTURAR	Servicio del puerto (026)
EXPEDIENTE EN ADUANAS	REFACTURAR	Servicio del puerto (026)
EXPEDIENTE DE RECTIFICACION Y REMISION DE NUEVA INFORMACION A LA SUNAT	REFACTURAR	Servicio del puerto (026)
ETIQUETAS	REFACTURAR	Servicio del puerto (026)
AUXILIO MECANICO	REFACTURAR	Servicio del puerto (026)
COLOCACION DE PRECINTOS	REFACTURAR	Servicio del puerto (026)
EMISION DE TICKETS DE PESAJE	REFACTURAR	Servicio del puerto (026)
LAR DOCUMENTARIO	REFACTURAR	Servicio del puerto (026)
REPROGRAMACION DE MOVIMIENTO PARA CTN	REFACTURAR	Servicio del puerto (026)
(GATE-IN & GATE-OUT) - CARGA BREAKBULK - PORCION TIERRA	REFACTURAR	Servicio del puerto (026)
MONITOREO	CUBIERTO_TARIFA	El monitoreo reefer ya se cobra por tarifario (026)
USO DE AREA OPERATIVA	LIQUIDACION_APARTE	Uso de área del puerto: se liquida aparte por cliente y rango de fechas (028)
\.


--
-- Data for Name: regla; Type: TABLE DATA; Schema: tarifas; Owner: -
--

COPY tarifas.regla (id, tarifario_id, codigo_rubro, concepto, unidad_negocio, puerto, tipo_carga, tamano, grupo_imo, monto, unidad, disparador, orden, activo, removible, sugerir_si, pendiente, origen_id, clase_cnt, linea, rango_tipo, rango_desde, rango_hasta) FROM stdin;
1	1	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	527.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	1	TODOS	TODAS	\N	\N	\N
2	1	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	707.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	2	TODOS	TODAS	\N	\N	\N
3	1	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	407.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	3	TODOS	TODAS	\N	\N	\N
4	1	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	561.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	4	TODOS	TODAS	\N	\N	\N
5	1	967	DERECHO A LA DESCARGA	DT	APM	RH	20	\N	543.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	5	TODOS	TODAS	\N	\N	\N
6	1	968	DERECHO A LA DESCARGA	DT	APM	RH	40	\N	778.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	6	TODOS	TODAS	\N	\N	\N
7	1	783	DERECHO A LA DESCARGA	DT	DPW	RH	20	\N	433.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	7	TODOS	TODAS	\N	\N	\N
8	1	784	DERECHO A LA DESCARGA	DT	DPW	RH	40	\N	586.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	8	TODOS	TODAS	\N	\N	\N
11	1	790	VERIFICACION DE DATOS	DT	DPW	TODOS	20	\N	46.00	CONTENEDOR	DPW	25	t	f	\N	\N	11	TODOS	TODAS	\N	\N	\N
12	1	790	VERIFICACION DE DATOS	DT	DPW	TODOS	40	\N	46.00	CONTENEDOR	DPW	25	t	f	\N	\N	12	TODOS	TODAS	\N	\N	\N
15	1	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	217.00	CONTENEDOR	CONEXION	40	t	f	\N	\N	15	TODOS	TODAS	\N	\N	\N
16	1	108	MONITOREO DE CARGA RH	DT	TODOS	RH	TODOS	\N	18.50	DIA	CONEXION	40	t	f	\N	\N	16	TODOS	TODAS	\N	\N	\N
17	1	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	43.00	DIA	CONEXION	40	t	f	\N	\N	17	TODOS	TODAS	\N	\N	\N
18	1	782	TRACCION IMO	DT	TODOS	IMO	TODOS	\N	98.50	CONTENEDOR	IMO	30	t	f	\N	\N	18	TODOS	TODAS	\N	\N	\N
19	1	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	334.50	CONTENEDOR	IMO	30	t	f	\N	\N	19	TODOS	TODAS	\N	\N	\N
20	1	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	155.00	CONTENEDOR	IMO	30	t	f	\N	\N	20	TODOS	TODAS	\N	\N	\N
21	1	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	197.50	CONTENEDOR	IMO	30	t	f	\N	\N	21	TODOS	TODAS	\N	\N	\N
22	1	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	669.00	CONTENEDOR	IMO	30	t	f	\N	\N	22	TODOS	TODAS	\N	\N	\N
23	1	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	310.00	CONTENEDOR	IMO	30	t	f	\N	\N	23	TODOS	TODAS	\N	\N	\N
24	1	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	395.00	CONTENEDOR	IMO	30	t	f	\N	\N	24	TODOS	TODAS	\N	\N	\N
25	1	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	358.50	CONTENEDOR	IMO	30	t	f	\N	\N	25	TODOS	TODAS	\N	\N	\N
26	1	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	229.50	CONTENEDOR	IMO	30	t	f	\N	\N	26	TODOS	TODAS	\N	\N	\N
27	1	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	229.50	CONTENEDOR	IMO	30	t	f	\N	\N	27	TODOS	TODAS	\N	\N	\N
28	1	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	717.00	CONTENEDOR	IMO	30	t	f	\N	\N	28	TODOS	TODAS	\N	\N	\N
29	1	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	459.00	CONTENEDOR	IMO	30	t	f	\N	\N	29	TODOS	TODAS	\N	\N	\N
30	1	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	459.00	CONTENEDOR	IMO	30	t	f	\N	\N	30	TODOS	TODAS	\N	\N	\N
31	1	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	37.00	EVENTO	CUADRILLA	50	t	f	\N	\N	33	TODOS	TODAS	\N	\N	\N
32	1	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	43.00	EVENTO	CUADRILLA	50	t	f	\N	\N	34	TODOS	TODAS	\N	\N	\N
33	1	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	37.00	EVENTO	MONTACARGA	55	t	f	\N	\N	35	TODOS	TODAS	\N	\N	\N
34	1	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	43.00	EVENTO	MONTACARGA	55	t	f	\N	\N	36	TODOS	TODAS	\N	\N	\N
37	1	215	SINI - INSPECCION NO INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	184.50	EVENTO	SINI	60	t	f	\N	\N	38	TODOS	TODAS	\N	\N	\N
1549	32	782	TRACCION IMO / IQBF	DT	TODOS	TODOS	TODOS	\N	70.50	CONTENEDOR	IQBF	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
41	1	4	PERNOCTE	INLAND	TODOS	TODOS	TODOS	\N	98.50	NOCHE	MANUAL	95	t	f	\N	\N	37	TODOS	TODAS	\N	\N	\N
45	2	138	SERVICIO DE TERMINAL (INGRESO)	DT	TODOS	TODOS	TODOS	\N	395.00	EVENTO	CS_INGRESO	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
35	1	944	MANIPULEO DE CARGA - POSICIONAMIENTO 20	DT	TODOS	TODOS	20	\N	37.00	EVENTO	MANIPULEO	52	t	f	\N	\N	32	TODOS	TODAS	\N	\N	\N
36	1	944	MANIPULEO DE CARGA - POSICIONAMIENTO 40	DT	TODOS	TODOS	40	\N	43.00	EVENTO	MANIPULEO	52	t	f	\N	\N	32	TODOS	TODAS	\N	\N	\N
9	1	865	TRANSPORTE ZONA 1	INLAND	TODOS	DRY	TODOS	\N	197.00	CONTENEDOR	SIEMPRE	90	t	t	\N	\N	9	TODOS	TODAS	\N	\N	\N
10	1	865	TRANSPORTE RH	INLAND	TODOS	RH	TODOS	\N	302.50	CONTENEDOR	SIEMPRE	90	t	t	\N	\N	10	TODOS	TODAS	\N	\N	\N
40	1	\N	GASTOS ADMIN. RECUPERO SOBRECOSTOS	DT	TODOS	TODOS	TODOS	\N	31.00	EVENTO	RECUPERO_ADMIN	85	t	f	\N	\N	39	TODOS	TODAS	\N	\N	\N
43	1	\N	RECARGO DEVOLUCION/RETIRO EN APM o DPW	INLAND	TODOS	TODOS	TODOS	\N	48.00	EVENTO	MANUAL	97	t	f	DEPOT_PUERTO	\N	\N	TODOS	TODAS	\N	\N	\N
42	1	774	RECARGO A LA DESCARGA (CONGESTION PORTUARIA)	INLAND	TODOS	TODOS	TODOS	\N	61.50	EVENTO	MANUAL	96	t	f	\N	\N	40	TODOS	TODAS	\N	\N	\N
44	1	\N	STAND BY DEVOLUCION/RETIRO (por hora)	INLAND	TODOS	TODOS	TODOS	\N	48.00	HORA	MANUAL	98	t	f	\N	Después de 2 horas de espera	\N	TODOS	TODAS	\N	\N	\N
38	1	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	34.50	DIA	ALMACENAJE	70	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
39	1	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	60.50	DIA	ALMACENAJE	70	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
46	2	865	TRANSPORTE	INLAND	TODOS	TODOS	TODOS	\N	160.00	VUELTA	CS_TRANSPORTE	20	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
47	2	29	MANIPULEO MONTACARGA DEP SIMPLE (HORAS)	DT	TODOS	TODOS	TODOS	\N	30.00	HORA	CS_MONTACARGA	30	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
48	2	9	CUADRILLA (HORAS)	DT	TODOS	TODOS	TODOS	\N	35.00	HORA	CS_CUADRILLA	40	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
49	2	871	GASTOS ADMIN X BL	DT	TODOS	TODOS	TODOS	\N	0.00	BL	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
50	2	991	DSC C/S NO CONS	DT	TODOS	TODOS	TODOS	\N	0.00	EVENTO	MANUAL	91	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
51	3	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	310.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
53	3	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	238.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
54	3	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	326.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
55	3	967	DERECHO A LA DESCARGA	DT	APM	RH	20	\N	344.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
56	3	968	DERECHO A LA DESCARGA	DT	APM	RH	40	\N	505.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
57	3	783	DERECHO A LA DESCARGA	DT	DPW	RH	20	\N	260.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
58	3	784	DERECHO A LA DESCARGA	DT	DPW	RH	40	\N	347.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
59	3	138	SERVICIO DE TERMINAL	DT	TODOS	TODOS	TODOS	\N	205.00	CONTENEDOR	SIEMPRE	12	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
60	3	774	RECARGO A LA DESCARGA (20% SERV. TERMINAL)	DT	TODOS	TODOS	TODOS	\N	41.00	CONTENEDOR	SIEMPRE	13	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
13	1	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	29.50	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	13	HC	TODAS	\N	\N	\N
14	1	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	38.00	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	14	HC	TODAS	\N	\N	\N
52	3	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	430.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
298	8	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	180.00	CONTENEDOR	CONEXION	350	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
404	11	\N	REPESAJE (POR DAM / HBL)	DT	TODOS	TODOS	TODOS	\N	28.50	BL	MANUAL	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
64	3	790	VERIFICACION DE DATOS	DT	DPW	TODOS	TODOS	\N	29.50	CONTENEDOR	DPW	25	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
65	3	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	223.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
66	3	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	103.50	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
67	3	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	131.50	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
68	3	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	446.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
69	3	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	206.50	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
70	3	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	263.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
71	3	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	239.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
72	3	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	153.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
73	3	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	153.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
74	3	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	478.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
75	3	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	306.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
76	3	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	306.00	CONTENEDOR	IMO	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
77	3	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	136.50	CONTENEDOR	CONEXION	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
78	3	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	12.50	DIA	CONEXION	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
79	3	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	28.50	DIA	CONEXION	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
80	3	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	28.50	EVENTO	CUADRILLA	50	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
81	3	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	28.50	EVENTO	CUADRILLA	50	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
82	3	944	MANIPULEO DE CARGA - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	28.50	EVENTO	MANIPULEO	52	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
83	3	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	28.50	EVENTO	MONTACARGA	55	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
84	3	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	28.50	EVENTO	MONTACARGA	55	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
86	3	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	24.50	DIA	ALMACENAJE	70	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
87	3	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	42.50	DIA	ALMACENAJE	70	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
88	3	\N	GASTOS ADMIN. RECUPERO SOBRECOSTOS	DT	TODOS	TODOS	TODOS	\N	20.50	EVENTO	RECUPERO_ADMIN	85	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
89	3	865	TRANSPORTE DRY - CALLAO	INLAND	TODOS	TODOS	TODOS	\N	132.00	CONTENEDOR	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
90	3	865	TRANSPORTE DRY - CERCADO DE LIMA / SAN MARTIN DE PORRES / LOS OLIVOS	INLAND	TODOS	TODOS	TODOS	\N	162.50	CONTENEDOR	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
91	3	865	TRANSPORTE DRY - LIMA / LA VICTORIA / VENTANILLA / PUENTE PIEDRA / CARABAYLLO	INLAND	TODOS	TODOS	TODOS	\N	177.00	CONTENEDOR	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
92	3	865	TRANSPORTE DRY - ATE / SANTA ANITA / SJL / EL AGUSTINO	INLAND	TODOS	TODOS	TODOS	\N	187.00	CONTENEDOR	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
93	3	865	TRANSPORTE DRY - CHORRILLOS / VILLA EL SALVADOR / HUACHIPA	INLAND	TODOS	TODOS	TODOS	\N	216.50	CONTENEDOR	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
94	3	865	TRANSPORTE DRY - LURIN	INLAND	TODOS	TODOS	TODOS	\N	274.50	CONTENEDOR	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
95	3	865	TRANSPORTE DRY - CHILCA	INLAND	TODOS	TODOS	TODOS	\N	334.50	CONTENEDOR	MANUAL	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
96	3	\N	TRASEGADO DRY	DT	TODOS	TODOS	TODOS	\N	153.50	EVENTO	MANUAL	92	t	f	\N	Incluye posicionamiento, 1 h de montacarga 3 TN o cuadrilla y devolución del vacío (sin gate in)	\N	TODOS	TODAS	\N	\N	\N
97	3	\N	TRASEGADO RH	DT	TODOS	TODOS	TODOS	\N	180.50	EVENTO	MANUAL	92	t	f	\N	Incluye posicionamiento, apoyo de cuadrilla, 1 h de contenedor o cuadrilla y devolución del vacío (sin gate in)	\N	TODOS	TODAS	\N	\N	\N
98	3	\N	DESPACHO DE CARGA SUELTA DRY	DT	TODOS	TODOS	TODOS	\N	96.00	EVENTO	MANUAL	92	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
99	3	\N	GENERADOR GEN SET	DT	TODOS	TODOS	TODOS	\N	49.00	EVENTO	MANUAL	93	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
100	3	\N	SERVICIO DE CUADRILLA REEFER	DT	TODOS	TODOS	TODOS	\N	57.50	EVENTO	MANUAL	93	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
101	3	\N	TRASLADO DE CNTR VACIO	DT	TODOS	TODOS	TODOS	\N	98.50	EVENTO	MANUAL	93	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
102	3	\N	ANTECAMARA	DT	TODOS	TODOS	TODOS	\N	98.50	EVENTO	MANUAL	93	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
103	3	\N	PRE ENFRIADO	DT	TODOS	TODOS	TODOS	\N	41.00	EVENTO	MANUAL	93	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
104	3	\N	ALQUILER ALMACEN TECHADO ($10 x m2, minimo $200)	DT	TODOS	TODOS	TODOS	\N	164.00	EVENTO	MANUAL	93	t	f	\N	Ajusta el monto: $10 por m2, mínimo $200	\N	TODOS	TODAS	\N	\N	\N
105	3	\N	HORA EXTRA FUERA DE HORARIO (carga suelta)	DT	TODOS	TODOS	TODOS	\N	32.00	HORA	MANUAL	94	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
106	3	4	PERNOCTE	INLAND	TODOS	TODOS	TODOS	\N	32.00	NOCHE	MANUAL	95	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
108	3	\N	RECARGO DEVOLUCION/RETIRO EN APM o DPW	INLAND	TODOS	TODOS	TODOS	\N	32.00	EVENTO	MANUAL	97	t	f	DEPOT_PUERTO	\N	\N	TODOS	TODAS	\N	\N	\N
109	3	\N	STAND BY DEVOLUCION/RETIRO (por hora)	INLAND	TODOS	TODOS	TODOS	\N	32.00	HORA	MANUAL	98	t	f	\N	Después de 2 horas de espera	\N	TODOS	TODAS	\N	\N	\N
61	3	400	RECARGO DT (COMBUSTIBLE)	DT	TODOS	TODOS	TODOS	\N	16.50	CONTENEDOR	SIEMPRE	14	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
85	3	215	SINI - INSPECCION NO INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	147.50	EVENTO	SINI	60	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
107	3	774	RECARGO A LA DESCARGA (CONGESTION PORTUARIA)	INLAND	TODOS	TODOS	TODOS	\N	41.00	EVENTO	MANUAL	96	t	f	\N	Espera hasta 6 horas libres	\N	TODOS	TODAS	\N	\N	\N
62	3	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	19.50	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
63	3	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	24.00	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
142	4	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	43.50	EVENTO	CUADRILLA	330	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
110	4	783	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	20	\N	854.50	CONTENEDOR	SIEMPRE	10	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	CMA	\N	\N	\N
111	4	784	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	40	\N	1041.50	CONTENEDOR	SIEMPRE	20	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	CMA	\N	\N	\N
112	4	967	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	20	\N	946.00	CONTENEDOR	SIEMPRE	30	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	CMA	\N	\N	\N
113	4	968	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	40	\N	1159.50	CONTENEDOR	SIEMPRE	40	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	CMA	\N	\N	\N
114	4	783	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	20	\N	814.50	CONTENEDOR	SIEMPRE	50	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	EVERGREEN	\N	\N	\N
115	4	784	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	40	\N	1003.00	CONTENEDOR	SIEMPRE	60	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	EVERGREEN	\N	\N	\N
116	4	967	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	20	\N	910.00	CONTENEDOR	SIEMPRE	70	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	EVERGREEN	\N	\N	\N
117	4	968	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	40	\N	1126.00	CONTENEDOR	SIEMPRE	80	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	EVERGREEN	\N	\N	\N
118	4	783	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	20	\N	884.00	CONTENEDOR	SIEMPRE	90	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	HAPAG LLOYD	\N	\N	\N
119	4	784	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	40	\N	1071.50	CONTENEDOR	SIEMPRE	100	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	HAPAG LLOYD	\N	\N	\N
120	4	967	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	20	\N	978.50	CONTENEDOR	SIEMPRE	110	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	HAPAG LLOYD	\N	\N	\N
121	4	968	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	40	\N	1189.00	CONTENEDOR	SIEMPRE	120	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	HAPAG LLOYD	\N	\N	\N
122	4	783	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	20	\N	901.50	CONTENEDOR	SIEMPRE	130	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MAERSK	\N	\N	\N
123	4	784	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	40	\N	1088.50	CONTENEDOR	SIEMPRE	140	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MAERSK	\N	\N	\N
124	4	967	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	20	\N	997.00	CONTENEDOR	SIEMPRE	150	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MAERSK	\N	\N	\N
125	4	968	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	40	\N	1211.50	CONTENEDOR	SIEMPRE	160	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MAERSK	\N	\N	\N
126	4	783	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	20	\N	854.50	CONTENEDOR	SIEMPRE	170	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	COSCO	\N	\N	\N
127	4	784	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	40	\N	1041.50	CONTENEDOR	SIEMPRE	180	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	COSCO	\N	\N	\N
128	4	967	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	20	\N	950.00	CONTENEDOR	SIEMPRE	190	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	COSCO	\N	\N	\N
129	4	968	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	40	\N	1164.50	CONTENEDOR	SIEMPRE	200	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	COSCO	\N	\N	\N
130	4	783	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	20	\N	862.00	CONTENEDOR	SIEMPRE	210	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	ONE	\N	\N	\N
131	4	784	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	40	\N	1049.00	CONTENEDOR	SIEMPRE	220	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	ONE	\N	\N	\N
132	4	967	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	20	\N	957.50	CONTENEDOR	SIEMPRE	230	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	ONE	\N	\N	\N
133	4	968	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	40	\N	1172.00	CONTENEDOR	SIEMPRE	240	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	ONE	\N	\N	\N
134	4	783	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	20	\N	876.50	CONTENEDOR	SIEMPRE	250	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MSC	\N	\N	\N
135	4	784	SERVICIO INTEGRAL DE DESCARGA	DT	DPW	DRY	40	\N	1064.00	CONTENEDOR	SIEMPRE	260	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MSC	\N	\N	\N
136	4	967	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	20	\N	972.00	CONTENEDOR	SIEMPRE	270	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MSC	\N	\N	\N
137	4	968	SERVICIO INTEGRAL DE DESCARGA	DT	APM	DRY	40	\N	1186.50	CONTENEDOR	SIEMPRE	280	t	f	\N	Precio por naviera. Incluye descarga, tracción, transporte zona 1 Callao, gate in, verificación DPW y gastos administrativos	\N	TODOS	MSC	\N	\N	\N
138	4	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	28.50	CONTENEDOR	SIEMPRE	290	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
139	4	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	36.50	CONTENEDOR	SIEMPRE	300	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
140	4	774	RECARGO A LA DESCARGA (SUJETO A COYUNTURA)	DT	TODOS	TODOS	TODOS	\N	37.00	CONTENEDOR	SIEMPRE	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
141	4	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	43.50	EVENTO	MANIPULEO	320	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
143	4	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	56.00	EVENTO	CUADRILLA	340	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
144	4	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	56.00	EVENTO	CUADRILLA	350	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
145	4	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	68.00	EVENTO	CUADRILLA	360	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
146	4	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	43.50	EVENTO	MONTACARGA	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
147	4	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	43.50	EVENTO	MONTACARGA	380	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
148	4	782	TRACCION IMO / IQBF (NO INCLUYE SEGREGACIÓN)	DT	TODOS	IMO	TODOS	\N	111.50	CONTENEDOR	IMO	390	t	f	\N	También aplica a IQBF	\N	TODOS	TODAS	\N	\N	\N
149	4	\N	RECARGO TRACCION IQBF	DT	TODOS	TODOS	TODOS	\N	111.50	CONTENEDOR	IQBF	400	t	f	\N	Automático cuando la data del DT marca IQBF (si además es IMO, se cobra el IMO)	\N	TODOS	TODAS	\N	\N	\N
150	4	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	37.00	DIA	ALMACENAJE	410	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
151	4	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	62.00	DIA	ALMACENAJE	420	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
152	4	774	CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	37.00	EVENTO	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
153	4	\N	STAND BY TRANSPORTE (POR HORA)	INLAND	TODOS	TODOS	TODOS	\N	25.00	HORA	MANUAL	440	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
154	4	4	PERNOCTE	INLAND	TODOS	TODOS	TODOS	\N	198.50	NOCHE	MANUAL	450	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
155	4	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	43.50	BL	MANUAL	460	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
156	5	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	229.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
157	5	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	360.00	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
158	5	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	165.50	CONTENEDOR	SIEMPRE	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
159	5	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	268.50	CONTENEDOR	SIEMPRE	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
160	5	\N	TRACCION	DT	TODOS	TODOS	TODOS	\N	57.00	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Falta el código de rubro de la tracción	\N	TODOS	TODAS	\N	\N	\N
161	5	774	RECARGO A LA DESCARGA	DT	TODOS	TODOS	TODOS	\N	35.00	CONTENEDOR	SIEMPRE	60	t	f	\N	Sujeto a variación vía comunicado	\N	TODOS	TODAS	\N	\N	\N
162	5	\N	GASTOS ADMINISTRATIVOS	DT	TODOS	TODOS	TODOS	\N	5.00	PORCENTAJE	PORCENTAJE	70	t	f	\N	5% del total facturado (DT). Rubro por confirmar	\N	TODOS	TODAS	\N	\N	\N
163	5	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	28.00	EVENTO	MANIPULEO	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
164	5	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	28.00	EVENTO	CUADRILLA	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
165	5	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	28.00	EVENTO	CUADRILLA	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
166	5	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	28.00	EVENTO	MONTACARGA	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
167	5	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	28.00	EVENTO	MONTACARGA	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
168	5	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	26.50	DIA	ALMACENAJE	130	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
169	5	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	46.00	DIA	ALMACENAJE	140	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
170	5	215	SINI - INSPECCION NO INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	105.50	EVENTO	SINI	150	t	f	\N	Incluye 3 horas de espera	\N	TODOS	TODAS	\N	\N	\N
171	5	\N	ESPERA ADICIONAL SINI (POR HORA)	DT	TODOS	TODOS	TODOS	\N	34.50	HORA	MANUAL	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
172	5	865	TRANSPORTE PLATAFORMA DT - ALMACEN CLIENTE (SANTA ANITA / ATE VITARTE)	INLAND	TODOS	TODOS	TODOS	\N	207.00	CONTENEDOR	MANUAL	170	t	f	\N	Incluye devolución del vacío; 4 h de gracia	\N	TODOS	TODAS	\N	\N	\N
173	5	\N	PARALIZACION DE UNIDAD (PASADAS 4 H DE GRACIA)	INLAND	TODOS	TODOS	TODOS	\N	34.50	HORA	MANUAL	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
174	5	\N	UNIDAD DE RESGUARDO (CAMIONETA + CONDUCTOR)	INLAND	TODOS	TODOS	TODOS	\N	57.00	VUELTA	MANUAL	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
175	5	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	17.50	BL	MANUAL	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
176	6	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	666.50	CONTENEDOR	SIEMPRE	10	t	f	\N	Incluye tracción, manipuleo, 30 días libres y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
177	6	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	833.00	CONTENEDOR	SIEMPRE	20	t	f	\N	Incluye tracción, manipuleo, 30 días libres y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
178	6	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	570.00	CONTENEDOR	SIEMPRE	30	t	f	\N	Incluye tracción, manipuleo, 30 días libres y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
179	6	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	720.50	CONTENEDOR	SIEMPRE	40	t	f	\N	Incluye tracción, manipuleo, 30 días libres y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
180	6	790	VERIFICACION ADICIONAL DE DATOS DPW	DT	DPW	TODOS	TODOS	\N	34.00	CONTENEDOR	MANUAL	50	t	f	\N	REVISAR: El PDF la incluye en la descarga y además la lista como "adicional" en recargos de puerto: confirmar cuándo se cobra	\N	TODOS	TODAS	\N	\N	\N
181	6	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	27.50	CONTENEDOR	SIEMPRE	60	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
182	6	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	22.50	CONTENEDOR	SIEMPRE	70	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
183	6	215	SINI - INSPECCION INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	147.00	EVENTO	SINI	80	t	f	\N	REVISAR: La tabla dice $150 y las condiciones dicen $120 + 3 h de espera	\N	TODOS	TODAS	\N	\N	\N
184	6	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	34.50	EVENTO	MANIPULEO	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
185	6	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	34.50	EVENTO	CUADRILLA	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
186	6	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	44.00	EVENTO	CUADRILLA	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
187	6	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	34.50	EVENTO	MONTACARGA	120	t	f	\N	REVISAR: El PDF lo cobra por hora/fracción; el sistema cobra por movilización	\N	TODOS	TODAS	\N	\N	\N
188	6	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	39.00	EVENTO	MONTACARGA	130	t	f	\N	REVISAR: El PDF lo cobra por hora/fracción; el sistema cobra por movilización	\N	TODOS	TODAS	\N	\N	\N
189	6	\N	TRASEGADO 20	DT	TODOS	TODOS	20	\N	117.50	EVENTO	MANUAL	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
190	6	\N	TRASEGADO 40	DT	TODOS	TODOS	40	\N	137.00	EVENTO	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
191	6	782	RECARGO TRACCION IMO	DT	TODOS	IMO	TODOS	\N	117.50	CONTENEDOR	IMO	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
192	6	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	34.50	DIA	ALMACENAJE	170	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
193	6	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	44.00	DIA	ALMACENAJE	180	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
194	6	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	266.50	CONTENEDOR	IMO	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
195	6	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	533.00	CONTENEDOR	IMO	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
196	6	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	280.00	CONTENEDOR	IMO	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
197	6	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	559.50	CONTENEDOR	IMO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
198	6	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	123.50	CONTENEDOR	IMO	230	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
199	6	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	247.00	CONTENEDOR	IMO	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
200	6	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	119.50	CONTENEDOR	IMO	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
201	6	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	238.50	CONTENEDOR	IMO	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
202	6	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	157.50	CONTENEDOR	IMO	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
203	6	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	314.50	CONTENEDOR	IMO	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
204	6	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	162.00	CONTENEDOR	IMO	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
205	6	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	324.50	CONTENEDOR	IMO	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
206	6	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 20	DT	APM	TODOS	20	\N	334.00	CONTENEDOR	MANUAL	310	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
207	6	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 40	DT	APM	TODOS	40	\N	547.00	CONTENEDOR	MANUAL	320	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
208	6	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 20	DT	DPW	TODOS	20	\N	196.00	CONTENEDOR	MANUAL	330	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
209	6	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 40	DT	DPW	TODOS	40	\N	223.50	CONTENEDOR	MANUAL	340	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
210	6	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	161.50	CONTENEDOR	CONEXION	350	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
211	6	774	RECARGO AL EMBARQUE / CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	29.50	EVENTO	MANUAL	360	t	f	\N	Solo con espera en el terminal mayor a 5 h, con sustento	\N	TODOS	TODAS	\N	\N	\N
212	6	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	68.50	EVENTO	MANUAL	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
213	6	4	PERNOCTE	DT	TODOS	TODOS	TODOS	\N	38.00	NOCHE	MANUAL	380	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
214	6	\N	HORA EXTRA FUERA DE HORARIO	DT	TODOS	TODOS	TODOS	\N	38.00	HORA	MANUAL	390	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
215	6	\N	STAND BY TRANSPORTE (PASADAS 5 H DE TOLERANCIA)	INLAND	TODOS	TODOS	TODOS	\N	34.50	HORA	MANUAL	400	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
216	6	\N	RECARGO TRANSPORTE CARGA IMO / IQBF / REEFER	INLAND	TODOS	TODOS	TODOS	\N	117.50	VUELTA	MANUAL	410	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
217	6	\N	ARRUMAJE CON DEVOLUCION / RETIRO INDIRECTO	INLAND	TODOS	TODOS	TODOS	\N	117.50	VUELTA	MANUAL	420	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
218	6	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	19.50	BL	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
219	6	\N	ESPERA ADICIONAL SINI (POR HORA)	DT	TODOS	TODOS	TODOS	\N	38.00	HORA	MANUAL	440	t	f	\N	Pasadas 3 h de espera	\N	TODOS	TODAS	\N	\N	\N
264	8	\N	DERECHO AL EMBARQUE	DT	APM	DRY	20	\N	356.50	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye tracción, manipuleo y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
265	8	\N	DERECHO AL EMBARQUE	DT	APM	DRY	40	\N	521.00	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye tracción, manipuleo y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
266	8	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	20	\N	308.00	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye tracción, manipuleo y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
267	8	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	40	\N	458.00	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye tracción, manipuleo y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
268	8	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	30.50	CONTENEDOR	SIEMPRE	50	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
269	8	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	25.00	CONTENEDOR	SIEMPRE	60	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
270	8	215	SINI - INSPECCION INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	131.00	EVENTO	SINI	70	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
271	8	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	38.00	EVENTO	MANIPULEO	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
272	8	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	38.00	EVENTO	CUADRILLA	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
273	8	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	38.00	EVENTO	CUADRILLA	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
274	8	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	38.00	EVENTO	MONTACARGA	110	t	f	\N	REVISAR: El PDF lo cobra por hora/fracción	\N	TODOS	TODAS	\N	\N	\N
275	8	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	43.50	EVENTO	MONTACARGA	120	t	f	\N	REVISAR: El PDF lo cobra por hora/fracción	\N	TODOS	TODAS	\N	\N	\N
276	8	\N	LLENADO 20 (POSICIONAMIENTO, USO DE ESPACIO, CUADRILLA)	DT	TODOS	TODOS	20	\N	125.50	EVENTO	MANUAL	130	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
277	8	\N	LLENADO 40 (POSICIONAMIENTO, USO DE ESPACIO, CUADRILLA)	DT	TODOS	TODOS	40	\N	147.00	EVENTO	MANUAL	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
278	8	\N	RETIRO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	109.00	EVENTO	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
279	8	782	RECARGO TRACCION IMO	DT	TODOS	IMO	TODOS	\N	131.00	CONTENEDOR	IMO	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
280	8	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	38.00	DIA	ALMACENAJE	170	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
281	8	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	49.00	DIA	ALMACENAJE	180	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
282	8	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	296.50	CONTENEDOR	IMO	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
283	8	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	593.00	CONTENEDOR	IMO	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
284	8	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	311.00	CONTENEDOR	IMO	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
285	8	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	622.50	CONTENEDOR	IMO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
286	8	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	137.50	CONTENEDOR	IMO	230	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
287	8	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	274.50	CONTENEDOR	IMO	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
288	8	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	133.00	CONTENEDOR	IMO	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
289	8	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	265.50	CONTENEDOR	IMO	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
290	8	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	175.00	CONTENEDOR	IMO	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
291	8	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	350.00	CONTENEDOR	IMO	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
292	8	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	180.50	CONTENEDOR	IMO	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
293	8	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	361.00	CONTENEDOR	IMO	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
294	8	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 20	DT	APM	TODOS	20	\N	371.50	CONTENEDOR	MANUAL	310	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
295	8	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 40	DT	APM	TODOS	40	\N	608.00	CONTENEDOR	MANUAL	320	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
296	8	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 20	DT	DPW	TODOS	20	\N	218.00	CONTENEDOR	MANUAL	330	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
297	8	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 40	DT	DPW	TODOS	40	\N	248.50	CONTENEDOR	MANUAL	340	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
220	7	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	298.50	CONTENEDOR	SIEMPRE	10	t	f	\N	Incluye tracción, manipuleo, 30 días libres	\N	TODOS	TODAS	\N	\N	\N
221	7	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	431.00	CONTENEDOR	SIEMPRE	20	t	f	\N	Incluye tracción, manipuleo, 30 días libres	\N	TODOS	TODAS	\N	\N	\N
222	7	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	214.50	CONTENEDOR	SIEMPRE	30	t	f	\N	Incluye tracción, manipuleo, 30 días libres	\N	TODOS	TODAS	\N	\N	\N
223	7	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	319.00	CONTENEDOR	SIEMPRE	40	t	f	\N	Incluye tracción, manipuleo, 30 días libres	\N	TODOS	TODAS	\N	\N	\N
224	7	790	VERIFICACION DE DATOS	DT	DPW	TODOS	TODOS	\N	26.50	CONTENEDOR	DPW	50	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
225	7	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	21.50	CONTENEDOR	SIEMPRE	60	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
226	7	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	17.50	CONTENEDOR	SIEMPRE	70	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
227	7	215	SINI - INSPECCION INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	91.00	EVENTO	SINI	80	t	f	\N	Incluye 3 horas de espera	\N	TODOS	TODAS	\N	\N	\N
228	7	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	26.50	EVENTO	MANIPULEO	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
229	7	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	26.50	EVENTO	CUADRILLA	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
230	7	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	34.00	EVENTO	CUADRILLA	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
231	7	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	26.50	EVENTO	MONTACARGA	120	t	f	\N	REVISAR: El PDF lo cobra por hora/fracción; el sistema cobra por movilización	\N	TODOS	TODAS	\N	\N	\N
232	7	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	30.50	EVENTO	MONTACARGA	130	t	f	\N	REVISAR: El PDF lo cobra por hora/fracción; el sistema cobra por movilización	\N	TODOS	TODAS	\N	\N	\N
233	7	\N	TRASEGADO 20	DT	TODOS	TODOS	20	\N	87.50	EVENTO	MANUAL	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
234	7	\N	TRASEGADO 40	DT	TODOS	TODOS	40	\N	102.50	EVENTO	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
235	7	782	RECARGO TRACCION IMO	DT	TODOS	IMO	TODOS	\N	91.00	CONTENEDOR	IMO	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
236	7	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	26.50	DIA	ALMACENAJE	170	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
237	7	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	34.00	DIA	ALMACENAJE	180	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
238	7	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	206.50	CONTENEDOR	IMO	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
239	7	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	413.50	CONTENEDOR	IMO	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
240	7	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	217.00	CONTENEDOR	IMO	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
241	7	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	434.00	CONTENEDOR	IMO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
242	7	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	96.00	CONTENEDOR	IMO	230	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
243	7	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	191.50	CONTENEDOR	IMO	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
244	7	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	92.50	CONTENEDOR	IMO	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
245	7	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	185.00	CONTENEDOR	IMO	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
246	7	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	122.00	CONTENEDOR	IMO	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
247	7	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	244.00	CONTENEDOR	IMO	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
248	7	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	126.00	CONTENEDOR	IMO	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
249	7	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	251.50	CONTENEDOR	IMO	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
250	7	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 20	DT	APM	TODOS	20	\N	259.00	CONTENEDOR	MANUAL	310	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
251	7	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 40	DT	APM	TODOS	40	\N	424.00	CONTENEDOR	MANUAL	320	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
252	7	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 20	DT	DPW	TODOS	20	\N	152.00	CONTENEDOR	MANUAL	330	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
253	7	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 40	DT	DPW	TODOS	40	\N	173.50	CONTENEDOR	MANUAL	340	t	f	\N	Solo contenedores OT y FR	\N	TODOS	TODAS	\N	\N	\N
254	7	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	125.50	CONTENEDOR	CONEXION	350	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
255	7	774	RECARGO AL EMBARQUE / CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	23.00	EVENTO	MANUAL	360	t	f	\N	Solo con espera en el terminal mayor a 5 h, con sustento	\N	TODOS	TODAS	\N	\N	\N
256	7	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	53.00	EVENTO	MANUAL	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
257	7	4	PERNOCTE	DT	TODOS	TODOS	TODOS	\N	29.50	NOCHE	MANUAL	380	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
258	7	\N	HORA EXTRA FUERA DE HORARIO	DT	TODOS	TODOS	TODOS	\N	29.50	HORA	MANUAL	390	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
259	7	\N	STAND BY TRANSPORTE (PASADAS 5 H DE TOLERANCIA)	INLAND	TODOS	TODOS	TODOS	\N	26.50	HORA	MANUAL	400	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
260	7	\N	RECARGO TRANSPORTE CARGA IMO / IQBF / REEFER	INLAND	TODOS	TODOS	TODOS	\N	91.00	VUELTA	MANUAL	410	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
261	7	\N	ARRUMAJE CON DEVOLUCION / RETIRO INDIRECTO	INLAND	TODOS	TODOS	TODOS	\N	91.00	VUELTA	MANUAL	420	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
262	7	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	15.00	BL	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
263	7	\N	ESPERA ADICIONAL SINI (POR HORA)	DT	TODOS	TODOS	TODOS	\N	29.50	HORA	MANUAL	440	t	f	\N	Pasadas 3 h de espera	\N	TODOS	TODAS	\N	\N	\N
308	9	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	366.50	CONTENEDOR	SIEMPRE	10	t	f	\N	Incluye alto cubicaje y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
309	9	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	563.50	CONTENEDOR	SIEMPRE	20	t	f	\N	Incluye alto cubicaje y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
310	9	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	284.00	CONTENEDOR	SIEMPRE	30	t	f	\N	Incluye alto cubicaje y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
311	9	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	465.50	CONTENEDOR	SIEMPRE	40	t	f	\N	Incluye alto cubicaje y verificación de datos DPW	\N	TODOS	TODAS	\N	\N	\N
312	9	944	MOVILIZACION PARA SERVICIOS - USO DE STACKER	DT	TODOS	TODOS	TODOS	\N	34.50	EVENTO	MANIPULEO	50	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
313	9	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	34.50	EVENTO	CUADRILLA	60	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
314	9	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	39.00	EVENTO	CUADRILLA	70	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
315	9	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	44.00	EVENTO	CUADRILLA	80	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
299	8	774	RECARGO AL EMBARQUE / CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	32.50	EVENTO	MANUAL	360	t	f	\N	Solo con espera en el terminal mayor a 5 h, con sustento	\N	TODOS	TODAS	\N	\N	\N
300	8	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	76.50	EVENTO	MANUAL	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
301	8	4	PERNOCTE	DT	TODOS	TODOS	TODOS	\N	42.50	NOCHE	MANUAL	380	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
302	8	\N	HORA EXTRA FUERA DE HORARIO	DT	TODOS	TODOS	TODOS	\N	42.50	HORA	MANUAL	390	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
303	8	\N	STAND BY TRANSPORTE (PASADAS 5 H DE TOLERANCIA)	INLAND	TODOS	TODOS	TODOS	\N	38.00	HORA	MANUAL	400	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
304	8	\N	RECARGO TRANSPORTE CARGA IMO / IQBF / REEFER	INLAND	TODOS	TODOS	TODOS	\N	131.00	VUELTA	MANUAL	410	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
305	8	\N	ARRUMAJE CON DEVOLUCION / RETIRO INDIRECTO	INLAND	TODOS	TODOS	TODOS	\N	131.00	VUELTA	MANUAL	420	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
306	8	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	22.00	BL	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
307	8	\N	ESPERA ADICIONAL SINI (POR HORA)	DT	TODOS	TODOS	TODOS	\N	42.50	HORA	MANUAL	440	t	f	\N	Pasadas 3 h de espera	\N	TODOS	TODAS	\N	\N	\N
336	10	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	368.50	CONTENEDOR	SIEMPRE	10	t	f	\N	Incluye tracción, manipuleo y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
337	10	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	543.50	CONTENEDOR	SIEMPRE	20	t	f	\N	Incluye tracción, manipuleo y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
338	10	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	267.00	CONTENEDOR	SIEMPRE	30	t	f	\N	Incluye tracción, manipuleo y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
339	10	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	397.50	CONTENEDOR	SIEMPRE	40	t	f	\N	Incluye tracción, manipuleo y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
340	10	968	DERECHO A LA DESCARGA RH	DT	APM	RH	40	\N	757.50	CONTENEDOR	SIEMPRE	50	t	f	\N	Incluye 5 días de energía y monitoreo	\N	TODOS	TODAS	\N	\N	\N
341	10	784	DERECHO A LA DESCARGA RH	DT	DPW	RH	40	\N	550.00	CONTENEDOR	SIEMPRE	60	t	f	\N	Incluye 5 días de energía y monitoreo	\N	TODOS	TODAS	\N	\N	\N
342	10	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	47.00	DIA	CONEXION	70	t	f	\N	La descarga RH incluye 5 días: se cobra desde el día 6	\N	TODOS	TODAS	DIAS	6	\N
343	10	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	19.00	DIA	CONEXION	80	t	f	\N	La descarga RH incluye 5 días: se cobra desde el día 6	\N	TODOS	TODAS	DIAS	6	\N
344	10	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	166.00	CONTENEDOR	CONEXION	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
345	10	\N	SERVICIO DE CUADRILLA REEFER	DT	TODOS	RH	TODOS	\N	66.00	EVENTO	MANUAL	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
346	10	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	28.00	EVENTO	MANIPULEO	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
347	10	830	EST/DESES CONT 20 - CUADRILLA (1 HORA)	DT	TODOS	TODOS	20	\N	28.00	EVENTO	CUADRILLA	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
348	10	831	EST/DESES CONT 40 - CUADRILLA (1 HORA)	DT	TODOS	TODOS	40	\N	33.00	EVENTO	CUADRILLA	130	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
349	10	835	EST/DES 20 - MONTACARGAS 3TM (1 HORA)	DT	TODOS	TODOS	20	\N	28.00	EVENTO	MONTACARGA	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
350	10	836	EST/DES 40 - MONTACARGAS 3TM (1 HORA)	DT	TODOS	TODOS	40	\N	33.00	EVENTO	MONTACARGA	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
351	10	\N	GASTOS ADMIN. RECUPERO SOBRECOSTOS	DT	TODOS	TODOS	TODOS	\N	23.50	EVENTO	RECUPERO_ADMIN	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
352	10	\N	SERVICIO DE ARRUMAJE (MANIPULEOS Y USO DE ÁREA) POR DÍA	DT	TODOS	TODOS	TODOS	\N	84.50	DIA	MANUAL	170	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
353	10	782	RECARGO TRACCION IMO	DT	TODOS	IMO	TODOS	\N	75.00	CONTENEDOR	IMO	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
354	10	\N	RECARGO TRACCION IQBF	DT	TODOS	TODOS	TODOS	\N	94.00	CONTENEDOR	IQBF	190	t	f	\N	Automático cuando la data del DT marca IQBF (si además es IMO, se cobra el IMO)	\N	TODOS	TODAS	\N	\N	\N
355	10	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	28.00	DIA	ALMACENAJE	200	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
356	10	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	49.00	DIA	ALMACENAJE	210	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
357	10	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	22.50	CONTENEDOR	SIEMPRE	220	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
358	10	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	29.00	CONTENEDOR	SIEMPRE	230	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
359	10	790	VERIFICACION DE DATOS	DT	DPW	TODOS	TODOS	\N	35.50	CONTENEDOR	DPW	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
360	10	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	255.50	CONTENEDOR	IMO	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
361	10	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	511.50	CONTENEDOR	IMO	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
362	10	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	274.00	CONTENEDOR	IMO	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
363	10	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	548.00	CONTENEDOR	IMO	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
364	10	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	118.50	CONTENEDOR	IMO	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
365	10	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	237.00	CONTENEDOR	IMO	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
366	10	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	175.50	CONTENEDOR	IMO	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
367	10	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	350.50	CONTENEDOR	IMO	320	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
368	10	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	151.00	CONTENEDOR	IMO	330	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
369	10	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	301.50	CONTENEDOR	IMO	340	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
370	10	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	175.50	CONTENEDOR	IMO	350	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
371	10	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	350.50	CONTENEDOR	IMO	360	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
372	10	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG)	DT	TODOS	TODOS	TODOS	\N	0.00	EVENTO	MANUAL	370	t	f	\N	REVISAR: Solo OT y FR: según liquidación de puerto (sin monto fijo)	\N	TODOS	TODAS	\N	\N	\N
373	10	774	CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	47.00	EVENTO	MANUAL	380	t	f	\N	Hasta 4 h libres de espera	\N	TODOS	TODAS	\N	\N	\N
374	10	\N	STAND BY DEVOLUCION/RETIRO DE VACIO (POR HORA)	INLAND	TODOS	TODOS	TODOS	\N	36.50	HORA	MANUAL	390	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
375	10	\N	RECARGO DEVOLUCION/RETIRO EN APM O DPW	INLAND	TODOS	TODOS	TODOS	\N	36.50	EVENTO	MANUAL	400	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
376	10	4	PERNOCTE	DT	TODOS	TODOS	TODOS	\N	36.50	NOCHE	MANUAL	410	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
377	10	\N	HORA EXTRA FUERA DE HORARIO	DT	TODOS	TODOS	TODOS	\N	36.50	HORA	MANUAL	420	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
378	10	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	19.00	BL	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
412	12	\N	DERECHO AL EMBARQUE	DT	APM	DRY	20	\N	241.50	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro. En el PDF la columna está corrida: se asumió APM $306/$453 y DPW $257/$410	\N	TODOS	TODAS	\N	\N	\N
316	9	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	54.00	EVENTO	CUADRILLA	90	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
317	9	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	34.50	EVENTO	MONTACARGA	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
318	9	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	34.50	EVENTO	MONTACARGA	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
319	9	782	TRACCION IMO / IQBF (NO INCLUYE SEGREGACIÓN)	DT	TODOS	IMO	TODOS	\N	88.00	CONTENEDOR	IMO	120	t	f	\N	También aplica a IQBF	\N	TODOS	TODAS	\N	\N	\N
320	9	\N	RECARGO TRACCION IQBF	DT	TODOS	TODOS	TODOS	\N	88.00	CONTENEDOR	IQBF	130	t	f	\N	Automático cuando la data del DT marca IQBF (si además es IMO, se cobra el IMO)	\N	TODOS	TODAS	\N	\N	\N
321	9	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	78.50	EVENTO	MANUAL	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
322	9	\N	TRASEGADO (1 MOVILIZACIÓN, 1 CUADRILLA, 2 MONTACARGAS 5 TN)	DT	TODOS	TODOS	TODOS	\N	137.00	EVENTO	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
323	9	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	29.50	DIA	ALMACENAJE	160	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
324	9	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	49.00	DIA	ALMACENAJE	170	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
325	9	865	TRANSPORTE DRY - VILLA EL SALVADOR / CHORRILLOS / HUACHIPA	INLAND	TODOS	TODOS	TODOS	\N	245.00	CONTENEDOR	MANUAL	180	t	f	\N	Incluye devolución del vacío; 4 h libres; mínimo 6 viajes	\N	TODOS	TODAS	\N	\N	\N
326	9	865	TRANSPORTE DRY - PUENTE PIEDRA	INLAND	TODOS	TODOS	TODOS	\N	210.50	CONTENEDOR	MANUAL	190	t	f	\N	Incluye devolución del vacío; 4 h libres; mínimo 6 viajes	\N	TODOS	TODAS	\N	\N	\N
327	9	865	TRANSPORTE DRY - LA VICTORIA / LIMA / MIRAFLORES / SAN ISIDRO / CARABAYLLO / VENTANILLA	INLAND	TODOS	TODOS	TODOS	\N	201.00	CONTENEDOR	MANUAL	200	t	f	\N	Incluye devolución del vacío; 4 h libres; mínimo 6 viajes	\N	TODOS	TODAS	\N	\N	\N
328	9	865	TRANSPORTE DRY - CALLAO	INLAND	TODOS	TODOS	TODOS	\N	166.50	CONTENEDOR	MANUAL	210	t	f	\N	Incluye devolución del vacío; 4 h libres; mínimo 6 viajes	\N	TODOS	TODAS	\N	\N	\N
329	9	865	TRANSPORTE DRY - ATE / SANTA ANITA / SJL / SURCO / EL AGUSTINO	INLAND	TODOS	TODOS	TODOS	\N	210.50	CONTENEDOR	MANUAL	220	t	f	\N	Incluye devolución del vacío; 4 h libres; mínimo 6 viajes	\N	TODOS	TODAS	\N	\N	\N
330	9	865	TRANSPORTE DRY - LURIN / PACHACAMAC	INLAND	TODOS	TODOS	TODOS	\N	294.00	CONTENEDOR	MANUAL	230	t	f	\N	Incluye devolución del vacío; 4 h libres; mínimo 6 viajes	\N	TODOS	TODAS	\N	\N	\N
331	9	\N	STAND BY TRANSPORTE (POR HORA)	INLAND	TODOS	TODOS	TODOS	\N	24.50	HORA	MANUAL	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
332	9	\N	ARRUMAJE	INLAND	TODOS	TODOS	TODOS	\N	88.00	EVENTO	MANUAL	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
333	9	774	CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	29.50	EVENTO	MANUAL	260	t	f	\N	REVISAR: El PDF dice $30 en condiciones del servicio y $50 en condiciones de importación	\N	TODOS	TODAS	\N	\N	\N
334	9	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	68.50	EVENTO	MANUAL	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
335	9	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	34.50	BL	MANUAL	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
379	11	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	358.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
380	11	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	526.50	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
381	11	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	244.00	CONTENEDOR	SIEMPRE	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
382	11	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	389.50	CONTENEDOR	SIEMPRE	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
383	11	968	DERECHO A LA DESCARGA RH (HALO, SIN DÍAS DE CONEXIÓN)	DT	APM	RH	40	\N	616.50	CONTENEDOR	MANUAL	50	t	f	\N	REVISAR: Alternativa HALO sin días de conexión: confirmar cuándo aplica en lugar del empaquetado	\N	TODOS	TODAS	\N	\N	\N
384	11	784	DERECHO A LA DESCARGA RH (HALO, SIN DÍAS DE CONEXIÓN)	DT	DPW	RH	40	\N	419.00	CONTENEDOR	MANUAL	60	t	f	\N	REVISAR: Alternativa HALO sin días de conexión: confirmar cuándo aplica en lugar del empaquetado	\N	TODOS	TODAS	\N	\N	\N
385	11	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	21.00	DIA	CONEXION	70	t	f	\N	REVISAR: Precio tomado de la sección de exportación ($22/día); confirmar para importación · desde el día 6 (empaquetado incluye 5)	\N	TODOS	TODAS	DIAS	6	\N
386	11	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	3.00	DIA	CONEXION	80	t	f	\N	REVISAR: Precio tomado de la sección de exportación ($3/día); confirmar para importación · desde el día 6 (empaquetado incluye 5)	\N	TODOS	TODAS	DIAS	6	\N
387	11	968	DERECHO A LA DESCARGA RH (EMPAQUETADO, 5 DÍAS DE ENERGÍA Y MONITOREO)	DT	APM	RH	40	\N	711.50	CONTENEDOR	SIEMPRE	90	t	f	\N	Incluye 5 días de energía y monitoreo; desde el día 6 se cobran por día	\N	TODOS	TODAS	\N	\N	\N
388	11	784	DERECHO A LA DESCARGA RH (EMPAQUETADO, 5 DÍAS DE ENERGÍA Y MONITOREO)	DT	DPW	RH	40	\N	514.00	CONTENEDOR	SIEMPRE	100	t	f	\N	Incluye 5 días de energía y monitoreo; desde el día 6 se cobran por día	\N	TODOS	TODAS	\N	\N	\N
389	11	790	VERIFICACION ADICIONAL DE DATOS DPW	DT	DPW	TODOS	TODOS	\N	34.50	CONTENEDOR	DPW	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
390	11	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	82.50	EVENTO	MANUAL	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
391	11	\N	TRASEGADO 20	DT	TODOS	TODOS	20	\N	114.00	EVENTO	MANUAL	130	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
392	11	\N	TRASEGADO 40	DT	TODOS	TODOS	40	\N	123.50	EVENTO	MANUAL	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
393	11	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	22.00	CONTENEDOR	SIEMPRE	150	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
394	11	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	28.00	CONTENEDOR	SIEMPRE	160	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
395	11	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	33.50	EVENTO	MANIPULEO	170	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1630	34	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	32.00	CONTENEDOR	SIEMPRE	210	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
396	11	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	33.50	EVENTO	CUADRILLA	180	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
397	11	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	38.00	EVENTO	CUADRILLA	190	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
398	11	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	38.00	EVENTO	CUADRILLA	200	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
399	11	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	47.50	EVENTO	CUADRILLA	210	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
400	11	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	33.50	EVENTO	MONTACARGA	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
401	11	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	33.50	EVENTO	MONTACARGA	230	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
402	11	782	TRACCION IMO / IQBF (NO INCLUYE SEGREGACIÓN)	DT	TODOS	IMO	TODOS	\N	66.50	CONTENEDOR	IMO	240	t	f	\N	También aplica a IQBF	\N	TODOS	TODAS	\N	\N	\N
403	11	\N	RECARGO TRACCION IQBF	DT	TODOS	TODOS	TODOS	\N	66.50	CONTENEDOR	IQBF	250	t	f	\N	Automático cuando la data del DT marca IQBF (si además es IMO, se cobra el IMO)	\N	TODOS	TODAS	\N	\N	\N
405	11	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	30.50	DIA	ALMACENAJE	270	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
406	11	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	49.50	DIA	ALMACENAJE	280	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
407	11	774	RECARGO A LA DESCARGA (CONCESIÓN COMERCIAL)	DT	TODOS	TODOS	TODOS	\N	9.50	CONTENEDOR	SIEMPRE	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
408	11	400	RECARGO POR INCREMENTO DE COMBUSTIBLE	DT	TODOS	TODOS	TODOS	\N	6.50	CONTENEDOR	SIEMPRE	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
409	11	774	CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	47.50	EVENTO	MANUAL	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
410	11	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	66.50	EVENTO	MANUAL	320	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
411	11	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	33.50	BL	MANUAL	330	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1484	31	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	20	\N	297.50	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, manipuleos, tracción, 30 días libres y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1485	31	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	40	\N	452.50	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, manipuleos, tracción, 30 días libres y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1486	31	\N	DERECHO AL EMBARQUE	DT	APM	DRY	20	\N	363.50	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, manipuleos, tracción, 30 días libres y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1487	31	\N	DERECHO AL EMBARQUE	DT	APM	DRY	40	\N	504.00	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, manipuleos, tracción, 30 días libres y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1488	31	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	33.50	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Sección II dice DPW $29.20 y sección III (recargos portuarios) $31.00: se cargó $29.20	\N	HC	TODAS	\N	\N	\N
1489	31	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	27.50	CONTENEDOR	SIEMPRE	60	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1490	31	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	310.00	CONTENEDOR	IMO	70	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1491	31	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	620.00	CONTENEDOR	IMO	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1492	31	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	143.50	CONTENEDOR	IMO	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1493	31	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	287.50	CONTENEDOR	IMO	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1494	31	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	183.00	CONTENEDOR	IMO	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1495	31	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	366.00	CONTENEDOR	IMO	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1496	31	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	332.50	CONTENEDOR	IMO	130	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1497	31	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	664.50	CONTENEDOR	IMO	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1498	31	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	212.50	CONTENEDOR	IMO	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1499	31	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	425.00	CONTENEDOR	IMO	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1500	31	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	212.50	CONTENEDOR	IMO	170	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1501	31	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	425.00	CONTENEDOR	IMO	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1502	31	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	201.00	CONTENEDOR	CONEXION	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1503	31	782	RECARGO TRACCION ESPECIAL CARGA IMO	DT	TODOS	IMO	TODOS	\N	68.50	CONTENEDOR	IMO	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1504	31	\N	RECARGO TRACCION ESPECIAL CARGA IQBF	DT	TODOS	TODOS	TODOS	\N	123.00	CONTENEDOR	IQBF	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1505	31	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	40.00	EVENTO	MANIPULEO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1506	31	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	40.00	EVENTO	CUADRILLA	230	t	f	\N	El PDF lo cobra por hora; el sistema por movilización	\N	TODOS	TODAS	\N	\N	\N
1507	31	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	51.50	EVENTO	CUADRILLA	240	t	f	\N	El PDF lo cobra por hora; el sistema por movilización	\N	TODOS	TODAS	\N	\N	\N
1508	31	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	40.00	EVENTO	MONTACARGA	250	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
1509	31	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	40.00	EVENTO	MONTACARGA	260	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
1510	31	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	34.00	DIA	ALMACENAJE	270	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1511	31	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	57.00	DIA	ALMACENAJE	280	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1512	31	\N	GASTOS ADMIN. RECUPERO SOBRECOSTOS	DT	TODOS	TODOS	TODOS	\N	28.50	CONTENEDOR	RECUPERO_ADMIN	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1513	31	865	TRANSPORTE LOS OLIVOS VIA DEPOSITO	DT	TODOS	TODOS	TODOS	\N	186.00	CONTENEDOR	MANUAL	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1514	31	865	TRANSPORTE LOS OLIVOS VIA PUERTO	DT	TODOS	TODOS	TODOS	\N	222.50	CONTENEDOR	MANUAL	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1515	31	865	TRANSPORTE VENTANILLA VIA DEPOSITO	DT	TODOS	TODOS	TODOS	\N	211.00	CONTENEDOR	MANUAL	320	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1516	31	\N	ROLEO BK	DT	TODOS	TODOS	TODOS	\N	96.00	EVENTO	MANUAL	330	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1517	31	\N	FALSO EMBARQUE BK	DT	TODOS	TODOS	TODOS	\N	262.00	EVENTO	MANUAL	340	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1518	31	\N	LAR DOCUMENTARIO DEPOSITO	DT	TODOS	TODOS	TODOS	\N	137.00	EVENTO	MANUAL	350	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1519	31	\N	REPESAJE	DT	TODOS	TODOS	TODOS	\N	57.00	EVENTO	MANUAL	360	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1520	31	\N	RETIRO / DEVOLUCION DE CONTENEDOR VACIO (CALLAO)	DT	TODOS	TODOS	TODOS	\N	137.00	EVENTO	MANUAL	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1521	31	\N	HORAS DE ESPERA DE TRANSPORTE (PASADAS 4 H)	DT	TODOS	TODOS	TODOS	\N	28.50	HORA	MANUAL	380	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1522	31	\N	ARRUMAJE POR DIA	DT	TODOS	TODOS	TODOS	\N	137.00	DIA	MANUAL	390	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1523	31	\N	PRECINTO ADICIONAL	DT	TODOS	TODOS	TODOS	\N	17.00	EVENTO	MANUAL	400	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1524	31	4	PERNOCTE	DT	TODOS	TODOS	TODOS	\N	44.50	NOCHE	MANUAL	410	t	f	\N	En instalaciones Depósito; en ruta: valor del flete	\N	TODOS	TODAS	\N	\N	\N
1525	31	\N	SERVICIO EXTRAORDINARIO CARGA SUELTA	DT	TODOS	TODOS	TODOS	\N	51.50	EVENTO	MANUAL	420	t	f	\N	Fuera de horario, domingos y feriados	\N	TODOS	TODAS	\N	\N	\N
1545	32	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	45.50	EVENTO	CUADRILLA	200	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1546	32	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	35.50	EVENTO	MONTACARGA	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1547	32	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	35.50	EVENTO	MONTACARGA	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1548	32	782	TRACCION IMO / IQBF	DT	TODOS	IMO	TODOS	\N	70.50	CONTENEDOR	IMO	230	t	f	\N	No incluye segregación IMO	\N	TODOS	TODAS	\N	\N	\N
413	12	\N	DERECHO AL EMBARQUE	DT	APM	DRY	40	\N	358.00	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro. En el PDF la columna está corrida: se asumió APM $306/$453 y DPW $257/$410	\N	TODOS	TODAS	\N	\N	\N
414	12	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	20	\N	203.00	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro. En el PDF la columna está corrida: se asumió APM $306/$453 y DPW $257/$410	\N	TODOS	TODAS	\N	\N	\N
415	12	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	40	\N	324.00	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro. En el PDF la columna está corrida: se asumió APM $306/$453 y DPW $257/$410	\N	TODOS	TODAS	\N	\N	\N
416	12	\N	EMBARQUE DIRECTO	DT	TODOS	TODOS	TODOS	\N	181.50	EVENTO	MANUAL	50	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
417	12	\N	PRECINTADO	DT	TODOS	TODOS	TODOS	\N	12.00	EVENTO	MANUAL	60	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
418	12	\N	LLENADO 20 (1 MOVILIZACIÓN, 1 CUADRILLA O 1 H DE MONTACARGAS)	DT	TODOS	TODOS	20	\N	95.00	EVENTO	MANUAL	70	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
419	12	\N	LLENADO 40 (1 MOVILIZACIÓN, 1 CUADRILLA O 1 H DE MONTACARGAS)	DT	TODOS	TODOS	40	\N	102.50	EVENTO	MANUAL	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
420	12	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	138.50	CONTENEDOR	CONEXION	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
421	12	805	SUMINISTRO REEFER	DT	TODOS	RH	TODOS	\N	17.50	DIA	CONEXION	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
422	12	108	MONITOREO REEFER	DT	TODOS	RH	TODOS	\N	2.50	DIA	CONEXION	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
423	12	\N	TRASLADO DE VACIO A DEPOT 20	DT	TODOS	TODOS	20	\N	68.50	EVENTO	MANUAL	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
424	12	\N	TRASLADO DE VACIO A DEPOT 40	DT	TODOS	TODOS	40	\N	67.00	EVENTO	MANUAL	130	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
425	12	144	CONTENEDORES ALTO CUBICAJE	DT	APM	TODOS	40	\N	18.00	CONTENEDOR	SIEMPRE	140	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
426	12	144	CONTENEDORES ALTO CUBICAJE	DT	DPW	TODOS	40	\N	23.50	CONTENEDOR	SIEMPRE	150	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
427	12	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	27.50	EVENTO	MANIPULEO	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
428	12	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	27.50	EVENTO	CUADRILLA	170	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
429	12	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	31.50	EVENTO	CUADRILLA	180	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	0	25
430	12	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	31.50	EVENTO	CUADRILLA	190	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
431	12	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	39.50	EVENTO	CUADRILLA	200	t	f	\N	El ejecutivo elige el rango de peso	\N	TODOS	TODAS	PESO_BULTO_KG	25	\N
432	12	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	27.50	EVENTO	MONTACARGA	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
433	12	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	27.50	EVENTO	MONTACARGA	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
434	12	782	TRACCION IMO / IQBF (NO INCLUYE SEGREGACIÓN)	DT	TODOS	IMO	TODOS	\N	55.50	CONTENEDOR	IMO	230	t	f	\N	También aplica a IQBF	\N	TODOS	TODAS	\N	\N	\N
435	12	\N	RECARGO TRACCION IQBF	DT	TODOS	TODOS	TODOS	\N	55.50	CONTENEDOR	IQBF	240	t	f	\N	Automático cuando la data del DT marca IQBF (si además es IMO, se cobra el IMO)	\N	TODOS	TODAS	\N	\N	\N
436	12	\N	REPESAJE (POR DAM / HBL)	DT	TODOS	TODOS	TODOS	\N	23.50	BL	MANUAL	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
437	12	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	25.50	DIA	ALMACENAJE	260	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
438	12	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	41.00	DIA	ALMACENAJE	270	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
439	12	774	RECARGO A LA DESCARGA (CONCESIÓN COMERCIAL)	DT	TODOS	TODOS	TODOS	\N	8.00	CONTENEDOR	SIEMPRE	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
440	12	400	RECARGO POR INCREMENTO DE COMBUSTIBLE	DT	TODOS	TODOS	TODOS	\N	5.50	CONTENEDOR	SIEMPRE	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
441	12	774	CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	39.50	EVENTO	MANUAL	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
442	12	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	55.50	EVENTO	MANUAL	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
443	12	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	27.50	BL	MANUAL	320	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
444	7	400	RECARGO DT (COMBUSTIBLE)	DT	TODOS	TODOS	TODOS	\N	15.00	CONTENEDOR	SIEMPRE	14	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
445	8	400	RECARGO DT (COMBUSTIBLE)	DT	TODOS	TODOS	TODOS	\N	22.00	CONTENEDOR	SIEMPRE	14	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1526	32	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	393.00	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1527	32	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	581.00	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1528	32	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	266.50	CONTENEDOR	SIEMPRE	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1529	32	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	406.00	CONTENEDOR	SIEMPRE	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1530	32	968	DERECHO A LA DESCARGA REEFER	DT	APM	RH	40	\N	678.50	CONTENEDOR	SIEMPRE	50	t	f	\N	No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1531	32	784	DERECHO A LA DESCARGA REEFER	DT	DPW	RH	40	\N	431.50	CONTENEDOR	SIEMPRE	60	t	f	\N	No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1532	32	790	VERIFICACION ADICIONAL DE DATOS DPW	DT	DPW	TODOS	20	\N	35.00	CONTENEDOR	DPW	70	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1533	32	790	VERIFICACION ADICIONAL DE DATOS DPW	DT	DPW	TODOS	40	\N	35.00	CONTENEDOR	DPW	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1534	32	774	RECARGO A LA DESCARGA (SUJETO A COMUNICADO)	DT	TODOS	TODOS	TODOS	\N	30.50	CONTENEDOR	SIEMPRE	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1535	32	215	SINI - INSPECCION INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	222.00	EVENTO	SINI	100	t	f	\N	Incluye traslado y 3 h de espera	\N	TODOS	TODAS	\N	\N	\N
1536	32	\N	ESPERA ADICIONAL SINI (POR HORA)	DT	TODOS	TODOS	TODOS	\N	35.50	HORA	MANUAL	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1537	32	\N	TRASEGADO 20	DT	TODOS	TODOS	20	\N	121.00	EVENTO	MANUAL	120	t	f	\N	1 movilización, 1 cuadrilla o 1 h montacargas 2.5 TN, uso de área	\N	TODOS	TODAS	\N	\N	\N
1538	32	\N	TRASEGADO 40	DT	TODOS	TODOS	40	\N	131.50	EVENTO	MANUAL	130	t	f	\N	1 movilización, 1 cuadrilla o 1 h montacargas 2.5 TN, uso de área	\N	TODOS	TODAS	\N	\N	\N
1539	32	774	CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	50.50	CONTENEDOR	MANUAL	140	t	f	\N	Solo cuando Depósito lo comunica	\N	TODOS	TODAS	\N	\N	\N
1540	32	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	35.50	BL	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1541	32	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	23.00	CONTENEDOR	SIEMPRE	160	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1542	32	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	28.50	CONTENEDOR	SIEMPRE	170	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1543	32	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	35.50	EVENTO	MANIPULEO	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1544	32	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	35.50	EVENTO	CUADRILLA	190	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1550	32	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	177.00	CONTENEDOR	CONEXION	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1551	32	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	25.50	DIA	CONEXION	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1552	32	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	10.00	DIA	CONEXION	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1553	32	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	32.50	DIA	ALMACENAJE	280	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1554	32	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	52.50	DIA	ALMACENAJE	290	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1555	32	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	91.00	EVENTO	MANUAL	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1556	32	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	126.50	CONTENEDOR	IMO	310	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1557	32	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	126.50	CONTENEDOR	IMO	320	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1558	32	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	160.50	CONTENEDOR	IMO	330	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1559	32	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	293.00	CONTENEDOR	IMO	340	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1560	32	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	187.00	CONTENEDOR	IMO	350	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1561	32	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	187.00	CONTENEDOR	IMO	360	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1562	32	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	252.50	CONTENEDOR	IMO	370	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1563	32	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	252.50	CONTENEDOR	IMO	380	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1564	32	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	321.00	CONTENEDOR	IMO	390	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1565	32	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	586.00	CONTENEDOR	IMO	400	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1566	32	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	373.50	CONTENEDOR	IMO	410	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1567	32	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	373.50	CONTENEDOR	IMO	420	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1610	34	\N	DERECHO AL EMBARQUE	DT	APM	DRY	20	\N	359.00	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1611	34	\N	DERECHO AL EMBARQUE	DT	APM	DRY	40	\N	534.50	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1612	34	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	20	\N	301.00	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1613	34	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	40	\N	458.50	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1614	34	\N	DERECHO AL EMBARQUE REEFER	DT	APM	RH	40	\N	766.00	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Falta el rubro. No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1615	34	\N	DERECHO AL EMBARQUE REEFER	DT	DPW	RH	40	\N	487.00	CONTENEDOR	SIEMPRE	60	t	f	\N	REVISAR: Falta el rubro. No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1616	34	\N	EMBARQUE REEFER EMPAQUETADO (5 DIAS DE ENERGIA Y MONITOREO)	DT	APM	RH	40	\N	880.00	CONTENEDOR	MANUAL	70	t	f	\N	REVISAR: Alternativa al embarque reefer: incluye 5 días de suministro y monitoreo. Confirmar cuándo aplica	\N	TODOS	TODAS	\N	\N	\N
1617	34	\N	EMBARQUE REEFER EMPAQUETADO (5 DIAS DE ENERGIA Y MONITOREO)	DT	DPW	RH	40	\N	601.00	CONTENEDOR	MANUAL	80	t	f	\N	REVISAR: Alternativa al embarque reefer: incluye 5 días de suministro y monitoreo. Confirmar cuándo aplica	\N	TODOS	TODAS	\N	\N	\N
1618	34	774	RECARGO AL EMBARQUE (SUJETO A COMUNICADO)	DT	TODOS	TODOS	TODOS	\N	34.00	CONTENEDOR	SIEMPRE	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1619	34	\N	CUADRILLA ESPECIAL GRANOS Y CAFE 20 (TURNO 4 H)	DT	TODOS	TODOS	20	\N	137.00	EVENTO	MANUAL	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1620	34	\N	CUADRILLA ESPECIAL GRANOS Y CAFE 40 (TURNO 4 H)	DT	TODOS	TODOS	40	\N	159.50	EVENTO	MANUAL	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1621	34	\N	PRECINTADO	DT	TODOS	TODOS	TODOS	\N	17.00	EVENTO	MANUAL	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1622	34	\N	LLENADO (1 MOVILIZACION, 1 CUADRILLA O 1 H MONTACARGAS, USO DE AREA)	DT	TODOS	TODOS	TODOS	\N	148.00	EVENTO	MANUAL	130	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1623	34	\N	PALLET CERTIFICADO	DT	TODOS	TODOS	TODOS	\N	34.00	EVENTO	MANUAL	140	t	f	\N	Por pallet; pedir con 3 días de anticipación	\N	TODOS	TODAS	\N	\N	\N
1624	34	\N	SERVICIO DE PALETIZADO (POR PALLET)	DT	TODOS	TODOS	TODOS	\N	15.00	EVENTO	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1625	34	\N	SERVICIO DE PLASTIFICADO (POR PALLET)	DT	TODOS	TODOS	TODOS	\N	15.00	EVENTO	MANUAL	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1626	34	\N	SERVICIO DE ENZUNCHADO (POR PALLET)	DT	TODOS	TODOS	TODOS	\N	15.00	EVENTO	MANUAL	170	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1627	34	\N	REPESAJE EN CONSOLIDADOS (POR DAM O HBL)	DT	TODOS	TODOS	TODOS	\N	57.00	EVENTO	MANUAL	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1628	34	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	80.00	EVENTO	MANUAL	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1629	34	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	26.00	CONTENEDOR	SIEMPRE	200	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1631	34	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	40.00	EVENTO	MANIPULEO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1632	34	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	40.00	EVENTO	CUADRILLA	230	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1633	34	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	51.50	EVENTO	CUADRILLA	240	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1634	34	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	40.00	EVENTO	MONTACARGA	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1635	34	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	40.00	EVENTO	MONTACARGA	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1636	34	782	TRACCION IMO / IQBF	DT	TODOS	IMO	TODOS	\N	80.00	CONTENEDOR	IMO	270	t	f	\N	No incluye segregación IMO	\N	TODOS	TODAS	\N	\N	\N
1637	34	782	TRACCION IMO / IQBF	DT	TODOS	TODOS	TODOS	\N	80.00	CONTENEDOR	IQBF	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1638	34	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	199.50	CONTENEDOR	CONEXION	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1639	34	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	28.50	DIA	CONEXION	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1640	34	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	11.50	DIA	CONEXION	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1568	33	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	369.50	CONTENEDOR	SIEMPRE	10	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1569	33	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	546.50	CONTENEDOR	SIEMPRE	20	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1570	33	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	253.50	CONTENEDOR	SIEMPRE	30	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1571	33	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	402.00	CONTENEDOR	SIEMPRE	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1572	33	968	DERECHO A LA DESCARGA REEFER	DT	APM	RH	40	\N	638.50	CONTENEDOR	SIEMPRE	50	t	f	\N	No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1573	33	784	DERECHO A LA DESCARGA REEFER	DT	DPW	RH	40	\N	425.50	CONTENEDOR	SIEMPRE	60	t	f	\N	No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1574	33	790	VERIFICACION ADICIONAL DE DATOS DPW	DT	DPW	TODOS	20	\N	34.00	CONTENEDOR	DPW	70	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1575	33	790	VERIFICACION ADICIONAL DE DATOS DPW	DT	DPW	TODOS	40	\N	34.50	CONTENEDOR	DPW	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1576	33	774	RECARGO A LA DESCARGA (SUJETO A COMUNICADO)	DT	TODOS	TODOS	TODOS	\N	28.50	CONTENEDOR	SIEMPRE	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1577	33	215	SINI - INSPECCION INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	237.50	EVENTO	SINI	100	t	f	\N	Incluye traslado y 3 h de espera	\N	TODOS	TODAS	\N	\N	\N
1578	33	\N	ESPERA ADICIONAL SINI (POR HORA)	DT	TODOS	TODOS	TODOS	\N	33.50	HORA	MANUAL	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1579	33	\N	TRASEGADO 20	DT	TODOS	TODOS	20	\N	114.00	EVENTO	MANUAL	120	t	f	\N	1 movilización, 1 cuadrilla o 1 h montacargas 2.5 TN, uso de área	\N	TODOS	TODAS	\N	\N	\N
1580	33	\N	TRASEGADO 40	DT	TODOS	TODOS	40	\N	123.50	EVENTO	MANUAL	130	t	f	\N	1 movilización, 1 cuadrilla o 1 h montacargas 2.5 TN, uso de área	\N	TODOS	TODAS	\N	\N	\N
1581	33	774	CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	47.50	CONTENEDOR	MANUAL	140	t	f	\N	Solo cuando Depósito lo comunica	\N	TODOS	TODAS	\N	\N	\N
1582	33	\N	TRAMITE EXTEMPORANEO POR DOCUMENTO DE TRANSPORTE	DT	TODOS	TODOS	TODOS	\N	33.50	BL	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1583	33	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	22.00	CONTENEDOR	SIEMPRE	160	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1584	33	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	28.00	CONTENEDOR	SIEMPRE	170	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1585	33	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	33.50	EVENTO	MANIPULEO	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1586	33	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	33.50	EVENTO	CUADRILLA	190	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1587	33	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	43.00	EVENTO	CUADRILLA	200	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1588	33	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	33.50	EVENTO	MONTACARGA	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1589	33	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	33.50	EVENTO	MONTACARGA	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1590	33	782	TRACCION IMO / IQBF	DT	TODOS	IMO	TODOS	\N	66.50	CONTENEDOR	IMO	230	t	f	\N	No incluye segregación IMO	\N	TODOS	TODAS	\N	\N	\N
1591	33	782	TRACCION IMO / IQBF	DT	TODOS	TODOS	TODOS	\N	66.50	CONTENEDOR	IQBF	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1592	33	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	166.50	CONTENEDOR	CONEXION	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1593	33	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	24.00	DIA	CONEXION	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1594	33	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	9.50	DIA	CONEXION	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1595	33	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	30.50	DIA	ALMACENAJE	280	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1596	33	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	49.50	DIA	ALMACENAJE	290	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1597	33	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	85.50	EVENTO	MANUAL	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1598	33	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	119.00	CONTENEDOR	IMO	310	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1599	33	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	119.00	CONTENEDOR	IMO	320	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1600	33	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	151.00	CONTENEDOR	IMO	330	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1601	33	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	275.50	CONTENEDOR	IMO	340	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1602	33	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	176.00	CONTENEDOR	IMO	350	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1603	33	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	176.00	CONTENEDOR	IMO	360	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1604	33	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	237.50	CONTENEDOR	IMO	370	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1605	33	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	237.50	CONTENEDOR	IMO	380	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1606	33	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	302.00	CONTENEDOR	IMO	390	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1607	33	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	551.00	CONTENEDOR	IMO	400	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1608	33	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	351.50	CONTENEDOR	IMO	410	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1891	38	\N	FORRADO 40	DT	TODOS	TODOS	40	\N	22.00	EVENTO	MANUAL	440	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1609	33	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	351.50	CONTENEDOR	IMO	420	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1656	35	\N	DERECHO AL EMBARQUE	DT	APM	DRY	20	\N	283.50	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1657	35	\N	DERECHO AL EMBARQUE	DT	APM	DRY	40	\N	422.00	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1658	35	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	20	\N	240.50	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1659	35	\N	DERECHO AL EMBARQUE	DT	DPW	DRY	40	\N	380.50	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Incluye embarque, tracción, manipuleos y gastos administrativos	\N	TODOS	TODAS	\N	\N	\N
1660	35	\N	DERECHO AL EMBARQUE REEFER	DT	APM	RH	40	\N	605.00	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Falta el rubro. No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1661	35	\N	DERECHO AL EMBARQUE REEFER	DT	DPW	RH	40	\N	403.00	CONTENEDOR	SIEMPRE	60	t	f	\N	REVISAR: Falta el rubro. No considera días de energía	\N	TODOS	TODAS	\N	\N	\N
1662	35	\N	EMBARQUE REEFER EMPAQUETADO (5 DIAS DE ENERGIA Y MONITOREO)	DT	APM	RH	40	\N	695.00	CONTENEDOR	MANUAL	70	t	f	\N	REVISAR: Alternativa al embarque reefer: incluye 5 días de suministro y monitoreo. Confirmar cuándo aplica	\N	TODOS	TODAS	\N	\N	\N
1641	34	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	36.50	DIA	ALMACENAJE	320	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1642	34	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	59.50	DIA	ALMACENAJE	330	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1643	34	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	102.50	EVENTO	MANUAL	340	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1644	34	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	142.50	CONTENEDOR	IMO	350	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1645	34	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	142.50	CONTENEDOR	IMO	360	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1646	34	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	181.50	CONTENEDOR	IMO	370	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1647	34	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	330.50	CONTENEDOR	IMO	380	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1648	34	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	211.00	CONTENEDOR	IMO	390	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1649	34	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	211.00	CONTENEDOR	IMO	400	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1650	34	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	285.00	CONTENEDOR	IMO	410	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1651	34	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	285.00	CONTENEDOR	IMO	420	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1652	34	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	362.50	CONTENEDOR	IMO	430	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1653	34	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	661.00	CONTENEDOR	IMO	440	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1654	34	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	422.00	CONTENEDOR	IMO	450	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1655	34	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	422.00	CONTENEDOR	IMO	460	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1702	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	421.50	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1703	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	576.50	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1704	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	477.00	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1705	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	648.50	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1706	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	443.00	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1707	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	598.00	CONTENEDOR	SIEMPRE	60	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1708	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	498.50	CONTENEDOR	SIEMPRE	70	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1709	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	670.00	CONTENEDOR	SIEMPRE	80	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1710	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	443.00	CONTENEDOR	SIEMPRE	90	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1711	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	598.00	CONTENEDOR	SIEMPRE	100	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1712	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	498.50	CONTENEDOR	SIEMPRE	110	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1701	35	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	333.00	CONTENEDOR	IMO	460	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1892	38	\N	ETIQUETADO	DT	TODOS	TODOS	TODOS	\N	6.00	EVENTO	MANUAL	450	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1713	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	670.00	CONTENEDOR	SIEMPRE	120	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1714	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	459.00	CONTENEDOR	SIEMPRE	130	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1715	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	609.00	CONTENEDOR	SIEMPRE	140	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1716	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	511.50	CONTENEDOR	SIEMPRE	150	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1717	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	678.50	CONTENEDOR	SIEMPRE	160	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1718	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	480.50	CONTENEDOR	SIEMPRE	170	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1663	35	\N	EMBARQUE REEFER EMPAQUETADO (5 DIAS DE ENERGIA Y MONITOREO)	DT	DPW	RH	40	\N	493.00	CONTENEDOR	MANUAL	80	t	f	\N	REVISAR: Alternativa al embarque reefer: incluye 5 días de suministro y monitoreo. Confirmar cuándo aplica	\N	TODOS	TODAS	\N	\N	\N
1664	35	774	RECARGO AL EMBARQUE (SUJETO A COMUNICADO)	DT	TODOS	TODOS	TODOS	\N	27.00	CONTENEDOR	SIEMPRE	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1665	35	\N	CUADRILLA ESPECIAL GRANOS Y CAFE 20 (TURNO 4 H)	DT	TODOS	TODOS	20	\N	108.00	EVENTO	MANUAL	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1666	35	\N	CUADRILLA ESPECIAL GRANOS Y CAFE 40 (TURNO 4 H)	DT	TODOS	TODOS	40	\N	126.00	EVENTO	MANUAL	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1667	35	\N	PRECINTADO	DT	TODOS	TODOS	TODOS	\N	13.50	EVENTO	MANUAL	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1668	35	\N	LLENADO (1 MOVILIZACION, 1 CUADRILLA O 1 H MONTACARGAS, USO DE AREA)	DT	TODOS	TODOS	TODOS	\N	117.00	EVENTO	MANUAL	130	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1669	35	\N	PALLET CERTIFICADO	DT	TODOS	TODOS	TODOS	\N	27.00	EVENTO	MANUAL	140	t	f	\N	Por pallet; pedir con 3 días de anticipación	\N	TODOS	TODAS	\N	\N	\N
1670	35	\N	SERVICIO DE PALETIZADO (POR PALLET)	DT	TODOS	TODOS	TODOS	\N	11.50	EVENTO	MANUAL	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1671	35	\N	SERVICIO DE PLASTIFICADO (POR PALLET)	DT	TODOS	TODOS	TODOS	\N	11.50	EVENTO	MANUAL	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1672	35	\N	SERVICIO DE ENZUNCHADO (POR PALLET)	DT	TODOS	TODOS	TODOS	\N	11.50	EVENTO	MANUAL	170	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1673	35	\N	REPESAJE EN CONSOLIDADOS (POR DAM O HBL)	DT	TODOS	TODOS	TODOS	\N	45.00	EVENTO	MANUAL	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1674	35	\N	ROLEO	DT	TODOS	TODOS	TODOS	\N	63.00	EVENTO	MANUAL	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1675	35	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	20.50	CONTENEDOR	SIEMPRE	200	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1676	35	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	26.50	CONTENEDOR	SIEMPRE	210	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1677	35	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	31.50	EVENTO	MANIPULEO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1678	35	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	31.50	EVENTO	CUADRILLA	230	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1679	35	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	40.50	EVENTO	CUADRILLA	240	t	f	\N	Bulto menor a 25 kg (no hay tarifa para bultos mayores)	\N	TODOS	TODAS	\N	\N	\N
1680	35	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	31.50	EVENTO	MONTACARGA	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1681	35	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	31.50	EVENTO	MONTACARGA	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1682	35	782	TRACCION IMO / IQBF	DT	TODOS	IMO	TODOS	\N	63.00	CONTENEDOR	IMO	270	t	f	\N	No incluye segregación IMO	\N	TODOS	TODAS	\N	\N	\N
1683	35	782	TRACCION IMO / IQBF	DT	TODOS	TODOS	TODOS	\N	63.00	CONTENEDOR	IQBF	280	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1684	35	787	RECEPCION CONT. REEFER	DT	DPW	RH	TODOS	\N	157.50	CONTENEDOR	CONEXION	290	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1685	35	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	22.50	DIA	CONEXION	300	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1686	35	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	9.00	DIA	CONEXION	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1687	35	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	29.00	DIA	ALMACENAJE	320	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1688	35	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	47.00	DIA	ALMACENAJE	330	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1689	35	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	81.00	EVENTO	MANUAL	340	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1690	35	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	112.50	CONTENEDOR	IMO	350	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1691	35	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	112.50	CONTENEDOR	IMO	360	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1692	35	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	143.00	CONTENEDOR	IMO	370	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1693	35	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	261.00	CONTENEDOR	IMO	380	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1694	35	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	166.50	CONTENEDOR	IMO	390	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1695	35	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	166.50	CONTENEDOR	IMO	400	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1696	35	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	225.00	CONTENEDOR	IMO	410	t	f	\N	REVISAR: Referente APM por TEU: Clase 1 $270.40; Clase 5.2/6/6.2/7 $125. El grupo A junta ambas: se cargó $125 (Clase 1 es excepcional)	\N	TODOS	TODAS	\N	\N	\N
1697	35	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	225.00	CONTENEDOR	IMO	420	t	f	\N	Referente por TEU (Clase 9)	\N	TODOS	TODAS	\N	\N	\N
1698	35	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	286.00	CONTENEDOR	IMO	430	t	f	\N	Referente por TEU (demás IMO)	\N	TODOS	TODAS	\N	\N	\N
1699	35	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	522.00	CONTENEDOR	IMO	440	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1700	35	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	333.00	CONTENEDOR	IMO	450	t	f	\N	Referente por TEU	\N	TODOS	TODAS	\N	\N	\N
1893	38	\N	REPESAJE	DT	TODOS	TODOS	TODOS	\N	48.00	EVENTO	MANUAL	460	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1775	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	369.00	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1776	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	521.00	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1777	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	416.50	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1778	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	563.50	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1779	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	369.00	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1780	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	521.00	CONTENEDOR	SIEMPRE	60	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1719	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	635.50	CONTENEDOR	SIEMPRE	180	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1720	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	536.00	CONTENEDOR	SIEMPRE	190	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1721	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	707.50	CONTENEDOR	SIEMPRE	200	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1722	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	480.50	CONTENEDOR	SIEMPRE	210	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1723	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	635.50	CONTENEDOR	SIEMPRE	220	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1724	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	536.00	CONTENEDOR	SIEMPRE	230	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1725	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	707.50	CONTENEDOR	SIEMPRE	240	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1726	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	480.50	CONTENEDOR	SIEMPRE	250	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1727	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	635.50	CONTENEDOR	SIEMPRE	260	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1728	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	536.00	CONTENEDOR	SIEMPRE	270	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1729	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	707.50	CONTENEDOR	SIEMPRE	280	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1730	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	508.50	CONTENEDOR	SIEMPRE	290	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1731	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	663.50	CONTENEDOR	SIEMPRE	300	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1732	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	564.00	CONTENEDOR	SIEMPRE	310	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1733	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	735.00	CONTENEDOR	SIEMPRE	320	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1734	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	508.50	CONTENEDOR	SIEMPRE	330	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1735	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	663.50	CONTENEDOR	SIEMPRE	340	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1736	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	564.00	CONTENEDOR	SIEMPRE	350	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1848	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	415.50	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1737	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	735.00	CONTENEDOR	SIEMPRE	360	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1738	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	508.50	CONTENEDOR	SIEMPRE	370	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1739	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	663.50	CONTENEDOR	SIEMPRE	380	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1740	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	564.00	CONTENEDOR	SIEMPRE	390	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1741	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	735.00	CONTENEDOR	SIEMPRE	400	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1742	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	529.50	CONTENEDOR	SIEMPRE	410	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1743	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	685.00	CONTENEDOR	SIEMPRE	420	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1744	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	585.50	CONTENEDOR	SIEMPRE	430	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1745	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	756.50	CONTENEDOR	SIEMPRE	440	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1746	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	529.50	CONTENEDOR	SIEMPRE	450	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1747	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	685.00	CONTENEDOR	SIEMPRE	460	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1748	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	585.50	CONTENEDOR	SIEMPRE	470	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1749	36	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	756.50	CONTENEDOR	SIEMPRE	480	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1750	36	\N	DESCUENTO PROMOCION APM 40	DT	APM	TODOS	40	\N	0.00	CONTENEDOR	MANUAL	490	t	f	\N	REVISAR: Descuento USD 96.70 en APM 40 mientras dure la promoción del puerto: no se puede cargar en negativo, aplicar en la factura	\N	TODOS	TODAS	\N	\N	\N
1751	36	774	RECARGO POR CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	32.00	CONTENEDOR	SIEMPRE	500	t	f	\N	Copeinca / P. Hayduk	\N	TODOS	TODAS	\N	\N	\N
1752	36	400	RECARGO POR INCREMENTO DE COMBUSTIBLE	DT	TODOS	TODOS	TODOS	\N	16.00	CONTENEDOR	SIEMPRE	510	t	f	\N	Se retira cuando el galón (Petroperú) vuelva al nivel de feb-2026	\N	TODOS	TODAS	\N	\N	\N
1753	36	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	24.50	CONTENEDOR	SIEMPRE	520	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1754	36	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	30.00	CONTENEDOR	SIEMPRE	530	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1755	36	944	MOVILIZACION 20	DT	TODOS	TODOS	20	\N	37.50	EVENTO	MANIPULEO	540	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1756	36	944	MOVILIZACION 40	DT	TODOS	TODOS	40	\N	48.00	EVENTO	MANIPULEO	550	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1757	36	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	48.00	EVENTO	CUADRILLA	560	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1758	36	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	59.00	EVENTO	CUADRILLA	570	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1759	36	835	EST/DES - MONTACARGAS 3TM	DT	TODOS	TODOS	TODOS	\N	37.50	EVENTO	MONTACARGA	580	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
1760	36	\N	MONTACARGAS 5TM (POR HORA, MINIMO 6 H)	DT	TODOS	TODOS	TODOS	\N	43.00	HORA	MANUAL	590	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1761	36	\N	SERVICIO EXTRAORDINARIO L-V DESDE 21:00 / SAB DESDE 18:00	DT	TODOS	TODOS	TODOS	\N	29.00	EVENTO	MANUAL	600	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1762	36	\N	SERVICIO EXTRAORDINARIO DOMINGO Y FERIADO	DT	TODOS	TODOS	TODOS	\N	35.50	EVENTO	MANUAL	610	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1763	36	\N	FORRADO 20	DT	TODOS	TODOS	20	\N	23.50	EVENTO	MANUAL	620	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1764	36	\N	FORRADO 40	DT	TODOS	TODOS	40	\N	24.50	EVENTO	MANUAL	630	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1765	36	\N	ETIQUETADO	DT	TODOS	TODOS	TODOS	\N	6.50	EVENTO	MANUAL	640	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1766	36	\N	REPESAJE	DT	TODOS	TODOS	TODOS	\N	53.50	EVENTO	MANUAL	650	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1767	36	\N	ARRUMADO (RETIRO EN FECHA DISTINTA AL LLENADO)	DT	TODOS	TODOS	TODOS	\N	128.50	EVENTO	MANUAL	660	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1768	36	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	27.00	DIA	CONEXION	670	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1769	36	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	16.00	DIA	CONEXION	680	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1770	36	\N	FALSO EMBARQUE (TRASLADO A PUERTO)	DT	TODOS	TODOS	TODOS	\N	96.50	EVENTO	MANUAL	690	t	f	\N	No incluye manipuleos de despacho y recepción	\N	TODOS	TODAS	\N	\N	\N
1771	36	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	96.50	EVENTO	MANUAL	700	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1772	36	\N	PRECINTO DE LINEA HALO	DT	TODOS	TODOS	TODOS	\N	5.50	EVENTO	MANUAL	710	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1773	36	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	34.00	DIA	ALMACENAJE	720	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1774	36	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	55.50	DIA	ALMACENAJE	730	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1824	37	774	RECARGO POR CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	28.00	CONTENEDOR	SIEMPRE	500	t	f	\N	Copeinca / P. Hayduk	\N	TODOS	TODAS	\N	\N	\N
1849	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	534.50	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1850	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	439.50	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	CMA	\N	\N	\N
1851	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	558.50	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	CMA	\N	\N	\N
1852	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	439.50	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	ONE	\N	\N	\N
1853	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	558.50	CONTENEDOR	SIEMPRE	60	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	ONE	\N	\N	\N
1854	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	439.50	CONTENEDOR	SIEMPRE	70	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	EVERGREEN	\N	\N	\N
1855	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	558.50	CONTENEDOR	SIEMPRE	80	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	EVERGREEN	\N	\N	\N
1856	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	439.50	CONTENEDOR	SIEMPRE	90	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	ZIM	\N	\N	\N
1857	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	558.50	CONTENEDOR	SIEMPRE	100	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	ZIM	\N	\N	\N
1858	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	110	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MSC	\N	\N	\N
1781	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	416.50	CONTENEDOR	SIEMPRE	70	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1782	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	563.50	CONTENEDOR	SIEMPRE	80	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	EVERGREEN	\N	\N	\N
1783	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	388.00	CONTENEDOR	SIEMPRE	90	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1784	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	539.50	CONTENEDOR	SIEMPRE	100	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1785	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	433.50	CONTENEDOR	SIEMPRE	110	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1786	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	582.00	CONTENEDOR	SIEMPRE	120	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ONE	\N	\N	\N
1787	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	402.00	CONTENEDOR	SIEMPRE	130	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1788	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	548.50	CONTENEDOR	SIEMPRE	140	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1789	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	444.50	CONTENEDOR	SIEMPRE	150	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1790	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	589.50	CONTENEDOR	SIEMPRE	160	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	CMA	\N	\N	\N
1791	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	420.50	CONTENEDOR	SIEMPRE	170	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1792	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	572.00	CONTENEDOR	SIEMPRE	180	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1793	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	466.00	CONTENEDOR	SIEMPRE	190	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1794	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	614.50	CONTENEDOR	SIEMPRE	200	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	COSCO	\N	\N	\N
1795	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	420.50	CONTENEDOR	SIEMPRE	210	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1796	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	572.00	CONTENEDOR	SIEMPRE	220	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1797	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	466.00	CONTENEDOR	SIEMPRE	230	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1798	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	614.50	CONTENEDOR	SIEMPRE	240	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	YANG MING	\N	\N	\N
1799	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	420.50	CONTENEDOR	SIEMPRE	250	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1800	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	572.00	CONTENEDOR	SIEMPRE	260	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1801	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	466.00	CONTENEDOR	SIEMPRE	270	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1802	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	614.50	CONTENEDOR	SIEMPRE	280	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	WAN HAI	\N	\N	\N
1803	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	444.50	CONTENEDOR	SIEMPRE	290	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1804	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	596.00	CONTENEDOR	SIEMPRE	300	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1805	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	490.00	CONTENEDOR	SIEMPRE	310	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1806	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	639.00	CONTENEDOR	SIEMPRE	320	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	PIL	\N	\N	\N
1807	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	444.50	CONTENEDOR	SIEMPRE	330	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1808	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	596.00	CONTENEDOR	SIEMPRE	340	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1809	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	490.00	CONTENEDOR	SIEMPRE	350	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1810	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	639.00	CONTENEDOR	SIEMPRE	360	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	ZIM	\N	\N	\N
1811	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	444.50	CONTENEDOR	SIEMPRE	370	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1812	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	596.00	CONTENEDOR	SIEMPRE	380	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1813	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	490.00	CONTENEDOR	SIEMPRE	390	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1814	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	639.00	CONTENEDOR	SIEMPRE	400	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MSC	\N	\N	\N
1815	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	463.00	CONTENEDOR	SIEMPRE	410	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1816	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	614.50	CONTENEDOR	SIEMPRE	420	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1817	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	508.50	CONTENEDOR	SIEMPRE	430	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1818	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	657.50	CONTENEDOR	SIEMPRE	440	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	HMM	\N	\N	\N
1819	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	20	\N	463.00	CONTENEDOR	SIEMPRE	450	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1820	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	DPW	TODOS	40	\N	614.50	CONTENEDOR	SIEMPRE	460	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1821	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	20	\N	508.50	CONTENEDOR	SIEMPRE	470	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1822	37	\N	SERVICIO INTEGRAL DE EXPORTACION - HARINA EN SACOS	DT	APM	TODOS	40	\N	657.50	CONTENEDOR	SIEMPRE	480	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera; incluye embarque, tracción, uso de instalaciones, gastos administrativos, traslado de vacío y gate out	\N	TODOS	MAERSK	\N	\N	\N
1823	37	\N	DESCUENTO PROMOCION APM 40	DT	APM	TODOS	40	\N	0.00	CONTENEDOR	MANUAL	490	t	f	\N	REVISAR: Descuento USD 96.70 en APM 40 mientras dure la promoción del puerto: no se puede cargar en negativo, aplicar en la factura	\N	TODOS	TODAS	\N	\N	\N
1825	37	400	RECARGO POR INCREMENTO DE COMBUSTIBLE	DT	TODOS	TODOS	TODOS	\N	14.00	CONTENEDOR	SIEMPRE	510	t	f	\N	Se retira cuando el galón (Petroperú) vuelva al nivel de feb-2026	\N	TODOS	TODAS	\N	\N	\N
1826	37	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	21.50	CONTENEDOR	SIEMPRE	520	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1827	37	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	26.00	CONTENEDOR	SIEMPRE	530	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1828	37	944	MOVILIZACION 20	DT	TODOS	TODOS	20	\N	32.50	EVENTO	MANIPULEO	540	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1829	37	944	MOVILIZACION 40	DT	TODOS	TODOS	40	\N	42.00	EVENTO	MANIPULEO	550	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1830	37	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	42.00	EVENTO	CUADRILLA	560	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1831	37	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	51.00	EVENTO	CUADRILLA	570	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1832	37	835	EST/DES - MONTACARGAS 3TM	DT	TODOS	TODOS	TODOS	\N	32.50	EVENTO	MONTACARGA	580	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
1833	37	\N	MONTACARGAS 5TM (POR HORA, MINIMO 6 H)	DT	TODOS	TODOS	TODOS	\N	37.00	HORA	MANUAL	590	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1834	37	\N	SERVICIO EXTRAORDINARIO L-V DESDE 21:00 / SAB DESDE 18:00	DT	TODOS	TODOS	TODOS	\N	25.00	EVENTO	MANUAL	600	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1835	37	\N	SERVICIO EXTRAORDINARIO DOMINGO Y FERIADO	DT	TODOS	TODOS	TODOS	\N	30.50	EVENTO	MANUAL	610	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1836	37	\N	FORRADO 20	DT	TODOS	TODOS	20	\N	20.50	EVENTO	MANUAL	620	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1837	37	\N	FORRADO 40	DT	TODOS	TODOS	40	\N	21.50	EVENTO	MANUAL	630	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1838	37	\N	ETIQUETADO	DT	TODOS	TODOS	TODOS	\N	5.50	EVENTO	MANUAL	640	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1839	37	\N	REPESAJE	DT	TODOS	TODOS	TODOS	\N	46.50	EVENTO	MANUAL	650	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1840	37	\N	ARRUMADO (RETIRO EN FECHA DISTINTA AL LLENADO)	DT	TODOS	TODOS	TODOS	\N	111.50	EVENTO	MANUAL	660	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1841	37	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	23.50	DIA	CONEXION	670	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1842	37	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	14.00	DIA	CONEXION	680	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1843	37	\N	FALSO EMBARQUE (TRASLADO A PUERTO)	DT	TODOS	TODOS	TODOS	\N	83.50	EVENTO	MANUAL	690	t	f	\N	No incluye manipuleos de despacho y recepción	\N	TODOS	TODAS	\N	\N	\N
1844	37	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	83.50	EVENTO	MANUAL	700	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1845	37	\N	PRECINTO DE LINEA HALO	DT	TODOS	TODOS	TODOS	\N	4.50	EVENTO	MANUAL	710	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1846	37	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	30.00	DIA	ALMACENAJE	720	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1847	37	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	48.50	DIA	ALMACENAJE	730	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1902	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	723.50	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Falta el rubro de embarque. En septiembre DPW sube de $433/$458 a $646/$674 mientras el resto solo +$3: posible error del PDF, confirmar. Precio por naviera	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1903	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	624.00	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	HAPAG LLOYD	\N	\N	\N
1904	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	723.50	CONTENEDOR	SIEMPRE	30	t	f	\N	REVISAR: Falta el rubro de embarque. En septiembre DPW sube de $433/$458 a $646/$674 mientras el resto solo +$3: posible error del PDF, confirmar. Precio por naviera	\N	TODOS	EVERGREEN	\N	\N	\N
1905	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	624.00	CONTENEDOR	SIEMPRE	40	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	EVERGREEN	\N	\N	\N
1906	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	755.00	CONTENEDOR	SIEMPRE	50	t	f	\N	REVISAR: Falta el rubro de embarque. En septiembre DPW sube de $433/$458 a $646/$674 mientras el resto solo +$3: posible error del PDF, confirmar. Precio por naviera	\N	TODOS	CMA	\N	\N	\N
1907	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	652.00	CONTENEDOR	SIEMPRE	60	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	CMA	\N	\N	\N
1908	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	755.00	CONTENEDOR	SIEMPRE	70	t	f	\N	REVISAR: Falta el rubro de embarque. En septiembre DPW sube de $433/$458 a $646/$674 mientras el resto solo +$3: posible error del PDF, confirmar. Precio por naviera	\N	TODOS	ONE	\N	\N	\N
1909	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	652.00	CONTENEDOR	SIEMPRE	80	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	ONE	\N	\N	\N
1910	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	755.00	CONTENEDOR	SIEMPRE	90	t	f	\N	REVISAR: Falta el rubro de embarque. En septiembre DPW sube de $433/$458 a $646/$674 mientras el resto solo +$3: posible error del PDF, confirmar. Precio por naviera	\N	TODOS	ZIM	\N	\N	\N
1911	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	652.00	CONTENEDOR	SIEMPRE	100	t	f	\N	REVISAR: Falta el rubro de embarque. Precio por naviera	\N	TODOS	ZIM	\N	\N	\N
1912	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	110	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MSC	\N	\N	\N
1913	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	120	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MSC	\N	\N	\N
1914	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	130	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MAERSK	\N	\N	\N
1915	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	140	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MAERSK	\N	\N	\N
1916	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	150	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	COSCO	\N	\N	\N
1917	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	160	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	COSCO	\N	\N	\N
1918	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	170	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	WAN HAI	\N	\N	\N
1919	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	180	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	WAN HAI	\N	\N	\N
1920	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	190	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	PIL	\N	\N	\N
1890	38	\N	FORRADO 20	DT	TODOS	TODOS	20	\N	21.00	EVENTO	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1921	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	200	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	PIL	\N	\N	\N
1922	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	210	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	SEABOARD	\N	\N	\N
1923	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	220	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	SEABOARD	\N	\N	\N
1924	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	230	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	YANG MING	\N	\N	\N
1925	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	240	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	YANG MING	\N	\N	\N
1926	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	250	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	HMM	\N	\N	\N
1927	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	260	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	HMM	\N	\N	\N
1928	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	270	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	OOCL	\N	\N	\N
1929	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	280	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	OOCL	\N	\N	\N
1930	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	594.50	CONTENEDOR	SIEMPRE	290	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	KING OCEAN	\N	\N	\N
1859	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	120	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MSC	\N	\N	\N
1860	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	130	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MAERSK	\N	\N	\N
1861	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	140	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	MAERSK	\N	\N	\N
1862	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	150	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	COSCO	\N	\N	\N
1863	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	160	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	COSCO	\N	\N	\N
1864	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	170	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	WAN HAI	\N	\N	\N
1865	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	180	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	WAN HAI	\N	\N	\N
1866	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	190	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	PIL	\N	\N	\N
1867	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	200	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	PIL	\N	\N	\N
1868	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	210	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	SEABOARD	\N	\N	\N
1869	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	220	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	SEABOARD	\N	\N	\N
1870	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	230	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	YANG MING	\N	\N	\N
1871	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	240	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	YANG MING	\N	\N	\N
1872	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	250	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	HMM	\N	\N	\N
1873	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	260	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	HMM	\N	\N	\N
1874	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	270	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	OOCL	\N	\N	\N
1875	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	280	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	OOCL	\N	\N	\N
1876	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	DPW	TODOS	20	\N	507.00	CONTENEDOR	SIEMPRE	290	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	KING OCEAN	\N	\N	\N
1877	38	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	589.50	CONTENEDOR	SIEMPRE	300	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	KING OCEAN	\N	\N	\N
1878	38	774	RECARGO POR CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	29.00	CONTENEDOR	SIEMPRE	310	t	f	\N	Copeinca / P. Hayduk	\N	TODOS	TODAS	\N	\N	\N
1879	38	400	RECARGO POR INCREMENTO DE COMBUSTIBLE	DT	TODOS	TODOS	TODOS	\N	14.50	CONTENEDOR	SIEMPRE	320	t	f	\N	Se retira cuando el galón (Petroperú) vuelva al nivel de feb-2026	\N	TODOS	TODAS	\N	\N	\N
1880	38	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	22.00	CONTENEDOR	SIEMPRE	330	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1881	38	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	27.00	CONTENEDOR	SIEMPRE	340	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1882	38	944	MOVILIZACION 20	DT	TODOS	TODOS	20	\N	33.50	EVENTO	MANIPULEO	350	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1883	38	944	MOVILIZACION 40	DT	TODOS	TODOS	40	\N	43.00	EVENTO	MANIPULEO	360	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1884	38	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	43.00	EVENTO	CUADRILLA	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1885	38	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	53.00	EVENTO	CUADRILLA	380	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1886	38	835	EST/DES - MONTACARGAS 3TM	DT	TODOS	TODOS	TODOS	\N	33.50	EVENTO	MONTACARGA	390	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
1887	38	\N	MONTACARGAS 5TM (POR HORA, MINIMO 6 H)	DT	TODOS	TODOS	TODOS	\N	38.50	HORA	MANUAL	400	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1888	38	\N	SERVICIO EXTRAORDINARIO L-V DESDE 21:00 / SAB DESDE 18:00	DT	TODOS	TODOS	TODOS	\N	26.00	EVENTO	MANUAL	410	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1889	38	\N	SERVICIO EXTRAORDINARIO DOMINGO Y FERIADO	DT	TODOS	TODOS	TODOS	\N	31.50	EVENTO	MANUAL	420	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1894	38	\N	ARRUMADO (RETIRO EN FECHA DISTINTA AL LLENADO)	DT	TODOS	TODOS	TODOS	\N	115.00	EVENTO	MANUAL	470	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1895	38	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	24.00	DIA	CONEXION	480	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1896	38	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	14.50	DIA	CONEXION	490	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1897	38	\N	FALSO EMBARQUE (TRASLADO A PUERTO)	DT	TODOS	TODOS	TODOS	\N	86.50	EVENTO	MANUAL	500	t	f	\N	No incluye manipuleos de despacho y recepción	\N	TODOS	TODAS	\N	\N	\N
1898	38	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	86.50	EVENTO	MANUAL	510	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1899	38	\N	PRECINTO DE LINEA HALO	DT	TODOS	TODOS	TODOS	\N	5.00	EVENTO	MANUAL	520	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1900	38	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	30.50	DIA	ALMACENAJE	530	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1901	38	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	50.00	DIA	ALMACENAJE	540	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1931	39	\N	SERVICIO INTEGRAL DE EXPORTACION - ACEITE (FLEXITANK)	DT	APM	TODOS	20	\N	687.50	CONTENEDOR	SIEMPRE	300	t	f	\N	REVISAR: Falta el rubro de embarque. "Resto de líneas"	\N	TODOS	KING OCEAN	\N	\N	\N
1932	39	774	RECARGO POR CONGESTION PORTUARIA	DT	TODOS	TODOS	TODOS	\N	33.50	CONTENEDOR	SIEMPRE	310	t	f	\N	Copeinca / P. Hayduk	\N	TODOS	TODAS	\N	\N	\N
1933	39	400	RECARGO POR INCREMENTO DE COMBUSTIBLE	DT	TODOS	TODOS	TODOS	\N	17.00	CONTENEDOR	SIEMPRE	320	t	f	\N	Se retira cuando el galón (Petroperú) vuelva al nivel de feb-2026	\N	TODOS	TODAS	\N	\N	\N
1934	39	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	26.00	CONTENEDOR	SIEMPRE	330	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1935	39	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	31.50	CONTENEDOR	SIEMPRE	340	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
1936	39	944	MOVILIZACION 20	DT	TODOS	TODOS	20	\N	39.00	EVENTO	MANIPULEO	350	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1937	39	944	MOVILIZACION 40	DT	TODOS	TODOS	40	\N	50.50	EVENTO	MANIPULEO	360	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1938	39	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	50.50	EVENTO	CUADRILLA	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1939	39	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	61.50	EVENTO	CUADRILLA	380	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1940	39	835	EST/DES - MONTACARGAS 3TM	DT	TODOS	TODOS	TODOS	\N	39.00	EVENTO	MONTACARGA	390	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
1941	39	\N	MONTACARGAS 5TM (POR HORA, MINIMO 6 H)	DT	TODOS	TODOS	TODOS	\N	45.00	HORA	MANUAL	400	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1942	39	\N	SERVICIO EXTRAORDINARIO L-V DESDE 21:00 / SAB DESDE 18:00	DT	TODOS	TODOS	TODOS	\N	30.00	EVENTO	MANUAL	410	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1943	39	\N	SERVICIO EXTRAORDINARIO DOMINGO Y FERIADO	DT	TODOS	TODOS	TODOS	\N	37.00	EVENTO	MANUAL	420	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1944	39	\N	FORRADO 20	DT	TODOS	TODOS	20	\N	24.50	EVENTO	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1945	39	\N	FORRADO 40	DT	TODOS	TODOS	40	\N	26.00	EVENTO	MANUAL	440	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1946	39	\N	ETIQUETADO	DT	TODOS	TODOS	TODOS	\N	6.50	EVENTO	MANUAL	450	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1947	39	\N	REPESAJE	DT	TODOS	TODOS	TODOS	\N	56.00	EVENTO	MANUAL	460	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1948	39	\N	ARRUMADO (RETIRO EN FECHA DISTINTA AL LLENADO)	DT	TODOS	TODOS	TODOS	\N	134.50	EVENTO	MANUAL	470	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1949	39	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	28.00	DIA	CONEXION	480	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1950	39	108	CONTROL Y MONITOREO RH	DT	TODOS	RH	TODOS	\N	17.00	DIA	CONEXION	490	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1951	39	\N	FALSO EMBARQUE (TRASLADO A PUERTO)	DT	TODOS	TODOS	TODOS	\N	101.00	EVENTO	MANUAL	500	t	f	\N	No incluye manipuleos de despacho y recepción	\N	TODOS	TODAS	\N	\N	\N
1952	39	\N	TRASLADO DE CONTENEDOR VACIO	DT	TODOS	TODOS	TODOS	\N	101.00	EVENTO	MANUAL	510	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1953	39	\N	PRECINTO DE LINEA HALO	DT	TODOS	TODOS	TODOS	\N	5.50	EVENTO	MANUAL	520	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1954	39	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	36.00	DIA	ALMACENAJE	530	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
1955	39	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	58.00	DIA	ALMACENAJE	540	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2039	42	783	DERECHO A LA DESCARGA	DT	DPW	DRY	20	\N	297.50	CONTENEDOR	SIEMPRE	10	t	f	\N	Incluye verificación de datos, tracción, manipuleos y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
2040	42	784	DERECHO A LA DESCARGA	DT	DPW	DRY	40	\N	437.50	CONTENEDOR	SIEMPRE	20	t	f	\N	Incluye verificación de datos, tracción, manipuleos y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
2041	42	967	DERECHO A LA DESCARGA	DT	APM	DRY	20	\N	368.00	CONTENEDOR	SIEMPRE	30	t	f	\N	Incluye verificación de datos, tracción, manipuleos y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
2042	42	968	DERECHO A LA DESCARGA	DT	APM	DRY	40	\N	533.00	CONTENEDOR	SIEMPRE	40	t	f	\N	Incluye verificación de datos, tracción, manipuleos y 30 días libres	\N	TODOS	TODAS	\N	\N	\N
2043	42	784	DERECHO A LA DESCARGA REEFER	DT	DPW	RH	40	\N	671.00	CONTENEDOR	SIEMPRE	50	t	f	\N	Incluye 5 días de conexión, recepción y recargo de carga refrigerada	\N	TODOS	TODAS	\N	\N	\N
2044	42	968	DERECHO A LA DESCARGA REEFER	DT	APM	RH	40	\N	632.00	CONTENEDOR	SIEMPRE	60	t	f	\N	Incluye 5 días de conexión, recepción y recargo de carga refrigerada	\N	TODOS	TODAS	\N	\N	\N
2045	42	805	SUMINISTRO DE ENERGIA RH	DT	TODOS	RH	TODOS	\N	34.50	DIA	CONEXION	70	t	f	\N	Los 5 primeros días de conexión están incluidos en la descarga	\N	TODOS	TODAS	DIAS	6	\N
2046	42	787	RECEPCION CONT. REEFER (PUERTO DPW)	DT	DPW	RH	TODOS	\N	150.50	CONTENEDOR	MANUAL	80	t	f	\N	REVISAR: Figura en recargos portuarios, pero la descarga reefer dice que incluye la recepción: no se cobra automático	\N	TODOS	TODAS	\N	\N	\N
2047	42	790	VERIFICACION ADICIONAL DE DATOS DPW	DT	DPW	RH	TODOS	\N	30.00	CONTENEDOR	DPW	90	t	f	\N	REVISAR: Recargo portuario de la cotización reefer; la tarifa DRY dice que la descarga ya incluye la verificación	\N	TODOS	TODAS	\N	\N	\N
2048	42	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 20	DT	APM	TODOS	20	\N	293.50	CONTENEDOR	MANUAL	100	t	f	\N	Solo OT y FR	\N	TODOS	TODAS	\N	\N	\N
2049	42	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) APM 40	DT	APM	TODOS	40	\N	480.00	CONTENEDOR	MANUAL	110	t	f	\N	Solo OT y FR	\N	TODOS	TODAS	\N	\N	\N
2050	42	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 20	DT	DPW	TODOS	20	\N	198.00	CONTENEDOR	MANUAL	120	t	f	\N	Solo OT y FR	\N	TODOS	TODAS	\N	\N	\N
2051	42	\N	MANIPULEO Y TRACCION CARGA SOBREDIMENSIONADA (OOG) DPW 40	DT	DPW	TODOS	40	\N	196.00	CONTENEDOR	MANUAL	130	t	f	\N	Solo OT y FR	\N	TODOS	TODAS	\N	\N	\N
2052	42	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	A	234.00	CONTENEDOR	IMO	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2053	42	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	A	468.00	CONTENEDOR	IMO	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2054	42	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	B	108.50	CONTENEDOR	IMO	160	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2055	42	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	B	216.50	CONTENEDOR	IMO	170	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2056	42	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	20	C	138.00	CONTENEDOR	IMO	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2057	42	792	SEGREGACION CARGA PELIGROSA	DT	APM	IMO	40	C	276.00	CONTENEDOR	IMO	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2058	42	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	A	250.00	CONTENEDOR	IMO	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2059	42	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	A	491.00	CONTENEDOR	IMO	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2060	42	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	B	160.00	CONTENEDOR	IMO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2061	42	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	B	209.50	CONTENEDOR	IMO	230	t	f	\N	REVISAR: DPW grupo B: 40 pies ($243.60) es menor que el doble de 20 ($185.80); confirmar	\N	TODOS	TODAS	\N	\N	\N
2062	42	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	20	C	168.00	CONTENEDOR	IMO	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2063	42	792	SEGREGACION CARGA PELIGROSA	DT	DPW	IMO	40	C	284.50	CONTENEDOR	IMO	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2064	42	\N	ALQUILER DE CONTENEDOR VACIO (MES/FRACCION, INCLUYE MONITOREO)	DT	TODOS	TODOS	TODOS	\N	292.50	EVENTO	MANUAL	260	t	f	\N	REVISAR: En el PDF los montos del depósito simple están desalineados: se asumió alquiler $340, tracción devolución $90, apertura y vaciado $120	\N	TODOS	TODAS	\N	\N	\N
2065	42	\N	TRACCION DEVOLUCION DE VACIO	DT	TODOS	TODOS	TODOS	\N	77.50	EVENTO	MANUAL	270	t	f	\N	REVISAR: Monto desalineado en el PDF	\N	TODOS	TODAS	\N	\N	\N
2066	42	\N	APERTURA Y VACIADO	DT	TODOS	TODOS	TODOS	\N	103.00	EVENTO	MANUAL	280	t	f	\N	REVISAR: Monto desalineado en el PDF	\N	TODOS	TODAS	\N	\N	\N
2067	42	144	ALTO CUBICAJE	DT	APM	TODOS	40	\N	20.00	CONTENEDOR	SIEMPRE	290	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
2068	42	144	ALTO CUBICAJE	DT	DPW	TODOS	40	\N	25.50	CONTENEDOR	SIEMPRE	300	t	f	\N	REVISAR: La cotización reefer lista DPW HC $29.70 arriba y $28.20 en recargos portuarios: se cargó $29.70	\N	HC	TODAS	\N	\N	\N
2069	42	215	SINI - INSPECCION INTRUSIVA	DT	TODOS	TODOS	TODOS	\N	155.00	EVENTO	SINI	310	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2070	42	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	TODOS	TODOS	TODOS	\N	30.00	EVENTO	MANIPULEO	320	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2071	42	830	EST/DESES CONT 20 - CUADRILLA	DT	TODOS	TODOS	20	\N	30.00	EVENTO	CUADRILLA	330	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2072	42	831	EST/DESES CONT 40 - CUADRILLA	DT	TODOS	TODOS	40	\N	38.50	EVENTO	CUADRILLA	340	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2073	42	835	EST/DES 20 - MONTACARGAS 3TM	DT	TODOS	TODOS	20	\N	30.00	EVENTO	MONTACARGA	350	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
2074	42	836	EST/DES 40 - MONTACARGAS 3TM	DT	TODOS	TODOS	40	\N	34.50	EVENTO	MONTACARGA	360	t	f	\N	Por hora/fracción en el PDF	\N	TODOS	TODAS	\N	\N	\N
2075	42	782	RECARGO TRACCION IMO	DT	TODOS	IMO	TODOS	\N	103.00	CONTENEDOR	IMO	370	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2076	42	\N	ALMACENAJE DESDE EL DIA 31 - CNT 20	DT	TODOS	TODOS	20	\N	30.00	DIA	ALMACENAJE	380	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2077	42	\N	ALMACENAJE DESDE EL DIA 31 - CNT 40	DT	TODOS	TODOS	40	\N	38.50	DIA	ALMACENAJE	390	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2078	42	774	RECARGO / CONGESTION PORTUARIA (ESPERA > 5 H EN PUERTO)	DT	TODOS	TODOS	TODOS	\N	26.00	CONTENEDOR	MANUAL	400	t	f	\N	Solo si se comunica y se sustenta caso por caso	\N	TODOS	TODAS	\N	\N	\N
2079	42	\N	HORA EXTRA FUERA DE HORARIO	DT	TODOS	TODOS	TODOS	\N	33.50	HORA	MANUAL	410	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2080	42	4	PERNOCTE EN INSTALACIONES DEPOSITO	DT	TODOS	TODOS	TODOS	\N	33.50	NOCHE	MANUAL	420	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2081	42	\N	STAND BY TRANSPORTE (PASADAS 5 H)	DT	TODOS	TODOS	TODOS	\N	30.00	HORA	MANUAL	430	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2082	42	\N	RECARGO TRANSPORTE CARGA IMO / IQBF / REEFER	DT	TODOS	TODOS	TODOS	\N	103.00	VUELTA	MANUAL	440	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2083	42	\N	ARRUMAJE CON DEVOLUCION / RETIRO INDIRECTO	DT	TODOS	TODOS	TODOS	\N	103.00	VUELTA	MANUAL	450	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2084	31	400	RECARGO DT (COMBUSTIBLE)	DT	TODOS	TODOS	TODOS	\N	23.00	CONTENEDOR	SIEMPRE	14	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2085	43	\N	DERECHO A LA DESCARGA VIA CHANCAY	DT	CHANCAY	DRY	20	\N	795.00	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Rubro de facturación por confirmar (descarga vía Chancay)	\N	TODOS	TODAS	\N	\N	\N
2086	43	\N	DERECHO A LA DESCARGA VIA CHANCAY	DT	CHANCAY	DRY	40	\N	912.50	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Rubro de facturación por confirmar (descarga vía Chancay)	\N	TODOS	TODAS	\N	\N	\N
2087	43	\N	TRASLADO DE CONTENEDOR VACIO A DT VACIOS CALLAO	DT	CHANCAY	TODOS	TODOS	\N	134.50	CONTENEDOR	SIEMPRE	30	t	t	\N	Predeterminado en impo; se quita si el vacío va a Chancay u otro destino	\N	TODOS	TODAS	\N	\N	\N
2088	43	\N	TRASLADO DE CONTENEDOR VACIO A DT VACIOS CHANCAY	DT	CHANCAY	TODOS	TODOS	\N	518.50	CONTENEDOR	MANUAL	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2089	43	\N	ARRUMAJE CALLAO	DT	CHANCAY	TODOS	TODOS	\N	134.50	CONTENEDOR	MANUAL	50	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2090	43	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	CHANCAY	TODOS	TODOS	\N	39.00	EVENTO	MANIPULEO	60	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2091	43	830	EST/DESES CONT - CUADRILLA	DT	CHANCAY	TODOS	20	\N	39.00	EVENTO	CUADRILLA	70	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2092	43	831	EST/DESES CONT - CUADRILLA	DT	CHANCAY	TODOS	40	\N	39.00	EVENTO	CUADRILLA	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2093	43	835	EST/DES - MONTACARGAS 3TM	DT	CHANCAY	TODOS	20	\N	39.00	EVENTO	MONTACARGA	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2094	43	836	EST/DES - MONTACARGAS 3TM	DT	CHANCAY	TODOS	40	\N	39.00	EVENTO	MONTACARGA	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2095	43	782	RECARGO TRACCION IMO CHANCAY	DT	CHANCAY	IMO	TODOS	\N	157.00	CONTENEDOR	IMO	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2096	43	782	RECARGO TRACCION IQBF CHANCAY	DT	CHANCAY	TODOS	TODOS	\N	157.00	CONTENEDOR	IQBF	120	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2097	43	\N	ALMACENAJE - CNT	DT	CHANCAY	TODOS	20	\N	39.00	DIA	ALMACENAJE	130	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2098	43	\N	ALMACENAJE - CNT	DT	CHANCAY	TODOS	40	\N	50.50	DIA	ALMACENAJE	140	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2099	43	790	VERIFICACION DE DATOS CHANCAY	DT	CHANCAY	TODOS	TODOS	\N	32.00	CONTENEDOR	SIEMPRE	150	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2100	43	144	ALTO CUBICAJE	DT	CHANCAY	TODOS	40	\N	23.00	CONTENEDOR	SIEMPRE	160	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
2101	43	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	20	A	297.00	CONTENEDOR	IMO	170	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2102	43	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	40	A	593.50	CONTENEDOR	IMO	180	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2103	43	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	20	B	134.50	CONTENEDOR	IMO	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2104	43	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	40	B	269.00	CONTENEDOR	IMO	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2105	43	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	20	C	168.00	CONTENEDOR	IMO	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2106	43	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	40	C	336.00	CONTENEDOR	IMO	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2107	43	792	SEGREGACION CARGA PELIGROSA CLASE 1 CHANCAY	DT	CHANCAY	IMO	20	\N	302.50	CONTENEDOR	MANUAL	230	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2108	43	792	SEGREGACION CARGA PELIGROSA CLASE 1 CHANCAY	DT	CHANCAY	IMO	40	\N	605.00	CONTENEDOR	MANUAL	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2109	43	\N	MANIPULEO Y TRACCION OOG CHANCAY	DT	CHANCAY	TODOS	20	\N	201.50	CONTENEDOR	MANUAL	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2110	43	\N	MANIPULEO Y TRACCION OOG CHANCAY	DT	CHANCAY	TODOS	40	\N	403.00	CONTENEDOR	MANUAL	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2111	43	787	RECEPCION CONT. REEFER CHANCAY	DT	CHANCAY	RH	TODOS	\N	179.00	CONTENEDOR	CONEXION	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2112	44	\N	DERECHO A LA DESCARGA VIA CHANCAY	DT	CHANCAY	DRY	20	\N	564.00	CONTENEDOR	SIEMPRE	10	t	f	\N	REVISAR: Rubro de facturación por confirmar (descarga vía Chancay)	\N	TODOS	TODAS	\N	\N	\N
2113	44	\N	DERECHO A LA DESCARGA VIA CHANCAY	DT	CHANCAY	DRY	40	\N	647.50	CONTENEDOR	SIEMPRE	20	t	f	\N	REVISAR: Rubro de facturación por confirmar (descarga vía Chancay)	\N	TODOS	TODAS	\N	\N	\N
2114	44	\N	TRASLADO DE CONTENEDOR VACIO A DT VACIOS CALLAO	DT	CHANCAY	TODOS	TODOS	\N	92.50	CONTENEDOR	SIEMPRE	30	t	t	\N	Predeterminado en impo; se quita si el vacío va a Chancay u otro destino	\N	TODOS	TODAS	\N	\N	\N
2115	44	\N	TRASLADO DE CONTENEDOR VACIO A DT VACIOS CHANCAY	DT	CHANCAY	TODOS	TODOS	\N	337.00	CONTENEDOR	MANUAL	40	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2116	44	\N	ARRUMAJE CALLAO	DT	CHANCAY	TODOS	TODOS	\N	92.50	CONTENEDOR	MANUAL	50	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2117	44	944	MOVILIZACION PARA SERVICIOS - USO DE GRUA	DT	CHANCAY	TODOS	TODOS	\N	27.00	EVENTO	MANIPULEO	60	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2118	44	830	EST/DESES CONT - CUADRILLA	DT	CHANCAY	TODOS	20	\N	27.00	EVENTO	CUADRILLA	70	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2119	44	831	EST/DESES CONT - CUADRILLA	DT	CHANCAY	TODOS	40	\N	27.00	EVENTO	CUADRILLA	80	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2120	44	835	EST/DES - MONTACARGAS 3TM	DT	CHANCAY	TODOS	20	\N	27.00	EVENTO	MONTACARGA	90	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2121	44	836	EST/DES - MONTACARGAS 3TM	DT	CHANCAY	TODOS	40	\N	27.00	EVENTO	MONTACARGA	100	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2122	44	782	RECARGO TRACCION IMO CHANCAY	DT	CHANCAY	IMO	TODOS	\N	154.00	CONTENEDOR	IMO	110	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2123	44	\N	ALMACENAJE - CNT	DT	CHANCAY	TODOS	20	\N	27.00	DIA	ALMACENAJE	120	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2124	44	\N	ALMACENAJE - CNT	DT	CHANCAY	TODOS	40	\N	34.50	DIA	ALMACENAJE	130	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2125	44	790	VERIFICACION DE DATOS CHANCAY	DT	CHANCAY	TODOS	TODOS	\N	22.00	CONTENEDOR	SIEMPRE	140	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2126	44	144	ALTO CUBICAJE	DT	CHANCAY	TODOS	40	\N	16.00	CONTENEDOR	SIEMPRE	150	t	f	\N	\N	\N	HC	TODAS	\N	\N	\N
2127	44	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	20	A	204.00	CONTENEDOR	IMO	160	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2128	44	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	40	A	215.50	CONTENEDOR	IMO	170	t	t	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2129	44	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	20	B	92.50	CONTENEDOR	IMO	180	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2130	44	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	40	B	104.00	CONTENEDOR	IMO	190	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2131	44	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	20	C	115.50	CONTENEDOR	IMO	200	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2132	44	792	SEGREGACION CARGA PELIGROSA CHANCAY	DT	CHANCAY	IMO	40	C	127.00	CONTENEDOR	IMO	210	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2133	44	792	SEGREGACION CARGA PELIGROSA CLASE 1 CHANCAY	DT	CHANCAY	IMO	20	\N	208.00	CONTENEDOR	MANUAL	220	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2134	44	792	SEGREGACION CARGA PELIGROSA CLASE 1 CHANCAY	DT	CHANCAY	IMO	40	\N	219.50	CONTENEDOR	MANUAL	230	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2135	44	\N	MANIPULEO Y TRACCION OOG CHANCAY	DT	CHANCAY	TODOS	20	\N	138.50	CONTENEDOR	MANUAL	240	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2136	44	\N	MANIPULEO Y TRACCION OOG CHANCAY	DT	CHANCAY	TODOS	40	\N	150.00	CONTENEDOR	MANUAL	250	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2137	44	787	RECEPCION CONT. REEFER CHANCAY	DT	CHANCAY	RH	TODOS	\N	123.00	CONTENEDOR	CONEXION	260	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
2138	44	\N	TRANSPORTE FULL DT CALLAO - CHILCA Y DEVOLUCION DE VACIO EN CHANCAY	DT	CHANCAY	TODOS	TODOS	\N	654.50	CONTENEDOR	MANUAL	270	t	f	\N	\N	\N	TODOS	TODAS	\N	\N	\N
\.


--
-- Data for Name: tarifario; Type: TABLE DATA; Schema: tarifas; Owner: -
--

COPY tarifas.tarifario (id, cliente_id, codigo, nombre, operacion, vigente_desde, vigente_hasta, dias_libres, documento, notas, creado_en, umbral_kg, cargado_por, archivo, mercaderia, terminal) FROM stdin;
1	1	BUENAVENTURA-IMPO-FCL-2026-10	DT Importación contenedores exclusivos	IMPO_FCL	2026-10-14	\N	30	Acuerdo comercial ficticio BUENAVENTURA-IMPO-FCL-2026-10.pdf	\N	2026-11-19 22:46:38.323073+00	\N	Ana Torres	\N	\N	CALLAO
2	1	BUENAVENTURA-CARGA-SUELTA-2026-01	DT Carga suelta (almacén y depósito simple)	CARGA_SUELTA	2026-01-01	\N	30	Acuerdo comercial ficticio BUENAVENTURA-CARGA-SUELTA-2026-01.pdf	Acuerdo de ejemplo con datos ficticios.	2026-11-22 03:03:50.405718+00	1000.00	Ana Torres	\N	\N	CALLAO
3	2	ALFA-IMPO-FCL-2025-12	DT Importación DRY/RH (acuerdo con la agencia)	IMPO_FCL	2025-12-17	\N	30	Acuerdo comercial ficticio ALFA-IMPO-FCL-2025-12.pdf	Acuerdo de ejemplo con datos ficticios.	2026-11-23 15:59:37.031352+00	\N	Ana Torres	\N	\N	CALLAO
4	3	SANTAROSA-IMPO-FCL-2026-09	DT Importación integral DRY - 2026-09	IMPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio SANTAROSA-IMPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:03:44.94568+00	\N	Ana Torres	\N	\N	CALLAO
5	4	LAESPERANZA-IMPO-FCL-2025-09	DT Importación DRY - Septiembre 2025	IMPO_FCL	2025-09-01	\N	30	Acuerdo comercial ficticio LAESPERANZA-IMPO-FCL-2025-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:57.269593+00	\N	Ana Torres	\N	\N	CALLAO
6	5	LACUMBRE-IMPO-FCL-2026-09	DT Importación DRY - 2026-09	IMPO_FCL	2026-09-02	\N	30	Acuerdo comercial ficticio LACUMBRE-IMPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:57.841234+00	\N	Ana Torres	\N	\N	CALLAO
7	6	SANMARTIN-IMPO-FCL-2026-01	DT Importación DRY - 2026-01	IMPO_FCL	2026-01-12	\N	30	Acuerdo comercial ficticio SANMARTIN-IMPO-FCL-2026-01.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:57.91893+00	\N	Ana Torres	\N	\N	CALLAO
8	6	SANMARTIN-EXPO-FCL-2026-01	DT Exportación DRY - 2026-01	EXPO_FCL	2026-01-12	\N	30	Acuerdo comercial ficticio SANMARTIN-EXPO-FCL-2026-01.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:57.98649+00	\N	Ana Torres	\N	\N	CALLAO
9	7	BETA-IMPO-FCL-2026-08	DT Importación DRY - 2026-08	IMPO_FCL	2026-08-24	\N	30	Acuerdo comercial ficticio BETA-IMPO-FCL-2026-08.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:58.043733+00	\N	Ana Torres	\N	\N	CALLAO
10	8	LOSANDES-IMPO-FCL-2026-09	DT Importación DRY y RH - 2026-09	IMPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio LOSANDES-IMPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:58.096448+00	\N	Ana Torres	\N	\N	CALLAO
11	9	GAMMA-IMPO-FCL-2026-09	DT Importación - 2026-09	IMPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio GAMMA-IMPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:58.1743+00	\N	Ana Torres	\N	\N	CALLAO
12	9	GAMMA-EXPO-FCL-2026-09	DT Exportación - 2026-09	EXPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio GAMMA-EXPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 16:07:58.225924+00	\N	Ana Torres	\N	\N	CALLAO
34	14	MIRAFLORES-EXPO-FCL-2026-07	DT Exportación FCL general - 2026-07	EXPO_FCL	2026-07-01	2026-09-02	30	Acuerdo comercial ficticio MIRAFLORES-EXPO-FCL-2026-07.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.217006+00	\N	Ana Torres	\N	\N	CALLAO
35	14	MIRAFLORES-EXPO-FCL-2026-09	DT Exportación FCL general - 2026-09	EXPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio MIRAFLORES-EXPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.278275+00	\N	Ana Torres	\N	\N	CALLAO
31	13	ELPACIFICO-EXPO-FCL-2026-09	DT Exportación contenedores exclusivos - 2026-09	EXPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio ELPACIFICO-EXPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:41.381492+00	\N	Ana Torres	\N	\N	CALLAO
32	14	MIRAFLORES-IMPO-FCL-2026-07	DT Importación FCL general y reefer - 2026-07	IMPO_FCL	2026-07-01	2026-09-02	30	Acuerdo comercial ficticio MIRAFLORES-IMPO-FCL-2026-07.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.066548+00	\N	Ana Torres	\N	\N	CALLAO
33	14	MIRAFLORES-IMPO-FCL-2026-09	DT Importación FCL general y reefer - 2026-09	IMPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio MIRAFLORES-IMPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.152278+00	\N	Ana Torres	\N	\N	CALLAO
36	14	MIRAFLORES-EXPO-FCL-2026-07-HARINA	DT Exportación harina de pescado en sacos (Copeinca / Hayduk) - 2026-07	EXPO_FCL	2026-07-01	2026-09-02	30	Acuerdo comercial ficticio MIRAFLORES-EXPO-FCL-2026-07-HARINA.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.367621+00	\N	Ana Torres	\N	{HARINA}	CALLAO
37	14	MIRAFLORES-EXPO-FCL-2026-09-HARINA	DT Exportación harina de pescado en sacos (Copeinca / Hayduk) - 2026-09	EXPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio MIRAFLORES-EXPO-FCL-2026-09-HARINA.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.454175+00	\N	Ana Torres	\N	{HARINA}	CALLAO
38	14	MIRAFLORES-EXPO-FCL-2026-07-ACEITE	DT Exportación aceite de pescado en flexitank - 2026-07	EXPO_FCL	2026-07-01	2026-09-02	30	Acuerdo comercial ficticio MIRAFLORES-EXPO-FCL-2026-07-ACEITE.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.513613+00	\N	Ana Torres	\N	{ACEITE}	CALLAO
39	14	MIRAFLORES-EXPO-FCL-2026-09-ACEITE	DT Exportación aceite de pescado en flexitank - 2026-09	EXPO_FCL	2026-09-03	\N	30	Acuerdo comercial ficticio MIRAFLORES-EXPO-FCL-2026-09-ACEITE.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:35:42.575495+00	\N	Ana Torres	\N	{ACEITE}	CALLAO
42	15	BELLAVISTA-IMPO-FCL-2026-01	DT Importación DRY y reefer	IMPO_FCL	2026-01-01	\N	30	Acuerdo comercial ficticio BELLAVISTA-IMPO-FCL-2026-01.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 20:44:33.476482+00	\N	Ana Torres	\N	\N	CALLAO
43	16	DELNORTE-IMPO-FCL-2026-09	DT Importación DRY vía Chancay - 2026-09	IMPO_FCL	2026-09-29	\N	30	Acuerdo comercial ficticio DELNORTE-IMPO-FCL-2026-09.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 22:38:54.36433+00	\N	Ana Torres	\N	\N	CHANCAY
44	17	ORIENTE-IMPO-FCL-2026-08	DT Importación DRY vía Chancay - 2026-08	IMPO_FCL	2026-08-31	\N	30	Acuerdo comercial ficticio ORIENTE-IMPO-FCL-2026-08.pdf	Acuerdo de ejemplo con datos ficticios.	2026-12-02 22:38:54.865771+00	\N	Ana Torres	\N	\N	CHANCAY
\.


--
-- Data for Name: acceso_cliente; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.acceso_cliente (id, cliente_id, nombre, clave_hash, activo, creado_por, creado_en) FROM stdin;
\.


--
-- Data for Name: cupo; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.cupo (fecha, operacion, turno, cupo, actualizado_por, actualizado_en) FROM stdin;
\.


--
-- Data for Name: deposito; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.deposito (codigo, activo) FROM stdin;
DEPOSITO SAN AGUSTIN	t
DEPOSITO VACIOS	t
APM	t
DPW	t
PUERTO CHANCAY	t
TPP	t
ALCONSA	t
UNIMAR	t
IMUPESA	t
DEMARES	t
LICSA	t
CONTRANS	t
NEPTUNIA	t
GRAU	t
MEDLOG	t
ZGROUP	t
TALMA	t
RFS	t
CITIKOLD	t
CIF	t
NOAH 1	t
INFINIA	t
\.


--
-- Data for Name: direccion; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.direccion (id, cliente_id, nombre, direccion, zona, activo, creado_en) FROM stdin;
1	1	Almacén principal	AV. INDUSTRIAL 100	CALLAO	t	2026-12-10 22:13:22.417459+00
2	1	Almacén principal	AV. INDUSTRIAL 200	CARABAYLLO	t	2026-12-10 22:13:22.417459+00
3	1	Almacén principal	AV. INDUSTRIAL 300	CHANCAY	t	2026-12-10 22:13:22.417459+00
4	1	Almacén principal	AV. INDUSTRIAL 400	CHILCA	t	2026-12-10 22:13:22.417459+00
\.


--
-- Data for Name: evento; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.evento (id, servicio_id, estado, momento, usuario, nota, registrado_en) FROM stdin;
1	1	REGISTRADO	2026-12-10 22:13:22.417459+00	Ana Torres	\N	2026-12-10 22:13:22.417459+00
2	2	REGISTRADO	2026-12-10 22:13:22.417459+00	Ana Torres	\N	2026-12-10 22:13:22.417459+00
3	3	REGISTRADO	2026-12-10 22:13:22.417459+00	Ana Torres	\N	2026-12-10 22:13:22.417459+00
4	4	REGISTRADO	2026-12-10 22:13:22.417459+00	Ana Torres	\N	2026-12-10 22:13:22.417459+00
\.


--
-- Data for Name: servicio; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.servicio (id, operacion, bk, contenedor, cliente_id, naviera, tamano, tipo_carga, direccion_id, zona, fecha_cita, turno, deposito_retiro, deposito_entrega, fecha_sobreestadia, resguardo, facturar_a, referencia, comentarios, estado, sobre_cupo, placa, conductor, fuente, origen, registrado_por, creado_en, actualizado_en) FROM stdin;
1	IMPO	00CLO37067731	TRHU7007808	1	MAERSK LINE	40	GENERAL	1	CALLAO	2026-12-11	08:00	\N	ALCONSA	2026-12-20	f	DT	\N	\N	REGISTRADO	f	\N	\N	DATA_DT	EJECUTIVO	Ana Torres	2026-12-10 22:13:22.417459+00	2026-12-10 22:13:22.417459+00
2	IMPO	00CLO37067738	MRSU4166721	1	MAERSK LINE	40	GENERAL	2	CARABAYLLO	2026-12-12	09:00	\N	ALCONSA	2026-12-20	f	DT	\N	\N	REGISTRADO	f	\N	\N	DATA_DT	EJECUTIVO	Ana Torres	2026-12-10 22:13:22.417459+00	2026-12-10 22:13:22.417459+00
3	IMPO	00CLO37067770	MRKU4978574	1	MAERSK LINE	40	GENERAL	3	CHANCAY	2026-12-10	10:00	\N	ALCONSA	2026-12-20	f	DT	\N	\N	REGISTRADO	f	\N	\N	DATA_DT	EJECUTIVO	Ana Torres	2026-12-10 22:13:22.417459+00	2026-12-10 22:13:22.417459+00
4	IMPO	00CLO37067774	HASU4614472	1	MAERSK LINE	40	GENERAL	4	CHILCA	2026-12-11	12:00	\N	ALCONSA	2026-12-20	f	DT	\N	\N	REGISTRADO	f	\N	\N	DATA_DT	EJECUTIVO	Ana Torres	2026-12-10 22:13:22.417459+00	2026-12-10 22:13:22.417459+00
\.


--
-- Data for Name: turno; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.turno (operacion, turno, orden, cupo_base) FROM stdin;
IMPO	07:00	1	64
IMPO	08:00	2	4
IMPO	09:00	3	10
IMPO	10:00	4	30
IMPO	12:00	5	9
IMPO	13:00	6	3
IMPO	14:00	7	6
IMPO	TARDE	8	6
EXPO	08:00	1	1
EXPO	10:00	2	2
EXPO	11:00	3	7
EXPO	12:00	4	1
EXPO	13:00	5	5
EXPO	15:00	6	1
EXPO	20:00	7	2
\.


--
-- Data for Name: zona; Type: TABLE DATA; Schema: tr; Owner: -
--

COPY tr.zona (codigo, activo) FROM stdin;
CALLAO	t
HUACHIPA	t
LURIN	t
VILLA EL SALVADOR	t
PUNTA NEGRA	t
PUNTA HERMOSA	t
CHORRILLOS	t
CHILCA	t
PISCO	t
ICA	t
LURIGANCHO	t
ATE	t
SANTA ANITA	t
SAN JUAN DE LURIGANCHO	t
EL AGUSTINO	t
SURCO	t
LA VICTORIA	t
LIMA	t
SAN MARTIN DE PORRES	t
LOS OLIVOS	t
PUENTE PIEDRA	t
VENTANILLA	t
CARABAYLLO	t
INDEPENDENCIA	t
COMAS	t
PACHACAMAC	t
SAN ISIDRO	t
MIRAFLORES	t
CHANCAY	t
\.


--
-- Name: cliente_id_seq; Type: SEQUENCE SET; Schema: core; Owner: -
--

SELECT pg_catalog.setval('core.cliente_id_seq', 17, true);


--
-- Name: intento_acceso_id_seq; Type: SEQUENCE SET; Schema: core; Owner: -
--

SELECT pg_catalog.setval('core.intento_acceso_id_seq', 1, false);


--
-- Name: carga_id_seq; Type: SEQUENCE SET; Schema: cs; Owner: -
--

SELECT pg_catalog.setval('cs.carga_id_seq', 30, true);


--
-- Name: evento_id_seq; Type: SEQUENCE SET; Schema: cs; Owner: -
--

SELECT pg_catalog.setval('cs.evento_id_seq', 1, false);


--
-- Name: sugerencia_id_seq; Type: SEQUENCE SET; Schema: demo; Owner: -
--

SELECT pg_catalog.setval('demo.sugerencia_id_seq', 58, true);


--
-- Name: evento_id_seq; Type: SEQUENCE SET; Schema: liq; Owner: -
--

SELECT pg_catalog.setval('liq.evento_id_seq', 22, true);


--
-- Name: factura_id_seq; Type: SEQUENCE SET; Schema: liq; Owner: -
--

SELECT pg_catalog.setval('liq.factura_id_seq', 4, true);


--
-- Name: liquidacion_id_seq; Type: SEQUENCE SET; Schema: liq; Owner: -
--

SELECT pg_catalog.setval('liq.liquidacion_id_seq', 13, true);


--
-- Name: importacion_id_seq; Type: SEQUENCE SET; Schema: ops; Owner: -
--

SELECT pg_catalog.setval('ops.importacion_id_seq', 3, true);


--
-- Name: movilizacion_id_seq; Type: SEQUENCE SET; Schema: ops; Owner: -
--

SELECT pg_catalog.setval('ops.movilizacion_id_seq', 88854, true);


--
-- Name: programacion_id_seq; Type: SEQUENCE SET; Schema: ops; Owner: -
--

SELECT pg_catalog.setval('ops.programacion_id_seq', 1, false);


--
-- Name: servicio_adicional_id_seq; Type: SEQUENCE SET; Schema: ops; Owner: -
--

SELECT pg_catalog.setval('ops.servicio_adicional_id_seq', 50380, true);


--
-- Name: regla_id_seq; Type: SEQUENCE SET; Schema: tarifas; Owner: -
--

SELECT pg_catalog.setval('tarifas.regla_id_seq', 2138, true);


--
-- Name: tarifario_id_seq; Type: SEQUENCE SET; Schema: tarifas; Owner: -
--

SELECT pg_catalog.setval('tarifas.tarifario_id_seq', 44, true);


--
-- Name: acceso_cliente_id_seq; Type: SEQUENCE SET; Schema: tr; Owner: -
--

SELECT pg_catalog.setval('tr.acceso_cliente_id_seq', 1, false);


--
-- Name: direccion_id_seq; Type: SEQUENCE SET; Schema: tr; Owner: -
--

SELECT pg_catalog.setval('tr.direccion_id_seq', 4, true);


--
-- Name: evento_id_seq; Type: SEQUENCE SET; Schema: tr; Owner: -
--

SELECT pg_catalog.setval('tr.evento_id_seq', 4, true);


--
-- Name: servicio_id_seq; Type: SEQUENCE SET; Schema: tr; Owner: -
--

SELECT pg_catalog.setval('tr.servicio_id_seq', 4, true);


--
-- Name: cliente cliente_pkey; Type: CONSTRAINT; Schema: core; Owner: -
--

ALTER TABLE ONLY core.cliente
    ADD CONSTRAINT cliente_pkey PRIMARY KEY (id);


--
-- Name: cliente cliente_ruc_key; Type: CONSTRAINT; Schema: core; Owner: -
--

ALTER TABLE ONLY core.cliente
    ADD CONSTRAINT cliente_ruc_key UNIQUE (ruc);


--
-- Name: intento_acceso intento_acceso_pkey; Type: CONSTRAINT; Schema: core; Owner: -
--

ALTER TABLE ONLY core.intento_acceso
    ADD CONSTRAINT intento_acceso_pkey PRIMARY KEY (id);


--
-- Name: parametro parametro_pkey; Type: CONSTRAINT; Schema: core; Owner: -
--

ALTER TABLE ONLY core.parametro
    ADD CONSTRAINT parametro_pkey PRIMARY KEY (clave);


--
-- Name: carga carga_pkey; Type: CONSTRAINT; Schema: cs; Owner: -
--

ALTER TABLE ONLY cs.carga
    ADD CONSTRAINT carga_pkey PRIMARY KEY (id);


--
-- Name: evento evento_pkey; Type: CONSTRAINT; Schema: cs; Owner: -
--

ALTER TABLE ONLY cs.evento
    ADD CONSTRAINT evento_pkey PRIMARY KEY (id);


--
-- Name: sugerencia sugerencia_pkey; Type: CONSTRAINT; Schema: demo; Owner: -
--

ALTER TABLE ONLY demo.sugerencia
    ADD CONSTRAINT sugerencia_pkey PRIMARY KEY (id);


--
-- Name: contenedor_pendiente contenedor_pendiente_pkey; Type: CONSTRAINT; Schema: dt; Owner: -
--

ALTER TABLE ONLY dt.contenedor_pendiente
    ADD CONSTRAINT contenedor_pendiente_pkey PRIMARY KEY (tipo_servicio, bk, contenedor);


--
-- Name: contenedor contenedor_pkey; Type: CONSTRAINT; Schema: dt; Owner: -
--

ALTER TABLE ONLY dt.contenedor
    ADD CONSTRAINT contenedor_pkey PRIMARY KEY (tipo_servicio, bk, contenedor);


--
-- Name: contenedor_standby contenedor_standby_pkey; Type: CONSTRAINT; Schema: dt; Owner: -
--

ALTER TABLE ONLY dt.contenedor_standby
    ADD CONSTRAINT contenedor_standby_pkey PRIMARY KEY (tipo_servicio, bk, contenedor);


--
-- Name: isotype_catalogo isotype_catalogo_pkey; Type: CONSTRAINT; Schema: dt; Owner: -
--

ALTER TABLE ONLY dt.isotype_catalogo
    ADD CONSTRAINT isotype_catalogo_pkey PRIMARY KEY (isotype);


--
-- Name: tarifa tarifa_pkey; Type: CONSTRAINT; Schema: legado; Owner: -
--

ALTER TABLE ONLY legado.tarifa
    ADD CONSTRAINT tarifa_pkey PRIMARY KEY (id);


--
-- Name: evento evento_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.evento
    ADD CONSTRAINT evento_pkey PRIMARY KEY (id);


--
-- Name: factura_liquidacion factura_liquidacion_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.factura_liquidacion
    ADD CONSTRAINT factura_liquidacion_pkey PRIMARY KEY (factura_id, liquidacion_id);


--
-- Name: factura factura_numero_key; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.factura
    ADD CONSTRAINT factura_numero_key UNIQUE (numero);


--
-- Name: factura factura_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.factura
    ADD CONSTRAINT factura_pkey PRIMARY KEY (id);


--
-- Name: liquidacion liquidacion_bl_contenedor_version_key; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion
    ADD CONSTRAINT liquidacion_bl_contenedor_version_key UNIQUE (bl, contenedor, version);


--
-- Name: liquidacion_contenedor liquidacion_contenedor_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion_contenedor
    ADD CONSTRAINT liquidacion_contenedor_pkey PRIMARY KEY (liquidacion_id, contenedor);


--
-- Name: liquidacion_linea liquidacion_linea_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion_linea
    ADD CONSTRAINT liquidacion_linea_pkey PRIMARY KEY (liquidacion_id, item);


--
-- Name: liquidacion liquidacion_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion
    ADD CONSTRAINT liquidacion_pkey PRIMARY KEY (id);


--
-- Name: solicitante solicitante_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.solicitante
    ADD CONSTRAINT solicitante_pkey PRIMARY KEY (bl);


--
-- Name: uso_area_item uso_area_item_pkey; Type: CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.uso_area_item
    ADD CONSTRAINT uso_area_item_pkey PRIMARY KEY (servicio_id);


--
-- Name: importacion_fila importacion_fila_pkey; Type: CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.importacion_fila
    ADD CONSTRAINT importacion_fila_pkey PRIMARY KEY (importacion_id, fila);


--
-- Name: importacion importacion_pkey; Type: CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.importacion
    ADD CONSTRAINT importacion_pkey PRIMARY KEY (id);


--
-- Name: importacion_problema importacion_problema_pkey; Type: CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.importacion_problema
    ADD CONSTRAINT importacion_problema_pkey PRIMARY KEY (importacion_id, fila);


--
-- Name: movilizacion movilizacion_pkey; Type: CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.movilizacion
    ADD CONSTRAINT movilizacion_pkey PRIMARY KEY (id);


--
-- Name: programacion programacion_pkey; Type: CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.programacion
    ADD CONSTRAINT programacion_pkey PRIMARY KEY (id);


--
-- Name: servicio_adicional servicio_adicional_pkey; Type: CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.servicio_adicional
    ADD CONSTRAINT servicio_adicional_pkey PRIMARY KEY (id);


--
-- Name: codigo_facturacion codigo_facturacion_pkey; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.codigo_facturacion
    ADD CONSTRAINT codigo_facturacion_pkey PRIMARY KEY (rubro, puerto);


--
-- Name: cs_periodo cs_periodo_pkey; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.cs_periodo
    ADD CONSTRAINT cs_periodo_pkey PRIMARY KEY (tarifario_id, periodo);


--
-- Name: imo_clase imo_clase_pkey; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.imo_clase
    ADD CONSTRAINT imo_clase_pkey PRIMARY KEY (clase);


--
-- Name: naviera naviera_pkey; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.naviera
    ADD CONSTRAINT naviera_pkey PRIMARY KEY (codigo);


--
-- Name: recupero_concepto recupero_concepto_pkey; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.recupero_concepto
    ADD CONSTRAINT recupero_concepto_pkey PRIMARY KEY (concepto);


--
-- Name: regla regla_pkey; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.regla
    ADD CONSTRAINT regla_pkey PRIMARY KEY (id);


--
-- Name: tarifario tarifario_codigo_key; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.tarifario
    ADD CONSTRAINT tarifario_codigo_key UNIQUE (codigo);


--
-- Name: tarifario tarifario_pkey; Type: CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.tarifario
    ADD CONSTRAINT tarifario_pkey PRIMARY KEY (id);


--
-- Name: acceso_cliente acceso_cliente_clave_hash_key; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.acceso_cliente
    ADD CONSTRAINT acceso_cliente_clave_hash_key UNIQUE (clave_hash);


--
-- Name: acceso_cliente acceso_cliente_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.acceso_cliente
    ADD CONSTRAINT acceso_cliente_pkey PRIMARY KEY (id);


--
-- Name: cupo cupo_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.cupo
    ADD CONSTRAINT cupo_pkey PRIMARY KEY (fecha, operacion, turno);


--
-- Name: deposito deposito_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.deposito
    ADD CONSTRAINT deposito_pkey PRIMARY KEY (codigo);


--
-- Name: direccion direccion_cliente_nombre_direccion_key; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.direccion
    ADD CONSTRAINT direccion_cliente_nombre_direccion_key UNIQUE (cliente_id, nombre, direccion);


--
-- Name: direccion direccion_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.direccion
    ADD CONSTRAINT direccion_pkey PRIMARY KEY (id);


--
-- Name: evento evento_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.evento
    ADD CONSTRAINT evento_pkey PRIMARY KEY (id);


--
-- Name: servicio servicio_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio
    ADD CONSTRAINT servicio_pkey PRIMARY KEY (id);


--
-- Name: turno turno_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.turno
    ADD CONSTRAINT turno_pkey PRIMARY KEY (operacion, turno);


--
-- Name: zona zona_pkey; Type: CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.zona
    ADD CONSTRAINT zona_pkey PRIMARY KEY (codigo);


--
-- Name: intento_acceso_ip_en; Type: INDEX; Schema: core; Owner: -
--

CREATE INDEX intento_acceso_ip_en ON core.intento_acceso USING btree (ip, en);


--
-- Name: carga_en_stock_uk; Type: INDEX; Schema: cs; Owner: -
--

CREATE UNIQUE INDEX carga_en_stock_uk ON cs.carga USING btree (cliente_id, bl) WHERE (fecha_salida IS NULL);


--
-- Name: contenedor_bl_base_idx; Type: INDEX; Schema: dt; Owner: -
--

CREATE INDEX contenedor_bl_base_idx ON dt.contenedor USING btree (core.bl_base((bk)::text));


--
-- Name: contenedor_bl_padre_base_idx; Type: INDEX; Schema: dt; Owner: -
--

CREATE INDEX contenedor_bl_padre_base_idx ON dt.contenedor USING btree (core.bl_base((bl_padre)::text));


--
-- Name: contenedor_bl_padre_idx; Type: INDEX; Schema: dt; Owner: -
--

CREATE INDEX contenedor_bl_padre_idx ON dt.contenedor USING btree (bl_padre);


--
-- Name: contenedor_cnt_idx; Type: INDEX; Schema: dt; Owner: -
--

CREATE INDEX contenedor_cnt_idx ON dt.contenedor USING btree (contenedor);


--
-- Name: contenedor_pendiente_bl_base_idx; Type: INDEX; Schema: dt; Owner: -
--

CREATE INDEX contenedor_pendiente_bl_base_idx ON dt.contenedor_pendiente USING btree (core.bl_base(bk));


--
-- Name: contenedor_ruc_idx; Type: INDEX; Schema: dt; Owner: -
--

CREATE INDEX contenedor_ruc_idx ON dt.contenedor USING btree (ruc_cliente);


--
-- Name: contenedor_standby_cnt_idx; Type: INDEX; Schema: dt; Owner: -
--

CREATE INDEX contenedor_standby_cnt_idx ON dt.contenedor_standby USING btree (contenedor);


--
-- Name: data_dt_lote; Type: INDEX; Schema: ingesta; Owner: -
--

CREATE INDEX data_dt_lote ON ingesta.data_dt USING btree (lote);


--
-- Name: movilizacion_lote; Type: INDEX; Schema: ingesta; Owner: -
--

CREATE INDEX movilizacion_lote ON ingesta.movilizacion USING btree (lote);


--
-- Name: servicio_adicional_lote; Type: INDEX; Schema: ingesta; Owner: -
--

CREATE INDEX servicio_adicional_lote ON ingesta.servicio_adicional USING btree (lote);


--
-- Name: evento_fac_idx; Type: INDEX; Schema: liq; Owner: -
--

CREATE INDEX evento_fac_idx ON liq.evento USING btree (factura_id, en);


--
-- Name: evento_liq_idx; Type: INDEX; Schema: liq; Owner: -
--

CREATE INDEX evento_liq_idx ON liq.evento USING btree (liquidacion_id, en);


--
-- Name: liquidacion_activa_uk; Type: INDEX; Schema: liq; Owner: -
--

CREATE UNIQUE INDEX liquidacion_activa_uk ON liq.liquidacion USING btree (bl, contenedor) WHERE (estado = ANY (ARRAY['EMITIDA'::text, 'EN_REVISION'::text, 'OBSERVADA'::text, 'FACTURADA'::text]));


--
-- Name: liquidacion_contenedor_cnt_idx; Type: INDEX; Schema: liq; Owner: -
--

CREATE INDEX liquidacion_contenedor_cnt_idx ON liq.liquidacion_contenedor USING btree (contenedor);


--
-- Name: liquidacion_estado_idx; Type: INDEX; Schema: liq; Owner: -
--

CREATE INDEX liquidacion_estado_idx ON liq.liquidacion USING btree (estado, emitido_en DESC);


--
-- Name: uso_area_item_liq_idx; Type: INDEX; Schema: liq; Owner: -
--

CREATE INDEX uso_area_item_liq_idx ON liq.uso_area_item USING btree (liquidacion_id);


--
-- Name: movilizacion_cnt_idx; Type: INDEX; Schema: ops; Owner: -
--

CREATE INDEX movilizacion_cnt_idx ON ops.movilizacion USING btree (contenedor, fecha);


--
-- Name: programacion_cnt_idx; Type: INDEX; Schema: ops; Owner: -
--

CREATE INDEX programacion_cnt_idx ON ops.programacion USING btree (contenedor);


--
-- Name: programacion_fecha_idx; Type: INDEX; Schema: ops; Owner: -
--

CREATE INDEX programacion_fecha_idx ON ops.programacion USING btree (fecha_retiro);


--
-- Name: servicio_adicional_cnt_idx; Type: INDEX; Schema: ops; Owner: -
--

CREATE INDEX servicio_adicional_cnt_idx ON ops.servicio_adicional USING btree (contenedor);


--
-- Name: servicio_adicional_contenedor; Type: INDEX; Schema: ops; Owner: -
--

CREATE INDEX servicio_adicional_contenedor ON ops.servicio_adicional USING btree (contenedor);


--
-- Name: regla_tarifario_idx; Type: INDEX; Schema: tarifas; Owner: -
--

CREATE INDEX regla_tarifario_idx ON tarifas.regla USING btree (tarifario_id) WHERE activo;


--
-- Name: evento_servicio_ix; Type: INDEX; Schema: tr; Owner: -
--

CREATE INDEX evento_servicio_ix ON tr.evento USING btree (servicio_id, momento);


--
-- Name: servicio_activo_uq; Type: INDEX; Schema: tr; Owner: -
--

CREATE UNIQUE INDEX servicio_activo_uq ON tr.servicio USING btree (operacion, bk, contenedor) WHERE ((estado <> 'CANCELADO'::text) AND (contenedor IS NOT NULL));


--
-- Name: servicio_cita_ix; Type: INDEX; Schema: tr; Owner: -
--

CREATE INDEX servicio_cita_ix ON tr.servicio USING btree (fecha_cita, operacion, turno);


--
-- Name: servicio_cliente_ix; Type: INDEX; Schema: tr; Owner: -
--

CREATE INDEX servicio_cliente_ix ON tr.servicio USING btree (cliente_id, fecha_cita);


--
-- Name: liquidacion liquidacion_evento; Type: TRIGGER; Schema: liq; Owner: -
--

CREATE TRIGGER liquidacion_evento AFTER INSERT OR UPDATE OF estado ON liq.liquidacion FOR EACH ROW EXECUTE FUNCTION liq.tg_evento();


--
-- Name: regla regla_clase; Type: TRIGGER; Schema: tarifas; Owner: -
--

CREATE TRIGGER regla_clase BEFORE INSERT OR UPDATE OF concepto ON tarifas.regla FOR EACH ROW EXECUTE FUNCTION tarifas.tg_regla_clase();


--
-- Name: carga carga_cliente_id_fkey; Type: FK CONSTRAINT; Schema: cs; Owner: -
--

ALTER TABLE ONLY cs.carga
    ADD CONSTRAINT carga_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES core.cliente(id);


--
-- Name: evento evento_carga_id_fkey; Type: FK CONSTRAINT; Schema: cs; Owner: -
--

ALTER TABLE ONLY cs.evento
    ADD CONSTRAINT evento_carga_id_fkey FOREIGN KEY (carga_id) REFERENCES cs.carga(id);


--
-- Name: contenedor contenedor_clase_imo_fkey; Type: FK CONSTRAINT; Schema: dt; Owner: -
--

ALTER TABLE ONLY dt.contenedor
    ADD CONSTRAINT contenedor_clase_imo_fkey FOREIGN KEY (clase_imo) REFERENCES tarifas.imo_clase(clase);


--
-- Name: contenedor contenedor_isotype_fkey; Type: FK CONSTRAINT; Schema: dt; Owner: -
--

ALTER TABLE ONLY dt.contenedor
    ADD CONSTRAINT contenedor_isotype_fkey FOREIGN KEY (isotype) REFERENCES dt.isotype_catalogo(isotype);


--
-- Name: evento evento_factura_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.evento
    ADD CONSTRAINT evento_factura_id_fkey FOREIGN KEY (factura_id) REFERENCES liq.factura(id);


--
-- Name: evento evento_liquidacion_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.evento
    ADD CONSTRAINT evento_liquidacion_id_fkey FOREIGN KEY (liquidacion_id) REFERENCES liq.liquidacion(id);


--
-- Name: factura_liquidacion factura_liquidacion_factura_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.factura_liquidacion
    ADD CONSTRAINT factura_liquidacion_factura_id_fkey FOREIGN KEY (factura_id) REFERENCES liq.factura(id);


--
-- Name: factura_liquidacion factura_liquidacion_liquidacion_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.factura_liquidacion
    ADD CONSTRAINT factura_liquidacion_liquidacion_id_fkey FOREIGN KEY (liquidacion_id) REFERENCES liq.liquidacion(id);


--
-- Name: factura factura_referencia_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.factura
    ADD CONSTRAINT factura_referencia_id_fkey FOREIGN KEY (referencia_id) REFERENCES liq.factura(id);


--
-- Name: liquidacion liquidacion_cliente_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion
    ADD CONSTRAINT liquidacion_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES core.cliente(id);


--
-- Name: liquidacion_contenedor liquidacion_contenedor_liquidacion_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion_contenedor
    ADD CONSTRAINT liquidacion_contenedor_liquidacion_id_fkey FOREIGN KEY (liquidacion_id) REFERENCES liq.liquidacion(id);


--
-- Name: liquidacion liquidacion_factura_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion
    ADD CONSTRAINT liquidacion_factura_id_fkey FOREIGN KEY (factura_id) REFERENCES liq.factura(id);


--
-- Name: liquidacion_linea liquidacion_linea_liquidacion_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion_linea
    ADD CONSTRAINT liquidacion_linea_liquidacion_id_fkey FOREIGN KEY (liquidacion_id) REFERENCES liq.liquidacion(id);


--
-- Name: liquidacion liquidacion_tarifario_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.liquidacion
    ADD CONSTRAINT liquidacion_tarifario_id_fkey FOREIGN KEY (tarifario_id) REFERENCES tarifas.tarifario(id);


--
-- Name: solicitante solicitante_parte_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.solicitante
    ADD CONSTRAINT solicitante_parte_id_fkey FOREIGN KEY (parte_id) REFERENCES core.cliente(id);


--
-- Name: uso_area_item uso_area_item_liquidacion_id_fkey; Type: FK CONSTRAINT; Schema: liq; Owner: -
--

ALTER TABLE ONLY liq.uso_area_item
    ADD CONSTRAINT uso_area_item_liquidacion_id_fkey FOREIGN KEY (liquidacion_id) REFERENCES liq.liquidacion(id);


--
-- Name: importacion_fila importacion_fila_importacion_id_fkey; Type: FK CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.importacion_fila
    ADD CONSTRAINT importacion_fila_importacion_id_fkey FOREIGN KEY (importacion_id) REFERENCES ops.importacion(id) ON DELETE CASCADE;


--
-- Name: importacion_problema importacion_problema_importacion_id_fkey; Type: FK CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.importacion_problema
    ADD CONSTRAINT importacion_problema_importacion_id_fkey FOREIGN KEY (importacion_id) REFERENCES ops.importacion(id) ON DELETE CASCADE;


--
-- Name: movilizacion movilizacion_importacion_id_fkey; Type: FK CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.movilizacion
    ADD CONSTRAINT movilizacion_importacion_id_fkey FOREIGN KEY (importacion_id) REFERENCES ops.importacion(id);


--
-- Name: programacion programacion_cliente_id_fkey; Type: FK CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.programacion
    ADD CONSTRAINT programacion_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES core.cliente(id);


--
-- Name: programacion programacion_importacion_id_fkey; Type: FK CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.programacion
    ADD CONSTRAINT programacion_importacion_id_fkey FOREIGN KEY (importacion_id) REFERENCES ops.importacion(id);


--
-- Name: servicio_adicional servicio_adicional_importacion_id_fkey; Type: FK CONSTRAINT; Schema: ops; Owner: -
--

ALTER TABLE ONLY ops.servicio_adicional
    ADD CONSTRAINT servicio_adicional_importacion_id_fkey FOREIGN KEY (importacion_id) REFERENCES ops.importacion(id);


--
-- Name: cs_periodo cs_periodo_tarifario_id_fkey; Type: FK CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.cs_periodo
    ADD CONSTRAINT cs_periodo_tarifario_id_fkey FOREIGN KEY (tarifario_id) REFERENCES tarifas.tarifario(id);


--
-- Name: regla regla_tarifario_id_fkey; Type: FK CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.regla
    ADD CONSTRAINT regla_tarifario_id_fkey FOREIGN KEY (tarifario_id) REFERENCES tarifas.tarifario(id);


--
-- Name: tarifario tarifario_cliente_id_fkey; Type: FK CONSTRAINT; Schema: tarifas; Owner: -
--

ALTER TABLE ONLY tarifas.tarifario
    ADD CONSTRAINT tarifario_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES core.cliente(id);


--
-- Name: acceso_cliente acceso_cliente_cliente_id_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.acceso_cliente
    ADD CONSTRAINT acceso_cliente_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES core.cliente(id);


--
-- Name: cupo cupo_operacion_turno_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.cupo
    ADD CONSTRAINT cupo_operacion_turno_fkey FOREIGN KEY (operacion, turno) REFERENCES tr.turno(operacion, turno);


--
-- Name: direccion direccion_cliente_id_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.direccion
    ADD CONSTRAINT direccion_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES core.cliente(id);


--
-- Name: direccion direccion_zona_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.direccion
    ADD CONSTRAINT direccion_zona_fkey FOREIGN KEY (zona) REFERENCES tr.zona(codigo);


--
-- Name: evento evento_servicio_id_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.evento
    ADD CONSTRAINT evento_servicio_id_fkey FOREIGN KEY (servicio_id) REFERENCES tr.servicio(id);


--
-- Name: servicio servicio_cliente_id_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio
    ADD CONSTRAINT servicio_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES core.cliente(id);


--
-- Name: servicio servicio_deposito_entrega_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio
    ADD CONSTRAINT servicio_deposito_entrega_fkey FOREIGN KEY (deposito_entrega) REFERENCES tr.deposito(codigo);


--
-- Name: servicio servicio_deposito_retiro_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio
    ADD CONSTRAINT servicio_deposito_retiro_fkey FOREIGN KEY (deposito_retiro) REFERENCES tr.deposito(codigo);


--
-- Name: servicio servicio_direccion_id_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio
    ADD CONSTRAINT servicio_direccion_id_fkey FOREIGN KEY (direccion_id) REFERENCES tr.direccion(id);


--
-- Name: servicio servicio_operacion_turno_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio
    ADD CONSTRAINT servicio_operacion_turno_fkey FOREIGN KEY (operacion, turno) REFERENCES tr.turno(operacion, turno);


--
-- Name: servicio servicio_zona_fkey; Type: FK CONSTRAINT; Schema: tr; Owner: -
--

ALTER TABLE ONLY tr.servicio
    ADD CONSTRAINT servicio_zona_fkey FOREIGN KEY (zona) REFERENCES tr.zona(codigo);


--
-- PostgreSQL database dump complete
--

\unrestrict h04l4mk2gY8J5kMgsiGZmBAHgXC3ZiE5ROyYB1ZMwlVpgCoXr7t4MYI8zRrWyia

