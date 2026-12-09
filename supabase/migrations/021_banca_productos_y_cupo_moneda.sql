-- ============================================================================
-- MHplay — Migración 021: Control de Productos por Banca (banca_productos)
-- y Corrección Integral de Cupos por Moneda (Bs. / $ USD) en Taquillas
-- ============================================================================
-- 1. Agrega tabla relacional public.banca_productos para habilitar/deshabilitar
--    productos de forma independiente por cada Banca (ej. Banca Enrique).
--    Hereda automáticamente hacia Listeros, Agencias y Taquilla Web/.exe.
-- 2. Corrige el cálculo de cupos por Agencia y Moneda:
--    - Separa reglas BOLIVARES vs DOLARES en topes_jugada y evita que ediciones
--      en Dólares sobrescriban cupo_animalitos / cupo_triples en Bolívares.
--    - Hace currency-aware la función de topes (mhplay_effective_node_tope_moneda),
--      mhplay_check_topes(p_agency_id, p_items, p_currency) y mhplay_create_ticket.
--    - Respeta el cupo configurado en Editar Agencia y Configuración Corporativa
--      sin recortes erróneos por apuesta_max del catálogo base.
-- ============================================================================

-- 1. Tabla relacional public.banca_productos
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

-- Backfill inicial idempotente (preserva operación actual habilitando todo por defecto)
INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'banca'
ON CONFLICT (banca_id, producto_id) DO NOTHING;

-- 2. Función auxiliar para resolver la Banca superior de cualquier nodo de red
CREATE OR REPLACE FUNCTION public.mhplay_get_user_banca_id(p_user_id BIGINT)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id, 0 AS depth
    FROM public.usuarios
    WHERE id = p_user_id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id, a.depth + 1
    FROM public.usuarios u
    INNER JOIN anc a ON u.id = a.padre_id
    WHERE a.depth < 12
  )
  SELECT id
  FROM anc
  WHERE rol = 'banca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

-- 3. RLS en public.banca_productos
ALTER TABLE public.banca_productos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS banca_productos_master_all ON public.banca_productos;
CREATE POLICY banca_productos_master_all ON public.banca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS banca_productos_super_banca_manage ON public.banca_productos;
CREATE POLICY banca_productos_super_banca_manage ON public.banca_productos
  FOR ALL USING (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  )
  WITH CHECK (
    public.mhplay_current_usuario_rol() IN ('superbanca', 'banca')
    AND public.mhplay_in_subtree(public.mhplay_current_usuario_id(), banca_id)
  );

DROP POLICY IF EXISTS banca_productos_network_select ON public.banca_productos;
CREATE POLICY banca_productos_network_select ON public.banca_productos
  FOR SELECT USING (
    banca_id = public.mhplay_get_user_banca_id(public.mhplay_current_usuario_id())
  );

-- 4. Triggers para mantener sincronizadas nuevas Bancas y nuevos Productos
CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_banca_productos_on_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF NEW.rol = 'banca' THEN
    INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
    SELECT NEW.id, ls.id, TRUE
    FROM public.loterias_sorteos ls
    ON CONFLICT (banca_id, producto_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_banca_productos_user ON public.usuarios;
CREATE TRIGGER trg_seed_banca_productos_user
AFTER INSERT OR UPDATE OF rol ON public.usuarios
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_banca_productos_on_user();

CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_banca_productos_on_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
  SELECT u.id, NEW.id, TRUE
  FROM public.usuarios u
  WHERE u.rol = 'banca'
  ON CONFLICT (banca_id, producto_id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_banca_productos_product ON public.loterias_sorteos;
CREATE TRIGGER trg_seed_banca_productos_product
AFTER INSERT ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_banca_productos_on_product();

-- 5. Cascada dinámica en public.mhplay_get_products()
--    Preserva ordenamiento (es_default DESC, id ASC), aislamiento por Superbanca
--    y filtrado exclusivo por Banca para Banca, Listeros, Agencias y Taquilla Web/.exe.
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

  -- root@ ve todo el catálogo global
  IF v_me.rol = 'ROLE_MASTER_ADMIN' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
      ), '[]'::jsonb)
    );
  END IF;

  -- Superbanca Maestra (Solo Ventas): unión de productos habilitados en sus Superbancas asignadas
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
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = sma.superbanca_id AND sp.producto_id = ls.id
            WHERE sma.maestra_user_id = v_me.id
              AND sma.superbanca_id IS NOT NULL
              AND COALESCE(sp.habilitado, TRUE) = TRUE
          )
      ), '[]'::jsonb)
    );
  END IF;

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);

  -- Superbanca ve todos los productos habilitados en su Superbanca (incluyendo pausados globales para gestionarlos)
  IF v_me.rol = 'superbanca' THEN
    RETURN jsonb_build_object(
      'products', COALESCE((
        SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
        FROM public.loterias_sorteos ls
        LEFT JOIN public.superbanca_productos sp
          ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
        WHERE v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE
      ), '[]'::jsonb)
    );
  END IF;

  -- Banca, Listero, Agencia / Taquilla POS y Taquilla .exe:
  -- Únicamente productos activos globalmente + habilitados por Superbanca + habilitados por la Banca.
  v_banca_id := public.mhplay_get_user_banca_id(v_me.id);

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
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

