-- ============================================================================
-- MHplay — Migración 031: Optimización de Egress (Plan Gratuito Supabase)
-- ============================================================================
-- 1) Elimina SELECT * en consultas de resultados, sorteos y reportes (evita
--    leer raw_payload u otras columnas pesadas innecesarias).
-- 2) Aplica filtros obligatorios por fecha (hoy / ventana máxima de 7 días)
--    cuando no se especifica rango o cuando el rango excede 7 días.
-- 3) Agrega paginación real (p_limit / p_offset) con topes seguros en
--    tickets, sorteos y resultados para reducir el Egress al mínimo.
-- ============================================================================

-- Índices de apoyo para filtros por fecha y paginación rápida
CREATE INDEX IF NOT EXISTS idx_tickets_created_at_desc ON public.tickets (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_resultados_sorteos_fecha_hora ON public.resultados_sorteos (fecha_sorteo DESC, hora_sorteo DESC);
CREATE INDEX IF NOT EXISTS idx_sorteo_results_fecha_hora ON public.sorteo_results (fecha_sorteo DESC, hora_sorteo DESC);

-- 1. Resultados Máster: sin SELECT *, sin raw_payload, fecha máx 7 días + paginación
DROP FUNCTION IF EXISTS public.mhplay_master_get_sorteo_results(TEXT, BIGINT, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.mhplay_master_get_sorteo_results(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION public.mhplay_master_get_sorteo_results(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_limit INTEGER DEFAULT 250,
  p_offset INTEGER DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_to DATE := CASE
    WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_today
  END;
  v_from DATE := CASE
    WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_to - 6
  END;
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 250), 1), 500);
  v_offset INTEGER := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  -- Ventana máxima de 7 días para proteger Egress
  v_from := GREATEST(v_from, v_to - 6);

  RETURN jsonb_build_object(
    'results', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', sr.id,
          'product_id', sr.producto_id,
          'product_name', ls.nombre,
          'product_code', ls.codigo,
          'draw_date', sr.fecha_sorteo::text,
          'draw_time', sr.hora_sorteo,
          'winning_number', sr.numero_ganador,
          'winning_animal', sr.animal_ganador,
          'winning_tickets_count', sr.tickets_ganadores,
          'total_payout', sr.total_premios::float8,
          'origen', sr.origen,
          'conciliacion_estado', sr.conciliacion_estado,
          'fuente_secundaria', sr.fuente_secundaria,
          'numero_secundario', sr.numero_secundario,
          'provider_id', sr.provider_id,
          'provider_name', ap.nombre,
          'published_by_name', COALESCE(pub.nombre, 'Sistema API'),
          'editado_by_name', ed.nombre,
          'editado_at', CASE WHEN sr.editado_at IS NOT NULL THEN to_char(sr.editado_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
          'created_at', to_char(sr.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY sr.fecha_sorteo DESC, sr.hora_sorteo DESC, sr.id DESC
      )
      FROM (
        SELECT
          s.id,
          s.producto_id,
          s.fecha_sorteo,
          s.hora_sorteo,
          s.numero_ganador,
          s.animal_ganador,
          s.tickets_ganadores,
          s.total_premios,
          s.origen,
          s.conciliacion_estado,
          s.fuente_secundaria,
          s.numero_secundario,
          s.provider_id,
          s.publicado_por_id,
          s.editado_por_id,
          s.editado_at,
          s.created_at
        FROM public.sorteo_results s
        WHERE s.fecha_sorteo >= v_from
          AND s.fecha_sorteo <= v_to
          AND (COALESCE(p_product_id, 0) = 0 OR s.producto_id = p_product_id)
        ORDER BY s.fecha_sorteo DESC, s.hora_sorteo DESC, s.id DESC
        LIMIT v_limit
        OFFSET v_offset
      ) sr
      JOIN public.loterias_sorteos ls ON ls.id = sr.producto_id
      LEFT JOIN public.api_providers ap ON ap.id = sr.provider_id
      LEFT JOIN public.usuarios pub ON pub.id = sr.publicado_por_id
      LEFT JOIN public.usuarios ed ON ed.id = sr.editado_por_id
    ), '[]'::jsonb)
  );
END;
$$;

