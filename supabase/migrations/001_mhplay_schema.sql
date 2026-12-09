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
