-- ============================================================================
-- MHplay — Migración 015: Tripletas Válidas por 11 Sorteos Consecutivos
-- ============================================================================
-- Regla oficial de Tripletas (modo_evaluacion = 'conjunto_sorteos_dia'):
--   * Al jugar una Tripleta a partir de un sorteo (fecha_sorteo, hora_sorteo),
--     la jugada cubre exactamente 11 sorteos consecutivos de la lotería de
--     referencia (incluyendo el sorteo inicial y los 10 siguientes).
--   * Si quedan menos de 11 sorteos en el día de la jugada, la ventana continúa
--     automáticamente en los primeros sorteos del día siguiente hasta completar
--     los 11 sorteos.
--   * Si los 3 animales/números seleccionados salen dentro de esos 11 sorteos
--     (en cualquier orden), el ticket GANA. Si finaliza la ventana o ya no
--     alcanzan los sorteos restantes dentro de esos 11 para completar los 3,
--     el ticket PIERDE.
-- ============================================================================

-- 1. Actualizar descripción del tipo de juego TRIPLETAS
UPDATE public.tipos_juego
SET
  descripcion = 'Combinación de 3 números/animalitos distintos; válida por 11 sorteos consecutivos desde el sorteo seleccionado.',
  updated_at = NOW()
WHERE codigo = 'TRIPLETAS';

-- 2. Función helper para calcular la ventana exacta de N sorteos consecutivos (11 por defecto)
CREATE OR REPLACE FUNCTION public.mhplay_tripleta_window_slots(
  p_horarios JSONB,
  p_start_date DATE,
  p_start_time TEXT,
  p_limit INTEGER DEFAULT 11
)
RETURNS TABLE(slot_idx INTEGER, slot_date DATE, slot_time TEXT)
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_times TEXT[];
  v_len INTEGER;
  v_start_time TEXT := TRIM(COALESCE(p_start_time, ''));
  v_start_idx INTEGER := 0;
  v_day_offset INTEGER := 0;
  v_limit INTEGER := GREATEST(1, COALESCE(p_limit, 11));
  v_i INTEGER;
  v_abs INTEGER;
BEGIN
  IF p_start_date IS NULL THEN
    RETURN;
  END IF;

  SELECT COALESCE(ARRAY_AGG(DISTINCT TRIM(val) ORDER BY TRIM(val)), ARRAY[]::TEXT[])
  INTO v_times
  FROM jsonb_array_elements_text(COALESCE(p_horarios, '[]'::jsonb)) AS val
  WHERE TRIM(val) <> '';

  v_len := COALESCE(array_length(v_times, 1), 0);
  IF v_len = 0 THEN
    RETURN;
  END IF;

  v_start_idx := NULL;
  FOR v_i IN 1..v_len LOOP
    IF v_times[v_i] >= v_start_time THEN
      v_start_idx := v_i - 1;
      EXIT;
    END IF;
  END LOOP;

  IF v_start_idx IS NULL THEN
    v_start_idx := 0;
    v_day_offset := 1;
  END IF;

  FOR v_i IN 0..(v_limit - 1) LOOP
    v_abs := v_start_idx + v_i;
    slot_idx := v_i + 1;
    slot_date := p_start_date + (v_day_offset + (v_abs / v_len))::INTEGER;
    slot_time := v_times[(v_abs % v_len) + 1];
    RETURN NEXT;
  END LOOP;
END;
$$;