-- 2. Sorteos / Resultados públicos: columnas explícitas, hoy / máx 7 días + paginación
DROP FUNCTION IF EXISTS public.mhplay_get_draws(TEXT, BIGINT, TEXT, TEXT);
DROP FUNCTION IF EXISTS public.mhplay_get_draws(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION public.mhplay_get_draws(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_limit INTEGER DEFAULT 250,
  p_offset INTEGER DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_date DATE := CASE WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE ELSE NULL END;
  v_to DATE := CASE
    WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_today
  END;
  v_from DATE := CASE
    WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE
    WHEN v_date IS NOT NULL THEN v_date
    ELSE v_to
  END;
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 250), 1), 500);
  v_offset INTEGER := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  -- Ventana máxima de 7 días para proteger Egress
  v_from := GREATEST(v_from, v_to - 6);

  RETURN jsonb_build_object(
    'draws', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', r.id,
          'product_id', r.producto_id,
          'product_name', r.product_name,
          'product_code', r.product_code,
          'draw_date', r.fecha_sorteo::text,
          'draw_time', r.hora_sorteo,
          'winning_number', r.numero_ganador,
          'winning_animal', r.animal_ganador,
          'winning_tickets_count', r.tickets_ganadores,
          'total_payout', r.total_premios::float8,
          'published_by_name', r.published_by_name,
          'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY r.fecha_sorteo DESC, r.hora_sorteo DESC, r.id DESC
      )
      FROM (
        SELECT
          rs.id,
          rs.producto_id,
          rs.fecha_sorteo,
          rs.hora_sorteo,
          rs.numero_ganador,
          rs.animal_ganador,
          rs.tickets_ganadores,
          rs.total_premios,
          rs.created_at,
          ls.nombre AS product_name,
          ls.codigo AS product_code,
          u.nombre AS published_by_name
        FROM public.resultados_sorteos rs
        JOIN public.loterias_sorteos ls ON ls.id = rs.producto_id
        JOIN public.usuarios u ON u.id = rs.publicado_por_id
        WHERE rs.fecha_sorteo >= v_from
          AND rs.fecha_sorteo <= v_to
          AND (COALESCE(p_product_id, 0) = 0 OR rs.producto_id = p_product_id)
        ORDER BY rs.fecha_sorteo DESC, rs.hora_sorteo DESC, rs.id DESC
        LIMIT v_limit
        OFFSET v_offset
      ) r
    ), '[]'::jsonb)
  );
END;
$$;

-- 3. Consulta de Tickets: rango obligatorio (hoy o máx 7 días) + paginación
DROP FUNCTION IF EXISTS public.mhplay_get_tickets(TEXT, TEXT, TEXT, BIGINT, TEXT);
DROP FUNCTION IF EXISTS public.mhplay_get_tickets(TEXT, TEXT, TEXT, BIGINT, TEXT, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION public.mhplay_get_tickets(
  p_status TEXT DEFAULT 'all',
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_agency_id BIGINT DEFAULT 0,
  p_search TEXT DEFAULT '',
  p_limit INTEGER DEFAULT 100,
  p_offset INTEGER DEFAULT 0
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_to - 6 END;
  v_q TEXT := TRIM(COALESCE(p_search, ''));
  v_limit INTEGER := LEAST(GREATEST(COALESCE(p_limit, 100), 1), 300);
  v_offset INTEGER := GREATEST(COALESCE(p_offset, 0), 0);
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  -- Ventana máxima de 7 días para evitar escaneos completos en Plan Gratuito
  v_from := GREATEST(v_from, v_to - 6);

  RETURN jsonb_build_object(
    'tickets', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_ticket(t.id) ORDER BY t.id DESC)
      FROM (
        SELECT t.id
        FROM public.tickets t
        JOIN public.usuarios ag ON ag.id = t.agencia_id
        WHERE public.mhplay_in_subtree(v_me.id, t.agencia_id)
          AND (
            CASE
              WHEN p_status = 'vendidos' THEN t.estado <> 'anulado'
              WHEN p_status IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado') THEN t.estado = p_status
              ELSE TRUE
            END
          )
          AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
          AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
          AND (COALESCE(p_agency_id, 0) = 0 OR t.agencia_id = p_agency_id)
          AND (v_q = '' OR t.serial ILIKE '%' || v_q || '%' OR t.codigo_verificacion ILIKE '%' || v_q || '%' OR ag.nombre ILIKE '%' || v_q || '%')
        ORDER BY t.id DESC
        LIMIT v_limit
        OFFSET v_offset
      ) t
    ), '[]'::jsonb),
    'limit', v_limit,
    'offset', v_offset
  );
END;
$$;

