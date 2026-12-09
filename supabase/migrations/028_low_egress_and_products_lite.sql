-- ============================================================================
-- MHplay — Migración 028: Catálogo Lite, Hidratación Individual y Limpieza
-- Segura para Reducir Consumo (Egress + Tamaño de BD) en Plan Gratuito
-- ============================================================================
-- Garantías de seguridad (NO destructiva):
--   * NO borra usuarios, tickets, apuestas, resultados, topes ni productos.
--   * Crea mhplay_get_products_lite() (sin base64 de imágenes) para reducir
--     hasta 95% el ancho de banda (Egress) en Cron, Panel y Taquillas.
--   * Crea mhplay_get_product_animals(p_product_id) para descargar imágenes
--     de un producto solo cuando el cliente aún no las tiene en caché.
--   * Incluye mhplay_cleanup_low_egress() para limpiar sesiones expiradas y
--     raw_payload antiguos (> 7 días) sin afectar ningún dato operativo.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.mhplay_format_product_lite(p_ls public.loterias_sorteos)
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
    'animals', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'number', a ->> 'number',
          'name', a ->> 'name',
          'multiplier', CASE
            WHEN NULLIF(TRIM(COALESCE(a ->> 'multiplier', '')), '') IS NOT NULL
              THEN (a ->> 'multiplier')::float8
            ELSE NULL
          END,
          'has_image', (NULLIF(TRIM(COALESCE(a ->> 'image_url', '')), '') IS NOT NULL)
        )
        ORDER BY ord
      )
      FROM jsonb_array_elements(COALESCE(p_ls.animales_json, '[]'::jsonb)) WITH ORDINALITY AS t(a, ord)
    ), '[]'::jsonb),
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

DROP FUNCTION IF EXISTS public.mhplay_get_products_lite();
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
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
              AND COALESCE(sp.habilitado, TRUE) = TRUE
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
        LEFT JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
        WHERE v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE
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
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE ls.activo = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
        AND (v_banca_id IS NULL OR COALESCE(bp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_get_product_animals(BIGINT);
CREATE OR REPLACE FUNCTION public.mhplay_get_product_animals(p_product_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_animals JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  SELECT COALESCE(ls.animales_json, '[]'::jsonb)
  INTO v_animals
  FROM public.loterias_sorteos ls
  WHERE ls.id = p_product_id;

  RETURN jsonb_build_object(
    'product_id', p_product_id,
    'animals', COALESCE(v_animals, '[]'::jsonb)
  );
END;
$$;

-- Limpieza segura de sesiones vencidas y payloads JSON antiguos (> 7 días)
CREATE OR REPLACE FUNCTION public.mhplay_cleanup_low_egress()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_deleted_sessions INTEGER := 0;
  v_cleared_payloads INTEGER := 0;
BEGIN
  DELETE FROM public.sesiones
  WHERE expires_at < NOW() - INTERVAL '1 day';
  GET DIAGNOSTICS v_deleted_sessions = ROW_COUNT;

  UPDATE public.sorteo_results
  SET raw_payload = NULL
  WHERE fecha_sorteo < CURRENT_DATE - 7
    AND raw_payload IS NOT NULL;
  GET DIAGNOSTICS v_cleared_payloads = ROW_COUNT;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'deleted_sessions', v_deleted_sessions,
    'cleared_payloads', v_cleared_payloads
  );
END;
$$;

SELECT public.mhplay_cleanup_low_egress();

GRANT EXECUTE ON FUNCTION public.mhplay_format_product_lite(public.loterias_sorteos) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_products_lite() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_product_animals(BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_cleanup_low_egress() TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
