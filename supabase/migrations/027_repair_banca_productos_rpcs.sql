-- ============================================================================
-- MHplay — Migración 027: Reparación Segura e Idempotente de los RPCs de
-- Productos Activos por Banca (mhplay_get_banca_products / set_banca_product)
-- ============================================================================
-- * NO borra datos existentes ni modifica mhplay_get_hierarchy, tickets,
--   topes, resultados ni cron/API.
-- * Elimina firmas antiguas incompatibles (ej. RETURNS TABLE o stubs previos)
--   para recrear las funciones JSONB esperadas por Web, Móvil y Taquilla .exe.
-- ============================================================================

-- 1. Asegurar tabla public.banca_productos y triggers (idempotente)
CREATE TABLE IF NOT EXISTS public.banca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  banca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (banca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_banca_productos_banca
  ON public.banca_productos (banca_id, habilitado, producto_id);

CREATE INDEX IF NOT EXISTS idx_banca_productos_prod
  ON public.banca_productos (producto_id, habilitado);

INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'banca'
ON CONFLICT (banca_id, producto_id) DO NOTHING;

-- 2. Eliminar posibles firmas/retornos antiguos antes de recrear JSONB
DROP FUNCTION IF EXISTS public.mhplay_get_banca_products();
DROP FUNCTION IF EXISTS public.mhplay_get_banca_products(BIGINT);
DROP FUNCTION IF EXISTS public.mhplay_get_banca_products(INTEGER);

DROP FUNCTION IF EXISTS public.mhplay_set_banca_product(BIGINT, BIGINT, BOOLEAN);
DROP FUNCTION IF EXISTS public.mhplay_set_banca_product(INTEGER, INTEGER, BOOLEAN);

DROP FUNCTION IF EXISTS public.mhplay_set_banca_products_bulk(BIGINT, BIGINT[]);
DROP FUNCTION IF EXISTS public.mhplay_set_banca_products_bulk(BIGINT, INTEGER[]);
DROP FUNCTION IF EXISTS public.mhplay_set_banca_products_bulk(INTEGER, INTEGER[]);

-- 3. Recrear mhplay_get_banca_products(p_banca_id BIGINT DEFAULT NULL) -> JSONB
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
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            WHERE COALESCE(ls.activo, TRUE) = TRUE
              AND (public.mhplay_get_user_superbanca_id(u.id) IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
          ),
          'enabled_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            LEFT JOIN public.banca_productos bp
              ON bp.banca_id = u.id AND bp.producto_id = ls.id
            WHERE COALESCE(ls.activo, TRUE) = TRUE
              AND (public.mhplay_get_user_superbanca_id(u.id) IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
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
          'superbanca_enabled', (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE),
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
          'enabled', COALESCE(bp.habilitado, TRUE),
          'updated_at', CASE
            WHEN bp.updated_at IS NOT NULL THEN to_char(bp.updated_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
            ELSE NULL
          END
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      LEFT JOIN public.banca_productos bp
        ON bp.banca_id = v_banca_id AND bp.producto_id = ls.id
      WHERE COALESCE(ls.activo, TRUE) = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb) END
  );
END;
$$;

-- 4. Recrear mhplay_set_banca_product(BIGINT, BIGINT, BOOLEAN) -> JSONB
CREATE OR REPLACE FUNCTION public.mhplay_set_banca_product(
  p_banca_id BIGINT,
  p_producto_id BIGINT,
  p_habilitado BOOLEAN
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled BOOLEAN := COALESCE(p_habilitado, TRUE);
  v_sb_id BIGINT;
  v_global_active BOOLEAN;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.usuarios u
    WHERE u.id = p_banca_id
      AND u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
  ) THEN
    RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT activo INTO v_global_active FROM public.loterias_sorteos WHERE id = p_producto_id;
  IF v_global_active IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(p_banca_id);
  IF v_enabled AND (
    NOT v_global_active
    OR (
      v_sb_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.superbanca_productos sp
        WHERE sp.superbanca_id = v_sb_id AND sp.producto_id = p_producto_id AND sp.habilitado = FALSE
      )
    )
  ) THEN
    RAISE EXCEPTION 'Este producto está deshabilitado por el catálogo global o tu Superbanca superior.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.banca_productos (
    banca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  VALUES (
    p_banca_id, p_producto_id, v_enabled, v_me.id, NOW()
  )
  ON CONFLICT (banca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  RETURN jsonb_build_object(
    'ok', TRUE,
    'banca_id', p_banca_id,
    'producto_id', p_producto_id,
    'habilitado', v_enabled
  );
END;
$$;

-- 5. Recrear mhplay_set_banca_products_bulk(BIGINT, BIGINT[]) -> JSONB
CREATE OR REPLACE FUNCTION public.mhplay_set_banca_products_bulk(
  p_banca_id BIGINT,
  p_enabled_product_ids BIGINT[] DEFAULT ARRAY[]::BIGINT[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_enabled_ids BIGINT[] := COALESCE(p_enabled_product_ids, ARRAY[]::BIGINT[]);
  v_sb_id BIGINT;
  v_enabled_count INTEGER := 0;
BEGIN
  IF v_me.id IS NULL OR v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Acceso exclusivo para administradores de Banca, Superbanca o Máster.' USING ERRCODE = 'P0001';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.usuarios u
    WHERE u.id = p_banca_id
      AND u.rol = 'banca'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id))
  ) THEN
    RAISE EXCEPTION 'Banca no encontrada o fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(p_banca_id);

  INSERT INTO public.banca_productos (
    banca_id, producto_id, habilitado, actualizado_por_id, updated_at
  )
  SELECT
    p_banca_id,
    ls.id,
    (
      ls.id = ANY(v_enabled_ids)
      AND COALESCE(ls.activo, TRUE) = TRUE
      AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
    ),
    v_me.id,
    NOW()
  FROM public.loterias_sorteos ls
  LEFT JOIN public.superbanca_productos sp
    ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
  ON CONFLICT (banca_id, producto_id) DO UPDATE SET
    habilitado = EXCLUDED.habilitado,
    actualizado_por_id = EXCLUDED.actualizado_por_id,
    updated_at = NOW();

  SELECT COUNT(*) INTO v_enabled_count
  FROM public.banca_productos bp
  JOIN public.loterias_sorteos ls ON ls.id = bp.producto_id
  LEFT JOIN public.superbanca_productos sp
    ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
  WHERE bp.banca_id = p_banca_id
    AND bp.habilitado = TRUE
    AND COALESCE(ls.activo, TRUE) = TRUE
    AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE);

  RETURN jsonb_build_object(
    'ok', TRUE,
    'banca_id', p_banca_id,
    'enabled_count', v_enabled_count
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_get_banca_products(BIGINT) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_set_banca_product(BIGINT, BIGINT, BOOLEAN) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_set_banca_products_bulk(BIGINT, BIGINT[]) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