-- 6. RPCs para gestionar productos habilitados de forma independiente por Banca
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
          'code', u.codigo,
          'name', u.nombre,
          'active', u.activo,
          'total_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            WHERE ls.activo = TRUE
              AND (public.mhplay_get_user_superbanca_id(u.id) IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
          ),
          'enabled_products', (
            SELECT COUNT(*)
            FROM public.loterias_sorteos ls
            LEFT JOIN public.superbanca_productos sp
              ON sp.superbanca_id = public.mhplay_get_user_superbanca_id(u.id) AND sp.producto_id = ls.id
            LEFT JOIN public.banca_productos bp
              ON bp.banca_id = u.id AND bp.producto_id = ls.id
            WHERE ls.activo = TRUE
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
          'code', ls.codigo,
          'name', ls.nombre,
          'payout_multiplier', ls.multiplicador::float8,
          'global_active', ls.activo,
          'superbanca_enabled', (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE),
          'game_type_code', COALESCE(tj.codigo, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES'
            WHEN ls.conjunto_animales = 'terminal_100' THEN 'TERMINALES'
            WHEN COALESCE(ls.selecciones_por_jugada, 1) > 1 THEN 'TRIPLETAS'
            ELSE 'ANIMALITOS'
          END),
          'game_type_name', COALESCE(tj.nombre, CASE
            WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples'
            WHEN ls.conjunto_animales = 'terminal_100' THEN 'Terminales'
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
      WHERE ls.activo = TRUE
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE)
    ), '[]'::jsonb) END
  );
END;
$$;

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
      AND ls.activo = TRUE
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
    AND ls.activo = TRUE
    AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE);

  RETURN jsonb_build_object(
    'ok', TRUE,
    'banca_id', p_banca_id,
    'enabled_count', v_enabled_count
  );
END;
$$;

