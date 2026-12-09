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
