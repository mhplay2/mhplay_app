-- ============================================================================
-- MHplay — Migración 029: Corrección Estricta de Filtro de Productos por Superbanca y Banca
-- ============================================================================
-- Garantiza que:
--   1) Si un producto tiene sp.habilitado = FALSE o no existe en superbanca_productos
--      para esa Superbanca, NO aparezca en mhplay_get_products ni mhplay_get_products_lite.
--   2) Lo mismo aplique en cascada estricta para Bancas, Listeros y Taquillas.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_format_product(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', COALESCE(p_ls.codigo, ''),
    'name', COALESCE(p_ls.nombre, ''),
    'payout_multiplier', COALESCE(p_ls.multiplicador, 30)::float8,
    'animal_set', COALESCE(p_ls.conjunto_animales, 'loto_activo_38'),
    'animals', COALESCE(p_ls.animales_json, '[]'::jsonb),
    'draw_times', COALESCE(p_ls.horarios_json, '[]'::jsonb),
    'close_minutes_before', COALESCE(p_ls.minutos_cierre, 5),
    'min_bet', COALESCE(p_ls.apuesta_min, 1)::float8,
    'max_bet', COALESCE(p_ls.apuesta_max, 5000)::float8,
    'currency', COALESCE(p_ls.moneda, 'Bs.'),
    'active', CASE WHEN COALESCE(p_ls.activo, TRUE) THEN 1 ELSE 0 END,
    'is_default', CASE WHEN COALESCE(p_ls.es_default, FALSE) THEN 1 ELSE 0 END,
    'auto_premiar_api', COALESCE(p_ls.auto_premiar_api, FALSE),
    'tipo_juego_id', tj.id,
    'game_type_code', COALESCE(tj.codigo, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
    'game_type_name', COALESCE(tj.nombre, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
    'selecciones_por_jugada', COALESCE(p_ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
    'orden_importa', COALESCE(tj.orden_importa, FALSE),
    'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
    'formato_numero', COALESCE(tj.formato_numero, CASE WHEN p_ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
    'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
    'comision_base_pct', COALESCE(p_ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
    'cupo_base_max', COALESCE(p_ls.cupo_base_max, tj.cupo_base_max, p_ls.apuesta_max, 5000)::float8,
    'producto_referencia_id', p_ls.producto_referencia_id,
    'producto_referencia_nombre', ref.nombre,
    'created_at', to_char(p_ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  )
  FROM (SELECT 1) AS dummy
  LEFT JOIN public.tipos_juego tj ON tj.id = p_ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = p_ls.producto_referencia_id;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        INNER JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
        WHERE ls.activo = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_products_lite()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_sb_id BIGINT;
  v_banca_id BIGINT;
  v_maestra_all BOOLEAN := FALSE;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    SELECT COALESCE(BOOL_OR(sma.acceso_todas), FALSE)
    INTO v_maestra_all
    FROM public.superbanca_maestra_access sma
    WHERE sma.maestra_user_id = v_me.id;

    IF v_maestra_all THEN
      RETURN jsonb_build_object(
        'products', COALESCE((
          SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
          FROM public.loterias_sorteos ls
          WHERE ls.activo = TRUE
        ), '[]'::jsonb)
      );
    END IF;

    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        WHERE ls.activo = TRUE
          AND EXISTS (
            SELECT 1
            FROM public.superbanca_maestra_access sma
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
          )
      ), '[]'::jsonb)
    );
  END IF;

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        INNER JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
        WHERE ls.activo = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product_lite(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_get_products() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_products_lite() TO anon, authenticated;
NOTIFY pgrst, 'reload schema';