-- 7. Helper de tope efectivo por moneda (BOLIVARES / DOLARES)
CREATE OR REPLACE FUNCTION public.mhplay_effective_node_tope_moneda(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT,
  p_moneda TEXT DEFAULT 'BOLIVARES'
)
RETURNS NUMERIC
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT tj.monto_maximo
  FROM public.topes_jugada tj
  WHERE tj.activo = TRUE
    AND tj.nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND (tj.producto_id IS NULL OR tj.producto_id = p_producto_id)
    AND (tj.numero_animal IS NULL OR tj.numero_animal = '' OR tj.numero_animal = p_numero_animal)
    AND UPPER(COALESCE(tj.moneda, 'BOLIVARES')) = CASE
      WHEN UPPER(TRIM(COALESCE(p_moneda, 'BOLIVARES'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
      ELSE 'BOLIVARES'
    END
  ORDER BY
    CASE WHEN tj.producto_id IS NOT NULL THEN 0 ELSE 1 END,
    CASE WHEN tj.numero_animal IS NOT NULL AND tj.numero_animal <> '' THEN 0 ELSE 1 END,
    tj.id DESC
  LIMIT 1;
$$;

-- 8. Corregir mhplay_clamp_descendant_rules y mhplay_propagate_entity_game_type_defaults
--    para no sobrescribir cupos en Bolívares desde Dólares ni viceversa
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
  v_prod_set TEXT;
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

  IF v_moneda <> 'BOLIVARES' THEN
    RETURN v_count;
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
  END IF;

  IF v_prod_set = 'triple_1000' THEN
    UPDATE public.usuarios c
    SET
      comision_triples = LEAST(c.comision_triples, v_pct),
      cupo_triples = LEAST(c.cupo_triples, v_max),
      tope_jugada = GREATEST(c.cupo_animalitos, LEAST(c.cupo_triples, v_max))
    WHERE c.rol IN ('banca', 'listero', 'agencia')
      AND (
        p_parent_node_id IS NULL
        OR (c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
      )
      AND (c.comision_triples > v_pct OR c.cupo_triples > v_max);
  ELSE
    UPDATE public.usuarios c
    SET
      comision_animalitos = LEAST(c.comision_animalitos, v_pct),
      cupo_animalitos = LEAST(c.cupo_animalitos, v_max),
      comision_pct = LEAST(c.comision_pct, v_pct),
      tope_jugada = GREATEST(LEAST(c.cupo_animalitos, v_max), CASE WHEN v_prod_set IS NULL THEN LEAST(c.cupo_triples, v_max) ELSE c.cupo_triples END)
    WHERE c.rol IN ('banca', 'listero', 'agencia')
      AND (
        p_parent_node_id IS NULL
        OR (c.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, c.id))
      )
      AND (c.comision_animalitos > v_pct OR c.cupo_animalitos > v_max OR c.comision_pct > v_pct);
  END IF;

  UPDATE public.bancas b
  SET
    comision_pct = u.comision_pct,
    limite_riesgo = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE b.usuario_id = u.id
    AND u.rol = 'banca'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.listeros l
  SET
    comision_pct = u.comision_pct,
    limite_riesgo = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE l.usuario_id = u.id
    AND u.rol = 'listero'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  UPDATE public.agencias a
  SET
    comision_pct = u.comision_pct,
    tope_jugada = u.tope_jugada,
    comision_animalitos = u.comision_animalitos,
    cupo_animalitos = u.cupo_animalitos,
    comision_triples = u.comision_triples,
    cupo_triples = u.cupo_triples
  FROM public.usuarios u
  WHERE a.usuario_id = u.id
    AND u.rol = 'agencia'
    AND (p_parent_node_id IS NULL OR (u.id <> p_parent_node_id AND public.mhplay_in_subtree(p_parent_node_id, u.id)));

  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_propagate_entity_game_type_defaults(
  p_node_id BIGINT,
  p_actor_id BIGINT,
  p_comision_animalitos NUMERIC,
  p_cupo_animalitos NUMERIC,
  p_comision_triples NUMERIC,
  p_cupo_triples NUMERIC
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_prod RECORD;
  v_moneda TEXT;
  v_pct NUMERIC;
  v_cupo NUMERIC;
  v_existing RECORD;
  v_part NUMERIC;
  v_node_rol TEXT;
  v_count INTEGER := 0;
BEGIN
  IF p_node_id IS NULL THEN
    RETURN 0;
  END IF;

  SELECT rol INTO v_node_rol FROM public.usuarios WHERE id = p_node_id;

  FOR v_prod IN
    SELECT id, conjunto_animales
    FROM public.loterias_sorteos
    WHERE activo = TRUE
  LOOP
    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_pct := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_triples, 0))), 2);
      v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_triples, 5000)), 2);
    ELSE
      v_pct := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_animalitos, 0))), 2);
      v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_animalitos, 5000)), 2);
    END IF;

    FOREACH v_moneda IN ARRAY ARRAY['BOLIVARES', 'DOLARES'] LOOP
      SELECT * INTO v_existing
      FROM public.topes_jugada
      WHERE nodo_id = p_node_id
        AND producto_id = v_prod.id
        AND moneda IS NOT DISTINCT FROM v_moneda
        AND numero_animal IS NULL
      LIMIT 1;

      IF v_existing.id IS NOT NULL THEN
        v_part := LEAST(COALESCE(v_existing.participa, 0), GREATEST(0, 100 - v_pct));
        UPDATE public.topes_jugada
        SET
          porcentaje = v_pct,
          participa = v_part,
          -- En Editar Nodo/Agencia el cupo ingresado corresponde a Bs.; conserva reglas personalizadas previas en $ USD
          monto_maximo = CASE WHEN v_moneda = 'BOLIVARES' THEN v_cupo ELSE v_existing.monto_maximo END,
          activo = TRUE,
          creado_por_id = p_actor_id
        WHERE id = v_existing.id;
      ELSE
        v_part := 0;
        INSERT INTO public.topes_jugada (
          nodo_id, producto_id, numero_animal, moneda,
          porcentaje, participa, limite_minimo, venta_fraccion,
          monto_maximo, limite_tiempo, limite_final, limite_terminal,
          activo, creado_por_id
        )
        VALUES (
          p_node_id, v_prod.id, NULL, v_moneda,
          v_pct, v_part, 0, 0,
          v_cupo, 0, 0, 0,
          TRUE, p_actor_id
        );
      END IF;

      v_count := v_count + 1;

      IF v_node_rol IN ('superbanca', 'banca', 'listero') THEN
        IF v_moneda = 'BOLIVARES' THEN
          PERFORM public.mhplay_clamp_descendant_rules(
            p_node_id,
            v_prod.id,
            v_moneda,
            v_cupo,
            v_pct,
            100,
            p_actor_id
          );
        END IF;
      END IF;
    END LOOP;
  END LOOP;

  RETURN v_count;
