-- ============================================================================
-- MHplay — SCRIPT UNIFICADO COMPLETO PARA NUEVO SUPABASE (001 al 031)
-- Excluye: 017_mhplay_complete_master.sql (script alternativo)
-- Incluye al final: creacion de usuario Master (master / 291007)
-- Copiar y pegar completo en el SQL Editor de Supabase y ejecutar una vez.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- ARCHIVO: 001_mhplay_schema.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración Completa para Supabase (PostgreSQL + RLS + RPC JSON)
-- Compatible con Frontend Estático (Cloudflare Pages) y MHplay-Taquilla.exe
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- ----------------------------------------------------------------------------
-- 1. Tablas Principales del Sistema Jerárquico y Operativo
-- ----------------------------------------------------------------------------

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

CREATE INDEX IF NOT EXISTS idx_usuarios_padre_id ON public.usuarios(padre_id);
CREATE INDEX IF NOT EXISTS idx_usuarios_rol ON public.usuarios(rol);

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

CREATE TABLE IF NOT EXISTS public.listeros (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  usuario_id BIGINT NOT NULL UNIQUE REFERENCES public.usuarios(id) ON DELETE CASCADE,
  banca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  nombre TEXT NOT NULL,
  comision_pct NUMERIC(5, 2) NOT NULL DEFAULT 5,
  limite_riesgo NUMERIC(12, 2) NOT NULL DEFAULT 10000,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.agencias (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  usuario_id BIGINT NOT NULL UNIQUE REFERENCES public.usuarios(id) ON DELETE CASCADE,
  listero_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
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
  conjunto_animales TEXT NOT NULL DEFAULT 'standard_38' CHECK (conjunto_animales IN ('standard_38', 'extended_77', 'custom', 'triple_1000')),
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

CREATE TABLE IF NOT EXISTS public.topes_jugada (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nodo_id BIGINT REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  numero_animal TEXT,
  monto_maximo NUMERIC(12, 2) NOT NULL CHECK (monto_maximo > 0),
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  creado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_topes_lookup ON public.topes_jugada(nodo_id, producto_id, numero_animal);
CREATE UNIQUE INDEX IF NOT EXISTS idx_topes_unique_rule
  ON public.topes_jugada (
    COALESCE(nodo_id, -1),
    COALESCE(producto_id, -1),
    COALESCE(numero_animal, '')
  );

CREATE TABLE IF NOT EXISTS public.tickets (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  serial TEXT NOT NULL UNIQUE,
  codigo_verificacion TEXT NOT NULL,
  agencia_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  listero_id BIGINT REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  banca_id BIGINT REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  vendido_por_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
  moneda TEXT NOT NULL DEFAULT 'Bs.',
  monto_total NUMERIC(12, 2) NOT NULL,
  premio_total NUMERIC(12, 2) NOT NULL DEFAULT 0,
  estado TEXT NOT NULL DEFAULT 'pendiente' CHECK (estado IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado')),
  pagado_at TIMESTAMPTZ,
  pagado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  anulado_at TIMESTAMPTZ,
  motivo_anulacion TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_tickets_agencia ON public.tickets(agencia_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_tickets_serial ON public.tickets(serial);
CREATE INDEX IF NOT EXISTS idx_tickets_verificacion ON public.tickets(codigo_verificacion);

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
  evaluado BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_apuestas_draw ON public.apuestas(producto_id, fecha_sorteo, hora_sorteo);
CREATE INDEX IF NOT EXISTS idx_apuestas_ticket ON public.apuestas(ticket_id);

CREATE TABLE IF NOT EXISTS public.config_impresora (
  nodo_id BIGINT PRIMARY KEY REFERENCES public.usuarios(id) ON DELETE CASCADE,
  ancho_papel TEXT NOT NULL DEFAULT '58mm' CHECK (ancho_papel IN ('58mm', '80mm')),
  titulo_encabezado TEXT NOT NULL DEFAULT 'MHPLAY TAQUILLA',
  subtitulo_encabezado TEXT NOT NULL DEFAULT 'Taquilla Oficial de Animalitos',
  pie_pagina TEXT NOT NULL DEFAULT 'Conserve su ticket. Valido por 3 dias.',
  auto_imprimir BOOLEAN NOT NULL DEFAULT TRUE,
  mostrar_qr BOOLEAN NOT NULL DEFAULT TRUE,
  copias INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE IF NOT EXISTS public.sesiones (
  token_hash TEXT PRIMARY KEY,
  usuario_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  expires_at TIMESTAMPTZ NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_sesiones_expires ON public.sesiones(expires_at);

-- ----------------------------------------------------------------------------
-- 2. Integridad Jerárquica Estricta (Banca->Superbanca, Listero->Banca, Agencia->Listero)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.mhplay_enforce_hierarchy()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_parent_rol TEXT;
BEGIN
  IF NEW.rol = 'superbanca' THEN
    IF NEW.padre_id IS NOT NULL THEN
      RAISE EXCEPTION 'Una Superbanca no puede depender de un superior.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF NEW.padre_id IS NULL THEN
      RAISE EXCEPTION 'Debes seleccionar un superior directo para este nivel.' USING ERRCODE = 'P0001';
    END IF;
    SELECT rol INTO v_parent_rol FROM public.usuarios WHERE id = NEW.padre_id;
    IF v_parent_rol IS NULL THEN
      RAISE EXCEPTION 'El superior seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'banca' AND v_parent_rol <> 'superbanca' THEN
      RAISE EXCEPTION 'Una Banca solo puede depender de una Superbanca.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'listero' AND v_parent_rol <> 'banca' THEN
      RAISE EXCEPTION 'Un Listero solo puede depender de una Banca.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'agencia' AND v_parent_rol <> 'listero' THEN
      RAISE EXCEPTION 'Una Agencia solo puede depender de un Listero.' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_usuarios_enforce_hierarchy ON public.usuarios;
CREATE TRIGGER trg_usuarios_enforce_hierarchy
  BEFORE INSERT OR UPDATE OF rol, padre_id ON public.usuarios
  FOR EACH ROW
  EXECUTE FUNCTION public.mhplay_enforce_hierarchy();

-- ----------------------------------------------------------------------------
-- 3. Funciones Auxiliares de Autenticación por Cabecera + Subárbol RLS
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.mhplay_request_token()
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_headers JSONB;
  v_token TEXT;
BEGIN
  v_headers := COALESCE(NULLIF(current_setting('request.headers', TRUE), '')::jsonb, '{}'::jsonb);
  v_token := NULLIF(TRIM(COALESCE(v_headers ->> 'x-mhplay-token', '')), '');
  RETURN v_token;
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_current_usuario()
RETURNS public.usuarios
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_token TEXT;
  v_hash TEXT;
  v_user public.usuarios;
BEGIN
  v_token := public.mhplay_request_token();
  IF v_token IS NULL THEN
    RETURN NULL;
  END IF;

  v_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');

  SELECT u.*
  INTO v_user
  FROM public.sesiones s
  JOIN public.usuarios u ON u.id = s.usuario_id
  WHERE s.token_hash = v_hash
    AND s.expires_at > NOW()
    AND u.activo = TRUE
  LIMIT 1;

  RETURN v_user;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_current_usuario_id()
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT (public.mhplay_current_usuario()).id;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_current_usuario_rol()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT (public.mhplay_current_usuario()).rol;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_in_subtree(p_root_id BIGINT, p_target_id BIGINT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE tree AS (
    SELECT id FROM public.usuarios WHERE id = p_root_id
    UNION ALL
    SELECT u.id FROM public.usuarios u INNER JOIN tree t ON u.padre_id = t.id
  )
  SELECT EXISTS (SELECT 1 FROM tree WHERE id = p_target_id);
$$;

CREATE OR REPLACE FUNCTION public.mhplay_normalize_animal(p_raw TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_num INTEGER;
BEGIN
  IF v_t = '0' OR v_t = '00' THEN
    RETURN v_t;
  END IF;
  IF v_t ~ '^\d+$' THEN
    v_num := v_t::INTEGER;
    IF v_num = 0 THEN
      RETURN '0';
    ELSIF v_num < 10 THEN
      RETURN '0' || v_num::TEXT;
    ELSE
      RETURN v_num::TEXT;
    END IF;
  END IF;
  RETURN v_t;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_normalize_play(
  p_raw TEXT,
  p_animal_set TEXT DEFAULT 'standard_38'
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_num INTEGER;
BEGIN
  IF p_animal_set = 'triple_1000' THEN
    IF v_t ~ '^\d{1,3}$' THEN
      v_num := v_t::INTEGER;
      IF v_num >= 0 AND v_num <= 999 THEN
        RETURN LPAD(v_num::TEXT, 3, '0');
      END IF;
    END IF;
    RETURN v_t;
  END IF;
  RETURN public.mhplay_normalize_animal(v_t);
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. Row Level Security (RLS) Activado en Todas las Tablas
-- ----------------------------------------------------------------------------

ALTER TABLE public.usuarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bancas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.listeros ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.agencias ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.loterias_sorteos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.resultados_sorteos ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.topes_jugada ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.apuestas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.config_impresora ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sesiones ENABLE ROW LEVEL SECURITY;

-- usuarios
DROP POLICY IF EXISTS usuarios_select_subtree ON public.usuarios;
CREATE POLICY usuarios_select_subtree ON public.usuarios
  FOR SELECT USING (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), id)
  );

DROP POLICY IF EXISTS usuarios_insert_admin ON public.usuarios;
CREATE POLICY usuarios_insert_admin ON public.usuarios
  FOR INSERT WITH CHECK (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca', 'listero')
    AND padre_id IS NOT NULL
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), padre_id)
  );

DROP POLICY IF EXISTS usuarios_update_subtree ON public.usuarios;
CREATE POLICY usuarios_update_subtree ON public.usuarios
  FOR UPDATE USING (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca', 'listero')
    AND id <> public.mhplay_current_usuario_id()
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), id)
  );

-- bancas
DROP POLICY IF EXISTS bancas_select_subtree ON public.bancas;
CREATE POLICY bancas_select_subtree ON public.bancas
  FOR SELECT USING (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND (
      public.mhplay_current_usuario_rol() = 'superbanca'
      OR usuario_id = public.mhplay_current_usuario_id()
      OR public.mhplay_in_subtree(usuario_id, public.mhplay_current_usuario_id())
    )
  );

-- listeros
DROP POLICY IF EXISTS listeros_select_subtree ON public.listeros;
CREATE POLICY listeros_select_subtree ON public.listeros
  FOR SELECT USING (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND (
      public.mhplay_in_subtree(public.mhplay_current_usuario_id(), usuario_id)
      OR usuario_id = public.mhplay_current_usuario_id()
    )
  );

-- agencias
DROP POLICY IF EXISTS agencias_select_subtree ON public.agencias;
CREATE POLICY agencias_select_subtree ON public.agencias
  FOR SELECT USING (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), usuario_id)
  );

-- loterias_sorteos
DROP POLICY IF EXISTS loterias_select_authed ON public.loterias_sorteos;
CREATE POLICY loterias_select_authed ON public.loterias_sorteos
  FOR SELECT USING (public.mhplay_current_usuario_id() IS NOT NULL);

DROP POLICY IF EXISTS loterias_manage_admin ON public.loterias_sorteos;
CREATE POLICY loterias_manage_admin ON public.loterias_sorteos
  FOR ALL USING (public.mhplay_current_usuario_rol() IN ('superbanca', 'banca'))
  WITH CHECK (public.mhplay_current_usuario_rol() IN ('superbanca', 'banca'));

-- resultados_sorteos
DROP POLICY IF EXISTS resultados_select_authed ON public.resultados_sorteos;
CREATE POLICY resultados_select_authed ON public.resultados_sorteos
  FOR SELECT USING (public.mhplay_current_usuario_id() IS NOT NULL);

DROP POLICY IF EXISTS resultados_insert_admin ON public.resultados_sorteos;
CREATE POLICY resultados_insert_admin ON public.resultados_sorteos
  FOR INSERT WITH CHECK (public.mhplay_current_usuario_rol() IN ('superbanca', 'banca'));

-- topes_jugada
DROP POLICY IF EXISTS topes_select_authed ON public.topes_jugada;
CREATE POLICY topes_select_authed ON public.topes_jugada
  FOR SELECT USING (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND (
      nodo_id IS NULL
      OR public.mhplay_in_subtree(public.mhplay_current_usuario_id(), nodo_id)
      OR public.mhplay_in_subtree(nodo_id, public.mhplay_current_usuario_id())
    )
  );

DROP POLICY IF EXISTS topes_manage_admin ON public.topes_jugada;
CREATE POLICY topes_manage_admin ON public.topes_jugada
  FOR ALL USING (
    public.mhplay_current_usuario_rol() = 'superbanca'
    OR (
      public.mhplay_current_usuario_rol() IN ('banca', 'listero')
      AND nodo_id IS NOT NULL
      AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), nodo_id)
    )
  )
  WITH CHECK (
    public.mhplay_current_usuario_rol() = 'superbanca'
    OR (
      public.mhplay_current_usuario_rol() IN ('banca', 'listero')
      AND nodo_id IS NOT NULL
      AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), nodo_id)
    )
  );

-- tickets
DROP POLICY IF EXISTS tickets_select_subtree ON public.tickets;
CREATE POLICY tickets_select_subtree ON public.tickets
  FOR SELECT USING (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), agencia_id)
  );

DROP POLICY IF EXISTS tickets_insert_subtree ON public.tickets;
CREATE POLICY tickets_insert_subtree ON public.tickets
  FOR INSERT WITH CHECK (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), agencia_id)
  );

DROP POLICY IF EXISTS tickets_update_subtree ON public.tickets;
CREATE POLICY tickets_update_subtree ON public.tickets
  FOR UPDATE USING (
    public.mhplay_current_usuario_id() IS NOT NULL
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), agencia_id)
  );

-- apuestas
DROP POLICY IF EXISTS apuestas_select_subtree ON public.apuestas;
CREATE POLICY apuestas_select_subtree ON public.apuestas
  FOR SELECT USING (
    EXISTS (
      SELECT 1 FROM public.tickets t
      WHERE t.id = apuestas.ticket_id
        AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), t.agencia_id)
    )
  );

DROP POLICY IF EXISTS apuestas_insert_subtree ON public.apuestas;
CREATE POLICY apuestas_insert_subtree ON public.apuestas
  FOR INSERT WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.tickets t
      WHERE t.id = apuestas.ticket_id
        AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), t.agencia_id)
    )
  );

-- config_impresora
DROP POLICY IF EXISTS impresora_own_policy ON public.config_impresora;
CREATE POLICY impresora_own_policy ON public.config_impresora
  FOR ALL USING (nodo_id = public.mhplay_current_usuario_id())
  WITH CHECK (nodo_id = public.mhplay_current_usuario_id());

-- sesiones: bloqueado al acceso directo desde clientes
DROP POLICY IF EXISTS sesiones_deny_all ON public.sesiones;
CREATE POLICY sesiones_deny_all ON public.sesiones FOR ALL USING (FALSE);

-- ----------------------------------------------------------------------------
-- 5. Seed Inicial de las 6 Loterías de Animalitos Venezolanas
-- ----------------------------------------------------------------------------

INSERT INTO public.loterias_sorteos (
  codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
  minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
)
SELECT
  v.codigo,
  v.nombre,
  v.multiplicador,
  v.conjunto_animales,
  CASE WHEN v.conjunto_animales = 'extended_77' THEN v.ext_77 ELSE v.std_38 END,
  v.horarios_json,
  5, 1, 5000, 'Bs.', TRUE, TRUE
FROM (
  WITH base_sets AS (
    SELECT
      '[
        {"number":"0","name":"Delfín"},{"number":"00","name":"Ballena"},{"number":"01","name":"Carnero"},
        {"number":"02","name":"Toro"},{"number":"03","name":"Ciempiés"},{"number":"04","name":"Alacrán"},
        {"number":"05","name":"León"},{"number":"06","name":"Rana"},{"number":"07","name":"Perico"},
        {"number":"08","name":"Ratón"},{"number":"09","name":"Águila"},{"number":"10","name":"Tigre"},
        {"number":"11","name":"Gato"},{"number":"12","name":"Caballo"},{"number":"13","name":"Mono"},
        {"number":"14","name":"Paloma"},{"number":"15","name":"Zorro"},{"number":"16","name":"Oso"},
        {"number":"17","name":"Pavo"},{"number":"18","name":"Burro"},{"number":"19","name":"Chivo"},
        {"number":"20","name":"Cochino"},{"number":"21","name":"Gallo"},{"number":"22","name":"Camello"},
        {"number":"23","name":"Cebra"},{"number":"24","name":"Iguana"},{"number":"25","name":"Gallina"},
        {"number":"26","name":"Vaca"},{"number":"27","name":"Perro"},{"number":"28","name":"Zamuro"},
        {"number":"29","name":"Elefante"},{"number":"30","name":"Caimán"},{"number":"31","name":"Lapa"},
        {"number":"32","name":"Ardilla"},{"number":"33","name":"Pescado"},{"number":"34","name":"Venado"},
        {"number":"35","name":"Jirafa"},{"number":"36","name":"Culebra"}
      ]'::jsonb AS std_38,
      '[
        {"number":"0","name":"Delfín"},{"number":"00","name":"Ballena"},{"number":"01","name":"Carnero"},
        {"number":"02","name":"Toro"},{"number":"03","name":"Ciempiés"},{"number":"04","name":"Alacrán"},
        {"number":"05","name":"León"},{"number":"06","name":"Rana"},{"number":"07","name":"Perico"},
        {"number":"08","name":"Ratón"},{"number":"09","name":"Águila"},{"number":"10","name":"Tigre"},
        {"number":"11","name":"Gato"},{"number":"12","name":"Caballo"},{"number":"13","name":"Mono"},
        {"number":"14","name":"Paloma"},{"number":"15","name":"Zorro"},{"number":"16","name":"Oso"},
        {"number":"17","name":"Pavo"},{"number":"18","name":"Burro"},{"number":"19","name":"Chivo"},
        {"number":"20","name":"Cochino"},{"number":"21","name":"Gallo"},{"number":"22","name":"Camello"},
        {"number":"23","name":"Cebra"},{"number":"24","name":"Iguana"},{"number":"25","name":"Gallina"},
        {"number":"26","name":"Vaca"},{"number":"27","name":"Perro"},{"number":"28","name":"Zamuro"},
        {"number":"29","name":"Elefante"},{"number":"30","name":"Caimán"},{"number":"31","name":"Lapa"},
        {"number":"32","name":"Ardilla"},{"number":"33","name":"Pescado"},{"number":"34","name":"Venado"},
        {"number":"35","name":"Jirafa"},{"number":"36","name":"Culebra"},{"number":"37","name":"Hormiga"},
        {"number":"38","name":"Escorpión"},{"number":"39","name":"Conejo"},{"number":"40","name":"Avispa"},
        {"number":"41","name":"Canguro"},{"number":"42","name":"Tucán"},{"number":"43","name":"Mariposa"},
        {"number":"44","name":"Chigüire"},{"number":"45","name":"Garza"},{"number":"46","name":"Puma"},
        {"number":"47","name":"Pavo Real"},{"number":"48","name":"Puercoespín"},{"number":"49","name":"Pereza"},
        {"number":"50","name":"Canario"},{"number":"51","name":"Pelícano"},{"number":"52","name":"Pulpo"},
        {"number":"53","name":"Caracol"},{"number":"54","name":"Grillo"},{"number":"55","name":"Oso Hormiguero"},
        {"number":"56","name":"Tiburón"},{"number":"57","name":"Pato"},{"number":"58","name":"Ciervo"},
        {"number":"59","name":"Pantera"},{"number":"60","name":"Camaleón"},{"number":"61","name":"Panda"},
        {"number":"62","name":"Cachicamo"},{"number":"63","name":"Cangrejo"},{"number":"64","name":"Gavilán"},
        {"number":"65","name":"Araña"},{"number":"66","name":"Lobo"},{"number":"67","name":"Avestruz"},
        {"number":"68","name":"Jaguar"},{"number":"69","name":"Nutria"},{"number":"70","name":"Bisonte"},
        {"number":"71","name":"Guacamaya"},{"number":"72","name":"Gorila"},{"number":"73","name":"Hipopótamo"},
        {"number":"74","name":"Turpial"},{"number":"75","name":"Guácharo"}
      ]'::jsonb AS ext_77,
      '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb AS h_on,
      '["09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30"]'::jsonb AS h_half
  )
  SELECT 'GA' AS codigo, 'Guácharo Activo' AS nombre, 60::numeric AS multiplicador, 'extended_77' AS conjunto_animales, h_on AS horarios_json, std_38, ext_77 FROM base_sets
  UNION ALL
  SELECT 'LA', 'Lotto Activo', 30, 'standard_38', h_on, std_38, ext_77 FROM base_sets
  UNION ALL
  SELECT 'GR', 'La Granjita', 30, 'standard_38', h_on, std_38, ext_77 FROM base_sets
  UNION ALL
  SELECT 'SP', 'Selva Plus', 30, 'standard_38', h_on, std_38, ext_77 FROM base_sets
  UNION ALL
  SELECT 'LC', 'Loto Chaima', 30, 'standard_38', h_on, std_38, ext_77 FROM base_sets
  UNION ALL
  SELECT 'GU', 'Guacharito', 30, 'standard_38', h_half, std_38, ext_77 FROM base_sets
) v
ON CONFLICT (codigo) DO NOTHING;

-- Seed Inicial de Loterías de Triples Venezolanos (000–999)
INSERT INTO public.loterias_sorteos (
  codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
  minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
)
VALUES
  (
    'TA', 'Trío Activo', 600, 'triple_1000', '[]'::jsonb,
    '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TF', 'Triple Fácil', 600, 'triple_1000', '[]'::jsonb,
    '["13:00","16:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TZ', 'Triple Zulia', 600, 'triple_1000', '[]'::jsonb,
    '["12:45","16:45","19:05"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TC', 'Triple Chance', 600, 'triple_1000', '[]'::jsonb,
    '["13:00","16:30","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TZM', 'Triple Zamora', 600, 'triple_1000', '[]'::jsonb,
    '["12:00","16:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  )
ON CONFLICT (codigo) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 6. Funciones RPC JSON para Web Estática y MHplay-Taquilla.exe
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.mhplay_format_node(p_u public.usuarios)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_u.id,
    'code', p_u.codigo,
    'name', p_u.nombre,
    'role', p_u.rol,
    'parent_id', p_u.padre_id,
    'parent_name', (SELECT p.nombre FROM public.usuarios p WHERE p.id = p_u.padre_id),
    'username', p_u.usuario,
    'commission_pct', p_u.comision_pct::float8,
    'max_bet_limit', p_u.tope_jugada::float8,
    'active', CASE WHEN p_u.activo THEN 1 ELSE 0 END,
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

CREATE OR REPLACE FUNCTION public.mhplay_format_ticket(p_ticket_id BIGINT)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', t.id,
    'serial', t.serial,
    'verification_code', t.codigo_verificacion,
    'agency_id', t.agencia_id,
    'agency_name', ag.nombre,
    'agency_code', ag.codigo,
    'listero_id', t.listero_id,
    'banca_id', t.banca_id,
    'sold_by_user_id', t.vendido_por_id,
    'sold_by_name', seller.nombre,
    'currency', t.moneda,
    'total_amount', t.monto_total::float8,
    'total_prize', t.premio_total::float8,
    'status', t.estado,
    'paid_at', CASE WHEN t.pagado_at IS NULL THEN NULL ELSE to_char(t.pagado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'paid_by_name', payer.nombre,
    'voided_at', CASE WHEN t.anulado_at IS NULL THEN NULL ELSE to_char(t.anulado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'void_reason', t.motivo_anulacion,
    'created_at', to_char(t.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS'),
    'items', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', a.id,
          'ticket_id', a.ticket_id,
          'product_id', a.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'draw_date', a.fecha_sorteo::text,
          'draw_time', a.hora_sorteo,
          'animal_number', a.numero_animal,
          'animal_name', a.nombre_animal,
          'amount', a.monto::float8,
          'payout_multiplier', a.multiplicador::float8,
          'potential_prize', a.premio_potencial::float8,
          'is_winner', CASE WHEN a.es_ganador THEN 1 ELSE 0 END,
          'prize_amount', a.monto_premio::float8,
          'evaluated', CASE WHEN a.evaluado THEN 1 ELSE 0 END
        )
        ORDER BY a.id ASC
      )
      FROM public.apuestas a
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      WHERE a.ticket_id = t.id
    ), '[]'::jsonb)
  )
  FROM public.tickets t
  JOIN public.usuarios ag ON ag.id = t.agencia_id
  JOIN public.usuarios seller ON seller.id = t.vendido_por_id
  LEFT JOIN public.usuarios payer ON payer.id = t.pagado_por_id
  WHERE t.id = p_ticket_id;
$$;

-- 6.1 Estado inicial
CREATE OR REPLACE FUNCTION public.mhplay_auth_status()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'needsSetup', NOT EXISTS (SELECT 1 FROM public.usuarios WHERE rol = 'superbanca'),
    'hasEnvPasscode', FALSE
  );
$$;

-- 6.2 Configuración inicial de Superbanca (una sola vez)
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
  v_name TEXT := LEFT(TRIM(COALESCE(p_superbanca_name, 'Superbanca Principal')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_sb public.usuarios;
  v_banca public.usuarios;
  v_listero public.usuarios;
  v_agencia public.usuarios;
  v_hash TEXT;
  v_token TEXT;
  v_token_hash TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE rol = 'superbanca') THEN
    RAISE EXCEPTION 'La Superbanca principal ya fue configurada.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario Superbanca debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;

  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo)
  VALUES ('SB-01', CASE WHEN v_name = '' THEN 'Superbanca Principal' ELSE v_name END, 'superbanca', NULL, v_user, v_hash, 0, 50000, TRUE)
  RETURNING * INTO v_sb;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_sb.id, UPPER(v_sb.nombre), 'Panel Administrativo MHplay')
  ON CONFLICT (nodo_id) DO NOTHING;

  -- Tope general por defecto
  INSERT INTO public.topes_jugada (nodo_id, producto_id, numero_animal, monto_maximo, activo, creado_por_id)
  VALUES (NULL, NULL, NULL, 50000, TRUE, v_sb.id);

  IF p_seed_starter_network THEN
    INSERT INTO public.usuarios (codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo)
    VALUES ('BN-01', 'Banca Central', 'banca', v_sb.id, 'banca1', v_hash, 10, 20000, TRUE)
    RETURNING * INTO v_banca;

    INSERT INTO public.bancas (usuario_id, superbanca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_banca.id, v_sb.id, v_banca.nombre, 10, 20000);

    INSERT INTO public.usuarios (codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo)
    VALUES ('LS-01', 'Listero Zona Norte', 'listero', v_banca.id, 'listero1', v_hash, 5, 10000, TRUE)
    RETURNING * INTO v_listero;

    INSERT INTO public.listeros (usuario_id, banca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_listero.id, v_banca.id, v_listero.nombre, 5, 10000);

    INSERT INTO public.usuarios (codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo)
    VALUES ('AG-001', 'Taquilla 01 - Centro', 'agencia', v_listero.id, 'agencia1', v_hash, 15, 5000, TRUE)
    RETURNING * INTO v_agencia;

    INSERT INTO public.agencias (usuario_id, listero_id, banca_id, nombre, comision_pct, tope_jugada)
    VALUES (v_agencia.id, v_listero.id, v_banca.id, v_agencia.nombre, 15, 5000);

    INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
    VALUES (v_agencia.id, 'MHPLAY TAQUILLA 01', 'Taquilla Oficial de Animalitos')
    ON CONFLICT (nodo_id) DO NOTHING;
  END IF;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
  INSERT INTO public.sesiones (token_hash, usuario_id, expires_at)
  VALUES (v_token_hash, v_sb.id, NOW() + INTERVAL '16 hours');

  RETURN jsonb_build_object(
    'token', v_token,
    'user', public.mhplay_format_node(v_sb)
  );
END;
$$;

-- 6.3 Login (Panel Banca o Taquilla Web/Windows .exe)
CREATE OR REPLACE FUNCTION public.mhplay_login(
  p_username TEXT,
  p_password TEXT,
  p_portal TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_user_str TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_u public.usuarios;
  v_token TEXT;
  v_token_hash TEXT;
BEGIN
  IF v_user_str = '' OR COALESCE(p_password, '') = '' THEN
    RAISE EXCEPTION 'Ingresa usuario y contraseña.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_u FROM public.usuarios WHERE usuario = v_user_str LIMIT 1;
  IF v_u.id IS NULL THEN
    RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT v_u.activo THEN
    RAISE EXCEPTION 'Esta cuenta está suspendida. Contacta a tu superior.' USING ERRCODE = 'P0001';
  END IF;
  IF v_u.clave_hash <> extensions.crypt(p_password, v_u.clave_hash) THEN
    RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
  END IF;

  IF p_portal = 'banca' AND v_u.rol = 'agencia' THEN
    RAISE EXCEPTION 'Las cuentas de Agencia / Taquilla operan únicamente desde el portal /taquilla.' USING ERRCODE = 'P0001';
  END IF;
  IF p_portal = 'taquilla' AND v_u.rol <> 'agencia' THEN
    RAISE EXCEPTION 'El portal Taquilla es exclusivo para cuentas de Agencia / Taquilla.' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.sesiones WHERE expires_at < NOW();
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
  INSERT INTO public.sesiones (token_hash, usuario_id, expires_at)
  VALUES (v_token_hash, v_u.id, NOW() + INTERVAL '16 hours');

  RETURN jsonb_build_object(
    'token', v_token,
    'user', public.mhplay_format_node(v_u)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_logout()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_token TEXT := public.mhplay_request_token();
  v_hash TEXT;
BEGIN
  IF v_token IS NOT NULL THEN
    v_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
    DELETE FROM public.sesiones WHERE token_hash = v_hash;
  END IF;
  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

-- 6.4 Jerarquía
CREATE OR REPLACE FUNCTION public.mhplay_get_hierarchy()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'nodes', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_node(u) ORDER BY
        CASE u.rol WHEN 'superbanca' THEN 1 WHEN 'banca' THEN 2 WHEN 'listero' THEN 3 ELSE 4 END, u.id ASC)
      FROM public.usuarios u
      WHERE public.mhplay_in_subtree(v_me.id, u.id)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_node(
  p_name TEXT,
  p_role TEXT,
  p_parent_id BIGINT,
  p_username TEXT,
  p_password TEXT,
  p_commission_pct NUMERIC DEFAULT 10,
  p_max_bet_limit NUMERIC DEFAULT 5000
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_parent public.usuarios;
  v_banca_id BIGINT;
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_prefix TEXT;
  v_code TEXT;
  v_hash TEXT;
  v_new public.usuarios;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'agencia' THEN
    RAISE EXCEPTION 'Las agencias no pueden crear cuentas en la red.' USING ERRCODE = 'P0001';
  END IF;
  IF p_role NOT IN ('banca', 'listero', 'agencia') THEN
    RAISE EXCEPTION 'Rol inválido.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'banca' AND p_role = 'banca' THEN
    RAISE EXCEPTION 'No tienes permisos para crear Bancas.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'listero' AND p_role <> 'agencia' THEN
    RAISE EXCEPTION 'Un Listero solo puede crear Agencias / Taquillas.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre comercial válido.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_in_subtree(v_me.id, p_parent_id) THEN
    RAISE EXCEPTION 'No puedes asignar cuentas fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_parent FROM public.usuarios WHERE id = p_parent_id AND activo = TRUE;
  IF v_parent.id IS NULL THEN
    RAISE EXCEPTION 'El superior seleccionado no existe o está suspendido.' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_prefix := CASE p_role WHEN 'banca' THEN 'BN' WHEN 'listero' THEN 'LS' ELSE 'AG' END;
  v_code := v_prefix || '-' || UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo)
  VALUES (
    v_code,
    v_name,
    p_role,
    v_parent.id,
    v_user,
    v_hash,
    GREATEST(0, LEAST(100, COALESCE(p_commission_pct, 0))),
    GREATEST(1, COALESCE(p_max_bet_limit, 5000)),
    TRUE
  )
  RETURNING * INTO v_new;

  IF p_role = 'banca' THEN
    INSERT INTO public.bancas (usuario_id, superbanca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
  ELSIF p_role = 'listero' THEN
    INSERT INTO public.listeros (usuario_id, banca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
  ELSIF p_role = 'agencia' THEN
    v_banca_id := v_parent.padre_id;
    INSERT INTO public.agencias (usuario_id, listero_id, banca_id, nombre, comision_pct, tope_jugada)
    VALUES (v_new.id, v_parent.id, v_banca_id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
    INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
    VALUES (v_new.id, UPPER(v_new.nombre), 'Taquilla Oficial de Animalitos')
    ON CONFLICT (nodo_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_new));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_update_node(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_hash TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'agencia' THEN
    RAISE EXCEPTION 'Sin permisos administrativos.' USING ERRCODE = 'P0001';
  END IF;
  IF p_id = v_me.id THEN
    RAISE EXCEPTION 'No puedes modificar tu propia cuenta desde aquí.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_in_subtree(v_me.id, p_id) THEN
    RAISE EXCEPTION 'Nodo fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_id;
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Cuenta no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    comision_pct = COALESCE(GREATEST(0, LEAST(100, p_commission_pct)), v_target.comision_pct),
    tope_jugada = COALESCE(GREATEST(1, p_max_bet_limit), v_target.tope_jugada),
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash
  WHERE id = p_id
  RETURNING * INTO v_updated;

  UPDATE public.bancas SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;
  UPDATE public.listeros SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;
  UPDATE public.agencias SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, tope_jugada = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_id;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_updated));
END;
$$;

-- 6.5 Loterías y Productos
CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', ls.id,
          'code', ls.codigo,
          'name', ls.nombre,
          'payout_multiplier', ls.multiplicador::float8,
          'animal_set', ls.conjunto_animales,
          'animals', ls.animales_json,
          'draw_times', ls.horarios_json,
          'close_minutes_before', ls.minutos_cierre,
          'min_bet', ls.apuesta_min::float8,
          'max_bet', ls.apuesta_max::float8,
          'currency', ls.moneda,
          'active', CASE WHEN ls.activo THEN 1 ELSE 0 END,
          'is_default', CASE WHEN ls.es_default THEN 1 ELSE 0 END,
          'created_at', to_char(ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_set TEXT := CASE
    WHEN p_animal_set IN ('standard_38', 'extended_77', 'custom', 'triple_1000') THEN p_animal_set
    ELSE 'standard_38'
  END;
  v_animals JSONB;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF v_set = 'triple_1000' THEN
    v_animals := '[]'::jsonb;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(2000, p_payout_multiplier)),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_created.id,
      'code', v_created.codigo,
      'name', v_created.nombre,
      'payout_multiplier', v_created.multiplicador::float8,
      'animal_set', v_created.conjunto_animales,
      'animals', v_created.animales_json,
      'draw_times', v_created.horarios_json,
      'close_minutes_before', v_created.minutos_cierre,
      'min_bet', v_created.apuesta_min::float8,
      'max_bet', v_created.apuesta_max::float8,
      'currency', v_created.moneda,
      'active', 1,
      'is_default', 0,
      'created_at', to_char(v_created.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_update_product(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_payout_multiplier NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_min_bet NUMERIC DEFAULT NULL,
  p_max_bet NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_draw_times JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_existing public.loterias_sorteos;
  v_updated public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca') THEN
    RAISE EXCEPTION 'No tienes permisos para editar productos.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_existing FROM public.loterias_sorteos WHERE id = p_id;
  IF v_existing.id IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.loterias_sorteos
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_existing.nombre),
    multiplicador = COALESCE(GREATEST(1, p_payout_multiplier), v_existing.multiplicador),
    activo = COALESCE(p_active, v_existing.activo),
    apuesta_min = COALESCE(GREATEST(0.01, p_min_bet), v_existing.apuesta_min),
    apuesta_max = COALESCE(GREATEST(0.01, p_max_bet), v_existing.apuesta_max),
    moneda = COALESCE(NULLIF(TRIM(p_currency), ''), v_existing.moneda),
    horarios_json = COALESCE(p_draw_times, v_existing.horarios_json)
  WHERE id = p_id
  RETURNING * INTO v_updated;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_updated.id,
      'code', v_updated.codigo,
      'name', v_updated.nombre,
      'payout_multiplier', v_updated.multiplicador::float8,
      'animal_set', v_updated.conjunto_animales,
      'animals', v_updated.animales_json,
      'draw_times', v_updated.horarios_json,
      'close_minutes_before', v_updated.minutos_cierre,
      'min_bet', v_updated.apuesta_min::float8,
      'max_bet', v_updated.apuesta_max::float8,
      'currency', v_updated.moneda,
      'active', CASE WHEN v_updated.activo THEN 1 ELSE 0 END,
      'is_default', CASE WHEN v_updated.es_default THEN 1 ELSE 0 END,
      'created_at', to_char(v_updated.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- 6.6 Topes de Jugada y Validación de Cupos en Cascada por Red
CREATE OR REPLACE FUNCTION public.mhplay_effective_node_tope(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT tj.monto_maximo
  FROM public.topes_jugada tj
  WHERE tj.activo = TRUE
    AND tj.nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND (
      tj.producto_id IS NULL
      OR (p_producto_id IS NOT NULL AND tj.producto_id = p_producto_id)
    )
    AND (
      tj.numero_animal IS NULL
      OR (p_numero_animal IS NOT NULL AND tj.numero_animal = p_numero_animal)
    )
  ORDER BY
    CASE WHEN tj.producto_id IS NOT NULL THEN 0 ELSE 1 END,
    CASE WHEN tj.numero_animal IS NOT NULL THEN 0 ELSE 1 END,
    tj.id DESC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_topes()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'topes', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'monto_maximo', tj.monto_maximo::float8,
          'activo', tj.activo,
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY
          CASE
            WHEN tj.nodo_id IS NULL THEN 0
            WHEN u.rol = 'superbanca' THEN 1
            WHEN u.rol = 'banca' THEN 2
            WHEN u.rol = 'listero' THEN 3
            ELSE 4
          END,
          u.nombre NULLS FIRST,
          ls.nombre NULLS FIRST,
          tj.numero_animal NULLS FIRST,
          tj.id DESC
      )
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      WHERE tj.nodo_id IS NULL
         OR public.mhplay_in_subtree(v_me.id, tj.nodo_id)
         OR public.mhplay_in_subtree(tj.nodo_id, v_me.id)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_anc RECORD;
  v_anc_cap NUMERIC;
  v_global_cap NUMERIC;
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar cupos y topes.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol <> 'superbanca' THEN
    RAISE EXCEPTION 'Solo Superbanca puede configurar cupos globales de toda la red.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL THEN
    IF NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_target FROM public.usuarios WHERE id = p_nodo_id;
    IF v_target.id IS NULL THEN
      RAISE EXCEPTION 'El nodo seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  IF COALESCE(p_monto_maximo, 0) <= 0 THEN
    RAISE EXCEPTION 'El monto del cupo debe ser mayor a 0.' USING ERRCODE = 'P0001';
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'El producto seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  IF COALESCE(p_activo, TRUE) AND p_nodo_id IS NOT NULL AND v_target.rol <> 'superbanca' THEN
    v_global_cap := public.mhplay_effective_node_tope(NULL, p_producto_id, v_norm_num);
    IF v_global_cap IS NOT NULL AND p_monto_maximo > v_global_cap THEN
      RAISE EXCEPTION 'Candado jerárquico: el cupo Bs. % para % supera el límite general de Superbanca / Red (Bs. %).',
        ROUND(p_monto_maximo, 2), v_target.nombre, ROUND(v_global_cap, 2)
        USING ERRCODE = 'P0001';
    END IF;

    FOR v_anc IN
      WITH RECURSIVE chain AS (
        SELECT padre_id AS uid FROM public.usuarios WHERE id = p_nodo_id AND padre_id IS NOT NULL
        UNION ALL
        SELECT u.padre_id FROM public.usuarios u INNER JOIN chain c ON u.id = c.uid WHERE u.padre_id IS NOT NULL
      )
      SELECT u.id, u.nombre, u.rol
      FROM chain c
      JOIN public.usuarios u ON u.id = c.uid
    LOOP
      v_anc_cap := public.mhplay_effective_node_tope(v_anc.id, p_producto_id, v_norm_num);
      IF v_anc_cap IS NOT NULL AND p_monto_maximo > v_anc_cap THEN
        RAISE EXCEPTION 'Candado jerárquico: el cupo Bs. % supera el máximo de % "%" (Bs. %).',
          ROUND(p_monto_maximo, 2), UPPER(v_anc.rol), v_anc.nombre, ROUND(v_anc_cap, 2)
          USING ERRCODE = 'P0001';
      END IF;
    END LOOP;
  END IF;

  UPDATE public.topes_jugada
  SET
    monto_maximo = ROUND(p_monto_maximo, 2),
    activo = COALESCE(p_activo, TRUE),
    creado_por_id = v_me.id
  WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND producto_id IS NOT DISTINCT FROM p_producto_id
    AND numero_animal IS NOT DISTINCT FROM v_norm_num
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    INSERT INTO public.topes_jugada (nodo_id, producto_id, numero_animal, monto_maximo, activo, creado_por_id)
    VALUES (p_nodo_id, p_producto_id, v_norm_num, ROUND(p_monto_maximo, 2), COALESCE(p_activo, TRUE), v_me.id)
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_delete_tope(p_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_tope public.topes_jugada;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_tope FROM public.topes_jugada WHERE id = p_id;
  IF v_tope.id IS NULL THEN
    RAISE EXCEPTION 'Tope no encontrado.' USING ERRCODE = 'P0001';
  END IF;
  IF v_tope.nodo_id IS NULL AND v_me.rol <> 'superbanca' THEN
    RAISE EXCEPTION 'Solo Superbanca puede eliminar topes globales.' USING ERRCODE = 'P0001';
  END IF;
  IF v_tope.nodo_id IS NOT NULL AND NOT public.mhplay_in_subtree(v_me.id, v_tope.nodo_id) THEN
    RAISE EXCEPTION 'Sin permiso para eliminar este tope.' USING ERRCODE = 'P0001';
  END IF;
  DELETE FROM public.topes_jugada WHERE id = p_id;
  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_prod.conjunto_animales = 'triple_1000' AND v_num !~ '^\d{3}$' THEN
      v_errors := v_errors || jsonb_build_array('Número "' || v_num || '" inválido para ' || v_prod.nombre || ' (000 a 999).');
      CONTINUE;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
          ', disponible ' || ROUND(GREATEST(0, v_sb_cap - v_sold), 2) || '.'
        );
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

-- 6.7 Venta de Ticket: INSERT directo en tickets y apuestas + validación en cascada por red
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := v_prod.moneda;
    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      IF v_num !~ '^\d{3}$' THEN
        RAISE EXCEPTION 'Número "%" no válido para % (debe ser de 000 a 999).', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a
      WHERE a ->> 'number' = v_num
      LIMIT 1;
      IF v_animal_name IS NULL THEN
        RAISE EXCEPTION 'Número "%" no válido para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo Bs. %, vendido Bs. %, disponible Bs. %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        ROUND(v_agency_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_listero_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_banca_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_sb_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_animal_name := 'Triple';
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a WHERE a ->> 'number' = v_num LIMIT 1;
    END IF;

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_cupos_status(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE
    WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE
    ELSE (NOW() AT TIME ZONE 'America/Caracas')::DATE
  END;
  v_rules JSONB;
  v_hot JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  WITH my_bets AS (
    SELECT
      t.agencia_id,
      t.listero_id,
      t.banca_id,
      a.producto_id,
      ls.codigo AS producto_codigo,
      ls.nombre AS producto_nombre,
      ls.conjunto_animales,
      ls.apuesta_max,
      a.hora_sorteo,
      a.numero_animal,
      a.nombre_animal,
      a.monto
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND public.mhplay_in_subtree(v_me.id, t.agencia_id)
  )
  SELECT COALESCE((
    SELECT jsonb_agg(row_json ORDER BY porcentaje_pico DESC, monto_maximo ASC)
    FROM (
      SELECT
        tj.monto_maximo,
        COALESCE(peak.pico_vendido, 0) AS pico_vendido,
        CASE
          WHEN tj.monto_maximo > 0 THEN ROUND((COALESCE(peak.pico_vendido, 0) / tj.monto_maximo) * 100, 1)
          ELSE 0
        END AS porcentaje_pico,
        jsonb_build_object(
          'tope_id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'monto_maximo', tj.monto_maximo::float8,
          'pico_vendido', COALESCE(peak.pico_vendido, 0)::float8,
          'pico_detalle', peak.pico_detalle,
          'total_vendido_dia', COALESCE(tot.total_dia, 0)::float8,
          'porcentaje_pico', CASE
            WHEN tj.monto_maximo > 0 THEN ROUND((COALESCE(peak.pico_vendido, 0) / tj.monto_maximo) * 100, 1)::float8
            ELSE 0
          END
        ) AS row_json
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      LEFT JOIN LATERAL (
        SELECT
          SUM(b.monto) AS pico_vendido,
          b.producto_codigo || ' ' || b.hora_sorteo || ' #' || b.numero_animal AS pico_detalle
        FROM my_bets b
        WHERE (tj.nodo_id IS NULL OR public.mhplay_in_subtree(tj.nodo_id, b.agencia_id))
          AND (tj.producto_id IS NULL OR b.producto_id = tj.producto_id)
          AND (tj.numero_animal IS NULL OR b.numero_animal = tj.numero_animal)
        GROUP BY b.producto_id, b.producto_codigo, b.hora_sorteo, b.numero_animal
        ORDER BY SUM(b.monto) DESC
        LIMIT 1
      ) peak ON TRUE
      LEFT JOIN LATERAL (
        SELECT SUM(b.monto) AS total_dia
        FROM my_bets b
        WHERE (tj.nodo_id IS NULL OR public.mhplay_in_subtree(tj.nodo_id, b.agencia_id))
          AND (tj.producto_id IS NULL OR b.producto_id = tj.producto_id)
          AND (tj.numero_animal IS NULL OR b.numero_animal = tj.numero_animal)
      ) tot ON TRUE
      WHERE tj.activo = TRUE
        AND (COALESCE(p_product_id, 0) = 0 OR tj.producto_id IS NULL OR tj.producto_id = p_product_id)
        AND (
          (tj.nodo_id IS NULL AND v_me.rol = 'superbanca')
          OR (tj.nodo_id IS NOT NULL AND public.mhplay_in_subtree(v_me.id, tj.nodo_id))
        )
    ) q
  ), '[]'::jsonb)
  INTO v_rules;

  WITH RECURSIVE my_ancestors AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_me.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN my_ancestors ma ON u.id = ma.padre_id
  ),
  my_bets AS (
    SELECT
      a.producto_id,
      ls.nombre AS producto_nombre,
      ls.codigo AS producto_codigo,
      ls.conjunto_animales,
      ls.apuesta_max,
      a.hora_sorteo,
      a.numero_animal,
      a.nombre_animal,
      SUM(a.monto) AS vendido_red
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND public.mhplay_in_subtree(v_me.id, t.agencia_id)
    GROUP BY a.producto_id, ls.nombre, ls.codigo, ls.conjunto_animales, ls.apuesta_max,
             a.hora_sorteo, a.numero_animal, a.nombre_animal
  ),
  with_caps AS (
    SELECT
      mb.*,
      COALESCE(
        (
          SELECT MIN(cap_val) FROM (
            SELECT public.mhplay_effective_node_tope(ma.id, mb.producto_id, mb.numero_animal) AS cap_val
            FROM my_ancestors ma
            UNION ALL
            SELECT public.mhplay_effective_node_tope(NULL, mb.producto_id, mb.numero_animal) AS cap_val
          ) caps
          WHERE cap_val IS NOT NULL
        ),
        CASE WHEN v_me.rol = 'agencia' THEN LEAST(mb.apuesta_max, v_me.tope_jugada) ELSE v_me.tope_jugada END
      ) AS cupo_mi_nivel
    FROM my_bets mb
  )
  SELECT COALESCE((
    SELECT jsonb_agg(
      jsonb_build_object(
        'producto_id', wc.producto_id,
        'producto_nombre', wc.producto_nombre,
        'producto_codigo', wc.producto_codigo,
        'conjunto_animales', wc.conjunto_animales,
        'hora_sorteo', wc.hora_sorteo,
        'numero_animal', wc.numero_animal,
        'nombre_animal', wc.nombre_animal,
        'vendido_red', wc.vendido_red::float8,
        'cupo_mi_nivel', wc.cupo_mi_nivel::float8,
        'disponible', GREATEST(0, wc.cupo_mi_nivel - wc.vendido_red)::float8,
        'porcentaje', CASE
          WHEN wc.cupo_mi_nivel > 0 THEN ROUND((wc.vendido_red / wc.cupo_mi_nivel) * 100, 1)::float8
          ELSE 0
        END
      )
      ORDER BY
        CASE WHEN wc.cupo_mi_nivel > 0 THEN wc.vendido_red / wc.cupo_mi_nivel ELSE 0 END DESC,
        wc.vendido_red DESC
    )
    FROM (SELECT * FROM with_caps ORDER BY CASE WHEN cupo_mi_nivel > 0 THEN vendido_red / cupo_mi_nivel ELSE 0 END DESC, vendido_red DESC LIMIT 40) wc
  ), '[]'::jsonb)
  INTO v_hot;

  RETURN jsonb_build_object(
    'date', v_date::text,
    'rules', v_rules,
    'hot_plays', v_hot
  );
END;
$$;

-- 6.8 Consulta, Verificación, Pago y Anulación de Tickets
CREATE OR REPLACE FUNCTION public.mhplay_get_tickets(
  p_status TEXT DEFAULT 'all',
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_agency_id BIGINT DEFAULT 0,
  p_search TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
  v_q TEXT := TRIM(COALESCE(p_search, ''));
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'tickets', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_ticket(t.id) ORDER BY t.id DESC)
      FROM (
        SELECT t.id
        FROM public.tickets t
        JOIN public.usuarios ag ON ag.id = t.agencia_id
        WHERE public.mhplay_in_subtree(v_me.id, t.agencia_id)
          AND (
            CASE
              WHEN p_status = 'vendidos' THEN t.estado <> 'anulado'
              WHEN p_status IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado') THEN t.estado = p_status
              ELSE TRUE
            END
          )
          AND (v_from IS NULL OR (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from)
          AND (v_to IS NULL OR (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to)
          AND (COALESCE(p_agency_id, 0) = 0 OR t.agencia_id = p_agency_id)
          AND (v_q = '' OR t.serial ILIKE '%' || v_q || '%' OR t.codigo_verificacion ILIKE '%' || v_q || '%' OR ag.nombre ILIKE '%' || v_q || '%')
        ORDER BY t.id DESC
        LIMIT 300
      ) t
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_verify_ticket(p_query TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_q TEXT := TRIM(COALESCE(p_query, ''));
  v_tid BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_q = '' THEN
    RAISE EXCEPTION 'Ingresa el serial o código de verificación.' USING ERRCODE = 'P0001';
  END IF;

  SELECT t.id INTO v_tid
  FROM public.tickets t
  WHERE public.mhplay_in_subtree(v_me.id, t.agencia_id)
    AND (t.serial = UPPER(v_q) OR t.codigo_verificacion = v_q)
  LIMIT 1;

  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'Ticket no encontrado en tu red.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_tid));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_pay_ticket(p_ticket_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_t public.tickets;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_t FROM public.tickets WHERE id = p_ticket_id;
  IF v_t.id IS NULL OR NOT public.mhplay_in_subtree(v_me.id, v_t.agencia_id) THEN
    RAISE EXCEPTION 'Ticket no encontrado.' USING ERRCODE = 'P0001';
  END IF;
  IF v_t.estado = 'pagado' THEN
    RAISE EXCEPTION 'Este ticket ya fue pagado anteriormente.' USING ERRCODE = 'P0001';
  END IF;
  IF v_t.estado <> 'premiado' OR v_t.premio_total <= 0 THEN
    RAISE EXCEPTION 'Solo se pueden pagar tickets con estado Premiado.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.tickets
  SET estado = 'pagado', pagado_at = NOW(), pagado_por_id = v_me.id
  WHERE id = p_ticket_id;

  UPDATE public.agencias
  SET saldo_caja = saldo_caja - v_t.premio_total
  WHERE usuario_id = v_t.agencia_id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(p_ticket_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_void_ticket(
  p_ticket_id BIGINT,
  p_reason TEXT DEFAULT 'Anulación solicitada en taquilla'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_t public.tickets;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_t FROM public.tickets WHERE id = p_ticket_id;
  IF v_t.id IS NULL OR NOT public.mhplay_in_subtree(v_me.id, v_t.agencia_id) THEN
    RAISE EXCEPTION 'Ticket no encontrado.' USING ERRCODE = 'P0001';
  END IF;
  IF v_t.estado <> 'pendiente' THEN
    RAISE EXCEPTION 'Solo se pueden anular tickets pendientes antes de su premiación.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.apuestas WHERE ticket_id = p_ticket_id AND evaluado = TRUE) THEN
    RAISE EXCEPTION 'Este ticket ya tiene sorteos evaluados y no puede anularse.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.tickets
  SET estado = 'anulado', anulado_at = NOW(), motivo_anulacion = LEFT(TRIM(COALESCE(p_reason, 'Anulado')), 140)
  WHERE id = p_ticket_id;

  UPDATE public.agencias
  SET saldo_caja = saldo_caja - v_t.monto_total
  WHERE usuario_id = v_t.agencia_id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(p_ticket_id));
END;
$$;

-- 6.9 Resultados y Premiación Atómica
CREATE OR REPLACE FUNCTION public.mhplay_get_draws(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'draws', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', r.id,
          'product_id', r.producto_id,
          'product_name', r.product_name,
          'product_code', r.product_code,
          'draw_date', r.fecha_sorteo::text,
          'draw_time', r.hora_sorteo,
          'winning_number', r.numero_ganador,
          'winning_animal', r.animal_ganador,
          'winning_tickets_count', r.tickets_ganadores,
          'total_payout', r.total_premios::float8,
          'published_by_name', r.published_by_name,
          'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
      )
      FROM (
        SELECT r.*, ls.nombre AS product_name, ls.codigo AS product_code, u.nombre AS published_by_name
        FROM public.resultados_sorteos r
        JOIN public.loterias_sorteos ls ON ls.id = r.producto_id
        JOIN public.usuarios u ON u.id = r.publicado_por_id
        WHERE (v_date IS NULL OR r.fecha_sorteo = v_date)
          AND (COALESCE(p_product_id, 0) = 0 OR r.producto_id = p_product_id)
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
        LIMIT 150
      ) r
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_publish_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_draw_id BIGINT;
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_num := public.mhplay_normalize_play(p_winning_number, v_prod.conjunto_animales);

  IF v_prod.conjunto_animales = 'triple_1000' THEN
    IF v_num !~ '^\d{3}$' THEN
      RAISE EXCEPTION 'El triple ganador "%" debe tener 3 dígitos (000 a 999) para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
    v_animal := 'Triple';
  ELSE
    SELECT a ->> 'name' INTO v_animal
    FROM jsonb_array_elements(v_prod.animales_json) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    IF v_animal IS NULL THEN
      RAISE EXCEPTION 'El número "%" no existe en %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time) THEN
    RAISE EXCEPTION 'Este sorteo ya fue premiado anteriormente.' USING ERRCODE = 'P0001';
  END IF;

  -- Liquidación atómica de apuestas activas
  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = (a.numero_animal = v_num),
    monto_premio = CASE WHEN a.numero_animal = v_num THEN a.premio_potencial ELSE 0 END
  FROM public.tickets t
  WHERE t.id = a.ticket_id
    AND t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time;

  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_count, v_total_payout
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  WHERE t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time
    AND a.es_ganador = TRUE;

  FOR v_tid IN
    SELECT DISTINCT a.ticket_id
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.producto_id = p_product_id
      AND a.fecha_sorteo = v_date
      AND a.hora_sorteo = v_time
  LOOP
    SELECT
      COALESCE(SUM(monto_premio), 0),
      COUNT(*) FILTER (WHERE evaluado = FALSE)
    INTO v_prize, v_pending
    FROM public.apuestas
    WHERE ticket_id = v_tid;

    v_status := CASE
      WHEN v_prize > 0 THEN 'premiado'
      WHEN v_pending = 0 THEN 'no_premiado'
      ELSE 'pendiente'
    END;

    UPDATE public.tickets
    SET premio_total = ROUND(v_prize, 2), estado = v_status
    WHERE id = v_tid;
  END LOOP;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2), v_me.id
  )
  RETURNING id INTO v_draw_id;

  RETURN jsonb_build_object(
    'draw', (
      SELECT jsonb_build_object(
        'id', r.id,
        'product_id', r.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', r.fecha_sorteo::text,
        'draw_time', r.hora_sorteo,
        'winning_number', r.numero_ganador,
        'winning_animal', r.animal_ganador,
        'winning_tickets_count', r.tickets_ganadores,
        'total_payout', r.total_premios::float8,
        'published_by_name', v_me.nombre,
        'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.resultados_sorteos r WHERE r.id = v_draw_id
    )
  );
END;
$$;

-- 6.10 Reportes de Ventas, Comisiones y Ganancias/Pérdidas
CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_summary JSONB;
  v_by_node JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  WITH scoped_tickets AS (
    SELECT t.*, ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE public.mhplay_in_subtree(v_me.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*) FILTER (WHERE estado <> 'anulado'),
    'tickets_pending', COUNT(*) FILTER (WHERE estado = 'pendiente'),
    'tickets_won', COUNT(*) FILTER (WHERE estado IN ('premiado', 'pagado')),
    'tickets_paid', COUNT(*) FILTER (WHERE estado = 'pagado'),
    'tickets_voided', COUNT(*) FILTER (WHERE estado = 'anulado'),
    'gross_sales', ROUND(COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_paid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'pagado'), 0), 2)::float8,
    'prizes_unpaid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'premiado'), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0),
      2
    )::float8
  ) INTO v_summary FROM scoped_tickets;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'node_id', u.id,
      'code', u.codigo,
      'name', u.nombre,
      'role', u.rol,
      'commission_pct', u.comision_pct::float8,
      'tickets_sold', stats.tickets_sold,
      'tickets_pending', stats.tickets_pending,
      'tickets_won', stats.tickets_won,
      'tickets_paid', stats.tickets_paid,
      'tickets_voided', stats.tickets_voided,
      'gross_sales', stats.gross_sales::float8,
      'commission_amount', ROUND(stats.gross_sales * u.comision_pct / 100.0, 2)::float8,
      'prizes_generated', stats.prizes_generated::float8,
      'prizes_paid', stats.prizes_paid::float8,
      'prizes_unpaid', stats.prizes_unpaid::float8,
      'net_balance', ROUND(stats.gross_sales - (stats.gross_sales * u.comision_pct / 100.0) - stats.prizes_generated, 2)::float8
    )
    ORDER BY u.id ASC
  ), '[]'::jsonb)
  INTO v_by_node
  FROM public.usuarios u
  CROSS JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE t.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE t.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE t.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE t.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE t.estado = 'anulado') AS tickets_voided,
      ROUND(COALESCE(SUM(t.monto_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'pagado'), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'premiado'), 0), 2) AS prizes_unpaid
    FROM public.tickets t
    WHERE public.mhplay_in_subtree(u.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) stats
  WHERE public.mhplay_in_subtree(v_me.id, u.id);

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_balance', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    )
    ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND public.mhplay_in_subtree(v_me.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

-- 6.11 Configuración de Impresora Térmica
CREATE OR REPLACE FUNCTION public.mhplay_get_printer_settings()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_s public.config_impresora;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_me.id, UPPER(v_me.nombre), 'Taquilla Oficial de Animalitos')
  ON CONFLICT (nodo_id) DO NOTHING;

  SELECT * INTO v_s FROM public.config_impresora WHERE nodo_id = v_me.id;

  RETURN jsonb_build_object(
    'settings', jsonb_build_object(
      'node_id', v_s.nodo_id,
      'paper_width', v_s.ancho_papel,
      'header_title', v_s.titulo_encabezado,
      'header_subtitle', v_s.subtitulo_encabezado,
      'footer_note', v_s.pie_pagina,
      'auto_print', CASE WHEN v_s.auto_imprimir THEN 1 ELSE 0 END,
      'show_qr', CASE WHEN v_s.mostrar_qr THEN 1 ELSE 0 END,
      'copies', v_s.copias
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_save_printer_settings(
  p_paper_width TEXT DEFAULT '58mm',
  p_header_title TEXT DEFAULT 'MHPLAY TAQUILLA',
  p_header_subtitle TEXT DEFAULT 'Taquilla Oficial de Animalitos',
  p_footer_note TEXT DEFAULT 'Conserve su ticket. Valido por 3 dias.',
  p_auto_print INTEGER DEFAULT 1,
  p_show_qr INTEGER DEFAULT 1,
  p_copies INTEGER DEFAULT 1
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_s public.config_impresora;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.config_impresora (
    nodo_id, ancho_papel, titulo_encabezado, subtitulo_encabezado, pie_pagina,
    auto_imprimir, mostrar_qr, copias
  )
  VALUES (
    v_me.id,
    CASE WHEN p_paper_width = '80mm' THEN '80mm' ELSE '58mm' END,
    COALESCE(NULLIF(LEFT(TRIM(p_header_title), 60), ''), UPPER(v_me.nombre)),
    LEFT(TRIM(COALESCE(p_header_subtitle, '')), 80),
    LEFT(TRIM(COALESCE(p_footer_note, '')), 140),
    COALESCE(p_auto_print, 1) <> 0,
    COALESCE(p_show_qr, 1) <> 0,
    GREATEST(1, LEAST(3, COALESCE(p_copies, 1)))
  )
  ON CONFLICT (nodo_id) DO UPDATE SET
    ancho_papel = excluded.ancho_papel,
    titulo_encabezado = excluded.titulo_encabezado,
    subtitulo_encabezado = excluded.subtitulo_encabezado,
    pie_pagina = excluded.pie_pagina,
    auto_imprimir = excluded.auto_imprimir,
    mostrar_qr = excluded.mostrar_qr,
    copias = excluded.copias
  RETURNING * INTO v_s;

  RETURN jsonb_build_object(
    'settings', jsonb_build_object(
      'node_id', v_s.nodo_id,
      'paper_width', v_s.ancho_papel,
      'header_title', v_s.titulo_encabezado,
      'header_subtitle', v_s.subtitulo_encabezado,
      'footer_note', v_s.pie_pagina,
      'auto_print', CASE WHEN v_s.auto_imprimir THEN 1 ELSE 0 END,
      'show_qr', CASE WHEN v_s.mostrar_qr THEN 1 ELSE 0 END,
      'copies', v_s.copias
    )
  );
END;
$$;

-- Permisos de ejecución para la API REST / SDK con Publishable Key
GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.usuarios, public.bancas, public.listeros, public.agencias,
  public.loterias_sorteos, public.resultados_sorteos, public.topes_jugada, public.tickets, public.apuestas,
  public.config_impresora TO anon, authenticated;
REVOKE ALL ON public.sesiones FROM anon, authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 002_mhplay_triples.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración Incremental 002: Estructura de Venta de Triples (000–999)
-- Seguro para ejecutar sobre una base de datos ya inicializada con 001_mhplay_schema.sql
-- Incluye: Trío Activo, Triple Fácil, Triple Zulia, Triple Chance, Triple Zamora
-- y soporte ilimitado para agregar nuevos Triples desde el panel de Banca.
-- ============================================================================

-- 1. Ampliar conjunto_animales en loterias_sorteos para soportar 'triple_1000'
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.loterias_sorteos'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%conjunto_animales%'
  LOOP
    EXECUTE format('ALTER TABLE public.loterias_sorteos DROP CONSTRAINT %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.loterias_sorteos
  ADD CONSTRAINT loterias_sorteos_conjunto_animales_check
  CHECK (conjunto_animales IN ('standard_38', 'extended_77', 'custom', 'triple_1000'));

-- 2. Normalización de jugadas según modalidad (Animalitos 0/00/01-75 vs Triples 000-999)
CREATE OR REPLACE FUNCTION public.mhplay_normalize_play(
  p_raw TEXT,
  p_animal_set TEXT DEFAULT 'standard_38'
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_num INTEGER;
BEGIN
  IF p_animal_set = 'triple_1000' THEN
    IF v_t ~ '^\d{1,3}$' THEN
      v_num := v_t::INTEGER;
      IF v_num >= 0 AND v_num <= 999 THEN
        RETURN LPAD(v_num::TEXT, 3, '0');
      END IF;
    END IF;
    RETURN v_t;
  END IF;
  RETURN public.mhplay_normalize_animal(v_t);
END;
$$;

-- 3. Seed Inicial de Loterías de Triples Venezolanos (idempotente)
INSERT INTO public.loterias_sorteos (
  codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
  minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
)
VALUES
  (
    'TA', 'Trío Activo', 600, 'triple_1000', '[]'::jsonb,
    '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TF', 'Triple Fácil', 600, 'triple_1000', '[]'::jsonb,
    '["13:00","16:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TZ', 'Triple Zulia', 600, 'triple_1000', '[]'::jsonb,
    '["12:45","16:45","19:05"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TC', 'Triple Chance', 600, 'triple_1000', '[]'::jsonb,
    '["13:00","16:30","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TZM', 'Triple Zamora', 600, 'triple_1000', '[]'::jsonb,
    '["12:00","16:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  )
ON CONFLICT (codigo) DO NOTHING;

-- 4. Actualizar mhplay_create_product para soportar 'triple_1000' y multiplicadores hasta 2000x
CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_set TEXT := CASE
    WHEN p_animal_set IN ('standard_38', 'extended_77', 'custom', 'triple_1000') THEN p_animal_set
    ELSE 'standard_38'
  END;
  v_animals JSONB;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF v_set = 'triple_1000' THEN
    v_animals := '[]'::jsonb;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(2000, p_payout_multiplier)),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_created.id,
      'code', v_created.codigo,
      'name', v_created.nombre,
      'payout_multiplier', v_created.multiplicador::float8,
      'animal_set', v_created.conjunto_animales,
      'animals', v_created.animales_json,
      'draw_times', v_created.horarios_json,
      'close_minutes_before', v_created.minutos_cierre,
      'min_bet', v_created.apuesta_min::float8,
      'max_bet', v_created.apuesta_max::float8,
      'currency', v_created.moneda,
      'active', 1,
      'is_default', 0,
      'created_at', to_char(v_created.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- 5. Actualizar mhplay_upsert_tope para conservar formato de 3 dígitos en Triples
CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar topes.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol <> 'superbanca' THEN
    RAISE EXCEPTION 'Solo Superbanca puede configurar topes globales.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL AND NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
    RAISE EXCEPTION 'El nodo seleccionado está fuera de tu zona.' USING ERRCODE = 'P0001';
  END IF;
  IF COALESCE(p_monto_maximo, 0) <= 0 THEN
    RAISE EXCEPTION 'El monto máximo del tope debe ser mayor a 0.' USING ERRCODE = 'P0001';
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  INSERT INTO public.topes_jugada (nodo_id, producto_id, numero_animal, monto_maximo, activo, creado_por_id)
  VALUES (p_nodo_id, p_producto_id, v_norm_num, p_monto_maximo, COALESCE(p_activo, TRUE), v_me.id)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id);
END;
$$;

-- 6. Actualizar mhplay_check_topes para soportar Triples (000-999)
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_cap NUMERIC;
  v_already NUMERIC;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  v_listero_id := v_agency.padre_id;
  SELECT padre_id INTO v_banca_id FROM public.usuarios WHERE id = v_listero_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_prod.conjunto_animales = 'triple_1000' AND v_num !~ '^\d{3}$' THEN
      v_errors := v_errors || jsonb_build_array('Número "' || v_num || '" inválido para ' || v_prod.nombre || ' (000 a 999).');
      CONTINUE;
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;

    SELECT LEAST(
      v_prod.apuesta_max,
      v_agency.tope_jugada,
      COALESCE((
        SELECT MIN(tj.monto_maximo)
        FROM public.topes_jugada tj
        WHERE tj.activo = TRUE
          AND (tj.nodo_id IS NULL OR tj.nodo_id IN (v_agency.id, v_listero_id, v_banca_id))
          AND (tj.producto_id IS NULL OR tj.producto_id = v_prod.id)
          AND (tj.numero_animal IS NULL OR tj.numero_animal = v_num)
      ), v_agency.tope_jugada)
    ) INTO v_cap;

    SELECT COALESCE(SUM(a.monto), 0)
    INTO v_already
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_prod.id
      AND a.fecha_sorteo = v_draw_date
      AND a.hora_sorteo = v_draw_time
      AND a.numero_animal = v_num;

    IF v_amt < v_prod.apuesta_min OR (v_already + v_amt) > v_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Tope superado para ' || v_prod.nombre || ' #' || v_num || ' (máximo acumulado ' || v_cap || ').'
      );
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

-- 7. Actualizar mhplay_create_ticket para vender Animalitos y Triples (000-999)
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_amt NUMERIC;
  v_cap NUMERIC;
  v_already NUMERIC;
  v_total NUMERIC := 0;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_listero_id := v_agency.padre_id;
  SELECT padre_id INTO v_banca_id FROM public.usuarios WHERE id = v_listero_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := v_prod.moneda;
    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      IF v_num !~ '^\d{3}$' THEN
        RAISE EXCEPTION 'Número "%" no válido para % (debe ser de 000 a 999).', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
      v_animal_name := 'Triple';
    ELSE
      SELECT a ->> 'name'
      INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a
      WHERE a ->> 'number' = v_num
      LIMIT 1;

      IF v_animal_name IS NULL THEN
        RAISE EXCEPTION 'Número "%" no válido para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    END IF;

    SELECT LEAST(
      v_prod.apuesta_max,
      v_agency.tope_jugada,
      COALESCE((
        SELECT MIN(tj.monto_maximo)
        FROM public.topes_jugada tj
        WHERE tj.activo = TRUE
          AND (tj.nodo_id IS NULL OR tj.nodo_id IN (v_agency.id, v_listero_id, v_banca_id))
          AND (tj.producto_id IS NULL OR tj.producto_id = v_prod.id)
          AND (tj.numero_animal IS NULL OR tj.numero_animal = v_num)
      ), v_agency.tope_jugada)
    ) INTO v_cap;

    SELECT COALESCE(SUM(a.monto), 0)
    INTO v_already
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_prod.id
      AND a.fecha_sorteo = v_draw_date
      AND a.hora_sorteo = v_draw_time
      AND a.numero_animal = v_num;

    IF v_amt < v_prod.apuesta_min OR (v_already + v_amt) > v_cap THEN
      RAISE EXCEPTION 'Monto inválido o tope superado para #% % (%). Rango/acumulado máx: % - %.',
        v_num, v_animal_name, v_prod.nombre, v_prod.apuesta_min, v_cap USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_animal_name := 'Triple';
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a WHERE a ->> 'number' = v_num LIMIT 1;
    END IF;

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

-- 8. Actualizar mhplay_publish_draw para premiar Triples (000-999) y Animalitos
CREATE OR REPLACE FUNCTION public.mhplay_publish_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_draw_id BIGINT;
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_num := public.mhplay_normalize_play(p_winning_number, v_prod.conjunto_animales);

  IF v_prod.conjunto_animales = 'triple_1000' THEN
    IF v_num !~ '^\d{3}$' THEN
      RAISE EXCEPTION 'El triple ganador "%" debe tener 3 dígitos (000 a 999) para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
    v_animal := 'Triple';
  ELSE
    SELECT a ->> 'name' INTO v_animal
    FROM jsonb_array_elements(v_prod.animales_json) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    IF v_animal IS NULL THEN
      RAISE EXCEPTION 'El número "%" no existe en %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time) THEN
    RAISE EXCEPTION 'Este sorteo ya fue premiado anteriormente.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = (a.numero_animal = v_num),
    monto_premio = CASE WHEN a.numero_animal = v_num THEN a.premio_potencial ELSE 0 END
  FROM public.tickets t
  WHERE t.id = a.ticket_id
    AND t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time;

  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_count, v_total_payout
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  WHERE t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time
    AND a.es_ganador = TRUE;

  FOR v_tid IN
    SELECT DISTINCT a.ticket_id
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.producto_id = p_product_id
      AND a.fecha_sorteo = v_date
      AND a.hora_sorteo = v_time
  LOOP
    SELECT
      COALESCE(SUM(monto_premio), 0),
      COUNT(*) FILTER (WHERE evaluado = FALSE)
    INTO v_prize, v_pending
    FROM public.apuestas
    WHERE ticket_id = v_tid;

    v_status := CASE
      WHEN v_prize > 0 THEN 'premiado'
      WHEN v_pending = 0 THEN 'no_premiado'
      ELSE 'pendiente'
    END;

    UPDATE public.tickets
    SET premio_total = ROUND(v_prize, 2), estado = v_status
    WHERE id = v_tid;
  END LOOP;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2), v_me.id
  )
  RETURNING id INTO v_draw_id;

  RETURN jsonb_build_object(
    'draw', (
      SELECT jsonb_build_object(
        'id', r.id,
        'product_id', r.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', r.fecha_sorteo::text,
        'draw_time', r.hora_sorteo,
        'winning_number', r.numero_ganador,
        'winning_animal', r.animal_ganador,
        'winning_tickets_count', r.tickets_ganadores,
        'total_payout', r.total_premios::float8,
        'published_by_name', v_me.nombre,
        'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.resultados_sorteos r WHERE r.id = v_draw_id
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 003_mhplay_cupos_cascada.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración Incremental 003: Cupos por Producto en Cascada por Red
-- Opción 1: Cupo Acumulado en Cascada (Superbanca -> Banca -> Listero -> Agencia)
-- + Candado Jerárquico (un subordinado no puede exceder el cupo superior)
-- + Upsert sin duplicados + Monitor de consumo en vivo por nodo y producto
-- ============================================================================

-- 1. Depurar posibles duplicados previos y asegurar índice único por regla (nodo, producto, numero)
DELETE FROM public.topes_jugada a
USING public.topes_jugada b
WHERE a.id < b.id
  AND COALESCE(a.nodo_id, -1) = COALESCE(b.nodo_id, -1)
  AND COALESCE(a.producto_id, -1) = COALESCE(b.producto_id, -1)
  AND COALESCE(a.numero_animal, '') = COALESCE(b.numero_animal, '');

CREATE UNIQUE INDEX IF NOT EXISTS idx_topes_unique_rule
  ON public.topes_jugada (
    COALESCE(nodo_id, -1),
    COALESCE(producto_id, -1),
    COALESCE(numero_animal, '')
  );

-- 2. Resolver la regla más específica configurada en un nodo concreto:
--    1) Producto + Número exacto
--    2) Producto específico (todos los números)
--    3) Todos los productos + Número exacto
--    4) General (todos los productos, todos los números)
CREATE OR REPLACE FUNCTION public.mhplay_effective_node_tope(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT tj.monto_maximo
  FROM public.topes_jugada tj
  WHERE tj.activo = TRUE
    AND tj.nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND (
      tj.producto_id IS NULL
      OR (p_producto_id IS NOT NULL AND tj.producto_id = p_producto_id)
    )
    AND (
      tj.numero_animal IS NULL
      OR (p_numero_animal IS NOT NULL AND tj.numero_animal = p_numero_animal)
    )
  ORDER BY
    CASE WHEN tj.producto_id IS NOT NULL THEN 0 ELSE 1 END,
    CASE WHEN tj.numero_animal IS NOT NULL THEN 0 ELSE 1 END,
    tj.id DESC
  LIMIT 1;
$$;

-- 3. Actualizar mhplay_get_topes para incluir código y tipo de producto
CREATE OR REPLACE FUNCTION public.mhplay_get_topes()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'topes', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'monto_maximo', tj.monto_maximo::float8,
          'activo', tj.activo,
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY
          CASE
            WHEN tj.nodo_id IS NULL THEN 0
            WHEN u.rol = 'superbanca' THEN 1
            WHEN u.rol = 'banca' THEN 2
            WHEN u.rol = 'listero' THEN 3
            ELSE 4
          END,
          u.nombre NULLS FIRST,
          ls.nombre NULLS FIRST,
          tj.numero_animal NULLS FIRST,
          tj.id DESC
      )
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      WHERE tj.nodo_id IS NULL
         OR public.mhplay_in_subtree(v_me.id, tj.nodo_id)
         OR public.mhplay_in_subtree(tj.nodo_id, v_me.id)
    ), '[]'::jsonb)
  );
END;
$$;

-- 4. Actualizar mhplay_upsert_tope con Candado Jerárquico y Upsert sin duplicados
CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_anc RECORD;
  v_anc_cap NUMERIC;
  v_global_cap NUMERIC;
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar cupos y topes.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol <> 'superbanca' THEN
    RAISE EXCEPTION 'Solo Superbanca puede configurar cupos globales de toda la red.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL THEN
    IF NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_target FROM public.usuarios WHERE id = p_nodo_id;
    IF v_target.id IS NULL THEN
      RAISE EXCEPTION 'El nodo seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  IF COALESCE(p_monto_maximo, 0) <= 0 THEN
    RAISE EXCEPTION 'El monto del cupo debe ser mayor a 0.' USING ERRCODE = 'P0001';
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'El producto seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  -- Candado Jerárquico: verificar que no supere el cupo de ningún nivel superior
  IF COALESCE(p_activo, TRUE) AND p_nodo_id IS NOT NULL AND v_target.rol <> 'superbanca' THEN
    v_global_cap := public.mhplay_effective_node_tope(NULL, p_producto_id, v_norm_num);
    IF v_global_cap IS NOT NULL AND p_monto_maximo > v_global_cap THEN
      RAISE EXCEPTION 'Candado jerárquico: el cupo Bs. % para % supera el límite general de Superbanca / Red (Bs. %).',
        ROUND(p_monto_maximo, 2), v_target.nombre, ROUND(v_global_cap, 2)
        USING ERRCODE = 'P0001';
    END IF;

    FOR v_anc IN
      WITH RECURSIVE chain AS (
        SELECT padre_id AS uid FROM public.usuarios WHERE id = p_nodo_id AND padre_id IS NOT NULL
        UNION ALL
        SELECT u.padre_id FROM public.usuarios u INNER JOIN chain c ON u.id = c.uid WHERE u.padre_id IS NOT NULL
      )
      SELECT u.id, u.nombre, u.rol
      FROM chain c
      JOIN public.usuarios u ON u.id = c.uid
    LOOP
      v_anc_cap := public.mhplay_effective_node_tope(v_anc.id, p_producto_id, v_norm_num);
      IF v_anc_cap IS NOT NULL AND p_monto_maximo > v_anc_cap THEN
        RAISE EXCEPTION 'Candado jerárquico: el cupo Bs. % supera el máximo de % "%" (Bs. %).',
          ROUND(p_monto_maximo, 2), UPPER(v_anc.rol), v_anc.nombre, ROUND(v_anc_cap, 2)
          USING ERRCODE = 'P0001';
      END IF;
    END LOOP;
  END IF;

  UPDATE public.topes_jugada
  SET
    monto_maximo = ROUND(p_monto_maximo, 2),
    activo = COALESCE(p_activo, TRUE),
    creado_por_id = v_me.id
  WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND producto_id IS NOT DISTINCT FROM p_producto_id
    AND numero_animal IS NOT DISTINCT FROM v_norm_num
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    INSERT INTO public.topes_jugada (nodo_id, producto_id, numero_animal, monto_maximo, activo, creado_por_id)
    VALUES (p_nodo_id, p_producto_id, v_norm_num, ROUND(p_monto_maximo, 2), COALESCE(p_activo, TRUE), v_me.id)
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id);
END;
$$;

-- 5. Validación previa de cupos en cascada (4 niveles acumulados por red)
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_prod.conjunto_animales = 'triple_1000' AND v_num !~ '^\d{3}$' THEN
      v_errors := v_errors || jsonb_build_array('Número "' || v_num || '" inválido para ' || v_prod.nombre || ' (000 a 999).');
      CONTINUE;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    -- Nivel 2: Listero (acumulado de todas sus agencias)
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca (acumulado de todos sus listeros/agencias)
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Global (acumulado de toda la red)
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
          ', disponible ' || ROUND(GREATEST(0, v_sb_cap - v_sold), 2) || '.'
        );
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

-- 6. Venta de Ticket con Bloqueo Transaccional y Validación en Cascada de 4 Niveles
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  -- Validación por ítem (producto activo, horario válido, número válido, monto mínimo)
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := v_prod.moneda;
    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      IF v_num !~ '^\d{3}$' THEN
        RAISE EXCEPTION 'Número "%" no válido para % (debe ser de 000 a 999).', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a
      WHERE a ->> 'number' = v_num
      LIMIT 1;
      IF v_animal_name IS NULL THEN
        RAISE EXCEPTION 'Número "%" no válido para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  -- Validación de cupo acumulado en cascada con bloqueo transaccional ordenado
  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo Bs. %, vendido Bs. %, disponible Bs. %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        ROUND(v_agency_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_listero_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_banca_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_sb_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_animal_name := 'Triple';
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a WHERE a ->> 'number' = v_num LIMIT 1;
    END IF;

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

-- 7. Monitor en vivo de Consumo de Cupos en Cascada por Nodo y Producto
CREATE OR REPLACE FUNCTION public.mhplay_get_cupos_status(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE
    WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE
    ELSE (NOW() AT TIME ZONE 'America/Caracas')::DATE
  END;
  v_rules JSONB;
  v_hot JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  WITH my_bets AS (
    SELECT
      t.agencia_id,
      t.listero_id,
      t.banca_id,
      a.producto_id,
      ls.codigo AS producto_codigo,
      ls.nombre AS producto_nombre,
      ls.conjunto_animales,
      ls.apuesta_max,
      a.hora_sorteo,
      a.numero_animal,
      a.nombre_animal,
      a.monto
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND public.mhplay_in_subtree(v_me.id, t.agencia_id)
  )
  SELECT COALESCE((
    SELECT jsonb_agg(row_json ORDER BY porcentaje_pico DESC, monto_maximo ASC)
    FROM (
      SELECT
        tj.monto_maximo,
        COALESCE(peak.pico_vendido, 0) AS pico_vendido,
        CASE
          WHEN tj.monto_maximo > 0 THEN ROUND((COALESCE(peak.pico_vendido, 0) / tj.monto_maximo) * 100, 1)
          ELSE 0
        END AS porcentaje_pico,
        jsonb_build_object(
          'tope_id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'monto_maximo', tj.monto_maximo::float8,
          'pico_vendido', COALESCE(peak.pico_vendido, 0)::float8,
          'pico_detalle', peak.pico_detalle,
          'total_vendido_dia', COALESCE(tot.total_dia, 0)::float8,
          'porcentaje_pico', CASE
            WHEN tj.monto_maximo > 0 THEN ROUND((COALESCE(peak.pico_vendido, 0) / tj.monto_maximo) * 100, 1)::float8
            ELSE 0
          END
        ) AS row_json
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      LEFT JOIN LATERAL (
        SELECT
          SUM(b.monto) AS pico_vendido,
          b.producto_codigo || ' ' || b.hora_sorteo || ' #' || b.numero_animal AS pico_detalle
        FROM my_bets b
        WHERE (tj.nodo_id IS NULL OR public.mhplay_in_subtree(tj.nodo_id, b.agencia_id))
          AND (tj.producto_id IS NULL OR b.producto_id = tj.producto_id)
          AND (tj.numero_animal IS NULL OR b.numero_animal = tj.numero_animal)
        GROUP BY b.producto_id, b.producto_codigo, b.hora_sorteo, b.numero_animal
        ORDER BY SUM(b.monto) DESC
        LIMIT 1
      ) peak ON TRUE
      LEFT JOIN LATERAL (
        SELECT SUM(b.monto) AS total_dia
        FROM my_bets b
        WHERE (tj.nodo_id IS NULL OR public.mhplay_in_subtree(tj.nodo_id, b.agencia_id))
          AND (tj.producto_id IS NULL OR b.producto_id = tj.producto_id)
          AND (tj.numero_animal IS NULL OR b.numero_animal = tj.numero_animal)
      ) tot ON TRUE
      WHERE tj.activo = TRUE
        AND (COALESCE(p_product_id, 0) = 0 OR tj.producto_id IS NULL OR tj.producto_id = p_product_id)
        AND (
          (tj.nodo_id IS NULL AND v_me.rol = 'superbanca')
          OR (tj.nodo_id IS NOT NULL AND public.mhplay_in_subtree(v_me.id, tj.nodo_id))
        )
    ) q
  ), '[]'::jsonb)
  INTO v_rules;

  WITH RECURSIVE my_ancestors AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_me.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN my_ancestors ma ON u.id = ma.padre_id
  ),
  my_bets AS (
    SELECT
      a.producto_id,
      ls.nombre AS producto_nombre,
      ls.codigo AS producto_codigo,
      ls.conjunto_animales,
      ls.apuesta_max,
      a.hora_sorteo,
      a.numero_animal,
      a.nombre_animal,
      SUM(a.monto) AS vendido_red
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND public.mhplay_in_subtree(v_me.id, t.agencia_id)
    GROUP BY a.producto_id, ls.nombre, ls.codigo, ls.conjunto_animales, ls.apuesta_max,
             a.hora_sorteo, a.numero_animal, a.nombre_animal
  ),
  with_caps AS (
    SELECT
      mb.*,
      COALESCE(
        (
          SELECT MIN(cap_val) FROM (
            SELECT public.mhplay_effective_node_tope(ma.id, mb.producto_id, mb.numero_animal) AS cap_val
            FROM my_ancestors ma
            UNION ALL
            SELECT public.mhplay_effective_node_tope(NULL, mb.producto_id, mb.numero_animal) AS cap_val
          ) caps
          WHERE cap_val IS NOT NULL
        ),
        CASE WHEN v_me.rol = 'agencia' THEN LEAST(mb.apuesta_max, v_me.tope_jugada) ELSE v_me.tope_jugada END
      ) AS cupo_mi_nivel
    FROM my_bets mb
  )
  SELECT COALESCE((
    SELECT jsonb_agg(
      jsonb_build_object(
        'producto_id', wc.producto_id,
        'producto_nombre', wc.producto_nombre,
        'producto_codigo', wc.producto_codigo,
        'conjunto_animales', wc.conjunto_animales,
        'hora_sorteo', wc.hora_sorteo,
        'numero_animal', wc.numero_animal,
        'nombre_animal', wc.nombre_animal,
        'vendido_red', wc.vendido_red::float8,
        'cupo_mi_nivel', wc.cupo_mi_nivel::float8,
        'disponible', GREATEST(0, wc.cupo_mi_nivel - wc.vendido_red)::float8,
        'porcentaje', CASE
          WHEN wc.cupo_mi_nivel > 0 THEN ROUND((wc.vendido_red / wc.cupo_mi_nivel) * 100, 1)::float8
          ELSE 0
        END
      )
      ORDER BY
        CASE WHEN wc.cupo_mi_nivel > 0 THEN wc.vendido_red / wc.cupo_mi_nivel ELSE 0 END DESC,
        wc.vendido_red DESC
    )
    FROM (SELECT * FROM with_caps ORDER BY CASE WHEN cupo_mi_nivel > 0 THEN vendido_red / cupo_mi_nivel ELSE 0 END DESC, vendido_red DESC LIMIT 40) wc
  ), '[]'::jsonb)
  INTO v_hot;

  RETURN jsonb_build_object(
    'date', v_date::text,
    'rules', v_rules,
    'hot_plays', v_hot
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 004_mhplay_corporate_config.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 004: Estructura Corporativa de Productos (Porcentaje, Participación, Límites)
-- ============================================================================

ALTER TABLE public.topes_jugada
  ADD COLUMN IF NOT EXISTS moneda TEXT DEFAULT 'BOLIVARES',
  ADD COLUMN IF NOT EXISTS porcentaje NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS participa NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_minimo NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS venta_fraccion NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_tiempo NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_final NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_terminal NUMERIC DEFAULT 0;

DROP INDEX IF EXISTS public.idx_topes_unique_rule;
CREATE UNIQUE INDEX IF NOT EXISTS idx_topes_unique_rule
  ON public.topes_jugada (
    COALESCE(nodo_id, -1),
    COALESCE(producto_id, -1),
    COALESCE(moneda, 'BOLIVARES'),
    COALESCE(numero_animal, '')
  );

CREATE OR REPLACE FUNCTION public.mhplay_get_topes()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'topes', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'moneda', COALESCE(tj.moneda, 'BOLIVARES'),
          'porcentaje', COALESCE(tj.porcentaje, 0)::float8,
          'participa', COALESCE(tj.participa, 0)::float8,
          'limite_minimo', COALESCE(tj.limite_minimo, 0)::float8,
          'venta_fraccion', COALESCE(tj.venta_fraccion, 0)::float8,
          'monto_maximo', tj.monto_maximo::float8,
          'limite_tiempo', COALESCE(tj.limite_tiempo, 0)::float8,
          'limite_final', COALESCE(tj.limite_final, 0)::float8,
          'limite_terminal', COALESCE(tj.limite_terminal, 0)::float8,
          'activo', tj.activo,
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY
          CASE
            WHEN tj.nodo_id IS NULL THEN 0
            WHEN u.rol = 'superbanca' THEN 1
            WHEN u.rol = 'banca' THEN 2
            WHEN u.rol = 'listero' THEN 3
            ELSE 4
          END,
          u.nombre NULLS FIRST,
          ls.nombre NULLS FIRST,
          tj.moneda,
          tj.numero_animal NULLS FIRST,
          tj.id DESC
      )
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      WHERE tj.nodo_id IS NULL
         OR public.mhplay_in_subtree(v_me.id, tj.nodo_id)
         OR public.mhplay_in_subtree(tj.nodo_id, v_me.id)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE,
  p_moneda TEXT DEFAULT 'BOLIVARES',
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar cupos y configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol <> 'superbanca' THEN
    RAISE EXCEPTION 'Solo Superbanca puede configurar parámetros globales de toda la red.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL THEN
    IF NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_target FROM public.usuarios WHERE id = p_nodo_id;
    IF v_target.id IS NULL THEN
      RAISE EXCEPTION 'El nodo seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'El producto seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  UPDATE public.topes_jugada
  SET
    monto_maximo = ROUND(COALESCE(p_monto_maximo, 1000), 2),
    porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
    participa = ROUND(COALESCE(p_participa, 0), 2),
    limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
    venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
    limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
    limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
    limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
    activo = COALESCE(p_activo, TRUE),
    creado_por_id = v_me.id
  WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND producto_id IS NOT DISTINCT FROM p_producto_id
    AND moneda IS NOT DISTINCT FROM v_moneda
    AND numero_animal IS NOT DISTINCT FROM v_norm_num
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    INSERT INTO public.topes_jugada (
      nodo_id, producto_id, numero_animal, moneda,
      porcentaje, participa, limite_minimo, venta_fraccion,
      monto_maximo, limite_tiempo, limite_final, limite_terminal,
      activo, creado_por_id
    )
    VALUES (
      p_nodo_id, p_producto_id, v_norm_num, v_moneda,
      ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
      ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
      ROUND(COALESCE(p_monto_maximo, 1000), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
      ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
      COALESCE(p_activo, TRUE), v_me.id
    )
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id);
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 005_mhplay_device_binding.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 005: Vinculación y Liberación de Estaciones por Hardware (Hardware Lock)
-- ============================================================================

ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS device_id TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS locked_at TIMESTAMPTZ DEFAULT NULL;

-- 1. Actualizar mhplay_format_node para incluir device_id y locked_at
CREATE OR REPLACE FUNCTION public.mhplay_format_node(p_u public.usuarios)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_u.id,
    'code', p_u.codigo,
    'name', p_u.nombre,
    'role', p_u.rol,
    'parent_id', p_u.padre_id,
    'parent_name', (SELECT p.nombre FROM public.usuarios p WHERE p.id = p_u.padre_id),
    'username', p_u.usuario,
    'commission_pct', p_u.comision_pct::float8,
    'max_bet_limit', p_u.tope_jugada::float8,
    'active', CASE WHEN p_u.activo THEN 1 ELSE 0 END,
    'device_id', p_u.device_id,
    'locked_at', to_char(p_u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

-- 2. Actualizar mhplay_login para aceptar p_device_id y validar Hardware Lock en cuentas 'agencia'
CREATE OR REPLACE FUNCTION public.mhplay_login(
  p_username TEXT,
  p_password TEXT,
  p_portal TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_user_str TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_u public.usuarios;
  v_token TEXT;
  v_token_hash TEXT;
  v_dev_id TEXT := TRIM(COALESCE(p_device_id, ''));
BEGIN
  IF v_user_str = '' OR COALESCE(p_password, '') = '' THEN
    RAISE EXCEPTION 'Ingresa usuario y contraseña.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_u FROM public.usuarios WHERE usuario = v_user_str LIMIT 1;
  IF v_u.id IS NULL THEN
    RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT v_u.activo THEN
    RAISE EXCEPTION 'Esta cuenta está suspendida. Contacta a tu superior.' USING ERRCODE = 'P0001';
  END IF;
  IF v_u.clave_hash <> extensions.crypt(p_password, v_u.clave_hash) THEN
    RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
  END IF;

  IF p_portal = 'banca' AND v_u.rol = 'agencia' THEN
    RAISE EXCEPTION 'Las cuentas de Agencia / Taquilla operan únicamente desde el portal /taquilla.' USING ERRCODE = 'P0001';
  END IF;
  IF p_portal = 'taquilla' AND v_u.rol <> 'agencia' THEN
    RAISE EXCEPTION 'El portal Taquilla es exclusivo para cuentas de Agencia / Taquilla.' USING ERRCODE = 'P0001';
  END IF;

  -- Hardware Binding Check para Taquilla / Agencia
  IF v_u.rol = 'agencia' AND v_dev_id <> '' THEN
    IF v_u.device_id IS NULL OR v_u.device_id = '' THEN
      UPDATE public.usuarios
      SET device_id = v_dev_id, locked_at = NOW()
      WHERE id = v_u.id;
      v_u.device_id := v_dev_id;
    ELSIF v_u.device_id <> v_dev_id THEN
      RAISE EXCEPTION 'Esta taquilla ya está vinculada a otra estación/equipo. Contacta a tu superior para liberar la estación.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  DELETE FROM public.sesiones WHERE expires_at < NOW();
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
  INSERT INTO public.sesiones (token_hash, usuario_id, expires_at)
  VALUES (v_token_hash, v_u.id, NOW() + INTERVAL '16 hours');

  RETURN jsonb_build_object(
    'token', v_token,
    'user', public.mhplay_format_node(v_u)
  );
END;
$$;

-- 3. Función para liberar / desvincular equipo (Liberar Estación) con jerarquía estricta
CREATE OR REPLACE FUNCTION public.mhplay_release_station(
  p_agencia_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_allowed BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para liberar estaciones.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_agencia_id AND rol = 'agencia';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla/agencia especificada no existe.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_allowed := TRUE;
  ELSIF v_me.rol = 'banca' THEN
    v_allowed := public.mhplay_in_subtree(v_me.id, v_target.id);
  ELSIF v_me.rol = 'listero' THEN
    v_allowed := (v_target.padre_id = v_me.id);
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'No tienes permisos jerárquicos para liberar esta estación.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.usuarios
  SET device_id = NULL, locked_at = NULL
  WHERE id = v_target.id;

  RETURN jsonb_build_object('ok', TRUE, 'message', 'Estación liberada exitosamente.');
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 006_mhplay_master_admin.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 006: Nivel Superior Oculto (ROLE_MASTER_ADMIN)
-- + Monitor Global de Números Jugados (Riesgo en Tiempo Real)
-- + Límites de Riesgo Globales / por Entidad y Número (limites_riesgo_numero)
-- + Matriz de Permisos Granulares RBAC (rbac_permisos)
-- ============================================================================

-- 1. Ampliar roles en public.usuarios para incluir ROLE_MASTER_ADMIN
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.usuarios'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%superbanca%'
  LOOP
    EXECUTE format('ALTER TABLE public.usuarios DROP CONSTRAINT %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.usuarios
  ADD CONSTRAINT usuarios_rol_check
  CHECK (rol IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero', 'agencia'));

-- 2. Actualizar trigger de integridad jerárquica para permitir ROLE_MASTER_ADMIN sin superior
CREATE OR REPLACE FUNCTION public.mhplay_enforce_hierarchy()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_parent_rol TEXT;
BEGIN
  IF NEW.rol IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
    IF NEW.padre_id IS NOT NULL THEN
      RAISE EXCEPTION 'Este nivel administrativo raíz no puede depender de un superior.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF NEW.padre_id IS NULL THEN
      RAISE EXCEPTION 'Debes seleccionar un superior directo para este nivel.' USING ERRCODE = 'P0001';
    END IF;
    SELECT rol INTO v_parent_rol FROM public.usuarios WHERE id = NEW.padre_id;
    IF v_parent_rol IS NULL OR v_parent_rol = 'ROLE_MASTER_ADMIN' THEN
      RAISE EXCEPTION 'El superior seleccionado no existe o no es válido.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'banca' AND v_parent_rol <> 'superbanca' THEN
      RAISE EXCEPTION 'Una Banca solo puede depender de una Superbanca.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'listero' AND v_parent_rol <> 'banca' THEN
      RAISE EXCEPTION 'Un Listero solo puede depender de una Banca.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'agencia' AND v_parent_rol <> 'listero' THEN
      RAISE EXCEPTION 'Una Agencia solo puede depender de un Listero.' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- 3. Tabla de Límites de Riesgo Especiales por Número (Global o por Entidad)
CREATE TABLE IF NOT EXISTS public.limites_riesgo_numero (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  producto_id BIGINT REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  nodo_id BIGINT REFERENCES public.usuarios(id) ON DELETE CASCADE,
  numero_animal TEXT NOT NULL,
  monto_maximo NUMERIC(12, 2) NOT NULL CHECK (monto_maximo >= 0),
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  creado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_limites_riesgo_unique
  ON public.limites_riesgo_numero (
    COALESCE(nodo_id, -1),
    COALESCE(producto_id, -1),
    numero_animal
  );

CREATE INDEX IF NOT EXISTS idx_limites_riesgo_lookup
  ON public.limites_riesgo_numero(numero_animal, producto_id, nodo_id);

ALTER TABLE public.limites_riesgo_numero ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS limites_riesgo_master_only ON public.limites_riesgo_numero;
CREATE POLICY limites_riesgo_master_only ON public.limites_riesgo_numero
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

-- 4. Tabla de Matriz de Permisos Granulares (RBAC)
CREATE TABLE IF NOT EXISTS public.rbac_permisos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  rol TEXT NOT NULL CHECK (rol IN ('superbanca', 'banca', 'listero')),
  permiso_key TEXT NOT NULL,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  orden_jerarquia INTEGER NOT NULL DEFAULT 1,
  updated_by_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (rol, permiso_key)
);

ALTER TABLE public.rbac_permisos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS rbac_permisos_select_authed ON public.rbac_permisos;
CREATE POLICY rbac_permisos_select_authed ON public.rbac_permisos
  FOR SELECT USING (public.mhplay_current_usuario_id() IS NOT NULL);

DROP POLICY IF EXISTS rbac_permisos_master_write ON public.rbac_permisos;
CREATE POLICY rbac_permisos_master_write ON public.rbac_permisos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

-- Seed inicial de permisos granulares por nivel
INSERT INTO public.rbac_permisos (rol, permiso_key, habilitado, orden_jerarquia)
VALUES
  -- Superbanca (Nivel 1)
  ('superbanca', 'mod_jerarquia', TRUE, 1),
  ('superbanca', 'mod_premiacion', TRUE, 1),
  ('superbanca', 'mod_productos', TRUE, 1),
  ('superbanca', 'mod_reportes', TRUE, 1),
  ('superbanca', 'act_crear_nodos', TRUE, 1),
  ('superbanca', 'act_suspender_nodos', TRUE, 1),
  ('superbanca', 'act_liberar_estacion', TRUE, 1),
  ('superbanca', 'act_config_corporativa', TRUE, 1),
  ('superbanca', 'act_monitor_cupos', TRUE, 1),
  ('superbanca', 'act_publicar_resultados', TRUE, 1),
  ('superbanca', 'act_gestionar_productos', TRUE, 1),
  ('superbanca', 'act_pagar_ticket', TRUE, 1),
  ('superbanca', 'act_anular_ticket', TRUE, 1),
  ('superbanca', 'rep_exportar_csv', TRUE, 1),
  ('superbanca', 'rep_ver_comisiones', TRUE, 1),
  ('superbanca', 'rep_ver_utilidad', TRUE, 1),
  -- Banca (Nivel 2)
  ('banca', 'mod_jerarquia', TRUE, 2),
  ('banca', 'mod_premiacion', TRUE, 2),
  ('banca', 'mod_productos', TRUE, 2),
  ('banca', 'mod_reportes', TRUE, 2),
  ('banca', 'act_crear_nodos', TRUE, 2),
  ('banca', 'act_suspender_nodos', TRUE, 2),
  ('banca', 'act_liberar_estacion', TRUE, 2),
  ('banca', 'act_config_corporativa', TRUE, 2),
  ('banca', 'act_monitor_cupos', TRUE, 2),
  ('banca', 'act_publicar_resultados', TRUE, 2),
  ('banca', 'act_gestionar_productos', TRUE, 2),
  ('banca', 'act_pagar_ticket', TRUE, 2),
  ('banca', 'act_anular_ticket', TRUE, 2),
  ('banca', 'rep_exportar_csv', TRUE, 2),
  ('banca', 'rep_ver_comisiones', TRUE, 2),
  ('banca', 'rep_ver_utilidad', TRUE, 2),
  -- Listero (Nivel 3)
  ('listero', 'mod_jerarquia', TRUE, 3),
  ('listero', 'mod_premiacion', TRUE, 3),
  ('listero', 'mod_productos', FALSE, 3),
  ('listero', 'mod_reportes', TRUE, 3),
  ('listero', 'act_crear_nodos', TRUE, 3),
  ('listero', 'act_suspender_nodos', TRUE, 3),
  ('listero', 'act_liberar_estacion', TRUE, 3),
  ('listero', 'act_config_corporativa', TRUE, 3),
  ('listero', 'act_monitor_cupos', TRUE, 3),
  ('listero', 'act_publicar_resultados', FALSE, 3),
  ('listero', 'act_gestionar_productos', FALSE, 3),
  ('listero', 'act_pagar_ticket', TRUE, 3),
  ('listero', 'act_anular_ticket', TRUE, 3),
  ('listero', 'rep_exportar_csv', TRUE, 3),
  ('listero', 'rep_ver_comisiones', TRUE, 3),
  ('listero', 'rep_ver_utilidad', TRUE, 3)
ON CONFLICT (rol, permiso_key) DO NOTHING;

-- 5. Evaluación jerárquica RBAC (Las reglas del Máster sobreescriben niveles inferiores)
CREATE OR REPLACE FUNCTION public.mhplay_has_permission(
  p_rol TEXT,
  p_permiso_key TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_sb BOOLEAN;
  v_bn BOOLEAN;
  v_ls BOOLEAN;
BEGIN
  IF p_rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN TRUE;
  END IF;
  IF p_rol = 'agencia' THEN
    RETURN TRUE;
  END IF;
  IF p_rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RETURN FALSE;
  END IF;

  SELECT COALESCE((SELECT habilitado FROM public.rbac_permisos WHERE rol = 'superbanca' AND permiso_key = p_permiso_key), TRUE) INTO v_sb;
  IF p_rol = 'superbanca' THEN
    RETURN v_sb;
  END IF;

  SELECT COALESCE((SELECT habilitado FROM public.rbac_permisos WHERE rol = 'banca' AND permiso_key = p_permiso_key), TRUE) INTO v_bn;
  IF p_rol = 'banca' THEN
    RETURN v_sb AND v_bn;
  END IF;

  SELECT COALESCE((SELECT habilitado FROM public.rbac_permisos WHERE rol = 'listero' AND permiso_key = p_permiso_key), TRUE) INTO v_ls;
  RETURN v_sb AND v_bn AND v_ls;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_my_permissions()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_keys TEXT[] := ARRAY[
    'mod_jerarquia', 'mod_premiacion', 'mod_productos', 'mod_reportes',
    'act_crear_nodos', 'act_suspender_nodos', 'act_liberar_estacion',
    'act_config_corporativa', 'act_monitor_cupos', 'act_publicar_resultados',
    'act_gestionar_productos', 'act_pagar_ticket', 'act_anular_ticket',
    'rep_exportar_csv', 'rep_ver_comisiones', 'rep_ver_utilidad'
  ];
  v_k TEXT;
  v_map JSONB := '{}'::jsonb;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  FOREACH v_k IN ARRAY v_keys LOOP
    v_map := v_map || jsonb_build_object(v_k, public.mhplay_has_permission(v_me.rol, v_k));
  END LOOP;

  RETURN jsonb_build_object('role', v_me.rol, 'permissions', v_map);
END;
$$;

-- 6. Auth Status y Bootstrap único del ROLE_MASTER_ADMIN (oculto)
CREATE OR REPLACE FUNCTION public.mhplay_auth_status()
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'needsSetup', NOT EXISTS (SELECT 1 FROM public.usuarios WHERE rol = 'superbanca'),
    'needsMasterSetup', NOT EXISTS (SELECT 1 FROM public.usuarios WHERE rol = 'ROLE_MASTER_ADMIN'),
    'hasEnvPasscode', FALSE
  );
$$;

CREATE OR REPLACE FUNCTION public.mhplay_setup_master_admin(
  p_username TEXT,
  p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_hash TEXT;
  v_master public.usuarios;
  v_token TEXT;
  v_token_hash TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE rol = 'ROLE_MASTER_ADMIN') THEN
    RAISE EXCEPTION 'La credencial Máster ya fue reclamada. Inicia sesión con tus credenciales.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario Máster debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña Máster debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'Ese nombre de usuario ya está en uso.' USING ERRCODE = 'P0001';
  END IF;

  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo
  )
  VALUES (
    'MST-00', 'Master Control Global', 'ROLE_MASTER_ADMIN', NULL, v_user, v_hash, 0, 9999999, TRUE
  )
  RETURNING * INTO v_master;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_master.id, 'MHPLAY MASTER', 'Consola Global de Riesgo')
  ON CONFLICT (nodo_id) DO NOTHING;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
  INSERT INTO public.sesiones (token_hash, usuario_id, expires_at)
  VALUES (v_token_hash, v_master.id, NOW() + INTERVAL '16 hours');

  RETURN jsonb_build_object(
    'token', v_token,
    'user', public.mhplay_format_node(v_master)
  );
END;
$$;

-- 7. Actualizar Login para soportar prefijo secreto root@ y aislar ROLE_MASTER_ADMIN
DROP FUNCTION IF EXISTS public.mhplay_login(TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_login(
  p_username TEXT,
  p_password TEXT,
  p_portal TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_raw_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_is_root_prefix BOOLEAN := (v_raw_user LIKE 'root@%');
  v_lookup_user TEXT := CASE
    WHEN v_raw_user LIKE 'root@%' THEN SUBSTR(v_raw_user, 6)
    ELSE v_raw_user
  END;
  v_u public.usuarios;
  v_token TEXT;
  v_token_hash TEXT;
  v_dev_id TEXT := TRIM(COALESCE(p_device_id, ''));
BEGIN
  IF v_raw_user = '' OR COALESCE(p_password, '') = '' THEN
    RAISE EXCEPTION 'Ingresa usuario y contraseña.' USING ERRCODE = 'P0001';
  END IF;
  IF v_lookup_user = '' THEN
    RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
  END IF;

  IF v_is_root_prefix THEN
    SELECT * INTO v_u
    FROM public.usuarios
    WHERE usuario = v_lookup_user
      AND rol = 'ROLE_MASTER_ADMIN'
    LIMIT 1;

    IF v_u.id IS NULL OR NOT v_u.activo OR v_u.clave_hash <> extensions.crypt(p_password, v_u.clave_hash) THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;

    IF p_portal = 'taquilla' THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT * INTO v_u FROM public.usuarios WHERE usuario = v_lookup_user LIMIT 1;

    IF v_u.id IS NULL OR v_u.rol = 'ROLE_MASTER_ADMIN' THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;
    IF NOT v_u.activo THEN
      RAISE EXCEPTION 'Esta cuenta está suspendida. Contacta a tu superior.' USING ERRCODE = 'P0001';
    END IF;
    IF v_u.clave_hash <> extensions.crypt(p_password, v_u.clave_hash) THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;

    IF p_portal = 'banca' AND v_u.rol = 'agencia' THEN
      RAISE EXCEPTION 'Las cuentas de Agencia / Taquilla operan únicamente desde el portal /taquilla.' USING ERRCODE = 'P0001';
    END IF;
    IF p_portal = 'taquilla' AND v_u.rol <> 'agencia' THEN
      RAISE EXCEPTION 'El portal Taquilla es exclusivo para cuentas de Agencia / Taquilla.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_u.rol = 'agencia' AND v_dev_id <> '' THEN
    IF v_u.device_id IS NULL OR v_u.device_id = '' THEN
      UPDATE public.usuarios
      SET device_id = v_dev_id, locked_at = NOW()
      WHERE id = v_u.id;
      v_u.device_id := v_dev_id;
    ELSIF v_u.device_id <> v_dev_id THEN
      RAISE EXCEPTION 'Esta taquilla ya está vinculada a otra estación/equipo. Contacta a tu superior para liberar la estación.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  DELETE FROM public.sesiones WHERE expires_at < NOW();
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
  INSERT INTO public.sesiones (token_hash, usuario_id, expires_at)
  VALUES (v_token_hash, v_u.id, NOW() + INTERVAL '16 hours');

  RETURN jsonb_build_object(
    'token', v_token,
    'user', public.mhplay_format_node(v_u)
  );
END;
$$;

-- 8. Ocultar ROLE_MASTER_ADMIN en Jerarquía y Reportes de Superbanca/Bancas/Listeros
CREATE OR REPLACE FUNCTION public.mhplay_get_hierarchy()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'nodes', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_node(u) ORDER BY
        CASE u.rol WHEN 'superbanca' THEN 1 WHEN 'banca' THEN 2 WHEN 'listero' THEN 3 ELSE 4 END, u.id ASC)
      FROM public.usuarios u
      WHERE u.rol <> 'ROLE_MASTER_ADMIN'
        AND (
          v_me.rol = 'ROLE_MASTER_ADMIN'
          OR public.mhplay_in_subtree(v_me.id, u.id)
        )
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_summary JSONB;
  v_by_node JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  WITH scoped_tickets AS (
    SELECT t.*, ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*) FILTER (WHERE estado <> 'anulado'),
    'tickets_pending', COUNT(*) FILTER (WHERE estado = 'pendiente'),
    'tickets_won', COUNT(*) FILTER (WHERE estado IN ('premiado', 'pagado')),
    'tickets_paid', COUNT(*) FILTER (WHERE estado = 'pagado'),
    'tickets_voided', COUNT(*) FILTER (WHERE estado = 'anulado'),
    'gross_sales', ROUND(COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_paid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'pagado'), 0), 2)::float8,
    'prizes_unpaid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'premiado'), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0),
      2
    )::float8
  ) INTO v_summary FROM scoped_tickets;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'node_id', u.id,
      'code', u.codigo,
      'name', u.nombre,
      'role', u.rol,
      'commission_pct', u.comision_pct::float8,
      'tickets_sold', stats.tickets_sold,
      'tickets_pending', stats.tickets_pending,
      'tickets_won', stats.tickets_won,
      'tickets_paid', stats.tickets_paid,
      'tickets_voided', stats.tickets_voided,
      'gross_sales', stats.gross_sales::float8,
      'commission_amount', ROUND(stats.gross_sales * u.comision_pct / 100.0, 2)::float8,
      'prizes_generated', stats.prizes_generated::float8,
      'prizes_paid', stats.prizes_paid::float8,
      'prizes_unpaid', stats.prizes_unpaid::float8,
      'net_balance', ROUND(stats.gross_sales - (stats.gross_sales * u.comision_pct / 100.0) - stats.prizes_generated, 2)::float8
    )
    ORDER BY u.id ASC
  ), '[]'::jsonb)
  INTO v_by_node
  FROM public.usuarios u
  CROSS JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE t.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE t.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE t.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE t.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE t.estado = 'anulado') AS tickets_voided,
      ROUND(COALESCE(SUM(t.monto_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'pagado'), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'premiado'), 0), 2) AS prizes_unpaid
    FROM public.tickets t
    WHERE public.mhplay_in_subtree(u.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) stats
  WHERE u.rol <> 'ROLE_MASTER_ADMIN'
    AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id));

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_balance', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    )
    ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

-- 9. RPCs Exclusivas del Panel Máster (Monitor Global de Riesgo, Topes por Número y RBAC)

CREATE OR REPLACE FUNCTION public.mhplay_master_risk_monitor(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_draw_time TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE
    WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE
    ELSE (NOW() AT TIME ZONE 'America/Caracas')::DATE
  END;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_rows JSONB;
  v_total_risk NUMERIC := 0;
  v_total_potential NUMERIC := 0;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  WITH agg AS (
    SELECT
      a.producto_id,
      ls.nombre AS product_name,
      ls.codigo AS product_code,
      ls.conjunto_animales AS animal_set,
      a.numero_animal,
      a.nombre_animal,
      COUNT(a.id) AS plays_count,
      COUNT(DISTINCT a.ticket_id) AS tickets_count,
      ROUND(COALESCE(SUM(a.monto), 0), 2) AS total_bet,
      ROUND(COALESCE(SUM(a.premio_potencial), 0), 2) AS potential_payout,
      (
        SELECT lr.monto_maximo
        FROM public.limites_riesgo_numero lr
        WHERE lr.activo = TRUE
          AND lr.nodo_id IS NULL
          AND lr.numero_animal = a.numero_animal
          AND (lr.producto_id IS NULL OR lr.producto_id = a.producto_id)
        ORDER BY CASE WHEN lr.producto_id IS NOT NULL THEN 0 ELSE 1 END, lr.id DESC
        LIMIT 1
      ) AS global_limit
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND (v_time = '' OR a.hora_sorteo = v_time)
    GROUP BY a.producto_id, ls.nombre, ls.codigo, ls.conjunto_animales, a.numero_animal, a.nombre_animal
  )
  SELECT
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', g.producto_id,
          'product_name', g.product_name,
          'product_code', g.product_code,
          'animal_set', g.animal_set,
          'numero_animal', g.numero_animal,
          'nombre_animal', g.nombre_animal,
          'plays_count', g.plays_count,
          'tickets_count', g.tickets_count,
          'total_bet', g.total_bet::float8,
          'potential_payout', g.potential_payout::float8,
          'global_limit', CASE WHEN g.global_limit IS NULL THEN NULL ELSE g.global_limit::float8 END,
          'saturation_pct', CASE
            WHEN g.global_limit IS NULL THEN NULL
            WHEN g.global_limit <= 0 THEN 100
            ELSE ROUND((g.total_bet / g.global_limit) * 100, 1)::float8
          END
        )
        ORDER BY g.total_bet DESC, g.potential_payout DESC
      )
      FROM agg g
    ), '[]'::jsonb),
    COALESCE((SELECT SUM(total_bet) FROM agg), 0),
    COALESCE((SELECT SUM(potential_payout) FROM agg), 0)
  INTO v_rows, v_total_risk, v_total_potential;

  RETURN jsonb_build_object(
    'date', v_date::text,
    'total_bet_red', ROUND(v_total_risk, 2)::float8,
    'total_potential_payout', ROUND(v_total_potential, 2)::float8,
    'rows', v_rows
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_get_risk_limits()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'limits', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', lr.id,
          'producto_id', lr.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'nodo_id', lr.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'numero_animal', lr.numero_animal,
          'monto_maximo', lr.monto_maximo::float8,
          'activo', lr.activo,
          'updated_at', to_char(lr.updated_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY
          CASE WHEN lr.nodo_id IS NULL THEN 0 ELSE 1 END,
          u.nombre NULLS FIRST,
          ls.nombre NULLS FIRST,
          lr.numero_animal ASC
      )
      FROM public.limites_riesgo_numero lr
      LEFT JOIN public.loterias_sorteos ls ON ls.id = lr.producto_id
      LEFT JOIN public.usuarios u ON u.id = lr.nodo_id
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_upsert_risk_limits(
  p_producto_id BIGINT DEFAULT NULL,
  p_nodo_id BIGINT DEFAULT NULL,
  p_numeros TEXT[] DEFAULT ARRAY[]::TEXT[],
  p_monto_maximo NUMERIC DEFAULT 10000,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod_set TEXT;
  v_raw TEXT;
  v_norm TEXT;
  v_count INTEGER := 0;
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF COALESCE(p_monto_maximo, -1) < 0 THEN
    RAISE EXCEPTION 'El límite máximo no puede ser negativo (usa 0 para bloqueo total).' USING ERRCODE = 'P0001';
  END IF;
  IF p_numeros IS NULL OR array_length(p_numeros, 1) IS NULL THEN
    RAISE EXCEPTION 'Selecciona al menos un número.' USING ERRCODE = 'P0001';
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_nodo_id IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.usuarios WHERE id = p_nodo_id AND rol <> 'ROLE_MASTER_ADMIN') THEN
      RAISE EXCEPTION 'Entidad de red no encontrada.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  FOREACH v_raw IN ARRAY p_numeros LOOP
    v_raw := TRIM(COALESCE(v_raw, ''));
    IF v_raw = '' THEN
      CONTINUE;
    END IF;

    IF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw ~ '^\d{3}$') THEN
      v_norm := public.mhplay_normalize_play(v_raw, 'triple_1000');
    ELSE
      v_norm := public.mhplay_normalize_animal(v_raw);
    END IF;

    UPDATE public.limites_riesgo_numero
    SET
      monto_maximo = ROUND(p_monto_maximo, 2),
      activo = COALESCE(p_activo, TRUE),
      creado_por_id = v_me.id,
      updated_at = NOW()
    WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
      AND producto_id IS NOT DISTINCT FROM p_producto_id
      AND numero_animal = v_norm
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
      INSERT INTO public.limites_riesgo_numero (
        producto_id, nodo_id, numero_animal, monto_maximo, activo, creado_por_id
      )
      VALUES (
        p_producto_id, p_nodo_id, v_norm, ROUND(p_monto_maximo, 2), COALESCE(p_activo, TRUE), v_me.id
      );
    END IF;
    v_count := v_count + 1;
  END LOOP;

  RETURN jsonb_build_object('ok', TRUE, 'updated_count', v_count);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_delete_risk_limit(p_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  DELETE FROM public.limites_riesgo_numero WHERE id = p_id;
  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_get_rbac()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'permissions', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', rp.id,
          'rol', rp.rol,
          'permiso_key', rp.permiso_key,
          'habilitado', rp.habilitado,
          'orden_jerarquia', rp.orden_jerarquia,
          'updated_at', to_char(rp.updated_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY rp.orden_jerarquia ASC, rp.permiso_key ASC
      )
      FROM public.rbac_permisos rp
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_set_rbac(
  p_rol TEXT,
  p_permiso_key TEXT,
  p_habilitado BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_ord INTEGER;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF p_rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Rol inválido en matriz RBAC.' USING ERRCODE = 'P0001';
  END IF;

  v_ord := CASE p_rol WHEN 'superbanca' THEN 1 WHEN 'banca' THEN 2 ELSE 3 END;

  INSERT INTO public.rbac_permisos (rol, permiso_key, habilitado, orden_jerarquia, updated_by_id, updated_at)
  VALUES (p_rol, TRIM(p_permiso_key), COALESCE(p_habilitado, FALSE), v_ord, v_me.id, NOW())
  ON CONFLICT (rol, permiso_key)
  DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    updated_by_id = v_me.id,
    updated_at = NOW();

  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

-- 10. Función auxiliar para resolver límite de riesgo Máster aplicable a un nodo/producto/número
CREATE OR REPLACE FUNCTION public.mhplay_effective_master_risk_limit(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT lr.monto_maximo
  FROM public.limites_riesgo_numero lr
  WHERE lr.activo = TRUE
    AND lr.nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND lr.numero_animal = p_numero_animal
    AND (lr.producto_id IS NULL OR lr.producto_id = p_producto_id)
  ORDER BY
    CASE WHEN lr.producto_id IS NOT NULL THEN 0 ELSE 1 END,
    lr.id DESC
  LIMIT 1;
$$;

-- 11. Actualizar mhplay_check_topes y mhplay_create_ticket para validar Límites Globales/Entidad de Riesgo del Máster
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_prod.conjunto_animales = 'triple_1000' AND v_num !~ '^\d{3}$' THEN
      v_errors := v_errors || jsonb_build_array('Número "' || v_num || '" inválido para ' || v_prod.nombre || ' (000 a 999).');
      CONTINUE;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    -- Nivel 0 (Máster): Límite Global de Riesgo por Número en toda la red
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Número sobrepasado de cupo global (' || v_slot.product_name || ' #' || v_slot.norm_num || ' · ' || v_slot.draw_time ||
          '): tope global Bs. ' || ROUND(v_master_global_cap, 2) || ', disponible Bs. ' || ROUND(GREATEST(0, v_master_global_cap - v_sold), 2) || '.'
        );
        CONTINUE;
      END IF;
    END IF;

    -- Nivel 0B (Máster): Límites especiales por entidad (Superbanca / Banca / Listero / Agencia)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Número sobrepasado de cupo global en ' || v_entity_name || ' (' || v_slot.product_name || ' #' || v_slot.norm_num ||
            '): tope Bs. ' || ROUND(v_master_entity_cap, 2) || ', disponible Bs. ' || ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2) || '.'
          );
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
          ', disponible ' || ROUND(GREATEST(0, v_sb_cap - v_sold), 2) || '.'
        );
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := v_prod.moneda;
    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      IF v_num !~ '^\d{3}$' THEN
        RAISE EXCEPTION 'Número "%" no válido para % (debe ser de 000 a 999).', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a
      WHERE a ->> 'number' = v_num
      LIMIT 1;
      IF v_animal_name IS NULL THEN
        RAISE EXCEPTION 'Número "%" no válido para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 0 (Máster): Validación de Límite de Riesgo Global por Número
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global Bs. %, vendido Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_master_global_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster): Validación de Límite de Riesgo por Entidad
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite Bs. %, vendido Bs. %, disponible Bs. %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_master_entity_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo Bs. %, vendido Bs. %, disponible Bs. %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        ROUND(v_agency_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_listero_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_banca_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_sb_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_animal_name := 'Triple';
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a WHERE a ->> 'number' = v_num LIMIT 1;
    END IF;

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

-- 12. Reforzar RBAC en Backend para acciones administrativas (reglas Máster sobreescriben niveles inferiores)
CREATE OR REPLACE FUNCTION public.mhplay_release_station(
  p_agencia_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_allowed BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para liberar estaciones.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_liberar_estacion') THEN
    RAISE EXCEPTION 'Acción deshabilitada por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_agencia_id AND rol = 'agencia';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla/agencia especificada no existe.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
    v_allowed := TRUE;
  ELSIF v_me.rol = 'banca' THEN
    v_allowed := public.mhplay_in_subtree(v_me.id, v_target.id);
  ELSIF v_me.rol = 'listero' THEN
    v_allowed := (v_target.padre_id = v_me.id);
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'No tienes permisos jerárquicos para liberar esta estación.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.usuarios
  SET device_id = NULL, locked_at = NULL
  WHERE id = v_target.id;

  RETURN jsonb_build_object('ok', TRUE, 'message', 'Estación liberada exitosamente.');
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_void_ticket(
  p_ticket_id BIGINT,
  p_reason TEXT DEFAULT 'Anulación solicitada en taquilla'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_t public.tickets;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_anular_ticket') THEN
    RAISE EXCEPTION 'La anulación de tickets fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_t FROM public.tickets WHERE id = p_ticket_id;
  IF v_t.id IS NULL OR (v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, v_t.agencia_id)) THEN
    RAISE EXCEPTION 'Ticket no encontrado.' USING ERRCODE = 'P0001';
  END IF;
  IF v_t.estado <> 'pendiente' THEN
    RAISE EXCEPTION 'Solo se pueden anular tickets pendientes antes de su premiación.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.apuestas WHERE ticket_id = p_ticket_id AND evaluado = TRUE) THEN
    RAISE EXCEPTION 'Este ticket ya tiene sorteos evaluados y no puede anularse.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.tickets
  SET estado = 'anulado', anulado_at = NOW(), motivo_anulacion = LEFT(TRIM(COALESCE(p_reason, 'Anulado')), 140)
  WHERE id = p_ticket_id;

  UPDATE public.agencias
  SET saldo_caja = saldo_caja - v_t.monto_total
  WHERE usuario_id = v_t.agencia_id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(p_ticket_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_pay_ticket(p_ticket_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_t public.tickets;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_pagar_ticket') THEN
    RAISE EXCEPTION 'El pago de tickets fue restringido por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_t FROM public.tickets WHERE id = p_ticket_id;
  IF v_t.id IS NULL OR (v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, v_t.agencia_id)) THEN
    RAISE EXCEPTION 'Ticket no encontrado.' USING ERRCODE = 'P0001';
  END IF;
  IF v_t.estado = 'pagado' THEN
    RAISE EXCEPTION 'Este ticket ya fue pagado anteriormente.' USING ERRCODE = 'P0001';
  END IF;
  IF v_t.estado <> 'premiado' OR v_t.premio_total <= 0 THEN
    RAISE EXCEPTION 'Solo se pueden pagar tickets con estado Premiado.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.tickets
  SET estado = 'pagado', pagado_at = NOW(), pagado_por_id = v_me.id
  WHERE id = p_ticket_id;

  UPDATE public.agencias
  SET saldo_caja = saldo_caja - v_t.premio_total
  WHERE usuario_id = v_t.agencia_id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(p_ticket_id));
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_upsert_tope(BIGINT, BIGINT, TEXT, NUMERIC, BOOLEAN, TEXT, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC);
CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE,
  p_moneda TEXT DEFAULT 'BOLIVARES',
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar cupos y configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa y cupos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Máster pueden configurar parámetros globales de toda la red.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL THEN
    IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_target FROM public.usuarios WHERE id = p_nodo_id AND rol <> 'ROLE_MASTER_ADMIN';
    IF v_target.id IS NULL THEN
      RAISE EXCEPTION 'El nodo seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'El producto seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  UPDATE public.topes_jugada
  SET
    monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1000)), 2),
    porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
    participa = ROUND(COALESCE(p_participa, 0), 2),
    limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
    venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
    limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
    limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
    limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
    activo = COALESCE(p_activo, TRUE),
    creado_por_id = v_me.id
  WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND producto_id IS NOT DISTINCT FROM p_producto_id
    AND moneda IS NOT DISTINCT FROM v_moneda
    AND numero_animal IS NOT DISTINCT FROM v_norm_num
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    INSERT INTO public.topes_jugada (
      nodo_id, producto_id, numero_animal, moneda,
      porcentaje, participa, limite_minimo, venta_fraccion,
      monto_maximo, limite_tiempo, limite_final, limite_terminal,
      activo, creado_por_id
    )
    VALUES (
      p_nodo_id, p_producto_id, v_norm_num, v_moneda,
      ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
      ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
      ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
      ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
      COALESCE(p_activo, TRUE), v_me.id
    )
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_publish_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_draw_id BIGINT;
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_publicar_resultados') THEN
    RAISE EXCEPTION 'La carga de resultados fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_num := public.mhplay_normalize_play(p_winning_number, v_prod.conjunto_animales);

  IF v_prod.conjunto_animales = 'triple_1000' THEN
    IF v_num !~ '^\d{3}$' THEN
      RAISE EXCEPTION 'El triple ganador "%" debe tener 3 dígitos (000 a 999) para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
    v_animal := 'Triple';
  ELSE
    SELECT a ->> 'name' INTO v_animal
    FROM jsonb_array_elements(v_prod.animales_json) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    IF v_animal IS NULL THEN
      RAISE EXCEPTION 'El número "%" no existe en %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time) THEN
    RAISE EXCEPTION 'Este sorteo ya fue premiado anteriormente.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = (a.numero_animal = v_num),
    monto_premio = CASE WHEN a.numero_animal = v_num THEN a.premio_potencial ELSE 0 END
  FROM public.tickets t
  WHERE t.id = a.ticket_id
    AND t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time;

  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_count, v_total_payout
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  WHERE t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time
    AND a.es_ganador = TRUE;

  FOR v_tid IN
    SELECT DISTINCT a.ticket_id
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.producto_id = p_product_id
      AND a.fecha_sorteo = v_date
      AND a.hora_sorteo = v_time
  LOOP
    SELECT
      COALESCE(SUM(monto_premio), 0),
      COUNT(*) FILTER (WHERE evaluado = FALSE)
    INTO v_prize, v_pending
    FROM public.apuestas
    WHERE ticket_id = v_tid;

    v_status := CASE
      WHEN v_prize > 0 THEN 'premiado'
      WHEN v_pending = 0 THEN 'no_premiado'
      ELSE 'pendiente'
    END;

    UPDATE public.tickets
    SET premio_total = ROUND(v_prize, 2), estado = v_status
    WHERE id = v_tid;
  END LOOP;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2), v_me.id
  )
  RETURNING id INTO v_draw_id;

  RETURN jsonb_build_object(
    'draw', (
      SELECT jsonb_build_object(
        'id', r.id,
        'product_id', r.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', r.fecha_sorteo::text,
        'draw_time', r.hora_sorteo,
        'winning_number', r.numero_ganador,
        'winning_animal', r.animal_ganador,
        'winning_tickets_count', r.tickets_ganadores,
        'total_payout', r.total_premios::float8,
        'published_by_name', v_me.nombre,
        'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.resultados_sorteos r WHERE r.id = v_draw_id
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_node(
  p_name TEXT,
  p_role TEXT,
  p_parent_id BIGINT,
  p_username TEXT,
  p_password TEXT,
  p_commission_pct NUMERIC DEFAULT 10,
  p_max_bet_limit NUMERIC DEFAULT 5000
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_parent public.usuarios;
  v_banca_id BIGINT;
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_prefix TEXT;
  v_code TEXT;
  v_hash TEXT;
  v_new public.usuarios;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'agencia' THEN
    RAISE EXCEPTION 'Las agencias no pueden crear cuentas en la red.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_crear_nodos') THEN
    RAISE EXCEPTION 'La creación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_role NOT IN ('banca', 'listero', 'agencia') THEN
    RAISE EXCEPTION 'Rol inválido.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'banca' AND p_role = 'banca' THEN
    RAISE EXCEPTION 'No tienes permisos para crear Bancas.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'listero' AND p_role <> 'agencia' THEN
    RAISE EXCEPTION 'Un Listero solo puede crear Agencias / Taquillas.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre comercial válido.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_parent_id) THEN
    RAISE EXCEPTION 'No puedes asignar cuentas fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_parent
  FROM public.usuarios
  WHERE id = p_parent_id AND activo = TRUE AND rol <> 'ROLE_MASTER_ADMIN';
  IF v_parent.id IS NULL THEN
    RAISE EXCEPTION 'El superior seleccionado no existe o está suspendido.' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_prefix := CASE p_role WHEN 'banca' THEN 'BN' WHEN 'listero' THEN 'LS' ELSE 'AG' END;
  v_code := v_prefix || '-' || UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo)
  VALUES (
    v_code,
    v_name,
    p_role,
    v_parent.id,
    v_user,
    v_hash,
    GREATEST(0, LEAST(100, COALESCE(p_commission_pct, 0))),
    GREATEST(1, COALESCE(p_max_bet_limit, 5000)),
    TRUE
  )
  RETURNING * INTO v_new;

  IF p_role = 'banca' THEN
    INSERT INTO public.bancas (usuario_id, superbanca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
  ELSIF p_role = 'listero' THEN
    INSERT INTO public.listeros (usuario_id, banca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
  ELSIF p_role = 'agencia' THEN
    v_banca_id := v_parent.padre_id;
    INSERT INTO public.agencias (usuario_id, listero_id, banca_id, nombre, comision_pct, tope_jugada)
    VALUES (v_new.id, v_parent.id, v_banca_id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
    INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
    VALUES (v_new.id, UPPER(v_new.nombre), 'Taquilla Oficial de Animalitos')
    ON CONFLICT (nodo_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_new));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_update_node(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_hash TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'agencia' THEN
    RAISE EXCEPTION 'Sin permisos administrativos.' USING ERRCODE = 'P0001';
  END IF;
  IF p_id = v_me.id THEN
    RAISE EXCEPTION 'No puedes modificar tu propia cuenta desde aquí.' USING ERRCODE = 'P0001';
  END IF;
  IF p_active IS NOT NULL AND NOT public.mhplay_has_permission(v_me.rol, 'act_suspender_nodos') THEN
    RAISE EXCEPTION 'La suspensión o reactivación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_id) THEN
    RAISE EXCEPTION 'Nodo fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_id AND rol <> 'ROLE_MASTER_ADMIN';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Cuenta no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    comision_pct = COALESCE(GREATEST(0, LEAST(100, p_commission_pct)), v_target.comision_pct),
    tope_jugada = COALESCE(GREATEST(1, p_max_bet_limit), v_target.tope_jugada),
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash
  WHERE id = p_id
  RETURNING * INTO v_updated;

  UPDATE public.bancas SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;
  UPDATE public.listeros SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;
  UPDATE public.agencias SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, tope_jugada = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_id;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_updated));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_set TEXT := CASE
    WHEN p_animal_set IN ('standard_38', 'extended_77', 'custom', 'triple_1000') THEN p_animal_set
    ELSE 'standard_38'
  END;
  v_animals JSONB;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF v_set = 'triple_1000' THEN
    v_animals := '[]'::jsonb;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(2000, p_payout_multiplier)),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_created.id,
      'code', v_created.codigo,
      'name', v_created.nombre,
      'payout_multiplier', v_created.multiplicador::float8,
      'animal_set', v_created.conjunto_animales,
      'animals', v_created.animales_json,
      'draw_times', v_created.horarios_json,
      'close_minutes_before', v_created.minutos_cierre,
      'min_bet', v_created.apuesta_min::float8,
      'max_bet', v_created.apuesta_max::float8,
      'currency', v_created.moneda,
      'active', 1,
      'is_default', 0,
      'created_at', to_char(v_created.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_update_product(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_payout_multiplier NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_min_bet NUMERIC DEFAULT NULL,
  p_max_bet NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_draw_times JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_existing public.loterias_sorteos;
  v_updated public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'No tienes permisos para editar productos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_existing FROM public.loterias_sorteos WHERE id = p_id;
  IF v_existing.id IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.loterias_sorteos
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_existing.nombre),
    multiplicador = COALESCE(GREATEST(1, p_payout_multiplier), v_existing.multiplicador),
    activo = COALESCE(p_active, v_existing.activo),
    apuesta_min = COALESCE(GREATEST(0.01, p_min_bet), v_existing.apuesta_min),
    apuesta_max = COALESCE(GREATEST(0.01, p_max_bet), v_existing.apuesta_max),
    moneda = COALESCE(NULLIF(TRIM(p_currency), ''), v_existing.moneda),
    horarios_json = COALESCE(p_draw_times, v_existing.horarios_json)
  WHERE id = p_id
  RETURNING * INTO v_updated;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_updated.id,
      'code', v_updated.codigo,
      'name', v_updated.nombre,
      'payout_multiplier', v_updated.multiplicador::float8,
      'animal_set', v_updated.conjunto_animales,
      'animals', v_updated.animales_json,
      'draw_times', v_updated.horarios_json,
      'close_minutes_before', v_updated.minutos_cierre,
      'min_bet', v_updated.apuesta_min::float8,
      'max_bet', v_updated.apuesta_max::float8,
      'currency', v_updated.moneda,
      'active', CASE WHEN v_updated.activo THEN 1 ELSE 0 END,
      'is_default', CASE WHEN v_updated.es_default THEN 1 ELSE 0 END,
      'created_at', to_char(v_updated.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 007_mhplay_root_prefix_login.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 007: Autenticación Máster mediante Prefijo Secreto root@
-- ============================================================================

DROP FUNCTION IF EXISTS public.mhplay_login(TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_login(
  p_username TEXT,
  p_password TEXT,
  p_portal TEXT DEFAULT NULL,
  p_device_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_raw_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_is_root_prefix BOOLEAN := (v_raw_user LIKE 'root@%');
  v_lookup_user TEXT := CASE
    WHEN v_raw_user LIKE 'root@%' THEN SUBSTR(v_raw_user, 6)
    ELSE v_raw_user
  END;
  v_u public.usuarios;
  v_token TEXT;
  v_token_hash TEXT;
  v_dev_id TEXT := TRIM(COALESCE(p_device_id, ''));
BEGIN
  IF v_raw_user = '' OR COALESCE(p_password, '') = '' THEN
    RAISE EXCEPTION 'Ingresa usuario y contraseña.' USING ERRCODE = 'P0001';
  END IF;
  IF v_lookup_user = '' THEN
    RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
  END IF;

  IF v_is_root_prefix THEN
    SELECT * INTO v_u
    FROM public.usuarios
    WHERE usuario = v_lookup_user
      AND rol = 'ROLE_MASTER_ADMIN'
    LIMIT 1;

    IF v_u.id IS NULL OR NOT v_u.activo OR v_u.clave_hash <> extensions.crypt(p_password, v_u.clave_hash) THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;

    IF p_portal = 'taquilla' THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT * INTO v_u FROM public.usuarios WHERE usuario = v_lookup_user LIMIT 1;

    IF v_u.id IS NULL OR v_u.rol = 'ROLE_MASTER_ADMIN' THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;
    IF NOT v_u.activo THEN
      RAISE EXCEPTION 'Esta cuenta está suspendida. Contacta a tu superior.' USING ERRCODE = 'P0001';
    END IF;
    IF v_u.clave_hash <> extensions.crypt(p_password, v_u.clave_hash) THEN
      RAISE EXCEPTION 'Usuario o contraseña incorrectos.' USING ERRCODE = 'P0001';
    END IF;

    IF p_portal = 'banca' AND v_u.rol = 'agencia' THEN
      RAISE EXCEPTION 'Las cuentas de Agencia / Taquilla operan únicamente desde el portal /taquilla.' USING ERRCODE = 'P0001';
    END IF;
    IF p_portal = 'taquilla' AND v_u.rol <> 'agencia' THEN
      RAISE EXCEPTION 'El portal Taquilla es exclusivo para cuentas de Agencia / Taquilla.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_u.rol = 'agencia' AND v_dev_id <> '' THEN
    IF v_u.device_id IS NULL OR v_u.device_id = '' THEN
      UPDATE public.usuarios
      SET device_id = v_dev_id, locked_at = NOW()
      WHERE id = v_u.id;
      v_u.device_id := v_dev_id;
    ELSIF v_u.device_id <> v_dev_id THEN
      RAISE EXCEPTION 'Esta taquilla ya está vinculada a otra estación/equipo. Contacta a tu superior para liberar la estación.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  DELETE FROM public.sesiones WHERE expires_at < NOW();
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  v_token_hash := encode(extensions.digest(convert_to(v_token, 'UTF8'), 'sha256'), 'hex');
  INSERT INTO public.sesiones (token_hash, usuario_id, expires_at)
  VALUES (v_token_hash, v_u.id, NOW() + INTERVAL '16 hours');

  RETURN jsonb_build_object(
    'token', v_token,
    'user', public.mhplay_format_node(v_u)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_login(TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 008_mhplay_master_modules.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 008: Módulos Globales del Panel Máster + Superbanca Maestra
-- 1) Premiación Manual/Edición + APIs de Premiación Automática (api_providers, sorteo_results)
-- 2) Creación y Gestión Global de Superbancas (superbancas)
-- 3) Superbanca Maestra Exclusiva de Reportes de Ventas (ROLE_SUPERBANCA_MAESTRA, superbanca_maestra_access)
-- ============================================================================

-- 1. Ampliar roles en public.usuarios para incluir ROLE_SUPERBANCA_MAESTRA
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.usuarios'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%superbanca%'
  LOOP
    EXECUTE format('ALTER TABLE public.usuarios DROP CONSTRAINT %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.usuarios
  ADD CONSTRAINT usuarios_rol_check
  CHECK (rol IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA', 'superbanca', 'banca', 'listero', 'agencia'));

-- 2. Actualizar trigger de jerarquía para permitir ROLE_SUPERBANCA_MAESTRA sin superior
CREATE OR REPLACE FUNCTION public.mhplay_enforce_hierarchy()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_parent_rol TEXT;
BEGIN
  IF NEW.rol IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA', 'superbanca') THEN
    IF NEW.padre_id IS NOT NULL THEN
      RAISE EXCEPTION 'Este nivel administrativo raíz no puede depender de un superior.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF NEW.padre_id IS NULL THEN
      RAISE EXCEPTION 'Debes seleccionar un superior directo para este nivel.' USING ERRCODE = 'P0001';
    END IF;
    SELECT rol INTO v_parent_rol FROM public.usuarios WHERE id = NEW.padre_id;
    IF v_parent_rol IS NULL OR v_parent_rol IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA') THEN
      RAISE EXCEPTION 'El superior seleccionado no existe o no es válido.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'banca' AND v_parent_rol <> 'superbanca' THEN
      RAISE EXCEPTION 'Una Banca solo puede depender de una Superbanca.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'listero' AND v_parent_rol <> 'banca' THEN
      RAISE EXCEPTION 'Un Listero solo puede depender de una Banca.' USING ERRCODE = 'P0001';
    END IF;
    IF NEW.rol = 'agencia' AND v_parent_rol <> 'listero' THEN
      RAISE EXCEPTION 'Una Agencia solo puede depender de un Listero.' USING ERRCODE = 'P0001';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- 3. Tabla public.superbancas (Entidades del nivel más alto gestionadas por Máster)
CREATE TABLE IF NOT EXISTS public.superbancas (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  usuario_id BIGINT NOT NULL UNIQUE REFERENCES public.usuarios(id) ON DELETE CASCADE,
  codigo TEXT NOT NULL UNIQUE,
  nombre TEXT NOT NULL,
  limite_credito_global NUMERIC(14, 2) NOT NULL DEFAULT 50000 CHECK (limite_credito_global > 0),
  moneda_defecto TEXT NOT NULL DEFAULT 'Bs.',
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  creado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_superbancas_usuario ON public.superbancas(usuario_id);

-- Backfill de Superbancas existentes en public.usuarios
INSERT INTO public.superbancas (usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo)
SELECT
  u.id,
  u.codigo,
  u.nombre,
  GREATEST(1, COALESCE(u.tope_jugada, 50000)),
  'Bs.',
  u.activo
FROM public.usuarios u
WHERE u.rol = 'superbanca'
ON CONFLICT (usuario_id) DO NOTHING;

ALTER TABLE public.superbancas ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS superbancas_master_all ON public.superbancas;
CREATE POLICY superbancas_master_all ON public.superbancas
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS superbancas_self_select ON public.superbancas;
CREATE POLICY superbancas_self_select ON public.superbancas
  FOR SELECT USING (usuario_id = public.mhplay_current_usuario_id());

-- 4. Tabla public.superbanca_maestra_access (Cobertura de Superbancas asignadas a ROLE_SUPERBANCA_MAESTRA)
CREATE TABLE IF NOT EXISTS public.superbanca_maestra_access (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  maestra_user_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  superbanca_id BIGINT REFERENCES public.usuarios(id) ON DELETE CASCADE,
  acceso_todas BOOLEAN NOT NULL DEFAULT FALSE,
  creado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_superbanca_maestra_unique
  ON public.superbanca_maestra_access (maestra_user_id, COALESCE(superbanca_id, -1), acceso_todas);

CREATE INDEX IF NOT EXISTS idx_superbanca_maestra_user
  ON public.superbanca_maestra_access(maestra_user_id);

ALTER TABLE public.superbanca_maestra_access ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sb_maestra_access_master_all ON public.superbanca_maestra_access;
CREATE POLICY sb_maestra_access_master_all ON public.superbanca_maestra_access
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS sb_maestra_access_self_select ON public.superbanca_maestra_access;
CREATE POLICY sb_maestra_access_self_select ON public.superbanca_maestra_access
  FOR SELECT USING (maestra_user_id = public.mhplay_current_usuario_id());

-- 5. Tabla public.api_providers + toggle auto_premiar_api en loterias_sorteos
ALTER TABLE public.loterias_sorteos
  ADD COLUMN IF NOT EXISTS auto_premiar_api BOOLEAN NOT NULL DEFAULT FALSE;

CREATE TABLE IF NOT EXISTS public.api_providers (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre TEXT NOT NULL,
  tipo TEXT NOT NULL DEFAULT 'custom_json' CHECK (tipo IN ('tuazar', 'loteriadehoy', 'custom_json', 'scraping')),
  endpoint_url TEXT NOT NULL,
  api_token TEXT DEFAULT NULL,
  intervalo_minutos INTEGER NOT NULL DEFAULT 5 CHECK (intervalo_minutos >= 1 AND intervalo_minutos <= 1440),
  mapeo_productos_json JSONB NOT NULL DEFAULT '{}'::jsonb,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  ultimo_sync_at TIMESTAMPTZ DEFAULT NULL,
  ultimo_estado TEXT DEFAULT NULL,
  ultimo_detalle TEXT DEFAULT NULL,
  creado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE public.api_providers ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS api_providers_master_only ON public.api_providers;
CREATE POLICY api_providers_master_only ON public.api_providers
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

-- 6. Tabla public.sorteo_results (Trazabilidad completa Manual/API + Edición por Máster)
CREATE TABLE IF NOT EXISTS public.sorteo_results (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE RESTRICT,
  fecha_sorteo DATE NOT NULL,
  hora_sorteo TEXT NOT NULL,
  numero_ganador TEXT NOT NULL,
  animal_ganador TEXT NOT NULL,
  tickets_ganadores INTEGER NOT NULL DEFAULT 0,
  total_premios NUMERIC(12, 2) NOT NULL DEFAULT 0,
  origen TEXT NOT NULL DEFAULT 'manual' CHECK (origen IN ('manual', 'api')),
  provider_id BIGINT REFERENCES public.api_providers(id) ON DELETE SET NULL,
  raw_payload JSONB DEFAULT NULL,
  publicado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  editado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  editado_at TIMESTAMPTZ DEFAULT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (producto_id, fecha_sorteo, hora_sorteo)
);

CREATE INDEX IF NOT EXISTS idx_sorteo_results_lookup
  ON public.sorteo_results(fecha_sorteo DESC, producto_id, hora_sorteo);

-- Backfill resultados existentes hacia sorteo_results
INSERT INTO public.sorteo_results (
  producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
  tickets_ganadores, total_premios, origen, publicado_por_id, created_at
)
SELECT
  r.producto_id, r.fecha_sorteo, r.hora_sorteo, r.numero_ganador, r.animal_ganador,
  r.tickets_ganadores, r.total_premios, 'manual', r.publicado_por_id, r.created_at
FROM public.resultados_sorteos r
ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO NOTHING;

ALTER TABLE public.sorteo_results ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS sorteo_results_select_authed ON public.sorteo_results;
CREATE POLICY sorteo_results_select_authed ON public.sorteo_results
  FOR SELECT USING (public.mhplay_current_usuario_id() IS NOT NULL);

DROP POLICY IF EXISTS sorteo_results_master_write ON public.sorteo_results;
CREATE POLICY sorteo_results_master_write ON public.sorteo_results
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

-- 7. Actualizar mhplay_has_permission para restringir estrictamente a ROLE_SUPERBANCA_MAESTRA
CREATE OR REPLACE FUNCTION public.mhplay_has_permission(
  p_rol TEXT,
  p_permiso_key TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_sb BOOLEAN;
  v_bn BOOLEAN;
  v_ls BOOLEAN;
BEGIN
  IF p_rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN TRUE;
  END IF;
  IF p_rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN p_permiso_key IN ('mod_reportes', 'rep_ver_comisiones', 'rep_ver_utilidad', 'rep_exportar_csv');
  END IF;
  IF p_rol = 'agencia' THEN
    RETURN TRUE;
  END IF;
  IF p_rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RETURN FALSE;
  END IF;

  SELECT COALESCE((SELECT habilitado FROM public.rbac_permisos WHERE rol = 'superbanca' AND permiso_key = p_permiso_key), TRUE) INTO v_sb;
  IF p_rol = 'superbanca' THEN
    RETURN v_sb;
  END IF;

  SELECT COALESCE((SELECT habilitado FROM public.rbac_permisos WHERE rol = 'banca' AND permiso_key = p_permiso_key), TRUE) INTO v_bn;
  IF p_rol = 'banca' THEN
    RETURN v_sb AND v_bn;
  END IF;

  SELECT COALESCE((SELECT habilitado FROM public.rbac_permisos WHERE rol = 'listero' AND permiso_key = p_permiso_key), TRUE) INTO v_ls;
  RETURN v_sb AND v_bn AND v_ls;
END;
$$;

-- 8. Actualizar mhplay_get_hierarchy y mhplay_release_station para multi-Superbanca y aislamiento de Maestras
CREATE OR REPLACE FUNCTION public.mhplay_get_hierarchy()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN jsonb_build_object(
      'nodes', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_node(u) ORDER BY
          CASE u.rol WHEN 'superbanca' THEN 1 WHEN 'banca' THEN 2 WHEN 'listero' THEN 3 ELSE 4 END, u.id ASC)
        FROM public.usuarios u
        WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            WHERE sma.maestra_user_id = v_me.id
              AND (
                sma.acceso_todas = TRUE
                OR (sma.superbanca_id IS NOT NULL AND public.mhplay_in_subtree(sma.superbanca_id, u.id))
              )
          )
      ), '[]'::jsonb)
    );
  END IF;

  RETURN jsonb_build_object(
    'nodes', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_node(u) ORDER BY
        CASE u.rol WHEN 'superbanca' THEN 1 WHEN 'banca' THEN 2 WHEN 'listero' THEN 3 ELSE 4 END, u.id ASC)
      FROM public.usuarios u
      WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
        AND (
          v_me.rol = 'ROLE_MASTER_ADMIN'
          OR public.mhplay_in_subtree(v_me.id, u.id)
        )
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_release_station(
  p_agencia_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_allowed BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para liberar estaciones.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_liberar_estacion') THEN
    RAISE EXCEPTION 'Acción deshabilitada por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_agencia_id AND rol = 'agencia';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla/agencia especificada no existe.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    v_allowed := TRUE;
  ELSIF v_me.rol IN ('superbanca', 'banca') THEN
    v_allowed := public.mhplay_in_subtree(v_me.id, v_target.id);
  ELSIF v_me.rol = 'listero' THEN
    v_allowed := (v_target.padre_id = v_me.id);
  END IF;

  IF NOT v_allowed THEN
    RAISE EXCEPTION 'No tienes permisos jerárquicos para liberar esta estación.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.usuarios
  SET device_id = NULL, locked_at = NULL
  WHERE id = v_target.id;

  RETURN jsonb_build_object('ok', TRUE, 'message', 'Estación liberada exitosamente.');
END;
$$;

-- Bloquear ROLE_SUPERBANCA_MAESTRA en mutaciones operativas
CREATE OR REPLACE FUNCTION public.mhplay_create_node(
  p_name TEXT,
  p_role TEXT,
  p_parent_id BIGINT,
  p_username TEXT,
  p_password TEXT,
  p_commission_pct NUMERIC DEFAULT 10,
  p_max_bet_limit NUMERIC DEFAULT 5000
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_parent public.usuarios;
  v_banca_id BIGINT;
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_prefix TEXT;
  v_code TEXT;
  v_hash TEXT;
  v_new public.usuarios;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Este rol no tiene permisos para crear cuentas en la red.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_crear_nodos') THEN
    RAISE EXCEPTION 'La creación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_role NOT IN ('banca', 'listero', 'agencia') THEN
    RAISE EXCEPTION 'Rol inválido.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'banca' AND p_role = 'banca' THEN
    RAISE EXCEPTION 'No tienes permisos para crear Bancas.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'listero' AND p_role <> 'agencia' THEN
    RAISE EXCEPTION 'Un Listero solo puede crear Agencias / Taquillas.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre comercial válido.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_parent_id) THEN
    RAISE EXCEPTION 'No puedes asignar cuentas fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_parent
  FROM public.usuarios
  WHERE id = p_parent_id AND activo = TRUE AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_parent.id IS NULL THEN
    RAISE EXCEPTION 'El superior seleccionado no existe o está suspendido.' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_prefix := CASE p_role WHEN 'banca' THEN 'BN' WHEN 'listero' THEN 'LS' ELSE 'AG' END;
  v_code := v_prefix || '-' || UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo)
  VALUES (
    v_code,
    v_name,
    p_role,
    v_parent.id,
    v_user,
    v_hash,
    GREATEST(0, LEAST(100, COALESCE(p_commission_pct, 0))),
    GREATEST(1, COALESCE(p_max_bet_limit, 5000)),
    TRUE
  )
  RETURNING * INTO v_new;

  IF p_role = 'banca' THEN
    INSERT INTO public.bancas (usuario_id, superbanca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
  ELSIF p_role = 'listero' THEN
    INSERT INTO public.listeros (usuario_id, banca_id, nombre, comision_pct, limite_riesgo)
    VALUES (v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
  ELSIF p_role = 'agencia' THEN
    v_banca_id := v_parent.padre_id;
    INSERT INTO public.agencias (usuario_id, listero_id, banca_id, nombre, comision_pct, tope_jugada)
    VALUES (v_new.id, v_parent.id, v_banca_id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada);
    INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
    VALUES (v_new.id, UPPER(v_new.nombre), 'Taquilla Oficial de Animalitos')
    ON CONFLICT (nodo_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_new));
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_update_node(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_hash TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Sin permisos administrativos de modificación.' USING ERRCODE = 'P0001';
  END IF;
  IF p_id = v_me.id THEN
    RAISE EXCEPTION 'No puedes modificar tu propia cuenta desde aquí.' USING ERRCODE = 'P0001';
  END IF;
  IF p_active IS NOT NULL AND NOT public.mhplay_has_permission(v_me.rol, 'act_suspender_nodos') THEN
    RAISE EXCEPTION 'La suspensión o reactivación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_id) THEN
    RAISE EXCEPTION 'Nodo fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_id AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Cuenta no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    comision_pct = COALESCE(GREATEST(0, LEAST(100, p_commission_pct)), v_target.comision_pct),
    tope_jugada = COALESCE(GREATEST(1, p_max_bet_limit), v_target.tope_jugada),
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash
  WHERE id = p_id
  RETURNING * INTO v_updated;

  UPDATE public.bancas SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;
  UPDATE public.listeros SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;
  UPDATE public.agencias SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, tope_jugada = v_updated.tope_jugada, activo = v_updated.activo WHERE usuario_id = p_id;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_id;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_updated));
END;
$$;

-- 9. Actualizar Productos RPCs para incluir auto_premiar_api
CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', ls.id,
          'code', ls.codigo,
          'name', ls.nombre,
          'payout_multiplier', ls.multiplicador::float8,
          'animal_set', ls.conjunto_animales,
          'animals', ls.animales_json,
          'draw_times', ls.horarios_json,
          'close_minutes_before', ls.minutos_cierre,
          'min_bet', ls.apuesta_min::float8,
          'max_bet', ls.apuesta_max::float8,
          'currency', ls.moneda,
          'active', CASE WHEN ls.activo THEN 1 ELSE 0 END,
          'is_default', CASE WHEN ls.es_default THEN 1 ELSE 0 END,
          'auto_premiar_api', ls.auto_premiar_api,
          'created_at', to_char(ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_set TEXT := CASE
    WHEN p_animal_set IN ('standard_38', 'extended_77', 'custom', 'triple_1000') THEN p_animal_set
    ELSE 'standard_38'
  END;
  v_animals JSONB;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF v_set = 'triple_1000' THEN
    v_animals := '[]'::jsonb;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(2000, p_payout_multiplier)),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE, FALSE
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_created.id,
      'code', v_created.codigo,
      'name', v_created.nombre,
      'payout_multiplier', v_created.multiplicador::float8,
      'animal_set', v_created.conjunto_animales,
      'animals', v_created.animales_json,
      'draw_times', v_created.horarios_json,
      'close_minutes_before', v_created.minutos_cierre,
      'min_bet', v_created.apuesta_min::float8,
      'max_bet', v_created.apuesta_max::float8,
      'currency', v_created.moneda,
      'active', 1,
      'is_default', 0,
      'auto_premiar_api', v_created.auto_premiar_api,
      'created_at', to_char(v_created.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_update_product(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_payout_multiplier NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_min_bet NUMERIC DEFAULT NULL,
  p_max_bet NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_draw_times JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_existing public.loterias_sorteos;
  v_updated public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'No tienes permisos para editar productos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_existing FROM public.loterias_sorteos WHERE id = p_id;
  IF v_existing.id IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.loterias_sorteos
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_existing.nombre),
    multiplicador = COALESCE(GREATEST(1, p_payout_multiplier), v_existing.multiplicador),
    activo = COALESCE(p_active, v_existing.activo),
    apuesta_min = COALESCE(GREATEST(0.01, p_min_bet), v_existing.apuesta_min),
    apuesta_max = COALESCE(GREATEST(0.01, p_max_bet), v_existing.apuesta_max),
    moneda = COALESCE(NULLIF(TRIM(p_currency), ''), v_existing.moneda),
    horarios_json = COALESCE(p_draw_times, v_existing.horarios_json)
  WHERE id = p_id
  RETURNING * INTO v_updated;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_updated.id,
      'code', v_updated.codigo,
      'name', v_updated.nombre,
      'payout_multiplier', v_updated.multiplicador::float8,
      'animal_set', v_updated.conjunto_animales,
      'animals', v_updated.animales_json,
      'draw_times', v_updated.horarios_json,
      'close_minutes_before', v_updated.minutos_cierre,
      'min_bet', v_updated.apuesta_min::float8,
      'max_bet', v_updated.apuesta_max::float8,
      'currency', v_updated.moneda,
      'active', CASE WHEN v_updated.activo THEN 1 ELSE 0 END,
      'is_default', CASE WHEN v_updated.es_default THEN 1 ELSE 0 END,
      'auto_premiar_api', v_updated.auto_premiar_api,
      'created_at', to_char(v_updated.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- Sincronizar mhplay_publish_draw con sorteo_results
CREATE OR REPLACE FUNCTION public.mhplay_publish_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_draw_id BIGINT;
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_publicar_resultados') THEN
    RAISE EXCEPTION 'La carga de resultados fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_num := public.mhplay_normalize_play(p_winning_number, v_prod.conjunto_animales);

  IF v_prod.conjunto_animales = 'triple_1000' THEN
    IF v_num !~ '^\d{3}$' THEN
      RAISE EXCEPTION 'El triple ganador "%" debe tener 3 dígitos (000 a 999) para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
    v_animal := 'Triple';
  ELSE
    SELECT a ->> 'name' INTO v_animal
    FROM jsonb_array_elements(v_prod.animales_json) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    IF v_animal IS NULL THEN
      RAISE EXCEPTION 'El número "%" no existe en %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time) THEN
    RAISE EXCEPTION 'Este sorteo ya fue premiado anteriormente.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = (a.numero_animal = v_num),
    monto_premio = CASE WHEN a.numero_animal = v_num THEN a.premio_potencial ELSE 0 END
  FROM public.tickets t
  WHERE t.id = a.ticket_id
    AND t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time;

  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_count, v_total_payout
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  WHERE t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time
    AND a.es_ganador = TRUE;

  FOR v_tid IN
    SELECT DISTINCT a.ticket_id
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.producto_id = p_product_id
      AND a.fecha_sorteo = v_date
      AND a.hora_sorteo = v_time
  LOOP
    SELECT
      COALESCE(SUM(monto_premio), 0),
      COUNT(*) FILTER (WHERE evaluado = FALSE)
    INTO v_prize, v_pending
    FROM public.apuestas
    WHERE ticket_id = v_tid;

    v_status := CASE
      WHEN v_prize > 0 THEN 'premiado'
      WHEN v_pending = 0 THEN 'no_premiado'
      ELSE 'pendiente'
    END;

    UPDATE public.tickets
    SET premio_total = ROUND(v_prize, 2), estado = v_status
    WHERE id = v_tid;
  END LOOP;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2), v_me.id
  )
  RETURNING id INTO v_draw_id;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2), 'manual', v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios;

  RETURN jsonb_build_object(
    'draw', (
      SELECT jsonb_build_object(
        'id', r.id,
        'product_id', r.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', r.fecha_sorteo::text,
        'draw_time', r.hora_sorteo,
        'winning_number', r.numero_ganador,
        'winning_animal', r.animal_ganador,
        'winning_tickets_count', r.tickets_ganadores,
        'total_payout', r.total_premios::float8,
        'published_by_name', v_me.nombre,
        'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.resultados_sorteos r WHERE r.id = v_draw_id
    )
  );
END;
$$;

-- ============================================================================
-- 10. MÓDULO MÁSTER 1: Premiación Manual/Edición y Automatización por APIs
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_master_get_sorteo_results(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'results', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', sr.id,
          'product_id', sr.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'draw_date', sr.fecha_sorteo::text,
          'draw_time', sr.hora_sorteo,
          'winning_number', sr.numero_ganador,
          'winning_animal', sr.animal_ganador,
          'winning_tickets_count', sr.tickets_ganadores,
          'total_payout', sr.total_premios::float8,
          'origen', sr.origen,
          'provider_id', sr.provider_id,
          'provider_name', ap.nombre,
          'published_by_name', COALESCE(pub.nombre, 'Sistema API'),
          'editado_by_name', ed.nombre,
          'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
          'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY sr.fecha_sorteo DESC, sr.hora_sorteo DESC, sr.id DESC
      )
      FROM public.sorteo_results sr
      JOIN public.loterias_sorteos ls ON ls.id = sr.producto_id
      LEFT JOIN public.api_providers ap ON ap.id = sr.provider_id
      LEFT JOIN public.usuarios pub ON pub.id = sr.publicado_por_id
      LEFT JOIN public.usuarios ed ON ed.id = sr.editado_por_id
      WHERE (v_date IS NULL OR sr.fecha_sorteo = v_date)
        AND (COALESCE(p_product_id, 0) = 0 OR sr.producto_id = p_product_id)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_publish_or_edit_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT,
  p_origen TEXT DEFAULT 'manual',
  p_provider_id BIGINT DEFAULT NULL,
  p_raw_payload JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_origen TEXT := CASE WHEN p_origen = 'api' THEN 'api' ELSE 'manual' END;
  v_existing public.sorteo_results;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_result_id BIGINT;
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_num := public.mhplay_normalize_play(p_winning_number, v_prod.conjunto_animales);

  IF v_prod.conjunto_animales = 'triple_1000' THEN
    IF v_num !~ '^\d{3}$' THEN
      RAISE EXCEPTION 'El triple ganador "%" debe tener 3 dígitos (000 a 999) para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
    v_animal := 'Triple';
  ELSE
    SELECT a ->> 'name' INTO v_animal
    FROM jsonb_array_elements(v_prod.animales_json) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    IF v_animal IS NULL THEN
      RAISE EXCEPTION 'El número "%" no existe en %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  END IF;

  SELECT * INTO v_existing
  FROM public.sorteo_results
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  IF v_existing.id IS NOT NULL AND v_existing.numero_ganador <> v_num THEN
    IF EXISTS (
      SELECT 1
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE a.producto_id = p_product_id
        AND a.fecha_sorteo = v_date
        AND a.hora_sorteo = v_time
        AND t.estado = 'pagado'
    ) THEN
      RAISE EXCEPTION 'No es posible editar este resultado porque ya existen tickets pagados en taquilla para este sorteo.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  -- Evaluación / re-evaluación atómica en cascada sobre todas las apuestas del sorteo en toda la red
  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = (a.numero_animal = v_num),
    monto_premio = CASE WHEN a.numero_animal = v_num THEN a.premio_potencial ELSE 0 END
  FROM public.tickets t
  WHERE t.id = a.ticket_id
    AND t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time;

  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_count, v_total_payout
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  WHERE t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time
    AND a.es_ganador = TRUE;

  FOR v_tid IN
    SELECT DISTINCT a.ticket_id
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.producto_id = p_product_id
      AND a.fecha_sorteo = v_date
      AND a.hora_sorteo = v_time
  LOOP
    SELECT
      COALESCE(SUM(monto_premio), 0),
      COUNT(*) FILTER (WHERE evaluado = FALSE)
    INTO v_prize, v_pending
    FROM public.apuestas
    WHERE ticket_id = v_tid;

    v_status := CASE
      WHEN v_prize > 0 THEN 'premiado'
      WHEN v_pending = 0 THEN 'no_premiado'
      ELSE 'pendiente'
    END;

    UPDATE public.tickets
    SET premio_total = ROUND(v_prize, 2), estado = v_status
    WHERE id = v_tid;
  END LOOP;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2), v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, provider_id, raw_payload,
    publicado_por_id, editado_por_id, editado_at
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2),
    v_origen, p_provider_id, p_raw_payload,
    v_me.id, CASE WHEN v_existing.id IS NOT NULL THEN v_me.id ELSE NULL END,
    CASE WHEN v_existing.id IS NOT NULL THEN NOW() ELSE NULL END
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios,
    origen = EXCLUDED.origen,
    provider_id = COALESCE(EXCLUDED.provider_id, public.sorteo_results.provider_id),
    raw_payload = COALESCE(EXCLUDED.raw_payload, public.sorteo_results.raw_payload),
    editado_por_id = v_me.id,
    editado_at = NOW()
  RETURNING id INTO v_result_id;

  RETURN jsonb_build_object(
    'edited', (v_existing.id IS NOT NULL),
    'result', (
      SELECT jsonb_build_object(
        'id', sr.id,
        'product_id', sr.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', sr.fecha_sorteo::text,
        'draw_time', sr.hora_sorteo,
        'winning_number', sr.numero_ganador,
        'winning_animal', sr.animal_ganador,
        'winning_tickets_count', sr.tickets_ganadores,
        'total_payout', sr.total_premios::float8,
        'origen', sr.origen,
        'provider_id', sr.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = sr.provider_id),
        'published_by_name', v_me.nombre,
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = sr.editado_por_id),
        'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.sorteo_results sr WHERE sr.id = v_result_id
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_toggle_product_auto_api(
  p_product_id BIGINT,
  p_enabled BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_updated public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.loterias_sorteos
  SET auto_premiar_api = COALESCE(p_enabled, FALSE)
  WHERE id = p_product_id
  RETURNING * INTO v_updated;

  IF v_updated.id IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'product_id', v_updated.id,
    'auto_premiar_api', v_updated.auto_premiar_api
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_get_api_providers()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'providers', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', ap.id,
          'nombre', ap.nombre,
          'tipo', ap.tipo,
          'endpoint_url', ap.endpoint_url,
          'api_token', COALESCE(ap.api_token, ''),
          'intervalo_minutos', ap.intervalo_minutos,
          'mapeo_productos_json', ap.mapeo_productos_json,
          'activo', ap.activo,
          'ultimo_sync_at', CASE WHEN ap.ultimo_sync_at IS NOT NULL THEN to_char(ap.ultimo_sync_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
          'ultimo_estado', ap.ultimo_estado,
          'ultimo_detalle', ap.ultimo_detalle,
          'created_at', to_char(ap.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY ap.id ASC
      )
      FROM public.api_providers ap
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_upsert_api_provider(
  p_id BIGINT DEFAULT NULL,
  p_nombre TEXT DEFAULT '',
  p_tipo TEXT DEFAULT 'custom_json',
  p_endpoint_url TEXT DEFAULT '',
  p_api_token TEXT DEFAULT NULL,
  p_intervalo_minutos INTEGER DEFAULT 5,
  p_mapeo_productos_json JSONB DEFAULT '{}'::jsonb,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_nombre TEXT := LEFT(TRIM(COALESCE(p_nombre, '')), 80);
  v_tipo TEXT := CASE WHEN p_tipo IN ('tuazar', 'loteriadehoy', 'custom_json', 'scraping') THEN p_tipo ELSE 'custom_json' END;
  v_url TEXT := TRIM(COALESCE(p_endpoint_url, ''));
  v_interval INTEGER := GREATEST(1, LEAST(1440, COALESCE(p_intervalo_minutos, 5)));
  v_row public.api_providers;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_nombre) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el proveedor de API.' USING ERRCODE = 'P0001';
  END IF;
  IF v_url !~* '^https?://' THEN
    RAISE EXCEPTION 'La URL del Endpoint debe comenzar con http:// o https://.' USING ERRCODE = 'P0001';
  END IF;

  IF p_id IS NOT NULL AND p_id > 0 THEN
    UPDATE public.api_providers
    SET
      nombre = v_nombre,
      tipo = v_tipo,
      endpoint_url = v_url,
      api_token = CASE WHEN p_api_token IS NULL THEN api_token ELSE NULLIF(TRIM(p_api_token), '') END,
      intervalo_minutos = v_interval,
      mapeo_productos_json = COALESCE(p_mapeo_productos_json, '{}'::jsonb),
      activo = COALESCE(p_activo, TRUE),
      updated_at = NOW()
    WHERE id = p_id
    RETURNING * INTO v_row;

    IF v_row.id IS NULL THEN
      RAISE EXCEPTION 'Proveedor API no encontrado.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    INSERT INTO public.api_providers (
      nombre, tipo, endpoint_url, api_token, intervalo_minutos,
      mapeo_productos_json, activo, creado_por_id
    )
    VALUES (
      v_nombre, v_tipo, v_url, NULLIF(TRIM(COALESCE(p_api_token, '')), ''), v_interval,
      COALESCE(p_mapeo_productos_json, '{}'::jsonb), COALESCE(p_activo, TRUE), v_me.id
    )
    RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object(
    'provider', jsonb_build_object(
      'id', v_row.id,
      'nombre', v_row.nombre,
      'tipo', v_row.tipo,
      'endpoint_url', v_row.endpoint_url,
      'api_token', COALESCE(v_row.api_token, ''),
      'intervalo_minutos', v_row.intervalo_minutos,
      'mapeo_productos_json', v_row.mapeo_productos_json,
      'activo', v_row.activo,
      'ultimo_sync_at', CASE WHEN v_row.ultimo_sync_at IS NOT NULL THEN to_char(v_row.ultimo_sync_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
      'ultimo_estado', v_row.ultimo_estado,
      'ultimo_detalle', v_row.ultimo_detalle,
      'created_at', to_char(v_row.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_delete_api_provider(p_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  DELETE FROM public.api_providers WHERE id = p_id;
  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_record_api_sync(
  p_provider_id BIGINT,
  p_estado TEXT,
  p_detalle TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.api_providers
  SET
    ultimo_sync_at = NOW(),
    ultimo_estado = LEFT(TRIM(COALESCE(p_estado, 'ok')), 40),
    ultimo_detalle = LEFT(TRIM(COALESCE(p_detalle, '')), 400),
    updated_at = NOW()
  WHERE id = p_provider_id;

  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

-- ============================================================================
-- 11. MÓDULO MÁSTER 2: Creación y Gestión de Superbancas
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_master_get_superbancas()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'superbancas', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', COALESCE(sb.id, u.id),
          'usuario_id', u.id,
          'code', COALESCE(sb.codigo, u.codigo),
          'name', COALESCE(sb.nombre, u.nombre),
          'username', u.usuario,
          'credit_limit', COALESCE(sb.limite_credito_global, u.tope_jugada)::float8,
          'currency', COALESCE(sb.moneda_defecto, 'Bs.'),
          'active', u.activo,
          'bancas_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'banca' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'listeros_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'listero' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'agencias_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'created_at', to_char(u.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
      WHERE u.rol = 'superbanca'
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_create_superbanca(
  p_name TEXT,
  p_code TEXT,
  p_username TEXT,
  p_password TEXT,
  p_credit_limit NUMERIC DEFAULT 50000,
  p_currency TEXT DEFAULT 'Bs.',
  p_active BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9_-]', '', 'g'), 20);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_curr TEXT := LEFT(COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), 10);
  v_limit NUMERIC := ROUND(GREATEST(1, COALESCE(p_credit_limit, 50000)), 2);
  v_active BOOLEAN := COALESCE(p_active, TRUE);
  v_hash TEXT;
  v_new public.usuarios;
  v_sb public.superbancas;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para la Superbanca.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código único válido (ej. SB-02).' USING ERRCODE = 'P0001';
  END IF;
  IF v_user !~ '^[a-z0-9._-]{3,40}$' THEN
    RAISE EXCEPTION 'El usuario administrador debe tener entre 3 y 40 caracteres alfanuméricos.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE codigo = v_code) OR EXISTS (SELECT 1 FROM public.superbancas WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe una entidad con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo
  )
  VALUES (
    v_code, v_name, 'superbanca', NULL, v_user, v_hash, 0, v_limit, v_active
  )
  RETURNING * INTO v_new;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id
  )
  VALUES (
    v_new.id, v_code, v_name, v_limit, v_curr, v_active, v_me.id
  )
  RETURNING * INTO v_sb;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_new.id, UPPER(v_name), 'Superbanca · Red de Loterías')
  ON CONFLICT (nodo_id) DO NOTHING;

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_new.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_new.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_new.activo,
      'bancas_count', 0,
      'listeros_count', 0,
      'agencias_count', 0,
      'created_at', to_char(v_new.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_update_superbanca(
  p_usuario_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_credit_limit NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_sb public.superbancas;
  v_hash TEXT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_usuario_id AND rol = 'superbanca';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    tope_jugada = COALESCE(GREATEST(1, ROUND(p_credit_limit, 2)), v_target.tope_jugada),
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash
  WHERE id = p_usuario_id
  RETURNING * INTO v_updated;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id
  )
  VALUES (
    v_updated.id, v_updated.codigo, v_updated.nombre, v_updated.tope_jugada,
    COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), 'Bs.'), v_updated.activo, v_me.id
  )
  ON CONFLICT (usuario_id) DO UPDATE SET
    nombre = v_updated.nombre,
    limite_credito_global = v_updated.tope_jugada,
    moneda_defecto = COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), public.superbancas.moneda_defecto),
    activo = v_updated.activo,
    updated_at = NOW()
  RETURNING * INTO v_sb;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_usuario_id;
  END IF;

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_updated.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_updated.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_updated.activo,
      'bancas_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'banca' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'listeros_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'listero' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'agencias_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'created_at', to_char(v_updated.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- ============================================================================
-- 12. MÓDULO MÁSTER 3: Superbanca Maestra (Monitoreo Exclusivo de Ventas)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_master_get_maestras()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'maestras', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'usuario_id', u.id,
          'code', u.codigo,
          'name', u.nombre,
          'username', u.usuario,
          'active', u.activo,
          'acceso_todas', EXISTS (
            SELECT 1 FROM public.superbanca_maestra_access sma
            WHERE sma.maestra_user_id = u.id AND sma.acceso_todas = TRUE
          ),
          'superbancas', COALESCE((
            SELECT jsonb_agg(
              jsonb_build_object(
                'id', sb.id,
                'code', sb.codigo,
                'name', sb.nombre
              )
              ORDER BY sb.id ASC
            )
            FROM public.superbanca_maestra_access sma
            JOIN public.usuarios sb ON sb.id = sma.superbanca_id AND sb.rol = 'superbanca'
            WHERE sma.maestra_user_id = u.id AND sma.acceso_todas = FALSE
          ), '[]'::jsonb),
          'created_at', to_char(u.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      WHERE u.rol = 'ROLE_SUPERBANCA_MAESTRA'
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_create_maestra(
  p_name TEXT,
  p_username TEXT,
  p_password TEXT,
  p_acceso_todas BOOLEAN DEFAULT TRUE,
  p_superbanca_ids BIGINT[] DEFAULT ARRAY[]::BIGINT[],
  p_active BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_code TEXT;
  v_hash TEXT;
  v_new public.usuarios;
  v_sb_id BIGINT;
  v_all BOOLEAN := COALESCE(p_acceso_todas, FALSE);
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para la Superbanca Maestra.' USING ERRCODE = 'P0001';
  END IF;
  IF v_user !~ '^[a-z0-9._-]{3,40}$' THEN
    RAISE EXCEPTION 'El usuario debe tener entre 3 y 40 caracteres alfanuméricos.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;
  IF NOT v_all AND (p_superbanca_ids IS NULL OR array_length(p_superbanca_ids, 1) IS NULL) THEN
    RAISE EXCEPTION 'Selecciona al menos una Superbanca o marca acceso a todas.' USING ERRCODE = 'P0001';
  END IF;

  v_code := 'SBM-' || UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo
  )
  VALUES (
    v_code, v_name, 'ROLE_SUPERBANCA_MAESTRA', NULL, v_user, v_hash, 0, 1, COALESCE(p_active, TRUE)
  )
  RETURNING * INTO v_new;

  IF v_all THEN
    INSERT INTO public.superbanca_maestra_access (maestra_user_id, superbanca_id, acceso_todas, creado_por_id)
    VALUES (v_new.id, NULL, TRUE, v_me.id);
  ELSE
    FOREACH v_sb_id IN ARRAY p_superbanca_ids LOOP
      IF EXISTS (SELECT 1 FROM public.usuarios WHERE id = v_sb_id AND rol = 'superbanca') THEN
        INSERT INTO public.superbanca_maestra_access (maestra_user_id, superbanca_id, acceso_todas, creado_por_id)
        VALUES (v_new.id, v_sb_id, FALSE, v_me.id)
        ON CONFLICT DO NOTHING;
      END IF;
    END LOOP;
  END IF;

  RETURN jsonb_build_object('usuario_id', v_new.id, 'code', v_new.codigo);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_update_maestra(
  p_usuario_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL,
  p_acceso_todas BOOLEAN DEFAULT NULL,
  p_superbanca_ids BIGINT[] DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_hash TEXT;
  v_sb_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_usuario_id AND rol = 'ROLE_SUPERBANCA_MAESTRA';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Cuenta Superbanca Maestra no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash
  WHERE id = p_usuario_id
  RETURNING * INTO v_updated;

  IF p_acceso_todas IS NOT NULL THEN
    DELETE FROM public.superbanca_maestra_access WHERE maestra_user_id = p_usuario_id;
    IF p_acceso_todas = TRUE THEN
      INSERT INTO public.superbanca_maestra_access (maestra_user_id, superbanca_id, acceso_todas, creado_por_id)
      VALUES (p_usuario_id, NULL, TRUE, v_me.id);
    ELSE
      IF p_superbanca_ids IS NULL OR array_length(p_superbanca_ids, 1) IS NULL THEN
        RAISE EXCEPTION 'Selecciona al menos una Superbanca o marca acceso a todas.' USING ERRCODE = 'P0001';
      END IF;
      FOREACH v_sb_id IN ARRAY p_superbanca_ids LOOP
        IF EXISTS (SELECT 1 FROM public.usuarios WHERE id = v_sb_id AND rol = 'superbanca') THEN
          INSERT INTO public.superbanca_maestra_access (maestra_user_id, superbanca_id, acceso_todas, creado_por_id)
          VALUES (p_usuario_id, v_sb_id, FALSE, v_me.id)
          ON CONFLICT DO NOTHING;
        END IF;
      END LOOP;
    END IF;
  END IF;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_usuario_id;
  END IF;

  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

-- Reporte Consolidado Exclusivo de Ventas para ROLE_SUPERBANCA_MAESTRA
CREATE OR REPLACE FUNCTION public.mhplay_maestra_sales_report(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_superbanca_id BIGINT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_acceso_todas BOOLEAN := FALSE;
  v_assigned JSONB;
  v_summary JSONB;
  v_by_superbanca JSONB;
  v_by_banca JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_SUPERBANCA_MAESTRA', 'ROLE_MASTER_ADMIN') THEN
    RAISE EXCEPTION 'Acceso exclusivo para Superbanca Maestra o Máster Global.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    v_acceso_todas := TRUE;
  ELSE
    SELECT EXISTS (
      SELECT 1 FROM public.superbanca_maestra_access
      WHERE maestra_user_id = v_me.id AND acceso_todas = TRUE
    ) INTO v_acceso_todas;
  END IF;

  WITH allowed_sbs AS (
    SELECT u.id, u.codigo, u.nombre, COALESCE(sb.moneda_defecto, 'Bs.') AS moneda, u.activo
    FROM public.usuarios u
    LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', a.id,
      'code', a.codigo,
      'name', a.nombre,
      'currency', a.moneda,
      'active', a.activo
    ) ORDER BY a.id ASC
  ), '[]'::jsonb)
  INTO v_assigned
  FROM allowed_sbs a;

  WITH allowed_sbs AS (
    SELECT u.id, u.codigo, u.nombre, COALESCE(sb.moneda_defecto, 'Bs.') AS moneda
    FROM public.usuarios u
    LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  ),
  scoped_tickets AS (
    SELECT
      t.*,
      ag.comision_pct AS agency_commission,
      sb.id AS superbanca_id
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    JOIN allowed_sbs sb ON public.mhplay_in_subtree(sb.id, t.agencia_id)
    WHERE t.estado <> 'anulado'
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*),
    'gross_sales', ROUND(COALESCE(SUM(monto_total), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0), 0)
      - COALESCE(SUM(premio_total), 0),
      2
    )::float8,
    'avg_ticket', CASE WHEN COUNT(*) > 0 THEN ROUND(COALESCE(SUM(monto_total), 0) / COUNT(*), 2)::float8 ELSE 0 END
  )
  INTO v_summary
  FROM scoped_tickets;

  WITH allowed_sbs AS (
    SELECT u.id, u.codigo, u.nombre, COALESCE(sb.moneda_defecto, 'Bs.') AS moneda
    FROM public.usuarios u
    LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'superbanca_id', sb.id,
      'code', sb.codigo,
      'name', sb.nombre,
      'currency', sb.moneda,
      'bancas_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'banca' AND public.mhplay_in_subtree(sb.id, c.id)),
      'tickets_sold', st.tickets_sold,
      'gross_sales', st.gross_sales::float8,
      'commission_amount', st.commission_amount::float8,
      'prizes_generated', st.prizes_generated::float8,
      'net_profit', ROUND(st.gross_sales - st.commission_amount - st.prizes_generated, 2)::float8,
      'avg_ticket', CASE WHEN st.tickets_sold > 0 THEN ROUND(st.gross_sales / st.tickets_sold, 2)::float8 ELSE 0 END
    ) ORDER BY st.gross_sales DESC, sb.id ASC
  ), '[]'::jsonb)
  INTO v_by_superbanca
  FROM allowed_sbs sb
  CROSS JOIN LATERAL (
    SELECT
      COUNT(t.id) AS tickets_sold,
      ROUND(COALESCE(SUM(t.monto_total), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.monto_total * ag.comision_pct / 100.0), 0), 2) AS commission_amount,
      ROUND(COALESCE(SUM(t.premio_total), 0), 2) AS prizes_generated
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE t.estado <> 'anulado'
      AND public.mhplay_in_subtree(sb.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) st;

  WITH allowed_sbs AS (
    SELECT u.id, u.nombre
    FROM public.usuarios u
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'banca_id', bn.id,
      'code', bn.codigo,
      'name', bn.nombre,
      'superbanca_id', sb.id,
      'superbanca_name', sb.nombre,
      'tickets_sold', st.tickets_sold,
      'gross_sales', st.gross_sales::float8,
      'commission_amount', st.commission_amount::float8,
      'prizes_generated', st.prizes_generated::float8,
      'net_profit', ROUND(st.gross_sales - st.commission_amount - st.prizes_generated, 2)::float8,
      'avg_ticket', CASE WHEN st.tickets_sold > 0 THEN ROUND(st.gross_sales / st.tickets_sold, 2)::float8 ELSE 0 END
    ) ORDER BY st.gross_sales DESC, bn.id ASC
  ), '[]'::jsonb)
  INTO v_by_banca
  FROM public.usuarios bn
  JOIN allowed_sbs sb ON bn.padre_id = sb.id
  CROSS JOIN LATERAL (
    SELECT
      COUNT(t.id) AS tickets_sold,
      ROUND(COALESCE(SUM(t.monto_total), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.monto_total * ag.comision_pct / 100.0), 0), 2) AS commission_amount,
      ROUND(COALESCE(SUM(t.premio_total), 0), 2) AS prizes_generated
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE t.estado <> 'anulado'
      AND public.mhplay_in_subtree(bn.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) st
  WHERE bn.rol = 'banca';

  WITH allowed_sbs AS (
    SELECT u.id
    FROM public.usuarios u
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_profit', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    ) ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND EXISTS (SELECT 1 FROM allowed_sbs sb WHERE public.mhplay_in_subtree(sb.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'acceso_todas', v_acceso_todas,
    'assigned_superbancas', v_assigned,
    'summary', v_summary,
    'by_superbanca', v_by_superbanca,
    'by_banca', v_by_banca,
    'by_product', v_by_product
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_summary JSONB;
  v_by_node JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN public.mhplay_maestra_sales_report(p_from, p_to, 0);
  END IF;

  WITH scoped_tickets AS (
    SELECT t.*, ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*) FILTER (WHERE estado <> 'anulado'),
    'tickets_pending', COUNT(*) FILTER (WHERE estado = 'pendiente'),
    'tickets_won', COUNT(*) FILTER (WHERE estado IN ('premiado', 'pagado')),
    'tickets_paid', COUNT(*) FILTER (WHERE estado = 'pagado'),
    'tickets_voided', COUNT(*) FILTER (WHERE estado = 'anulado'),
    'gross_sales', ROUND(COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_paid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'pagado'), 0), 2)::float8,
    'prizes_unpaid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'premiado'), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0),
      2
    )::float8
  ) INTO v_summary FROM scoped_tickets;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'node_id', u.id,
      'code', u.codigo,
      'name', u.nombre,
      'role', u.rol,
      'commission_pct', u.comision_pct::float8,
      'tickets_sold', stats.tickets_sold,
      'tickets_pending', stats.tickets_pending,
      'tickets_won', stats.tickets_won,
      'tickets_paid', stats.tickets_paid,
      'tickets_voided', stats.tickets_voided,
      'gross_sales', stats.gross_sales::float8,
      'commission_amount', ROUND(stats.gross_sales * u.comision_pct / 100.0, 2)::float8,
      'prizes_generated', stats.prizes_generated::float8,
      'prizes_paid', stats.prizes_paid::float8,
      'prizes_unpaid', stats.prizes_unpaid::float8,
      'net_balance', ROUND(stats.gross_sales - (stats.gross_sales * u.comision_pct / 100.0) - stats.prizes_generated, 2)::float8
    )
    ORDER BY u.id ASC
  ), '[]'::jsonb)
  INTO v_by_node
  FROM public.usuarios u
  CROSS JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE t.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE t.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE t.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE t.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE t.estado = 'anulado') AS tickets_voided,
      ROUND(COALESCE(SUM(t.monto_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'pagado'), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'premiado'), 0), 2) AS prizes_unpaid
    FROM public.tickets t
    WHERE public.mhplay_in_subtree(u.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) stats
  WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
    AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id));

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_balance', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    )
    ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 009_mhplay_fiscal_data.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 009: Datos Fiscales Opcionales en Toda la Jerarquía
-- Columnas opcionales (NULL allowed): razon_social, rif, direccion_fiscal, telefono_contacto
-- Aplicable a Superbancas, Bancas, Listeros y Agencias/Taquillas
-- ============================================================================

-- 1. Agregar columnas fiscales opcionales en public.usuarios y tablas de entidades
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS razon_social TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS rif TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS direccion_fiscal TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS telefono_contacto TEXT DEFAULT NULL;

ALTER TABLE public.superbancas
  ADD COLUMN IF NOT EXISTS razon_social TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS rif TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS direccion_fiscal TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS telefono_contacto TEXT DEFAULT NULL;

ALTER TABLE public.bancas
  ADD COLUMN IF NOT EXISTS razon_social TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS rif TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS direccion_fiscal TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS telefono_contacto TEXT DEFAULT NULL;

ALTER TABLE public.listeros
  ADD COLUMN IF NOT EXISTS razon_social TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS rif TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS direccion_fiscal TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS telefono_contacto TEXT DEFAULT NULL;

ALTER TABLE public.agencias
  ADD COLUMN IF NOT EXISTS razon_social TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS rif TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS direccion_fiscal TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS telefono_contacto TEXT DEFAULT NULL;

-- 2. Actualizar mhplay_format_node para incluir datos fiscales opcionales
CREATE OR REPLACE FUNCTION public.mhplay_format_node(p_u public.usuarios)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_u.id,
    'code', p_u.codigo,
    'name', p_u.nombre,
    'role', p_u.rol,
    'parent_id', p_u.padre_id,
    'parent_name', (SELECT p.nombre FROM public.usuarios p WHERE p.id = p_u.padre_id),
    'username', p_u.usuario,
    'commission_pct', p_u.comision_pct::float8,
    'max_bet_limit', p_u.tope_jugada::float8,
    'active', CASE WHEN p_u.activo THEN 1 ELSE 0 END,
    'device_id', p_u.device_id,
    'locked_at', to_char(p_u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
    'razon_social', p_u.razon_social,
    'rif', p_u.rif,
    'direccion_fiscal', p_u.direccion_fiscal,
    'telefono_contacto', p_u.telefono_contacto,
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

-- 3. Actualizar mhplay_format_ticket para exponer datos fiscales opcionales de la agencia emisora
CREATE OR REPLACE FUNCTION public.mhplay_format_ticket(p_ticket_id BIGINT)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', t.id,
    'serial', t.serial,
    'verification_code', t.codigo_verificacion,
    'agency_id', t.agencia_id,
    'agency_name', ag.nombre,
    'agency_code', ag.codigo,
    'agency_razon_social', ag.razon_social,
    'agency_rif', ag.rif,
    'agency_direccion_fiscal', ag.direccion_fiscal,
    'agency_telefono_contacto', ag.telefono_contacto,
    'listero_id', t.listero_id,
    'banca_id', t.banca_id,
    'sold_by_user_id', t.vendido_por_id,
    'sold_by_name', seller.nombre,
    'currency', t.moneda,
    'total_amount', t.monto_total::float8,
    'total_prize', t.premio_total::float8,
    'status', t.estado,
    'paid_at', CASE WHEN t.pagado_at IS NULL THEN NULL ELSE to_char(t.pagado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'paid_by_name', payer.nombre,
    'voided_at', CASE WHEN t.anulado_at IS NULL THEN NULL ELSE to_char(t.anulado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'void_reason', t.motivo_anulacion,
    'created_at', to_char(t.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS'),
    'items', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', a.id,
          'ticket_id', a.ticket_id,
          'product_id', a.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'draw_date', a.fecha_sorteo::text,
          'draw_time', a.hora_sorteo,
          'animal_number', a.numero_animal,
          'animal_name', a.nombre_animal,
          'amount', a.monto::float8,
          'payout_multiplier', a.multiplicador::float8,
          'potential_prize', a.premio_potencial::float8,
          'is_winner', CASE WHEN a.es_ganador THEN 1 ELSE 0 END,
          'prize_amount', a.monto_premio::float8,
          'evaluated', CASE WHEN a.evaluado THEN 1 ELSE 0 END
        )
        ORDER BY a.id ASC
      )
      FROM public.apuestas a
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      WHERE a.ticket_id = t.id
    ), '[]'::jsonb)
  )
  FROM public.tickets t
  JOIN public.usuarios ag ON ag.id = t.agencia_id
  JOIN public.usuarios seller ON seller.id = t.vendido_por_id
  LEFT JOIN public.usuarios payer ON payer.id = t.pagado_por_id
  WHERE t.id = p_ticket_id;
$$;

-- 4. Actualizar mhplay_create_node con parámetros fiscales opcionales (Non-Blocking)
DROP FUNCTION IF EXISTS public.mhplay_create_node(TEXT, TEXT, BIGINT, TEXT, TEXT, NUMERIC, NUMERIC);

CREATE OR REPLACE FUNCTION public.mhplay_create_node(
  p_name TEXT,
  p_role TEXT,
  p_parent_id BIGINT,
  p_username TEXT,
  p_password TEXT,
  p_commission_pct NUMERIC DEFAULT 10,
  p_max_bet_limit NUMERIC DEFAULT 5000,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_parent public.usuarios;
  v_banca_id BIGINT;
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_razon TEXT := NULLIF(LEFT(TRIM(COALESCE(p_razon_social, '')), 120), '');
  v_rif TEXT := NULLIF(LEFT(UPPER(TRIM(COALESCE(p_rif, ''))), 40), '');
  v_dir TEXT := NULLIF(LEFT(TRIM(COALESCE(p_direccion_fiscal, '')), 240), '');
  v_tel TEXT := NULLIF(LEFT(TRIM(COALESCE(p_telefono_contacto, '')), 40), '');
  v_prefix TEXT;
  v_code TEXT;
  v_hash TEXT;
  v_new public.usuarios;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Este rol no tiene permisos para crear cuentas en la red.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_crear_nodos') THEN
    RAISE EXCEPTION 'La creación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_role NOT IN ('banca', 'listero', 'agencia') THEN
    RAISE EXCEPTION 'Rol inválido.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'banca' AND p_role = 'banca' THEN
    RAISE EXCEPTION 'No tienes permisos para crear Bancas.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'listero' AND p_role <> 'agencia' THEN
    RAISE EXCEPTION 'Un Listero solo puede crear Agencias / Taquillas.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre comercial válido.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_parent_id) THEN
    RAISE EXCEPTION 'No puedes asignar cuentas fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_parent
  FROM public.usuarios
  WHERE id = p_parent_id AND activo = TRUE AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_parent.id IS NULL THEN
    RAISE EXCEPTION 'El superior seleccionado no existe o está suspendido.' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_prefix := CASE p_role WHEN 'banca' THEN 'BN' WHEN 'listero' THEN 'LS' ELSE 'AG' END;
  v_code := v_prefix || '-' || UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_code,
    v_name,
    p_role,
    v_parent.id,
    v_user,
    v_hash,
    GREATEST(0, LEAST(100, COALESCE(p_commission_pct, 0))),
    GREATEST(1, COALESCE(p_max_bet_limit, 5000)),
    TRUE,
    v_razon,
    v_rif,
    v_dir,
    v_tel
  )
  RETURNING * INTO v_new;

  IF p_role = 'banca' THEN
    INSERT INTO public.bancas (
      usuario_id, superbanca_id, nombre, comision_pct, limite_riesgo,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_razon, v_rif, v_dir, v_tel
    );
  ELSIF p_role = 'listero' THEN
    INSERT INTO public.listeros (
      usuario_id, banca_id, nombre, comision_pct, limite_riesgo,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_razon, v_rif, v_dir, v_tel
    );
  ELSIF p_role = 'agencia' THEN
    v_banca_id := v_parent.padre_id;
    INSERT INTO public.agencias (
      usuario_id, listero_id, banca_id, nombre, comision_pct, tope_jugada,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_banca_id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_razon, v_rif, v_dir, v_tel
    );
    INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
    VALUES (v_new.id, UPPER(v_new.nombre), 'Taquilla Oficial de Animalitos')
    ON CONFLICT (nodo_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_new));
END;
$$;

-- 5. Actualizar mhplay_update_node para editar datos fiscales opcionales (permite limpiar con '')
DROP FUNCTION IF EXISTS public.mhplay_update_node(BIGINT, TEXT, NUMERIC, NUMERIC, BOOLEAN, TEXT);

CREATE OR REPLACE FUNCTION public.mhplay_update_node(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_hash TEXT;
  v_razon TEXT;
  v_rif TEXT;
  v_dir TEXT;
  v_tel TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Sin permisos administrativos de modificación.' USING ERRCODE = 'P0001';
  END IF;
  IF p_id = v_me.id THEN
    RAISE EXCEPTION 'No puedes modificar tu propia cuenta desde aquí.' USING ERRCODE = 'P0001';
  END IF;
  IF p_active IS NOT NULL AND NOT public.mhplay_has_permission(v_me.rol, 'act_suspender_nodos') THEN
    RAISE EXCEPTION 'La suspensión o reactivación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_id) THEN
    RAISE EXCEPTION 'Nodo fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_id AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Cuenta no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  v_razon := CASE WHEN p_razon_social IS NULL THEN v_target.razon_social ELSE NULLIF(LEFT(TRIM(p_razon_social), 120), '') END;
  v_rif   := CASE WHEN p_rif IS NULL THEN v_target.rif ELSE NULLIF(LEFT(UPPER(TRIM(p_rif)), 40), '') END;
  v_dir   := CASE WHEN p_direccion_fiscal IS NULL THEN v_target.direccion_fiscal ELSE NULLIF(LEFT(TRIM(p_direccion_fiscal), 240), '') END;
  v_tel   := CASE WHEN p_telefono_contacto IS NULL THEN v_target.telefono_contacto ELSE NULLIF(LEFT(TRIM(p_telefono_contacto), 40), '') END;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    comision_pct = COALESCE(GREATEST(0, LEAST(100, p_commission_pct)), v_target.comision_pct),
    tope_jugada = COALESCE(GREATEST(1, p_max_bet_limit), v_target.tope_jugada),
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash,
    razon_social = v_razon,
    rif = v_rif,
    direccion_fiscal = v_dir,
    telefono_contacto = v_tel
  WHERE id = p_id
  RETURNING * INTO v_updated;

  UPDATE public.superbancas
  SET nombre = v_updated.nombre, activo = v_updated.activo,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.bancas
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.listeros
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.agencias
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, tope_jugada = v_updated.tope_jugada, activo = v_updated.activo,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_id;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_updated));
END;
$$;

-- 6. Actualizar Módulo Máster Superbancas (get / create / update) con Datos Fiscales Opcionales
CREATE OR REPLACE FUNCTION public.mhplay_master_get_superbancas()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'superbancas', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', COALESCE(sb.id, u.id),
          'usuario_id', u.id,
          'code', COALESCE(sb.codigo, u.codigo),
          'name', COALESCE(sb.nombre, u.nombre),
          'username', u.usuario,
          'credit_limit', COALESCE(sb.limite_credito_global, u.tope_jugada)::float8,
          'currency', COALESCE(sb.moneda_defecto, 'Bs.'),
          'active', u.activo,
          'razon_social', COALESCE(u.razon_social, sb.razon_social),
          'rif', COALESCE(u.rif, sb.rif),
          'direccion_fiscal', COALESCE(u.direccion_fiscal, sb.direccion_fiscal),
          'telefono_contacto', COALESCE(u.telefono_contacto, sb.telefono_contacto),
          'bancas_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'banca' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'listeros_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'listero' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'agencias_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'created_at', to_char(u.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
      WHERE u.rol = 'superbanca'
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_master_create_superbanca(TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT, BOOLEAN);

CREATE OR REPLACE FUNCTION public.mhplay_master_create_superbanca(
  p_name TEXT,
  p_code TEXT,
  p_username TEXT,
  p_password TEXT,
  p_credit_limit NUMERIC DEFAULT 50000,
  p_currency TEXT DEFAULT 'Bs.',
  p_active BOOLEAN DEFAULT TRUE,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9_-]', '', 'g'), 20);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_curr TEXT := LEFT(COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), 10);
  v_limit NUMERIC := ROUND(GREATEST(1, COALESCE(p_credit_limit, 50000)), 2);
  v_active BOOLEAN := COALESCE(p_active, TRUE);
  v_razon TEXT := NULLIF(LEFT(TRIM(COALESCE(p_razon_social, '')), 120), '');
  v_rif TEXT := NULLIF(LEFT(UPPER(TRIM(COALESCE(p_rif, ''))), 40), '');
  v_dir TEXT := NULLIF(LEFT(TRIM(COALESCE(p_direccion_fiscal, '')), 240), '');
  v_tel TEXT := NULLIF(LEFT(TRIM(COALESCE(p_telefono_contacto, '')), 40), '');
  v_hash TEXT;
  v_new public.usuarios;
  v_sb public.superbancas;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para la Superbanca.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código único válido (ej. SB-02).' USING ERRCODE = 'P0001';
  END IF;
  IF v_user !~ '^[a-z0-9._-]{3,40}$' THEN
    RAISE EXCEPTION 'El usuario administrador debe tener entre 3 y 40 caracteres alfanuméricos.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE codigo = v_code) OR EXISTS (SELECT 1 FROM public.superbancas WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe una entidad con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash, comision_pct, tope_jugada, activo,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_code, v_name, 'superbanca', NULL, v_user, v_hash, 0, v_limit, v_active,
    v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_new;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_new.id, v_code, v_name, v_limit, v_curr, v_active, v_me.id,
    v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_sb;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_new.id, UPPER(v_name), 'Superbanca · Red de Loterías')
  ON CONFLICT (nodo_id) DO NOTHING;

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_new.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_new.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_new.activo,
      'razon_social', v_new.razon_social,
      'rif', v_new.rif,
      'direccion_fiscal', v_new.direccion_fiscal,
      'telefono_contacto', v_new.telefono_contacto,
      'bancas_count', 0,
      'listeros_count', 0,
      'agencias_count', 0,
      'created_at', to_char(v_new.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_master_update_superbanca(BIGINT, TEXT, NUMERIC, TEXT, BOOLEAN, TEXT);

CREATE OR REPLACE FUNCTION public.mhplay_master_update_superbanca(
  p_usuario_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_credit_limit NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_sb public.superbancas;
  v_hash TEXT;
  v_razon TEXT;
  v_rif TEXT;
  v_dir TEXT;
  v_tel TEXT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_usuario_id AND rol = 'superbanca';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  v_razon := CASE WHEN p_razon_social IS NULL THEN v_target.razon_social ELSE NULLIF(LEFT(TRIM(p_razon_social), 120), '') END;
  v_rif   := CASE WHEN p_rif IS NULL THEN v_target.rif ELSE NULLIF(LEFT(UPPER(TRIM(p_rif)), 40), '') END;
  v_dir   := CASE WHEN p_direccion_fiscal IS NULL THEN v_target.direccion_fiscal ELSE NULLIF(LEFT(TRIM(p_direccion_fiscal), 240), '') END;
  v_tel   := CASE WHEN p_telefono_contacto IS NULL THEN v_target.telefono_contacto ELSE NULLIF(LEFT(TRIM(p_telefono_contacto), 40), '') END;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    tope_jugada = COALESCE(GREATEST(1, ROUND(p_credit_limit, 2)), v_target.tope_jugada),
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash,
    razon_social = v_razon,
    rif = v_rif,
    direccion_fiscal = v_dir,
    telefono_contacto = v_tel
  WHERE id = p_usuario_id
  RETURNING * INTO v_updated;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_updated.id, v_updated.codigo, v_updated.nombre, v_updated.tope_jugada,
    COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), 'Bs.'), v_updated.activo, v_me.id,
    v_updated.razon_social, v_updated.rif, v_updated.direccion_fiscal, v_updated.telefono_contacto
  )
  ON CONFLICT (usuario_id) DO UPDATE SET
    nombre = v_updated.nombre,
    limite_credito_global = v_updated.tope_jugada,
    moneda_defecto = COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), public.superbancas.moneda_defecto),
    activo = v_updated.activo,
    razon_social = v_updated.razon_social,
    rif = v_updated.rif,
    direccion_fiscal = v_updated.direccion_fiscal,
    telefono_contacto = v_updated.telefono_contacto,
    updated_at = NOW()
  RETURNING * INTO v_sb;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_usuario_id;
  END IF;

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_updated.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_updated.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_updated.activo,
      'razon_social', v_updated.razon_social,
      'rif', v_updated.rif,
      'direccion_fiscal', v_updated.direccion_fiscal,
      'telefono_contacto', v_updated.telefono_contacto,
      'bancas_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'banca' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'listeros_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'listero' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'agencias_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'created_at', to_char(v_updated.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- 7. Actualizar Reportes para incluir datos fiscales opcionales en filas de jerarquía
CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_summary JSONB;
  v_by_node JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN public.mhplay_maestra_sales_report(p_from, p_to, 0);
  END IF;

  WITH scoped_tickets AS (
    SELECT t.*, ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*) FILTER (WHERE estado <> 'anulado'),
    'tickets_pending', COUNT(*) FILTER (WHERE estado = 'pendiente'),
    'tickets_won', COUNT(*) FILTER (WHERE estado IN ('premiado', 'pagado')),
    'tickets_paid', COUNT(*) FILTER (WHERE estado = 'pagado'),
    'tickets_voided', COUNT(*) FILTER (WHERE estado = 'anulado'),
    'gross_sales', ROUND(COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_paid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'pagado'), 0), 2)::float8,
    'prizes_unpaid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'premiado'), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0),
      2
    )::float8
  ) INTO v_summary FROM scoped_tickets;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'node_id', u.id,
      'code', u.codigo,
      'name', u.nombre,
      'role', u.rol,
      'commission_pct', u.comision_pct::float8,
      'razon_social', u.razon_social,
      'rif', u.rif,
      'direccion_fiscal', u.direccion_fiscal,
      'telefono_contacto', u.telefono_contacto,
      'tickets_sold', stats.tickets_sold,
      'tickets_pending', stats.tickets_pending,
      'tickets_won', stats.tickets_won,
      'tickets_paid', stats.tickets_paid,
      'tickets_voided', stats.tickets_voided,
      'gross_sales', stats.gross_sales::float8,
      'commission_amount', ROUND(stats.gross_sales * u.comision_pct / 100.0, 2)::float8,
      'prizes_generated', stats.prizes_generated::float8,
      'prizes_paid', stats.prizes_paid::float8,
      'prizes_unpaid', stats.prizes_unpaid::float8,
      'net_balance', ROUND(stats.gross_sales - (stats.gross_sales * u.comision_pct / 100.0) - stats.prizes_generated, 2)::float8
    )
    ORDER BY u.id ASC
  ), '[]'::jsonb)
  INTO v_by_node
  FROM public.usuarios u
  CROSS JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE t.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE t.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE t.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE t.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE t.estado = 'anulado') AS tickets_voided,
      ROUND(COALESCE(SUM(t.monto_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'pagado'), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'premiado'), 0), 2) AS prizes_unpaid
    FROM public.tickets t
    WHERE public.mhplay_in_subtree(u.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) stats
  WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
    AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id));

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_balance', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    )
    ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

-- 8. Actualizar mhplay_maestra_sales_report para incluir datos fiscales opcionales
CREATE OR REPLACE FUNCTION public.mhplay_maestra_sales_report(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_superbanca_id BIGINT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_acceso_todas BOOLEAN := FALSE;
  v_assigned JSONB;
  v_summary JSONB;
  v_by_superbanca JSONB;
  v_by_banca JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_SUPERBANCA_MAESTRA', 'ROLE_MASTER_ADMIN') THEN
    RAISE EXCEPTION 'Acceso exclusivo para Superbanca Maestra o Máster Global.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    v_acceso_todas := TRUE;
  ELSE
    SELECT EXISTS (
      SELECT 1 FROM public.superbanca_maestra_access
      WHERE maestra_user_id = v_me.id AND acceso_todas = TRUE
    ) INTO v_acceso_todas;
  END IF;

  WITH allowed_sbs AS (
    SELECT u.id, u.codigo, u.nombre, COALESCE(sb.moneda_defecto, 'Bs.') AS moneda, u.activo
    FROM public.usuarios u
    LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'id', a.id,
      'code', a.codigo,
      'name', a.nombre,
      'currency', a.moneda,
      'active', a.activo
    ) ORDER BY a.id ASC
  ), '[]'::jsonb)
  INTO v_assigned
  FROM allowed_sbs a;

  WITH allowed_sbs AS (
    SELECT u.id, u.codigo, u.nombre, COALESCE(sb.moneda_defecto, 'Bs.') AS moneda
    FROM public.usuarios u
    LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  ),
  scoped_tickets AS (
    SELECT
      t.*,
      ag.comision_pct AS agency_commission,
      sb.id AS superbanca_id
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    JOIN allowed_sbs sb ON public.mhplay_in_subtree(sb.id, t.agencia_id)
    WHERE t.estado <> 'anulado'
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*),
    'gross_sales', ROUND(COALESCE(SUM(monto_total), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0), 0)
      - COALESCE(SUM(premio_total), 0),
      2
    )::float8,
    'avg_ticket', CASE WHEN COUNT(*) > 0 THEN ROUND(COALESCE(SUM(monto_total), 0) / COUNT(*), 2)::float8 ELSE 0 END
  )
  INTO v_summary
  FROM scoped_tickets;

  WITH allowed_sbs AS (
    SELECT u.id, u.codigo, u.nombre, COALESCE(sb.moneda_defecto, 'Bs.') AS moneda,
           u.razon_social, u.rif, u.direccion_fiscal, u.telefono_contacto
    FROM public.usuarios u
    LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'superbanca_id', sb.id,
      'code', sb.codigo,
      'name', sb.nombre,
      'currency', sb.moneda,
      'razon_social', sb.razon_social,
      'rif', sb.rif,
      'direccion_fiscal', sb.direccion_fiscal,
      'telefono_contacto', sb.telefono_contacto,
      'bancas_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'banca' AND public.mhplay_in_subtree(sb.id, c.id)),
      'tickets_sold', st.tickets_sold,
      'gross_sales', st.gross_sales::float8,
      'commission_amount', st.commission_amount::float8,
      'prizes_generated', st.prizes_generated::float8,
      'net_profit', ROUND(st.gross_sales - st.commission_amount - st.prizes_generated, 2)::float8,
      'avg_ticket', CASE WHEN st.tickets_sold > 0 THEN ROUND(st.gross_sales / st.tickets_sold, 2)::float8 ELSE 0 END
    ) ORDER BY st.gross_sales DESC, sb.id ASC
  ), '[]'::jsonb)
  INTO v_by_superbanca
  FROM allowed_sbs sb
  CROSS JOIN LATERAL (
    SELECT
      COUNT(t.id) AS tickets_sold,
      ROUND(COALESCE(SUM(t.monto_total), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.monto_total * ag.comision_pct / 100.0), 0), 2) AS commission_amount,
      ROUND(COALESCE(SUM(t.premio_total), 0), 2) AS prizes_generated
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE t.estado <> 'anulado'
      AND public.mhplay_in_subtree(sb.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) st;

  WITH allowed_sbs AS (
    SELECT u.id, u.nombre
    FROM public.usuarios u
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'banca_id', bn.id,
      'code', bn.codigo,
      'name', bn.nombre,
      'superbanca_id', sb.id,
      'superbanca_name', sb.nombre,
      'razon_social', bn.razon_social,
      'rif', bn.rif,
      'direccion_fiscal', bn.direccion_fiscal,
      'telefono_contacto', bn.telefono_contacto,
      'tickets_sold', st.tickets_sold,
      'gross_sales', st.gross_sales::float8,
      'commission_amount', st.commission_amount::float8,
      'prizes_generated', st.prizes_generated::float8,
      'net_profit', ROUND(st.gross_sales - st.commission_amount - st.prizes_generated, 2)::float8,
      'avg_ticket', CASE WHEN st.tickets_sold > 0 THEN ROUND(st.gross_sales / st.tickets_sold, 2)::float8 ELSE 0 END
    ) ORDER BY st.gross_sales DESC, bn.id ASC
  ), '[]'::jsonb)
  INTO v_by_banca
  FROM public.usuarios bn
  JOIN allowed_sbs sb ON bn.padre_id = sb.id
  CROSS JOIN LATERAL (
    SELECT
      COUNT(t.id) AS tickets_sold,
      ROUND(COALESCE(SUM(t.monto_total), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.monto_total * ag.comision_pct / 100.0), 0), 2) AS commission_amount,
      ROUND(COALESCE(SUM(t.premio_total), 0), 2) AS prizes_generated
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE t.estado <> 'anulado'
      AND public.mhplay_in_subtree(bn.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) st
  WHERE bn.rol = 'banca';

  WITH allowed_sbs AS (
    SELECT u.id
    FROM public.usuarios u
    WHERE u.rol = 'superbanca'
      AND (
        v_acceso_todas = TRUE
        OR EXISTS (
          SELECT 1 FROM public.superbanca_maestra_access sma
          WHERE sma.maestra_user_id = v_me.id AND sma.superbanca_id = u.id
        )
      )
      AND (COALESCE(p_superbanca_id, 0) = 0 OR u.id = p_superbanca_id)
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_profit', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    ) ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND EXISTS (SELECT 1 FROM allowed_sbs sb WHERE public.mhplay_in_subtree(sb.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'acceso_todas', v_acceso_todas,
    'assigned_superbancas', v_assigned,
    'summary', v_summary,
    'by_superbanca', v_by_superbanca,
    'by_banca', v_by_banca,
    'by_product', v_by_product
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 010_mhplay_corporate_config_bulk.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 010: Configuración Corporativa por Niveles Jerárquicos,
-- Herencia, Candado Jerárquico (Cupos + Porcentaje + Participación) y Lotes
-- ============================================================================

-- 1. Asegurar columnas corporativas en public.topes_jugada
ALTER TABLE public.topes_jugada
  ADD COLUMN IF NOT EXISTS moneda TEXT DEFAULT 'BOLIVARES',
  ADD COLUMN IF NOT EXISTS porcentaje NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS participa NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_minimo NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS venta_fraccion NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_tiempo NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_final NUMERIC DEFAULT 0,
  ADD COLUMN IF NOT EXISTS limite_terminal NUMERIC DEFAULT 0;

-- 2. Actualizar mhplay_get_topes para incluir visibilidad de ROLE_MASTER_ADMIN
CREATE OR REPLACE FUNCTION public.mhplay_get_topes()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'topes', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'moneda', COALESCE(tj.moneda, 'BOLIVARES'),
          'porcentaje', COALESCE(tj.porcentaje, 0)::float8,
          'participa', COALESCE(tj.participa, 0)::float8,
          'limite_minimo', COALESCE(tj.limite_minimo, 0)::float8,
          'venta_fraccion', COALESCE(tj.venta_fraccion, 0)::float8,
          'monto_maximo', tj.monto_maximo::float8,
          'limite_tiempo', COALESCE(tj.limite_tiempo, 0)::float8,
          'limite_final', COALESCE(tj.limite_final, 0)::float8,
          'limite_terminal', COALESCE(tj.limite_terminal, 0)::float8,
          'activo', tj.activo,
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY
          CASE
            WHEN tj.nodo_id IS NULL THEN 0
            WHEN u.rol = 'superbanca' THEN 1
            WHEN u.rol = 'banca' THEN 2
            WHEN u.rol = 'listero' THEN 3
            ELSE 4
          END,
          u.nombre NULLS FIRST,
          ls.nombre NULLS FIRST,
          tj.moneda,
          tj.numero_animal NULLS FIRST,
          tj.id DESC
      )
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      WHERE v_me.rol = 'ROLE_MASTER_ADMIN'
         OR tj.nodo_id IS NULL
         OR public.mhplay_in_subtree(v_me.id, tj.nodo_id)
         OR public.mhplay_in_subtree(tj.nodo_id, v_me.id)
    ), '[]'::jsonb)
  );
END;
$$;

-- 3. Resolver la regla corporativa efectiva en un nodo concreto (por producto, jugada y moneda)
CREATE OR REPLACE FUNCTION public.mhplay_effective_corporate_rule(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT,
  p_moneda TEXT DEFAULT 'BOLIVARES'
)
RETURNS TABLE(
  id BIGINT,
  monto_maximo NUMERIC,
  porcentaje NUMERIC,
  participa NUMERIC,
  limite_minimo NUMERIC,
  venta_fraccion NUMERIC,
  limite_tiempo NUMERIC,
  limite_final NUMERIC,
  limite_terminal NUMERIC
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT
    tj.id,
    tj.monto_maximo,
    COALESCE(tj.porcentaje, 0) AS porcentaje,
    COALESCE(tj.participa, 0) AS participa,
    COALESCE(tj.limite_minimo, 0) AS limite_minimo,
    COALESCE(tj.venta_fraccion, 0) AS venta_fraccion,
    COALESCE(tj.limite_tiempo, 0) AS limite_tiempo,
    COALESCE(tj.limite_final, 0) AS limite_final,
    COALESCE(tj.limite_terminal, 0) AS limite_terminal
  FROM public.topes_jugada tj
  WHERE tj.activo = TRUE
    AND tj.nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND COALESCE(tj.moneda, 'BOLIVARES') = UPPER(COALESCE(p_moneda, 'BOLIVARES'))
    AND (
      tj.producto_id IS NULL
      OR (p_producto_id IS NOT NULL AND tj.producto_id = p_producto_id)
    )
    AND (
      tj.numero_animal IS NULL
      OR (p_numero_animal IS NOT NULL AND tj.numero_animal = p_numero_animal)
    )
  ORDER BY
    CASE WHEN tj.producto_id IS NOT NULL THEN 0 ELSE 1 END,
    CASE WHEN tj.numero_animal IS NOT NULL THEN 0 ELSE 1 END,
    tj.id DESC
  LIMIT 1;
$$;

-- 4. Validación centralizada de márgenes y Candado Jerárquico Activo
CREATE OR REPLACE FUNCTION public.mhplay_validate_corporate_candado(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT,
  p_moneda TEXT,
  p_monto_maximo NUMERIC,
  p_porcentaje NUMERIC,
  p_participa NUMERIC,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS VOID
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_target public.usuarios;
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_max NUMERIC := ROUND(COALESCE(p_monto_maximo, 0), 2);
  v_pct NUMERIC := ROUND(COALESCE(p_porcentaje, 0), 2);
  v_part NUMERIC := ROUND(COALESCE(p_participa, 0), 2);
  v_min NUMERIC := ROUND(COALESCE(p_limite_minimo, 0), 2);
  v_frac NUMERIC := ROUND(COALESCE(p_venta_fraccion, 0), 2);
  v_tiempo NUMERIC := ROUND(COALESCE(p_limite_tiempo, 0), 2);
  v_final NUMERIC := ROUND(COALESCE(p_limite_final, 0), 2);
  v_term NUMERIC := ROUND(COALESCE(p_limite_terminal, 0), 2);
  v_global RECORD;
  v_anc RECORD;
  v_anc_rule RECORD;
BEGIN
  IF v_moneda NOT IN ('BOLIVARES', 'DOLARES') THEN
    RAISE EXCEPTION 'Moneda inválida: %. Usa BOLIVARES o DOLARES.', v_moneda USING ERRCODE = 'P0001';
  END IF;
  IF v_max <= 0 THEN
    RAISE EXCEPTION 'El límite máximo (cupo) debe ser mayor a 0.' USING ERRCODE = 'P0001';
  END IF;
  IF v_pct < 0 OR v_pct > 100 THEN
    RAISE EXCEPTION 'El porcentaje de comisión (%) debe estar entre 0 y 100.', v_pct USING ERRCODE = 'P0001';
  END IF;
  IF v_part < 0 OR v_part > 100 THEN
    RAISE EXCEPTION 'El porcentaje de participación (%) debe estar entre 0 y 100.', v_part USING ERRCODE = 'P0001';
  END IF;
  IF (v_pct + v_part) > 100 THEN
    RAISE EXCEPTION 'Margen inválido: Porcentaje (% %%) + Participación (% %%) = % %% excede el 100%% permitido.',
      v_pct, v_part, ROUND(v_pct + v_part, 2)
      USING ERRCODE = 'P0001';
  END IF;
  IF v_min < 0 OR v_frac < 0 OR v_tiempo < 0 OR v_final < 0 OR v_term < 0 THEN
    RAISE EXCEPTION 'Los límites numéricos no pueden ser negativos.' USING ERRCODE = 'P0001';
  END IF;
  IF v_min > 0 AND v_min > v_max THEN
    RAISE EXCEPTION 'El límite mínimo (%) no puede ser mayor al límite máximo (%).', v_min, v_max USING ERRCODE = 'P0001';
  END IF;

  IF NOT COALESCE(p_activo, TRUE) OR p_nodo_id IS NULL THEN
    RETURN;
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_nodo_id;
  IF v_target.id IS NULL OR v_target.rol IN ('superbanca', 'ROLE_MASTER_ADMIN') THEN
    RETURN;
  END IF;

  -- Validar contra la regla Global / Superbanca (nodo_id IS NULL) si existe
  SELECT * INTO v_global
  FROM public.mhplay_effective_corporate_rule(NULL, p_producto_id, p_numero_animal, v_moneda);

  IF v_global.id IS NOT NULL THEN
    IF v_max > v_global.monto_maximo THEN
      RAISE EXCEPTION 'Candado jerárquico: el límite máximo (%) para "%" supera el tope Global de Superbanca (%).',
        v_max, v_target.nombre, v_global.monto_maximo
        USING ERRCODE = 'P0001';
    END IF;
    IF p_numero_animal IS NULL THEN
      IF v_pct > v_global.porcentaje THEN
        RAISE EXCEPTION 'Candado jerárquico: la comisión (% %%) para "%" supera el máximo Global de Superbanca (% %%).',
          v_pct, v_target.nombre, v_global.porcentaje
          USING ERRCODE = 'P0001';
      END IF;
      IF v_part > v_global.participa THEN
        RAISE EXCEPTION 'Candado jerárquico: la participación (% %%) para "%" supera el máximo Global de Superbanca (% %%).',
          v_part, v_target.nombre, v_global.participa
          USING ERRCODE = 'P0001';
      END IF;
      IF (v_pct + v_part) > (v_global.porcentaje + v_global.participa) THEN
        RAISE EXCEPTION 'Candado jerárquico: Porcentaje + Participación (% %%) supera el margen permitido por Superbanca (% %%).',
          ROUND(v_pct + v_part, 2), ROUND(v_global.porcentaje + v_global.participa, 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END IF;

  -- Validar contra cada nodo superior en la cadena (Listero -> Banca -> Superbanca)
  FOR v_anc IN
    WITH RECURSIVE chain AS (
      SELECT padre_id AS uid FROM public.usuarios WHERE id = p_nodo_id AND padre_id IS NOT NULL
      UNION ALL
      SELECT u.padre_id FROM public.usuarios u INNER JOIN chain c ON u.id = c.uid WHERE u.padre_id IS NOT NULL
    )
    SELECT u.id, u.nombre, u.rol
    FROM chain c
    JOIN public.usuarios u ON u.id = c.uid
  LOOP
    SELECT * INTO v_anc_rule
    FROM public.mhplay_effective_corporate_rule(v_anc.id, p_producto_id, p_numero_animal, v_moneda);

    IF v_anc_rule.id IS NOT NULL THEN
      IF v_max > v_anc_rule.monto_maximo THEN
        RAISE EXCEPTION 'Candado jerárquico: el límite máximo (%) para "%" supera el máximo de % "%" (%).',
          v_max, v_target.nombre, UPPER(v_anc.rol), v_anc.nombre, v_anc_rule.monto_maximo
          USING ERRCODE = 'P0001';
      END IF;
      IF p_numero_animal IS NULL THEN
        IF v_pct > v_anc_rule.porcentaje THEN
          RAISE EXCEPTION 'Candado jerárquico: la comisión (% %%) supera el máximo de % "%" (% %%).',
            v_pct, UPPER(v_anc.rol), v_anc.nombre, v_anc_rule.porcentaje
            USING ERRCODE = 'P0001';
        END IF;
        IF v_part > v_anc_rule.participa THEN
          RAISE EXCEPTION 'Candado jerárquico: la participación (% %%) supera el máximo de % "%" (% %%).',
            v_part, UPPER(v_anc.rol), v_anc.nombre, v_anc_rule.participa
            USING ERRCODE = 'P0001';
        END IF;
        IF (v_pct + v_part) > (v_anc_rule.porcentaje + v_anc_rule.participa) THEN
          RAISE EXCEPTION 'Candado jerárquico: Porcentaje + Participación (% %%) supera el margen de % "%" (% %%).',
            ROUND(v_pct + v_part, 2), UPPER(v_anc.rol), v_anc.nombre, ROUND(v_anc_rule.porcentaje + v_anc_rule.participa, 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;
  END LOOP;
END;
$$;

-- 5. Ajustar reglas existentes de subordinados si el padre redujo cupo o márgenes (mantiene Candado consistente)
CREATE OR REPLACE FUNCTION public.mhplay_clamp_descendant_rules(
  p_parent_node_id BIGINT,
  p_producto_id BIGINT,
  p_moneda TEXT,
  p_monto_maximo NUMERIC,
  p_porcentaje NUMERIC,
  p_participa NUMERIC,
  p_actor_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_max NUMERIC := ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1)), 2);
  v_pct NUMERIC := ROUND(GREATEST(0, COALESCE(p_porcentaje, 0)), 2);
  v_part NUMERIC := ROUND(GREATEST(0, COALESCE(p_participa, 0)), 2);
  v_count INTEGER := 0;
BEGIN
  UPDATE public.topes_jugada tj
  SET
    monto_maximo = LEAST(tj.monto_maximo, v_max),
    porcentaje = LEAST(COALESCE(tj.porcentaje, 0), v_pct),
    participa = LEAST(COALESCE(tj.participa, 0), v_part),
    creado_por_id = p_actor_id
  FROM public.usuarios c
  WHERE c.id = tj.nodo_id
    AND tj.activo = TRUE
    AND tj.numero_animal IS NULL
    AND tj.producto_id IS NOT DISTINCT FROM p_producto_id
    AND COALESCE(tj.moneda, 'BOLIVARES') = v_moneda
    AND (
      (p_parent_node_id IS NULL AND c.rol IN ('banca', 'listero', 'agencia'))
      OR (p_parent_node_id IS NOT NULL AND c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
    )
    AND (
      tj.monto_maximo > v_max
      OR COALESCE(tj.porcentaje, 0) > v_pct
      OR COALESCE(tj.participa, 0) > v_part
    );

  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

-- 6. Resolver el nodo destino según selectores jerárquicos (banca_id, listero_id, agencia_id)
CREATE OR REPLACE FUNCTION public.mhplay_resolve_corporate_target_node(
  p_me public.usuarios,
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_target_id BIGINT := NULL;
  v_node public.usuarios;
  v_banca public.usuarios;
  v_listero public.usuarios;
BEGIN
  IF p_agencia_id IS NOT NULL THEN
    SELECT * INTO v_node FROM public.usuarios WHERE id = p_agencia_id AND rol = 'agencia';
    IF v_node.id IS NULL THEN
      RAISE EXCEPTION 'La Agencia seleccionada no existe.' USING ERRCODE = 'P0001';
    END IF;
    IF p_listero_id IS NOT NULL AND v_node.padre_id IS DISTINCT FROM p_listero_id THEN
      RAISE EXCEPTION 'La Agencia no pertenece al Listero seleccionado.' USING ERRCODE = 'P0001';
    END IF;
    IF p_banca_id IS NOT NULL AND NOT public.mhplay_in_subtree(p_banca_id, v_node.id) THEN
      RAISE EXCEPTION 'La Agencia no pertenece a la Banca seleccionada.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_node.id;
  ELSIF p_listero_id IS NOT NULL THEN
    SELECT * INTO v_listero FROM public.usuarios WHERE id = p_listero_id AND rol = 'listero';
    IF v_listero.id IS NULL THEN
      RAISE EXCEPTION 'El Listero seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
    IF p_banca_id IS NOT NULL AND NOT public.mhplay_in_subtree(p_banca_id, v_listero.id) THEN
      RAISE EXCEPTION 'El Listero no pertenece a la Banca seleccionada.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_listero.id;
  ELSIF p_banca_id IS NOT NULL THEN
    SELECT * INTO v_banca FROM public.usuarios WHERE id = p_banca_id AND rol = 'banca';
    IF v_banca.id IS NULL THEN
      RAISE EXCEPTION 'La Banca seleccionada no existe.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_banca.id;
  ELSE
    IF p_me.rol IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
      v_target_id := NULL;
    ELSE
      v_target_id := p_me.id;
    END IF;
  END IF;

  IF v_target_id IS NULL THEN
    IF p_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
      RAISE EXCEPTION 'Solo Superbanca o Máster pueden configurar parámetros globales de toda la red.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF p_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(p_me.id, v_target_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red jerárquica.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN v_target_id;
END;
$$;

-- 7. Actualizar mhplay_upsert_tope con Candado Jerárquico Activo y ajuste en cascada
DROP FUNCTION IF EXISTS public.mhplay_upsert_tope(BIGINT, BIGINT, TEXT, NUMERIC, BOOLEAN, TEXT, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC);
CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE,
  p_moneda TEXT DEFAULT 'BOLIVARES',
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_id BIGINT;
  v_clamped INTEGER := 0;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar cupos y configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa y cupos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Máster pueden configurar parámetros globales de toda la red.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL THEN
    IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_target FROM public.usuarios WHERE id = p_nodo_id AND rol <> 'ROLE_MASTER_ADMIN';
    IF v_target.id IS NULL THEN
      RAISE EXCEPTION 'El nodo seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'El producto seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  PERFORM public.mhplay_validate_corporate_candado(
    p_nodo_id,
    p_producto_id,
    v_norm_num,
    v_moneda,
    p_monto_maximo,
    p_porcentaje,
    p_participa,
    p_limite_minimo,
    p_venta_fraccion,
    p_limite_tiempo,
    p_limite_final,
    p_limite_terminal,
    p_activo
  );

  UPDATE public.topes_jugada
  SET
    monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1000)), 2),
    porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
    participa = ROUND(COALESCE(p_participa, 0), 2),
    limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
    venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
    limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
    limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
    limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
    activo = COALESCE(p_activo, TRUE),
    creado_por_id = v_me.id
  WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND producto_id IS NOT DISTINCT FROM p_producto_id
    AND moneda IS NOT DISTINCT FROM v_moneda
    AND numero_animal IS NOT DISTINCT FROM v_norm_num
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    INSERT INTO public.topes_jugada (
      nodo_id, producto_id, numero_animal, moneda,
      porcentaje, participa, limite_minimo, venta_fraccion,
      monto_maximo, limite_tiempo, limite_final, limite_terminal,
      activo, creado_por_id
    )
    VALUES (
      p_nodo_id, p_producto_id, v_norm_num, v_moneda,
      ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
      ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
      ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
      ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
      COALESCE(p_activo, TRUE), v_me.id
    )
    RETURNING id INTO v_id;
  END IF;

  IF v_norm_num IS NULL AND COALESCE(p_activo, TRUE) THEN
    v_clamped := public.mhplay_clamp_descendant_rules(
      p_nodo_id,
      p_producto_id,
      v_moneda,
      p_monto_maximo,
      p_porcentaje,
      p_participa,
      v_me.id
    );
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id, 'clamped_count', v_clamped);
END;
$$;

-- 8. Actualizar mhplay_delete_tope para permitir restablecer reglas a heredado y soportar Máster
CREATE OR REPLACE FUNCTION public.mhplay_delete_tope(p_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_tope public.topes_jugada;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'Sin permisos para modificar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_tope FROM public.topes_jugada WHERE id = p_id;
  IF v_tope.id IS NULL THEN
    RAISE EXCEPTION 'Regla o tope no encontrado.' USING ERRCODE = 'P0001';
  END IF;
  IF v_tope.nodo_id IS NULL AND v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Máster pueden eliminar topes globales.' USING ERRCODE = 'P0001';
  END IF;
  IF v_tope.nodo_id IS NOT NULL
     AND v_me.rol <> 'ROLE_MASTER_ADMIN'
     AND NOT public.mhplay_in_subtree(v_me.id, v_tope.nodo_id) THEN
    RAISE EXCEPTION 'Sin permiso para eliminar este tope.' USING ERRCODE = 'P0001';
  END IF;

  DELETE FROM public.topes_jugada WHERE id = p_id;
  RETURN jsonb_build_object('ok', TRUE);
END;
$$;

-- 9. Actualización masiva por lotes filtrada por nivel jerárquico (banca_id / listero_id / agencia_id)
CREATE OR REPLACE FUNCTION public.mhplay_bulk_upsert_corporate_config(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_product_ids BIGINT[] DEFAULT NULL,
  p_monedas TEXT[] DEFAULT ARRAY['BOLIVARES', 'DOLARES'],
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_monto_maximo NUMERIC DEFAULT 500000,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0,
  p_cascade_children BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_target_ids BIGINT[];
  v_prod_ids BIGINT[];
  v_monedas TEXT[];
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_node_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_row_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF p_product_ids IS NOT NULL AND COALESCE(array_length(p_product_ids, 1), 0) > 0 THEN
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE id = ANY(p_product_ids);
  ELSE
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE activo = TRUE;
  END IF;

  IF COALESCE(array_length(v_prod_ids, 1), 0) = 0 THEN
    RAISE EXCEPTION 'No hay productos activos seleccionados para actualizar.' USING ERRCODE = 'P0001';
  END IF;

  SELECT array_agg(DISTINCT UPPER(m)) INTO v_monedas
  FROM unnest(COALESCE(p_monedas, ARRAY['BOLIVARES', 'DOLARES'])) AS m
  WHERE UPPER(m) IN ('BOLIVARES', 'DOLARES');

  IF COALESCE(array_length(v_monedas, 1), 0) = 0 THEN
    v_monedas := ARRAY['BOLIVARES'];
  END IF;

  -- Validar Candado Jerárquico para el nodo destino antes de persistir el lote
  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      PERFORM public.mhplay_validate_corporate_candado(
        v_target_id,
        v_prod_id,
        NULL,
        v_moneda,
        p_monto_maximo,
        p_porcentaje,
        p_participa,
        p_limite_minimo,
        p_venta_fraccion,
        p_limite_tiempo,
        p_limite_final,
        p_limite_terminal,
        TRUE
      );
    END LOOP;
  END LOOP;

  -- Lista de nodos a escribir (solo destino o destino + subordinados de su rama)
  IF COALESCE(p_cascade_children, FALSE) THEN
    IF v_target_id IS NULL THEN
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.rol IN ('superbanca', 'banca', 'listero', 'agencia')
        AND u.activo = TRUE;
    ELSE
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.id <> v_target_id
        AND u.activo = TRUE
        AND public.mhplay_in_subtree(v_target_id, u.id);
    END IF;
  END IF;

  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      -- 1) Guardar nodo principal seleccionado (puede ser NULL para Global)
      v_row_id := NULL;
      UPDATE public.topes_jugada
      SET
        monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
        porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
        participa = ROUND(COALESCE(p_participa, 0), 2),
        limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
        venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
        limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
        limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
        limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
        activo = TRUE,
        creado_por_id = v_me.id
      WHERE nodo_id IS NOT DISTINCT FROM v_target_id
        AND producto_id = v_prod_id
        AND moneda IS NOT DISTINCT FROM v_moneda
        AND numero_animal IS NULL
      RETURNING id INTO v_row_id;

      IF v_row_id IS NULL THEN
        INSERT INTO public.topes_jugada (
          nodo_id, producto_id, numero_animal, moneda,
          porcentaje, participa, limite_minimo, venta_fraccion,
          monto_maximo, limite_tiempo, limite_final, limite_terminal,
          activo, creado_por_id
        )
        VALUES (
          v_target_id, v_prod_id, NULL, v_moneda,
          ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
          ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
          ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
          ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
          TRUE, v_me.id
        );
      END IF;
      v_updated_count := v_updated_count + 1;

      -- 2) Si se marcó cascada sobre subordinados, propagar a toda la rama seleccionada
      IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
        FOREACH v_node_id IN ARRAY v_target_ids LOOP
          v_row_id := NULL;
          UPDATE public.topes_jugada
          SET
            monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
            porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
            participa = ROUND(COALESCE(p_participa, 0), 2),
            limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
            venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
            limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
            limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
            limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
            activo = TRUE,
            creado_por_id = v_me.id
          WHERE nodo_id = v_node_id
            AND producto_id = v_prod_id
            AND moneda IS NOT DISTINCT FROM v_moneda
            AND numero_animal IS NULL
          RETURNING id INTO v_row_id;

          IF v_row_id IS NULL THEN
            INSERT INTO public.topes_jugada (
              nodo_id, producto_id, numero_animal, moneda,
              porcentaje, participa, limite_minimo, venta_fraccion,
              monto_maximo, limite_tiempo, limite_final, limite_terminal,
              activo, creado_por_id
            )
            VALUES (
              v_node_id, v_prod_id, NULL, v_moneda,
              ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
              ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
              ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
              ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
              TRUE, v_me.id
            );
          END IF;
          v_updated_count := v_updated_count + 1;
        END LOOP;
      ELSE
        -- 3) Siempre ajustar (clamp) reglas subordinadas existentes si exceden los nuevos topes/márgenes
        v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
          v_target_id,
          v_prod_id,
          v_moneda,
          p_monto_maximo,
          p_porcentaje,
          p_participa,
          v_me.id
        );
      END IF;
    END LOOP;
  END LOOP;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count
  );
END;
$$;

-- 10. Guardado por lotes de cambios individuales de la tabla ("Guardar Cambios" general)
CREATE OR REPLACE FUNCTION public.mhplay_batch_save_corporate_rows(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_rows JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_item JSONB;
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_porcentaje NUMERIC;
  v_participa NUMERIC;
  v_min NUMERIC;
  v_frac NUMERIC;
  v_max NUMERIC;
  v_tiempo NUMERIC;
  v_final NUMERIC;
  v_term NUMERIC;
  v_row_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF jsonb_typeof(COALESCE(p_rows, '[]'::jsonb)) <> 'array' OR jsonb_array_length(COALESCE(p_rows, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'No hay cambios pendientes para guardar.' USING ERRCODE = 'P0001';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_prod_id := (v_item->>'producto_id')::BIGINT;
    v_moneda := UPPER(COALESCE(NULLIF(TRIM(v_item->>'moneda'), ''), 'BOLIVARES'));
    v_porcentaje := COALESCE((v_item->>'porcentaje')::NUMERIC, 0);
    v_participa := COALESCE((v_item->>'participa')::NUMERIC, 0);
    v_min := COALESCE((v_item->>'limite_minimo')::NUMERIC, 0);
    v_frac := COALESCE((v_item->>'venta_fraccion')::NUMERIC, 0);
    v_max := COALESCE((v_item->>'monto_maximo')::NUMERIC, 1000);
    v_tiempo := COALESCE((v_item->>'limite_tiempo')::NUMERIC, 0);
    v_final := COALESCE((v_item->>'limite_final')::NUMERIC, 0);
    v_term := COALESCE((v_item->>'limite_terminal')::NUMERIC, 0);

    IF NOT EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE id = v_prod_id) THEN
      RAISE EXCEPTION 'Producto ID % no encontrado.', v_prod_id USING ERRCODE = 'P0001';
    END IF;

    PERFORM public.mhplay_validate_corporate_candado(
      v_target_id,
      v_prod_id,
      NULL,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_min,
      v_frac,
      v_tiempo,
      v_final,
      v_term,
      TRUE
    );

    v_row_id := NULL;
    UPDATE public.topes_jugada
    SET
      monto_maximo = ROUND(GREATEST(1, v_max), 2),
      porcentaje = ROUND(v_porcentaje, 2),
      participa = ROUND(v_participa, 2),
      limite_minimo = ROUND(v_min, 2),
      venta_fraccion = ROUND(v_frac, 2),
      limite_tiempo = ROUND(v_tiempo, 2),
      limite_final = ROUND(v_final, 2),
      limite_terminal = ROUND(v_term, 2),
      activo = TRUE,
      creado_por_id = v_me.id
    WHERE nodo_id IS NOT DISTINCT FROM v_target_id
      AND producto_id = v_prod_id
      AND moneda IS NOT DISTINCT FROM v_moneda
      AND numero_animal IS NULL
    RETURNING id INTO v_row_id;

    IF v_row_id IS NULL THEN
      INSERT INTO public.topes_jugada (
        nodo_id, producto_id, numero_animal, moneda,
        porcentaje, participa, limite_minimo, venta_fraccion,
        monto_maximo, limite_tiempo, limite_final, limite_terminal,
        activo, creado_por_id
      )
      VALUES (
        v_target_id, v_prod_id, NULL, v_moneda,
        ROUND(v_porcentaje, 2), ROUND(v_participa, 2),
        ROUND(v_min, 2), ROUND(v_frac, 2),
        ROUND(GREATEST(1, v_max), 2), ROUND(v_tiempo, 2),
        ROUND(v_final, 2), ROUND(v_term, 2),
        TRUE, v_me.id
      );
    END IF;

    v_updated_count := v_updated_count + 1;
    v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
      v_target_id,
      v_prod_id,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_me.id
    );
  END LOOP;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 011_mhplay_sync_usuarios_corporate.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 011: Sincronización Automática de Comisión y Tope Base
-- en tabla usuarios / bancas / listeros / agencias desde Configuración Corporativa
-- ============================================================================

-- 1. Helper transaccional para sincronizar comision_pct y tope_jugada en la ficha del nodo
CREATE OR REPLACE FUNCTION public.mhplay_sync_node_base_commission_and_limit(
  p_node_id BIGINT,
  p_commission_pct NUMERIC,
  p_max_bet_limit NUMERIC
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_updated public.usuarios;
  v_pct NUMERIC := CASE
    WHEN p_commission_pct IS NULL THEN NULL
    ELSE ROUND(GREATEST(0, LEAST(100, p_commission_pct)), 2)
  END;
  v_max NUMERIC := CASE
    WHEN p_max_bet_limit IS NULL THEN NULL
    ELSE ROUND(GREATEST(1, p_max_bet_limit), 2)
  END;
BEGIN
  IF p_node_id IS NULL THEN
    RETURN;
  END IF;

  UPDATE public.usuarios
  SET
    comision_pct = COALESCE(v_pct, comision_pct),
    tope_jugada = COALESCE(v_max, tope_jugada)
  WHERE id = p_node_id
    AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
  RETURNING * INTO v_updated;

  IF v_updated.id IS NULL THEN
    RETURN;
  END IF;

  IF v_updated.rol = 'banca' THEN
    UPDATE public.bancas
    SET
      comision_pct = v_updated.comision_pct,
      limite_riesgo = v_updated.tope_jugada
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'listero' THEN
    UPDATE public.listeros
    SET
      comision_pct = v_updated.comision_pct,
      limite_riesgo = v_updated.tope_jugada
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'agencia' THEN
    UPDATE public.agencias
    SET
      comision_pct = v_updated.comision_pct,
      tope_jugada = v_updated.tope_jugada
    WHERE usuario_id = p_node_id;
  END IF;
END;
$$;

-- 2. Actualizar mhplay_clamp_descendant_rules para mantener alineados topes_jugada y usuarios subordinados
CREATE OR REPLACE FUNCTION public.mhplay_clamp_descendant_rules(
  p_parent_node_id BIGINT,
  p_producto_id BIGINT,
  p_moneda TEXT,
  p_monto_maximo NUMERIC,
  p_porcentaje NUMERIC,
  p_participa NUMERIC,
  p_actor_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_max NUMERIC := ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1)), 2);
  v_pct NUMERIC := ROUND(GREATEST(0, COALESCE(p_porcentaje, 0)), 2);
  v_part NUMERIC := ROUND(GREATEST(0, COALESCE(p_participa, 0)), 2);
  v_count INTEGER := 0;
BEGIN
  UPDATE public.topes_jugada tj
  SET
    monto_maximo = LEAST(tj.monto_maximo, v_max),
    porcentaje = LEAST(COALESCE(tj.porcentaje, 0), v_pct),
    participa = LEAST(COALESCE(tj.participa, 0), v_part),
    creado_por_id = p_actor_id
  FROM public.usuarios c
  WHERE c.id = tj.nodo_id
    AND tj.activo = TRUE
    AND tj.numero_animal IS NULL
    AND tj.producto_id IS NOT DISTINCT FROM p_producto_id
    AND COALESCE(tj.moneda, 'BOLIVARES') = v_moneda
    AND (
      (p_parent_node_id IS NULL AND c.rol IN ('banca', 'listero', 'agencia'))
      OR (p_parent_node_id IS NOT NULL AND c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
    )
    AND (
      tj.monto_maximo > v_max
      OR COALESCE(tj.porcentaje, 0) > v_pct
      OR COALESCE(tj.participa, 0) > v_part
    );

  GET DIAGNOSTICS v_count = ROW_COUNT;

  -- Ajustar también comision_pct y tope_jugada en usuarios subordinados si exceden el candado del superior
  UPDATE public.usuarios c
  SET
    comision_pct = LEAST(c.comision_pct, v_pct),
    tope_jugada = LEAST(c.tope_jugada, v_max)
  WHERE c.rol IN ('banca', 'listero', 'agencia')
    AND (
      p_parent_node_id IS NULL
      OR (c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
    )
    AND (c.comision_pct > v_pct OR c.tope_jugada > v_max);

  UPDATE public.bancas b
  SET comision_pct = u.comision_pct, limite_riesgo = u.tope_jugada
  FROM public.usuarios u
  WHERE b.usuario_id = u.id
    AND u.rol = 'banca'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.listeros l
  SET comision_pct = u.comision_pct, limite_riesgo = u.tope_jugada
  FROM public.usuarios u
  WHERE l.usuario_id = u.id
    AND u.rol = 'listero'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.agencias a
  SET comision_pct = u.comision_pct, tope_jugada = u.tope_jugada
  FROM public.usuarios u
  WHERE a.usuario_id = u.id
    AND u.rol = 'agencia'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  RETURN v_count;
END;
$$;

-- 3. Actualizar mhplay_upsert_tope con sincronización simultánea hacia usuarios
DROP FUNCTION IF EXISTS public.mhplay_upsert_tope(BIGINT, BIGINT, TEXT, NUMERIC, BOOLEAN, TEXT, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC, NUMERIC);
CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE,
  p_moneda TEXT DEFAULT 'BOLIVARES',
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_id BIGINT;
  v_clamped INTEGER := 0;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar cupos y configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa y cupos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Máster pueden configurar parámetros globales de toda la red.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL THEN
    IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO v_target FROM public.usuarios WHERE id = p_nodo_id AND rol <> 'ROLE_MASTER_ADMIN';
    IF v_target.id IS NULL THEN
      RAISE EXCEPTION 'El nodo seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'El producto seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  PERFORM public.mhplay_validate_corporate_candado(
    p_nodo_id,
    p_producto_id,
    v_norm_num,
    v_moneda,
    p_monto_maximo,
    p_porcentaje,
    p_participa,
    p_limite_minimo,
    p_venta_fraccion,
    p_limite_tiempo,
    p_limite_final,
    p_limite_terminal,
    p_activo
  );

  UPDATE public.topes_jugada
  SET
    monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1000)), 2),
    porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
    participa = ROUND(COALESCE(p_participa, 0), 2),
    limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
    venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
    limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
    limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
    limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
    activo = COALESCE(p_activo, TRUE),
    creado_por_id = v_me.id
  WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND producto_id IS NOT DISTINCT FROM p_producto_id
    AND moneda IS NOT DISTINCT FROM v_moneda
    AND numero_animal IS NOT DISTINCT FROM v_norm_num
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    INSERT INTO public.topes_jugada (
      nodo_id, producto_id, numero_animal, moneda,
      porcentaje, participa, limite_minimo, venta_fraccion,
      monto_maximo, limite_tiempo, limite_final, limite_terminal,
      activo, creado_por_id
    )
    VALUES (
      p_nodo_id, p_producto_id, v_norm_num, v_moneda,
      ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
      ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
      ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
      ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
      COALESCE(p_activo, TRUE), v_me.id
    )
    RETURNING id INTO v_id;
  END IF;

  IF v_norm_num IS NULL AND COALESCE(p_activo, TRUE) THEN
    IF p_nodo_id IS NOT NULL THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        p_nodo_id,
        p_porcentaje,
        p_monto_maximo
      );
    END IF;
    v_clamped := public.mhplay_clamp_descendant_rules(
      p_nodo_id,
      p_producto_id,
      v_moneda,
      p_monto_maximo,
      p_porcentaje,
      p_participa,
      v_me.id
    );
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id, 'clamped_count', v_clamped);
END;
$$;

-- 4. Actualizar mhplay_bulk_upsert_corporate_config para sincronizar usuarios del nodo y cascada
CREATE OR REPLACE FUNCTION public.mhplay_bulk_upsert_corporate_config(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_product_ids BIGINT[] DEFAULT NULL,
  p_monedas TEXT[] DEFAULT ARRAY['BOLIVARES', 'DOLARES'],
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_monto_maximo NUMERIC DEFAULT 500000,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0,
  p_cascade_children BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_target_ids BIGINT[];
  v_prod_ids BIGINT[];
  v_monedas TEXT[];
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_node_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_row_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF p_product_ids IS NOT NULL AND COALESCE(array_length(p_product_ids, 1), 0) > 0 THEN
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE id = ANY(p_product_ids);
  ELSE
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE activo = TRUE;
  END IF;

  IF COALESCE(array_length(v_prod_ids, 1), 0) = 0 THEN
    RAISE EXCEPTION 'No hay productos activos seleccionados para actualizar.' USING ERRCODE = 'P0001';
  END IF;

  SELECT array_agg(DISTINCT UPPER(m)) INTO v_monedas
  FROM unnest(COALESCE(p_monedas, ARRAY['BOLIVARES', 'DOLARES'])) AS m
  WHERE UPPER(m) IN ('BOLIVARES', 'DOLARES');

  IF COALESCE(array_length(v_monedas, 1), 0) = 0 THEN
    v_monedas := ARRAY['BOLIVARES'];
  END IF;

  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      PERFORM public.mhplay_validate_corporate_candado(
        v_target_id,
        v_prod_id,
        NULL,
        v_moneda,
        p_monto_maximo,
        p_porcentaje,
        p_participa,
        p_limite_minimo,
        p_venta_fraccion,
        p_limite_tiempo,
        p_limite_final,
        p_limite_terminal,
        TRUE
      );
    END LOOP;
  END LOOP;

  IF COALESCE(p_cascade_children, FALSE) THEN
    IF v_target_id IS NULL THEN
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.rol IN ('banca', 'listero', 'agencia')
        AND u.activo = TRUE;
    ELSE
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.id <> v_target_id
        AND u.activo = TRUE
        AND public.mhplay_in_subtree(v_target_id, u.id);
    END IF;
  END IF;

  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      v_row_id := NULL;
      UPDATE public.topes_jugada
      SET
        monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
        porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
        participa = ROUND(COALESCE(p_participa, 0), 2),
        limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
        venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
        limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
        limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
        limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
        activo = TRUE,
        creado_por_id = v_me.id
      WHERE nodo_id IS NOT DISTINCT FROM v_target_id
        AND producto_id = v_prod_id
        AND moneda IS NOT DISTINCT FROM v_moneda
        AND numero_animal IS NULL
      RETURNING id INTO v_row_id;

      IF v_row_id IS NULL THEN
        INSERT INTO public.topes_jugada (
          nodo_id, producto_id, numero_animal, moneda,
          porcentaje, participa, limite_minimo, venta_fraccion,
          monto_maximo, limite_tiempo, limite_final, limite_terminal,
          activo, creado_por_id
        )
        VALUES (
          v_target_id, v_prod_id, NULL, v_moneda,
          ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
          ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
          ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
          ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
          TRUE, v_me.id
        );
      END IF;
      v_updated_count := v_updated_count + 1;

      IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
        FOREACH v_node_id IN ARRAY v_target_ids LOOP
          v_row_id := NULL;
          UPDATE public.topes_jugada
          SET
            monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
            porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
            participa = ROUND(COALESCE(p_participa, 0), 2),
            limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
            venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
            limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
            limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
            limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
            activo = TRUE,
            creado_por_id = v_me.id
          WHERE nodo_id = v_node_id
            AND producto_id = v_prod_id
            AND moneda IS NOT DISTINCT FROM v_moneda
            AND numero_animal IS NULL
          RETURNING id INTO v_row_id;

          IF v_row_id IS NULL THEN
            INSERT INTO public.topes_jugada (
              nodo_id, producto_id, numero_animal, moneda,
              porcentaje, participa, limite_minimo, venta_fraccion,
              monto_maximo, limite_tiempo, limite_final, limite_terminal,
              activo, creado_por_id
            )
            VALUES (
              v_node_id, v_prod_id, NULL, v_moneda,
              ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
              ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
              ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
              ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
              TRUE, v_me.id
            );
          END IF;
          v_updated_count := v_updated_count + 1;
        END LOOP;
      ELSE
        v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
          v_target_id,
          v_prod_id,
          v_moneda,
          p_monto_maximo,
          p_porcentaje,
          p_participa,
          v_me.id
        );
      END IF;
    END LOOP;
  END LOOP;

  -- Sincronizar comision_pct y tope_jugada en la tabla usuarios (y bancas/listeros/agencias)
  IF v_target_id IS NOT NULL THEN
    PERFORM public.mhplay_sync_node_base_commission_and_limit(
      v_target_id,
      p_porcentaje,
      p_monto_maximo
    );
  END IF;

  IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
    FOREACH v_node_id IN ARRAY v_target_ids LOOP
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_node_id,
        p_porcentaje,
        p_monto_maximo
      );
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', ROUND(GREATEST(0, LEAST(100, COALESCE(p_porcentaje, 0))), 2),
    'synced_max_bet_limit', ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2)
  );
END;
$$;

-- 5. Actualizar mhplay_batch_save_corporate_rows para sincronizar usuarios simultáneamente
CREATE OR REPLACE FUNCTION public.mhplay_batch_save_corporate_rows(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_rows JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_item JSONB;
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_porcentaje NUMERIC;
  v_participa NUMERIC;
  v_min NUMERIC;
  v_frac NUMERIC;
  v_max NUMERIC;
  v_tiempo NUMERIC;
  v_final NUMERIC;
  v_term NUMERIC;
  v_row_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_sum_pct NUMERIC := 0;
  v_sum_max NUMERIC := 0;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF jsonb_typeof(COALESCE(p_rows, '[]'::jsonb)) <> 'array' OR jsonb_array_length(COALESCE(p_rows, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'No hay cambios pendientes para guardar.' USING ERRCODE = 'P0001';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_prod_id := (v_item->>'producto_id')::BIGINT;
    v_moneda := UPPER(COALESCE(NULLIF(TRIM(v_item->>'moneda'), ''), 'BOLIVARES'));
    v_porcentaje := COALESCE((v_item->>'porcentaje')::NUMERIC, 0);
    v_participa := COALESCE((v_item->>'participa')::NUMERIC, 0);
    v_min := COALESCE((v_item->>'limite_minimo')::NUMERIC, 0);
    v_frac := COALESCE((v_item->>'venta_fraccion')::NUMERIC, 0);
    v_max := COALESCE((v_item->>'monto_maximo')::NUMERIC, 1000);
    v_tiempo := COALESCE((v_item->>'limite_tiempo')::NUMERIC, 0);
    v_final := COALESCE((v_item->>'limite_final')::NUMERIC, 0);
    v_term := COALESCE((v_item->>'limite_terminal')::NUMERIC, 0);

    IF NOT EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE id = v_prod_id) THEN
      RAISE EXCEPTION 'Producto ID % no encontrado.', v_prod_id USING ERRCODE = 'P0001';
    END IF;

    PERFORM public.mhplay_validate_corporate_candado(
      v_target_id,
      v_prod_id,
      NULL,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_min,
      v_frac,
      v_tiempo,
      v_final,
      v_term,
      TRUE
    );

    v_row_id := NULL;
    UPDATE public.topes_jugada
    SET
      monto_maximo = ROUND(GREATEST(1, v_max), 2),
      porcentaje = ROUND(v_porcentaje, 2),
      participa = ROUND(v_participa, 2),
      limite_minimo = ROUND(v_min, 2),
      venta_fraccion = ROUND(v_frac, 2),
      limite_tiempo = ROUND(v_tiempo, 2),
      limite_final = ROUND(v_final, 2),
      limite_terminal = ROUND(v_term, 2),
      activo = TRUE,
      creado_por_id = v_me.id
    WHERE nodo_id IS NOT DISTINCT FROM v_target_id
      AND producto_id = v_prod_id
      AND moneda IS NOT DISTINCT FROM v_moneda
      AND numero_animal IS NULL
    RETURNING id INTO v_row_id;

    IF v_row_id IS NULL THEN
      INSERT INTO public.topes_jugada (
        nodo_id, producto_id, numero_animal, moneda,
        porcentaje, participa, limite_minimo, venta_fraccion,
        monto_maximo, limite_tiempo, limite_final, limite_terminal,
        activo, creado_por_id
      )
      VALUES (
        v_target_id, v_prod_id, NULL, v_moneda,
        ROUND(v_porcentaje, 2), ROUND(v_participa, 2),
        ROUND(v_min, 2), ROUND(v_frac, 2),
        ROUND(GREATEST(1, v_max), 2), ROUND(v_tiempo, 2),
        ROUND(v_final, 2), ROUND(v_term, 2),
        TRUE, v_me.id
      );
    END IF;

    v_updated_count := v_updated_count + 1;
    v_sum_pct := v_sum_pct + ROUND(v_porcentaje, 2);
    v_sum_max := v_sum_max + ROUND(GREATEST(1, v_max), 2);

    v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
      v_target_id,
      v_prod_id,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_me.id
    );
  END LOOP;

  -- Sincronizar comision_pct y tope_jugada en la tabla usuarios del nodo seleccionado
  IF v_target_id IS NOT NULL AND v_updated_count > 0 THEN
    PERFORM public.mhplay_sync_node_base_commission_and_limit(
      v_target_id,
      ROUND(v_sum_pct / v_updated_count, 2),
      ROUND(v_sum_max / v_updated_count, 2)
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', CASE WHEN v_updated_count > 0 THEN ROUND(v_sum_pct / v_updated_count, 2) ELSE NULL END,
    'synced_max_bet_limit', CASE WHEN v_updated_count > 0 THEN ROUND(v_sum_max / v_updated_count, 2) ELSE NULL END
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 012_mhplay_game_type_commissions.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 012: Separación de Comisiones y Cupos por Tipo de Juego
-- (Animalitos vs Triples) en Superbanca, Banca, Listero y Agencia +
-- Propagación Automática a topes_jugada
-- ============================================================================

-- 1. Agregar columnas comision_animalitos, cupo_animalitos, comision_triples, cupo_triples
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.superbancas
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.bancas
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.listeros
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.agencias
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

-- Backfill seguro desde los valores existentes de cada entidad
UPDATE public.usuarios
SET
  comision_animalitos = COALESCE(comision_animalitos, comision_pct, 0),
  cupo_animalitos = COALESCE(cupo_animalitos, GREATEST(1, tope_jugada), 5000),
  comision_triples = COALESCE(comision_triples, comision_pct, 0),
  cupo_triples = COALESCE(cupo_triples, GREATEST(1, tope_jugada), 5000)
WHERE comision_animalitos IS NULL
   OR cupo_animalitos IS NULL
   OR comision_triples IS NULL
   OR cupo_triples IS NULL;

UPDATE public.superbancas sb
SET
  comision_animalitos = COALESCE(sb.comision_animalitos, u.comision_animalitos, 18),
  cupo_animalitos = COALESCE(sb.cupo_animalitos, u.cupo_animalitos, 500000),
  comision_triples = COALESCE(sb.comision_triples, u.comision_triples, 18),
  cupo_triples = COALESCE(sb.cupo_triples, u.cupo_triples, 500000)
FROM public.usuarios u
WHERE sb.usuario_id = u.id;

UPDATE public.bancas b
SET
  comision_animalitos = COALESCE(b.comision_animalitos, b.comision_pct, 10),
  cupo_animalitos = COALESCE(b.cupo_animalitos, GREATEST(1, b.limite_riesgo), 20000),
  comision_triples = COALESCE(b.comision_triples, b.comision_pct, 10),
  cupo_triples = COALESCE(b.cupo_triples, GREATEST(1, b.limite_riesgo), 20000);

UPDATE public.listeros l
SET
  comision_animalitos = COALESCE(l.comision_animalitos, l.comision_pct, 5),
  cupo_animalitos = COALESCE(l.cupo_animalitos, GREATEST(1, l.limite_riesgo), 10000),
  comision_triples = COALESCE(l.comision_triples, l.comision_pct, 5),
  cupo_triples = COALESCE(l.cupo_triples, GREATEST(1, l.limite_riesgo), 10000);

UPDATE public.agencias a
SET
  comision_animalitos = COALESCE(a.comision_animalitos, a.comision_pct, 15),
  cupo_animalitos = COALESCE(a.cupo_animalitos, GREATEST(1, a.tope_jugada), 5000),
  comision_triples = COALESCE(a.comision_triples, a.comision_pct, 15),
  cupo_triples = COALESCE(a.cupo_triples, GREATEST(1, a.tope_jugada), 5000);

ALTER TABLE public.usuarios
  ALTER COLUMN comision_animalitos SET DEFAULT 15,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 5000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 15,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 5000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.superbancas
  ALTER COLUMN comision_animalitos SET DEFAULT 18,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 500000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 18,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 500000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.bancas
  ALTER COLUMN comision_animalitos SET DEFAULT 10,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 20000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 10,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 20000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.listeros
  ALTER COLUMN comision_animalitos SET DEFAULT 5,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 10000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 5,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 10000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.agencias
  ALTER COLUMN comision_animalitos SET DEFAULT 15,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 5000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 15,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 5000,
  ALTER COLUMN cupo_triples SET NOT NULL;

-- 2. Actualizar mhplay_format_node para exponer los 4 campos por tipo de juego
CREATE OR REPLACE FUNCTION public.mhplay_format_node(p_u public.usuarios)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_u.id,
    'code', p_u.codigo,
    'name', p_u.nombre,
    'role', p_u.rol,
    'parent_id', p_u.padre_id,
    'parent_name', (SELECT p.nombre FROM public.usuarios p WHERE p.id = p_u.padre_id),
    'username', p_u.usuario,
    'commission_pct', p_u.comision_pct::float8,
    'max_bet_limit', p_u.tope_jugada::float8,
    'comision_animalitos', p_u.comision_animalitos::float8,
    'cupo_animalitos', p_u.cupo_animalitos::float8,
    'comision_triples', p_u.comision_triples::float8,
    'cupo_triples', p_u.cupo_triples::float8,
    'active', CASE WHEN p_u.activo THEN 1 ELSE 0 END,
    'device_id', p_u.device_id,
    'locked_at', to_char(p_u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
    'razon_social', p_u.razon_social,
    'rif', p_u.rif,
    'direccion_fiscal', p_u.direccion_fiscal,
    'telefono_contacto', p_u.telefono_contacto,
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

-- 3. Actualizar mhplay_clamp_descendant_rules para mantener consistentes ambos tipos de juego
CREATE OR REPLACE FUNCTION public.mhplay_clamp_descendant_rules(
  p_parent_node_id BIGINT,
  p_producto_id BIGINT,
  p_moneda TEXT,
  p_monto_maximo NUMERIC,
  p_porcentaje NUMERIC,
  p_participa NUMERIC,
  p_actor_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_max NUMERIC := ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1)), 2);
  v_pct NUMERIC := ROUND(GREATEST(0, COALESCE(p_porcentaje, 0)), 2);
  v_part NUMERIC := ROUND(GREATEST(0, COALESCE(p_participa, 0)), 2);
  v_prod_set TEXT;
  v_count INTEGER := 0;
BEGIN
  UPDATE public.topes_jugada tj
  SET
    monto_maximo = LEAST(tj.monto_maximo, v_max),
    porcentaje = LEAST(COALESCE(tj.porcentaje, 0), v_pct),
    participa = LEAST(COALESCE(tj.participa, 0), v_part),
    creado_por_id = p_actor_id
  FROM public.usuarios c
  WHERE c.id = tj.nodo_id
    AND tj.activo = TRUE
    AND tj.numero_animal IS NULL
    AND tj.producto_id IS NOT DISTINCT FROM p_producto_id
    AND COALESCE(tj.moneda, 'BOLIVARES') = v_moneda
    AND (
      (p_parent_node_id IS NULL AND c.rol IN ('banca', 'listero', 'agencia'))
      OR (p_parent_node_id IS NOT NULL AND c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
    )
    AND (
      tj.monto_maximo > v_max
      OR COALESCE(tj.porcentaje, 0) > v_pct
      OR COALESCE(tj.participa, 0) > v_part
    );

  GET DIAGNOSTICS v_count = ROW_COUNT;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
  END IF;

  IF v_prod_set = 'triple_1000' THEN
    UPDATE public.usuarios c
    SET
      comision_triples = LEAST(c.comision_triples, v_pct),
      cupo_triples = LEAST(c.cupo_triples, v_max),
      tope_jugada = GREATEST(c.cupo_animalitos, LEAST(c.cupo_triples, v_max))
    WHERE c.rol IN ('banca', 'listero', 'agencia')
      AND (
        p_parent_node_id IS NULL
        OR (c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
      )
      AND (c.comision_triples > v_pct OR c.cupo_triples > v_max);
  ELSE
    UPDATE public.usuarios c
    SET
      comision_animalitos = LEAST(c.comision_animalitos, v_pct),
      cupo_animalitos = LEAST(c.cupo_animalitos, v_max),
      comision_pct = LEAST(c.comision_pct, v_pct),
      tope_jugada = GREATEST(LEAST(c.cupo_animalitos, v_max), CASE WHEN v_prod_set IS NULL THEN LEAST(c.cupo_triples, v_max) ELSE c.cupo_triples END)
    WHERE c.rol IN ('banca', 'listero', 'agencia')
      AND (
        p_parent_node_id IS NULL
        OR (c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
      )
      AND (c.comision_animalitos > v_pct OR c.cupo_animalitos > v_max OR c.comision_pct > v_pct);
  END IF;

  UPDATE public.bancas b
  SET
    comision_pct = u.comision_pct,
    limite_riesgo = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE b.usuario_id = u.id
    AND u.rol = 'banca'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.listeros l
  SET
    comision_pct = u.comision_pct,
    limite_riesgo = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE l.usuario_id = u.id
    AND u.rol = 'listero'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.agencias a
  SET
    comision_pct = u.comision_pct,
    tope_jugada = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE a.usuario_id = u.id
    AND u.rol = 'agencia'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  RETURN v_count;
END;
$$;

-- 4. Helper para propagar automáticamente los valores base de Animalitos y Triples a topes_jugada
CREATE OR REPLACE FUNCTION public.mhplay_propagate_entity_game_type_defaults(
  p_node_id BIGINT,
  p_actor_id BIGINT,
  p_comision_animalitos NUMERIC,
  p_cupo_animalitos NUMERIC,
  p_comision_triples NUMERIC,
  p_cupo_triples NUMERIC
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_prod RECORD;
  v_moneda TEXT;
  v_pct NUMERIC;
  v_cupo NUMERIC;
  v_existing RECORD;
  v_part NUMERIC;
  v_node_rol TEXT;
  v_count INTEGER := 0;
BEGIN
  IF p_node_id IS NULL THEN
    RETURN 0;
  END IF;

  SELECT rol INTO v_node_rol FROM public.usuarios WHERE id = p_node_id;

  FOR v_prod IN
    SELECT id, conjunto_animales
    FROM public.loterias_sorteos
    WHERE activo = TRUE
  LOOP
    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_pct := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_triples, 0))), 2);
      v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_triples, 5000)), 2);
    ELSE
      v_pct := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_animalitos, 0))), 2);
      v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_animalitos, 5000)), 2);
    END IF;

    FOREACH v_moneda IN ARRAY ARRAY['BOLIVARES', 'DOLARES'] LOOP
      SELECT * INTO v_existing
      FROM public.topes_jugada
      WHERE nodo_id = p_node_id
        AND producto_id = v_prod.id
        AND moneda IS NOT DISTINCT FROM v_moneda
        AND numero_animal IS NULL
      LIMIT 1;

      IF v_existing.id IS NOT NULL THEN
        v_part := LEAST(COALESCE(v_existing.participa, 0), GREATEST(0, 100 - v_pct));
        UPDATE public.topes_jugada
        SET
          porcentaje = v_pct,
          participa = v_part,
          monto_maximo = v_cupo,
          activo = TRUE,
          creado_por_id = p_actor_id
        WHERE id = v_existing.id;
      ELSE
        v_part := 0;
        INSERT INTO public.topes_jugada (
          nodo_id, producto_id, numero_animal, moneda,
          porcentaje, participa, limite_minimo, venta_fraccion,
          monto_maximo, limite_tiempo, limite_final, limite_terminal,
          activo, creado_por_id
        )
        VALUES (
          p_node_id, v_prod.id, NULL, v_moneda,
          v_pct, v_part, 0, 0,
          v_cupo, 0, 0, 0,
          TRUE, p_actor_id
        );
      END IF;

      v_count := v_count + 1;

      IF v_node_rol IN ('superbanca', 'banca', 'listero') THEN
        PERFORM public.mhplay_clamp_descendant_rules(
          p_node_id,
          v_prod.id,
          v_moneda,
          v_cupo,
          v_pct,
          100,
          p_actor_id
        );
      END IF;
    END LOOP;
  END LOOP;

  RETURN v_count;
END;
$$;

-- 5. Actualizar mhplay_sync_node_base_commission_and_limit para alinear también Animalitos y Triples
DROP FUNCTION IF EXISTS public.mhplay_sync_node_base_commission_and_limit(BIGINT, NUMERIC, NUMERIC);
CREATE OR REPLACE FUNCTION public.mhplay_sync_node_base_commission_and_limit(
  p_node_id BIGINT,
  p_commission_pct NUMERIC,
  p_max_bet_limit NUMERIC,
  p_game_scope TEXT DEFAULT 'ALL'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_updated public.usuarios;
  v_pct NUMERIC := CASE
    WHEN p_commission_pct IS NULL THEN NULL
    ELSE ROUND(GREATEST(0, LEAST(100, p_commission_pct)), 2)
  END;
  v_max NUMERIC := CASE
    WHEN p_max_bet_limit IS NULL THEN NULL
    ELSE ROUND(GREATEST(1, p_max_bet_limit), 2)
  END;
  v_scope TEXT := UPPER(COALESCE(p_game_scope, 'ALL'));
BEGIN
  IF p_node_id IS NULL THEN
    RETURN;
  END IF;

  UPDATE public.usuarios
  SET
    comision_animalitos = CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_pct, comision_animalitos) ELSE comision_animalitos END,
    cupo_animalitos = CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_max, cupo_animalitos) ELSE cupo_animalitos END,
    comision_triples = CASE WHEN v_scope IN ('ALL', 'TRIPLE') THEN COALESCE(v_pct, comision_triples) ELSE comision_triples END,
    cupo_triples = CASE WHEN v_scope IN ('ALL', 'TRIPLE') THEN COALESCE(v_max, cupo_triples) ELSE cupo_triples END,
    comision_pct = CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_pct, comision_pct) ELSE comision_pct END,
    tope_jugada = GREATEST(
      CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_max, cupo_animalitos) ELSE cupo_animalitos END,
      CASE WHEN v_scope IN ('ALL', 'TRIPLE') THEN COALESCE(v_max, cupo_triples) ELSE cupo_triples END
    )
  WHERE id = p_node_id
    AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
  RETURNING * INTO v_updated;

  IF v_updated.id IS NULL THEN
    RETURN;
  END IF;

  IF v_updated.rol = 'superbanca' THEN
    UPDATE public.superbancas
    SET
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'banca' THEN
    UPDATE public.bancas
    SET
      comision_pct = v_updated.comision_pct,
      limite_riesgo = v_updated.tope_jugada,
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'listero' THEN
    UPDATE public.listeros
    SET
      comision_pct = v_updated.comision_pct,
      limite_riesgo = v_updated.tope_jugada,
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'agencia' THEN
    UPDATE public.agencias
    SET
      comision_pct = v_updated.comision_pct,
      tope_jugada = v_updated.tope_jugada,
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  END IF;
END;
$$;

-- Actualizar mhplay_bulk_upsert_corporate_config para detectar si solo se guardó Animalitos, Triples o ambos
CREATE OR REPLACE FUNCTION public.mhplay_bulk_upsert_corporate_config(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_product_ids BIGINT[] DEFAULT NULL,
  p_monedas TEXT[] DEFAULT ARRAY['BOLIVARES', 'DOLARES'],
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_monto_maximo NUMERIC DEFAULT 500000,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0,
  p_cascade_children BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_target_ids BIGINT[];
  v_prod_ids BIGINT[];
  v_monedas TEXT[];
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_node_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_row_id BIGINT;
  v_has_animal BOOLEAN := FALSE;
  v_has_triple BOOLEAN := FALSE;
  v_scope TEXT := 'ALL';
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF p_product_ids IS NOT NULL AND COALESCE(array_length(p_product_ids, 1), 0) > 0 THEN
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE id = ANY(p_product_ids);
  ELSE
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE activo = TRUE;
  END IF;

  IF COALESCE(array_length(v_prod_ids, 1), 0) = 0 THEN
    RAISE EXCEPTION 'No hay productos activos seleccionados para actualizar.' USING ERRCODE = 'P0001';
  END IF;

  SELECT
    BOOL_OR(conjunto_animales <> 'triple_1000'),
    BOOL_OR(conjunto_animales = 'triple_1000')
  INTO v_has_animal, v_has_triple
  FROM public.loterias_sorteos
  WHERE id = ANY(v_prod_ids);

  IF v_has_animal AND NOT v_has_triple THEN
    v_scope := 'ANIMAL';
  ELSIF v_has_triple AND NOT v_has_animal THEN
    v_scope := 'TRIPLE';
  ELSE
    v_scope := 'ALL';
  END IF;

  SELECT array_agg(DISTINCT UPPER(m)) INTO v_monedas
  FROM unnest(COALESCE(p_monedas, ARRAY['BOLIVARES', 'DOLARES'])) AS m
  WHERE UPPER(m) IN ('BOLIVARES', 'DOLARES');

  IF COALESCE(array_length(v_monedas, 1), 0) = 0 THEN
    v_monedas := ARRAY['BOLIVARES'];
  END IF;

  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      PERFORM public.mhplay_validate_corporate_candado(
        v_target_id,
        v_prod_id,
        NULL,
        v_moneda,
        p_monto_maximo,
        p_porcentaje,
        p_participa,
        p_limite_minimo,
        p_venta_fraccion,
        p_limite_tiempo,
        p_limite_final,
        p_limite_terminal,
        TRUE
      );
    END LOOP;
  END LOOP;

  IF COALESCE(p_cascade_children, FALSE) THEN
    IF v_target_id IS NULL THEN
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.rol IN ('banca', 'listero', 'agencia')
        AND u.activo = TRUE;
    ELSE
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.id <> v_target_id
        AND u.activo = TRUE
        AND public.mhplay_in_subtree(v_target_id, u.id);
    END IF;
  END IF;

  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      v_row_id := NULL;
      UPDATE public.topes_jugada
      SET
        monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
        porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
        participa = ROUND(COALESCE(p_participa, 0), 2),
        limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
        venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
        limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
        limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
        limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
        activo = TRUE,
        creado_por_id = v_me.id
      WHERE nodo_id IS NOT DISTINCT FROM v_target_id
        AND producto_id = v_prod_id
        AND moneda IS NOT DISTINCT FROM v_moneda
        AND numero_animal IS NULL
      RETURNING id INTO v_row_id;

      IF v_row_id IS NULL THEN
        INSERT INTO public.topes_jugada (
          nodo_id, producto_id, numero_animal, moneda,
          porcentaje, participa, limite_minimo, venta_fraccion,
          monto_maximo, limite_tiempo, limite_final, limite_terminal,
          activo, creado_por_id
        )
        VALUES (
          v_target_id, v_prod_id, NULL, v_moneda,
          ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
          ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
          ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
          ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
          TRUE, v_me.id
        );
      END IF;
      v_updated_count := v_updated_count + 1;

      IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
        FOREACH v_node_id IN ARRAY v_target_ids LOOP
          v_row_id := NULL;
          UPDATE public.topes_jugada
          SET
            monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
            porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
            participa = ROUND(COALESCE(p_participa, 0), 2),
            limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
            venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
            limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
            limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
            limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
            activo = TRUE,
            creado_por_id = v_me.id
          WHERE nodo_id = v_node_id
            AND producto_id = v_prod_id
            AND moneda IS NOT DISTINCT FROM v_moneda
            AND numero_animal IS NULL
          RETURNING id INTO v_row_id;

          IF v_row_id IS NULL THEN
            INSERT INTO public.topes_jugada (
              nodo_id, producto_id, numero_animal, moneda,
              porcentaje, participa, limite_minimo, venta_fraccion,
              monto_maximo, limite_tiempo, limite_final, limite_terminal,
              activo, creado_por_id
            )
            VALUES (
              v_node_id, v_prod_id, NULL, v_moneda,
              ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
              ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
              ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
              ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
              TRUE, v_me.id
            );
          END IF;
          v_updated_count := v_updated_count + 1;
        END LOOP;
      ELSE
        v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
          v_target_id,
          v_prod_id,
          v_moneda,
          p_monto_maximo,
          p_porcentaje,
          p_participa,
          v_me.id
        );
      END IF;
    END LOOP;
  END LOOP;

  IF v_target_id IS NOT NULL THEN
    PERFORM public.mhplay_sync_node_base_commission_and_limit(
      v_target_id,
      p_porcentaje,
      p_monto_maximo,
      v_scope
    );
  END IF;

  IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
    FOREACH v_node_id IN ARRAY v_target_ids LOOP
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_node_id,
        p_porcentaje,
        p_monto_maximo,
        v_scope
      );
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', ROUND(GREATEST(0, LEAST(100, COALESCE(p_porcentaje, 0))), 2),
    'synced_max_bet_limit', ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_batch_save_corporate_rows(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_rows JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_item JSONB;
  v_prod_id BIGINT;
  v_prod_set TEXT;
  v_moneda TEXT;
  v_porcentaje NUMERIC;
  v_participa NUMERIC;
  v_min NUMERIC;
  v_frac NUMERIC;
  v_max NUMERIC;
  v_tiempo NUMERIC;
  v_final NUMERIC;
  v_term NUMERIC;
  v_row_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_ani_cnt INTEGER := 0;
  v_ani_pct NUMERIC := 0;
  v_ani_max NUMERIC := 0;
  v_tri_cnt INTEGER := 0;
  v_tri_pct NUMERIC := 0;
  v_tri_max NUMERIC := 0;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF jsonb_typeof(COALESCE(p_rows, '[]'::jsonb)) <> 'array' OR jsonb_array_length(COALESCE(p_rows, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'No hay cambios pendientes para guardar.' USING ERRCODE = 'P0001';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_prod_id := (v_item->>'producto_id')::BIGINT;
    v_moneda := UPPER(COALESCE(NULLIF(TRIM(v_item->>'moneda'), ''), 'BOLIVARES'));
    v_porcentaje := COALESCE((v_item->>'porcentaje')::NUMERIC, 0);
    v_participa := COALESCE((v_item->>'participa')::NUMERIC, 0);
    v_min := COALESCE((v_item->>'limite_minimo')::NUMERIC, 0);
    v_frac := COALESCE((v_item->>'venta_fraccion')::NUMERIC, 0);
    v_max := COALESCE((v_item->>'monto_maximo')::NUMERIC, 1000);
    v_tiempo := COALESCE((v_item->>'limite_tiempo')::NUMERIC, 0);
    v_final := COALESCE((v_item->>'limite_final')::NUMERIC, 0);
    v_term := COALESCE((v_item->>'limite_terminal')::NUMERIC, 0);

    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = v_prod_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'Producto ID % no encontrado.', v_prod_id USING ERRCODE = 'P0001';
    END IF;

    PERFORM public.mhplay_validate_corporate_candado(
      v_target_id,
      v_prod_id,
      NULL,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_min,
      v_frac,
      v_tiempo,
      v_final,
      v_term,
      TRUE
    );

    v_row_id := NULL;
    UPDATE public.topes_jugada
    SET
      monto_maximo = ROUND(GREATEST(1, v_max), 2),
      porcentaje = ROUND(v_porcentaje, 2),
      participa = ROUND(v_participa, 2),
      limite_minimo = ROUND(v_min, 2),
      venta_fraccion = ROUND(v_frac, 2),
      limite_tiempo = ROUND(v_tiempo, 2),
      limite_final = ROUND(v_final, 2),
      limite_terminal = ROUND(v_term, 2),
      activo = TRUE,
      creado_por_id = v_me.id
    WHERE nodo_id IS NOT DISTINCT FROM v_target_id
      AND producto_id = v_prod_id
      AND moneda IS NOT DISTINCT FROM v_moneda
      AND numero_animal IS NULL
    RETURNING id INTO v_row_id;

    IF v_row_id IS NULL THEN
      INSERT INTO public.topes_jugada (
        nodo_id, producto_id, numero_animal, moneda,
        porcentaje, participa, limite_minimo, venta_fraccion,
        monto_maximo, limite_tiempo, limite_final, limite_terminal,
        activo, creado_por_id
      )
      VALUES (
        v_target_id, v_prod_id, NULL, v_moneda,
        ROUND(v_porcentaje, 2), ROUND(v_participa, 2),
        ROUND(v_min, 2), ROUND(v_frac, 2),
        ROUND(GREATEST(1, v_max), 2), ROUND(v_tiempo, 2),
        ROUND(v_final, 2), ROUND(v_term, 2),
        TRUE, v_me.id
      );
    END IF;

    v_updated_count := v_updated_count + 1;
    IF v_prod_set = 'triple_1000' THEN
      v_tri_cnt := v_tri_cnt + 1;
      v_tri_pct := v_tri_pct + ROUND(v_porcentaje, 2);
      v_tri_max := v_tri_max + ROUND(GREATEST(1, v_max), 2);
    ELSE
      v_ani_cnt := v_ani_cnt + 1;
      v_ani_pct := v_ani_pct + ROUND(v_porcentaje, 2);
      v_ani_max := v_ani_max + ROUND(GREATEST(1, v_max), 2);
    END IF;

    v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
      v_target_id,
      v_prod_id,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_me.id
    );
  END LOOP;

  IF v_target_id IS NOT NULL THEN
    IF v_ani_cnt > 0 THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_target_id,
        ROUND(v_ani_pct / v_ani_cnt, 2),
        ROUND(v_ani_max / v_ani_cnt, 2),
        'ANIMAL'
      );
    END IF;
    IF v_tri_cnt > 0 THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_target_id,
        ROUND(v_tri_pct / v_tri_cnt, 2),
        ROUND(v_tri_max / v_tri_cnt, 2),
        'TRIPLE'
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', CASE WHEN v_ani_cnt > 0 THEN ROUND(v_ani_pct / v_ani_cnt, 2) WHEN v_tri_cnt > 0 THEN ROUND(v_tri_pct / v_tri_cnt, 2) ELSE NULL END,
    'synced_max_bet_limit', CASE WHEN v_ani_cnt > 0 THEN ROUND(v_ani_max / v_ani_cnt, 2) WHEN v_tri_cnt > 0 THEN ROUND(v_tri_max / v_tri_cnt, 2) ELSE NULL END
  );
END;
$$;

-- 6. Actualizar mhplay_create_node con separación Animalitos/Triples + propagación a topes_jugada
DROP FUNCTION IF EXISTS public.mhplay_create_node(TEXT, TEXT, BIGINT, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_create_node(
  p_name TEXT,
  p_role TEXT,
  p_parent_id BIGINT,
  p_username TEXT,
  p_password TEXT,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT NULL,
  p_cupo_animalitos NUMERIC DEFAULT NULL,
  p_comision_triples NUMERIC DEFAULT NULL,
  p_cupo_triples NUMERIC DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_parent public.usuarios;
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_razon TEXT := NULLIF(LEFT(TRIM(COALESCE(p_razon_social, '')), 120), '');
  v_rif TEXT := NULLIF(LEFT(UPPER(TRIM(COALESCE(p_rif, ''))), 40), '');
  v_dir TEXT := NULLIF(LEFT(TRIM(COALESCE(p_direccion_fiscal, '')), 240), '');
  v_tel TEXT := NULLIF(LEFT(TRIM(COALESCE(p_telefono_contacto, '')), 40), '');
  v_com_ani NUMERIC := ROUND(COALESCE(p_comision_animalitos, p_commission_pct, 15), 2);
  v_cupo_ani NUMERIC := ROUND(COALESCE(p_cupo_animalitos, p_max_bet_limit, 5000), 2);
  v_com_tri NUMERIC := ROUND(COALESCE(p_comision_triples, p_commission_pct, 15), 2);
  v_cupo_tri NUMERIC := ROUND(COALESCE(p_cupo_triples, p_max_bet_limit, 5000), 2);
  v_prefix TEXT;
  v_code TEXT;
  v_hash TEXT;
  v_new public.usuarios;
  v_banca_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Sin permisos para crear cuentas.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_crear_nodos') THEN
    RAISE EXCEPTION 'La creación de cuentas en la red fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_role NOT IN ('banca', 'listero', 'agencia') THEN
    RAISE EXCEPTION 'Rol destino inválido.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'banca' AND p_role = 'banca' THEN
    RAISE EXCEPTION 'No tienes permisos para crear Bancas.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'listero' AND p_role <> 'agencia' THEN
    RAISE EXCEPTION 'Un Listero solo puede crear Agencias / Taquillas.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre comercial válido.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
    RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
  END IF;
  IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
    RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_parent_id) THEN
    RAISE EXCEPTION 'No puedes asignar cuentas fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_parent
  FROM public.usuarios
  WHERE id = p_parent_id AND activo = TRUE AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_parent.id IS NULL THEN
    RAISE EXCEPTION 'El superior seleccionado no existe o está suspendido.' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_prefix := CASE p_role WHEN 'banca' THEN 'BN' WHEN 'listero' THEN 'LS' ELSE 'AG' END;
  v_code := v_prefix || '-' || UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash,
    comision_pct, tope_jugada,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    activo, razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_code, v_name, p_role, v_parent.id, v_user, v_hash,
    v_com_ani, GREATEST(v_cupo_ani, v_cupo_tri),
    v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
    TRUE, v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_new;

  IF p_role = 'banca' THEN
    INSERT INTO public.bancas (
      usuario_id, superbanca_id, nombre, comision_pct, limite_riesgo,
      comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
      v_razon, v_rif, v_dir, v_tel
    );
  ELSIF p_role = 'listero' THEN
    INSERT INTO public.listeros (
      usuario_id, banca_id, nombre, comision_pct, limite_riesgo,
      comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
      v_razon, v_rif, v_dir, v_tel
    );
  ELSIF p_role = 'agencia' THEN
    v_banca_id := v_parent.padre_id;
    INSERT INTO public.agencias (
      usuario_id, listero_id, banca_id, nombre, comision_pct, tope_jugada,
      comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_banca_id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
      v_razon, v_rif, v_dir, v_tel
    );
    INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
    VALUES (v_new.id, UPPER(v_new.nombre), 'Taquilla Oficial de Animalitos')
    ON CONFLICT (nodo_id) DO NOTHING;
  END IF;

  PERFORM public.mhplay_propagate_entity_game_type_defaults(
    v_new.id,
    v_me.id,
    v_com_ani,
    v_cupo_ani,
    v_com_tri,
    v_cupo_tri
  );

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_new));
END;
$$;

-- 7. Actualizar mhplay_update_node con separación Animalitos/Triples + propagación a topes_jugada
DROP FUNCTION IF EXISTS public.mhplay_update_node(BIGINT, TEXT, NUMERIC, NUMERIC, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_update_node(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT NULL,
  p_cupo_animalitos NUMERIC DEFAULT NULL,
  p_comision_triples NUMERIC DEFAULT NULL,
  p_cupo_triples NUMERIC DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_hash TEXT;
  v_razon TEXT;
  v_rif TEXT;
  v_dir TEXT;
  v_tel TEXT;
  v_has_game_config BOOLEAN := FALSE;
  v_com_ani NUMERIC;
  v_cupo_ani NUMERIC;
  v_com_tri NUMERIC;
  v_cupo_tri NUMERIC;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Sin permisos administrativos de modificación.' USING ERRCODE = 'P0001';
  END IF;
  IF p_id = v_me.id THEN
    RAISE EXCEPTION 'No puedes modificar tu propia cuenta desde aquí.' USING ERRCODE = 'P0001';
  END IF;
  IF p_active IS NOT NULL AND NOT public.mhplay_has_permission(v_me.rol, 'act_suspender_nodos') THEN
    RAISE EXCEPTION 'La suspensión o reactivación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_id) THEN
    RAISE EXCEPTION 'Nodo fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_id AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Cuenta no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  v_has_game_config :=
    p_comision_animalitos IS NOT NULL
    OR p_cupo_animalitos IS NOT NULL
    OR p_comision_triples IS NOT NULL
    OR p_cupo_triples IS NOT NULL
    OR p_commission_pct IS NOT NULL
    OR p_max_bet_limit IS NOT NULL;

  v_com_ani := ROUND(COALESCE(p_comision_animalitos, p_commission_pct, v_target.comision_animalitos), 2);
  v_cupo_ani := ROUND(COALESCE(p_cupo_animalitos, p_max_bet_limit, v_target.cupo_animalitos), 2);
  v_com_tri := ROUND(COALESCE(p_comision_triples, p_commission_pct, v_target.comision_triples), 2);
  v_cupo_tri := ROUND(COALESCE(p_cupo_triples, p_max_bet_limit, v_target.cupo_triples), 2);

  IF v_has_game_config THEN
    IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
      RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
    END IF;
    IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
      RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_razon := CASE WHEN p_razon_social IS NULL THEN v_target.razon_social ELSE NULLIF(LEFT(TRIM(p_razon_social), 120), '') END;
  v_rif   := CASE WHEN p_rif IS NULL THEN v_target.rif ELSE NULLIF(LEFT(UPPER(TRIM(p_rif)), 40), '') END;
  v_dir   := CASE WHEN p_direccion_fiscal IS NULL THEN v_target.direccion_fiscal ELSE NULLIF(LEFT(TRIM(p_direccion_fiscal), 240), '') END;
  v_tel   := CASE WHEN p_telefono_contacto IS NULL THEN v_target.telefono_contacto ELSE NULLIF(LEFT(TRIM(p_telefono_contacto), 40), '') END;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    comision_pct = CASE WHEN v_has_game_config THEN v_com_ani ELSE v_target.comision_pct END,
    tope_jugada = CASE WHEN v_has_game_config THEN GREATEST(v_cupo_ani, v_cupo_tri) ELSE v_target.tope_jugada END,
    comision_animalitos = v_com_ani,
    cupo_animalitos = v_cupo_ani,
    comision_triples = v_com_tri,
    cupo_triples = v_cupo_tri,
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash,
    razon_social = v_razon,
    rif = v_rif,
    direccion_fiscal = v_dir,
    telefono_contacto = v_tel
  WHERE id = p_id
  RETURNING * INTO v_updated;

  UPDATE public.superbancas
  SET nombre = v_updated.nombre, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.bancas
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.listeros
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.agencias
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, tope_jugada = v_updated.tope_jugada, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  IF v_has_game_config THEN
    PERFORM public.mhplay_propagate_entity_game_type_defaults(
      v_updated.id,
      v_me.id,
      v_updated.comision_animalitos,
      v_updated.cupo_animalitos,
      v_updated.comision_triples,
      v_updated.cupo_triples
    );
  END IF;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_id;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_updated));
END;
$$;

-- 8. Actualizar Módulo Máster Superbancas (get / create / update) con Animalitos & Triples
CREATE OR REPLACE FUNCTION public.mhplay_master_get_superbancas()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'superbancas', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', COALESCE(sb.id, u.id),
          'usuario_id', u.id,
          'code', COALESCE(sb.codigo, u.codigo),
          'name', COALESCE(sb.nombre, u.nombre),
          'username', u.usuario,
          'credit_limit', COALESCE(sb.limite_credito_global, u.tope_jugada)::float8,
          'currency', COALESCE(sb.moneda_defecto, 'Bs.'),
          'active', u.activo,
          'comision_animalitos', COALESCE(sb.comision_animalitos, u.comision_animalitos, 18)::float8,
          'cupo_animalitos', COALESCE(sb.cupo_animalitos, u.cupo_animalitos, 500000)::float8,
          'comision_triples', COALESCE(sb.comision_triples, u.comision_triples, 18)::float8,
          'cupo_triples', COALESCE(sb.cupo_triples, u.cupo_triples, 500000)::float8,
          'razon_social', COALESCE(u.razon_social, sb.razon_social),
          'rif', COALESCE(u.rif, sb.rif),
          'direccion_fiscal', COALESCE(u.direccion_fiscal, sb.direccion_fiscal),
          'telefono_contacto', COALESCE(u.telefono_contacto, sb.telefono_contacto),
          'bancas_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'banca' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'listeros_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'listero' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'agencias_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'created_at', to_char(u.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
      WHERE u.rol = 'superbanca'
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_master_create_superbanca(TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_master_create_superbanca(
  p_name TEXT,
  p_code TEXT,
  p_username TEXT,
  p_password TEXT,
  p_credit_limit NUMERIC DEFAULT 50000,
  p_currency TEXT DEFAULT 'Bs.',
  p_active BOOLEAN DEFAULT TRUE,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT 18,
  p_cupo_animalitos NUMERIC DEFAULT 500000,
  p_comision_triples NUMERIC DEFAULT 18,
  p_cupo_triples NUMERIC DEFAULT 500000
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9_-]', '', 'g'), 20);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_curr TEXT := LEFT(COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), 10);
  v_limit NUMERIC := ROUND(GREATEST(1, COALESCE(p_credit_limit, 50000)), 2);
  v_active BOOLEAN := COALESCE(p_active, TRUE);
  v_com_ani NUMERIC := ROUND(COALESCE(p_comision_animalitos, 18), 2);
  v_cupo_ani NUMERIC := ROUND(COALESCE(p_cupo_animalitos, 500000), 2);
  v_com_tri NUMERIC := ROUND(COALESCE(p_comision_triples, 18), 2);
  v_cupo_tri NUMERIC := ROUND(COALESCE(p_cupo_triples, 500000), 2);
  v_razon TEXT := NULLIF(LEFT(TRIM(COALESCE(p_razon_social, '')), 120), '');
  v_rif TEXT := NULLIF(LEFT(UPPER(TRIM(COALESCE(p_rif, ''))), 40), '');
  v_dir TEXT := NULLIF(LEFT(TRIM(COALESCE(p_direccion_fiscal, '')), 240), '');
  v_tel TEXT := NULLIF(LEFT(TRIM(COALESCE(p_telefono_contacto, '')), 40), '');
  v_hash TEXT;
  v_new public.usuarios;
  v_sb public.superbancas;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para la Superbanca.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código único válido (ej. SB-02).' USING ERRCODE = 'P0001';
  END IF;
  IF v_user !~ '^[a-z0-9._-]{3,40}$' THEN
    RAISE EXCEPTION 'El usuario administrador debe tener entre 3 y 40 caracteres alfanuméricos.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
    RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
  END IF;
  IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
    RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE codigo = v_code) OR EXISTS (SELECT 1 FROM public.superbancas WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe una entidad con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash,
    comision_pct, tope_jugada,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    activo, razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_code, v_name, 'superbanca', NULL, v_user, v_hash,
    v_com_ani, v_limit,
    v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
    v_active, v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_new;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_new.id, v_code, v_name, v_limit, v_curr, v_active, v_me.id,
    v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
    v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_sb;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_new.id, UPPER(v_name), 'Superbanca · Red de Loterías')
  ON CONFLICT (nodo_id) DO NOTHING;

  PERFORM public.mhplay_propagate_entity_game_type_defaults(
    v_new.id,
    v_me.id,
    v_com_ani,
    v_cupo_ani,
    v_com_tri,
    v_cupo_tri
  );

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_new.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_new.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_new.activo,
      'comision_animalitos', v_sb.comision_animalitos::float8,
      'cupo_animalitos', v_sb.cupo_animalitos::float8,
      'comision_triples', v_sb.comision_triples::float8,
      'cupo_triples', v_sb.cupo_triples::float8,
      'razon_social', v_new.razon_social,
      'rif', v_new.rif,
      'direccion_fiscal', v_new.direccion_fiscal,
      'telefono_contacto', v_new.telefono_contacto,
      'bancas_count', 0,
      'listeros_count', 0,
      'agencias_count', 0,
      'created_at', to_char(v_new.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_master_update_superbanca(BIGINT, TEXT, NUMERIC, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_master_update_superbanca(
  p_usuario_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_credit_limit NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT NULL,
  p_cupo_animalitos NUMERIC DEFAULT NULL,
  p_comision_triples NUMERIC DEFAULT NULL,
  p_cupo_triples NUMERIC DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_sb public.superbancas;
  v_hash TEXT;
  v_razon TEXT;
  v_rif TEXT;
  v_dir TEXT;
  v_tel TEXT;
  v_has_game_config BOOLEAN := FALSE;
  v_com_ani NUMERIC;
  v_cupo_ani NUMERIC;
  v_com_tri NUMERIC;
  v_cupo_tri NUMERIC;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_usuario_id AND rol = 'superbanca';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  v_has_game_config :=
    p_comision_animalitos IS NOT NULL
    OR p_cupo_animalitos IS NOT NULL
    OR p_comision_triples IS NOT NULL
    OR p_cupo_triples IS NOT NULL;

  v_com_ani := ROUND(COALESCE(p_comision_animalitos, v_target.comision_animalitos), 2);
  v_cupo_ani := ROUND(COALESCE(p_cupo_animalitos, v_target.cupo_animalitos), 2);
  v_com_tri := ROUND(COALESCE(p_comision_triples, v_target.comision_triples), 2);
  v_cupo_tri := ROUND(COALESCE(p_cupo_triples, v_target.cupo_triples), 2);

  IF v_has_game_config THEN
    IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
      RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
    END IF;
    IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
      RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_razon := CASE WHEN p_razon_social IS NULL THEN v_target.razon_social ELSE NULLIF(LEFT(TRIM(p_razon_social), 120), '') END;
  v_rif   := CASE WHEN p_rif IS NULL THEN v_target.rif ELSE NULLIF(LEFT(UPPER(TRIM(p_rif)), 40), '') END;
  v_dir   := CASE WHEN p_direccion_fiscal IS NULL THEN v_target.direccion_fiscal ELSE NULLIF(LEFT(TRIM(p_direccion_fiscal), 240), '') END;
  v_tel   := CASE WHEN p_telefono_contacto IS NULL THEN v_target.telefono_contacto ELSE NULLIF(LEFT(TRIM(p_telefono_contacto), 40), '') END;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    tope_jugada = COALESCE(GREATEST(1, ROUND(p_credit_limit, 2)), v_target.tope_jugada),
    comision_pct = CASE WHEN v_has_game_config THEN v_com_ani ELSE v_target.comision_pct END,
    comision_animalitos = v_com_ani,
    cupo_animalitos = v_cupo_ani,
    comision_triples = v_com_tri,
    cupo_triples = v_cupo_tri,
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash,
    razon_social = v_razon,
    rif = v_rif,
    direccion_fiscal = v_dir,
    telefono_contacto = v_tel
  WHERE id = p_usuario_id
  RETURNING * INTO v_updated;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_updated.id, v_updated.codigo, v_updated.nombre, v_updated.tope_jugada,
    COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), 'Bs.'), v_updated.activo, v_me.id,
    v_updated.comision_animalitos, v_updated.cupo_animalitos, v_updated.comision_triples, v_updated.cupo_triples,
    v_updated.razon_social, v_updated.rif, v_updated.direccion_fiscal, v_updated.telefono_contacto
  )
  ON CONFLICT (usuario_id) DO UPDATE SET
    nombre = v_updated.nombre,
    limite_credito_global = v_updated.tope_jugada,
    moneda_defecto = COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), public.superbancas.moneda_defecto),
    comision_animalitos = v_updated.comision_animalitos,
    cupo_animalitos = v_updated.cupo_animalitos,
    comision_triples = v_updated.comision_triples,
    cupo_triples = v_updated.cupo_triples,
    activo = v_updated.activo,
    razon_social = v_updated.razon_social,
    rif = v_updated.rif,
    direccion_fiscal = v_updated.direccion_fiscal,
    telefono_contacto = v_updated.telefono_contacto,
    updated_at = NOW()
  RETURNING * INTO v_sb;

  IF v_has_game_config THEN
    PERFORM public.mhplay_propagate_entity_game_type_defaults(
      v_updated.id,
      v_me.id,
      v_updated.comision_animalitos,
      v_updated.cupo_animalitos,
      v_updated.comision_triples,
      v_updated.cupo_triples
    );
  END IF;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_usuario_id;
  END IF;

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_updated.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_updated.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_updated.activo,
      'comision_animalitos', v_sb.comision_animalitos::float8,
      'cupo_animalitos', v_sb.cupo_animalitos::float8,
      'comision_triples', v_sb.comision_triples::float8,
      'cupo_triples', v_sb.cupo_triples::float8,
      'razon_social', v_updated.razon_social,
      'rif', v_updated.rif,
      'direccion_fiscal', v_updated.direccion_fiscal,
      'telefono_contacto', v_updated.telefono_contacto,
      'bancas_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'banca' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'listeros_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'listero' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'agencias_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'created_at', to_char(v_updated.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 013_mhplay_tripletas_dynamic_products.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 013: Módulo de Venta de Tripletas y Arquitectura
-- Dinámica/Escalable de Productos y Tipos de Juego
-- ============================================================================

-- 1. Tabla dinámica de Tipos de Juego (Animalitos, Triples, Tripletas, Terminales, futuros...)
CREATE TABLE IF NOT EXISTS public.tipos_juego (
  id BIGSERIAL PRIMARY KEY,
  codigo TEXT NOT NULL UNIQUE,
  nombre TEXT NOT NULL,
  descripcion TEXT NOT NULL DEFAULT '',
  selecciones_por_jugada INTEGER NOT NULL DEFAULT 1 CHECK (selecciones_por_jugada BETWEEN 1 AND 10),
  orden_importa BOOLEAN NOT NULL DEFAULT FALSE,
  permite_repetidos BOOLEAN NOT NULL DEFAULT FALSE,
  formato_numero TEXT NOT NULL DEFAULT 'animalito_2d',
  conjunto_elementos TEXT NOT NULL DEFAULT 'standard_38',
  modo_evaluacion TEXT NOT NULL DEFAULT 'exacto',
  multiplicador_defecto NUMERIC(10, 2) NOT NULL DEFAULT 30,
  comision_base_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  cupo_base_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  es_sistema BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Seed inicial de tipos de juego (idempotente)
INSERT INTO public.tipos_juego (
  codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
  formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
  comision_base_pct, cupo_base_max, activo, es_sistema
)
VALUES
  (
    'ANIMALITOS',
    'Animalitos',
    'Apuesta directa de 1 figura o número por sorteo (0, 00, 01–36 / 01–75).',
    1, FALSE, FALSE, 'animalito_2d', 'standard_38', 'exacto', 30, 15, 5000, TRUE, TRUE
  ),
  (
    'TRIPLES',
    'Triples (000–999)',
    'Apuesta directa de 3 dígitos (000 a 999) por sorteo.',
    1, TRUE, FALSE, 'triple_3d', 'triple_1000', 'exacto', 600, 15, 5000, TRUE, TRUE
  ),
  (
    'TRIPLETAS',
    'Tripletas (3 Selecciones)',
    'Combinación de 3 números/animalitos distintos; gana cuando los 3 salen en los sorteos del día.',
    3, FALSE, FALSE, 'animalito_2d', 'standard_38', 'conjunto_sorteos_dia', 50, 15, 2000, TRUE, TRUE
  ),
  (
    'TERMINALES',
    'Terminales (00–99)',
    'Apuesta a los últimos 2 dígitos (00 a 99) del resultado ganador.',
    1, TRUE, FALSE, 'dos_digitos', 'terminal_100', 'terminal_2d', 60, 15, 5000, TRUE, TRUE
  )
ON CONFLICT (codigo) DO NOTHING;

-- 2. Relajar CHECK estático en loterias_sorteos y agregar columnas dinámicas por producto
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.loterias_sorteos'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%conjunto_animales%'
  LOOP
    EXECUTE format('ALTER TABLE public.loterias_sorteos DROP CONSTRAINT %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.loterias_sorteos
  ADD COLUMN IF NOT EXISTS tipo_juego_id BIGINT REFERENCES public.tipos_juego(id),
  ADD COLUMN IF NOT EXISTS selecciones_por_jugada INTEGER DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_base_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_base_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS producto_referencia_id BIGINT REFERENCES public.loterias_sorteos(id) ON DELETE SET NULL;

-- Backfill de tipo_juego_id y selecciones_por_jugada en productos existentes
UPDATE public.loterias_sorteos ls
SET
  tipo_juego_id = COALESCE(
    ls.tipo_juego_id,
    CASE
      WHEN ls.conjunto_animales = 'triple_1000' THEN (SELECT id FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1)
      ELSE (SELECT id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1)
    END
  ),
  selecciones_por_jugada = COALESCE(ls.selecciones_por_jugada, 1),
  cupo_base_max = COALESCE(NULLIF(ls.cupo_base_max, 0), ls.apuesta_max, 5000);

-- 3. Extender columnas opcionales de Tripletas en jerarquía (compatibles con 012)
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.superbancas
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.bancas
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.listeros
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.agencias
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

UPDATE public.usuarios
SET
  comision_tripletas = COALESCE(comision_tripletas, comision_animalitos, comision_pct, 15),
  cupo_tripletas = COALESCE(cupo_tripletas, LEAST(GREATEST(1, COALESCE(cupo_animalitos, tope_jugada, 2000)), 500000), 2000)
WHERE comision_tripletas IS NULL OR cupo_tripletas IS NULL;

-- 4. Extender public.apuestas para almacenar combinaciones estructuradas y aciertos parciales
ALTER TABLE public.apuestas
  ADD COLUMN IF NOT EXISTS tipo_juego_codigo TEXT NOT NULL DEFAULT 'ANIMALITOS',
  ADD COLUMN IF NOT EXISTS selecciones_json JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS aciertos_json JSONB NOT NULL DEFAULT '[]'::jsonb;

UPDATE public.apuestas a
SET
  tipo_juego_codigo = COALESCE(tj.codigo, 'ANIMALITOS'),
  selecciones_json = CASE
    WHEN jsonb_typeof(a.selecciones_json) = 'array' AND jsonb_array_length(a.selecciones_json) > 0 THEN a.selecciones_json
    ELSE jsonb_build_array(a.numero_animal)
  END
FROM public.loterias_sorteos ls
LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
WHERE a.producto_id = ls.id
  AND (a.selecciones_json = '[]'::jsonb OR a.tipo_juego_codigo = 'ANIMALITOS');

-- 5. Seed inicial de Productos de Tripletas vinculados a loterías base (idempotente)
DO $$
DECLARE
  v_trip_id BIGINT;
  v_la RECORD;
  v_gr RECORD;
  v_ga RECORD;
  v_std_animals JSONB;
  v_ext_animals JSONB;
BEGIN
  SELECT id INTO v_trip_id FROM public.tipos_juego WHERE codigo = 'TRIPLETAS' LIMIT 1;
  SELECT * INTO v_la FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  SELECT * INTO v_gr FROM public.loterias_sorteos WHERE codigo = 'GR' LIMIT 1;
  SELECT * INTO v_ga FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;

  v_std_animals := COALESCE(v_la.animales_json, v_gr.animales_json, '[]'::jsonb);
  v_ext_animals := COALESCE(v_ga.animales_json, v_std_animals, '[]'::jsonb);

  IF v_trip_id IS NOT NULL THEN
    IF v_la.id IS NOT NULL THEN
      INSERT INTO public.loterias_sorteos (
        codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
        minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
        tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
      )
      VALUES (
        'TLA', 'Tripleta Lotto Activo', 50, 'standard_38', v_std_animals,
        COALESCE(v_la.horarios_json, '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb),
        5, 1, 2000, COALESCE(v_la.moneda, 'Bs.'), TRUE, TRUE, FALSE,
        v_trip_id, 3, 15, 2000, v_la.id
      )
      ON CONFLICT (codigo) DO NOTHING;
    END IF;

    IF v_gr.id IS NOT NULL THEN
      INSERT INTO public.loterias_sorteos (
        codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
        minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
        tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
      )
      VALUES (
        'TGR', 'Tripleta La Granjita', 50, 'standard_38', v_std_animals,
        COALESCE(v_gr.horarios_json, '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb),
        5, 1, 2000, COALESCE(v_gr.moneda, 'Bs.'), TRUE, TRUE, FALSE,
        v_trip_id, 3, 15, 2000, v_gr.id
      )
      ON CONFLICT (codigo) DO NOTHING;
    END IF;

    IF v_ga.id IS NOT NULL THEN
      INSERT INTO public.loterias_sorteos (
        codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
        minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
        tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
      )
      VALUES (
        'TGA', 'Tripleta Guácharo Activo', 100, 'extended_77', v_ext_animals,
        COALESCE(v_ga.horarios_json, '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb),
        5, 1, 2000, COALESCE(v_ga.moneda, 'Bs.'), TRUE, TRUE, FALSE,
        v_trip_id, 3, 15, 2000, v_ga.id
      )
      ON CONFLICT (codigo) DO NOTHING;
    END IF;
  END IF;
END $$;

-- 6. Funciones auxiliares dinámicas de normalización y validación de combinaciones
CREATE OR REPLACE FUNCTION public.mhplay_normalize_token(
  p_raw TEXT,
  p_formato TEXT DEFAULT 'animalito_2d',
  p_conjunto TEXT DEFAULT 'standard_38'
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_num INTEGER;
BEGIN
  IF p_formato = 'triple_3d' OR p_conjunto = 'triple_1000' THEN
    IF v_t ~ '^\d{1,3}$' THEN
      v_num := v_t::INTEGER;
      IF v_num >= 0 AND v_num <= 999 THEN
        RETURN LPAD(v_num::TEXT, 3, '0');
      END IF;
    END IF;
    RETURN v_t;
  ELSIF p_formato = 'dos_digitos' OR p_conjunto = 'terminal_100' THEN
    IF v_t ~ '^\d{1,2}$' THEN
      v_num := v_t::INTEGER;
      IF v_num >= 0 AND v_num <= 99 THEN
        RETURN LPAD(v_num::TEXT, 2, '0');
      END IF;
    END IF;
    RETURN v_t;
  END IF;

  RETURN public.mhplay_normalize_animal(v_t);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_resolve_play_spec(
  p_prod public.loterias_sorteos,
  p_raw_number TEXT,
  p_raw_selections JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_tj public.tipos_juego;
  v_req_count INTEGER;
  v_formato TEXT;
  v_orden BOOLEAN;
  v_rep BOOLEAN;
  v_raw_tokens TEXT[] := ARRAY[]::TEXT[];
  v_norm_tokens TEXT[] := ARRAY[]::TEXT[];
  v_names TEXT[] := ARRAY[]::TEXT[];
  v_tok TEXT;
  v_norm TEXT;
  v_name TEXT;
  v_sorted TEXT[];
  v_idx INTEGER;
BEGIN
  IF p_prod.tipo_juego_id IS NOT NULL THEN
    SELECT * INTO v_tj FROM public.tipos_juego WHERE id = p_prod.tipo_juego_id;
  END IF;

  v_req_count := GREATEST(1, COALESCE(p_prod.selecciones_por_jugada, v_tj.selecciones_por_jugada, 1));
  v_formato := COALESCE(
    v_tj.formato_numero,
    CASE WHEN p_prod.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END
  );
  v_orden := COALESCE(v_tj.orden_importa, FALSE);
  v_rep := COALESCE(v_tj.permite_repetidos, FALSE);

  IF p_raw_selections IS NOT NULL AND jsonb_typeof(p_raw_selections) = 'array' AND jsonb_array_length(p_raw_selections) > 0 THEN
    SELECT ARRAY_AGG(TRIM(val)) INTO v_raw_tokens
    FROM jsonb_array_elements_text(p_raw_selections) AS val
    WHERE TRIM(val) <> '';
  ELSE
    SELECT ARRAY_AGG(tok) INTO v_raw_tokens
    FROM regexp_split_to_table(TRIM(COALESCE(p_raw_number, '')), '[-,\s|;/]+') AS tok
    WHERE TRIM(tok) <> '';
  END IF;

  v_raw_tokens := COALESCE(v_raw_tokens, ARRAY[]::TEXT[]);

  IF array_length(v_raw_tokens, 1) IS DISTINCT FROM v_req_count THEN
    RETURN jsonb_build_object(
      'valid', FALSE,
      'error', format('%s requiere exactamente %s selecciones por jugada.', p_prod.nombre, v_req_count),
      'normalized', TRIM(COALESCE(p_raw_number, '')),
      'selections', '[]'::jsonb,
      'display_name', '',
      'game_type_code', COALESCE(v_tj.codigo, 'ANIMALITOS')
    );
  END IF;

  FOREACH v_tok IN ARRAY v_raw_tokens LOOP
    v_norm := public.mhplay_normalize_token(v_tok, v_formato, p_prod.conjunto_animales);

    IF v_formato = 'triple_3d' THEN
      IF v_norm !~ '^\d{3}$' THEN
        RETURN jsonb_build_object(
          'valid', FALSE,
          'error', format('Número "%s" no válido para %s (debe ser 000 a 999).', v_tok, p_prod.nombre),
          'normalized', v_norm,
          'selections', '[]'::jsonb,
          'display_name', '',
          'game_type_code', COALESCE(v_tj.codigo, 'TRIPLES')
        );
      END IF;
      v_name := 'Triple ' || v_norm;
    ELSIF v_formato = 'dos_digitos' THEN
      IF v_norm !~ '^\d{2}$' THEN
        RETURN jsonb_build_object(
          'valid', FALSE,
          'error', format('Terminal "%s" no válido para %s (debe ser 00 a 99).', v_tok, p_prod.nombre),
          'normalized', v_norm,
          'selections', '[]'::jsonb,
          'display_name', '',
          'game_type_code', COALESCE(v_tj.codigo, 'TERMINALES')
        );
      END IF;
      v_name := 'Terminal ' || v_norm;
    ELSE
      IF jsonb_typeof(p_prod.animales_json) = 'array' AND jsonb_array_length(p_prod.animales_json) > 0 THEN
        SELECT a ->> 'name' INTO v_name
        FROM jsonb_array_elements(p_prod.animales_json) a
        WHERE a ->> 'number' = v_norm
        LIMIT 1;
        IF v_name IS NULL THEN
          RETURN jsonb_build_object(
            'valid', FALSE,
            'error', format('Número "%s" no válido para %s.', v_norm, p_prod.nombre),
            'normalized', v_norm,
            'selections', '[]'::jsonb,
            'display_name', '',
            'game_type_code', COALESCE(v_tj.codigo, 'ANIMALITOS')
          );
        END IF;
      ELSE
        IF v_norm = '' THEN
          RETURN jsonb_build_object(
            'valid', FALSE,
            'error', format('Selección vacía para %s.', p_prod.nombre),
            'normalized', '',
            'selections', '[]'::jsonb,
            'display_name', '',
            'game_type_code', COALESCE(v_tj.codigo, 'ANIMALITOS')
          );
        END IF;
        v_name := '#' || v_norm;
      END IF;
    END IF;

    IF NOT v_rep AND v_norm = ANY(v_norm_tokens) THEN
      RETURN jsonb_build_object(
        'valid', FALSE,
        'error', format('No se permiten números repetidos en %s (%s).', p_prod.nombre, v_norm),
        'normalized', v_norm,
        'selections', '[]'::jsonb,
        'display_name', '',
        'game_type_code', COALESCE(v_tj.codigo, 'TRIPLETAS')
      );
    END IF;

    v_norm_tokens := array_append(v_norm_tokens, v_norm);
  END LOOP;

  IF NOT v_orden AND v_req_count > 1 THEN
    SELECT ARRAY_AGG(x ORDER BY CASE WHEN x = '0' THEN -2 WHEN x = '00' THEN -1 WHEN x ~ '^\d+$' THEN x::INTEGER ELSE 999999 END, x)
    INTO v_sorted
    FROM unnest(v_norm_tokens) AS x;
    v_norm_tokens := COALESCE(v_sorted, v_norm_tokens);
  END IF;

  IF v_req_count = 1 THEN
    IF v_formato = 'triple_3d' THEN
      v_name := 'Triple';
    ELSIF v_formato = 'dos_digitos' THEN
      v_name := 'Terminal ' || v_norm_tokens[1];
    ELSE
      SELECT a ->> 'name' INTO v_name
      FROM jsonb_array_elements(p_prod.animales_json) a
      WHERE a ->> 'number' = v_norm_tokens[1]
      LIMIT 1;
      v_name := COALESCE(v_name, '#' || v_norm_tokens[1]);
    END IF;
  ELSE
    FOR v_idx IN 1..array_length(v_norm_tokens, 1) LOOP
      v_tok := v_norm_tokens[v_idx];
      IF v_formato IN ('triple_3d', 'dos_digitos') THEN
        v_names := array_append(v_names, v_tok);
      ELSE
        SELECT COALESCE(a ->> 'name', '#' || v_tok) INTO v_name
        FROM jsonb_array_elements(p_prod.animales_json) a
        WHERE a ->> 'number' = v_tok
        LIMIT 1;
        v_names := array_append(v_names, COALESCE(v_name, '#' || v_tok));
      END IF;
    END LOOP;
    v_name := COALESCE(UPPER(v_tj.codigo), 'COMB') || ': ' || array_to_string(v_names, ' · ');
  END IF;

  RETURN jsonb_build_object(
    'valid', TRUE,
    'error', NULL,
    'normalized', array_to_string(v_norm_tokens, '-'),
    'selections', to_jsonb(v_norm_tokens),
    'display_name', v_name,
    'game_type_code', COALESCE(v_tj.codigo, CASE WHEN p_prod.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END)
  );
END;
$$;

-- 7. RPCs para gestionar Tipos de Juego dinámicos (Máster / Superbanca / Banca)
CREATE OR REPLACE FUNCTION public.mhplay_get_game_types()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'game_types', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'code', tj.codigo,
          'name', tj.nombre,
          'description', tj.descripcion,
          'selecciones_por_jugada', tj.selecciones_por_jugada,
          'orden_importa', tj.orden_importa,
          'permite_repetidos', tj.permite_repetidos,
          'formato_numero', tj.formato_numero,
          'conjunto_elementos', tj.conjunto_elementos,
          'modo_evaluacion', tj.modo_evaluacion,
          'multiplicador_defecto', tj.multiplicador_defecto::float8,
          'comision_base_pct', tj.comision_base_pct::float8,
          'cupo_base_max', tj.cupo_base_max::float8,
          'activo', tj.activo,
          'es_sistema', tj.es_sistema,
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY tj.es_sistema DESC, tj.id ASC
      )
      FROM public.tipos_juego tj
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_upsert_game_type(
  p_id BIGINT DEFAULT NULL,
  p_code TEXT DEFAULT '',
  p_name TEXT DEFAULT '',
  p_description TEXT DEFAULT '',
  p_selecciones_por_jugada INTEGER DEFAULT 1,
  p_orden_importa BOOLEAN DEFAULT FALSE,
  p_permite_repetidos BOOLEAN DEFAULT FALSE,
  p_formato_numero TEXT DEFAULT 'animalito_2d',
  p_conjunto_elementos TEXT DEFAULT 'standard_38',
  p_modo_evaluacion TEXT DEFAULT 'exacto',
  p_multiplicador_defecto NUMERIC DEFAULT 30,
  p_comision_base_pct NUMERIC DEFAULT 15,
  p_cupo_base_max NUMERIC DEFAULT 5000,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9_]', '', 'g'), 24);
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_desc TEXT := LEFT(TRIM(COALESCE(p_description, '')), 240);
  v_sel INTEGER := GREATEST(1, LEAST(10, COALESCE(p_selecciones_por_jugada, 1)));
  v_fmt TEXT := CASE WHEN p_formato_numero IN ('animalito_2d', 'triple_3d', 'dos_digitos', 'libre') THEN p_formato_numero ELSE 'animalito_2d' END;
  v_conj TEXT := COALESCE(NULLIF(TRIM(p_conjunto_elementos), ''), 'standard_38');
  v_eval TEXT := CASE WHEN p_modo_evaluacion IN ('exacto', 'terminal_2d', 'conjunto_sorteos_dia') THEN p_modo_evaluacion ELSE 'exacto' END;
  v_mult NUMERIC := ROUND(GREATEST(1, LEAST(10000, COALESCE(p_multiplicador_defecto, 30))), 2);
  v_com NUMERIC := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_base_pct, 15))), 2);
  v_cupo NUMERIC := ROUND(GREATEST(1, COALESCE(p_cupo_base_max, 5000)), 2);
  v_row public.tipos_juego;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Sin permisos para configurar tipos de juego.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos y tipos de juego fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el tipo de juego.' USING ERRCODE = 'P0001';
  END IF;

  IF p_id IS NOT NULL AND p_id > 0 THEN
    UPDATE public.tipos_juego
    SET
      nombre = v_name,
      descripcion = v_desc,
      selecciones_por_jugada = v_sel,
      orden_importa = COALESCE(p_orden_importa, FALSE),
      permite_repetidos = COALESCE(p_permite_repetidos, FALSE),
      formato_numero = v_fmt,
      conjunto_elementos = v_conj,
      modo_evaluacion = v_eval,
      multiplicador_defecto = v_mult,
      comision_base_pct = v_com,
      cupo_base_max = v_cupo,
      activo = COALESCE(p_activo, TRUE),
      updated_at = NOW()
    WHERE id = p_id
    RETURNING * INTO v_row;

    IF v_row.id IS NULL THEN
      RAISE EXCEPTION 'Tipo de juego no encontrado.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF LENGTH(v_code) < 2 THEN
      RAISE EXCEPTION 'Ingresa un código válido (ej. TRIPLETAS, TERMINALES).' USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM public.tipos_juego WHERE codigo = v_code) THEN
      RAISE EXCEPTION 'Ya existe un tipo de juego con el código "%".', v_code USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO public.tipos_juego (
      codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
      formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
      comision_base_pct, cupo_base_max, activo, es_sistema
    )
    VALUES (
      v_code, v_name, v_desc, v_sel, COALESCE(p_orden_importa, FALSE), COALESCE(p_permite_repetidos, FALSE),
      v_fmt, v_conj, v_eval, v_mult, v_com, v_cupo, COALESCE(p_activo, TRUE), FALSE
    )
    RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object(
    'game_type', jsonb_build_object(
      'id', v_row.id,
      'code', v_row.codigo,
      'name', v_row.nombre,
      'description', v_row.descripcion,
      'selecciones_por_jugada', v_row.selecciones_por_jugada,
      'orden_importa', v_row.orden_importa,
      'permite_repetidos', v_row.permite_repetidos,
      'formato_numero', v_row.formato_numero,
      'conjunto_elementos', v_row.conjunto_elementos,
      'modo_evaluacion', v_row.modo_evaluacion,
      'multiplicador_defecto', v_row.multiplicador_defecto::float8,
      'comision_base_pct', v_row.comision_base_pct::float8,
      'cupo_base_max', v_row.cupo_base_max::float8,
      'activo', v_row.activo,
      'es_sistema', v_row.es_sistema,
      'created_at', to_char(v_row.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- 8. Actualizar mhplay_get_products, mhplay_create_product y mhplay_update_product
CREATE OR REPLACE FUNCTION public.mhplay_format_product(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', p_ls.codigo,
    'name', p_ls.nombre,
    'payout_multiplier', p_ls.multiplicador::float8,
    'animal_set', p_ls.conjunto_animales,
    'animals', p_ls.animales_json,
    'draw_times', p_ls.horarios_json,
    'close_minutes_before', p_ls.minutos_cierre,
    'min_bet', p_ls.apuesta_min::float8,
    'max_bet', p_ls.apuesta_max::float8,
    'currency', p_ls.moneda,
    'active', CASE WHEN p_ls.activo THEN 1 ELSE 0 END,
    'is_default', CASE WHEN p_ls.es_default THEN 1 ELSE 0 END,
    'auto_premiar_api', p_ls.auto_premiar_api,
    'tipo_juego_id', tj.id,
    'game_type_code', COALESCE(tj.codigo, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
    'game_type_name', COALESCE(tj.nombre, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
    'selecciones_por_jugada', COALESCE(p_ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
    'orden_importa', COALESCE(tj.orden_importa, FALSE),
    'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
    'formato_numero', COALESCE(tj.formato_numero, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
    'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
    'comision_base_pct', COALESCE(p_ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
    'cupo_base_max', COALESCE(p_ls.cupo_base_max, tj.cupo_base_max, p_ls.apuesta_max, 5000)::float8,
    'producto_referencia_id', p_ls.producto_referencia_id,
    'producto_referencia_nombre', ref.nombre,
    'created_at', to_char(p_ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  )
  FROM (SELECT 1) AS dummy
  LEFT JOIN public.tipos_juego tj ON tj.id = p_ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = p_ls.producto_referencia_id;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_create_product(TEXT, TEXT, NUMERIC, TEXT, JSONB, JSONB, INTEGER, NUMERIC, NUMERIC, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.',
  p_tipo_juego_id BIGINT DEFAULT NULL,
  p_selecciones_por_jugada INTEGER DEFAULT NULL,
  p_comision_base_pct NUMERIC DEFAULT NULL,
  p_cupo_base_max NUMERIC DEFAULT NULL,
  p_producto_referencia_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_tj public.tipos_juego;
  v_ref public.loterias_sorteos;
  v_set TEXT;
  v_animals JSONB;
  v_sel INTEGER;
  v_com NUMERIC;
  v_cupo NUMERIC;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF p_tipo_juego_id IS NOT NULL THEN
    SELECT * INTO v_tj FROM public.tipos_juego WHERE id = p_tipo_juego_id;
  END IF;
  IF v_tj.id IS NULL THEN
    IF p_animal_set = 'triple_1000' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1;
    ELSIF p_animal_set = 'terminal_100' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
    ELSE
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;
    END IF;
  END IF;

  IF p_producto_referencia_id IS NOT NULL THEN
    SELECT * INTO v_ref FROM public.loterias_sorteos WHERE id = p_producto_referencia_id;
  END IF;

  v_set := COALESCE(
    NULLIF(TRIM(COALESCE(p_animal_set, '')), ''),
    v_ref.conjunto_animales,
    v_tj.conjunto_elementos,
    'standard_38'
  );

  IF v_set IN ('triple_1000', 'terminal_100') OR v_tj.formato_numero IN ('triple_3d', 'dos_digitos') THEN
    v_animals := '[]'::jsonb;
  ELSIF v_ref.id IS NOT NULL AND jsonb_array_length(COALESCE(v_ref.animales_json, '[]'::jsonb)) > 0 AND p_animals IS NULL THEN
    v_animals := v_ref.animales_json;
    v_set := v_ref.conjunto_animales;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  v_sel := GREATEST(1, LEAST(10, COALESCE(p_selecciones_por_jugada, v_tj.selecciones_por_jugada, 1)));
  v_com := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_base_pct, v_tj.comision_base_pct, 15))), 2);
  v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_base_max, p_max_bet, v_tj.cupo_base_max, 5000)), 2);

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(10000, COALESCE(p_payout_multiplier, v_tj.multiplicador_defecto, 30))),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, v_cupo, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE, FALSE,
    v_tj.id, v_sel, v_com, v_cupo, v_ref.id
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object('product', public.mhplay_format_product(v_created));
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_update_product(BIGINT, TEXT, NUMERIC, BOOLEAN, NUMERIC, NUMERIC, TEXT, JSONB);
CREATE OR REPLACE FUNCTION public.mhplay_update_product(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_payout_multiplier NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_min_bet NUMERIC DEFAULT NULL,
  p_max_bet NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_draw_times JSONB DEFAULT NULL,
  p_tipo_juego_id BIGINT DEFAULT NULL,
  p_selecciones_por_jugada INTEGER DEFAULT NULL,
  p_comision_base_pct NUMERIC DEFAULT NULL,
  p_cupo_base_max NUMERIC DEFAULT NULL,
  p_producto_referencia_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_existing public.loterias_sorteos;
  v_updated public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'No tienes permisos para editar productos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_existing FROM public.loterias_sorteos WHERE id = p_id;
  IF v_existing.id IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.loterias_sorteos
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_existing.nombre),
    multiplicador = COALESCE(GREATEST(1, LEAST(10000, p_payout_multiplier)), v_existing.multiplicador),
    activo = COALESCE(p_active, v_existing.activo),
    apuesta_min = COALESCE(GREATEST(0.01, p_min_bet), v_existing.apuesta_min),
    apuesta_max = COALESCE(GREATEST(0.01, p_max_bet), v_existing.apuesta_max),
    moneda = COALESCE(NULLIF(TRIM(p_currency), ''), v_existing.moneda),
    horarios_json = COALESCE(p_draw_times, v_existing.horarios_json),
    tipo_juego_id = COALESCE(p_tipo_juego_id, v_existing.tipo_juego_id),
    selecciones_por_jugada = COALESCE(GREATEST(1, LEAST(10, p_selecciones_por_jugada)), v_existing.selecciones_por_jugada),
    comision_base_pct = COALESCE(ROUND(GREATEST(0, LEAST(100, p_comision_base_pct)), 2), v_existing.comision_base_pct),
    cupo_base_max = COALESCE(ROUND(GREATEST(1, p_cupo_base_max), 2), v_existing.cupo_base_max),
    producto_referencia_id = CASE WHEN p_producto_referencia_id = 0 THEN NULL ELSE COALESCE(p_producto_referencia_id, v_existing.producto_referencia_id) END
  WHERE id = p_id
  RETURNING * INTO v_updated;

  RETURN jsonb_build_object('product', public.mhplay_format_product(v_updated));
END;
$$;

-- 9. Actualizar mhplay_format_ticket para exponer tipo de juego, selecciones y aciertos
CREATE OR REPLACE FUNCTION public.mhplay_format_ticket(p_ticket_id BIGINT)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', t.id,
    'serial', t.serial,
    'verification_code', t.codigo_verificacion,
    'agency_id', t.agencia_id,
    'agency_name', ag.nombre,
    'agency_code', ag.codigo,
    'agency_razon_social', ag.razon_social,
    'agency_rif', ag.rif,
    'agency_direccion_fiscal', ag.direccion_fiscal,
    'agency_telefono_contacto', ag.telefono_contacto,
    'listero_id', t.listero_id,
    'banca_id', t.banca_id,
    'sold_by_user_id', t.vendido_por_id,
    'sold_by_name', seller.nombre,
    'currency', t.moneda,
    'total_amount', t.monto_total::float8,
    'total_prize', t.premio_total::float8,
    'status', t.estado,
    'paid_at', CASE WHEN t.pagado_at IS NULL THEN NULL ELSE to_char(t.pagado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'paid_by_name', payer.nombre,
    'voided_at', CASE WHEN t.anulado_at IS NULL THEN NULL ELSE to_char(t.anulado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'void_reason', t.motivo_anulacion,
    'created_at', to_char(t.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS'),
    'items', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', a.id,
          'ticket_id', a.ticket_id,
          'product_id', a.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'game_type_code', COALESCE(a.tipo_juego_codigo, tj.codigo, 'ANIMALITOS'),
          'game_type_name', COALESCE(tj.nombre, a.tipo_juego_codigo, 'Animalitos'),
          'selections', COALESCE(a.selecciones_json, jsonb_build_array(a.numero_animal)),
          'hits', COALESCE(a.aciertos_json, '[]'::jsonb),
          'draw_date', a.fecha_sorteo::text,
          'draw_time', a.hora_sorteo,
          'animal_number', a.numero_animal,
          'animal_name', a.nombre_animal,
          'amount', a.monto::float8,
          'payout_multiplier', a.multiplicador::float8,
          'potential_prize', a.premio_potencial::float8,
          'is_winner', CASE WHEN a.es_ganador THEN 1 ELSE 0 END,
          'prize_amount', a.monto_premio::float8,
          'evaluated', CASE WHEN a.evaluado THEN 1 ELSE 0 END
        )
        ORDER BY a.id ASC
      )
      FROM public.apuestas a
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      WHERE a.ticket_id = t.id
    ), '[]'::jsonb)
  )
  FROM public.tickets t
  JOIN public.usuarios ag ON ag.id = t.agencia_id
  JOIN public.usuarios seller ON seller.id = t.vendido_por_id
  LEFT JOIN public.usuarios payer ON payer.id = t.pagado_por_id
  WHERE t.id = p_ticket_id;
$$;

-- 10. Actualizar mhplay_check_topes y mhplay_create_ticket para soportar Tripletas y tipos dinámicos
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      v_errors := v_errors || jsonb_build_array(COALESCE(v_spec ->> 'error', 'Jugada inválida.'));
      CONTINUE;
    END IF;

    v_num := v_spec ->> 'normalized';
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    -- Nivel 0 (Máster): Límite Global de Riesgo por Jugada
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Número sobrepasado de cupo global (' || v_slot.product_name || ' #' || v_slot.norm_num || ' · ' || v_slot.draw_time ||
          '): tope global Bs. ' || ROUND(v_master_global_cap, 2) || ', disponible Bs. ' || ROUND(GREATEST(0, v_master_global_cap - v_sold), 2) || '.'
        );
        CONTINUE;
      END IF;
    END IF;

    -- Nivel 0B (Máster): Límites especiales por entidad
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Número sobrepasado de cupo global en ' || v_entity_name || ' (' || v_slot.product_name || ' #' || v_slot.norm_num ||
            '): tope Bs. ' || ROUND(v_master_entity_cap, 2) || ', disponible Bs. ' || ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2) || '.'
          );
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
          ', disponible ' || ROUND(GREATEST(0, v_sb_cap - v_sold), 2) || '.'
        );
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := v_prod.moneda;
    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global Bs. %, vendido Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_master_global_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster por entidad)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite Bs. %, vendido Bs. %, disponible Bs. %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_master_entity_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo Bs. %, vendido Bs. %, disponible Bs. %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        ROUND(v_agency_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_listero_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_banca_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_sb_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

-- 11. Motor unificado de evaluación de sorteos (Directos, Terminales y Tripletas Multi-Sorteo)
CREATE OR REPLACE FUNCTION public.mhplay_evaluate_draw_cascade(
  p_product_id BIGINT,
  p_draw_date DATE,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS TABLE(winning_tickets_count INTEGER, total_payout NUMERIC)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_bet RECORD;
  v_req INTEGER;
  v_matched JSONB;
  v_hits INTEGER;
  v_remaining INTEGER;
  v_target_prod_id BIGINT;
  v_target_horarios JSONB;
  v_affected_tids BIGINT[] := ARRAY[]::BIGINT[];
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
  v_win_cnt INTEGER := 0;
  v_tot_pay NUMERIC := 0;
BEGIN
  -- 1) Evaluar jugadas directas del sorteo (Animalitos, Triples, Terminales o combo exacto)
  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = CASE
      WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
        THEN (a.numero_animal = RIGHT(p_winning_number, 2))
      ELSE (a.numero_animal = p_winning_number)
    END,
    monto_premio = CASE
      WHEN (
        CASE
          WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            THEN (a.numero_animal = RIGHT(p_winning_number, 2))
          ELSE (a.numero_animal = p_winning_number)
        END
      ) THEN a.premio_potencial
      ELSE 0
    END,
    aciertos_json = CASE
      WHEN (
        CASE
          WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            THEN (a.numero_animal = RIGHT(p_winning_number, 2))
          ELSE (a.numero_animal = p_winning_number)
        END
      ) THEN a.selecciones_json
      ELSE '[]'::jsonb
    END
  FROM public.tickets t, public.loterias_sorteos ls
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.id = a.ticket_id
    AND ls.id = a.producto_id
    AND t.estado NOT IN ('anulado', 'pagado')
    AND a.fecha_sorteo = p_draw_date
    AND a.hora_sorteo = p_draw_time
    AND (
      (a.producto_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') IN ('exacto', 'terminal_2d'))
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d')
    );

  SELECT COALESCE(ARRAY_AGG(DISTINCT a.ticket_id), ARRAY[]::BIGINT[])
  INTO v_affected_tids
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.estado NOT IN ('anulado', 'pagado')
    AND a.fecha_sorteo = p_draw_date
    AND a.hora_sorteo = p_draw_time
    AND (
      a.producto_id = p_product_id
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d')
    );

  -- 2) Evaluar jugadas Multi-Sorteo (Tripletas) vinculadas a este producto o directas
  FOR v_bet IN
    SELECT
      a.id AS apuesta_id,
      a.ticket_id,
      a.producto_id,
      a.hora_sorteo,
      a.numero_animal,
      a.selecciones_json,
      a.premio_potencial,
      COALESCE(ls.producto_referencia_id, ls.id) AS ref_prod_id,
      COALESCE(ls.selecciones_por_jugada, tj.selecciones_por_jugada, 3) AS req_sel
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.fecha_sorteo = p_draw_date
      AND tj.modo_evaluacion = 'conjunto_sorteos_dia'
      AND COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
  LOOP
    v_req := GREATEST(1, v_bet.req_sel);
    v_target_prod_id := v_bet.ref_prod_id;

    SELECT horarios_json INTO v_target_horarios
    FROM public.loterias_sorteos
    WHERE id = v_target_prod_id;

    SELECT COALESCE(jsonb_agg(sel_val), '[]'::jsonb)
    INTO v_matched
    FROM (
      SELECT DISTINCT sel_val
      FROM jsonb_array_elements_text(COALESCE(v_bet.selecciones_json, '[]'::jsonb)) AS sel_val
      WHERE EXISTS (
        SELECT 1
        FROM public.resultados_sorteos rs
        WHERE rs.producto_id = v_target_prod_id
          AND rs.fecha_sorteo = p_draw_date
          AND rs.hora_sorteo >= v_bet.hora_sorteo
          AND rs.numero_ganador = sel_val
      )
    ) sub;

    v_hits := COALESCE(jsonb_array_length(v_matched), 0);

    SELECT COUNT(*)
    INTO v_remaining
    FROM jsonb_array_elements_text(COALESCE(v_target_horarios, '[]'::jsonb)) AS h
    WHERE h >= v_bet.hora_sorteo
      AND NOT EXISTS (
        SELECT 1
        FROM public.resultados_sorteos rs
        WHERE rs.producto_id = v_target_prod_id
          AND rs.fecha_sorteo = p_draw_date
          AND rs.hora_sorteo = h
      );

    IF v_hits >= v_req THEN
      UPDATE public.apuestas
      SET evaluado = TRUE, es_ganador = TRUE, monto_premio = v_bet.premio_potencial, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    ELSIF v_remaining < (v_req - v_hits) THEN
      UPDATE public.apuestas
      SET evaluado = TRUE, es_ganador = FALSE, monto_premio = 0, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    ELSE
      UPDATE public.apuestas
      SET evaluado = FALSE, es_ganador = FALSE, monto_premio = 0, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    END IF;

    IF NOT (v_bet.ticket_id = ANY(v_affected_tids)) THEN
      v_affected_tids := array_append(v_affected_tids, v_bet.ticket_id);
    END IF;
  END LOOP;

  -- 3) Recalcular totales y estado de todos los tickets afectados
  IF COALESCE(array_length(v_affected_tids, 1), 0) > 0 THEN
    FOREACH v_tid IN ARRAY v_affected_tids LOOP
      SELECT
        COALESCE(SUM(monto_premio), 0),
        COUNT(*) FILTER (WHERE evaluado = FALSE)
      INTO v_prize, v_pending
      FROM public.apuestas
      WHERE ticket_id = v_tid;

      v_status := CASE
        WHEN v_prize > 0 THEN 'premiado'
        WHEN v_pending = 0 THEN 'no_premiado'
        ELSE 'pendiente'
      END;

      UPDATE public.tickets
      SET premio_total = ROUND(v_prize, 2), estado = v_status
      WHERE id = v_tid
        AND estado NOT IN ('anulado', 'pagado');
    END LOOP;
  END IF;

  -- Contar ganadores directos + tripletas/terminales ganadoras que cerraron en este sorteo
  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_cnt, v_tot_pay
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.estado <> 'anulado'
    AND a.fecha_sorteo = p_draw_date
    AND a.es_ganador = TRUE
    AND (
      (a.producto_id = p_product_id AND a.hora_sorteo = p_draw_time)
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d' AND a.hora_sorteo = p_draw_time)
      OR (
        ls.producto_referencia_id = p_product_id
        AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
        AND p_winning_number = ANY(
          SELECT jsonb_array_elements_text(COALESCE(a.selecciones_json, '[]'::jsonb))
        )
      )
    );

  RETURN QUERY SELECT COALESCE(v_win_cnt, 0), ROUND(COALESCE(v_tot_pay, 0), 2);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_publish_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_draw_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_publicar_resultados') THEN
    RAISE EXCEPTION 'La carga de resultados fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;
  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_spec := public.mhplay_resolve_play_spec(v_prod, p_winning_number, NULL);
  IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Número ganador inválido.') USING ERRCODE = 'P0001';
  END IF;
  v_num := v_spec ->> 'normalized';
  v_animal := v_spec ->> 'display_name';

  IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time) THEN
    RAISE EXCEPTION 'Este sorteo ya fue premiado anteriormente.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal, 0, 0, v_me.id
  )
  RETURNING id INTO v_draw_id;

  SELECT c.winning_tickets_count, c.total_payout
  INTO v_win_count, v_total_payout
  FROM public.mhplay_evaluate_draw_cascade(p_product_id, v_date, v_time, v_num) c;

  UPDATE public.resultados_sorteos
  SET tickets_ganadores = v_win_count, total_premios = v_total_payout
  WHERE id = v_draw_id;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    v_win_count, v_total_payout, 'manual', v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios;

  RETURN jsonb_build_object(
    'draw', (
      SELECT jsonb_build_object(
        'id', r.id,
        'product_id', r.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', r.fecha_sorteo::text,
        'draw_time', r.hora_sorteo,
        'winning_number', r.numero_ganador,
        'winning_animal', r.animal_ganador,
        'winning_tickets_count', r.tickets_ganadores,
        'total_payout', r.total_premios::float8,
        'published_by_name', v_me.nombre,
        'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.resultados_sorteos r WHERE r.id = v_draw_id
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_publish_or_edit_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT,
  p_origen TEXT DEFAULT 'manual',
  p_provider_id BIGINT DEFAULT NULL,
  p_raw_payload JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_origen TEXT := CASE WHEN p_origen = 'api' THEN 'api' ELSE 'manual' END;
  v_existing public.sorteo_results;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_result_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_spec := public.mhplay_resolve_play_spec(v_prod, p_winning_number, NULL);
  IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Número ganador inválido.') USING ERRCODE = 'P0001';
  END IF;
  v_num := v_spec ->> 'normalized';
  v_animal := v_spec ->> 'display_name';

  SELECT * INTO v_existing
  FROM public.sorteo_results
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  IF v_existing.id IS NOT NULL AND v_existing.numero_ganador <> v_num THEN
    IF EXISTS (
      SELECT 1
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      WHERE a.fecha_sorteo = v_date
        AND t.estado = 'pagado'
        AND (
          (a.producto_id = p_product_id AND a.hora_sorteo = v_time)
          OR ls.producto_referencia_id = p_product_id
        )
    ) THEN
      RAISE EXCEPTION 'No es posible editar este resultado porque ya existen tickets pagados en taquilla para este sorteo.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal, 0, 0, v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador;

  SELECT c.winning_tickets_count, c.total_payout
  INTO v_win_count, v_total_payout
  FROM public.mhplay_evaluate_draw_cascade(p_product_id, v_date, v_time, v_num) c;

  UPDATE public.resultados_sorteos
  SET tickets_ganadores = v_win_count, total_premios = v_total_payout
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, provider_id, raw_payload,
    publicado_por_id, editado_por_id, editado_at
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    v_win_count, v_total_payout, v_origen, p_provider_id, p_raw_payload,
    v_me.id, CASE WHEN v_existing.id IS NOT NULL THEN v_me.id ELSE NULL END,
    CASE WHEN v_existing.id IS NOT NULL THEN NOW() ELSE NULL END
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios,
    origen = EXCLUDED.origen,
    provider_id = COALESCE(EXCLUDED.provider_id, public.sorteo_results.provider_id),
    raw_payload = COALESCE(EXCLUDED.raw_payload, public.sorteo_results.raw_payload),
    editado_por_id = v_me.id,
    editado_at = NOW()
  RETURNING id INTO v_result_id;

  RETURN jsonb_build_object(
    'edited', (v_existing.id IS NOT NULL),
    'result', (
      SELECT jsonb_build_object(
        'id', sr.id,
        'product_id', sr.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', sr.fecha_sorteo::text,
        'draw_time', sr.hora_sorteo,
        'winning_number', sr.numero_ganador,
        'winning_animal', sr.animal_ganador,
        'winning_tickets_count', sr.tickets_ganadores,
        'total_payout', sr.total_premios::float8,
        'origen', sr.origen,
        'provider_id', sr.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = sr.provider_id),
        'published_by_name', v_me.nombre,
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = sr.editado_por_id),
        'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.sorteo_results sr WHERE sr.id = v_result_id
    )
  );
END;
$$;

-- 12. Actualizar reportes (Ventas por Producto) para incluir game_type_code y game_type_name
CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_summary JSONB;
  v_by_node JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN public.mhplay_maestra_sales_report(p_from, p_to, 0);
  END IF;

  WITH scoped_tickets AS (
    SELECT t.*, ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*) FILTER (WHERE estado <> 'anulado'),
    'tickets_pending', COUNT(*) FILTER (WHERE estado = 'pendiente'),
    'tickets_won', COUNT(*) FILTER (WHERE estado IN ('premiado', 'pagado')),
    'tickets_paid', COUNT(*) FILTER (WHERE estado = 'pagado'),
    'tickets_voided', COUNT(*) FILTER (WHERE estado = 'anulado'),
    'gross_sales', ROUND(COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_paid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'pagado'), 0), 2)::float8,
    'prizes_unpaid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'premiado'), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0),
      2
    )::float8
  ) INTO v_summary FROM scoped_tickets;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'node_id', u.id,
      'code', u.codigo,
      'name', u.nombre,
      'role', u.rol,
      'commission_pct', u.comision_pct::float8,
      'razon_social', u.razon_social,
      'rif', u.rif,
      'direccion_fiscal', u.direccion_fiscal,
      'telefono_contacto', u.telefono_contacto,
      'tickets_sold', stats.tickets_sold,
      'tickets_pending', stats.tickets_pending,
      'tickets_won', stats.tickets_won,
      'tickets_paid', stats.tickets_paid,
      'tickets_voided', stats.tickets_voided,
      'gross_sales', stats.gross_sales::float8,
      'commission_amount', ROUND(stats.gross_sales * u.comision_pct / 100.0, 2)::float8,
      'prizes_generated', stats.prizes_generated::float8,
      'prizes_paid', stats.prizes_paid::float8,
      'prizes_unpaid', stats.prizes_unpaid::float8,
      'net_balance', ROUND(stats.gross_sales - (stats.gross_sales * u.comision_pct / 100.0) - stats.prizes_generated, 2)::float8
    )
    ORDER BY u.id ASC
  ), '[]'::jsonb)
  INTO v_by_node
  FROM public.usuarios u
  CROSS JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE t.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE t.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE t.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE t.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE t.estado = 'anulado') AS tickets_voided,
      ROUND(COALESCE(SUM(t.monto_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'pagado'), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'premiado'), 0), 2) AS prizes_unpaid
    FROM public.tickets t
    WHERE public.mhplay_in_subtree(u.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) stats
  WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
    AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id));

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'game_type_code', COALESCE(tj.codigo, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
      'game_type_name', COALESCE(tj.nombre, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_balance', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    )
    ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 014_mhplay_rbac_vender_dolares.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 014: Permiso RBAC "Vender en Dólares ($ USD)" en Matriz Máster
-- ============================================================================
-- Agrega la clave granular `act_vender_dolares` a la matriz RBAC del Máster
-- (Superbanca -> Banca -> Listero), resuelve herencia hacia Agencias/Taquillas
-- en `mhplay_get_my_permissions`, y valida moneda en `mhplay_create_ticket`.
-- ============================================================================

-- 1. Registrar el permiso en rbac_permisos (habilitado por defecto)
INSERT INTO public.rbac_permisos (rol, permiso_key, habilitado, orden_jerarquia)
VALUES
  ('superbanca', 'act_vender_dolares', TRUE, 1),
  ('banca', 'act_vender_dolares', TRUE, 2),
  ('listero', 'act_vender_dolares', TRUE, 3)
ON CONFLICT (rol, permiso_key) DO NOTHING;

-- 2. Evaluar permisos considerando jerarquía real de ancestros (incluyendo Agencias)
CREATE OR REPLACE FUNCTION public.mhplay_user_has_permission(
  p_user_id BIGINT,
  p_permiso_key TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_user public.usuarios;
  v_has_listero BOOLEAN := FALSE;
  v_has_banca BOOLEAN := FALSE;
  v_has_superbanca BOOLEAN := FALSE;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN FALSE;
  END IF;

  SELECT * INTO v_user FROM public.usuarios WHERE id = p_user_id;
  IF v_user.id IS NULL THEN
    RETURN FALSE;
  END IF;

  IF v_user.rol <> 'agencia' THEN
    RETURN public.mhplay_has_permission(v_user.rol, p_permiso_key);
  END IF;

  -- Para agencias/taquillas, heredar el bloqueo de la cadena jerárquica en permisos operativos de taquilla
  IF p_permiso_key IN ('act_vender_dolares') THEN
    WITH RECURSIVE anc AS (
      SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_user.id
      UNION ALL
      SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
    )
    SELECT
      EXISTS (SELECT 1 FROM anc WHERE rol = 'listero' AND id <> v_user.id),
      EXISTS (SELECT 1 FROM anc WHERE rol = 'banca' AND id <> v_user.id),
      EXISTS (SELECT 1 FROM anc WHERE rol = 'superbanca' AND id <> v_user.id)
    INTO v_has_listero, v_has_banca, v_has_superbanca;

    IF v_has_listero THEN
      RETURN public.mhplay_has_permission('listero', p_permiso_key);
    ELSIF v_has_banca THEN
      RETURN public.mhplay_has_permission('banca', p_permiso_key);
    ELSIF v_has_superbanca THEN
      RETURN public.mhplay_has_permission('superbanca', p_permiso_key);
    END IF;
  END IF;

  RETURN TRUE;
END;
$$;

-- 3. Actualizar mhplay_get_my_permissions para incluir act_vender_dolares y herencia
CREATE OR REPLACE FUNCTION public.mhplay_get_my_permissions()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_keys TEXT[] := ARRAY[
    'mod_jerarquia', 'mod_premiacion', 'mod_productos', 'mod_reportes',
    'act_crear_nodos', 'act_suspender_nodos', 'act_liberar_estacion',
    'act_config_corporativa', 'act_monitor_cupos', 'act_publicar_resultados',
    'act_gestionar_productos', 'act_pagar_ticket', 'act_anular_ticket',
    'act_vender_dolares',
    'rep_exportar_csv', 'rep_ver_comisiones', 'rep_ver_utilidad'
  ];
  v_k TEXT;
  v_map JSONB := '{}'::jsonb;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  FOREACH v_k IN ARRAY v_keys LOOP
    v_map := v_map || jsonb_build_object(v_k, public.mhplay_user_has_permission(v_me.id, v_k));
  END LOOP;

  RETURN jsonb_build_object('role', v_me.rol, 'permissions', v_map);
END;
$$;

-- 4. Actualizar mhplay_create_ticket para aceptar p_currency y validar act_vender_dolares
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(BIGINT, JSONB);

CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global % %, vendido % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_master_global_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster por entidad)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite % %, vendido % %, disponible % %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_master_entity_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_listero_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_banca_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo % %, vendido en red % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_sb_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 015_mhplay_tripletas_11_sorteos.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 015: Tripletas Válidas por 11 Sorteos Consecutivos
-- ============================================================================
-- Regla oficial de Tripletas (modo_evaluacion = 'conjunto_sorteos_dia'):
--   * Al jugar una Tripleta a partir de un sorteo (fecha_sorteo, hora_sorteo),
--     la jugada cubre exactamente 11 sorteos consecutivos de la lotería de
--     referencia (incluyendo el sorteo inicial y los 10 siguientes).
--   * Si quedan menos de 11 sorteos en el día de la jugada, la ventana continúa
--     automáticamente en los primeros sorteos del día siguiente hasta completar
--     los 11 sorteos.
--   * Si los 3 animales/números seleccionados salen dentro de esos 11 sorteos
--     (en cualquier orden), el ticket GANA. Si finaliza la ventana o ya no
--     alcanzan los sorteos restantes dentro de esos 11 para completar los 3,
--     el ticket PIERDE.
-- ============================================================================

-- 1. Actualizar descripción del tipo de juego TRIPLETAS
UPDATE public.tipos_juego
SET
  descripcion = 'Combinación de 3 números/animalitos distintos; válida por 11 sorteos consecutivos desde el sorteo seleccionado.',
  updated_at = NOW()
WHERE codigo = 'TRIPLETAS';

-- 2. Función helper para calcular la ventana exacta de N sorteos consecutivos (11 por defecto)
CREATE OR REPLACE FUNCTION public.mhplay_tripleta_window_slots(
  p_horarios JSONB,
  p_start_date DATE,
  p_start_time TEXT,
  p_limit INTEGER DEFAULT 11
)
RETURNS TABLE(slot_idx INTEGER, slot_date DATE, slot_time TEXT)
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_times TEXT[];
  v_len INTEGER;
  v_start_time TEXT := TRIM(COALESCE(p_start_time, ''));
  v_start_idx INTEGER := 0;
  v_day_offset INTEGER := 0;
  v_limit INTEGER := GREATEST(1, COALESCE(p_limit, 11));
  v_i INTEGER;
  v_abs INTEGER;
BEGIN
  IF p_start_date IS NULL THEN
    RETURN;
  END IF;

  SELECT COALESCE(ARRAY_AGG(DISTINCT TRIM(val) ORDER BY TRIM(val)), ARRAY[]::TEXT[])
  INTO v_times
  FROM jsonb_array_elements_text(COALESCE(p_horarios, '[]'::jsonb)) AS val
  WHERE TRIM(val) <> '';

  v_len := COALESCE(array_length(v_times, 1), 0);
  IF v_len = 0 THEN
    RETURN;
  END IF;

  v_start_idx := NULL;
  FOR v_i IN 1..v_len LOOP
    IF v_times[v_i] >= v_start_time THEN
      v_start_idx := v_i - 1;
      EXIT;
    END IF;
  END LOOP;

  IF v_start_idx IS NULL THEN
    v_start_idx := 0;
    v_day_offset := 1;
  END IF;

  FOR v_i IN 0..(v_limit - 1) LOOP
    v_abs := v_start_idx + v_i;
    slot_idx := v_i + 1;
    slot_date := p_start_date + (v_day_offset + (v_abs / v_len))::INTEGER;
    slot_time := v_times[(v_abs % v_len) + 1];
    RETURN NEXT;
  END LOOP;
END;
$$;

-- 3. Actualizar el motor unificado de evaluación de sorteos para evaluar Tripletas en su ventana exacta de 11 sorteos
CREATE OR REPLACE FUNCTION public.mhplay_evaluate_draw_cascade(
  p_product_id BIGINT,
  p_draw_date DATE,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS TABLE(winning_tickets_count INTEGER, total_payout NUMERIC)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_bet RECORD;
  v_req INTEGER;
  v_matched JSONB;
  v_hits INTEGER;
  v_remaining INTEGER;
  v_target_prod_id BIGINT;
  v_target_horarios JSONB;
  v_affected_tids BIGINT[] := ARRAY[]::BIGINT[];
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
  v_win_cnt INTEGER := 0;
  v_tot_pay NUMERIC := 0;
BEGIN
  -- 1) Evaluar jugadas directas del sorteo (Animalitos, Triples, Terminales o combo exacto)
  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = CASE
      WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
        THEN (a.numero_animal = RIGHT(p_winning_number, 2))
      ELSE (a.numero_animal = p_winning_number)
    END,
    monto_premio = CASE
      WHEN (
        CASE
          WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            THEN (a.numero_animal = RIGHT(p_winning_number, 2))
          ELSE (a.numero_animal = p_winning_number)
        END
      ) THEN a.premio_potencial
      ELSE 0
    END,
    aciertos_json = CASE
      WHEN (
        CASE
          WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            THEN (a.numero_animal = RIGHT(p_winning_number, 2))
          ELSE (a.numero_animal = p_winning_number)
        END
      ) THEN a.selecciones_json
      ELSE '[]'::jsonb
    END
  FROM public.tickets t, public.loterias_sorteos ls
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.id = a.ticket_id
    AND ls.id = a.producto_id
    AND t.estado NOT IN ('anulado', 'pagado')
    AND a.fecha_sorteo = p_draw_date
    AND a.hora_sorteo = p_draw_time
    AND (
      (a.producto_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') IN ('exacto', 'terminal_2d'))
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d')
    );

  SELECT COALESCE(ARRAY_AGG(DISTINCT a.ticket_id), ARRAY[]::BIGINT[])
  INTO v_affected_tids
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.estado NOT IN ('anulado', 'pagado')
    AND a.fecha_sorteo = p_draw_date
    AND a.hora_sorteo = p_draw_time
    AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
    AND (
      a.producto_id = p_product_id
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d')
    );

  -- 2) Evaluar jugadas Multi-Sorteo (Tripletas: ventana exacta de 11 sorteos consecutivos)
  FOR v_bet IN
    SELECT
      a.id AS apuesta_id,
      a.ticket_id,
      a.producto_id,
      a.fecha_sorteo,
      a.hora_sorteo,
      a.numero_animal,
      a.selecciones_json,
      a.premio_potencial,
      COALESCE(ls.producto_referencia_id, ls.id) AS ref_prod_id,
      COALESCE(ls.selecciones_por_jugada, tj.selecciones_por_jugada, 3) AS req_sel,
      COALESCE(ref.horarios_json, ls.horarios_json) AS ref_horarios
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND tj.modo_evaluacion = 'conjunto_sorteos_dia'
      AND COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
      AND a.fecha_sorteo BETWEEN (p_draw_date - INTERVAL '14 days')::DATE AND p_draw_date
      AND EXISTS (
        SELECT 1
        FROM public.mhplay_tripleta_window_slots(
          COALESCE(ref.horarios_json, ls.horarios_json),
          a.fecha_sorteo,
          a.hora_sorteo,
          11
        ) ws
        WHERE ws.slot_date = p_draw_date
          AND ws.slot_time = p_draw_time
      )
  LOOP
    v_req := GREATEST(1, v_bet.req_sel);
    v_target_prod_id := v_bet.ref_prod_id;
    v_target_horarios := v_bet.ref_horarios;

    SELECT COALESCE(jsonb_agg(sel_val), '[]'::jsonb)
    INTO v_matched
    FROM (
      SELECT DISTINCT sel_val
      FROM jsonb_array_elements_text(COALESCE(v_bet.selecciones_json, '[]'::jsonb)) AS sel_val
      WHERE EXISTS (
        SELECT 1
        FROM public.mhplay_tripleta_window_slots(
          v_target_horarios,
          v_bet.fecha_sorteo,
          v_bet.hora_sorteo,
          11
        ) ws
        JOIN public.resultados_sorteos rs
          ON rs.producto_id = v_target_prod_id
         AND rs.fecha_sorteo = ws.slot_date
         AND rs.hora_sorteo = ws.slot_time
        WHERE rs.numero_ganador = sel_val
      )
    ) sub;

    v_hits := COALESCE(jsonb_array_length(v_matched), 0);

    SELECT COUNT(*)
    INTO v_remaining
    FROM public.mhplay_tripleta_window_slots(
      v_target_horarios,
      v_bet.fecha_sorteo,
      v_bet.hora_sorteo,
      11
    ) ws
    WHERE NOT EXISTS (
      SELECT 1
      FROM public.resultados_sorteos rs
      WHERE rs.producto_id = v_target_prod_id
        AND rs.fecha_sorteo = ws.slot_date
        AND rs.hora_sorteo = ws.slot_time
    );

    IF v_hits >= v_req THEN
      UPDATE public.apuestas
      SET evaluado = TRUE, es_ganador = TRUE, monto_premio = v_bet.premio_potencial, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    ELSIF v_remaining < (v_req - v_hits) THEN
      UPDATE public.apuestas
      SET evaluado = TRUE, es_ganador = FALSE, monto_premio = 0, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    ELSE
      UPDATE public.apuestas
      SET evaluado = FALSE, es_ganador = FALSE, monto_premio = 0, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    END IF;

    IF NOT (v_bet.ticket_id = ANY(v_affected_tids)) THEN
      v_affected_tids := array_append(v_affected_tids, v_bet.ticket_id);
    END IF;
  END LOOP;

  -- 3) Recalcular totales y estado de todos los tickets afectados
  IF COALESCE(array_length(v_affected_tids, 1), 0) > 0 THEN
    FOREACH v_tid IN ARRAY v_affected_tids LOOP
      SELECT
        COALESCE(SUM(monto_premio), 0),
        COUNT(*) FILTER (WHERE evaluado = FALSE)
      INTO v_prize, v_pending
      FROM public.apuestas
      WHERE ticket_id = v_tid;

      v_status := CASE
        WHEN v_prize > 0 THEN 'premiado'
        WHEN v_pending = 0 THEN 'no_premiado'
        ELSE 'pendiente'
      END;

      UPDATE public.tickets
      SET premio_total = ROUND(v_prize, 2), estado = v_status
      WHERE id = v_tid
        AND estado NOT IN ('anulado', 'pagado');
    END LOOP;
  END IF;

  -- Contar ganadores directos + tripletas/terminales ganadoras cuya ventana de 11 sorteos incluye este sorteo
  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_cnt, v_tot_pay
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
  WHERE t.estado <> 'anulado'
    AND a.es_ganador = TRUE
    AND (
      (
        a.producto_id = p_product_id
        AND a.fecha_sorteo = p_draw_date
        AND a.hora_sorteo = p_draw_time
        AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
      )
      OR (
        ls.producto_referencia_id = p_product_id
        AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
        AND a.fecha_sorteo = p_draw_date
        AND a.hora_sorteo = p_draw_time
      )
      OR (
        COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
        AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
        AND a.fecha_sorteo BETWEEN (p_draw_date - INTERVAL '14 days')::DATE AND p_draw_date
        AND p_winning_number = ANY(
          SELECT jsonb_array_elements_text(COALESCE(a.selecciones_json, '[]'::jsonb))
        )
        AND EXISTS (
          SELECT 1
          FROM public.mhplay_tripleta_window_slots(
            COALESCE(ref.horarios_json, ls.horarios_json),
            a.fecha_sorteo,
            a.hora_sorteo,
            11
          ) ws
          WHERE ws.slot_date = p_draw_date
            AND ws.slot_time = p_draw_time
        )
      )
    );

  RETURN QUERY SELECT COALESCE(v_win_cnt, 0), ROUND(COALESCE(v_tot_pay, 0), 2);
END;
$$;

-- 4. Actualizar protección de edición de resultados para incluir Tripletas activas en ventana de 11 sorteos
CREATE OR REPLACE FUNCTION public.mhplay_master_publish_or_edit_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT,
  p_origen TEXT DEFAULT 'manual',
  p_provider_id BIGINT DEFAULT NULL,
  p_raw_payload JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_origen TEXT := CASE WHEN p_origen = 'api' THEN 'api' ELSE 'manual' END;
  v_existing public.sorteo_results;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_result_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_spec := public.mhplay_resolve_play_spec(v_prod, p_winning_number, NULL);
  IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Número ganador inválido.') USING ERRCODE = 'P0001';
  END IF;
  v_num := v_spec ->> 'normalized';
  v_animal := v_spec ->> 'display_name';

  SELECT * INTO v_existing
  FROM public.sorteo_results
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  IF v_existing.id IS NOT NULL AND v_existing.numero_ganador <> v_num THEN
    IF EXISTS (
      SELECT 1
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
      WHERE t.estado = 'pagado'
        AND (
          (
            a.producto_id = p_product_id
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
            AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
          )
          OR (
            ls.producto_referencia_id = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
          )
          OR (
            COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
            AND a.fecha_sorteo BETWEEN (v_date - INTERVAL '14 days')::DATE AND v_date
            AND EXISTS (
              SELECT 1
              FROM public.mhplay_tripleta_window_slots(
                COALESCE(ref.horarios_json, ls.horarios_json),
                a.fecha_sorteo,
                a.hora_sorteo,
                11
              ) ws
              WHERE ws.slot_date = v_date
                AND ws.slot_time = v_time
            )
          )
        )
    ) THEN
      RAISE EXCEPTION 'No es posible editar este resultado porque ya existen tickets pagados en taquilla para este sorteo.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal, 0, 0, v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador;

  SELECT c.winning_tickets_count, c.total_payout
  INTO v_win_count, v_total_payout
  FROM public.mhplay_evaluate_draw_cascade(p_product_id, v_date, v_time, v_num) c;

  UPDATE public.resultados_sorteos
  SET tickets_ganadores = v_win_count, total_premios = v_total_payout
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, provider_id, raw_payload,
    publicado_por_id, editado_por_id, editado_at
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    v_win_count, v_total_payout, v_origen, p_provider_id, p_raw_payload,
    v_me.id, CASE WHEN v_existing.id IS NOT NULL THEN v_me.id ELSE NULL END,
    CASE WHEN v_existing.id IS NOT NULL THEN NOW() ELSE NULL END
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios,
    origen = EXCLUDED.origen,
    provider_id = COALESCE(EXCLUDED.provider_id, public.sorteo_results.provider_id),
    raw_payload = COALESCE(EXCLUDED.raw_payload, public.sorteo_results.raw_payload),
    editado_por_id = v_me.id,
    editado_at = NOW()
  RETURNING id INTO v_result_id;

  RETURN jsonb_build_object(
    'edited', (v_existing.id IS NOT NULL),
    'result', (
      SELECT jsonb_build_object(
        'id', sr.id,
        'product_id', sr.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', sr.fecha_sorteo::text,
        'draw_time', sr.hora_sorteo,
        'winning_number', sr.numero_ganador,
        'winning_animal', sr.animal_ganador,
        'winning_tickets_count', sr.tickets_ganadores,
        'total_payout', sr.total_premios::float8,
        'origen', sr.origen,
        'provider_id', sr.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = sr.provider_id),
        'published_by_name', v_me.nombre,
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = sr.editado_por_id),
        'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.sorteo_results sr WHERE sr.id = v_result_id
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 016_mhplay_full_catalog_sync_retention.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 016: Catálogo Completo (Animalitos / Triples / Terminales),
-- Sincronización Dual Lotería de Hoy ↔ TuAzar y Retención Histórica >= 15 Días
-- ============================================================================
-- Incluye:
--   1) Trazabilidad de conciliación cruzada (conciliacion_estado, fuente_secundaria,
--      numero_secundario) e índices compuestos permanentes (>= 15 días, sin purga).
--   2) Actualización de conjuntos dinámicos (standard_38, mega_40, extended_77, centena_100)
--      y carga completa de todos los productos de loteriadehoy.com y resultados.tuazar.com.
--   3) Soporte de productos mega_40 / centena_100 en mhplay_create_product y nombre
--      oficial de animalito en mhplay_master_publish_or_edit_draw con protección manual.
--   4) Consultas por rango de fechas (p_from / p_to) en mhplay_get_draws,
--      mhplay_master_get_sorteo_results y mhplay_get_tickets (sin truncamiento).
--   5) Seed idempotente de fuentes principales y de respaldo en api_providers.
-- ============================================================================

-- 1. Columnas de conciliación cruzada e índices permanentes de retención (>= 15 días)
DO $$
BEGIN
  ALTER TABLE public.sorteo_results
    ADD COLUMN IF NOT EXISTS conciliacion_estado TEXT NOT NULL DEFAULT 'unico',
    ADD COLUMN IF NOT EXISTS fuente_secundaria TEXT DEFAULT NULL,
    ADD COLUMN IF NOT EXISTS numero_secundario TEXT DEFAULT NULL;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.sorteo_results'::regclass
      AND conname = 'sorteo_results_conciliacion_estado_check'
  ) THEN
    ALTER TABLE public.sorteo_results
      ADD CONSTRAINT sorteo_results_conciliacion_estado_check
      CHECK (conciliacion_estado IN ('unico', 'coincide', 'discrepancia', 'manual'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_resultados_sorteos_fecha_prod
  ON public.resultados_sorteos (fecha_sorteo DESC, producto_id, hora_sorteo);

CREATE INDEX IF NOT EXISTS idx_sorteo_results_fecha_prod
  ON public.sorteo_results (fecha_sorteo DESC, producto_id, hora_sorteo);

CREATE INDEX IF NOT EXISTS idx_apuestas_fecha_prod_hora
  ON public.apuestas (fecha_sorteo DESC, producto_id, hora_sorteo);

CREATE INDEX IF NOT EXISTS idx_tickets_created_estado
  ON public.tickets (created_at DESC, estado);

-- Garantía explícita en catálogo de tipos de juego
UPDATE public.tipos_juego
SET
  descripcion = 'Apuesta directa de 1 figura o número por sorteo (0, 00, 01–36 / 01–40 / 01–75 / 01–99).',
  updated_at = NOW()
WHERE codigo = 'ANIMALITOS';

-- 2. Catálogo completo dinámico de Productos (Animalitos, Triples, Terminales y Tripletas)
DO $$
DECLARE
  v_anim_id BIGINT;
  v_trip_id BIGINT;
  v_term_id BIGINT;
  v_tripleta_id BIGINT;
  v_std_38 JSONB;
  v_mega_40 JSONB;
  v_ext_77 JSONB;
  v_cent_100 JSONB;
  v_selva_103 JSONB;
  v_h_8_19 JSONB := '["08:00","09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb;
  v_h_9_19 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb;
  v_h_9_20 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00","20:00"]'::jsonb;
  v_h_9_21 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00","20:00","21:00"]'::jsonb;
  v_h_8_18 JSONB := '["08:00","09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00"]'::jsonb;
  v_h_9_18 JSONB := '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00"]'::jsonb;
  v_h_805_1905 JSONB := '["08:05","09:05","10:05","11:05","12:05","13:05","14:05","15:05","16:05","17:05","18:05","19:05"]'::jsonb;
  v_h_805_1805 JSONB := '["08:05","09:05","10:05","11:05","12:05","13:05","14:05","15:05","16:05","17:05","18:05"]'::jsonb;
  v_h_810_1910 JSONB := '["08:10","09:10","10:10","11:10","12:10","13:10","14:10","15:10","16:10","17:10","18:10","19:10"]'::jsonb;
  v_h_910_1910 JSONB := '["09:10","10:10","11:10","12:10","13:10","14:10","15:10","16:10","17:10","18:10","19:10"]'::jsonb;
  v_h_815_1915 JSONB := '["08:15","09:15","10:15","11:15","12:15","13:15","14:15","15:15","16:15","17:15","18:15","19:15"]'::jsonb;
  v_h_815_2015 JSONB := '["08:15","09:15","10:15","11:15","12:15","13:15","14:15","15:15","16:15","17:15","18:15","19:15","20:15"]'::jsonb;
  v_h_915_1815 JSONB := '["09:15","10:15","11:15","12:15","13:15","14:15","15:15","16:15","17:15","18:15"]'::jsonb;
  v_h_830_1930 JSONB := '["08:30","09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30"]'::jsonb;
  v_h_830_2030 JSONB := '["08:30","09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30","20:30"]'::jsonb;
  v_h_930_1830 JSONB := '["09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30"]'::jsonb;
  v_h_930_2030 JSONB := '["09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30","20:30"]'::jsonb;
  v_h_940_1940 JSONB := '["09:40","10:40","11:40","12:40","13:40","14:40","15:40","16:40","17:40","18:40","19:40"]'::jsonb;
  v_h_855_1955 JSONB := '["08:55","09:55","10:55","11:55","12:55","13:55","14:55","15:55","16:55","17:55","18:55","19:55"]'::jsonb;
BEGIN
  SELECT id INTO v_anim_id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;
  SELECT id INTO v_trip_id FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1;
  SELECT id INTO v_term_id FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
  SELECT id INTO v_tripleta_id FROM public.tipos_juego WHERE codigo = 'TRIPLETAS' LIMIT 1;

  v_std_38 := '[
    {"number":"0","name":"Delfín"},{"number":"00","name":"Ballena"},
    {"number":"01","name":"Carnero"},{"number":"02","name":"Toro"},{"number":"03","name":"Ciempiés"},
    {"number":"04","name":"Alacrán"},{"number":"05","name":"León"},{"number":"06","name":"Rana"},
    {"number":"07","name":"Perico"},{"number":"08","name":"Ratón"},{"number":"09","name":"Águila"},
    {"number":"10","name":"Tigre"},{"number":"11","name":"Gato"},{"number":"12","name":"Caballo"},
    {"number":"13","name":"Mono"},{"number":"14","name":"Paloma"},{"number":"15","name":"Zorro"},
    {"number":"16","name":"Oso"},{"number":"17","name":"Pavo"},{"number":"18","name":"Burro"},
    {"number":"19","name":"Chivo"},{"number":"20","name":"Cochino"},{"number":"21","name":"Gallo"},
    {"number":"22","name":"Camello"},{"number":"23","name":"Cebra"},{"number":"24","name":"Iguana"},
    {"number":"25","name":"Gallina"},{"number":"26","name":"Vaca"},{"number":"27","name":"Perro"},
    {"number":"28","name":"Zamuro"},{"number":"29","name":"Elefante"},{"number":"30","name":"Caimán"},
    {"number":"31","name":"Lapa"},{"number":"32","name":"Ardilla"},{"number":"33","name":"Pescado"},
    {"number":"34","name":"Venado"},{"number":"35","name":"Jirafa"},{"number":"36","name":"Culebra"}
  ]'::jsonb;

  v_mega_40 := v_std_38 || '[
    {"number":"37","name":"Hormiga"},{"number":"38","name":"Búho"},
    {"number":"39","name":"Conejo"},{"number":"40","name":"Avispa"}
  ]'::jsonb;

  v_ext_77 := v_std_38 || '[
    {"number":"37","name":"Hormiga"},{"number":"38","name":"Escorpión"},{"number":"39","name":"Conejo"},
    {"number":"40","name":"Avispa"},{"number":"41","name":"Canguro"},{"number":"42","name":"Tucán"},
    {"number":"43","name":"Mariposa"},{"number":"44","name":"Chigüire"},{"number":"45","name":"Garza"},
    {"number":"46","name":"Puma"},{"number":"47","name":"Pavo Real"},{"number":"48","name":"Puercoespín"},
    {"number":"49","name":"Pereza"},{"number":"50","name":"Canario"},{"number":"51","name":"Pelícano"},
    {"number":"52","name":"Pulpo"},{"number":"53","name":"Caracol"},{"number":"54","name":"Grillo"},
    {"number":"55","name":"Oso Hormiguero"},{"number":"56","name":"Tiburón"},{"number":"57","name":"Pato"},
    {"number":"58","name":"Ciervo"},{"number":"59","name":"Pantera"},{"number":"60","name":"Camaleón"},
    {"number":"61","name":"Panda"},{"number":"62","name":"Cachicamo"},{"number":"63","name":"Cangrejo"},
    {"number":"64","name":"Gavilán"},{"number":"65","name":"Araña"},{"number":"66","name":"Lobo"},
    {"number":"67","name":"Avestruz"},{"number":"68","name":"Jaguar"},{"number":"69","name":"Nutria"},
    {"number":"70","name":"Bisonte"},{"number":"71","name":"Guacamaya"},{"number":"72","name":"Gorila"},
    {"number":"73","name":"Hipopótamo"},{"number":"74","name":"Turpial"},{"number":"75","name":"Guácharo"}
  ]'::jsonb;

  v_cent_100 := v_ext_77 || '[
    {"number":"76","name":"Gallo Negro"},{"number":"77","name":"León Blanco"},{"number":"78","name":"Gavilán Real"},
    {"number":"79","name":"Fénix"},{"number":"80","name":"Murciélago"},{"number":"81","name":"Pelícano Real"},
    {"number":"82","name":"Búfalo"},{"number":"83","name":"Búho"},{"number":"84","name":"Pavo Real Blanco"},
    {"number":"85","name":"Tucán Dorado"},{"number":"86","name":"Pantera Negra"},{"number":"87","name":"Águila Real"},
    {"number":"88","name":"Tigre Blanco"},{"number":"89","name":"Anguila"},{"number":"90","name":"Cobra"},
    {"number":"91","name":"Puma Dorado"},{"number":"92","name":"Delfín Rosado"},{"number":"93","name":"Ballena Azul"},
    {"number":"94","name":"Alacrán Rojo"},{"number":"95","name":"Caimán Verde"},{"number":"96","name":"Venado Real"},
    {"number":"97","name":"Loro"},{"number":"98","name":"Tiburón Blanco"},{"number":"99","name":"Centena Dorada"}
  ]'::jsonb;

  v_selva_103 := v_std_38 || '[
    {"number":"37","name":"Tortuga"},{"number":"38","name":"Búfalo"},{"number":"39","name":"Lechuza"},
    {"number":"40","name":"Avispa"},{"number":"41","name":"Canguro"},{"number":"42","name":"Tucán"},
    {"number":"43","name":"Mariposa"},{"number":"44","name":"Chigüire"},{"number":"45","name":"Garza"},
    {"number":"46","name":"Puma"},{"number":"47","name":"Pavo Real"},{"number":"48","name":"Puercoespín"},
    {"number":"49","name":"Pereza"},{"number":"50","name":"Canario"},{"number":"51","name":"Pelícano"},
    {"number":"52","name":"Pulpo"},{"number":"53","name":"Caracol"},{"number":"54","name":"Grillo"},
    {"number":"55","name":"Oso Hormiguero"},{"number":"56","name":"Tiburón"},{"number":"57","name":"Pato"},
    {"number":"58","name":"Hormiga"},{"number":"59","name":"Pantera"},{"number":"60","name":"Camaleón"},
    {"number":"61","name":"Panda"},{"number":"62","name":"Cachicamo"},{"number":"63","name":"Cangrejo"},
    {"number":"64","name":"Gavilán"},{"number":"65","name":"Araña"},{"number":"66","name":"Lobo"},
    {"number":"67","name":"Avestruz"},{"number":"68","name":"Jaguar"},{"number":"69","name":"Conejo"},
    {"number":"70","name":"Bisonte"},{"number":"71","name":"Guacamaya"},{"number":"72","name":"Gorila"},
    {"number":"73","name":"Hipopótamo"},{"number":"74","name":"Turpial"},{"number":"75","name":"Guácharo"},
    {"number":"76","name":"Rinoceronte"},{"number":"77","name":"Pingüino"},{"number":"78","name":"Antílope"},
    {"number":"79","name":"Calamar"},{"number":"80","name":"Murciélago"},{"number":"81","name":"Cuervo"},
    {"number":"82","name":"Cucaracha"},{"number":"83","name":"Búho"},{"number":"84","name":"Camarón"},
    {"number":"85","name":"Hamster"},{"number":"86","name":"Buey"},{"number":"87","name":"Cabra"},
    {"number":"88","name":"Erizo de mar"},{"number":"89","name":"Anguila"},{"number":"90","name":"Hurón"},
    {"number":"91","name":"Morrocoy"},{"number":"92","name":"Cisne"},{"number":"93","name":"Gaviota"},
    {"number":"94","name":"Paují"},{"number":"95","name":"Escarabajo"},{"number":"96","name":"Caballito de mar"},
    {"number":"97","name":"Loro"},{"number":"98","name":"Cocodrilo"},{"number":"99","name":"Halcón"},
    {"number":"A","name":"Comodín A (Leoncito)","multiplier":160},
    {"number":"B","name":"Comodín B (Selva Plus)","multiplier":200}
  ]'::jsonb;

  -- A) Actualizar productos Animalitos existentes (conservar IDs y tickets previos)
  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    conjunto_animales = 'standard_38',
    animales_json = v_std_38,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo IN ('LA', 'GR');

  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    conjunto_animales = 'extended_77',
    animales_json = v_ext_77,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'GA';

  UPDATE public.loterias_sorteos
  SET
    multiplicador = 80,
    horarios_json = v_h_815_2015,
    conjunto_animales = 'selva_103',
    animales_json = v_selva_103,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'SP';

  UPDATE public.loterias_sorteos
  SET
    nombre = 'El Guacharito Millonario',
    horarios_json = v_h_830_1930,
    conjunto_animales = 'centena_100',
    animales_json = v_cent_100,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'GU';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    conjunto_animales = 'centena_100',
    animales_json = v_cent_100,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'LC';

  -- Actualizar horarios de Tripletas base (TLA, TGR, TGA) para incluir 08:00 AM
  UPDATE public.loterias_sorteos
  SET horarios_json = v_h_8_19
  WHERE codigo IN ('TLA', 'TGR', 'TGA')
    AND tipo_juego_id = v_tripleta_id;

  -- B) Insertar Animalitos faltantes de loteriadehoy.com y resultados.tuazar.com
  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max
  )
  VALUES
    ('LA2', 'Lotto Activo 2 (Monje Millonario)', 60, 'extended_77', v_ext_77, v_h_805_1905, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CP', 'Cantera Plus / Centena Plus', 80, 'centena_100', v_cent_100, v_h_815_1915, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LAI', 'Lotto Activo RD Int', 30, 'standard_38', v_std_38, v_h_830_1930, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LARD', 'Lotto Activo RDominicana', 30, 'standard_38', v_std_38, v_h_855_1955, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('MA40', 'Mega Animal 40', 32, 'mega_40', v_mega_40, v_h_9_20, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CA', 'Cinturón / Centena Animalitos', 80, 'centena_100', v_cent_100, v_h_8_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CHA', 'Chance con Animalitos', 30, 'mega_40', v_mega_40, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('CHB', 'Chance con Animalitos B', 30, 'mega_40', v_mega_40, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('RA', 'Ruleta Activa', 30, 'standard_38', v_std_38, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('RR', 'Ruleta Royal', 30, 'standard_38', v_std_38, v_h_830_2030, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('GM', 'Granja Millonaria', 30, 'standard_38', v_std_38, v_h_9_20, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('GMZ', 'Granja Millonaria (Granjazo)', 60, 'extended_77', v_ext_77, v_h_930_2030, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LRA', 'La Ricachona (Animalitos)', 30, 'standard_38', v_std_38, v_h_810_1910, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('JM', 'Jungla Millonaria', 30, 'standard_38', v_std_38, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('ARJ', 'El Arrejuntao (Animalitos)', 60, 'centena_100', v_cent_100, '["10:00","13:00","16:00","19:00","23:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('TGN', 'Tropi Gana', 30, 'standard_38', v_std_38, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('GTZ', 'Gatazo', 60, 'extended_77', v_ext_77, v_h_940_1940, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('LGT', 'Lotto Gato', 30, 'centena_100', v_cent_100, v_h_910_1910, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('AOF', 'Animalitos Oriente - Fieras', 30, 'standard_38', v_std_38, v_h_9_18, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('AOB', 'Animalitos Oriente - Bichitos', 30, 'standard_38', v_std_38, v_h_915_1815, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('AOM', 'Animalitos Oriente - Mascotas', 30, 'standard_38', v_std_38, v_h_930_1830, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000),
    ('TPP', 'Triple Popular (Animalitos)', 30, 'standard_38', v_std_38, v_h_9_21, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_anim_id, 1, 15, 5000)
  ON CONFLICT (codigo) DO UPDATE SET
    nombre = EXCLUDED.nombre,
    conjunto_animales = EXCLUDED.conjunto_animales,
    animales_json = EXCLUDED.animales_json,
    horarios_json = EXCLUDED.horarios_json,
    auto_premiar_api = TRUE,
    tipo_juego_id = EXCLUDED.tipo_juego_id;

  -- C) Actualizar Triples existentes
  UPDATE public.loterias_sorteos
  SET
    nombre = 'Trío Activo / El Patronus',
    horarios_json = v_h_8_19,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TA';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = v_h_8_19,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TF';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = '["12:45","16:45","19:05"]'::jsonb,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TZ';

  UPDATE public.loterias_sorteos
  SET
    nombre = 'Triple Chance / En Línea',
    horarios_json = v_h_9_19,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TC';

  UPDATE public.loterias_sorteos
  SET
    horarios_json = '["10:00","12:00","14:00","16:00","19:00"]'::jsonb,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_trip_id)
  WHERE codigo = 'TZM';

  -- D) Insertar Triples faltantes de loteriadehoy.com y resultados.tuazar.com
  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max
  )
  VALUES
    ('TT', 'Triple Táchira', 600, 'triple_1000', '[]'::jsonb, '["13:15","16:45","22:10"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TDR', 'Triple Dorado', 600, 'triple_1000', '[]'::jsonb, '["08:00","09:00","10:00","11:00","13:00","14:00","15:00","16:00","17:00","18:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TCC', 'Triple Caracas', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:30","19:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TCL', 'Triple Caliente', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:30","19:10"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('LRT', 'La Ricachona (Triple)', 600, 'triple_1000', '[]'::jsonb, v_h_805_1905, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TPC', 'Triple Centena', 600, 'triple_1000', '[]'::jsonb, v_h_8_18, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TLG', 'Triple Lago', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:30","22:15"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TGN3', 'Triple Gana', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:00","22:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TGT3', 'Triple Gato', 600, 'triple_1000', '[]'::jsonb, '["12:45","16:45","19:45"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TFT', 'Triple Fortuna', 600, 'triple_1000', '[]'::jsonb, '["10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('SGN', 'Super Gana', 600, 'triple_1000', '[]'::jsonb, '["13:00","16:00","22:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('NPG', 'Ñapa Gana', 600, 'triple_1000', '[]'::jsonb, v_h_9_19, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('TPL', 'Triple Popular (Triples)', 600, 'triple_1000', '[]'::jsonb, v_h_9_21, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000),
    ('ARJ3', 'El Arrejuntao (Triple)', 600, 'triple_1000', '[]'::jsonb, '["10:00","13:00","16:00","19:00","23:00"]'::jsonb, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_trip_id, 1, 15, 5000)
  ON CONFLICT (codigo) DO UPDATE SET
    nombre = EXCLUDED.nombre,
    horarios_json = EXCLUDED.horarios_json,
    auto_premiar_api = TRUE,
    tipo_juego_id = EXCLUDED.tipo_juego_id;

  -- E) Insertar Terminales (2 dígitos 00–99) de loteriadehoy.com
  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max
  )
  VALUES
    ('TMT', 'Terminal Trío', 60, 'terminal_100', '[]'::jsonb, v_h_8_18, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_term_id, 1, 15, 5000),
    ('TMG', 'Terminal La Granjita', 60, 'terminal_100', '[]'::jsonb, v_h_805_1805, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_term_id, 1, 15, 5000),
    ('LRC', 'La Ruca', 60, 'terminal_100', '[]'::jsonb, v_h_915_1815, 5, 1, 5000, 'Bs.', TRUE, FALSE, TRUE, v_term_id, 1, 15, 5000)
  ON CONFLICT (codigo) DO UPDATE SET
    nombre = EXCLUDED.nombre,
    horarios_json = EXCLUDED.horarios_json,
    auto_premiar_api = TRUE,
    tipo_juego_id = EXCLUDED.tipo_juego_id;
END $$;

-- 3. Actualizar mhplay_create_product para soportar mega_40 y centena_100 dinámicamente
DROP FUNCTION IF EXISTS public.mhplay_create_product(
  TEXT, TEXT, NUMERIC, TEXT, JSONB, JSONB, INTEGER, NUMERIC, NUMERIC, TEXT,
  BIGINT, INTEGER, NUMERIC, NUMERIC, BIGINT
);

CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.',
  p_tipo_juego_id BIGINT DEFAULT NULL,
  p_selecciones_por_jugada INTEGER DEFAULT NULL,
  p_comision_base_pct NUMERIC DEFAULT NULL,
  p_cupo_base_max NUMERIC DEFAULT NULL,
  p_producto_referencia_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_tj public.tipos_juego;
  v_ref public.loterias_sorteos;
  v_set TEXT;
  v_animals JSONB;
  v_sel INTEGER;
  v_com NUMERIC;
  v_cupo NUMERIC;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF p_tipo_juego_id IS NOT NULL THEN
    SELECT * INTO v_tj FROM public.tipos_juego WHERE id = p_tipo_juego_id;
  END IF;
  IF v_tj.id IS NULL THEN
    IF p_animal_set = 'triple_1000' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1;
    ELSIF p_animal_set = 'terminal_100' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
    ELSE
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;
    END IF;
  END IF;

  IF p_producto_referencia_id IS NOT NULL THEN
    SELECT * INTO v_ref FROM public.loterias_sorteos WHERE id = p_producto_referencia_id;
  END IF;

  v_set := COALESCE(
    NULLIF(TRIM(COALESCE(p_animal_set, '')), ''),
    v_ref.conjunto_animales,
    v_tj.conjunto_elementos,
    'standard_38'
  );

  IF v_set IN ('triple_1000', 'terminal_100') OR v_tj.formato_numero IN ('triple_3d', 'dos_digitos') THEN
    v_animals := '[]'::jsonb;
  ELSIF v_ref.id IS NOT NULL AND jsonb_array_length(COALESCE(v_ref.animales_json, '[]'::jsonb)) > 0 AND p_animals IS NULL THEN
    v_animals := v_ref.animales_json;
    v_set := v_ref.conjunto_animales;
  ELSIF v_set = 'selva_103' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE conjunto_animales = 'selva_103' LIMIT 1;
  ELSIF v_set = 'centena_100' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE conjunto_animales = 'centena_100' LIMIT 1;
  ELSIF v_set = 'mega_40' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE conjunto_animales = 'mega_40' LIMIT 1;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  v_sel := GREATEST(1, LEAST(10, COALESCE(p_selecciones_por_jugada, v_tj.selecciones_por_jugada, 1)));
  v_com := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_base_pct, v_tj.comision_base_pct, 15))), 2);
  v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_base_max, p_max_bet, v_tj.cupo_base_max, 5000)), 2);

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(10000, COALESCE(p_payout_multiplier, v_tj.multiplicador_defecto, 30))),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, v_cupo, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE, FALSE,
    v_tj.id, v_sel, v_com, v_cupo, v_ref.id
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object('product', public.mhplay_format_product(v_created));
END;
$$;

-- 4. Actualizar mhplay_master_publish_or_edit_draw con:
--    * Protección automática de ediciones manuales (p_skip_if_manual)
--    * Estado de conciliación dual (conciliacion_estado, fuente_secundaria, numero_secundario)
--    * Preservación del nombre oficial de animalito recibido de las fuentes
--    * Preservación de la evaluación en cascada (incluyendo Tripletas de 11 sorteos)
DROP FUNCTION IF EXISTS public.mhplay_master_publish_or_edit_draw(
  BIGINT, TEXT, TEXT, TEXT, TEXT, BIGINT, JSONB
);

CREATE OR REPLACE FUNCTION public.mhplay_master_publish_or_edit_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT,
  p_origen TEXT DEFAULT 'manual',
  p_provider_id BIGINT DEFAULT NULL,
  p_raw_payload JSONB DEFAULT NULL,
  p_skip_if_manual BOOLEAN DEFAULT FALSE,
  p_conciliacion_estado TEXT DEFAULT NULL,
  p_fuente_secundaria TEXT DEFAULT NULL,
  p_numero_secundario TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_payload_animal TEXT := LEFT(TRIM(COALESCE(p_raw_payload ->> 'animal_name', '')), 40);
  v_origen TEXT := CASE WHEN p_origen = 'api' THEN 'api' ELSE 'manual' END;
  v_conciliacion TEXT := CASE
    WHEN p_conciliacion_estado IN ('unico', 'coincide', 'discrepancia', 'manual') THEN p_conciliacion_estado
    WHEN p_origen = 'api' THEN 'unico'
    ELSE 'manual'
  END;
  v_existing public.sorteo_results;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_result_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF v_origen = 'manual' THEN
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
      RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF v_time !~ '^([01]\d|2[0-3]):[0-5]\d$' THEN
      RAISE EXCEPTION 'Horario "%" inválido para sincronización automática.', v_time USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_spec := public.mhplay_resolve_play_spec(v_prod, p_winning_number, NULL);
  IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Número ganador inválido.') USING ERRCODE = 'P0001';
  END IF;
  v_num := v_spec ->> 'normalized';
  v_animal := v_spec ->> 'display_name';

  IF v_payload_animal <> ''
     AND v_prod.conjunto_animales NOT IN ('triple_1000', 'terminal_100')
     AND COALESCE(v_prod.selecciones_por_jugada, 1) = 1
     AND (v_prod.conjunto_animales IN ('centena_100', 'mega_40', 'custom') OR v_animal LIKE '#%') THEN
    v_animal := v_payload_animal;
  END IF;

  SELECT * INTO v_existing
  FROM public.sorteo_results
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  IF COALESCE(p_skip_if_manual, FALSE)
     AND v_existing.id IS NOT NULL
     AND (v_existing.origen = 'manual' OR v_existing.editado_at IS NOT NULL) THEN
    RETURN jsonb_build_object(
      'edited', FALSE,
      'skipped_manual', TRUE,
      'result', jsonb_build_object(
        'id', v_existing.id,
        'product_id', v_existing.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', v_existing.fecha_sorteo::text,
        'draw_time', v_existing.hora_sorteo,
        'winning_number', v_existing.numero_ganador,
        'winning_animal', v_existing.animal_ganador,
        'winning_tickets_count', v_existing.tickets_ganadores,
        'total_payout', v_existing.total_premios::float8,
        'origen', v_existing.origen,
        'conciliacion_estado', v_existing.conciliacion_estado,
        'fuente_secundaria', v_existing.fuente_secundaria,
        'numero_secundario', v_existing.numero_secundario,
        'provider_id', v_existing.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = v_existing.provider_id),
        'published_by_name', COALESCE((SELECT nombre FROM public.usuarios WHERE id = v_existing.publicado_por_id), 'Sistema API'),
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = v_existing.editado_por_id),
        'editado_at', CASE WHEN v_existing.editado_at IS NOT NULL THEN to_char(v_existing.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(v_existing.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
    );
  END IF;

  IF v_existing.id IS NOT NULL AND v_existing.numero_ganador <> v_num THEN
    IF EXISTS (
      SELECT 1
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
      WHERE t.estado = 'pagado'
        AND (
          (
            a.producto_id = p_product_id
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
            AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
          )
          OR (
            ls.producto_referencia_id = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
          )
          OR (
            COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
            AND a.fecha_sorteo BETWEEN (v_date - INTERVAL '14 days')::DATE AND v_date
            AND EXISTS (
              SELECT 1
              FROM public.mhplay_tripleta_window_slots(
                COALESCE(ref.horarios_json, ls.horarios_json),
                a.fecha_sorteo,
                a.hora_sorteo,
                11
              ) ws
              WHERE ws.slot_date = v_date
                AND ws.slot_time = v_time
            )
          )
        )
    ) THEN
      RAISE EXCEPTION 'No es posible editar este resultado porque ya existen tickets pagados en taquilla para este sorteo.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal, 0, 0, v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador;

  SELECT c.winning_tickets_count, c.total_payout
  INTO v_win_count, v_total_payout
  FROM public.mhplay_evaluate_draw_cascade(p_product_id, v_date, v_time, v_num) c;

  UPDATE public.resultados_sorteos
  SET tickets_ganadores = v_win_count, total_premios = v_total_payout
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, conciliacion_estado,
    fuente_secundaria, numero_secundario, provider_id, raw_payload,
    publicado_por_id, editado_por_id, editado_at
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    v_win_count, v_total_payout, v_origen, v_conciliacion,
    NULLIF(LEFT(TRIM(COALESCE(p_fuente_secundaria, '')), 60), ''),
    NULLIF(LEFT(TRIM(COALESCE(p_numero_secundario, '')), 20), ''),
    p_provider_id, p_raw_payload,
    v_me.id,
    CASE WHEN v_existing.id IS NOT NULL THEN v_me.id ELSE NULL END,
    CASE WHEN v_existing.id IS NOT NULL THEN NOW() ELSE NULL END
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios,
    origen = EXCLUDED.origen,
    conciliacion_estado = EXCLUDED.conciliacion_estado,
    fuente_secundaria = COALESCE(EXCLUDED.fuente_secundaria, public.sorteo_results.fuente_secundaria),
    numero_secundario = COALESCE(EXCLUDED.numero_secundario, public.sorteo_results.numero_secundario),
    provider_id = COALESCE(EXCLUDED.provider_id, public.sorteo_results.provider_id),
    raw_payload = COALESCE(EXCLUDED.raw_payload, public.sorteo_results.raw_payload),
    editado_por_id = CASE WHEN v_origen = 'manual' OR public.sorteo_results.numero_ganador <> EXCLUDED.numero_ganador THEN v_me.id ELSE public.sorteo_results.editado_por_id END,
    editado_at = CASE WHEN v_origen = 'manual' OR public.sorteo_results.numero_ganador <> EXCLUDED.numero_ganador THEN NOW() ELSE public.sorteo_results.editado_at END
  RETURNING id INTO v_result_id;

  RETURN jsonb_build_object(
    'edited', (v_existing.id IS NOT NULL),
    'skipped_manual', FALSE,
    'result', (
      SELECT jsonb_build_object(
        'id', sr.id,
        'product_id', sr.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', sr.fecha_sorteo::text,
        'draw_time', sr.hora_sorteo,
        'winning_number', sr.numero_ganador,
        'winning_animal', sr.animal_ganador,
        'winning_tickets_count', sr.tickets_ganadores,
        'total_payout', sr.total_premios::float8,
        'origen', sr.origen,
        'conciliacion_estado', sr.conciliacion_estado,
        'fuente_secundaria', sr.fuente_secundaria,
        'numero_secundario', sr.numero_secundario,
        'provider_id', sr.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = sr.provider_id),
        'published_by_name', v_me.nombre,
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = sr.editado_por_id),
        'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.sorteo_results sr WHERE sr.id = v_result_id
    )
  );
END;
$$;

-- 5. Consultas históricas de >= 15 días sin truncamiento en Resultados y Tickets
DROP FUNCTION IF EXISTS public.mhplay_master_get_sorteo_results(TEXT, BIGINT);
CREATE OR REPLACE FUNCTION public.mhplay_master_get_sorteo_results(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'results', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', sr.id,
          'product_id', sr.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'draw_date', sr.fecha_sorteo::text,
          'draw_time', sr.hora_sorteo,
          'winning_number', sr.numero_ganador,
          'winning_animal', sr.animal_ganador,
          'winning_tickets_count', sr.tickets_ganadores,
          'total_payout', sr.total_premios::float8,
          'origen', sr.origen,
          'conciliacion_estado', sr.conciliacion_estado,
          'fuente_secundaria', sr.fuente_secundaria,
          'numero_secundario', sr.numero_secundario,
          'provider_id', sr.provider_id,
          'provider_name', ap.nombre,
          'published_by_name', COALESCE(pub.nombre, 'Sistema API'),
          'editado_by_name', ed.nombre,
          'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
          'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY sr.fecha_sorteo DESC, sr.hora_sorteo DESC, sr.id DESC
      )
      FROM (
        SELECT *
        FROM public.sorteo_results
        WHERE (v_from IS NULL OR fecha_sorteo >= v_from)
          AND (v_to IS NULL OR fecha_sorteo <= v_to)
          AND (v_from IS NOT NULL OR v_to IS NOT NULL OR v_date IS NULL OR fecha_sorteo = v_date)
          AND (COALESCE(p_product_id, 0) = 0 OR producto_id = p_product_id)
        ORDER BY fecha_sorteo DESC, hora_sorteo DESC, id DESC
        LIMIT 5000
      ) sr
      JOIN public.loterias_sorteos ls ON ls.id = sr.producto_id
      LEFT JOIN public.api_providers ap ON ap.id = sr.provider_id
      LEFT JOIN public.usuarios pub ON pub.id = sr.publicado_por_id
      LEFT JOIN public.usuarios ed ON ed.id = sr.editado_por_id
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_get_draws(TEXT, BIGINT);
CREATE OR REPLACE FUNCTION public.mhplay_get_draws(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'draws', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', r.id,
          'product_id', r.producto_id,
          'product_name', r.product_name,
          'product_code', r.product_code,
          'draw_date', r.fecha_sorteo::text,
          'draw_time', r.hora_sorteo,
          'winning_number', r.numero_ganador,
          'winning_animal', r.animal_ganador,
          'winning_tickets_count', r.tickets_ganadores,
          'total_payout', r.total_premios::float8,
          'published_by_name', r.published_by_name,
          'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
      )
      FROM (
        SELECT r.*, ls.nombre AS product_name, ls.codigo AS product_code, u.nombre AS published_by_name
        FROM public.resultados_sorteos r
        JOIN public.loterias_sorteos ls ON ls.id = r.producto_id
        JOIN public.usuarios u ON u.id = r.publicado_por_id
        WHERE (v_from IS NULL OR r.fecha_sorteo >= v_from)
          AND (v_to IS NULL OR r.fecha_sorteo <= v_to)
          AND (v_from IS NOT NULL OR v_to IS NOT NULL OR v_date IS NULL OR r.fecha_sorteo = v_date)
          AND (COALESCE(p_product_id, 0) = 0 OR r.producto_id = p_product_id)
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
        LIMIT 5000
      ) r
    ), '[]'::jsonb)
  );
END;
$$;

-- Ampliar límite de mhplay_get_tickets para consultas de 15+ días en Reportes
CREATE OR REPLACE FUNCTION public.mhplay_get_tickets(
  p_status TEXT DEFAULT 'all',
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_agency_id BIGINT DEFAULT 0,
  p_search TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
  v_q TEXT := TRIM(COALESCE(p_search, ''));
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'tickets', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_ticket(t.id) ORDER BY t.id DESC)
      FROM (
        SELECT t.id
        FROM public.tickets t
        JOIN public.usuarios ag ON ag.id = t.agencia_id
        WHERE public.mhplay_in_subtree(v_me.id, t.agencia_id)
          AND (
            CASE
              WHEN p_status = 'vendidos' THEN t.estado <> 'anulado'
              WHEN p_status IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado') THEN t.estado = p_status
              ELSE TRUE
            END
          )
          AND (v_from IS NULL OR (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from)
          AND (v_to IS NULL OR (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to)
          AND (COALESCE(p_agency_id, 0) = 0 OR t.agencia_id = p_agency_id)
          AND (v_q = '' OR t.serial ILIKE '%' || v_q || '%' OR t.codigo_verificacion ILIKE '%' || v_q || '%' OR ag.nombre ILIKE '%' || v_q || '%')
        ORDER BY t.id DESC
        LIMIT 2500
      ) t
    ), '[]'::jsonb)
  );
END;
$$;

-- 6. Seed idempotente de fuentes oficiales en api_providers (Lotería de Hoy ↔ TuAzar)
INSERT INTO public.api_providers (
  nombre, tipo, endpoint_url, intervalo_minutos, mapeo_productos_json, activo
)
SELECT
  v.nombre,
  v.tipo,
  v.endpoint_url,
  v.intervalo_minutos,
  v.mapeo_productos_json,
  TRUE
FROM (
  VALUES
    (
      'Lotería de Hoy — Animalitos (Principal)',
      'loteriadehoy',
      'https://loteriadehoy.com/animalitos/resultados/',
      2,
      '{
        "lotto activo": "LA",
        "la granjita": "GR",
        "lotto activo 2": "LA2",
        "monje millonario": "LA2",
        "guacharo activo": "GA",
        "el guacharito": "GU",
        "guacharito millonario": "GU",
        "selva plus": "SP",
        "centena plus": "CP",
        "cantera plus": "CP",
        "lotto activo rd int": "LAI",
        "lotto internacional": "LAI",
        "lotto activo rdominicana": "LARD",
        "mega animal 40": "MA40",
        "centena animalitos": "CA",
        "cinturon animalitos": "CA",
        "culebra animalitos": "CA",
        "chance con animalitos": "CHA",
        "chance con animalitos b": "CHB",
        "ruleta activa": "RA",
        "ruleta royal": "RR",
        "granja millonaria": "GM",
        "granja millonaria granjazo": "GMZ",
        "la ricachona": "LRA",
        "jungla millonaria": "JM",
        "loto chaima": "LC",
        "el arrejuntao": "ARJ",
        "tropi gana": "TGN",
        "gatazo": "GTZ",
        "lotto gato": "LGT",
        "animalitos oriente fieras": "AOF",
        "animalitos oriente bichitos": "AOB",
        "animalitos oriente mascotas": "AOM",
        "triple popular": "TPP"
      }'::jsonb
    ),
    (
      'Lotería de Hoy — Loterías y Triples (Principal)',
      'loteriadehoy',
      'https://loteriadehoy.com/loterias/resultados/',
      2,
      '{
        "trio activo": "TA",
        "el patronus": "TA",
        "triple facil": "TF",
        "triple zulia": "TZ",
        "triple chance": "TC",
        "chance en linea": "TC",
        "triple zamorano": "TZM",
        "triple tachira": "TT",
        "triple dorado": "TDR",
        "triple caracas": "TCC",
        "triple caliente": "TCL",
        "la ricachona": "LRT",
        "triple centena": "TPC",
        "triple lago": "TLG",
        "triple gana": "TGN3",
        "triple gato": "TGT3",
        "triple fortuna": "TFT",
        "super gana": "SGN",
        "napa gana": "NPG",
        "terminal trio": "TMT",
        "terminal la granjita": "TMG",
        "la ruca": "LRC"
      }'::jsonb
    ),
    (
      'TuAzar — Animalitos (Respaldo)',
      'tuazar',
      'https://resultados.tuazar.com/loteria/animalitos/resultados/',
      2,
      '{
        "lotto activo": "LA",
        "la granjita": "GR",
        "lotto activo 2": "LA2",
        "guacharo activo": "GA",
        "guacharito millonario": "GU",
        "selva plus": "SP",
        "lotto activo rd internacional": "LAI",
        "lotto activo rd int": "LAI",
        "lotto activo rdominicana": "LARD",
        "mega animal 40": "MA40",
        "chance con animalitos": "CHA",
        "ruleta activa": "RA",
        "granja millonaria": "GM",
        "jungla millonaria": "JM",
        "loto chaima": "LC",
        "el arrejuntao": "ARJ",
        "tropi gana": "TGN",
        "triple popular": "TPP"
      }'::jsonb
    ),
    (
      'TuAzar — Loterías y Triples (Respaldo)',
      'tuazar',
      'https://resultados.tuazar.com/loteria/resultados/',
      2,
      '{
        "trio activo": "TA",
        "triple facil": "TF",
        "triple zulia": "TZ",
        "triple chance": "TC",
        "triple zamora": "TZM",
        "triple tachira": "TT",
        "triple dorado": "TDR",
        "triple caracas": "TCC",
        "triple caliente": "TCL",
        "triple centena": "TPC",
        "triple lago": "TLG",
        "triple gana": "TGN3",
        "super gana": "SGN",
        "triple popular": "TPL",
        "el arrejuntao": "ARJ3"
      }'::jsonb
    )
) AS v(nombre, tipo, endpoint_url, intervalo_minutos, mapeo_productos_json)
WHERE NOT EXISTS (
  SELECT 1 FROM public.api_providers ap WHERE ap.endpoint_url = v.endpoint_url
);

-- 7. Soporte de Comodines (A = 150x Leoncito, B = 200x Selva Plus) en normalización y venta
CREATE OR REPLACE FUNCTION public.mhplay_normalize_animal(p_raw TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_upper TEXT := REGEXP_REPLACE(UPPER(v_t), '\s+', ' ', 'g');
  v_num INTEGER;
BEGIN
  IF v_upper IN ('A', '0A', 'COMODIN A', 'COMODÍN A', 'LEONCITO') THEN
    RETURN 'A';
  END IF;
  IF v_upper IN ('B', '0B', 'COMODIN B', 'COMODÍN B', 'SELVA PLUS') THEN
    RETURN 'B';
  END IF;
  IF v_t = '0' OR v_t = '00' THEN
    RETURN v_t;
  END IF;
  IF v_t ~ '^\d+$' THEN
    v_num := v_t::INTEGER;
    IF v_num = 0 THEN
      RETURN '0';
    ELSIF v_num < 10 THEN
      RETURN '0' || v_num::TEXT;
    ELSE
      RETURN v_num::TEXT;
    END IF;
  END IF;
  RETURN v_upper;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_item_mult NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global % %, vendido % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_master_global_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster por entidad)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite % %, vendido % %, disponible % %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_master_entity_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_listero_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_banca_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo % %, vendido en red % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_sb_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    SELECT COALESCE(NULLIF((a ->> 'multiplier')::NUMERIC, 0), v_prod.multiplicador)
    INTO v_item_mult
    FROM jsonb_array_elements(COALESCE(v_prod.animales_json, '[]'::jsonb)) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    v_item_mult := COALESCE(v_item_mult, v_prod.multiplicador);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_item_mult, ROUND(v_amt * v_item_mult, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 018_guacharito_70x_comodin_99.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 018: Actualización de El Guacharito Millonario (GU)
-- Pagos: 70x base, Comodín 99 a 150x, 101 figuras, horarios de 08:30 a 19:30 (media hora)
-- ============================================================================

DO $$
DECLARE
  v_anim_id BIGINT;
  v_std_38 JSONB;
  v_ext_77 JSONB;
  v_cent_100 JSONB;
  v_guacharito_101 JSONB;
  v_h_gu JSONB := '["08:30","09:30","10:30","11:30","12:30","13:30","14:30","15:30","16:30","17:30","18:30","19:30"]'::jsonb;
BEGIN
  SELECT id INTO v_anim_id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;

  v_std_38 := '[
    {"number":"0","name":"Delfín"},{"number":"00","name":"Ballena"},
    {"number":"01","name":"Carnero"},{"number":"02","name":"Toro"},{"number":"03","name":"Ciempiés"},
    {"number":"04","name":"Alacrán"},{"number":"05","name":"León"},{"number":"06","name":"Rana"},
    {"number":"07","name":"Perico"},{"number":"08","name":"Ratón"},{"number":"09","name":"Águila"},
    {"number":"10","name":"Tigre"},{"number":"11","name":"Gato"},{"number":"12","name":"Caballo"},
    {"number":"13","name":"Mono"},{"number":"14","name":"Paloma"},{"number":"15","name":"Zorro"},
    {"number":"16","name":"Oso"},{"number":"17","name":"Pavo"},{"number":"18","name":"Burro"},
    {"number":"19","name":"Chivo"},{"number":"20","name":"Cochino"},{"number":"21","name":"Gallo"},
    {"number":"22","name":"Camello"},{"number":"23","name":"Cebra"},{"number":"24","name":"Iguana"},
    {"number":"25","name":"Gallina"},{"number":"26","name":"Vaca"},{"number":"27","name":"Perro"},
    {"number":"28","name":"Zamuro"},{"number":"29","name":"Elefante"},{"number":"30","name":"Caimán"},
    {"number":"31","name":"Lapa"},{"number":"32","name":"Ardilla"},{"number":"33","name":"Pescado"},
    {"number":"34","name":"Venado"},{"number":"35","name":"Jirafa"},{"number":"36","name":"Culebra"}
  ]'::jsonb;

  v_ext_77 := v_std_38 || '[
    {"number":"37","name":"Hormiga"},{"number":"38","name":"Escorpión"},{"number":"39","name":"Conejo"},
    {"number":"40","name":"Avispa"},{"number":"41","name":"Canguro"},{"number":"42","name":"Tucán"},
    {"number":"43","name":"Mariposa"},{"number":"44","name":"Chigüire"},{"number":"45","name":"Garza"},
    {"number":"46","name":"Puma"},{"number":"47","name":"Pavo Real"},{"number":"48","name":"Puercoespín"},
    {"number":"49","name":"Pereza"},{"number":"50","name":"Canario"},{"number":"51","name":"Pelícano"},
    {"number":"52","name":"Pulpo"},{"number":"53","name":"Caracol"},{"number":"54","name":"Grillo"},
    {"number":"55","name":"Oso Hormiguero"},{"number":"56","name":"Tiburón"},{"number":"57","name":"Pato"},
    {"number":"58","name":"Ciervo"},{"number":"59","name":"Pantera"},{"number":"60","name":"Camaleón"},
    {"number":"61","name":"Panda"},{"number":"62","name":"Cachicamo"},{"number":"63","name":"Cangrejo"},
    {"number":"64","name":"Gavilán"},{"number":"65","name":"Araña"},{"number":"66","name":"Lobo"},
    {"number":"67","name":"Avestruz"},{"number":"68","name":"Jaguar"},{"number":"69","name":"Nutria"},
    {"number":"70","name":"Bisonte"},{"number":"71","name":"Guacamaya"},{"number":"72","name":"Gorila"},
    {"number":"73","name":"Hipopótamo"},{"number":"74","name":"Turpial"},{"number":"75","name":"Guácharo"}
  ]'::jsonb;

  v_cent_100 := v_ext_77 || '[
    {"number":"76","name":"Gallo Negro"},{"number":"77","name":"León Blanco"},{"number":"78","name":"Gavilán Real"},
    {"number":"79","name":"Fénix"},{"number":"80","name":"Murciélago"},{"number":"81","name":"Pelícano Real"},
    {"number":"82","name":"Búfalo"},{"number":"83","name":"Búho"},{"number":"84","name":"Pavo Real Blanco"},
    {"number":"85","name":"Tucán Dorado"},{"number":"86","name":"Pantera Negra"},{"number":"87","name":"Águila Real"},
    {"number":"88","name":"Tigre Blanco"},{"number":"89","name":"Anguila"},{"number":"90","name":"Cobra"},
    {"number":"91","name":"Puma Dorado"},{"number":"92","name":"Delfín Rosado"},{"number":"93","name":"Ballena Azul"},
    {"number":"94","name":"Alacrán Rojo"},{"number":"95","name":"Caimán Verde"},{"number":"96","name":"Venado Real"},
    {"number":"97","name":"Loro"},{"number":"98","name":"Tiburón Blanco"},{"number":"99","name":"Centena Dorada"}
  ]'::jsonb;

  -- 101 figures with number '99' as comodin paying 150x
  v_guacharito_101 := (
    SELECT jsonb_agg(
      CASE 
        WHEN elem->>'number' = '99' THEN jsonb_build_object('number', '99', 'name', 'Comodín (Centena Dorada)', 'multiplier', 150)
        ELSE elem
      END
    )
    FROM jsonb_array_elements(v_cent_100) AS elem
  );

  UPDATE public.loterias_sorteos
  SET
    nombre = 'El Guacharito Millonario',
    multiplicador = 70,
    conjunto_animales = 'guacharito_101',
    animales_json = v_guacharito_101,
    horarios_json = v_h_gu,
    auto_premiar_api = TRUE,
    tipo_juego_id = COALESCE(tipo_juego_id, v_anim_id)
  WHERE codigo = 'GU';
END $$;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 019_cleanup_invalid_api_results.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 019: Limpieza segura de resultados API erróneos/futuros
-- ============================================================================
-- Elimina únicamente resultados con origen = 'api' de la fecha actual (Caracas)
-- que correspondan a horas futuras, horarios fuera de catálogo o que no tengan
-- tickets pagados, para que el motor corregido Lotería de Hoy ↔ TuAzar
-- publique únicamente los resultados oficiales reales.
-- ============================================================================

DO $$
DECLARE
  v_caracas_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_caracas_time TEXT := to_char(NOW() AT TIME ZONE 'America/Caracas', 'HH24:MI');
BEGIN
  -- 1. Eliminar resultados futuros o fuera de horario oficial (origen = 'api')
  DELETE FROM public.resultados_sorteos r
  USING public.sorteo_results sr
  JOIN public.loterias_sorteos ls ON ls.id = sr.producto_id
  WHERE r.producto_id = sr.producto_id
    AND r.fecha_sorteo = sr.fecha_sorteo
    AND r.hora_sorteo = sr.hora_sorteo
    AND sr.origen = 'api'
    AND sr.fecha_sorteo = v_caracas_today
    AND (
      sr.hora_sorteo > v_caracas_time
      OR (
        jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)) > 0
        AND NOT EXISTS (
          SELECT 1
          FROM jsonb_array_elements_text(ls.horarios_json) h
          WHERE h = sr.hora_sorteo
        )
      )
      OR NOT EXISTS (
        SELECT 1
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE a.producto_id = sr.producto_id
          AND a.fecha_sorteo = sr.fecha_sorteo
          AND a.hora_sorteo = sr.hora_sorteo
          AND t.estado = 'pagado'
      )
    );

  DELETE FROM public.sorteo_results sr
  USING public.loterias_sorteos ls
  WHERE ls.id = sr.producto_id
    AND sr.origen = 'api'
    AND sr.fecha_sorteo = v_caracas_today
    AND (
      sr.hora_sorteo > v_caracas_time
      OR (
        jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)) > 0
        AND NOT EXISTS (
          SELECT 1
          FROM jsonb_array_elements_text(ls.horarios_json) h
          WHERE h = sr.hora_sorteo
        )
      )
      OR NOT EXISTS (
        SELECT 1
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE a.producto_id = sr.producto_id
          AND a.fecha_sorteo = sr.fecha_sorteo
          AND a.hora_sorteo = sr.hora_sorteo
          AND t.estado = 'pagado'
      )
    );

  -- 2. Actualizar endpoint oficial de El Guacharito Millonario si existía en api_providers
  UPDATE public.api_providers
  SET
    endpoint_url = 'https://api.lotterly.co/v1/results/el-guacharito-millonario/',
    tipo = 'custom_json'
  WHERE LOWER(endpoint_url) LIKE '%elguacharitomillonario.com%';
END $$;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 020_superbanca_productos.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 020: Control de Asignación de Productos por Superbanca
-- ============================================================================
-- Permite que root@ (ROLE_MASTER_ADMIN) habilite o deshabilite productos
-- de forma independiente para cada Superbanca en la tabla public.superbanca_productos.
-- Toda la jerarquía subordinada (Superbanca -> Banca -> Listero -> Agencia / Taquilla POS
-- y Taquilla .exe) hereda automáticamente en cascada únicamente los productos habilitados.
-- ============================================================================

-- 1. Tabla relacional public.superbanca_productos
CREATE TABLE IF NOT EXISTS public.superbanca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  superbanca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (superbanca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_superbanca_productos_sb
  ON public.superbanca_productos (superbanca_id, habilitado, producto_id);

CREATE INDEX IF NOT EXISTS idx_superbanca_productos_prod
  ON public.superbanca_productos (producto_id, habilitado);

-- Backfill inicial idempotente (preserva operación actual habilitando todo por defecto)
INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'superbanca'
ON CONFLICT (superbanca_id, producto_id) DO NOTHING;

-- 2. Función auxiliar para resolver la Superbanca superior de cualquier nodo de red
CREATE OR REPLACE FUNCTION public.mhplay_get_user_superbanca_id(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id, 0 AS depth
    FROM public.usuarios
    WHERE id = p_user_id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id, a.depth + 1
    FROM public.usuarios u
    INNER JOIN anc a ON u.id = a.padre_id
    WHERE a.depth < 12
  )
  SELECT id
  FROM anc
  WHERE rol = 'superbanca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

-- 3. RLS en public.superbanca_productos
ALTER TABLE public.superbanca_productos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS superbanca_productos_master_all ON public.superbanca_productos;
CREATE POLICY superbanca_productos_master_all ON public.superbanca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS superbanca_productos_network_select ON public.superbanca_productos;
CREATE POLICY superbanca_productos_network_select ON public.superbanca_productos
  FOR SELECT USING (
    superbanca_id = public.mhplay_get_user_superbanca_id(public.mhplay_current_usuario_id())
  );

-- 4. Triggers para mantener sincronizadas nuevas Superbancas y nuevos Productos
CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF NEW.rol = 'superbanca' THEN
    INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
    SELECT NEW.id, ls.id, TRUE
    FROM public.loterias_sorteos ls
    ON CONFLICT (superbanca_id, producto_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_superbanca_productos_user ON public.usuarios;
CREATE TRIGGER trg_seed_superbanca_productos_user
AFTER INSERT OR UPDATE OF rol ON public.usuarios
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_user();

CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
  SELECT u.id, NEW.id, TRUE
  FROM public.usuarios u
  WHERE u.rol = 'superbanca'
  ON CONFLICT (superbanca_id, producto_id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_superbanca_productos_product ON public.loterias_sorteos;
CREATE TRIGGER trg_seed_superbanca_productos_product
AFTER INSERT ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_product();

-- 5. Cascada dinámica en public.mhplay_get_products()
--    Preserva ordenamiento (es_default DESC, id ASC) y formato exacto para POS, Admin y Taquilla .exe
CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  -- root@ ve todo el catálogo global sin restricción
  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  -- Superbanca Maestra (Solo Ventas): unión de productos habilitados en sus Superbancas asignadas
  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE EXISTS (
          SELECT 1
          FROM public.superbanca_maestra_access sma
          LEFT JOIN public.superbanca_productos sp
            ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id
          WHERE sma.maestra_user_id = v_me.id
            AND sma.superbanca_id IS NOT NULL
            AND COALESCE(sp.habilitado, TRUE) = TRUE
        )
      ), '[]'::jsonb)
    );
  END IF;

  -- Superbanca, Banca, Listero y Agencia / Taquilla POS: filtrados por su Superbanca superior
  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      WHERE v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE
    ), '[]'::jsonb)
  );
END;
$$;

-- 6. Validación en cascada en public.mhplay_create_ticket()
--    Conserva exactamente toda la lógica de comisiones, cupos, dólares y tripletas
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_item_mult NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    -- Validar habilitación del producto en la Superbanca superior
    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1
      FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id
        AND sp.producto_id = v_prod.id
        AND sp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para tu Superbanca.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global % %, vendido % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_master_global_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster por entidad)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite % %, vendido % %, disponible % %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_master_entity_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_listero_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_banca_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo % %, vendido en red % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_sb_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    SELECT COALESCE(NULLIF((a ->> 'multiplier')::NUMERIC, 0), v_prod.multiplicador)
    INTO v_item_mult
    FROM jsonb_array_elements(COALESCE(v_prod.animales_json, '[]'::jsonb)) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    v_item_mult := COALESCE(v_item_mult, v_prod.multiplicador);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_item_mult, ROUND(v_amt * v_item_mult, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

-- 7. RPCs exclusivos de root@ (ROLE_MASTER_ADMIN) para gestionar productos por Superbanca
CREATE OR REPLACE FUNCTION public.mhplay_master_get_superbanca_products(
  p_superbanca_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT := p_superbanca_id;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  IF v_sb_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.usuarios WHERE id = v_sb_id AND rol = 'superbanca'
  ) THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_sb_id IS NULL THEN
    SELECT id INTO v_sb_id
    FROM public.usuarios
    WHERE rol = 'superbanca'
    ORDER BY id ASC
    LIMIT 1;
  END IF;

  RETURN jsonb_build_object(
    'superbanca_id', v_sb_id,
    'summaries', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'superbanca_id', u.id,
          'code', COALESCE(sb.codigo, u.codigo),
          'name', COALESCE(sb.nombre, u.nombre),
          'active', u.activo,
          'total_products', (SELECT COUNT(*) FROM public.loterias_sorteos),
          'enabled_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = u.id AND sp.producto_id = ls.id
            WHERE COALESCE(sp.habilitado, TRUE) = TRUE
          )
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
      WHERE u.rol = 'superbanca'
    ), '[]'::jsonb),
    'products', CASE WHEN v_sb_id IS NULL THEN '[]'::jsonb ELSE COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', ls.id,
          'code', ls.codigo,
          'name', ls.nombre,
          'payout_multiplier', ls.multiplicador::float8,
          'global_active', ls.activo,
          'game_type_code', COALESCE(tj.codigo, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES'
            WHEN ls.conjunto_animales = 'terminal_100' THEN 'TERMINALES'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'TRIPLETAS'
            ELSE 'ANIMALITOS'
          END),
          'game_type_name', COALESCE(tj.nombre, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples'
            WHEN ls.conjunto_animales = 'terminal_100' THEN 'Terminales'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'Tripletas'
            ELSE 'Animalitos'
          END),
          'draw_times_count', jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)),
          'enabled', COALESCE(sp.habilitado, TRUE),
          'updated_at', CASE
            WHEN sp.updated_at IS NOT NULL THEN to_char(sp.updated_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
            ELSE NULL
          END
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
    ), '[]'::jsonb) END
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_set_superbanca_product(
  p_superbanca_id BIGINT,
  p_producto_id BIGINT,
  p_habilitado BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled BOOLEAN := COALESCE(p_habilitado, TRUE);
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.usuarios WHERE id = p_superbanca_id AND rol = 'superbanca') THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE id = p_producto_id) THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.superbanca_productos (
    superbanca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  VALUES (
    p_superbanca_id, p_producto_id, v_enabled, v_me.id, NOW()
  )
  ON CONFLICT (superbanca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  RETURN jsonb_build_object(
    'ok', TRUE,
    'superbanca_id', p_superbanca_id,
    'producto_id', p_producto_id,
    'habilitado', v_enabled
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_master_set_superbanca_products_bulk(
  p_superbanca_id BIGINT,
  p_enabled_product_ids BIGINT[] DEFAULT ARRAY[]::BIGINT[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled_ids BIGINT[] := COALESCE(p_enabled_product_ids, ARRAY[]::BIGINT[]);
  v_enabled_count INTEGER := 0;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.usuarios WHERE id = p_superbanca_id AND rol = 'superbanca') THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.superbanca_productos (
    superbanca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  SELECT
    p_superbanca_id,
    ls.id,
    (ls.id = ANY(v_enabled_ids)),
    v_me.id,
    NOW()
  FROM public.loterias_sorteos ls
  ON CONFLICT (superbanca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  SELECT COUNT(*) INTO v_enabled_count
  FROM public.superbanca_productos
  WHERE superbanca_id = p_superbanca_id AND habilitado = TRUE;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'superbanca_id', p_superbanca_id,
    'enabled_count', v_enabled_count
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 021_banca_productos_y_cupo_moneda.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 021: Control de Productos por Banca (banca_productos)
-- y Corrección Integral de Cupos por Moneda (Bs. / $ USD) en Taquillas
-- ============================================================================
-- 1. Agrega tabla relacional public.banca_productos para habilitar/deshabilitar
--    productos de forma independiente por cada Banca (ej. Banca Enrique).
--    Hereda automáticamente hacia Listeros, Agencias y Taquilla Web/.exe.
-- 2. Corrige el cálculo de cupos por Agencia y Moneda:
--    - Separa reglas BOLIVARES vs DOLARES en topes_jugada y evita que ediciones
--      en Dólares sobrescriban cupo_animalitos / cupo_triples en Bolívares.
--    - Hace currency-aware la función de topes (mhplay_effective_node_tope_moneda),
--      mhplay_check_topes(p_agency_id, p_items, p_currency) y mhplay_create_ticket.
--    - Respeta el cupo configurado en Editar Agencia y Configuración Corporativa
--      sin recortes erróneos por apuesta_max del catálogo base.
-- ============================================================================

-- 1. Tabla relacional public.banca_productos
CREATE TABLE IF NOT EXISTS public.banca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  banca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (banca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_banca_productos_banca
  ON public.banca_productos (banca_id, habilitado, producto_id);

CREATE INDEX IF NOT EXISTS idx_banca_productos_prod
  ON public.banca_productos (producto_id, habilitado);

-- Backfill inicial idempotente (preserva operación actual habilitando todo por defecto)
INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'banca'
ON CONFLICT (banca_id, producto_id) DO NOTHING;

-- 2. Función auxiliar para resolver la Banca superior de cualquier nodo de red
CREATE OR REPLACE FUNCTION public.mhplay_get_user_banca_id(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id, 0 AS depth
    FROM public.usuarios
    WHERE id = p_user_id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id, a.depth + 1
    FROM public.usuarios u
    INNER JOIN anc a ON u.id = a.padre_id
    WHERE a.depth < 12
  )
  SELECT id
  FROM anc
  WHERE rol = 'banca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

-- 3. RLS en public.banca_productos
ALTER TABLE public.banca_productos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS banca_productos_master_all ON public.banca_productos;
CREATE POLICY banca_productos_master_all ON public.banca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS banca_productos_super_banca_manage ON public.banca_productos;
CREATE POLICY banca_productos_super_banca_manage ON public.banca_productos
  FOR ALL USING (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  )
  WITH CHECK (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  );

DROP POLICY IF EXISTS banca_productos_network_select ON public.banca_productos;
CREATE POLICY banca_productos_network_select ON public.banca_productos
  FOR SELECT USING (
    banca_id = public.mhplay_get_user_banca_id(public.mhplay_current_usuario_id())
  );

-- 4. Triggers para mantener sincronizadas nuevas Bancas y nuevos Productos
CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_banca_productos_on_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF NEW.rol = 'banca' THEN
    INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
    SELECT NEW.id, ls.id, TRUE
    FROM public.loterias_sorteos ls
    ON CONFLICT (banca_id, producto_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_banca_productos_user ON public.usuarios;
CREATE TRIGGER trg_seed_banca_productos_user
AFTER INSERT OR UPDATE OF rol ON public.usuarios
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_banca_productos_on_user();

CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_banca_productos_on_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
  SELECT u.id, NEW.id, TRUE
  FROM public.usuarios u
  WHERE u.rol = 'banca'
  ON CONFLICT (banca_id, producto_id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_banca_productos_product ON public.loterias_sorteos;
CREATE TRIGGER trg_seed_banca_productos_product
AFTER INSERT ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_banca_productos_on_product();

-- 5. Cascada dinámica en public.mhplay_get_products()
--    Preserva ordenamiento (es_default DESC, id ASC), aislamiento por Superbanca
--    y filtrado exclusivo por Banca para Banca, Listeros, Agencias y Taquilla Web/.exe.
CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  -- root@ ve todo el catálogo global
  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  -- Superbanca Maestra (Solo Ventas): unión de productos habilitados en sus Superbancas asignadas
  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
              AND COALESCE(sp.habilitado, TRUE) = TRUE
          )
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);

  -- Superbanca ve todos los productos habilitados en su Superbanca (incluyendo pausados globales para gestionarlos)
  IF v_me.rol = 'superbanca' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        LEFT JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
        WHERE v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  -- Banca, Listero, Agencia / Taquilla POS y Taquilla .exe:
  -- Únicamente productos activos globalmente + habilitados por Superbanca + habilitados por la Banca.
  v_banca_id := public.mhplay_get_user_banca_id(v_me.id);

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

-- 6. RPCs para gestionar productos habilitados de forma independiente por Banca
CREATE OR REPLACE FUNCTION public.mhplay_get_banca_products(
  p_banca_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_banca_id BIGINT := p_banca_id;
  v_sb_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'banca' THEN
    IF v_banca_id IS NOT NULL AND v_banca_id <> v_me.id THEN
      RAISE EXCEPTION 'Solo puedes consultar la configuración de productos de tu propia Banca.' USING ERRCODE = 'P0001';
    END IF;
    v_banca_id := v_me.id;
  ELSIF v_banca_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.usuarios u
      WHERE u.id = v_banca_id
        AND u.rol = 'banca'
        AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ) THEN
      RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT u.id INTO v_banca_id
    FROM public.usuarios u
    WHERE u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ORDER BY u.id ASC
    LIMIT 1;
  END IF;

  v_sb_id := CASE WHEN v_banca_id IS NOT NULL THEN public.mhplay_get_user_superbanca_id(v_banca_id) ELSE NULL END;

  RETURN jsonb_build_object(
    'banca_id', v_banca_id,
    'summaries', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'banca_id', u.id,
          'superbanca_id', public.mhplay_get_user_superbanca_id(u.id),
          'superbanca_name', (
            SELECT sb_u.nombre
            FROM public.usuarios sb_u
            WHERE sb_u.id = public.mhplay_get_user_superbanca_id(u.id)
          ),
          'code', u.codigo,
          'name', u.nombre,
          'active', u.activo,
          'total_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            WHERE ls.activo = TRUE
              AND (public.mhplay_get_user_superbanca_id(u.id) IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
          ),
          'enabled_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            LEFT JOIN public.banca_productos bp
              ON bp.banca_id = u.id AND bp.producto_id = ls.id
            WHERE ls.activo = TRUE
              AND (public.mhplay_get_user_superbanca_id(u.id) IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
              AND COALESCE(bp.habilitado, TRUE) = TRUE
          )
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      WHERE u.rol = 'banca'
        AND (
          (v_me.rol = 'ROLE_MASTER_ADMIN')
          OR (v_me.rol = 'superbanca' AND public.mhplay_in_subtree(v_me.id, u.id))
          OR (v_me.rol = 'banca' AND u.id = v_me.id)
        )
    ), '[]'::jsonb),
    'products', CASE WHEN v_banca_id IS NULL THEN '[]'::jsonb ELSE COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', ls.id,
          'code', ls.codigo,
          'name', ls.nombre,
          'payout_multiplier', ls.multiplicador::float8,
          'global_active', ls.activo,
          'superbanca_enabled', (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE),
          'game_type_code', COALESCE(tj.codigo, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES'
            WHEN ls.conjunto_animales = 'terminal_100' THEN 'TERMINALES'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'TRIPLETAS'
            ELSE 'ANIMALITOS'
          END),
          'game_type_name', COALESCE(tj.nombre, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples'
            WHEN ls.conjunto_animales = 'terminal_100' THEN 'Terminales'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'Tripletas'
            ELSE 'Animalitos'
          END),
          'draw_times_count', jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)),
          'enabled', COALESCE(bp.habilitado, TRUE),
          'updated_at', CASE
            WHEN bp.updated_at IS NOT NULL THEN to_char(bp.updated_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
            ELSE NULL
          END
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb) END
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_set_banca_product(
  p_banca_id BIGINT,
  p_producto_id BIGINT,
  p_habilitado BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled BOOLEAN := COALESCE(p_habilitado, TRUE);
  v_sb_id BIGINT;
  v_global_active BOOLEAN;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.usuarios u
    WHERE u.id = p_banca_id
      AND u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
  ) THEN
    RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT activo INTO v_global_active FROM public.loterias_sorteos WHERE id = p_producto_id;
  IF v_global_active IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(p_banca_id);
  IF v_enabled AND (
    NOT v_global_active
    OR (
      v_sb_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.superbanca_productos sp
        WHERE sp.superbanca_id = v_sb_id AND sp.producto_id = p_producto_id AND sp.habilitado = FALSE
      )
    )
  ) THEN
    RAISE EXCEPTION 'Este producto está deshabilitado por el catálogo global o tu Superbanca superior.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.banca_productos (
    banca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  VALUES (
    p_banca_id, p_producto_id, v_enabled, v_me.id, NOW()
  )
  ON CONFLICT (banca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  RETURN jsonb_build_object(
    'ok', TRUE,
    'banca_id', p_banca_id,
    'producto_id', p_producto_id,
    'habilitado', v_enabled
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_set_banca_products_bulk(
  p_banca_id BIGINT,
  p_enabled_product_ids BIGINT[] DEFAULT ARRAY[]::BIGINT[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled_ids BIGINT[] := COALESCE(p_enabled_product_ids, ARRAY[]::BIGINT[]);
  v_sb_id BIGINT;
  v_enabled_count INTEGER := 0;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.usuarios u
    WHERE u.id = p_banca_id
      AND u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
  ) THEN
    RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(p_banca_id);

  INSERT INTO public.banca_productos (
    banca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  SELECT
    p_banca_id,
    ls.id,
    (
      ls.id = ANY(v_enabled_ids)
      AND ls.activo = TRUE
      AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
    ),
    v_me.id,
    NOW()
  FROM public.loterias_sorteos ls
  LEFT JOIN public.superbanca_productos sp
    ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
  ON CONFLICT (banca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  SELECT COUNT(*) INTO v_enabled_count
  FROM public.banca_productos bp
  JOIN public.loterias_sorteos ls ON ls.id = bp.producto_id
  LEFT JOIN public.superbanca_productos sp
    ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
  WHERE bp.banca_id = p_banca_id
    AND bp.habilitado = TRUE
    AND ls.activo = TRUE
    AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE);

  RETURN jsonb_build_object(
    'ok', TRUE,
    'banca_id', p_banca_id,
    'enabled_count', v_enabled_count
  );
END;
$$;

-- 7. Helper de tope efectivo por moneda (BOLIVARES / DOLARES)
CREATE OR REPLACE FUNCTION public.mhplay_effective_node_tope_moneda(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT,
  p_moneda TEXT DEFAULT 'BOLIVARES'
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT tj.monto_maximo
  FROM public.topes_jugada tj
  WHERE tj.activo = TRUE
    AND tj.nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND (tj.producto_id IS NULL OR tj.producto_id = p_producto_id)
    AND (tj.numero_animal IS NULL OR tj.numero_animal = '' OR tj.numero_animal = p_numero_animal)
    AND UPPER(COALESCE(tj.moneda, 'BOLIVARES')) = CASE
      WHEN UPPER(TRIM(COALESCE(p_moneda, 'BOLIVARES'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
      ELSE 'BOLIVARES'
    END
  ORDER BY
    CASE WHEN tj.producto_id IS NOT NULL THEN 0 ELSE 1 END,
    CASE WHEN tj.numero_animal IS NOT NULL AND tj.numero_animal <> '' THEN 0 ELSE 1 END,
    tj.id DESC
  LIMIT 1;
$$;

-- 8. Corregir mhplay_clamp_descendant_rules y mhplay_propagate_entity_game_type_defaults
--    para no sobrescribir cupos en Bolívares desde Dólares ni viceversa
CREATE OR REPLACE FUNCTION public.mhplay_clamp_descendant_rules(
  p_parent_node_id BIGINT,
  p_producto_id BIGINT,
  p_moneda TEXT,
  p_monto_maximo NUMERIC,
  p_porcentaje NUMERIC,
  p_participa NUMERIC,
  p_actor_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_moneda TEXT := UPPER(COALESCE(p_moneda, 'BOLIVARES'));
  v_max NUMERIC := ROUND(GREATEST(1, COALESCE(p_monto_maximo, 1)), 2);
  v_pct NUMERIC := ROUND(GREATEST(0, COALESCE(p_porcentaje, 0)), 2);
  v_part NUMERIC := ROUND(GREATEST(0, COALESCE(p_participa, 0)), 2);
  v_prod_set TEXT;
  v_count INTEGER := 0;
BEGIN
  UPDATE public.topes_jugada tj
  SET
    monto_maximo = LEAST(tj.monto_maximo, v_max),
    porcentaje = LEAST(COALESCE(tj.porcentaje, 0), v_pct),
    participa = LEAST(COALESCE(tj.participa, 0), v_part),
    creado_por_id = p_actor_id
  FROM public.usuarios c
  WHERE c.id = tj.nodo_id
    AND tj.activo = TRUE
    AND tj.numero_animal IS NULL
    AND tj.producto_id IS NOT DISTINCT FROM p_producto_id
    AND COALESCE(tj.moneda, 'BOLIVARES') = v_moneda
    AND (
      (p_parent_node_id IS NULL AND c.rol IN ('banca', 'listero', 'agencia'))
      OR (p_parent_node_id IS NOT NULL AND c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
    )
    AND (
      tj.monto_maximo > v_max
      OR COALESCE(tj.porcentaje, 0) > v_pct
      OR COALESCE(tj.participa, 0) > v_part
    );

  GET DIAGNOSTICS v_count = ROW_COUNT;

  IF v_moneda <> 'BOLIVARES' THEN
    RETURN v_count;
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
  END IF;

  IF v_prod_set = 'triple_1000' THEN
    UPDATE public.usuarios c
    SET
      comision_triples = LEAST(c.comision_triples, v_pct),
      cupo_triples = LEAST(c.cupo_triples, v_max),
      tope_jugada = GREATEST(c.cupo_animalitos, LEAST(c.cupo_triples, v_max))
    WHERE c.rol IN ('banca', 'listero', 'agencia')
      AND (
        p_parent_node_id IS NULL
        OR (c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
      )
      AND (c.comision_triples > v_pct OR c.cupo_triples > v_max);
  ELSE
    UPDATE public.usuarios c
    SET
      comision_animalitos = LEAST(c.comision_animalitos, v_pct),
      cupo_animalitos = LEAST(c.cupo_animalitos, v_max),
      comision_pct = LEAST(c.comision_pct, v_pct),
      tope_jugada = GREATEST(LEAST(c.cupo_animalitos, v_max), CASE WHEN v_prod_set IS NULL THEN LEAST(c.cupo_triples, v_max) ELSE c.cupo_triples END)
    WHERE c.rol IN ('banca', 'listero', 'agencia')
      AND (
        p_parent_node_id IS NULL
        OR (c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
      )
      AND (c.comision_animalitos > v_pct OR c.cupo_animalitos > v_max OR c.comision_pct > v_pct);
  END IF;

  UPDATE public.bancas b
  SET
    comision_pct = u.comision_pct,
    limite_riesgo = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE b.usuario_id = u.id
    AND u.rol = 'banca'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.listeros l
  SET
    comision_pct = u.comision_pct,
    limite_riesgo = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE l.usuario_id = u.id
    AND u.rol = 'listero'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.agencias a
  SET
    comision_pct = u.comision_pct,
    tope_jugada = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE a.usuario_id = u.id
    AND u.rol = 'agencia'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_propagate_entity_game_type_defaults(
  p_node_id BIGINT,
  p_actor_id BIGINT,
  p_comision_animalitos NUMERIC,
  p_cupo_animalitos NUMERIC,
  p_comision_triples NUMERIC,
  p_cupo_triples NUMERIC
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_prod RECORD;
  v_moneda TEXT;
  v_pct NUMERIC;
  v_cupo NUMERIC;
  v_existing RECORD;
  v_part NUMERIC;
  v_node_rol TEXT;
  v_count INTEGER := 0;
BEGIN
  IF p_node_id IS NULL THEN
    RETURN 0;
  END IF;

  SELECT rol INTO v_node_rol FROM public.usuarios WHERE id = p_node_id;

  FOR v_prod IN
    SELECT id, conjunto_animales
    FROM public.loterias_sorteos
    WHERE activo = TRUE
  LOOP
    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_pct := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_triples, 0))), 2);
      v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_triples, 5000)), 2);
    ELSE
      v_pct := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_animalitos, 0))), 2);
      v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_animalitos, 5000)), 2);
    END IF;

    FOREACH v_moneda IN ARRAY ARRAY['BOLIVARES', 'DOLARES'] LOOP
      SELECT * INTO v_existing
      FROM public.topes_jugada
      WHERE nodo_id = p_node_id
        AND producto_id = v_prod.id
        AND moneda IS NOT DISTINCT FROM v_moneda
        AND numero_animal IS NULL
      LIMIT 1;

      IF v_existing.id IS NOT NULL THEN
        v_part := LEAST(COALESCE(v_existing.participa, 0), GREATEST(0, 100 - v_pct));
        UPDATE public.topes_jugada
        SET
          porcentaje = v_pct,
          participa = v_part,
          -- En Editar Nodo/Agencia el cupo ingresado corresponde a Bs.; conserva reglas personalizadas previas en $ USD
          monto_maximo = CASE WHEN v_moneda = 'BOLIVARES' THEN v_cupo ELSE v_existing.monto_maximo END,
          activo = TRUE,
          creado_por_id = p_actor_id
        WHERE id = v_existing.id;
      ELSE
        v_part := 0;
        INSERT INTO public.topes_jugada (
          nodo_id, producto_id, numero_animal, moneda,
          porcentaje, participa, limite_minimo, venta_fraccion,
          monto_maximo, limite_tiempo, limite_final, limite_terminal,
          activo, creado_por_id
        )
        VALUES (
          p_node_id, v_prod.id, NULL, v_moneda,
          v_pct, v_part, 0, 0,
          v_cupo, 0, 0, 0,
          TRUE, p_actor_id
        );
      END IF;

      v_count := v_count + 1;

      IF v_node_rol IN ('superbanca', 'banca', 'listero') THEN
        IF v_moneda = 'BOLIVARES' THEN
          PERFORM public.mhplay_clamp_descendant_rules(
            p_node_id,
            v_prod.id,
            v_moneda,
            v_cupo,
            v_pct,
            100,
            p_actor_id
          );
        END IF;
      END IF;
    END LOOP;
  END LOOP;

  RETURN v_count;
END;
$$;

-- 9. Corregir sincronización masiva y por filas en Configuración Corporativa:
--    Solo sincroniza cupo_animalitos / cupo_triples / tope_jugada en usuarios desde BOLIVARES.
CREATE OR REPLACE FUNCTION public.mhplay_bulk_upsert_corporate_config(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_product_ids BIGINT[] DEFAULT NULL,
  p_monedas TEXT[] DEFAULT ARRAY['BOLIVARES', 'DOLARES'],
  p_porcentaje NUMERIC DEFAULT 0,
  p_participa NUMERIC DEFAULT 0,
  p_limite_minimo NUMERIC DEFAULT 0,
  p_venta_fraccion NUMERIC DEFAULT 0,
  p_monto_maximo NUMERIC DEFAULT 500000,
  p_limite_tiempo NUMERIC DEFAULT 0,
  p_limite_final NUMERIC DEFAULT 0,
  p_limite_terminal NUMERIC DEFAULT 0,
  p_cascade_children BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_prod_ids BIGINT[];
  v_monedas TEXT[];
  v_has_bolivares BOOLEAN := FALSE;
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_target_ids BIGINT[];
  v_node_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_row_id BIGINT;
  v_has_animal BOOLEAN := FALSE;
  v_has_triple BOOLEAN := FALSE;
  v_scope TEXT := 'ALL';
  v_synced_bs_limit NUMERIC := NULL;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF p_product_ids IS NOT NULL AND COALESCE(array_length(p_product_ids, 1), 0) > 0 THEN
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE id = ANY(p_product_ids);
  ELSE
    SELECT array_agg(id) INTO v_prod_ids
    FROM public.loterias_sorteos
    WHERE activo = TRUE;
  END IF;

  IF COALESCE(array_length(v_prod_ids, 1), 0) = 0 THEN
    RAISE EXCEPTION 'No hay productos activos seleccionados para actualizar.' USING ERRCODE = 'P0001';
  END IF;

  SELECT
    BOOL_OR(conjunto_animales <> 'triple_1000'),
    BOOL_OR(conjunto_animales = 'triple_1000')
  INTO v_has_animal, v_has_triple
  FROM public.loterias_sorteos
  WHERE id = ANY(v_prod_ids);

  IF v_has_animal AND NOT v_has_triple THEN
    v_scope := 'ANIMAL';
  ELSIF v_has_triple AND NOT v_has_animal THEN
    v_scope := 'TRIPLE';
  ELSE
    v_scope := 'ALL';
  END IF;

  SELECT array_agg(DISTINCT UPPER(m)) INTO v_monedas
  FROM unnest(COALESCE(p_monedas, ARRAY['BOLIVARES', 'DOLARES'])) AS m
  WHERE UPPER(m) IN ('BOLIVARES', 'DOLARES');

  IF COALESCE(array_length(v_monedas, 1), 0) = 0 THEN
    v_monedas := ARRAY['BOLIVARES'];
  END IF;
  v_has_bolivares := ('BOLIVARES' = ANY(v_monedas));

  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      PERFORM public.mhplay_validate_corporate_candado(
        v_target_id,
        v_prod_id,
        NULL,
        v_moneda,
        p_monto_maximo,
        p_porcentaje,
        p_participa,
        p_limite_minimo,
        p_venta_fraccion,
        p_limite_tiempo,
        p_limite_final,
        p_limite_terminal,
        TRUE
      );
    END LOOP;
  END LOOP;

  IF COALESCE(p_cascade_children, FALSE) THEN
    IF v_target_id IS NULL THEN
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.rol IN ('banca', 'listero', 'agencia')
        AND u.activo = TRUE;
    ELSE
      SELECT array_agg(u.id) INTO v_target_ids
      FROM public.usuarios u
      WHERE u.id <> v_target_id
        AND u.activo = TRUE
        AND public.mhplay_in_subtree(v_target_id, u.id);
    END IF;
  END IF;

  FOREACH v_prod_id IN ARRAY v_prod_ids LOOP
    FOREACH v_moneda IN ARRAY v_monedas LOOP
      v_row_id := NULL;
      UPDATE public.topes_jugada
      SET
        monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
        porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
        participa = ROUND(COALESCE(p_participa, 0), 2),
        limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
        venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
        limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
        limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
        limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
        activo = TRUE,
        creado_por_id = v_me.id
      WHERE nodo_id IS NOT DISTINCT FROM v_target_id
        AND producto_id = v_prod_id
        AND moneda IS NOT DISTINCT FROM v_moneda
        AND numero_animal IS NULL
      RETURNING id INTO v_row_id;

      IF v_row_id IS NULL THEN
        INSERT INTO public.topes_jugada (
          nodo_id, producto_id, numero_animal, moneda,
          porcentaje, participa, limite_minimo, venta_fraccion,
          monto_maximo, limite_tiempo, limite_final, limite_terminal,
          activo, creado_por_id
        )
        VALUES (
          v_target_id, v_prod_id, NULL, v_moneda,
          ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
          ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
          ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
          ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
          TRUE, v_me.id
        );
      END IF;
      v_updated_count := v_updated_count + 1;

      IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
        FOREACH v_node_id IN ARRAY v_target_ids LOOP
          v_row_id := NULL;
          UPDATE public.topes_jugada
          SET
            monto_maximo = ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2),
            porcentaje = ROUND(COALESCE(p_porcentaje, 0), 2),
            participa = ROUND(COALESCE(p_participa, 0), 2),
            limite_minimo = ROUND(COALESCE(p_limite_minimo, 0), 2),
            venta_fraccion = ROUND(COALESCE(p_venta_fraccion, 0), 2),
            limite_tiempo = ROUND(COALESCE(p_limite_tiempo, 0), 2),
            limite_final = ROUND(COALESCE(p_limite_final, 0), 2),
            limite_terminal = ROUND(COALESCE(p_limite_terminal, 0), 2),
            activo = TRUE,
            creado_por_id = v_me.id
          WHERE nodo_id = v_node_id
            AND producto_id = v_prod_id
            AND moneda IS NOT DISTINCT FROM v_moneda
            AND numero_animal IS NULL
          RETURNING id INTO v_row_id;

          IF v_row_id IS NULL THEN
            INSERT INTO public.topes_jugada (
              nodo_id, producto_id, numero_animal, moneda,
              porcentaje, participa, limite_minimo, venta_fraccion,
              monto_maximo, limite_tiempo, limite_final, limite_terminal,
              activo, creado_por_id
            )
            VALUES (
              v_node_id, v_prod_id, NULL, v_moneda,
              ROUND(COALESCE(p_porcentaje, 0), 2), ROUND(COALESCE(p_participa, 0), 2),
              ROUND(COALESCE(p_limite_minimo, 0), 2), ROUND(COALESCE(p_venta_fraccion, 0), 2),
              ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2), ROUND(COALESCE(p_limite_tiempo, 0), 2),
              ROUND(COALESCE(p_limite_final, 0), 2), ROUND(COALESCE(p_limite_terminal, 0), 2),
              TRUE, v_me.id
            );
          END IF;
          v_updated_count := v_updated_count + 1;
        END LOOP;
      ELSE
        v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
          v_target_id,
          v_prod_id,
          v_moneda,
          p_monto_maximo,
          p_porcentaje,
          p_participa,
          v_me.id
        );
      END IF;
    END LOOP;
  END LOOP;

  IF v_target_id IS NOT NULL THEN
    PERFORM public.mhplay_sync_node_base_commission_and_limit(
      v_target_id,
      p_porcentaje,
      CASE WHEN v_has_bolivares THEN p_monto_maximo ELSE NULL END,
      v_scope
    );
  END IF;

  IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
    FOREACH v_node_id IN ARRAY v_target_ids LOOP
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_node_id,
        p_porcentaje,
        CASE WHEN v_has_bolivares THEN p_monto_maximo ELSE NULL END,
        v_scope
      );
    END LOOP;
  END IF;

  IF v_has_bolivares THEN
    v_synced_bs_limit := ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2);
  ELSIF v_target_id IS NOT NULL THEN
    SELECT CASE WHEN v_scope = 'TRIPLE' THEN cupo_triples ELSE cupo_animalitos END
    INTO v_synced_bs_limit
    FROM public.usuarios
    WHERE id = v_target_id;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', ROUND(GREATEST(0, LEAST(100, COALESCE(p_porcentaje, 0))), 2),
    'synced_max_bet_limit', v_synced_bs_limit
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_batch_save_corporate_rows(
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL,
  p_rows JSONB DEFAULT '[]'::jsonb
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target_id BIGINT;
  v_item JSONB;
  v_prod_id BIGINT;
  v_prod_set TEXT;
  v_moneda TEXT;
  v_porcentaje NUMERIC;
  v_participa NUMERIC;
  v_min NUMERIC;
  v_frac NUMERIC;
  v_max NUMERIC;
  v_tiempo NUMERIC;
  v_final NUMERIC;
  v_term NUMERIC;
  v_row_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_ani_cnt INTEGER := 0;
  v_ani_pct NUMERIC := 0;
  v_ani_bs_cnt INTEGER := 0;
  v_ani_bs_max NUMERIC := 0;
  v_tri_cnt INTEGER := 0;
  v_tri_pct NUMERIC := 0;
  v_tri_bs_cnt INTEGER := 0;
  v_tri_bs_max NUMERIC := 0;
  v_synced_bs_limit NUMERIC := NULL;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar configuración corporativa.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_config_corporativa') THEN
    RAISE EXCEPTION 'La configuración corporativa fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  v_target_id := public.mhplay_resolve_corporate_target_node(v_me, p_banca_id, p_listero_id, p_agencia_id);

  IF jsonb_typeof(COALESCE(p_rows, '[]'::jsonb)) <> 'array' OR jsonb_array_length(COALESCE(p_rows, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'No hay cambios pendientes para guardar.' USING ERRCODE = 'P0001';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_rows) LOOP
    v_prod_id := (v_item->>'producto_id')::BIGINT;
    v_moneda := UPPER(COALESCE(NULLIF(TRIM(v_item->>'moneda'), ''), 'BOLIVARES'));
    v_porcentaje := COALESCE((v_item->>'porcentaje')::NUMERIC, 0);
    v_participa := COALESCE((v_item->>'participa')::NUMERIC, 0);
    v_min := COALESCE((v_item->>'limite_minimo')::NUMERIC, 0);
    v_frac := COALESCE((v_item->>'venta_fraccion')::NUMERIC, 0);
    v_max := COALESCE((v_item->>'monto_maximo')::NUMERIC, 1000);
    v_tiempo := COALESCE((v_item->>'limite_tiempo')::NUMERIC, 0);
    v_final := COALESCE((v_item->>'limite_final')::NUMERIC, 0);
    v_term := COALESCE((v_item->>'limite_terminal')::NUMERIC, 0);

    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = v_prod_id;
    IF v_prod_set IS NULL THEN
      RAISE EXCEPTION 'Producto ID % no encontrado.', v_prod_id USING ERRCODE = 'P0001';
    END IF;

    PERFORM public.mhplay_validate_corporate_candado(
      v_target_id,
      v_prod_id,
      NULL,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_min,
      v_frac,
      v_tiempo,
      v_final,
      v_term,
      TRUE
    );

    v_row_id := NULL;
    UPDATE public.topes_jugada
    SET
      monto_maximo = ROUND(GREATEST(1, v_max), 2),
      porcentaje = ROUND(v_porcentaje, 2),
      participa = ROUND(v_participa, 2),
      limite_minimo = ROUND(v_min, 2),
      venta_fraccion = ROUND(v_frac, 2),
      limite_tiempo = ROUND(v_tiempo, 2),
      limite_final = ROUND(v_final, 2),
      limite_terminal = ROUND(v_term, 2),
      activo = TRUE,
      creado_por_id = v_me.id
    WHERE nodo_id IS NOT DISTINCT FROM v_target_id
      AND producto_id = v_prod_id
      AND moneda IS NOT DISTINCT FROM v_moneda
      AND numero_animal IS NULL
    RETURNING id INTO v_row_id;

    IF v_row_id IS NULL THEN
      INSERT INTO public.topes_jugada (
        nodo_id, producto_id, numero_animal, moneda,
        porcentaje, participa, limite_minimo, venta_fraccion,
        monto_maximo, limite_tiempo, limite_final, limite_terminal,
        activo, creado_por_id
      )
      VALUES (
        v_target_id, v_prod_id, NULL, v_moneda,
        ROUND(v_porcentaje, 2), ROUND(v_participa, 2),
        ROUND(v_min, 2), ROUND(v_frac, 2),
        ROUND(GREATEST(1, v_max), 2), ROUND(v_tiempo, 2),
        ROUND(v_final, 2), ROUND(v_term, 2),
        TRUE, v_me.id
      );
    END IF;

    v_updated_count := v_updated_count + 1;
    IF v_prod_set = 'triple_1000' THEN
      v_tri_cnt := v_tri_cnt + 1;
      v_tri_pct := v_tri_pct + ROUND(v_porcentaje, 2);
      IF v_moneda = 'BOLIVARES' THEN
        v_tri_bs_cnt := v_tri_bs_cnt + 1;
        v_tri_bs_max := v_tri_bs_max + ROUND(GREATEST(1, v_max), 2);
      END IF;
    ELSE
      v_ani_cnt := v_ani_cnt + 1;
      v_ani_pct := v_ani_pct + ROUND(v_porcentaje, 2);
      IF v_moneda = 'BOLIVARES' THEN
        v_ani_bs_cnt := v_ani_bs_cnt + 1;
        v_ani_bs_max := v_ani_bs_max + ROUND(GREATEST(1, v_max), 2);
      END IF;
    END IF;

    v_clamped_count := v_clamped_count + public.mhplay_clamp_descendant_rules(
      v_target_id,
      v_prod_id,
      v_moneda,
      v_max,
      v_porcentaje,
      v_participa,
      v_me.id
    );
  END LOOP;

  IF v_target_id IS NOT NULL THEN
    IF v_ani_cnt > 0 THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_target_id,
        ROUND(v_ani_pct / v_ani_cnt, 2),
        CASE WHEN v_ani_bs_cnt > 0 THEN ROUND(v_ani_bs_max / v_ani_bs_cnt, 2) ELSE NULL END,
        'ANIMAL'
      );
    END IF;
    IF v_tri_cnt > 0 THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_target_id,
        ROUND(v_tri_pct / v_tri_cnt, 2),
        CASE WHEN v_tri_bs_cnt > 0 THEN ROUND(v_tri_bs_max / v_tri_bs_cnt, 2) ELSE NULL END,
        'TRIPLE'
      );
    END IF;

    IF v_ani_bs_cnt > 0 THEN
      v_synced_bs_limit := ROUND(v_ani_bs_max / v_ani_bs_cnt, 2);
    ELSIF v_tri_bs_cnt > 0 THEN
      v_synced_bs_limit := ROUND(v_tri_bs_max / v_tri_bs_cnt, 2);
    ELSE
      SELECT CASE WHEN v_tri_cnt > 0 AND v_ani_cnt = 0 THEN cupo_triples ELSE cupo_animalitos END
      INTO v_synced_bs_limit
      FROM public.usuarios
      WHERE id = v_target_id;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', CASE WHEN v_ani_cnt > 0 THEN ROUND(v_ani_pct / v_ani_cnt, 2) WHEN v_tri_cnt > 0 THEN ROUND(v_tri_pct / v_tri_cnt, 2) ELSE NULL END,
    'synced_max_bet_limit', v_synced_bs_limit
  );
END;
$$;

-- 10. Actualizar mhplay_check_topes (con soporte p_currency, moneda en topes_jugada y validación de Banca)
DROP FUNCTION IF EXISTS public.mhplay_check_topes(BIGINT, JSONB);
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_req_currency TEXT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id AND sp.producto_id = v_prod.id AND sp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para tu Superbanca.');
      CONTINUE;
    END IF;

    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id AND bp.producto_id = v_prod.id AND bp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para la Banca asignada.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      v_errors := v_errors || jsonb_build_array(COALESCE(v_spec ->> 'error', 'Jugada inválida.'));
      CONTINUE;
    END IF;

    v_num := v_spec ->> 'normalized';
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    -- Nivel 0 (Máster): Límite Global de Riesgo por Jugada
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Número sobrepasado de cupo global (' || v_slot.product_name || ' #' || v_slot.norm_num || ' · ' || v_slot.draw_time ||
          '): tope global ' || v_slot.ticket_currency || ' ' || ROUND(v_master_global_cap, 2) || ', disponible ' || v_slot.ticket_currency || ' ' || ROUND(GREATEST(0, v_master_global_cap - v_sold), 2) || '.'
        );
        CONTINUE;
      END IF;
    END IF;

    -- Nivel 0B (Máster): Límites especiales por entidad
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Número sobrepasado de cupo global en ' || v_entity_name || ' (' || v_slot.product_name || ' #' || v_slot.norm_num ||
            '): tope ' || v_slot.ticket_currency || ' ' || ROUND(v_master_entity_cap, 2) || ', disponible ' || v_slot.ticket_currency || ' ' || ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2) || '.'
          );
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla (respeta regla explícita por moneda o el cupo administrativo de la Agencia)
    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope_moneda(v_listero_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope_moneda(v_banca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope_moneda(v_superbanca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope_moneda(NULL, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
          ', disponible ' || ROUND(GREATEST(0, v_sb_cap - v_sold), 2) || '.'
        );
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

-- 11. Actualizar mhplay_create_ticket (validación Superbanca + Banca + cupos por moneda)
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_item_mult NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    -- Validar habilitación del producto en la Superbanca superior
    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1
      FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id
        AND sp.producto_id = v_prod.id
        AND sp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para tu Superbanca.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    -- Validar habilitación del producto en la Banca asignada
    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1
      FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id
        AND bp.producto_id = v_prod.id
        AND bp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para la Banca asignada.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num || ':' || v_slot.tope_moneda)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global % %, vendido % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_master_global_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster por entidad)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite % %, vendido % %, disponible % %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_master_entity_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla (currency-aware, prioriza regla explícita en topes_jugada o cupo administrativo)
    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope_moneda(v_listero_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_listero_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope_moneda(v_banca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_banca_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope_moneda(v_superbanca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope_moneda(NULL, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo % %, vendido en red % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_sb_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    SELECT COALESCE(NULLIF((a ->> 'multiplier')::NUMERIC, 0), v_prod.multiplicador)
    INTO v_item_mult
    FROM jsonb_array_elements(COALESCE(v_prod.animales_json, '[]'::jsonb)) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    v_item_mult := COALESCE(v_item_mult, v_prod.multiplicador);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_item_mult, ROUND(v_amt * v_item_mult, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 022_fix_rpc_overloads.sql
-- ----------------------------------------------------------------------------
-- Migración 022: Limpiar sobrecargas previas de RPC y unificar mhplay_check_topes y mhplay_create_ticket

DROP FUNCTION IF EXISTS public.mhplay_check_topes();
DROP FUNCTION IF EXISTS public.mhplay_check_topes(bigint, jsonb);
DROP FUNCTION IF EXISTS public.mhplay_check_topes(bigint, jsonb, text);
DROP FUNCTION IF EXISTS public.mhplay_check_topes(jsonb);

DROP FUNCTION IF EXISTS public.mhplay_create_ticket();
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(bigint, jsonb);
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(bigint, jsonb, text);
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(jsonb);

-- 1. mhplay_check_topes (con soporte p_agency_id, p_items, p_currency)
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_req_currency TEXT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id AND sp.producto_id = v_prod.id AND sp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para tu Superbanca.');
      CONTINUE;
    END IF;

    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id AND bp.producto_id = v_prod.id AND bp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para la Banca asignada.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      v_errors := v_errors || jsonb_build_array(COALESCE(v_spec ->> 'error', 'Jugada inválida.'));
      CONTINUE;
    END IF;

    v_num := v_spec ->> 'normalized';
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);
    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('El monto mínimo para ' || v_prod.nombre || ' #' || v_num || ' es ' || v_prod.apuesta_min);
      CONTINUE;
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('El sorteo ' || v_prod.nombre || ' ' || v_draw_time || ' ya fue premiado y cerrado.');
      CONTINUE;
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
  LOOP
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        v_errors := v_errors || jsonb_build_array('Límite global excedido para ' || v_slot.product_name || ' #' || v_slot.norm_num);
      END IF;
    END IF;

    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array('Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time || ').');
    END IF;

    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope_moneda(v_banca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array('Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time || ').');
        END IF;
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

-- 2. mhplay_create_ticket (con soporte p_agency_id, p_items, p_currency)
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_item_mult NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id AND sp.producto_id = v_prod.id AND sp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para tu Superbanca.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id AND bp.producto_id = v_prod.id AND bp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para la Banca asignada.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num || ':' || v_slot.tope_moneda)
    );

    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    SELECT COALESCE(NULLIF((a ->> 'multiplier')::NUMERIC, 0), v_prod.multiplicador)
    INTO v_item_mult
    FROM jsonb_array_elements(COALESCE(v_prod.animales_json, '[]'::jsonb)) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    v_item_mult := COALESCE(v_item_mult, v_prod.multiplicador);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_item_mult, ROUND(v_amt * v_item_mult, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 023_repair_taquilla_and_products_rpc.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 023: Reparación Integral e Idempotente de Catálogo,
-- Productos por Superbanca/Banca y RPCs de Venta en Taquilla (.exe y Web)
-- ============================================================================
-- Seguro para ejecutar sobre cualquier estado previo:
--   * NO borra ni altera datos existentes de usuarios, tickets, resultados ni topes.
--   * NO modifica mhplay_get_hierarchy ni el cron/automatización de resultados.
--   * Garantiza la existencia de superbanca_productos, banca_productos,
--     mhplay_get_user_superbanca_id, mhplay_get_user_banca_id,
--     mhplay_get_products(), mhplay_effective_node_tope_moneda(),
--     mhplay_check_topes(p_agency_id, p_items, p_currency) y
--     mhplay_create_ticket(p_agency_id, p_items, p_currency).
-- ============================================================================

ALTER TABLE public.topes_jugada
  ADD COLUMN IF NOT EXISTS moneda TEXT DEFAULT 'BOLIVARES';

-- 1. Tabla y helpers de Superbanca Productos (Migración 020)
CREATE TABLE IF NOT EXISTS public.superbanca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  superbanca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (superbanca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_superbanca_productos_sb
  ON public.superbanca_productos (superbanca_id, habilitado, producto_id);

CREATE INDEX IF NOT EXISTS idx_superbanca_productos_prod
  ON public.superbanca_productos (producto_id, habilitado);

INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'superbanca'
ON CONFLICT (superbanca_id, producto_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.mhplay_get_user_superbanca_id(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id, 0 AS depth
    FROM public.usuarios
    WHERE id = p_user_id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id, a.depth + 1
    FROM public.usuarios u
    INNER JOIN anc a ON u.id = a.padre_id
    WHERE a.depth < 12
  )
  SELECT id
  FROM anc
  WHERE rol = 'superbanca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

ALTER TABLE public.superbanca_productos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS superbanca_productos_master_all ON public.superbanca_productos;
CREATE POLICY superbanca_productos_master_all ON public.superbanca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS superbanca_productos_network_select ON public.superbanca_productos;
CREATE POLICY superbanca_productos_network_select ON public.superbanca_productos
  FOR SELECT USING (
    superbanca_id = public.mhplay_get_user_superbanca_id(public.mhplay_current_usuario_id())
  );

-- 2. Tabla y helpers de Banca Productos (Migración 021)
CREATE TABLE IF NOT EXISTS public.banca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  banca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (banca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_banca_productos_banca
  ON public.banca_productos (banca_id, habilitado, producto_id);

CREATE INDEX IF NOT EXISTS idx_banca_productos_prod
  ON public.banca_productos (producto_id, habilitado);

INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'banca'
ON CONFLICT (banca_id, producto_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.mhplay_get_user_banca_id(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id, 0 AS depth
    FROM public.usuarios
    WHERE id = p_user_id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id, a.depth + 1
    FROM public.usuarios u
    INNER JOIN anc a ON u.id = a.padre_id
    WHERE a.depth < 12
  )
  SELECT id
  FROM anc
  WHERE rol = 'banca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

ALTER TABLE public.banca_productos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS banca_productos_master_all ON public.banca_productos;
CREATE POLICY banca_productos_master_all ON public.banca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS banca_productos_super_banca_manage ON public.banca_productos;
CREATE POLICY banca_productos_super_banca_manage ON public.banca_productos
  FOR ALL USING (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  )
  WITH CHECK (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  );

DROP POLICY IF EXISTS banca_productos_network_select ON public.banca_productos;
CREATE POLICY banca_productos_network_select ON public.banca_productos
  FOR SELECT USING (
    banca_id = public.mhplay_get_user_banca_id(public.mhplay_current_usuario_id())
  );

-- 3. Restaurar public.mhplay_get_products() con estructura {"products": [...]}
CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
              AND COALESCE(sp.habilitado, TRUE) = TRUE
          )
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);

  IF v_me.rol = 'superbanca' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        LEFT JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
        WHERE v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_banca_id := public.mhplay_get_user_banca_id(v_me.id);

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

-- 4. Helper de tope efectivo por moneda (BOLIVARES / DOLARES)
CREATE OR REPLACE FUNCTION public.mhplay_effective_node_tope_moneda(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT,
  p_moneda TEXT DEFAULT 'BOLIVARES'
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT tj.monto_maximo
  FROM public.topes_jugada tj
  WHERE tj.activo = TRUE
    AND tj.nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND (tj.producto_id IS NULL OR tj.producto_id = p_producto_id)
    AND (tj.numero_animal IS NULL OR tj.numero_animal = '' OR tj.numero_animal = p_numero_animal)
    AND UPPER(COALESCE(tj.moneda, 'BOLIVARES')) = CASE
      WHEN UPPER(TRIM(COALESCE(p_moneda, 'BOLIVARES'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
      ELSE 'BOLIVARES'
    END
  ORDER BY
    CASE WHEN tj.producto_id IS NOT NULL THEN 0 ELSE 1 END,
    CASE WHEN tj.numero_animal IS NOT NULL AND tj.numero_animal <> '' THEN 0 ELSE 1 END,
    tj.id DESC
  LIMIT 1;
$$;

-- 5. Unificar firmas de mhplay_check_topes y mhplay_create_ticket (sin sobrecargas duplicadas)
DROP FUNCTION IF EXISTS public.mhplay_check_topes();
DROP FUNCTION IF EXISTS public.mhplay_check_topes(bigint, jsonb);
DROP FUNCTION IF EXISTS public.mhplay_check_topes(bigint, jsonb, text);
DROP FUNCTION IF EXISTS public.mhplay_check_topes(jsonb);

DROP FUNCTION IF EXISTS public.mhplay_create_ticket();
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(bigint, jsonb);
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(bigint, jsonb, text);
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(jsonb);

CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_req_currency TEXT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id AND sp.producto_id = v_prod.id AND sp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para tu Superbanca.');
      CONTINUE;
    END IF;

    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id AND bp.producto_id = v_prod.id AND bp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para la Banca asignada.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      v_errors := v_errors || jsonb_build_array(COALESCE(v_spec ->> 'error', 'Jugada inválida.'));
      CONTINUE;
    END IF;

    v_num := v_spec ->> 'normalized';
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Número sobrepasado de cupo global (' || v_slot.product_name || ' #' || v_slot.norm_num || ' · ' || v_slot.draw_time ||
          '): tope global ' || v_slot.ticket_currency || ' ' || ROUND(v_master_global_cap, 2) || ', disponible ' || v_slot.ticket_currency || ' ' || ROUND(GREATEST(0, v_master_global_cap - v_sold), 2) || '.'
        );
        CONTINUE;
      END IF;
    END IF;

    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Número sobrepasado de cupo global en ' || v_entity_name || ' (' || v_slot.product_name || ' #' || v_slot.norm_num ||
            '): tope ' || v_slot.ticket_currency || ' ' || ROUND(v_master_entity_cap, 2) || ', disponible ' || v_slot.ticket_currency || ' ' || ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2) || '.'
          );
        END IF;
      END IF;
    END LOOP;

    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope_moneda(v_listero_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope_moneda(v_banca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope_moneda(v_superbanca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope_moneda(NULL, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
          ', disponible ' || ROUND(GREATEST(0, v_sb_cap - v_sold), 2) || '.'
        );
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_item_mult NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id AND sp.producto_id = v_prod.id AND sp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para tu Superbanca.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id AND bp.producto_id = v_prod.id AND bp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para la Banca asignada.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num || ':' || v_slot.tope_moneda)
    );

    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global % %, vendido % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_master_global_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite % %, vendido % %, disponible % %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_master_entity_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope_moneda(v_listero_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_listero_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope_moneda(v_banca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_banca_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope_moneda(v_superbanca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope_moneda(NULL, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo % %, vendido en red % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_sb_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    SELECT COALESCE(NULLIF((a ->> 'multiplier')::NUMERIC, 0), v_prod.multiplicador)
    INTO v_item_mult
    FROM jsonb_array_elements(COALESCE(v_prod.animales_json, '[]'::jsonb)) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    v_item_mult := COALESCE(v_item_mult, v_prod.multiplicador);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_item_mult, ROUND(v_amt * v_item_mult, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 024_repair_format_product_and_topes.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 024: Blindaje COALESCE en mhplay_format_product,
-- mhplay_get_topes y mhplay_get_printer_settings (sin nulos en campos numéricos)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_format_product(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', COALESCE(p_ls.codigo, ''),
    'name', COALESCE(p_ls.nombre, ''),
    'payout_multiplier', COALESCE(p_ls.multiplicador, 30)::float8,
    'animal_set', COALESCE(p_ls.conjunto_animales, 'loto_activo_38'),
    'animals', COALESCE(p_ls.animales_json, '[]'::jsonb),
    'draw_times', COALESCE(p_ls.horarios_json, '[]'::jsonb),
    'close_minutes_before', COALESCE(p_ls.minutos_cierre, 5),
    'min_bet', COALESCE(p_ls.apuesta_min, 1)::float8,
    'max_bet', COALESCE(p_ls.apuesta_max, 5000)::float8,
    'currency', COALESCE(p_ls.moneda, 'Bs.'),
    'active', CASE WHEN COALESCE(p_ls.activo, TRUE) THEN 1 ELSE 0 END,
    'is_default', CASE WHEN COALESCE(p_ls.es_default, FALSE) THEN 1 ELSE 0 END,
    'auto_premiar_api', COALESCE(p_ls.auto_premiar_api, FALSE),
    'tipo_juego_id', tj.id,
    'game_type_code', COALESCE(tj.codigo, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
    'game_type_name', COALESCE(tj.nombre, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
    'selecciones_por_jugada', COALESCE(p_ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
    'orden_importa', COALESCE(tj.orden_importa, FALSE),
    'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
    'formato_numero', COALESCE(tj.formato_numero, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
    'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
    'comision_base_pct', COALESCE(p_ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
    'cupo_base_max', COALESCE(p_ls.cupo_base_max, tj.cupo_base_max, p_ls.apuesta_max, 5000)::float8,
    'producto_referencia_id', p_ls.producto_referencia_id,
    'producto_referencia_nombre', ref.nombre,
    'created_at', to_char(p_ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  )
  FROM (SELECT 1) AS dummy
  LEFT JOIN public.tipos_juego tj ON tj.id = p_ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = p_ls.producto_referencia_id;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_topes()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'topes', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'moneda', COALESCE(tj.moneda, 'BOLIVARES'),
          'porcentaje', COALESCE(tj.porcentaje, 0)::float8,
          'participa', COALESCE(tj.participa, 0)::float8,
          'limite_minimo', COALESCE(tj.limite_minimo, 0)::float8,
          'venta_fraccion', COALESCE(tj.venta_fraccion, 0)::float8,
          'monto_maximo', COALESCE(tj.monto_maximo, 0)::float8,
          'limite_tiempo', COALESCE(tj.limite_tiempo, 0)::float8,
          'limite_final', COALESCE(tj.limite_final, 0)::float8,
          'limite_terminal', COALESCE(tj.limite_terminal, 0)::float8,
          'activo', COALESCE(tj.activo, TRUE),
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY
          CASE
            WHEN tj.nodo_id IS NULL THEN 0
            WHEN u.rol = 'superbanca' THEN 1
            WHEN u.rol = 'banca' THEN 2
            WHEN u.rol = 'listero' THEN 3
            ELSE 4
          END,
          u.nombre NULLS FIRST,
          ls.nombre NULLS FIRST,
          tj.moneda,
          tj.numero_animal NULLS FIRST,
          tj.id DESC
      )
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      WHERE v_me.rol = 'ROLE_MASTER_ADMIN'
         OR tj.nodo_id IS NULL
         OR public.mhplay_in_subtree(v_me.id, tj.nodo_id)
         OR public.mhplay_in_subtree(tj.nodo_id, v_me.id)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_printer_settings()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_s public.config_impresora;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_me.id, UPPER(v_me.nombre), 'Taquilla Oficial de Animalitos')
  ON CONFLICT (nodo_id) DO NOTHING;

  SELECT * INTO v_s FROM public.config_impresora WHERE nodo_id = v_me.id;

  RETURN jsonb_build_object(
    'settings', jsonb_build_object(
      'node_id', COALESCE(v_s.nodo_id, v_me.id),
      'paper_width', COALESCE(v_s.ancho_papel, '58mm'),
      'header_title', COALESCE(v_s.titulo_encabezado, UPPER(v_me.nombre)),
      'header_subtitle', COALESCE(v_s.subtitulo_encabezado, 'Taquilla Oficial de Animalitos'),
      'footer_note', COALESCE(v_s.pie_pagina, 'Conserve su ticket. Valido por 3 dias.'),
      'auto_print', CASE WHEN COALESCE(v_s.auto_imprimir, TRUE) THEN 1 ELSE 0 END,
      'show_qr', CASE WHEN COALESCE(v_s.mostrar_qr, TRUE) THEN 1 ELSE 0 END,
      'copies', COALESCE(v_s.copias, 1)
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 025_repair_superbanca_and_catalog_full.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 025: Reparación Integral de Catálogo, Productos en
-- Superbanca / Banca / Taquilla .exe y Blindaje de RPCs (Idempotente / Segura)
-- ============================================================================
-- Garantías de seguridad (NO destructiva):
--   * NO borra ni modifica tickets, apuestas, resultados, topes, comisiones,
--     cupos, usuarios ni configuraciones de API / cron.
--   * NO modifica mhplay_get_hierarchy ni las reglas de visibilidad por rol.
--   * Consolida 024 + reparación de superbanca_productos / banca_productos,
--     triggers de auto-asignación, columnas de loterias_sorteos / tipos_juego
--     y blindaje COALESCE para Web y Taquilla Windows (.exe).
-- ============================================================================

-- 1. Asegurar columnas de jerarquía y monedas (idempotente)
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS razon_social TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS rif TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS direccion_fiscal TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS telefono_contacto TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT 2000;

ALTER TABLE public.topes_jugada
  ADD COLUMN IF NOT EXISTS moneda TEXT DEFAULT 'BOLIVARES';

-- 2. Asegurar tabla public.tipos_juego y sus 4 tipos base del sistema
CREATE TABLE IF NOT EXISTS public.tipos_juego (
  id BIGSERIAL PRIMARY KEY,
  codigo TEXT NOT NULL UNIQUE,
  nombre TEXT NOT NULL,
  descripcion TEXT NOT NULL DEFAULT '',
  selecciones_por_jugada INTEGER NOT NULL DEFAULT 1 CHECK (selecciones_por_jugada BETWEEN 1 AND 10),
  orden_importa BOOLEAN NOT NULL DEFAULT FALSE,
  permite_repetidos BOOLEAN NOT NULL DEFAULT FALSE,
  formato_numero TEXT NOT NULL DEFAULT 'animalito_2d',
  conjunto_elementos TEXT NOT NULL DEFAULT 'standard_38',
  modo_evaluacion TEXT NOT NULL DEFAULT 'exacto',
  multiplicador_defecto NUMERIC(10, 2) NOT NULL DEFAULT 30,
  comision_base_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  cupo_base_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  es_sistema BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.tipos_juego (
  codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
  formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
  comision_base_pct, cupo_base_max, activo, es_sistema
)
VALUES
  ('ANIMALITOS', 'Animalitos', 'Apuesta directa de 1 figura o número por sorteo (0, 00, 01–36 / 01–75).', 1, FALSE, FALSE, 'animalito_2d', 'standard_38', 'exacto', 30, 15, 5000, TRUE, TRUE),
  ('TRIPLES', 'Triples (000–999)', 'Apuesta directa de 3 dígitos (000 a 999) por sorteo.', 1, TRUE, FALSE, 'triple_3d', 'triple_1000', 'exacto', 600, 15, 5000, TRUE, TRUE),
  ('TRIPLETAS', 'Tripletas (3 Selecciones)', 'Combinación de 3 números/animalitos distintos en sorteos del día.', 3, FALSE, FALSE, 'animalito_2d', 'standard_38', 'conjunto_sorteos_dia', 50, 15, 2000, TRUE, TRUE),
  ('TERMINALES', 'Terminales (00–99)', 'Apuesta a los últimos 2 dígitos (00 a 99) del resultado ganador.', 1, TRUE, FALSE, 'dos_digitos', 'terminal_100', 'terminal_2d', 60, 15, 5000, TRUE, TRUE)
ON CONFLICT (codigo) DO NOTHING;

-- 3. Asegurar columnas dinámicas en public.loterias_sorteos
ALTER TABLE public.loterias_sorteos
  ADD COLUMN IF NOT EXISTS auto_premiar_api BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS tipo_juego_id BIGINT REFERENCES public.tipos_juego(id),
  ADD COLUMN IF NOT EXISTS selecciones_por_jugada INTEGER DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_base_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_base_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS producto_referencia_id BIGINT REFERENCES public.loterias_sorteos(id) ON DELETE SET NULL;

UPDATE public.loterias_sorteos ls
SET
  tipo_juego_id = COALESCE(
    ls.tipo_juego_id,
    CASE
      WHEN ls.conjunto_animales = 'triple_1000' THEN (SELECT id FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1)
      WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN (SELECT id FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1)
      ELSE (SELECT id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1)
    END
  ),
  selecciones_por_jugada = COALESCE(ls.selecciones_por_jugada, 1),
  cupo_base_max = COALESCE(NULLIF(ls.cupo_base_max, 0), ls.apuesta_max, 5000)
WHERE ls.tipo_juego_id IS NULL
   OR ls.selecciones_por_jugada IS NULL
   OR ls.cupo_base_max IS NULL
   OR ls.cupo_base_max = 0;

-- 4. Asegurar tablas, RLS y triggers de superbanca_productos y banca_productos
CREATE TABLE IF NOT EXISTS public.superbanca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  superbanca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (superbanca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_superbanca_productos_sb
  ON public.superbanca_productos (superbanca_id, habilitado, producto_id);
CREATE INDEX IF NOT EXISTS idx_superbanca_productos_prod
  ON public.superbanca_productos (producto_id, habilitado);

CREATE TABLE IF NOT EXISTS public.banca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  banca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (banca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_banca_productos_banca
  ON public.banca_productos (banca_id, habilitado, producto_id);
CREATE INDEX IF NOT EXISTS idx_banca_productos_prod
  ON public.banca_productos (producto_id, habilitado);

CREATE OR REPLACE FUNCTION public.mhplay_get_user_superbanca_id(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id, 0 AS depth
    FROM public.usuarios
    WHERE id = p_user_id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id, a.depth + 1
    FROM public.usuarios u
    INNER JOIN anc a ON u.id = a.padre_id
    WHERE a.depth < 12
  )
  SELECT id
  FROM anc
  WHERE rol = 'superbanca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_user_banca_id(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id, 0 AS depth
    FROM public.usuarios
    WHERE id = p_user_id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id, a.depth + 1
    FROM public.usuarios u
    INNER JOIN anc a ON u.id = a.padre_id
    WHERE a.depth < 12
  )
  SELECT id
  FROM anc
  WHERE rol = 'banca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

ALTER TABLE public.superbanca_productos ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS superbanca_productos_master_all ON public.superbanca_productos;
CREATE POLICY superbanca_productos_master_all ON public.superbanca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS superbanca_productos_network_select ON public.superbanca_productos;
CREATE POLICY superbanca_productos_network_select ON public.superbanca_productos
  FOR SELECT USING (
    superbanca_id = public.mhplay_get_user_superbanca_id(public.mhplay_current_usuario_id())
  );

ALTER TABLE public.banca_productos ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS banca_productos_master_all ON public.banca_productos;
CREATE POLICY banca_productos_master_all ON public.banca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS banca_productos_super_banca_manage ON public.banca_productos;
CREATE POLICY banca_productos_super_banca_manage ON public.banca_productos
  FOR ALL USING (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  )
  WITH CHECK (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  );

DROP POLICY IF EXISTS banca_productos_network_select ON public.banca_productos;
CREATE POLICY banca_productos_network_select ON public.banca_productos
  FOR SELECT USING (
    banca_id = public.mhplay_get_user_banca_id(public.mhplay_current_usuario_id())
  );

-- Triggers automáticos para nuevas Superbancas, Bancas y Productos
CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF NEW.rol = 'superbanca' THEN
    INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
    SELECT NEW.id, ls.id, TRUE
    FROM public.loterias_sorteos ls
    ON CONFLICT (superbanca_id, producto_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_superbanca_productos_user ON public.usuarios;
CREATE TRIGGER trg_seed_superbanca_productos_user
AFTER INSERT OR UPDATE OF rol ON public.usuarios
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_user();

CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
  SELECT u.id, NEW.id, TRUE
  FROM public.usuarios u
  WHERE u.rol = 'superbanca'
  ON CONFLICT (superbanca_id, producto_id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_superbanca_productos_product ON public.loterias_sorteos;
CREATE TRIGGER trg_seed_superbanca_productos_product
AFTER INSERT ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_product();

CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_banca_productos_on_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF NEW.rol = 'banca' THEN
    INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
    SELECT NEW.id, ls.id, TRUE
    FROM public.loterias_sorteos ls
    ON CONFLICT (banca_id, producto_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_banca_productos_user ON public.usuarios;
CREATE TRIGGER trg_seed_banca_productos_user
AFTER INSERT OR UPDATE OF rol ON public.usuarios
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_banca_productos_on_user();

CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_banca_productos_on_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
  SELECT u.id, NEW.id, TRUE
  FROM public.usuarios u
  WHERE u.rol = 'banca'
  ON CONFLICT (banca_id, producto_id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_banca_productos_product ON public.loterias_sorteos;
CREATE TRIGGER trg_seed_banca_productos_product
AFTER INSERT ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_banca_productos_on_product();

-- Backfill seguro de filas faltantes
INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'superbanca'
ON CONFLICT (superbanca_id, producto_id) DO NOTHING;

INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'banca'
ON CONFLICT (banca_id, producto_id) DO NOTHING;

-- Auto-reparación NO destructiva:
-- Solo si una Superbanca o Banca quedó con 0 productos habilitados (todos en FALSE),
-- los rehabilita automáticamente sin tocar Superbancas/Bancas con selección parcial.
DO $$
DECLARE
  v_sb RECORD;
  v_bn RECORD;
  v_sb_id BIGINT;
BEGIN
  FOR v_sb IN SELECT id FROM public.usuarios WHERE rol = 'superbanca' LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM public.superbanca_productos sp
      JOIN public.loterias_sorteos ls ON ls.id = sp.producto_id
      WHERE sp.superbanca_id = v_sb.id
        AND sp.habilitado = TRUE
    ) THEN
      UPDATE public.superbanca_productos
      SET habilitado = TRUE, updated_at = NOW()
      WHERE superbanca_id = v_sb.id;
    END IF;
  END LOOP;

  FOR v_bn IN SELECT id FROM public.usuarios WHERE rol = 'banca' LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM public.banca_productos bp
      JOIN public.loterias_sorteos ls ON ls.id = bp.producto_id
      WHERE bp.banca_id = v_bn.id
        AND bp.habilitado = TRUE
        AND ls.activo = TRUE
    ) THEN
      v_sb_id := public.mhplay_get_user_superbanca_id(v_bn.id);
      UPDATE public.banca_productos bp
      SET habilitado = TRUE, updated_at = NOW()
      FROM public.loterias_sorteos ls
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      WHERE bp.banca_id = v_bn.id
        AND bp.producto_id = ls.id
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE);
    END IF;
  END LOOP;
END $$;

-- 5. Blindaje COALESCE en mhplay_format_node, mhplay_format_product,
--    mhplay_get_products, mhplay_get_topes y mhplay_get_printer_settings
CREATE OR REPLACE FUNCTION public.mhplay_format_node(p_u public.usuarios)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_u.id,
    'code', COALESCE(p_u.codigo, ''),
    'name', COALESCE(p_u.nombre, ''),
    'role', COALESCE(p_u.rol, 'agencia'),
    'parent_id', p_u.padre_id,
    'parent_name', (SELECT p.nombre FROM public.usuarios p WHERE p.id = p_u.padre_id),
    'username', COALESCE(p_u.usuario, ''),
    'commission_pct', COALESCE(p_u.comision_pct, 0)::float8,
    'max_bet_limit', COALESCE(p_u.tope_jugada, 5000)::float8,
    'comision_animalitos', COALESCE(p_u.comision_animalitos, p_u.comision_pct, 15)::float8,
    'cupo_animalitos', COALESCE(p_u.cupo_animalitos, p_u.tope_jugada, 5000)::float8,
    'comision_triples', COALESCE(p_u.comision_triples, p_u.comision_pct, 15)::float8,
    'cupo_triples', COALESCE(p_u.cupo_triples, p_u.tope_jugada, 5000)::float8,
    'comision_tripletas', COALESCE(p_u.comision_tripletas, p_u.comision_animalitos, p_u.comision_pct, 15)::float8,
    'cupo_tripletas', COALESCE(p_u.cupo_tripletas, p_u.cupo_animalitos, p_u.tope_jugada, 2000)::float8,
    'active', CASE WHEN COALESCE(p_u.activo, TRUE) THEN 1 ELSE 0 END,
    'device_id', p_u.device_id,
    'locked_at', CASE WHEN p_u.locked_at IS NOT NULL THEN to_char(p_u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
    'razon_social', p_u.razon_social,
    'rif', p_u.rif,
    'direccion_fiscal', p_u.direccion_fiscal,
    'telefono_contacto', p_u.telefono_contacto,
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

CREATE OR REPLACE FUNCTION public.mhplay_format_product(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', COALESCE(p_ls.codigo, ''),
    'name', COALESCE(p_ls.nombre, ''),
    'payout_multiplier', COALESCE(p_ls.multiplicador, 30)::float8,
    'animal_set', COALESCE(p_ls.conjunto_animales, 'loto_activo_38'),
    'animals', COALESCE(p_ls.animales_json, '[]'::jsonb),
    'draw_times', COALESCE(p_ls.horarios_json, '[]'::jsonb),
    'close_minutes_before', COALESCE(p_ls.minutos_cierre, 5),
    'min_bet', COALESCE(p_ls.apuesta_min, 1)::float8,
    'max_bet', COALESCE(p_ls.apuesta_max, 5000)::float8,
    'currency', COALESCE(p_ls.moneda, 'Bs.'),
    'active', CASE WHEN COALESCE(p_ls.activo, TRUE) THEN 1 ELSE 0 END,
    'is_default', CASE WHEN COALESCE(p_ls.es_default, FALSE) THEN 1 ELSE 0 END,
    'auto_premiar_api', COALESCE(p_ls.auto_premiar_api, FALSE),
    'tipo_juego_id', tj.id,
    'game_type_code', COALESCE(tj.codigo, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
    'game_type_name', COALESCE(tj.nombre, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
    'selecciones_por_jugada', COALESCE(p_ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
    'orden_importa', COALESCE(tj.orden_importa, FALSE),
    'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
    'formato_numero', COALESCE(tj.formato_numero, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
    'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
    'comision_base_pct', COALESCE(p_ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
    'cupo_base_max', COALESCE(p_ls.cupo_base_max, tj.cupo_base_max, p_ls.apuesta_max, 5000)::float8,
    'producto_referencia_id', p_ls.producto_referencia_id,
    'producto_referencia_nombre', ref.nombre,
    'created_at', to_char(p_ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  )
  FROM (SELECT 1) AS dummy
  LEFT JOIN public.tipos_juego tj ON tj.id = p_ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = p_ls.producto_referencia_id;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
              AND COALESCE(sp.habilitado, TRUE) = TRUE
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        LEFT JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
        WHERE v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_topes()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'topes', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'moneda', COALESCE(tj.moneda, 'BOLIVARES'),
          'porcentaje', COALESCE(tj.porcentaje, 0)::float8,
          'participa', COALESCE(tj.participa, 0)::float8,
          'limite_minimo', COALESCE(tj.limite_minimo, 0)::float8,
          'venta_fraccion', COALESCE(tj.venta_fraccion, 0)::float8,
          'monto_maximo', COALESCE(tj.monto_maximo, 0)::float8,
          'limite_tiempo', COALESCE(tj.limite_tiempo, 0)::float8,
          'limite_final', COALESCE(tj.limite_final, 0)::float8,
          'limite_terminal', COALESCE(tj.limite_terminal, 0)::float8,
          'activo', COALESCE(tj.activo, TRUE),
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY
          CASE
            WHEN tj.nodo_id IS NULL THEN 0
            WHEN u.rol = 'superbanca' THEN 1
            WHEN u.rol = 'banca' THEN 2
            WHEN u.rol = 'listero' THEN 3
            ELSE 4
          END,
          u.nombre NULLS FIRST,
          ls.nombre NULLS FIRST,
          tj.moneda,
          tj.numero_animal NULLS FIRST,
          tj.id DESC
      )
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      WHERE v_me.rol = 'ROLE_MASTER_ADMIN'
         OR tj.nodo_id IS NULL
         OR public.mhplay_in_subtree(v_me.id, tj.nodo_id)
         OR public.mhplay_in_subtree(tj.nodo_id, v_me.id)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_printer_settings()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_s public.config_impresora;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_me.id, UPPER(v_me.nombre), 'Taquilla Oficial de Animalitos')
  ON CONFLICT (nodo_id) DO NOTHING;

  SELECT * INTO v_s FROM public.config_impresora WHERE nodo_id = v_me.id;

  RETURN jsonb_build_object(
    'settings', jsonb_build_object(
      'node_id', COALESCE(v_s.nodo_id, v_me.id),
      'paper_width', COALESCE(v_s.ancho_papel, '58mm'),
      'header_title', COALESCE(v_s.titulo_encabezado, UPPER(v_me.nombre)),
      'header_subtitle', COALESCE(v_s.subtitulo_encabezado, 'Taquilla Oficial de Animalitos'),
      'footer_note', COALESCE(v_s.pie_pagina, 'Conserve su ticket. Valido por 3 dias.'),
      'auto_print', CASE WHEN COALESCE(v_s.auto_imprimir, TRUE) THEN 1 ELSE 0 END,
      'show_qr', CASE WHEN COALESCE(v_s.mostrar_qr, TRUE) THEN 1 ELSE 0 END,
      'copies', COALESCE(v_s.copias, 1)
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 026_realtime_results_sync_1min.sql
-- ----------------------------------------------------------------------------
-- MHplay — Migración 026: Sincronización de Resultados cada 1 minuto
-- Script seguro e idempotente (NO borra datos, cupos, usuarios ni configuraciones).

UPDATE public.api_providers
SET intervalo_minutos = 1
WHERE (tipo IN ('tuazar', 'loteriadehoy')
   OR endpoint_url ILIKE '%tuazar.com%'
   OR endpoint_url ILIKE '%loteriadehoy.com%')
  AND intervalo_minutos > 1;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 027_repair_banca_productos_rpcs.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 027: Reparación Segura e Idempotente de los RPCs de
-- Productos Activos por Banca (mhplay_get_banca_products / set_banca_product)
-- ============================================================================
-- * NO borra datos existentes ni modifica mhplay_get_hierarchy, tickets,
--   topes, resultados ni cron/API.
-- * Elimina firmas antiguas incompatibles (ej. RETURNS TABLE o stubs previos)
--   para recrear las funciones JSONB esperadas por Web, Móvil y Taquilla .exe.
-- ============================================================================

-- 1. Asegurar tabla public.banca_productos y triggers (idempotente)
CREATE TABLE IF NOT EXISTS public.banca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  banca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (banca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_banca_productos_banca
  ON public.banca_productos (banca_id, habilitado, producto_id);

CREATE INDEX IF NOT EXISTS idx_banca_productos_prod
  ON public.banca_productos (producto_id, habilitado);

INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'banca'
ON CONFLICT (banca_id, producto_id) DO NOTHING;

-- 2. Eliminar posibles firmas/retornos antiguos antes de recrear JSONB
DROP FUNCTION IF EXISTS public.mhplay_get_banca_products();
DROP FUNCTION IF EXISTS public.mhplay_get_banca_products(BIGINT);
DROP FUNCTION IF EXISTS public.mhplay_get_banca_products(INTEGER);

DROP FUNCTION IF EXISTS public.mhplay_set_banca_product(BIGINT, BIGINT, BOOLEAN);
DROP FUNCTION IF EXISTS public.mhplay_set_banca_product(INTEGER, INTEGER, BOOLEAN);

DROP FUNCTION IF EXISTS public.mhplay_set_banca_products_bulk(BIGINT, BIGINT[]);
DROP FUNCTION IF EXISTS public.mhplay_set_banca_products_bulk(BIGINT, INTEGER[]);
DROP FUNCTION IF EXISTS public.mhplay_set_banca_products_bulk(INTEGER, INTEGER[]);

-- 3. Recrear mhplay_get_banca_products(p_banca_id BIGINT DEFAULT NULL) -> JSONB
CREATE OR REPLACE FUNCTION public.mhplay_get_banca_products(
  p_banca_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_banca_id BIGINT := p_banca_id;
  v_sb_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'banca' THEN
    IF v_banca_id IS NOT NULL AND v_banca_id <> v_me.id THEN
      RAISE EXCEPTION 'Solo puedes consultar la configuración de productos de tu propia Banca.' USING ERRCODE = 'P0001';
    END IF;
    v_banca_id := v_me.id;
  ELSIF v_banca_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.usuarios u
      WHERE u.id = v_banca_id
        AND u.rol = 'banca'
        AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ) THEN
      RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT u.id INTO v_banca_id
    FROM public.usuarios u
    WHERE u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ORDER BY u.id ASC
    LIMIT 1;
  END IF;

  v_sb_id := CASE WHEN v_banca_id IS NOT NULL THEN public.mhplay_get_user_superbanca_id(v_banca_id) ELSE NULL END;

  RETURN jsonb_build_object(
    'banca_id', v_banca_id,
    'summaries', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'banca_id', u.id,
          'superbanca_id', public.mhplay_get_user_superbanca_id(u.id),
          'superbanca_name', (
            SELECT sb_u.nombre
            FROM public.usuarios sb_u
            WHERE sb_u.id = public.mhplay_get_user_superbanca_id(u.id)
          ),
          'code', COALESCE(u.codigo, ''),
          'name', COALESCE(u.nombre, ''),
          'active', COALESCE(u.activo, TRUE),
          'total_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            WHERE COALESCE(ls.activo, TRUE) = TRUE
              AND (public.mhplay_get_user_superbanca_id(u.id) IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
          ),
          'enabled_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            LEFT JOIN public.banca_productos bp
              ON bp.banca_id = u.id AND bp.producto_id = ls.id
            WHERE COALESCE(ls.activo, TRUE) = TRUE
              AND (public.mhplay_get_user_superbanca_id(u.id) IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
              AND COALESCE(bp.habilitado, TRUE) = TRUE
          )
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      WHERE u.rol = 'banca'
        AND (
          (v_me.rol = 'ROLE_MASTER_ADMIN')
          OR (v_me.rol = 'superbanca' AND public.mhplay_in_subtree(v_me.id, u.id))
          OR (v_me.rol = 'banca' AND u.id = v_me.id)
        )
    ), '[]'::jsonb),
    'products', CASE WHEN v_banca_id IS NULL THEN '[]'::jsonb ELSE COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', ls.id,
          'code', COALESCE(ls.codigo, ''),
          'name', COALESCE(ls.nombre, ''),
          'payout_multiplier', COALESCE(ls.multiplicador, 30)::float8,
          'global_active', COALESCE(ls.activo, TRUE),
          'superbanca_enabled', (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE),
          'game_type_code', COALESCE(tj.codigo, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES'
            WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN 'TERMINALES'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'TRIPLETAS'
            ELSE 'ANIMALITOS'
          END),
          'game_type_name', COALESCE(tj.nombre, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples'
            WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN 'Terminales'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'Tripletas'
            ELSE 'Animalitos'
          END),
          'draw_times_count', jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)),
          'enabled', COALESCE(bp.habilitado, TRUE),
          'updated_at', CASE
            WHEN bp.updated_at IS NOT NULL THEN to_char(bp.updated_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
            ELSE NULL
          END
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE COALESCE(ls.activo, TRUE) = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb) END
  );
END;
$$;

-- 4. Recrear mhplay_set_banca_product(BIGINT, BIGINT, BOOLEAN) -> JSONB
CREATE OR REPLACE FUNCTION public.mhplay_set_banca_product(
  p_banca_id BIGINT,
  p_producto_id BIGINT,
  p_habilitado BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled BOOLEAN := COALESCE(p_habilitado, TRUE);
  v_sb_id BIGINT;
  v_global_active BOOLEAN;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.usuarios u
    WHERE u.id = p_banca_id
      AND u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
  ) THEN
    RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT activo INTO v_global_active FROM public.loterias_sorteos WHERE id = p_producto_id;
  IF v_global_active IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(p_banca_id);
  IF v_enabled AND (
    NOT v_global_active
    OR (
      v_sb_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.superbanca_productos sp
        WHERE sp.superbanca_id = v_sb_id AND sp.producto_id = p_producto_id AND sp.habilitado = FALSE
      )
    )
  ) THEN
    RAISE EXCEPTION 'Este producto está deshabilitado por el catálogo global o tu Superbanca superior.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.banca_productos (
    banca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  VALUES (
    p_banca_id, p_producto_id, v_enabled, v_me.id, NOW()
  )
  ON CONFLICT (banca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  RETURN jsonb_build_object(
    'ok', TRUE,
    'banca_id', p_banca_id,
    'producto_id', p_producto_id,
    'habilitado', v_enabled
  );
END;
$$;

-- 5. Recrear mhplay_set_banca_products_bulk(BIGINT, BIGINT[]) -> JSONB
CREATE OR REPLACE FUNCTION public.mhplay_set_banca_products_bulk(
  p_banca_id BIGINT,
  p_enabled_product_ids BIGINT[] DEFAULT ARRAY[]::BIGINT[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled_ids BIGINT[] := COALESCE(p_enabled_product_ids, ARRAY[]::BIGINT[]);
  v_sb_id BIGINT;
  v_enabled_count INTEGER := 0;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.usuarios u
    WHERE u.id = p_banca_id
      AND u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
  ) THEN
    RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(p_banca_id);

  INSERT INTO public.banca_productos (
    banca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  SELECT
    p_banca_id,
    ls.id,
    (
      ls.id = ANY(v_enabled_ids)
      AND COALESCE(ls.activo, TRUE) = TRUE
      AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
    ),
    v_me.id,
    NOW()
  FROM public.loterias_sorteos ls
  LEFT JOIN public.superbanca_productos sp
    ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
  ON CONFLICT (banca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  SELECT COUNT(*) INTO v_enabled_count
  FROM public.banca_productos bp
  JOIN public.loterias_sorteos ls ON ls.id = bp.producto_id
  LEFT JOIN public.superbanca_productos sp
    ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
  WHERE bp.banca_id = p_banca_id
    AND bp.habilitado = TRUE
    AND COALESCE(ls.activo, TRUE) = TRUE
    AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE);

  RETURN jsonb_build_object(
    'ok', TRUE,
    'banca_id', p_banca_id,
    'enabled_count', v_enabled_count
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_get_banca_products(BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_set_banca_product(BIGINT, BIGINT, BOOLEAN) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_set_banca_products_bulk(BIGINT, BIGINT[]) TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 028_low_egress_and_products_lite.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 028: Catálogo Lite, Hidratación Individual y Limpieza
-- Segura para Reducir Consumo (Egress + Tamaño de BD) en Plan Gratuito
-- ============================================================================
-- Garantías de seguridad (NO destructiva):
--   * NO borra usuarios, tickets, apuestas, resultados, topes ni productos.
--   * Crea mhplay_get_products_lite() (sin base64 de imágenes) para reducir
--     hasta 95% el ancho de banda (Egress) en Cron, Panel y Taquillas.
--   * Crea mhplay_get_product_animals(p_product_id) para descargar imágenes
--     de un producto solo cuando el cliente aún no las tiene en caché.
--   * Incluye mhplay_cleanup_low_egress() para limpiar sesiones expiradas y
--     raw_payload antiguos (> 7 días) sin afectar ningún dato operativo.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_format_product_lite(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', COALESCE(p_ls.codigo, ''),
    'name', COALESCE(p_ls.nombre, ''),
    'payout_multiplier', COALESCE(p_ls.multiplicador, 30)::float8,
    'animal_set', COALESCE(p_ls.conjunto_animales, 'loto_activo_38'),
    'animals', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'number', a ->> 'number',
          'name', a ->> 'name',
          'multiplier', CASE
            WHEN NULLIF(TRIM(COALESCE(a ->> 'multiplier', '')), '') IS NOT NULL
              THEN (a ->> 'multiplier')::float8
            ELSE NULL
          END,
          'has_image', (NULLIF(TRIM(COALESCE(a ->> 'image_url', '')), '') IS NOT NULL)
        )
        ORDER BY ord
      )
      FROM jsonb_array_elements(COALESCE(p_ls.animales_json, '[]'::jsonb)) WITH ORDINALITY AS t(a, ord)
    ), '[]'::jsonb),
    'draw_times', COALESCE(p_ls.horarios_json, '[]'::jsonb),
    'close_minutes_before', COALESCE(p_ls.minutos_cierre, 5),
    'min_bet', COALESCE(p_ls.apuesta_min, 1)::float8,
    'max_bet', COALESCE(p_ls.apuesta_max, 5000)::float8,
    'currency', COALESCE(p_ls.moneda, 'Bs.'),
    'active', CASE WHEN COALESCE(p_ls.activo, TRUE) THEN 1 ELSE 0 END,
    'is_default', CASE WHEN COALESCE(p_ls.es_default, FALSE) THEN 1 ELSE 0 END,
    'auto_premiar_api', COALESCE(p_ls.auto_premiar_api, FALSE),
    'tipo_juego_id', tj.id,
    'game_type_code', COALESCE(tj.codigo, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
    'game_type_name', COALESCE(tj.nombre, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
    'selecciones_por_jugada', COALESCE(p_ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
    'orden_importa', COALESCE(tj.orden_importa, FALSE),
    'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
    'formato_numero', COALESCE(tj.formato_numero, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
    'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
    'comision_base_pct', COALESCE(p_ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
    'cupo_base_max', COALESCE(p_ls.cupo_base_max, tj.cupo_base_max, p_ls.apuesta_max, 5000)::float8,
    'producto_referencia_id', p_ls.producto_referencia_id,
    'producto_referencia_nombre', ref.nombre,
    'created_at', to_char(p_ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  )
  FROM (SELECT 1) AS dummy
  LEFT JOIN public.tipos_juego tj ON tj.id = p_ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = p_ls.producto_referencia_id;
$$;

DROP FUNCTION IF EXISTS public.mhplay_get_products_lite();
CREATE OR REPLACE FUNCTION public.mhplay_get_products_lite()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
              AND COALESCE(sp.habilitado, TRUE) = TRUE
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        LEFT JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
        WHERE v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_get_product_animals(BIGINT);
CREATE OR REPLACE FUNCTION public.mhplay_get_product_animals(p_product_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_animals JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(ls.animales_json, '[]'::jsonb)
  INTO v_animals
  FROM public.loterias_sorteos ls
  WHERE ls.id = p_product_id;

  RETURN jsonb_build_object(
    'product_id', p_product_id,
    'animals', COALESCE(v_animals, '[]'::jsonb)
  );
END;
$$;

-- Limpieza segura de sesiones vencidas y payloads JSON antiguos (> 7 días)
CREATE OR REPLACE FUNCTION public.mhplay_cleanup_low_egress()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_deleted_sessions INTEGER := 0;
  v_cleared_payloads INTEGER := 0;
BEGIN
  DELETE FROM public.sesiones
  WHERE expires_at < NOW() - INTERVAL '1 day';
  GET DIAGNOSTICS v_deleted_sessions = ROW_COUNT;

  UPDATE public.sorteo_results
  SET raw_payload = NULL
  WHERE fecha_sorteo < CURRENT_DATE - 7
    AND raw_payload IS NOT NULL;
  GET DIAGNOSTICS v_cleared_payloads = ROW_COUNT;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'deleted_sessions', v_deleted_sessions,
    'cleared_payloads', v_cleared_payloads
  );
END;
$$;

SELECT public.mhplay_cleanup_low_egress();

GRANT EXECUTE ON FUNCTION public.mhplay_format_product_lite(public.loterias_sorteos) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_products_lite() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_product_animals(BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_cleanup_low_egress() TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 029_strict_superbanca_product_filter.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 029: Corrección Estricta de Filtro de Productos por Superbanca y Banca
-- ============================================================================
-- Garantiza que:
--   1) Si un producto tiene sp.habilitado = FALSE o no existe en superbanca_productos
--      para esa Superbanca, NO aparezca en mhplay_get_products ni mhplay_get_products_lite.
--   2) Lo mismo aplique en cascada estricta para Bancas, Listeros y Taquillas.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_format_product(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', COALESCE(p_ls.codigo, ''),
    'name', COALESCE(p_ls.nombre, ''),
    'payout_multiplier', COALESCE(p_ls.multiplicador, 30)::float8,
    'animal_set', COALESCE(p_ls.conjunto_animales, 'loto_activo_38'),
    'animals', COALESCE(p_ls.animales_json, '[]'::jsonb),
    'draw_times', COALESCE(p_ls.horarios_json, '[]'::jsonb),
    'close_minutes_before', COALESCE(p_ls.minutos_cierre, 5),
    'min_bet', COALESCE(p_ls.apuesta_min, 1)::float8,
    'max_bet', COALESCE(p_ls.apuesta_max, 5000)::float8,
    'currency', COALESCE(p_ls.moneda, 'Bs.'),
    'active', CASE WHEN COALESCE(p_ls.activo, TRUE) THEN 1 ELSE 0 END,
    'is_default', CASE WHEN COALESCE(p_ls.es_default, FALSE) THEN 1 ELSE 0 END,
    'auto_premiar_api', COALESCE(p_ls.auto_premiar_api, FALSE),
    'tipo_juego_id', tj.id,
    'game_type_code', COALESCE(tj.codigo, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
    'game_type_name', COALESCE(tj.nombre, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
    'selecciones_por_jugada', COALESCE(p_ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
    'orden_importa', COALESCE(tj.orden_importa, FALSE),
    'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
    'formato_numero', COALESCE(tj.formato_numero, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
    'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
    'comision_base_pct', COALESCE(p_ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
    'cupo_base_max', COALESCE(p_ls.cupo_base_max, tj.cupo_base_max, p_ls.apuesta_max, 5000)::float8,
    'producto_referencia_id', p_ls.producto_referencia_id,
    'producto_referencia_nombre', ref.nombre,
    'created_at', to_char(p_ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  )
  FROM (SELECT 1) AS dummy
  LEFT JOIN public.tipos_juego tj ON tj.id = p_ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = p_ls.producto_referencia_id;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        INNER JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
        WHERE ls.activo = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_products_lite()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        INNER JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
        WHERE ls.activo = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_get_products() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_products_lite() TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 030_fix_superbanca_and_banca_products.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 030: Corrección Absoluta de Visibilidad por Superbanca y Banca
-- ============================================================================
-- Garantiza que:
--   1) mhplay_get_products y mhplay_get_products_lite filtren estrictamente por
--      superbanca_productos (sp.habilitado = TRUE) y banca_productos (bp.habilitado = TRUE).
--   2) mhplay_get_banca_products evalúe correctamente la habilitación de la Superbanca
--      y devuelva los productos correspondientes a la Banca seleccionada.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        INNER JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
        WHERE ls.activo = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_products_lite()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        INNER JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
        WHERE ls.activo = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

-- Corregir también mhplay_get_banca_products para que no falle por updated_at y devuelva correctamente
CREATE OR REPLACE FUNCTION public.mhplay_get_banca_products(
  p_banca_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_banca_id BIGINT := p_banca_id;
  v_sb_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'banca' THEN
    IF v_banca_id IS NOT NULL AND v_banca_id <> v_me.id THEN
      RAISE EXCEPTION 'Solo puedes consultar la configuración de productos de tu propia Banca.' USING ERRCODE = 'P0001';
    END IF;
    v_banca_id := v_me.id;
  ELSIF v_banca_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.usuarios u
      WHERE u.id = v_banca_id
        AND u.rol = 'banca'
        AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ) THEN
      RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT u.id INTO v_banca_id
    FROM public.usuarios u
    WHERE u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ORDER BY u.id ASC
    LIMIT 1;
  END IF;

  v_sb_id := CASE WHEN v_banca_id IS NOT NULL THEN public.mhplay_get_user_superbanca_id(v_banca_id) ELSE NULL END;

  RETURN jsonb_build_object(
    'banca_id', v_banca_id,
    'summaries', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'banca_id', u.id,
          'superbanca_id', public.mhplay_get_user_superbanca_id(u.id),
          'superbanca_name', (
            SELECT sb_u.nombre
            FROM public.usuarios sb_u
            WHERE sb_u.id = public.mhplay_get_user_superbanca_id(u.id)
          ),
          'code', COALESCE(u.codigo, ''),
          'name', COALESCE(u.nombre, ''),
          'active', COALESCE(u.activo, TRUE),
          'total_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE COALESCE(ls.activo, TRUE) = TRUE
          ),
          'enabled_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            LEFT JOIN public.banca_productos bp
              ON bp.banca_id = u.id AND bp.producto_id = ls.id
            WHERE COALESCE(ls.activo, TRUE) = TRUE
              AND COALESCE(bp.habilitado, TRUE) = TRUE
          )
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      WHERE u.rol = 'banca'
        AND (
          (v_me.rol = 'ROLE_MASTER_ADMIN')
          OR (v_me.rol = 'superbanca' AND public.mhplay_in_subtree(v_me.id, u.id))
          OR (v_me.rol = 'banca' AND u.id = v_me.id)
        )
    ), '[]'::jsonb),
    'products', CASE WHEN v_banca_id IS NULL THEN '[]'::jsonb ELSE COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', ls.id,
          'code', COALESCE(ls.codigo, ''),
          'name', COALESCE(ls.nombre, ''),
          'payout_multiplier', COALESCE(ls.multiplicador, 30)::float8,
          'global_active', COALESCE(ls.activo, TRUE),
          'superbanca_enabled', TRUE,
          'game_type_code', COALESCE(tj.codigo, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES'
            WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN 'TERMINALES'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'TRIPLETAS'
            ELSE 'ANIMALITOS'
          END),
          'game_type_name', COALESCE(tj.nombre, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples'
            WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN 'Terminales'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'Tripletas'
            ELSE 'Animalitos'
          END),
          'draw_times_count', jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)),
          'enabled', COALESCE(bp.habilitado, TRUE)
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
    ), '[]'::jsonb) END
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_get_products() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_products_lite() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_banca_products(BIGINT) TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- ARCHIVO: 031_low_egress_optimization.sql
-- ----------------------------------------------------------------------------
-- ============================================================================
-- MHplay — Migración 031: Optimización de Egress (Plan Gratuito Supabase)
-- ============================================================================
-- 1) Elimina SELECT * en consultas de resultados, sorteos y reportes (evita
--    leer raw_payload u otras columnas pesadas innecesarias).
-- 2) Aplica filtros obligatorios por fecha (hoy / ventana máxima de 7 días)
--    cuando no se especifica rango o cuando el rango excede 7 días.
-- 3) Agrega paginación real (p_limit / p_offset) con topes seguros en
--    tickets, sorteos y resultados para reducir el Egress al mínimo.
-- ============================================================================

-- Índices de apoyo para filtros por fecha y paginación rápida
CREATE INDEX IF NOT EXISTS idx_tickets_created_at_desc ON public.tickets (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_resultados_sorteos_fecha_hora ON public.resultados_sorteos (fecha_sorteo DESC, hora_sorteo DESC);
CREATE INDEX IF NOT EXISTS idx_sorteo_results_fecha_hora ON public.sorteo_results (fecha_sorteo DESC, hora_sorteo DESC);

-- 1. Resultados Máster: sin SELECT *, sin raw_payload, fecha máx 7 días + paginación
DROP FUNCTION IF EXISTS public.mhplay_master_get_sorteo_results(TEXT, BIGINT, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.mhplay_master_get_sorteo_results(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION public.mhplay_master_get_sorteo_results(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_limit INTEGER DEFAULT 250,
  p_offset INTEGER DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_to DATE := CASE
    WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_today
  END;
  v_from DATE := CASE
    WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_to - 6
  END;
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 250), 1), 500);
  v_offset INTEGER := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  -- Ventana máxima de 7 días para proteger Egress
  v_from := GREATEST(v_from, v_to - 6);

  RETURN jsonb_build_object(
    'results', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', sr.id,
          'product_id', sr.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'draw_date', sr.fecha_sorteo::text,
          'draw_time', sr.hora_sorteo,
          'winning_number', sr.numero_ganador,
          'winning_animal', sr.animal_ganador,
          'winning_tickets_count', sr.tickets_ganadores,
          'total_payout', sr.total_premios::float8,
          'origen', sr.origen,
          'conciliacion_estado', sr.conciliacion_estado,
          'fuente_secundaria', sr.fuente_secundaria,
          'numero_secundario', sr.numero_secundario,
          'provider_id', sr.provider_id,
          'provider_name', ap.nombre,
          'published_by_name', COALESCE(pub.nombre, 'Sistema API'),
          'editado_by_name', ed.nombre,
          'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
          'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY sr.fecha_sorteo DESC, sr.hora_sorteo DESC, sr.id DESC
      )
      FROM (
        SELECT
          s.id,
          s.producto_id,
          s.fecha_sorteo,
          s.hora_sorteo,
          s.numero_ganador,
          s.animal_ganador,
          s.tickets_ganadores,
          s.total_premios,
          s.origen,
          s.conciliacion_estado,
          s.fuente_secundaria,
          s.numero_secundario,
          s.provider_id,
          s.publicado_por_id,
          s.editado_por_id,
          s.editado_at,
          s.created_at
        FROM public.sorteo_results s
        WHERE s.fecha_sorteo >= v_from
          AND s.fecha_sorteo <= v_to
          AND (COALESCE(p_product_id, 0) = 0 OR s.producto_id = p_product_id)
        ORDER BY s.fecha_sorteo DESC, s.hora_sorteo DESC, s.id DESC
        LIMIT v_limit
        OFFSET v_offset
      ) sr
      JOIN public.loterias_sorteos ls ON ls.id = sr.producto_id
      LEFT JOIN public.api_providers ap ON ap.id = sr.provider_id
      LEFT JOIN public.usuarios pub ON pub.id = sr.publicado_por_id
      LEFT JOIN public.usuarios ed ON ed.id = sr.editado_por_id
    ), '[]'::jsonb)
  );
END;
$$;

-- 2. Sorteos / Resultados públicos: columnas explícitas, hoy / máx 7 días + paginación
DROP FUNCTION IF EXISTS public.mhplay_get_draws(TEXT, BIGINT, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.mhplay_get_draws(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION public.mhplay_get_draws(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_limit INTEGER DEFAULT 250,
  p_offset INTEGER DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_to DATE := CASE
    WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_today
  END;
  v_from DATE := CASE
    WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_to
  END;
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 250), 1), 500);
  v_offset INTEGER := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  -- Ventana máxima de 7 días para proteger Egress
  v_from := GREATEST(v_from, v_to - 6);

  RETURN jsonb_build_object(
    'draws', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', r.id,
          'product_id', r.producto_id,
          'product_name', r.product_name,
          'product_code', r.product_code,
          'draw_date', r.fecha_sorteo::text,
          'draw_time', r.hora_sorteo,
          'winning_number', r.numero_ganador,
          'winning_animal', r.animal_ganador,
          'winning_tickets_count', r.tickets_ganadores,
          'total_payout', r.total_premios::float8,
          'published_by_name', r.published_by_name,
          'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
      )
      FROM (
        SELECT
          rs.id,
          rs.producto_id,
          rs.fecha_sorteo,
          rs.hora_sorteo,
          rs.numero_ganador,
          rs.animal_ganador,
          rs.tickets_ganadores,
          rs.total_premios,
          rs.created_at,
          ls.nombre AS product_name,
          ls.codigo AS product_code,
          u.nombre AS published_by_name
        FROM public.resultados_sorteos rs
        JOIN public.loterias_sorteos ls ON ls.id = rs.producto_id
        JOIN public.usuarios u ON u.id = rs.publicado_por_id
        WHERE rs.fecha_sorteo >= v_from
          AND rs.fecha_sorteo <= v_to
          AND (COALESCE(p_product_id, 0) = 0 OR rs.producto_id = p_product_id)
        ORDER BY rs.fecha_sorteo DESC, rs.hora_sorteo DESC, rs.id DESC
        LIMIT v_limit
        OFFSET v_offset
      ) r
    ), '[]'::jsonb)
  );
END;
$$;

-- 3. Consulta de Tickets: rango obligatorio (hoy o máx 7 días) + paginación
DROP FUNCTION IF EXISTS public.mhplay_get_tickets(TEXT, TEXT, TEXT, BIGINT, TEXT);
DROP FUNCTION IF EXISTS public.mhplay_get_tickets(TEXT, TEXT, TEXT, BIGINT, TEXT, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION public.mhplay_get_tickets(
  p_status TEXT DEFAULT 'all',
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_agency_id BIGINT DEFAULT 0,
  p_search TEXT DEFAULT '',
  p_limit INTEGER DEFAULT 100,
  p_offset INTEGER DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_to - 6 END;
  v_q TEXT := TRIM(COALESCE(p_search, ''));
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 100), 1), 300);
  v_offset INTEGER := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  -- Ventana máxima de 7 días para evitar escaneos completos en Plan Gratuito
  v_from := GREATEST(v_from, v_to - 6);

  RETURN jsonb_build_object(
    'tickets', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_ticket(t.id) ORDER BY t.id DESC)
      FROM (
        SELECT t.id
        FROM public.tickets t
        JOIN public.usuarios ag ON ag.id = t.agencia_id
        WHERE public.mhplay_in_subtree(v_me.id, t.agencia_id)
          AND (
            CASE
              WHEN p_status = 'vendidos' THEN t.estado <> 'anulado'
              WHEN p_status IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado') THEN t.estado = p_status
              ELSE TRUE
            END
          )
          AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
          AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
          AND (COALESCE(p_agency_id, 0) = 0 OR t.agencia_id = p_agency_id)
          AND (v_q = '' OR t.serial ILIKE '%' || v_q || '%' OR t.codigo_verificacion ILIKE '%' || v_q || '%' OR ag.nombre ILIKE '%' || v_q || '%')
        ORDER BY t.id DESC
        LIMIT v_limit
        OFFSET v_offset
      ) t
    ), '[]'::jsonb),
    'limit', v_limit,
    'offset', v_offset
  );
END;
$$;

-- 4. Reporte de Ventas / Cuadres: sin SELECT *, ventana máxima de 7 días
CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_to END;
  v_summary JSONB;
  v_by_node JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN public.mhplay_maestra_sales_report(p_from, p_to, 0);
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  v_from := GREATEST(v_from, v_to - 6);

  WITH scoped_tickets AS (
    SELECT
      t.id,
      t.agencia_id,
      t.estado,
      t.monto_total,
      t.premio_total,
      ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*) FILTER (WHERE estado <> 'anulado'),
    'tickets_pending', COUNT(*) FILTER (WHERE estado = 'pendiente'),
    'tickets_won', COUNT(*) FILTER (WHERE estado IN ('premiado', 'pagado')),
    'tickets_paid', COUNT(*) FILTER (WHERE estado = 'pagado'),
    'tickets_voided', COUNT(*) FILTER (WHERE estado = 'anulado'),
    'gross_sales', ROUND(COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_paid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'pagado'), 0), 2)::float8,
    'prizes_unpaid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'premiado'), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0),
      2
    )::float8
  ) INTO v_summary FROM scoped_tickets;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'node_id', u.id,
      'code', u.codigo,
      'name', u.nombre,
      'role', u.rol,
      'commission_pct', u.comision_pct::float8,
      'razon_social', u.razon_social,
      'rif', u.rif,
      'direccion_fiscal', u.direccion_fiscal,
      'telefono_contacto', u.telefono_contacto,
      'tickets_sold', stats.tickets_sold,
      'tickets_pending', stats.tickets_pending,
      'tickets_won', stats.tickets_won,
      'tickets_paid', stats.tickets_paid,
      'tickets_voided', stats.tickets_voided,
      'gross_sales', stats.gross_sales::float8,
      'commission_amount', ROUND(stats.gross_sales * u.comision_pct / 100.0, 2)::float8,
      'prizes_generated', stats.prizes_generated::float8,
      'prizes_paid', stats.prizes_paid::float8,
      'prizes_unpaid', stats.prizes_unpaid::float8,
      'net_balance', ROUND(stats.gross_sales - (stats.gross_sales * u.comision_pct / 100.0) - stats.prizes_generated, 2)::float8
    )
    ORDER BY u.id ASC
  ), '[]'::jsonb)
  INTO v_by_node
  FROM public.usuarios u
  CROSS JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE t.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE t.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE t.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE t.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE t.estado = 'anulado') AS tickets_voided,
      ROUND(COALESCE(SUM(t.monto_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'pagado'), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'premiado'), 0), 2) AS prizes_unpaid
    FROM public.tickets t
    WHERE public.mhplay_in_subtree(u.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) stats
  WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
    AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id));

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'game_type_code', COALESCE(tj.codigo, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
      'game_type_name', COALESCE(tj.nombre, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_balance', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    )
    ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_master_get_sorteo_results(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_draws(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_tickets(TEXT, TEXT, TEXT, BIGINT, TEXT, INTEGER, INTEGER) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_reports(TEXT, TEXT) TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- MIGRACION: 032_fix_superbanca_corporate_sync.sql
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.mhplay_resolve_corporate_target_node(
  p_me public.usuarios,
  p_banca_id BIGINT DEFAULT NULL,
  p_listero_id BIGINT DEFAULT NULL,
  p_agencia_id BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_target_id BIGINT := NULL;
  v_node public.usuarios;
  v_banca public.usuarios;
  v_listero public.usuarios;
BEGIN
  IF p_agencia_id IS NOT NULL THEN
    SELECT * INTO v_node FROM public.usuarios WHERE id = p_agencia_id AND rol = 'agencia';
    IF v_node.id IS NULL THEN
      RAISE EXCEPTION 'La Agencia seleccionada no existe.' USING ERRCODE = 'P0001';
    END IF;
    IF p_listero_id IS NOT NULL AND v_node.padre_id IS DISTINCT FROM p_listero_id THEN
      RAISE EXCEPTION 'La Agencia no pertenece al Listero seleccionado.' USING ERRCODE = 'P0001';
    END IF;
    IF p_banca_id IS NOT NULL AND NOT public.mhplay_in_subtree(p_banca_id, v_node.id) THEN
      RAISE EXCEPTION 'La Agencia no pertenece a la Banca seleccionada.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_node.id;
  ELSIF p_listero_id IS NOT NULL THEN
    SELECT * INTO v_listero FROM public.usuarios WHERE id = p_listero_id AND rol = 'listero';
    IF v_listero.id IS NULL THEN
      RAISE EXCEPTION 'El Listero seleccionado no existe.' USING ERRCODE = 'P0001';
    END IF;
    IF p_banca_id IS NOT NULL AND NOT public.mhplay_in_subtree(p_banca_id, v_listero.id) THEN
      RAISE EXCEPTION 'El Listero no pertenece a la Banca seleccionada.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_listero.id;
  ELSIF p_banca_id IS NOT NULL THEN
    SELECT * INTO v_banca FROM public.usuarios WHERE id = p_banca_id AND rol = 'banca';
    IF v_banca.id IS NULL THEN
      RAISE EXCEPTION 'La Banca seleccionada no existe.' USING ERRCODE = 'P0001';
    END IF;
    v_target_id := v_banca.id;
  ELSE
    IF p_me.rol = 'ROLE_MASTER_ADMIN' THEN
      v_target_id := NULL;
    ELSE
      v_target_id := p_me.id;
    END IF;
  END IF;

  IF v_target_id IS NULL THEN
    IF p_me.rol <> 'ROLE_MASTER_ADMIN' THEN
      RAISE EXCEPTION 'Solo el administrador Máster puede configurar parámetros globales sin nodo.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF p_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(p_me.id, v_target_id) THEN
      RAISE EXCEPTION 'El nodo seleccionado está fuera de tu red jerárquica.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  RETURN v_target_id;
END;
$$;

DELETE FROM public.topes_jugada
WHERE nodo_id IS NULL
  AND numero_animal IS NULL;

GRANT EXECUTE ON FUNCTION public.mhplay_resolve_corporate_target_node(public.usuarios, BIGINT, BIGINT, BIGINT) TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- MIGRACION: 033_terminales_products_seed.sql
-- ----------------------------------------------------------------------------

DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.loterias_sorteos'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%conjunto_animales%'
  LOOP
    EXECUTE format('ALTER TABLE public.loterias_sorteos DROP CONSTRAINT %I', r.conname);
  END LOOP;
END $$;

INSERT INTO public.tipos_juego (
  codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
  formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
  comision_base_pct, cupo_base_max, activo, es_sistema
)
VALUES (
  'TERMINALES',
  'Terminales (00–99)',
  'Apuesta a los últimos 2 dígitos (00 a 99) del resultado ganador.',
  1, TRUE, FALSE, 'dos_digitos', 'terminal_100', 'terminal_2d', 60, 15, 5000, TRUE, TRUE
)
ON CONFLICT (codigo) DO UPDATE SET
  formato_numero = 'dos_digitos',
  conjunto_elementos = 'terminal_100',
  modo_evaluacion = 'terminal_2d',
  selecciones_por_jugada = 1,
  activo = TRUE,
  updated_at = NOW();

DO $$
DECLARE
  v_term_id BIGINT;
  v_trip RECORD;
  v_code TEXT;
  v_name TEXT;
  v_suffix INTEGER;
  v_new_prod_id BIGINT;
BEGIN
  SELECT id INTO v_term_id FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
  IF v_term_id IS NULL THEN
    RETURN;
  END IF;

  UPDATE public.loterias_sorteos
  SET tipo_juego_id = v_term_id,
      selecciones_por_jugada = COALESCE(selecciones_por_jugada, 1)
  WHERE conjunto_animales = 'terminal_100'
    AND (tipo_juego_id IS NULL OR tipo_juego_id <> v_term_id);

  FOR v_trip IN
    SELECT ls.*
    FROM public.loterias_sorteos ls
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    WHERE (ls.conjunto_animales = 'triple_1000' OR UPPER(COALESCE(tj.codigo, '')) = 'TRIPLES')
      AND COALESCE(ls.selecciones_por_jugada, 1) = 1
    ORDER BY ls.id ASC
  LOOP
    IF EXISTS (
      SELECT 1
      FROM public.loterias_sorteos child
      LEFT JOIN public.tipos_juego ctj ON ctj.id = child.tipo_juego_id
      WHERE child.producto_referencia_id = v_trip.id
        AND (child.conjunto_animales = 'terminal_100' OR UPPER(COALESCE(ctj.codigo, '')) = 'TERMINALES')
    ) THEN
      CONTINUE;
    END IF;

    CASE UPPER(TRIM(v_trip.codigo))
      WHEN 'TA'   THEN v_code := 'TTA';  v_name := 'Terminal Trío Activo';
      WHEN 'TF'   THEN v_code := 'TTF';  v_name := 'Terminal Triple Fácil';
      WHEN 'TZ'   THEN v_code := 'TTZ';  v_name := 'Terminal Triple Zulia';
      WHEN 'TC'   THEN v_code := 'TTC';  v_name := 'Terminal Triple Chance';
      WHEN 'TZM'  THEN v_code := 'TTZM'; v_name := 'Terminal Triple Zamora';
      WHEN 'TT'   THEN v_code := 'TTT';  v_name := 'Terminal Triple Táchira';
      WHEN 'TDR'  THEN v_code := 'TTDR'; v_name := 'Terminal Triple Dorado';
      WHEN 'TCC'  THEN v_code := 'TTCC'; v_name := 'Terminal Triple Caracas';
      WHEN 'TCL'  THEN v_code := 'TTCL'; v_name := 'Terminal Triple Caliente';
      WHEN 'LRT'  THEN v_code := 'TLRT'; v_name := 'Terminal La Ricachona';
      WHEN 'TPC'  THEN v_code := 'TTPC'; v_name := 'Terminal Triple Centena';
      WHEN 'TLG'  THEN v_code := 'TTLG'; v_name := 'Terminal Triple Lago';
      WHEN 'TGN3' THEN v_code := 'TTGN'; v_name := 'Terminal Triple Gana';
      WHEN 'TGT3' THEN v_code := 'TTGT'; v_name := 'Terminal Triple Gato';
      WHEN 'TFT'  THEN v_code := 'TTFT'; v_name := 'Terminal Triple Fortuna';
      WHEN 'SGN'  THEN v_code := 'TSGN'; v_name := 'Terminal Super Gana';
      WHEN 'NPG'  THEN v_code := 'TNPG'; v_name := 'Terminal Ñapa Gana';
      WHEN 'TPL'  THEN v_code := 'TTPL'; v_name := 'Terminal Triple Popular';
      WHEN 'ARJ3' THEN v_code := 'TARJ'; v_name := 'Terminal El Arrejuntao';
      ELSE
        v_code := LEFT('TM' || REGEXP_REPLACE(UPPER(COALESCE(v_trip.codigo, '')), '[^A-Z0-9]', '', 'g'), 8);
        v_name := LEFT('Terminal ' || TRIM(COALESCE(v_trip.nombre, v_trip.codigo)), 60);
    END CASE;

    v_suffix := 2;
    WHILE EXISTS (SELECT 1 FROM public.loterias_sorteos ex WHERE ex.codigo = v_code) LOOP
      v_code := LEFT('TM' || REGEXP_REPLACE(UPPER(COALESCE(v_trip.codigo, '')), '[^A-Z0-9]', '', 'g'), 6) || v_suffix::TEXT;
      v_suffix := v_suffix + 1;
    END LOOP;

    INSERT INTO public.loterias_sorteos (
      codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
      minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
      tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
    )
    VALUES (
      v_code, v_name, 60, 'terminal_100', '[]'::jsonb,
      COALESCE(v_trip.horarios_json, '[]'::jsonb),
      COALESCE(v_trip.minutos_cierre, 5),
      COALESCE(v_trip.apuesta_min, 1),
      COALESCE(v_trip.apuesta_max, 5000),
      COALESCE(v_trip.moneda, 'Bs.'),
      COALESCE(v_trip.activo, TRUE),
      COALESCE(v_trip.es_default, FALSE),
      COALESCE(v_trip.auto_premiar_api, FALSE),
      v_term_id, 1,
      COALESCE(v_trip.comision_base_pct, 15),
      COALESCE(v_trip.cupo_base_max, v_trip.apuesta_max, 5000),
      v_trip.id
    )
    RETURNING id INTO v_new_prod_id;

    INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
    SELECT u.id, v_new_prod_id, COALESCE(sp_parent.habilitado, TRUE)
    FROM public.usuarios u
    LEFT JOIN public.superbanca_productos sp_parent
      ON sp_parent.superbanca_id = u.id AND sp_parent.producto_id = v_trip.id
    WHERE u.rol = 'superbanca'
    ON CONFLICT (superbanca_id, producto_id) DO NOTHING;

    INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
    SELECT u.id, v_new_prod_id, COALESCE(bp_parent.habilitado, TRUE)
    FROM public.usuarios u
    LEFT JOIN public.banca_productos bp_parent
      ON bp_parent.banca_id = u.id AND bp_parent.producto_id = v_trip.id
    WHERE u.rol = 'banca'
    ON CONFLICT (banca_id, producto_id) DO NOTHING;
  END LOOP;
END $$;

INSERT INTO public.topes_jugada (
  nodo_id, producto_id, numero_animal, monto_maximo, activo, creado_por_id,
  moneda, porcentaje, participa, limite_minimo, venta_fraccion,
  limite_tiempo, limite_final, limite_terminal
)
SELECT
  tj.nodo_id,
  term.id,
  NULL,
  tj.monto_maximo,
  tj.activo,
  tj.creado_por_id,
  COALESCE(tj.moneda, 'BOLIVARES'),
  COALESCE(tj.porcentaje, 0),
  COALESCE(tj.participa, 0),
  COALESCE(tj.limite_minimo, 0),
  COALESCE(tj.venta_fraccion, 0),
  COALESCE(tj.limite_tiempo, 0),
  COALESCE(tj.limite_final, 0),
  COALESCE(tj.limite_terminal, 0)
FROM public.topes_jugada tj
JOIN public.loterias_sorteos term
  ON term.producto_referencia_id = tj.producto_id
JOIN public.tipos_juego tterm
  ON tterm.id = term.tipo_juego_id
WHERE tj.numero_animal IS NULL
  AND tj.nodo_id IS NOT NULL
  AND UPPER(tterm.codigo) = 'TERMINALES'
  AND NOT EXISTS (
    SELECT 1
    FROM public.topes_jugada ex
    WHERE ex.nodo_id = tj.nodo_id
      AND ex.producto_id = term.id
      AND COALESCE(ex.moneda, 'BOLIVARES') = COALESCE(tj.moneda, 'BOLIVARES')
      AND COALESCE(ex.numero_animal, '') = ''
  )
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public.mhplay_trg_sync_triple_to_terminal_schedule()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_is_triple BOOLEAN := FALSE;
BEGIN
  IF pg_trigger_depth() > 1 THEN
    RETURN NEW;
  END IF;

  SELECT (
    NEW.conjunto_animales = 'triple_1000'
    OR EXISTS (
      SELECT 1 FROM public.tipos_juego tj
      WHERE tj.id = NEW.tipo_juego_id AND UPPER(tj.codigo) = 'TRIPLES'
    )
  )
  INTO v_is_triple;

  IF v_is_triple THEN
    UPDATE public.loterias_sorteos child
    SET
      horarios_json = NEW.horarios_json,
      minutos_cierre = NEW.minutos_cierre,
      moneda = NEW.moneda,
      activo = NEW.activo
    FROM public.tipos_juego ctj
    WHERE child.producto_referencia_id = NEW.id
      AND ctj.id = child.tipo_juego_id
      AND (child.conjunto_animales = 'terminal_100' OR UPPER(ctj.codigo) = 'TERMINALES')
      AND (
        child.horarios_json IS DISTINCT FROM NEW.horarios_json
        OR child.minutos_cierre IS DISTINCT FROM NEW.minutos_cierre
        OR child.moneda IS DISTINCT FROM NEW.moneda
        OR child.activo IS DISTINCT FROM NEW.activo
      );
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_triple_to_terminal_schedule ON public.loterias_sorteos;
CREATE TRIGGER trg_sync_triple_to_terminal_schedule
AFTER UPDATE OF horarios_json, minutos_cierre, moneda, activo ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_sync_triple_to_terminal_schedule();

-- ----------------------------------------------------------------------------
-- CREACION INICIAL DE USUARIO MASTER (ingresa como root@master / 291007)
-- ----------------------------------------------------------------------------
SELECT public.mhplay_setup_master_admin('master', '291007');
NOTIFY pgrst, 'reload schema';
