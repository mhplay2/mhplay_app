-- ============================================================================
-- MHplay — Master Complete SQL Migration for Supabase
-- Run this single script in Supabase SQL Editor to initialize tables, RLS, and catalog.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

CREATE TABLE IF NOT EXISTS public.usuarios (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  codigo TEXT NOT NULL UNIQUE,
  nombre TEXT NOT NULL,
  rol TEXT NOT NULL CHECK (rol IN ('superbanca', 'banca', 'listero', 'agencia')),
  padre_id BIGINT REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  usuario TEXT NOT NULL UNIQUE,
  clave_hash TEXT NOT NULL,
  comision_pct NUMERIC(5, 2) NOT NULL DEFAULT 0,
  tope_jugada NUMERIC(12, 2) NOT NULL DEFAULT 10000,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.bancas (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  usuario_id BIGINT NOT NULL UNIQUE REFERENCES public.usuarios(id) ON DELETE CASCADE,
  superbanca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  nombre TEXT NOT NULL,
  comision_pct NUMERIC(5, 2) NOT NULL DEFAULT 10,
  limite_riesgo NUMERIC(12, 2) NOT NULL DEFAULT 20000,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.agencias (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  usuario_id BIGINT NOT NULL UNIQUE REFERENCES public.usuarios(id) ON DELETE CASCADE,
  banca_id BIGINT REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  nombre TEXT NOT NULL,
  comision_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  tope_jugada NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  saldo_caja NUMERIC(12, 2) NOT NULL DEFAULT 0,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.loterias_sorteos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  codigo TEXT NOT NULL UNIQUE,
  nombre TEXT NOT NULL,
  multiplicador NUMERIC(8, 2) NOT NULL DEFAULT 30,
  conjunto_animales TEXT NOT NULL DEFAULT 'standard_38',
  animales_json JSONB NOT NULL,
  horarios_json JSONB NOT NULL,
  minutos_cierre INTEGER NOT NULL DEFAULT 5,
  apuesta_min NUMERIC(12, 2) NOT NULL DEFAULT 1,
  apuesta_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  moneda TEXT NOT NULL DEFAULT 'Bs.',
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  es_default BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.resultados_sorteos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE RESTRICT,
  fecha_sorteo DATE NOT NULL,
  hora_sorteo TEXT NOT NULL,
  numero_ganador TEXT NOT NULL,
  animal_ganador TEXT NOT NULL,
  tickets_ganadores INTEGER NOT NULL DEFAULT 0,
  total_premios NUMERIC(12, 2) NOT NULL DEFAULT 0,
  publicado_por_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (producto_id, fecha_sorteo, hora_sorteo)
);

CREATE TABLE IF NOT EXISTS public.tickets (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  serial TEXT NOT NULL UNIQUE,
  codigo_verificacion TEXT NOT NULL,
  agencia_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  vendido_por_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  moneda TEXT NOT NULL DEFAULT 'Bs.',
  monto_total NUMERIC(12, 2) NOT NULL,
  premio_total NUMERIC(12, 2) NOT NULL DEFAULT 0,
  estado TEXT NOT NULL DEFAULT 'pendiente' CHECK (estado IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.apuestas (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ticket_id BIGINT NOT NULL REFERENCES public.tickets(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE RESTRICT,
  fecha_sorteo DATE NOT NULL,
  hora_sorteo TEXT NOT NULL,
  numero_animal TEXT NOT NULL,
  nombre_animal TEXT NOT NULL,
  monto NUMERIC(12, 2) NOT NULL CHECK (monto > 0),
  multiplicador NUMERIC(8, 2) NOT NULL,
  premio_potencial NUMERIC(12, 2) NOT NULL,
  es_ganador BOOLEAN NOT NULL DEFAULT FALSE,
  monto_premio NUMERIC(12, 2) NOT NULL DEFAULT 0,
  evaluado BOOLEAN NOT NULL DEFAULT FALSE
);

-- Helper functions for Auth & Setup
CREATE OR REPLACE FUNCTION public.mhplay_auth_status()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_has_superbanca BOOLEAN;
  v_has_env_passcode BOOLEAN := TRUE;
BEGIN
  SELECT EXISTS(SELECT 1 FROM public.usuarios WHERE rol = 'superbanca') INTO v_has_superbanca;
  RETURN jsonb_build_object(
    'needsSetup', NOT v_has_superbanca,
    'hasEnvPasscode', v_has_env_passcode
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_setup_superbanca(
  p_superbanca_name TEXT,
  p_username TEXT,
  p_password TEXT,
  p_seed_starter_network BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_existing BIGINT;
  v_user_id BIGINT;
  v_token TEXT;
BEGIN
  SELECT id INTO v_existing FROM public.usuarios WHERE rol = 'superbanca' LIMIT 1;
  IF v_existing IS NOT NULL THEN
    RAISE EXCEPTION 'La Superbanca ya ha sido configurada previamente.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.usuarios (codigo, nombre, rol, usuario, clave_hash, comision_pct)
  VALUES ('SB-01', p_superbanca_name, 'superbanca', LOWER(TRIM(p_username)), extensions.crypt(p_password, extensions.gen_salt('bf')), 0)
  RETURNING id INTO v_user_id;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');

  RETURN jsonb_build_object(
    'token', v_token,
    'user', jsonb_build_object(
      'id', v_user_id,
      'codigo', 'SB-01',
      'nombre', p_superbanca_name,
      'rol', 'superbanca',
      'usuario', LOWER(TRIM(p_username))
    )
  );
END;
$$;

GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO anon, authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;
NOTIFY pgrst, 'reload schema';