-- 3. Actualizar el motor unificado de evaluación de sorteos para evaluar Tripletas en su ventana exacta de 11 sorteos
CREATE OR REPLACE FUNCTION public.mhplay_evaluate_draw_cascade(
  p_product_id BIGINT,
  p_draw_date DATE,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS TABLE(winning_tickets_count INTEGER, total_payout NUMERIC)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_bet RECORD;
  v_req INTEGER;
  v_matched JSONB;
  v_hits INTEGER;
  v_remaining INTEGER;
  v_target_prod_id BIGINT;
  v_target_horarios JSONB;
  v_affected_tids BIGINT[] := ARRAY[]::BIGINT[];
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
  v_win_cnt INTEGER := 0;
  v_tot_pay NUMERIC := 0;
BEGIN
  -- 1) Evaluar jugadas directas del sorteo (Animalitos, Triples, Terminales o combo exacto)
  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = CASE
      WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
        THEN (a.numero_animal = RIGHT(p_winning_number, 2))
      ELSE (a.numero_animal = p_winning_number)
    END,
    monto_premio = CASE
      WHEN (
        CASE
          WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            THEN (a.numero_animal = RIGHT(p_winning_number, 2))
          ELSE (a.numero_animal = p_winning_number)
        END
      ) THEN a.premio_potencial
      ELSE 0
    END,
    aciertos_json = CASE
      WHEN (
        CASE
          WHEN COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            THEN (a.numero_animal = RIGHT(p_winning_number, 2))
          ELSE (a.numero_animal = p_winning_number)
        END
      ) THEN a.selecciones_json
      ELSE '[]'::jsonb
    END
  FROM public.tickets t, public.loterias_sorteos ls
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.id = a.ticket_id
    AND ls.id = a.producto_id
    AND t.estado NOT IN ('anulado', 'pagado')
    AND a.fecha_sorteo = p_draw_date
    AND a.hora_sorteo = p_draw_time
    AND (
      (a.producto_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') IN ('exacto', 'terminal_2d'))
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d')
    );

  SELECT COALESCE(ARRAY_AGG(DISTINCT a.ticket_id), ARRAY[]::BIGINT[])
  INTO v_affected_tids
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.estado NOT IN ('anulado', 'pagado')
    AND a.fecha_sorteo = p_draw_date
    AND a.hora_sorteo = p_draw_time
    AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
    AND (
      a.producto_id = p_product_id
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d')
    );

  -- 2) Evaluar jugadas Multi-Sorteo (Tripletas: ventana exacta de 11 sorteos consecutivos)
  FOR v_bet IN
    SELECT
      a.id AS apuesta_id,
      a.ticket_id,
      a.producto_id,
      a.fecha_sorteo,
      a.hora_sorteo,
      a.numero_animal,
      a.selecciones_json,
      a.premio_potencial,
      COALESCE(ls.producto_referencia_id, ls.id) AS ref_prod_id,
      COALESCE(ls.selecciones_por_jugada, tj.selecciones_por_jugada, 3) AS req_sel,
      COALESCE(ref.horarios_json, ls.horarios_json) AS ref_horarios
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND tj.modo_evaluacion = 'conjunto_sorteos_dia'
      AND COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
      AND a.fecha_sorteo BETWEEN (p_draw_date - INTERVAL '14 days')::DATE AND p_draw_date
      AND EXISTS (
        SELECT 1
        FROM public.mhplay_tripleta_window_slots(
          COALESCE(ref.horarios_json, ls.horarios_json),
          a.fecha_sorteo,
          a.hora_sorteo,
          11
        ) ws
        WHERE ws.slot_date = p_draw_date
          AND ws.slot_time = p_draw_time
      )
  LOOP
    v_req := GREATEST(1, v_bet.req_sel);
    v_target_prod_id := v_bet.ref_prod_id;
    v_target_horarios := v_bet.ref_horarios;

    SELECT COALESCE(jsonb_agg(sel_val), '[]'::jsonb)
    INTO v_matched
    FROM (
      SELECT DISTINCT sel_val
      FROM jsonb_array_elements_text(COALESCE(v_bet.selecciones_json, '[]'::jsonb)) AS sel_val
      WHERE EXISTS (
        SELECT 1
        FROM public.mhplay_tripleta_window_slots(
          v_target_horarios,
          v_bet.fecha_sorteo,
          v_bet.hora_sorteo,
          11
        ) ws
        JOIN public.resultados_sorteos rs
          ON rs.producto_id = v_target_prod_id
         AND rs.fecha_sorteo = ws.slot_date
         AND rs.hora_sorteo = ws.slot_time
        WHERE rs.numero_ganador = sel_val
      )
    ) sub;

    v_hits := COALESCE(jsonb_array_length(v_matched), 0);

    SELECT COUNT(*)
    INTO v_remaining
    FROM public.mhplay_tripleta_window_slots(
      v_target_horarios,
      v_bet.fecha_sorteo,
      v_bet.hora_sorteo,
      11
    ) ws
    WHERE NOT EXISTS (
      SELECT 1
      FROM public.resultados_sorteos rs
      WHERE rs.producto_id = v_target_prod_id
        AND rs.fecha_sorteo = ws.slot_date
        AND rs.hora_sorteo = ws.slot_time
    );

    IF v_hits >= v_req THEN
      UPDATE public.apuestas
      SET evaluado = TRUE, es_ganador = TRUE, monto_premio = v_bet.premio_potencial, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    ELSIF v_remaining < (v_req - v_hits) THEN
      UPDATE public.apuestas
      SET evaluado = TRUE, es_ganador = FALSE, monto_premio = 0, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    ELSE
      UPDATE public.apuestas
      SET evaluado = FALSE, es_ganador = FALSE, monto_premio = 0, aciertos_json = v_matched
      WHERE id = v_bet.apuesta_id;
    END IF;

    IF NOT (v_bet.ticket_id = ANY(v_affected_tids)) THEN
      v_affected_tids := array_append(v_affected_tids, v_bet.ticket_id);
    END IF;
  END LOOP;

  -- 3) Recalcular totales y estado de todos los tickets afectados
  IF COALESCE(array_length(v_affected_tids, 1), 0) > 0 THEN
    FOREACH v_tid IN ARRAY v_affected_tids LOOP
      SELECT
        COALESCE(SUM(monto_premio), 0),
        COUNT(*) FILTER (WHERE evaluado = FALSE)
      INTO v_prize, v_pending
      FROM public.apuestas
      WHERE ticket_id = v_tid;

      v_status := CASE
        WHEN v_prize > 0 THEN 'premiado'
        WHEN v_pending = 0 THEN 'no_premiado'
        ELSE 'pendiente'
      END;

      UPDATE public.tickets
      SET premio_total = ROUND(v_prize, 2), estado = v_status
      WHERE id = v_tid
        AND estado NOT IN ('anulado', 'pagado');
    END LOOP;
  END IF;

  -- Contar ganadores directos + tripletas/terminales ganadoras cuya ventana de 11 sorteos incluye este sorteo
  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_cnt, v_tot_pay
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
  WHERE t.estado <> 'anulado'
    AND a.es_ganador = TRUE
    AND (
      (
        a.producto_id = p_product_id
        AND a.fecha_sorteo = p_draw_date
        AND a.hora_sorteo = p_draw_time
        AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
      )
      OR (
        ls.producto_referencia_id = p_product_id
        AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
        AND a.fecha_sorteo = p_draw_date
        AND a.hora_sorteo = p_draw_time
      )
      OR (
        COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
        AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
        AND a.fecha_sorteo BETWEEN (p_draw_date - INTERVAL '14 days')::DATE AND p_draw_date
        AND p_winning_number = ANY(
          SELECT jsonb_array_elements_text(COALESCE(a.selecciones_json, '[]'::jsonb))
        )
        AND EXISTS (
          SELECT 1
          FROM public.mhplay_tripleta_window_slots(
            COALESCE(ref.horarios_json, ls.horarios_json),
            a.fecha_sorteo,
            a.hora_sorteo,
            11
          ) ws
          WHERE ws.slot_date = p_draw_date
            AND ws.slot_time = p_draw_time
        )
      )
    );

  RETURN QUERY SELECT COALESCE(v_win_cnt, 0), ROUND(COALESCE(v_tot_pay, 0), 2);
