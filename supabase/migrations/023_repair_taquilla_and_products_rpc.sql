-- ============================================================================
-- MHplay — Migración 023: Reparación Integral e Idempotente de Catálogo,
-- Productos por Superbanca/Banca y RPCs de Venta en Taquilla (.exe y Web)
-- ============================================================================
-- Seguro para ejecutar sobre cualquier estado previo:
--   * NO borra ni altera datos existentes de usuarios, tickets, resultados ni topes.
--   * NO modifica mhplay_get_hierarchy ni el cron/automatización de resultados.
--   * Garantiza la existencia de superbanca_productos, banca_productos,
--     mhplay_get_user_superbanca_id, mhplay_get_user_banca_id,
--     mhplay_get_products(), mhplay_effective_node_tope_moneda(),
--     mhplay_check_topes(p_agency_id, p_items, p_currency) y
--     mhplay_create_ticket(p_agency_id, p_items, p_currency).
-- ============================================================================

ALTER TABLE public.topes_jugada
  ADD COLUMN IF NOT EXISTS moneda TEXT DEFAULT 'BOLIVARES';

-- 1. Tabla y helpers de Superbanca Productos (Migración 020)
CREATE TABLE IF NOT EXISTS public.superbanca_productos (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  superbanca_id BIGINT NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
  producto_id BIGINT NOT NULL REFERENCES public.loterias_sorteos(id) ON DELETE CASCADE,
  habilitado BOOLEAN NOT NULL DEFAULT TRUE,
  actualizado_por_id BIGINT REFERENCES public.usuarios(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (superbanca_id, producto_id)
);

CREATE INDEX IF NOT EXISTS idx_superbanca_productos_sb
  ON public.superbanca_productos (superbanca_id, habilitado, producto_id);

CREATE INDEX IF NOT EXISTS idx_superbanca_productos_prod
  ON public.superbanca_productos (producto_id, habilitado);

INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'superbanca'
ON CONFLICT (superbanca_id, producto_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.mhplay_get_user_superbanca_id(p_user_id BIGINT)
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
  WHERE rol = 'superbanca'
  ORDER BY depth ASC
  LIMIT 1;
$$;

ALTER TABLE public.superbanca_productos ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS superbanca_productos_master_all ON public.superbanca_productos;
CREATE POLICY superbanca_productos_master_all ON public.superbanca_productos
  FOR ALL USING (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN')
  WITH CHECK (public.mhplay_current_usuario_rol() = 'ROLE_MASTER_ADMIN');

DROP POLICY IF EXISTS superbanca_productos_network_select ON public.superbanca_productos;
CREATE POLICY superbanca_productos_network_select ON public.superbanca_productos
  FOR SELECT USING (
    superbanca_id = public.mhplay_get_user_superbanca_id(public.mhplay_current_usuario_id())
  );

-- 2. Tabla y helpers de Banca Productos (Migración 021)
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

-- 3. Restaurar public.mhplay_get_products() con estructura {"products": [...]}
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

-- 4. Helper de tope efectivo por moneda (BOLIVARES / DOLARES)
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

-- 5. Unificar firmas de mhplay_check_topes y mhplay_create_ticket (sin sobrecargas duplicadas)
DROP FUNCTION IF EXISTS public.mhplay_check_topes();
DROP FUNCTION IF EXISTS public.mhplay_check_topes(bigint, jsonb);
DROP FUNCTION IF EXISTS public.mhplay_check_topes(bigint, jsonb, text);
DROP FUNCTION IF EXISTS public.mhplay_check_topes(jsonb);

DROP FUNCTION IF EXISTS public.mhplay_create_ticket();
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(bigint, jsonb);
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(bigint, jsonb, text);
DROP FUNCTION IF EXISTS public.mhplay_create_ticket(jsonb);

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

    IF v_superbanca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.superbanca_productos sp
      WHERE sp.superbanca_id = v_superbanca_id AND sp.producto_id = v_prod.id AND sp.habilitado = FALSE
    ) THEN
      RAISE EXCEPTION 'El producto % no está habilitado para tu Superbanca.', v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF v_banca_id IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.banca_productos bp
      WHERE bp.banca_id = v_banca_id AND bp.producto_id = v_prod.id AND bp.habilitado = FALSE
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
