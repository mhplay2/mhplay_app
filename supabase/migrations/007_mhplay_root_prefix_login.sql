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