END;
$$;

-- 9. Corregir sincronización masiva y por filas en Configuración Corporativa:
--    Solo sincroniza cupo_animalitos / cupo_triples / tope_jugada en usuarios desde BOLIVARES.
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
  v_prod_ids BIGINT[];
  v_monedas TEXT[];
  v_has_bolivares BOOLEAN := FALSE;
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_target_ids BIGINT[];
  v_node_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_row_id BIGINT;
  v_has_animal BOOLEAN := FALSE;
  v_has_triple BOOLEAN := FALSE;
  v_scope TEXT := 'ALL';
  v_synced_bs_limit NUMERIC := NULL;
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

  SELECT
    BOOL_OR(conjunto_animales <> 'triple_1000'),
    BOOL_OR(conjunto_animales = 'triple_1000')
  INTO v_has_animal, v_has_triple
  FROM public.loterias_sorteos
  WHERE id = ANY(v_prod_ids);

  IF v_has_animal AND NOT v_has_triple THEN
    v_scope := 'ANIMAL';
  ELSIF v_has_triple AND NOT v_has_animal THEN
    v_scope := 'TRIPLE';
  ELSE
    v_scope := 'ALL';
  END IF;

  SELECT array_agg(DISTINCT UPPER(m)) INTO v_monedas
  FROM unnest(COALESCE(p_monedas, ARRAY['BOLIVARES', 'DOLARES'])) AS m
  WHERE UPPER(m) IN ('BOLIVARES', 'DOLARES');

  IF COALESCE(array_length(v_monedas, 1), 0) = 0 THEN
    v_monedas := ARRAY['BOLIVARES'];
  END IF;
  v_has_bolivares := ('BOLIVARES' = ANY(v_monedas));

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

  IF v_target_id IS NOT NULL THEN
    PERFORM public.mhplay_sync_node_base_commission_and_limit(
      v_target_id,
      p_porcentaje,
      CASE WHEN v_has_bolivares THEN p_monto_maximo ELSE NULL END,
      v_scope
    );
  END IF;

  IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
    FOREACH v_node_id IN ARRAY v_target_ids LOOP
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_node_id,
        p_porcentaje,
        CASE WHEN v_has_bolivares THEN p_monto_maximo ELSE NULL END,
        v_scope
      );
    END LOOP;
  END IF;

  IF v_has_bolivares THEN
    v_synced_bs_limit := ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2);
  ELSIF v_target_id IS NOT NULL THEN
    SELECT CASE WHEN v_scope = 'TRIPLE' THEN cupo_triples ELSE cupo_animalitos END
    INTO v_synced_bs_limit
    FROM public.usuarios
    WHERE id = v_target_id;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', ROUND(GREATEST(0, LEAST(100, COALESCE(p_porcentaje, 0))), 2),
    'synced_max_bet_limit', v_synced_bs_limit
  );
