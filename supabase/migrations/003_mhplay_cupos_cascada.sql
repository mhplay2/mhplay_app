-- ============================================================================
-- MHplay — Migración Incremental 003: Cupos por Producto en Cascada por Red
-- Opción 1: Cupo Acumulado en Cascada (Superbanca -> Banca -> Listero -> Agencia)
-- + Candado Jerárquico (un subordinado no puede exceder el cupo superior)
-- + Upsert sin duplicados + Monitor de consumo en vivo por nodo y producto
-- ============================================================================

-- 1. Depurar posibles duplicados previos y asegurar índice único por regla (nodo, producto, numero)
DELETE FROM public.topes_jugada a
USING public.topes_jugada b
WHERE a.id < b.id
  AND COALESCE(a.nodo_id, -1) = COALESCE(b.nodo_id, -1)
  AND COALESCE(a.producto_id, -1) = COALESCE(b.producto_id, -1)
  AND COALESCE(a.numero_animal, '') = COALESCE(b.numero_animal, '');

CREATE UNIQUE INDEX IF NOT EXISTS idx_topes_unique_rule
  ON public.topes_jugada (
    COALESCE(nodo_id, -1),
    COALESCE(producto_id, -1),
    COALESCE(numero_animal, '')
  );

-- 2. Resolver la regla más específica configurada en un nodo concreto:
--    1) Producto + Número exacto
--    2) Producto específico (todos los números)
--    3) Todos los productos + Número exacto
--    4) General (todos los productos, todos los números)
CREATE OR REPLACE FUNCTION public.mhplay_effective_node_tope(
  p_nodo_id BIGINT,
  p_producto_id BIGINT,
  p_numero_animal TEXT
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

-- 3. Actualizar mhplay_get_topes para incluir código y tipo de producto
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
          'monto_maximo', tj.monto_maximo::float8,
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

-- 4. Actualizar mhplay_upsert_tope con Candado Jerárquico y Upsert sin duplicados
CREATE OR REPLACE FUNCTION public.mhplay_upsert_tope(
  p_nodo_id BIGINT DEFAULT NULL,
  p_producto_id BIGINT DEFAULT NULL,
  p_numero_animal TEXT DEFAULT NULL,
  p_monto_maximo NUMERIC DEFAULT 1000,
  p_activo BOOLEAN DEFAULT TRUE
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
  v_anc RECORD;
  v_anc_cap NUMERIC;
  v_global_cap NUMERIC;
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar cupos y topes.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol <> 'superbanca' THEN
    RAISE EXCEPTION 'Solo Superbanca puede configurar cupos globales de toda la red.' USING ERRCODE = 'P0001';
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
  IF COALESCE(p_monto_maximo, 0) <= 0 THEN
    RAISE EXCEPTION 'El monto del cupo debe ser mayor a 0.' USING ERRCODE = 'P0001';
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

  -- Candado Jerárquico: verificar que no supere el cupo de ningún nivel superior
  IF COALESCE(p_activo, TRUE) AND p_nodo_id IS NOT NULL AND v_target.rol <> 'superbanca' THEN
    v_global_cap := public.mhplay_effective_node_tope(NULL, p_producto_id, v_norm_num);
    IF v_global_cap IS NOT NULL AND p_monto_maximo > v_global_cap THEN
      RAISE EXCEPTION 'Candado jerárquico: el cupo Bs. % para % supera el límite general de Superbanca / Red (Bs. %).',
        ROUND(p_monto_maximo, 2), v_target.nombre, ROUND(v_global_cap, 2)
        USING ERRCODE = 'P0001';
    END IF;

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
      v_anc_cap := public.mhplay_effective_node_tope(v_anc.id, p_producto_id, v_norm_num);
      IF v_anc_cap IS NOT NULL AND p_monto_maximo > v_anc_cap THEN
        RAISE EXCEPTION 'Candado jerárquico: el cupo Bs. % supera el máximo de % "%" (Bs. %).',
          ROUND(p_monto_maximo, 2), UPPER(v_anc.rol), v_anc.nombre, ROUND(v_anc_cap, 2)
          USING ERRCODE = 'P0001';
      END IF;
    END LOOP;
  END IF;

  UPDATE public.topes_jugada
  SET
    monto_maximo = ROUND(p_monto_maximo, 2),
    activo = COALESCE(p_activo, TRUE),
    creado_por_id = v_me.id
  WHERE nodo_id IS NOT DISTINCT FROM p_nodo_id
    AND producto_id IS NOT DISTINCT FROM p_producto_id
    AND numero_animal IS NOT DISTINCT FROM v_norm_num
  RETURNING id INTO v_id;

  IF v_id IS NULL THEN
    INSERT INTO public.topes_jugada (nodo_id, producto_id, numero_animal, monto_maximo, activo, creado_por_id)
    VALUES (p_nodo_id, p_producto_id, v_norm_num, ROUND(p_monto_maximo, 2), COALESCE(p_activo, TRUE), v_me.id)
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id);
END;
$$;

-- 5. Validación previa de cupos en cascada (4 niveles acumulados por red)
CREATE OR REPLACE FUNCTION public.mhplay_check_topes(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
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
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_sold NUMERIC;
  v_errors JSONB := '[]'::jsonb;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  v_agency_id := CASE WHEN v_me.rol = 'agencia' THEN v_me.id ELSE COALESCE(p_agency_id, v_me.id) END;
  SELECT * INTO v_agency FROM public.usuarios WHERE id = v_agency_id AND activo = TRUE;
  IF v_agency.id IS NULL THEN
    RETURN jsonb_build_object('valid', FALSE, 'errors', jsonb_build_array('La taquilla no existe o está inactiva.'));
  END IF;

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

    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := COALESCE((v_item ->> 'amount')::NUMERIC, 0);

    IF v_prod.conjunto_animales = 'triple_1000' AND v_num !~ '^\d{3}$' THEN
      v_errors := v_errors || jsonb_build_array('Número "' || v_num || '" inválido para ' || v_prod.nombre || ' (000 a 999).');
      CONTINUE;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      v_errors := v_errors || jsonb_build_array('Monto mínimo para ' || v_prod.nombre || ' #' || v_num || ': ' || v_prod.apuesta_min || '.');
      CONTINUE;
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;
  END LOOP;

  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Cupo agotado en Agencia para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
        '): cupo ' || ROUND(v_agency_cap, 2) || ', vendido ' || ROUND(v_sold, 2) ||
        ', disponible ' || ROUND(GREATEST(0, v_agency_cap - v_sold), 2) || '.'
      );
      CONTINUE;
    END IF;

    -- Nivel 2: Listero (acumulado de todas sus agencias)
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca (acumulado de todos sus listeros/agencias)
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Global (acumulado de toda la red)
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Cupo agotado en Superbanca/Red para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
          '): cupo ' || ROUND(v_sb_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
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

-- 6. Venta de Ticket con Bloqueo Transaccional y Validación en Cascada de 4 Niveles
CREATE OR REPLACE FUNCTION public.mhplay_create_ticket(
  p_agency_id BIGINT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::jsonb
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
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_amt NUMERIC;
  v_slot RECORD;
  v_agency_rule NUMERIC;
  v_agency_cap NUMERIC;
  v_listero_cap NUMERIC;
  v_banca_cap NUMERIC;
  v_sb_node_cap NUMERIC;
  v_global_cap NUMERIC;
  v_sb_cap NUMERIC;
  v_sold NUMERIC;
  v_total NUMERIC := 0;
  v_currency TEXT := 'Bs.';
  v_serial TEXT;
  v_verif TEXT;
  v_ticket_id BIGINT;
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

  -- Validación por ítem (producto activo, horario válido, número válido, monto mínimo)
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items) LOOP
    SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = (v_item ->> 'product_id')::BIGINT AND activo = TRUE;
    IF v_prod.id IS NULL THEN
      RAISE EXCEPTION 'Uno de los productos seleccionados no existe o está pausado.' USING ERRCODE = 'P0001';
    END IF;

    v_currency := v_prod.moneda;
    v_draw_date := (v_item ->> 'draw_date')::DATE;
    v_draw_time := TRIM(COALESCE(v_item ->> 'draw_time', ''));
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND(COALESCE((v_item ->> 'amount')::NUMERIC, 0), 2);

    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_draw_time) THEN
      RAISE EXCEPTION 'Horario "%" no válido para %.', v_draw_time, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      RAISE EXCEPTION 'El sorteo % % (%) ya fue premiado y cerrado.', v_prod.nombre, v_draw_time, v_draw_date USING ERRCODE = 'P0001';
    END IF;

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      IF v_num !~ '^\d{3}$' THEN
        RAISE EXCEPTION 'Número "%" no válido para % (debe ser de 000 a 999).', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a
      WHERE a ->> 'number' = v_num
      LIMIT 1;
      IF v_animal_name IS NULL THEN
        RAISE EXCEPTION 'Número "%" no válido para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    END IF;

    IF v_amt < v_prod.apuesta_min THEN
      RAISE EXCEPTION 'El monto mínimo para % #% es %.', v_prod.nombre, v_num, v_prod.apuesta_min USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
  END LOOP;

  -- Validación de cupo acumulado en cascada con bloqueo transaccional ordenado
  FOR v_slot IN
    SELECT
      ls.id AS product_id,
      ls.nombre AS product_name,
      ls.apuesta_max,
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales) AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             public.mhplay_normalize_play(x.elem ->> 'animal_number', ls.conjunto_animales)
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_cap := LEAST(v_slot.apuesta_max, v_agency.tope_jugada, COALESCE(v_agency_rule, v_agency.tope_jugada));

    SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_slot.product_id
      AND a.fecha_sorteo = v_slot.draw_date
      AND a.hora_sorteo = v_slot.draw_time
      AND a.numero_animal = v_slot.norm_num;

    IF (v_sold + v_slot.batch_amt) > v_agency_cap THEN
      RAISE EXCEPTION 'Cupo agotado en Agencia para % #% (%): cupo Bs. %, vendido Bs. %, disponible Bs. %.',
        v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
        ROUND(v_agency_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_agency_cap - v_sold), 2)
        USING ERRCODE = 'P0001';
    END IF;

    -- Nivel 2: Listero
    IF v_listero_id IS NOT NULL THEN
      v_listero_cap := public.mhplay_effective_node_tope(v_listero_id, v_slot.product_id, v_slot.norm_num);
      IF v_listero_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.listero_id = v_listero_id OR t.agencia_id = v_listero_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_listero_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Listero para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_listero_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_listero_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 3: Banca
    IF v_banca_id IS NOT NULL THEN
      v_banca_cap := public.mhplay_effective_node_tope(v_banca_id, v_slot.product_id, v_slot.norm_num);
      IF v_banca_cap IS NOT NULL THEN
        SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE (t.banca_id = v_banca_id OR t.agencia_id = v_banca_id)
          AND t.estado <> 'anulado'
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num;

        IF (v_sold + v_slot.batch_amt) > v_banca_cap THEN
          RAISE EXCEPTION 'Cupo agotado en Banca para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
            v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_banca_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_banca_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Red Global
    v_sb_node_cap := CASE
      WHEN v_superbanca_id IS NOT NULL THEN public.mhplay_effective_node_tope(v_superbanca_id, v_slot.product_id, v_slot.norm_num)
      ELSE NULL
    END;
    v_global_cap := public.mhplay_effective_node_tope(NULL, v_slot.product_id, v_slot.norm_num);
    v_sb_cap := CASE
      WHEN v_sb_node_cap IS NOT NULL AND v_global_cap IS NOT NULL THEN LEAST(v_sb_node_cap, v_global_cap)
      ELSE COALESCE(v_sb_node_cap, v_global_cap)
    END;

    IF v_sb_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num
        AND (v_superbanca_id IS NULL OR public.mhplay_in_subtree(v_superbanca_id, t.agencia_id));

      IF (v_sold + v_slot.batch_amt) > v_sb_cap THEN
        RAISE EXCEPTION 'Cupo agotado en Superbanca/Red para % #% (%): cupo Bs. %, vendido en red Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_sb_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_sb_cap - v_sold), 2)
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
    v_num := public.mhplay_normalize_play(v_item ->> 'animal_number', v_prod.conjunto_animales);
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    IF v_prod.conjunto_animales = 'triple_1000' THEN
      v_animal_name := 'Triple';
    ELSE
      SELECT a ->> 'name' INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a WHERE a ->> 'number' = v_num LIMIT 1;
    END IF;

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

