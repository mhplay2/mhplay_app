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