END;
$$;

-- 4. Actualizar protección de edición de resultados para incluir Tripletas activas en ventana de 11 sorteos
CREATE OR REPLACE FUNCTION public.mhplay_master_publish_or_edit_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT,
  p_origen TEXT DEFAULT 'manual',
  p_provider_id BIGINT DEFAULT NULL,
  p_raw_payload JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_spec JSONB;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_origen TEXT := CASE WHEN p_origen = 'api' THEN 'api' ELSE 'manual' END;
  v_existing public.sorteo_results;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_result_id BIGINT;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_prod FROM public.loterias_sorteos WHERE id = p_product_id;
  IF v_prod.id IS NULL THEN
    RAISE EXCEPTION 'Producto de lotería no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  IF p_draw_date !~ '^\d{4}-\d{2}-\d{2}$' THEN
    RAISE EXCEPTION 'Fecha de sorteo inválida.' USING ERRCODE = 'P0001';
  END IF;
  v_date := p_draw_date::DATE;

  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements_text(v_prod.horarios_json) h WHERE h = v_time) THEN
    RAISE EXCEPTION 'Horario "%" no pertenece a %.', v_time, v_prod.nombre USING ERRCODE = 'P0001';
  END IF;

  v_spec := public.mhplay_resolve_play_spec(v_prod, p_winning_number, NULL);
  IF NOT COALESCE((v_spec ->> 'valid')::BOOLEAN, FALSE) THEN
    RAISE EXCEPTION '%', COALESCE(v_spec ->> 'error', 'Número ganador inválido.') USING ERRCODE = 'P0001';
  END IF;
  v_num := v_spec ->> 'normalized';
  v_animal := v_spec ->> 'display_name';

  SELECT * INTO v_existing
  FROM public.sorteo_results
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  IF v_existing.id IS NOT NULL AND v_existing.numero_ganador <> v_num THEN
    IF EXISTS (
      SELECT 1
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.loterias_sorteos ref ON ref.id = COALESCE(ls.producto_referencia_id, ls.id)
      WHERE t.estado = 'pagado'
        AND (
          (
            a.producto_id = p_product_id
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
            AND COALESCE(tj.modo_evaluacion, 'exacto') <> 'conjunto_sorteos_dia'
          )
          OR (
            ls.producto_referencia_id = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d'
            AND a.fecha_sorteo = v_date
            AND a.hora_sorteo = v_time
          )
          OR (
            COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
            AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
            AND a.fecha_sorteo BETWEEN (v_date - INTERVAL '14 days')::DATE AND v_date
            AND EXISTS (
              SELECT 1
              FROM public.mhplay_tripleta_window_slots(
                COALESCE(ref.horarios_json, ls.horarios_json),
                a.fecha_sorteo,
                a.hora_sorteo,
                11
              ) ws
              WHERE ws.slot_date = v_date
                AND ws.slot_time = v_time
            )
          )
        )
    ) THEN
      RAISE EXCEPTION 'No es posible editar este resultado porque ya existen tickets pagados en taquilla para este sorteo.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal, 0, 0, v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador;

  SELECT c.winning_tickets_count, c.total_payout
  INTO v_win_count, v_total_payout
  FROM public.mhplay_evaluate_draw_cascade(p_product_id, v_date, v_time, v_num) c;

  UPDATE public.resultados_sorteos
  SET tickets_ganadores = v_win_count, total_premios = v_total_payout
  WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, provider_id, raw_payload,
    publicado_por_id, editado_por_id, editado_at
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    v_win_count, v_total_payout, v_origen, p_provider_id, p_raw_payload,
    v_me.id, CASE WHEN v_existing.id IS NOT NULL THEN v_me.id ELSE NULL END,
    CASE WHEN v_existing.id IS NOT NULL THEN NOW() ELSE NULL END
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios,
    origen = EXCLUDED.origen,
    provider_id = COALESCE(EXCLUDED.provider_id, public.sorteo_results.provider_id),
    raw_payload = COALESCE(EXCLUDED.raw_payload, public.sorteo_results.raw_payload),
    editado_por_id = v_me.id,
    editado_at = NOW()
  RETURNING id INTO v_result_id;

  RETURN jsonb_build_object(
    'edited', (v_existing.id IS NOT NULL),
    'result', (
      SELECT jsonb_build_object(
        'id', sr.id,
        'product_id', sr.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', sr.fecha_sorteo::text,
        'draw_time', sr.hora_sorteo,
        'winning_number', sr.numero_ganador,
        'winning_animal', sr.animal_ganador,
        'winning_tickets_count', sr.tickets_ganadores,
        'total_payout', sr.total_premios::float8,
        'origen', sr.origen,
        'provider_id', sr.provider_id,
        'provider_name', (SELECT nombre FROM public.api_providers WHERE id = sr.provider_id),
        'published_by_name', v_me.nombre,
        'editado_by_name', (SELECT nombre FROM public.usuarios WHERE id = sr.editado_por_id),
        'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
        'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.sorteo_results sr WHERE sr.id = v_result_id
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;
