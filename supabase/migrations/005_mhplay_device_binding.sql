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