-- 4. Reporte de Ventas / Cuadres: sin SELECT *, ventana máxima de 7 días
CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_to END;
  v_summary JSONB;
  v_by_node JSONB;
  v_by_product JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN public.mhplay_maestra_sales_report(p_from, p_to, 0);
  END IF;

  IF v_from > v_to THEN
    v_from := v_to;
  END IF;
  v_from := GREATEST(v_from, v_to - 6);

  WITH scoped_tickets AS (
    SELECT
      t.id,
      t.agencia_id,
      t.estado,
      t.monto_total,
      t.premio_total,
      ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  )
  SELECT jsonb_build_object(
    'tickets_sold', COUNT(*) FILTER (WHERE estado <> 'anulado'),
    'tickets_pending', COUNT(*) FILTER (WHERE estado = 'pendiente'),
    'tickets_won', COUNT(*) FILTER (WHERE estado IN ('premiado', 'pagado')),
    'tickets_paid', COUNT(*) FILTER (WHERE estado = 'pagado'),
    'tickets_voided', COUNT(*) FILTER (WHERE estado = 'anulado'),
    'gross_sales', ROUND(COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'total_commission', ROUND(COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_generated', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0), 2)::float8,
    'prizes_paid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'pagado'), 0), 2)::float8,
    'prizes_unpaid', ROUND(COALESCE(SUM(premio_total) FILTER (WHERE estado = 'premiado'), 0), 2)::float8,
    'net_profit', ROUND(
      COALESCE(SUM(monto_total) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(monto_total * agency_commission / 100.0) FILTER (WHERE estado <> 'anulado'), 0)
      - COALESCE(SUM(premio_total) FILTER (WHERE estado <> 'anulado'), 0),
      2
    )::float8
  ) INTO v_summary FROM scoped_tickets;

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'node_id', u.id,
      'code', u.codigo,
      'name', u.nombre,
      'role', u.rol,
      'commission_pct', u.comision_pct::float8,
      'razon_social', u.razon_social,
      'rif', u.rif,
      'direccion_fiscal', u.direccion_fiscal,
      'telefono_contacto', u.telefono_contacto,
      'tickets_sold', stats.tickets_sold,
      'tickets_pending', stats.tickets_pending,
      'tickets_won', stats.tickets_won,
      'tickets_paid', stats.tickets_paid,
      'tickets_voided', stats.tickets_voided,
      'gross_sales', stats.gross_sales::float8,
      'commission_amount', ROUND(stats.gross_sales * u.comision_pct / 100.0, 2)::float8,
      'prizes_generated', stats.prizes_generated::float8,
      'prizes_paid', stats.prizes_paid::float8,
      'prizes_unpaid', stats.prizes_unpaid::float8,
      'net_balance', ROUND(stats.gross_sales - (stats.gross_sales * u.comision_pct / 100.0) - stats.prizes_generated, 2)::float8
    )
    ORDER BY u.id ASC
  ), '[]'::jsonb)
  INTO v_by_node
  FROM public.usuarios u
  CROSS JOIN LATERAL (
    SELECT
      COUNT(*) FILTER (WHERE t.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE t.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE t.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE t.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE t.estado = 'anulado') AS tickets_voided,
      ROUND(COALESCE(SUM(t.monto_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado <> 'anulado'), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'pagado'), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(t.premio_total) FILTER (WHERE t.estado = 'premiado'), 0), 2) AS prizes_unpaid
    FROM public.tickets t
    WHERE public.mhplay_in_subtree(u.id, t.agencia_id)
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) stats
  WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
    AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, u.id));

  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'product_id', ls.id,
      'code', ls.codigo,
      'name', ls.nombre,
      'game_type_code', COALESCE(tj.codigo, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
      'game_type_name', COALESCE(tj.nombre, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
      'plays_count', COALESCE(ps.plays_count, 0),
      'gross_sales', ROUND(COALESCE(ps.gross_sales, 0), 2)::float8,
      'prizes_generated', ROUND(COALESCE(ps.prizes_generated, 0), 2)::float8,
      'net_balance', ROUND(COALESCE(ps.gross_sales, 0) - COALESCE(ps.prizes_generated, 0), 2)::float8
    )
    ORDER BY COALESCE(ps.gross_sales, 0) DESC, ls.id ASC
  ), '[]'::jsonb)
  INTO v_by_product
  FROM public.loterias_sorteos ls
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  LEFT JOIN LATERAL (
    SELECT
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE a.producto_id = ls.id
      AND t.estado <> 'anulado'
      AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR public.mhplay_in_subtree(v_me.id, t.agencia_id))
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE >= v_from
      AND (t.created_at AT TIME ZONE 'America/Caracas')::DATE <= v_to
  ) ps ON TRUE;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.mhplay_master_get_sorteo_results(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_draws(TEXT, BIGINT, TEXT, TEXT, INTEGER, INTEGER) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_tickets(TEXT, TEXT, TEXT, BIGINT, TEXT, INTEGER, INTEGER) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.mhplay_get_reports(TEXT, TEXT) TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
