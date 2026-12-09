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
