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
