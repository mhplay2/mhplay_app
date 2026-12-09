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