END;
$$;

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
  v_prod_set TEXT;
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
  v_ani_cnt INTEGER := 0;
  v_ani_pct NUMERIC := 0;
  v_ani_bs_cnt INTEGER := 0;
  v_ani_bs_max NUMERIC := 0;
  v_tri_cnt INTEGER := 0;
  v_tri_pct NUMERIC := 0;
  v_tri_bs_cnt INTEGER := 0;
  v_tri_bs_max NUMERIC := 0;
  v_synced_bs_limit NUMERIC := NULL;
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

    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = v_prod_id;
    IF v_prod_set IS NULL THEN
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
    IF v_prod_set = 'triple_1000' THEN
      v_tri_cnt := v_tri_cnt + 1;
      v_tri_pct := v_tri_pct + ROUND(v_porcentaje, 2);
      IF v_moneda = 'BOLIVARES' THEN
        v_tri_bs_cnt := v_tri_bs_cnt + 1;
        v_tri_bs_max := v_tri_bs_max + ROUND(GREATEST(1, v_max), 2);
      END IF;
    ELSE
      v_ani_cnt := v_ani_cnt + 1;
      v_ani_pct := v_ani_pct + ROUND(v_porcentaje, 2);
      IF v_moneda = 'BOLIVARES' THEN
        v_ani_bs_cnt := v_ani_bs_cnt + 1;
        v_ani_bs_max := v_ani_bs_max + ROUND(GREATEST(1, v_max), 2);
      END IF;
    END IF;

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

  IF v_target_id IS NOT NULL THEN
    IF v_ani_cnt > 0 THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_target_id,
        ROUND(v_ani_pct / v_ani_cnt, 2),
        CASE WHEN v_ani_bs_cnt > 0 THEN ROUND(v_ani_bs_max / v_ani_bs_cnt, 2) ELSE NULL END,
        'ANIMAL'
      );
    END IF;
    IF v_tri_cnt > 0 THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_target_id,
        ROUND(v_tri_pct / v_tri_cnt, 2),
        CASE WHEN v_tri_bs_cnt > 0 THEN ROUND(v_tri_bs_max / v_tri_bs_cnt, 2) ELSE NULL END,
        'TRIPLE'
      );
    END IF;

    IF v_ani_bs_cnt > 0 THEN
      v_synced_bs_limit := ROUND(v_ani_bs_max / v_ani_bs_cnt, 2);
    ELSIF v_tri_bs_cnt > 0 THEN
      v_synced_bs_limit := ROUND(v_tri_bs_max / v_tri_bs_cnt, 2);
    ELSE
      SELECT CASE WHEN v_tri_cnt > 0 AND v_ani_cnt = 0 THEN cupo_triples ELSE cupo_animalitos END
      INTO v_synced_bs_limit
      FROM public.usuarios
      WHERE id = v_target_id;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', CASE WHEN v_ani_cnt > 0 THEN ROUND(v_ani_pct / v_ani_cnt, 2) WHEN v_tri_cnt > 0 THEN ROUND(v_tri_pct / v_tri_cnt, 2) ELSE NULL END,
    'synced_max_bet_limit', v_synced_bs_limit
  );
END;
$$;

