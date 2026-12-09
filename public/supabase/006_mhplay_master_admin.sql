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