-- 7. Monitor en vivo de Consumo de Cupos en Cascada por Nodo y Producto
CREATE OR REPLACE FUNCTION public.mhplay_get_cupos_status(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE
    WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE
    ELSE (NOW() AT TIME ZONE 'America/Caracas')::DATE
  END;
  v_rules JSONB;
  v_hot JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  WITH my_bets AS (
    SELECT
      t.agencia_id,
      t.listero_id,
      t.banca_id,
      a.producto_id,
      ls.codigo AS producto_codigo,
      ls.nombre AS producto_nombre,
      ls.conjunto_animales,
      ls.apuesta_max,
      a.hora_sorteo,
      a.numero_animal,
      a.nombre_animal,
      a.monto
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND public.mhplay_in_subtree(v_me.id, t.agencia_id)
  )
  SELECT COALESCE((
    SELECT jsonb_agg(row_json ORDER BY porcentaje_pico DESC, monto_maximo ASC)
    FROM (
      SELECT
        tj.monto_maximo,
        COALESCE(peak.pico_vendido, 0) AS pico_vendido,
        CASE
          WHEN tj.monto_maximo > 0 THEN ROUND((COALESCE(peak.pico_vendido, 0) / tj.monto_maximo) * 100, 1)
          ELSE 0
        END AS porcentaje_pico,
        jsonb_build_object(
          'tope_id', tj.id,
          'nodo_id', tj.nodo_id,
          'nodo_nombre', u.nombre,
          'nodo_rol', u.rol,
          'producto_id', tj.producto_id,
          'producto_nombre', ls.nombre,
          'producto_codigo', ls.codigo,
          'conjunto_animales', ls.conjunto_animales,
          'numero_animal', tj.numero_animal,
          'monto_maximo', tj.monto_maximo::float8,
          'pico_vendido', COALESCE(peak.pico_vendido, 0)::float8,
          'pico_detalle', peak.pico_detalle,
          'total_vendido_dia', COALESCE(tot.total_dia, 0)::float8,
          'porcentaje_pico', CASE
            WHEN tj.monto_maximo > 0 THEN ROUND((COALESCE(peak.pico_vendido, 0) / tj.monto_maximo) * 100, 1)::float8
            ELSE 0
          END
        ) AS row_json
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      LEFT JOIN LATERAL (
        SELECT
          SUM(b.monto) AS pico_vendido,
          b.producto_codigo || ' ' || b.hora_sorteo || ' #' || b.numero_animal AS pico_detalle
        FROM my_bets b
        WHERE (tj.nodo_id IS NULL OR public.mhplay_in_subtree(tj.nodo_id, b.agencia_id))
          AND (tj.producto_id IS NULL OR b.producto_id = tj.producto_id)
          AND (tj.numero_animal IS NULL OR b.numero_animal = tj.numero_animal)
        GROUP BY b.producto_id, b.producto_codigo, b.hora_sorteo, b.numero_animal
        ORDER BY SUM(b.monto) DESC
        LIMIT 1
      ) peak ON TRUE
      LEFT JOIN LATERAL (
        SELECT SUM(b.monto) AS total_dia
        FROM my_bets b
        WHERE (tj.nodo_id IS NULL OR public.mhplay_in_subtree(tj.nodo_id, b.agencia_id))
          AND (tj.producto_id IS NULL OR b.producto_id = tj.producto_id)
          AND (tj.numero_animal IS NULL OR b.numero_animal = tj.numero_animal)
      ) tot ON TRUE
      WHERE tj.activo = TRUE
        AND (COALESCE(p_product_id, 0) = 0 OR tj.producto_id IS NULL OR tj.producto_id = p_product_id)
        AND (
          (tj.nodo_id IS NULL AND v_me.rol = 'superbanca')
          OR (tj.nodo_id IS NOT NULL AND public.mhplay_in_subtree(v_me.id, tj.nodo_id))
        )
    ) q
  ), '[]'::jsonb)
  INTO v_rules;

  WITH RECURSIVE my_ancestors AS (
    SELECT id, rol, padre_id FROM public.usuarios WHERE id = v_me.id
    UNION ALL
    SELECT u.id, u.rol, u.padre_id FROM public.usuarios u INNER JOIN my_ancestors ma ON u.id = ma.padre_id
  ),
  my_bets AS (
    SELECT
      a.producto_id,
      ls.nombre AS producto_nombre,
      ls.codigo AS producto_codigo,
      ls.conjunto_animales,
      ls.apuesta_max,
      a.hora_sorteo,
      a.numero_animal,
      a.nombre_animal,
      SUM(a.monto) AS vendido_red
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND public.mhplay_in_subtree(v_me.id, t.agencia_id)
    GROUP BY a.producto_id, ls.nombre, ls.codigo, ls.conjunto_animales, ls.apuesta_max,
             a.hora_sorteo, a.numero_animal, a.nombre_animal
  ),
  with_caps AS (
    SELECT
      mb.*,
      COALESCE(
        (
          SELECT MIN(cap_val) FROM (
            SELECT public.mhplay_effective_node_tope(ma.id, mb.producto_id, mb.numero_animal) AS cap_val
            FROM my_ancestors ma
            UNION ALL
            SELECT public.mhplay_effective_node_tope(NULL, mb.producto_id, mb.numero_animal) AS cap_val
          ) caps
          WHERE cap_val IS NOT NULL
        ),
        CASE WHEN v_me.rol = 'agencia' THEN LEAST(mb.apuesta_max, v_me.tope_jugada) ELSE v_me.tope_jugada END
      ) AS cupo_mi_nivel
    FROM my_bets mb
  )
  SELECT COALESCE((
    SELECT jsonb_agg(
      jsonb_build_object(
        'producto_id', wc.producto_id,
        'producto_nombre', wc.producto_nombre,
        'producto_codigo', wc.producto_codigo,
        'conjunto_animales', wc.conjunto_animales,
        'hora_sorteo', wc.hora_sorteo,
        'numero_animal', wc.numero_animal,
        'nombre_animal', wc.nombre_animal,
        'vendido_red', wc.vendido_red::float8,
        'cupo_mi_nivel', wc.cupo_mi_nivel::float8,
        'disponible', GREATEST(0, wc.cupo_mi_nivel - wc.vendido_red)::float8,
        'porcentaje', CASE
          WHEN wc.cupo_mi_nivel > 0 THEN ROUND((wc.vendido_red / wc.cupo_mi_nivel) * 100, 1)::float8
          ELSE 0
        END
      )
      ORDER BY
        CASE WHEN wc.cupo_mi_nivel > 0 THEN wc.vendido_red / wc.cupo_mi_nivel ELSE 0 END DESC,
        wc.vendido_red DESC
    )
    FROM (SELECT * FROM with_caps ORDER BY CASE WHEN cupo_mi_nivel > 0 THEN vendido_red / cupo_mi_nivel ELSE 0 END DESC, vendido_red DESC LIMIT 40) wc
  ), '[]'::jsonb)
  INTO v_hot;

  RETURN jsonb_build_object(
    'date', v_date::text,
    'rules', v_rules,
    'hot_plays', v_hot
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;
