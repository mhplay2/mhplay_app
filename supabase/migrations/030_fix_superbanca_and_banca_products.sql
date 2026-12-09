-- ============================================================================
-- MHplay — Migración 030: Corrección Absoluta de Visibilidad por Superbanca y Banca
-- ============================================================================
-- Garantiza que:
--   1) mhplay_get_products y mhplay_get_products_lite filtren estrictamente por
--      superbanca_productos (sp.habilitado = TRUE) y banca_productos (bp.habilitado = TRUE).
--   2) mhplay_get_banca_products evalúe correctamente la habilitación de la Superbanca
--      y devuelva los productos correspondientes a la Banca seleccionada.
-- ============================================================================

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

-- Corregir también mhplay_get_banca_products para que no falle por updated_at y devuelva correctamente
CREATE OR REPLACE FUNCTION public.mhplay_get_banca_products(
  p_banca_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_banca_id BIGINT := p_banca_id;
  v_sb_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'banca' THEN
    IF v_banca_id IS NOT NULL AND v_banca_id <> v_me.id THEN
      RAISE EXCEPTION 'Solo puedes consultar la configuración de productos de tu propia Banca.' USING ERRCODE = 'P0001';
    END IF;
    v_banca_id := v_me.id;
  ELSIF v_banca_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.usuarios u
      WHERE u.id = v_banca_id
        AND u.rol = 'banca'
        AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ) THEN
      RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    SELECT u.id INTO v_banca_id
    FROM public.usuarios u
    WHERE u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
    ORDER BY u.id ASC
    LIMIT 1;
  END IF;

  v_sb_id := CASE WHEN v_banca_id IS NOT NULL THEN public.mhplay_get_user_superbanca_id(v_banca_id) ELSE NULL END;

  RETURN jsonb_build_object(
    'banca_id', v_banca_id,
    'summaries', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'banca_id', u.id,
          'superbanca_id', public.mhplay_get_user_superbanca_id(u.id),
          'superbanca_name', (
            SELECT sb_u.nombre
            FROM public.usuarios sb_u
            WHERE sb_u.id = public.mhplay_get_user_superbanca_id(u.id)
          ),
          'code', COALESCE(u.codigo, ''),
          'name', COALESCE(u.nombre, ''),
          'active', COALESCE(u.activo, TRUE),
          'total_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            WHERE COALESCE(ls.activo, TRUE) = TRUE
          ),
          'enabled_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            INNER JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id AND sp.habilitado = TRUE
            LEFT JOIN public.banca_productos bp
              ON bp.banca_id = u.id AND bp.producto_id = ls.id
            WHERE COALESCE(ls.activo, TRUE) = TRUE
              AND COALESCE(bp.habilitado, TRUE) = TRUE
          )
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      WHERE u.rol = 'banca'
        AND (
          (v_me.rol = 'ROLE_MASTER_ADMIN')
          OR (v_me.rol = 'superbanca' AND public.mhplay_in_subtree(v_me.id, u.id))
          OR (v_me.rol = 'banca' AND u.id = v_me.id)
        )
    ), '[]'::jsonb),
    'products', CASE WHEN v_banca_id IS NULL THEN '[]'::jsonb ELSE COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', ls.id,
          'code', COALESCE(ls.codigo, ''),
          'name', COALESCE(ls.nombre, ''),
          'payout_multiplier', COALESCE(ls.multiplicador, 30)::float8,
          'global_active', COALESCE(ls.activo, TRUE),
          'superbanca_enabled', TRUE,
          'game_type_code', COALESCE(tj.codigo, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES'
            WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN 'TERMINALES'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'TRIPLETAS'
            ELSE 'ANIMALITOS'
          END),
          'game_type_name', COALESCE(tj.nombre, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples'
            WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN 'Terminales'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'Tripletas'
            ELSE 'Animalitos'
          END),
          'draw_times_count', jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)),
          'enabled', COALESCE(bp.habilitado, TRUE)
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      INNER JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id AND sp.habilitado = TRUE
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
    ), '[]'::jsonb) END
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_get_products() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_products_lite() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_banca_products(BIGINT) TO anon, authenticated;
NOTIFY pgrst, 'reload schema';