-- 10. Actualizar mhplay_check_topes (con soporte p_currency, moneda en topes_jugada y validación de Banca)
DROP FUNCTION IF EXISTS public.mhplay_check_topes(BIGINT, JSONB);
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_req_currency TEXT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      v_errors := v_errors || jsonb_build_array('Producto inexistente o pausado.');
      CONTINUE;
    END IF;

    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id AND sp.producto_id = v_prod.id AND sp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para tu Superbanca.');
      CONTINUE;
    END IF;

    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id AND bp.producto_id = v_prod.id AND bp.habilitado = FALSE
    ) THEN
      v_errors := v_errors || jsonb_build_array('El producto ' || v_prod.nombre || ' no está habilitado para la Banca asignada.');
      CONTINUE;
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      v_errors := v_errors || jsonb_build_array(COALESCE(v_spec ->> 'error', 'Jugada inválida.'));
      CONTINUE;
    END IF;

    v_num := v_spec ->> 'normalized';
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    -- Nivel 0 (Máster): Límite Global de Riesgo por Jugada
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Número sobrepasado de cupo global (' || v_slot.product_name || ' #' || v_slot.norm_num || ' · ' || v_slot.draw_time ||
          '): tope global ' || v_slot.ticket_currency || ' ' || ROUND(v_master_global_cap, 2) || ', disponible ' || v_slot.ticket_currency || ' ' || ROUND(GREATEST(0, v_master_global_cap - v_sold), 2) || '.'
        );
        CONTINUE;
      END IF;
    END IF;

    -- Nivel 0B (Máster): Límites especiales por entidad
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Número sobrepasado de cupo global en ' || v_entity_name || ' (' || v_slot.product_name || ' #' || v_slot.norm_num ||
            '): tope ' || v_slot.ticket_currency || ' ' || ROUND(v_master_entity_cap, 2) || ', disponible ' || v_slot.ticket_currency || ' ' || ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2) || '.'
          );
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla (respeta regla explícita por moneda o el cupo administrativo de la Agencia)
    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope_moneda(v_listero_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope_moneda(v_banca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope_moneda(v_superbanca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope_moneda(NULL, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || v_slot.ticket_currency || ' ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
          ', disponible ' || ROUND(GREATEST(0, v_sb_cap - v_sold), 2) || '.'
        );
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

-- 11. Actualizar mhplay_create_ticket (validación Superbanca + Banca + cupos por moneda)
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb,
  p_currency TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_agency_id BIGINT;
  v_agency public.usuarios;
  v_listero_id BIGINT;
  v_banca_id BIGINT;
  v_superbanca_id BIGINT;
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
  v_amt NUMERIC;
  v_item_mult NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_type_cap NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_master_global_cap NUMERIC;
  v_master_entity_cap NUMERIC;
  v_entity_id BIGINT;
  v_entity_name TEXT;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_req_currency TEXT;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
  v_ref_prod_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  IF NOT public.mhplay_in_subtree(v_me.id, v_agency_id) THEN
    RAISE EXCEPTION 'La taquilla seleccionada no pertenece a tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RAISE EXCEPTION 'La taquilla seleccionada no existe o está inactiva.' USING ERRCODE = 'P0001';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 100 THEN
    RAISE EXCEPTION 'El ticket debe contener entre 1 y 100 jugadas.' USING ERRCODE = 'P0001';
  END IF;

  v_req_currency := CASE
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN '$'
    WHEN UPPER(TRIM(COALESCE(p_currency, ''))) IN ('BS', 'BS.', 'BOLIVARES', 'BOLÍVARES') THEN 'Bs.'
    ELSE NULL
  END;

  WITH RECURSIVE anc AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_agency.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN anc a ON u.id = a.padre_id
  )
  SELECT
    MAX(id) FILTER (WHERE rol = 'listero' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'banca' AND id <> v_agency.id),
    MAX(id) FILTER (WHERE rol = 'superbanca')
  INTO v_listero_id, v_banca_id, v_superbanca_id
  FROM anc;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    -- Validar habilitación del producto en la Superbanca superior
    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1
      FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id
        AND sp.producto_id = v_prod.id
        AND sp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para tu Superbanca.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    -- Validar habilitación del producto en la Banca asignada
    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1
      FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id
        AND bp.producto_id = v_prod.id
        AND bp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para la Banca asignada.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_currency := COALESCE(v_req_currency, v_prod.moneda);
    IF UPPER(TRIM(COALESCE(v_currency, ''))) IN ('$', 'USD', 'DOLARES', 'DÓLARES')
       AND NOT (
         public.mhplay_user_has_permission(v_me.id, 'act_vender_dolares')
         AND public.mhplay_user_has_permission(v_agency.id, 'act_vender_dolares')
       ) THEN
      RAISE EXCEPTION 'La venta en dólares ($ USD) está deshabilitada para este nivel por el Máster.' USING ERRCODE = 'P0001';
    END IF;

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    v_ref_prod_id := COALESCE(v_prod.producto_referencia_id, v_prod.id);
    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id IN (v_prod.id, v_ref_prod_id) AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
      RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Jugada inválida.') USING ERRCODE = 'P0001';
    END IF;

    v_num := v_spec ->> 'normalized';
    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      ls.cupo_base_max,
      ls.conjunto_animales,
      COALESCE(tj.codigo, 'ANIMALITOS') AS game_type_code,
      COALESCE(v_req_currency, ls.moneda, 'Bs.') AS ticket_currency,
      CASE
        WHEN UPPER(TRIM(COALESCE(v_req_currency, ls.moneda, 'Bs.'))) IN ('$', 'USD', 'DOLARES', 'DÓLARES') THEN 'DOLARES'
        ELSE 'BOLIVARES'
      END AS tope_moneda,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             COALESCE(v_req_currency, ls.moneda, 'Bs.'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num || ':' || v_slot.tope_moneda)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global % %, vendido % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_master_global_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;

    -- Nivel 0B (Máster por entidad)
    FOR v_entity_id, v_entity_name IN
      SELECT u.id, u.nombre
      FROM public.usuarios u
      WHERE u.id IN (v_agency.id, v_listero_id, v_banca_id, v_superbanca_id)
        AND u.id IS NOT NULL
    LOOP
      v_master_entity_cap := public.mhplay_effective_master_risk_limit(v_entity_id, v_slot.product_id, v_slot.norm_num);
      IF v_master_entity_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite % %, vendido % %, disponible % %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_master_entity_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla (currency-aware, prioriza regla explícita en topes_jugada o cupo administrativo)
    v_agency_rule := public.mhplay_effective_node_tope_moneda(v_agency.id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := CASE
      WHEN v_agency_rule IS NOT NULL THEN v_agency_rule
      WHEN v_slot.tope_moneda = 'DOLARES' THEN LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max))
      ELSE COALESCE(NULLIF(v_agency_type_cap, 0), LEAST(v_slot.apuesta_max, COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max)))
    END;

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo % %, vendido % %, disponible % %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        v_currency, ROUND(v_agency_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope_moneda(v_listero_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_listero_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope_moneda(v_banca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo % %, vendido en red % %, disponible % %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            v_currency, ROUND(v_banca_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope_moneda(v_superbanca_id, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope_moneda(NULL, v_slot.product_id, v_slot.norm_num, v_slot.tope_moneda);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND COALESCE(t.moneda, 'Bs.') = v_slot.ticket_currency
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo % %, vendido en red % %, disponible % %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          v_currency, ROUND(v_sb_cap, 2), v_currency, ROUND(v_sold, 2), v_currency, ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
          USING ERRCODE = 'P0001';
      END IF;
    END IF;
  END LOOP;

  v_serial := 'TK-' || to_char(NOW() AT TIME ZONE 'America/Caracas', 'YYMMDD') || '-' ||
              UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_verif := LPAD((FLOOR(RANDOM() * 900000 + 100000))::INTEGER::TEXT, 6, '0');

  INSERT INTO public.tickets (
    serial, codigo_verificacion, agencia_id, listero_id, banca_id, vendido_por_id,
    moneda, monto_total, premio_total, estado
  )
  VALUES (
    v_serial, v_verif, v_agency.id, v_listero_id, v_banca_id, v_me.id,
    v_currency, ROUND(v_total, 2), 0, 'pendiente'
  )
  RETURNING id INTO v_ticket_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT;
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    SELECT COALESCE(NULLIF((a ->> 'multiplier')::NUMERIC, 0), v_prod.multiplicador)
    INTO v_item_mult
    FROM jsonb_array_elements(COALESCE(v_prod.animales_json, '[]'::jsonb)) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    v_item_mult := COALESCE(v_item_mult, v_prod.multiplicador);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_item_mult, ROUND(v_amt * v_item_mult, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
