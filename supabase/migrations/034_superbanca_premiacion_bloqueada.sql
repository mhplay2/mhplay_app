-- ============================================================================
-- MHplay — Migración 034: Bloqueo de Premiación por Superbanca (Control Root)
-- ============================================================================
-- Agrega la columna `premiacion_bloqueada` en `public.superbancas` (default FALSE).
-- Cuando una Superbanca tiene `premiacion_bloqueada = TRUE`:
--   1. Los usuarios de Banca de esa Superbanca (superbanca, banca, listero)
--      reciben `mod_premiacion = false` y `act_publicar_resultados = false`
--      desde `mhplay_get_my_permissions()`.
--   2. `mhplay_format_node()` expone `premiacion_bloqueada` para ocultar el menú
--      lateral y bloquear `/#/premiacion` sin parpadeo desde el inicio de sesión.
--   3. `mhplay_publish_draw()` rechaza la llamada del lado del servidor (P0001).
--   4. Reportes, Resultados (`mhplay_get_draws`), Red Jerárquica y el resto de
--      Superbancas permanecen intactos.
-- ============================================================================

-- 1. Columna en public.superbancas
ALTER TABLE public.superbancas
  ADD COLUMN IF NOT EXISTS premiacion_bloqueada BOOLEAN NOT NULL DEFAULT FALSE;

-- 2. Helper que resuelve si la Superbanca de un usuario tiene premiación bloqueada
CREATE OR REPLACE FUNCTION public.mhplay_user_superbanca_premiacion_bloqueada(
  p_user_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_user public.usuarios;
  v_sb_user_id BIGINT;
  v_blocked BOOLEAN := FALSE;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN FALSE;
  END IF;

  SELECT * INTO v_user FROM public.usuarios WHERE id = p_user_id;
  IF v_user.id IS NULL THEN
    RETURN FALSE;
  END IF;

  IF v_user.rol IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RETURN FALSE;
  END IF;

  IF v_user.rol = 'superbanca' THEN
    v_sb_user_id := v_user.id;
  ELSE
    WITH RECURSIVE anc AS (
      SELECT id, rol, padre_id, ARRAY[id] AS visited
      FROM public.usuarios
      WHERE id = v_user.id
      UNION ALL
      SELECT u.id, u.rol, u.padre_id, a.visited || u.id
      FROM public.usuarios u
      INNER JOIN anc a ON u.id = a.padre_id
      WHERE NOT (u.id = ANY(a.visited))
    )
    SELECT id INTO v_sb_user_id
    FROM anc
    WHERE rol = 'superbanca'
    LIMIT 1;
  END IF;

  IF v_sb_user_id IS NULL THEN
    RETURN FALSE;
  END IF;

  SELECT COALESCE(sb.premiacion_bloqueada, FALSE)
  INTO v_blocked
  FROM public.superbancas sb
  WHERE sb.usuario_id = v_sb_user_id
  LIMIT 1;

  RETURN COALESCE(v_blocked, FALSE);
END;
$$;

-- 3. Actualizar mhplay_format_node para exponer premiacion_bloqueada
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
    'premiacion_bloqueada', CASE
      WHEN p_u.rol IN ('superbanca', 'banca', 'listero')
        THEN public.mhplay_user_superbanca_premiacion_bloqueada(p_u.id)
      ELSE FALSE
    END,
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

-- 4. Actualizar mhplay_get_my_permissions para reflejar el bloqueo por Superbanca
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
  v_prem_blocked BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol IN ('superbanca', 'banca', 'listero') THEN
    v_prem_blocked := public.mhplay_user_superbanca_premiacion_bloqueada(v_me.id);
  END IF;

  FOREACH v_k IN ARRAY v_keys LOOP
    IF v_prem_blocked AND v_k IN ('mod_premiacion', 'act_publicar_resultados') THEN
      v_map := v_map || jsonb_build_object(v_k, FALSE);
    ELSE
      v_map := v_map || jsonb_build_object(v_k, public.mhplay_user_has_permission(v_me.id, v_k));
    END IF;
  END LOOP;

  RETURN jsonb_build_object('role', v_me.rol, 'permissions', v_map);
END;
$$;

-- 5. Bloquear la API mhplay_publish_draw para usuarios de una Superbanca bloqueada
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
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND public.mhplay_user_superbanca_premiacion_bloqueada(v_me.id) THEN
    RAISE EXCEPTION 'El módulo de Premiación está bloqueado para esta Superbanca por el administrador Máster.' USING ERRCODE = 'P0001';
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

-- 6. Exponer premiacion_bloqueada en mhplay_master_get_superbancas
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
          'premiacion_bloqueada', COALESCE(sb.premiacion_bloqueada, FALSE),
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

-- 7. RPC dedicada para Root: bloquear / desbloquear Premiación de una Superbanca
CREATE OR REPLACE FUNCTION public.mhplay_master_set_superbanca_premiacion_bloqueada(
  p_usuario_id BIGINT,
  p_bloqueada BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_sb public.superbancas;
  v_blocked BOOLEAN := COALESCE(p_bloqueada, FALSE);
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target
  FROM public.usuarios
  WHERE id = p_usuario_id AND rol = 'superbanca';

  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    razon_social, rif, direccion_fiscal, telefono_contacto,
    premiacion_bloqueada
  )
  VALUES (
    v_target.id, v_target.codigo, v_target.nombre, COALESCE(v_target.tope_jugada, 50000),
    'Bs.', COALESCE(v_target.activo, TRUE), v_me.id,
    COALESCE(v_target.comision_animalitos, 18), COALESCE(v_target.cupo_animalitos, 500000),
    COALESCE(v_target.comision_triples, 18), COALESCE(v_target.cupo_triples, 500000),
    v_target.razon_social, v_target.rif, v_target.direccion_fiscal, v_target.telefono_contacto,
    v_blocked
  )
  ON CONFLICT (usuario_id) DO UPDATE SET
    premiacion_bloqueada = v_blocked,
    updated_at = NOW()
  RETURNING * INTO v_sb;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'usuario_id', v_target.id,
    'premiacion_bloqueada', COALESCE(v_sb.premiacion_bloqueada, FALSE)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_user_superbanca_premiacion_bloqueada(BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_format_node(public.usuarios) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_my_permissions() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_publish_draw(BIGINT, TEXT, TEXT, TEXT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_master_get_superbancas() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_master_set_superbanca_premiacion_bloqueada(BIGINT, BOOLEAN) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
