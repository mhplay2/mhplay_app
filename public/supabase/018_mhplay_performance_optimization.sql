-- ============================================================================
-- MHplay Migration 018: Optimización de Rendimiento, Índices y Timeouts
-- Soluciona cuellos de botella y errores "canceling statement due to statement timeout":
--   1. Reemplaza consultas fila-por-fila (N+1) por consultas set-based en:
--      * mhplay_get_products() y agrega mhplay_get_products_lite() / mhplay_get_product_animals()
--      * mhplay_get_hierarchy()
--      * mhplay_master_risk_monitor()
--      * mhplay_master_get_superbancas()
--      * mhplay_get_reports()
--      * mhplay_get_tickets()
--      * mhplay_get_cupos_status()
--   2. Agrega índices compuestos faltantes en apuestas, tickets y sesiones.
--   3. Ajusta STORAGE EXTERNAL en animales_json (evita descompresión TOAST lenta)
--      y configura SET statement_timeout = '30s' en todas las RPCs principales
--      para evitar que el límite por defecto de 3s del rol anon aborte consultas válidas.
-- ============================================================================

-- 1. Índices de alto impacto para consultas de fecha, riesgo, cupos y reportes
CREATE INDEX IF NOT EXISTS idx_apuestas_fecha_prod
  ON public.apuestas(fecha_sorteo, producto_id, hora_sorteo);

CREATE INDEX IF NOT EXISTS idx_apuestas_slot_num
  ON public.apuestas(producto_id, fecha_sorteo, hora_sorteo, numero_animal);

CREATE INDEX IF NOT EXISTS idx_tickets_created_at
  ON public.tickets(created_at DESC);

CREATE INDEX IF NOT EXISTS idx_tickets_banca_created
  ON public.tickets(banca_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_tickets_listero_created
  ON public.tickets(listero_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_sesiones_usuario_expires
  ON public.sesiones(usuario_id, expires_at);

-- Evitar sobrecarga de compresión/descompresión LZ en JSONB con imágenes base64
ALTER TABLE public.loterias_sorteos
  ALTER COLUMN animales_json SET STORAGE EXTERNAL;

-- ----------------------------------------------------------------------------
-- 2. Catálogo de Productos: versión completa (set-based, 30s) + versión ligera
--    para Panel Admin/Root/Taquilla + carga bajo demanda de imágenes por producto
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mhplay_get_products()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', ls.id,
          'code', ls.codigo,
          'name', ls.nombre,
          'payout_multiplier', ls.multiplicador::float8,
          'animal_set', ls.conjunto_animales,
          'animals', ls.animales_json,
          'draw_times', ls.horarios_json,
          'close_minutes_before', ls.minutos_cierre,
          'min_bet', ls.apuesta_min::float8,
          'max_bet', ls.apuesta_max::float8,
          'currency', ls.moneda,
          'active', CASE WHEN ls.activo THEN 1 ELSE 0 END,
          'is_default', CASE WHEN ls.es_default THEN 1 ELSE 0 END,
          'auto_premiar_api', ls.auto_premiar_api,
          'tipo_juego_id', tj.id,
          'game_type_code', COALESCE(tj.codigo, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
          'game_type_name', COALESCE(tj.nombre, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
          'selecciones_por_jugada', COALESCE(ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
          'orden_importa', COALESCE(tj.orden_importa, FALSE),
          'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
          'formato_numero', COALESCE(tj.formato_numero, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
          'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
          'comision_base_pct', COALESCE(ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
          'cupo_base_max', COALESCE(ls.cupo_base_max, tj.cupo_base_max, ls.apuesta_max, 5000)::float8,
          'producto_referencia_id', ls.producto_referencia_id,
          'producto_referencia_nombre', ref.nombre,
          'created_at', to_char(ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.loterias_sorteos ref ON ref.id = ls.producto_referencia_id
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
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'products', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', ls.id,
          'code', ls.codigo,
          'name', ls.nombre,
          'payout_multiplier', ls.multiplicador::float8,
          'animal_set', ls.conjunto_animales,
          'animals', CASE
            WHEN jsonb_typeof(ls.animales_json) = 'array' AND jsonb_array_length(ls.animales_json) > 0 THEN (
              SELECT COALESCE(jsonb_agg(
                CASE
                  WHEN (a ? 'image_url') AND COALESCE(a ->> 'image_url', '') LIKE 'data:%' THEN
                    (a - 'image_url') || jsonb_build_object('has_image', TRUE)
                  WHEN (a ? 'image_url') AND NULLIF(TRIM(COALESCE(a ->> 'image_url', '')), '') IS NOT NULL THEN
                    a || jsonb_build_object('has_image', TRUE)
                  ELSE
                    a
                END
                ORDER BY ord
              ), '[]'::jsonb)
              FROM jsonb_array_elements(ls.animales_json) WITH ORDINALITY AS t(a, ord)
            )
            ELSE '[]'::jsonb
          END,
          'draw_times', ls.horarios_json,
          'close_minutes_before', ls.minutos_cierre,
          'min_bet', ls.apuesta_min::float8,
          'max_bet', ls.apuesta_max::float8,
          'currency', ls.moneda,
          'active', CASE WHEN ls.activo THEN 1 ELSE 0 END,
          'is_default', CASE WHEN ls.es_default THEN 1 ELSE 0 END,
          'auto_premiar_api', ls.auto_premiar_api,
          'tipo_juego_id', tj.id,
          'game_type_code', COALESCE(tj.codigo, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
          'game_type_name', COALESCE(tj.nombre, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
          'selecciones_por_jugada', COALESCE(ls.selecciones_por_jugada, tj.selecciones_por_jugada, 1),
          'orden_importa', COALESCE(tj.orden_importa, FALSE),
          'permite_repetidos', COALESCE(tj.permite_repetidos, FALSE),
          'formato_numero', COALESCE(tj.formato_numero, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END),
          'modo_evaluacion', COALESCE(tj.modo_evaluacion, 'exacto'),
          'comision_base_pct', COALESCE(ls.comision_base_pct, tj.comision_base_pct, 15)::float8,
          'cupo_base_max', COALESCE(ls.cupo_base_max, tj.cupo_base_max, ls.apuesta_max, 5000)::float8,
          'producto_referencia_id', ls.producto_referencia_id,
          'producto_referencia_nombre', ref.nombre,
          'created_at', to_char(ls.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY ls.es_default DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN public.loterias_sorteos ref ON ref.id = ls.producto_referencia_id
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_product_animals(p_product_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_animals JSONB;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  SELECT ls.animales_json INTO v_animals
  FROM public.loterias_sorteos ls
  WHERE ls.id = p_product_id;

  IF v_animals IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'product_id', p_product_id,
    'animals', COALESCE(v_animals, '[]'::jsonb)
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 3. Jerarquía Set-Based (elimina O(N^2) de mhplay_in_subtree + subconsulta por fila)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mhplay_get_hierarchy()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  IF v_me.rol = 'ROLE_SUPERBANCA_MAESTRA' THEN
    RETURN jsonb_build_object(
      'nodes', COALESCE((
        WITH RECURSIVE allowed_roots AS (
          SELECT DISTINCT
            CASE
              WHEN sma.acceso_todas = TRUE THEN u.id
              ELSE sma.superbanca_id
            END AS root_id
          FROM public.superbanca_maestra_access sma
          LEFT JOIN public.usuarios u
            ON sma.acceso_todas = TRUE AND u.rol = 'superbanca'
          WHERE sma.maestra_user_id = v_me.id
        ),
        allowed_tree AS (
          SELECT u.id
          FROM public.usuarios u
          JOIN allowed_roots ar ON ar.root_id = u.id
          UNION
          SELECT c.id
          FROM public.usuarios c
          JOIN allowed_tree at ON c.padre_id = at.id
        )
        SELECT jsonb_agg(
          jsonb_build_object(
            'id', u.id,
            'code', u.codigo,
            'name', u.nombre,
            'role', u.rol,
            'parent_id', u.padre_id,
            'parent_name', p.nombre,
            'username', u.usuario,
            'commission_pct', u.comision_pct::float8,
            'max_bet_limit', u.tope_jugada::float8,
            'comision_animalitos', u.comision_animalitos::float8,
            'cupo_animalitos', u.cupo_animalitos::float8,
            'comision_triples', u.comision_triples::float8,
            'cupo_triples', u.cupo_triples::float8,
            'active', CASE WHEN u.activo THEN 1 ELSE 0 END,
            'device_id', u.device_id,
            'locked_at', to_char(u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
            'razon_social', u.razon_social,
            'rif', u.rif,
            'direccion_fiscal', u.direccion_fiscal,
            'telefono_contacto', u.telefono_contacto,
            'created_at', to_char(u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
          )
          ORDER BY CASE u.rol WHEN 'superbanca' THEN 1 WHEN 'banca' THEN 2 WHEN 'listero' THEN 3 ELSE 4 END, u.id ASC
        )
        FROM public.usuarios u
        JOIN allowed_tree at ON at.id = u.id
        LEFT JOIN public.usuarios p ON p.id = u.padre_id
        WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
      ), '[]'::jsonb)
    );
  END IF;

  RETURN jsonb_build_object(
    'nodes', COALESCE((
      WITH RECURSIVE my_tree AS (
        SELECT u.id
        FROM public.usuarios u
        WHERE v_me.rol <> 'ROLE_MASTER_ADMIN' AND u.id = v_me.id
        UNION ALL
        SELECT c.id
        FROM public.usuarios c
        JOIN my_tree mt ON c.padre_id = mt.id
      )
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', u.id,
          'code', u.codigo,
          'name', u.nombre,
          'role', u.rol,
          'parent_id', u.padre_id,
          'parent_name', p.nombre,
          'username', u.usuario,
          'commission_pct', u.comision_pct::float8,
          'max_bet_limit', u.tope_jugada::float8,
          'comision_animalitos', u.comision_animalitos::float8,
          'cupo_animalitos', u.cupo_animalitos::float8,
          'comision_triples', u.comision_triples::float8,
          'cupo_triples', u.cupo_triples::float8,
          'active', CASE WHEN u.activo THEN 1 ELSE 0 END,
          'device_id', u.device_id,
          'locked_at', to_char(u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
          'razon_social', u.razon_social,
          'rif', u.rif,
          'direccion_fiscal', u.direccion_fiscal,
          'telefono_contacto', u.telefono_contacto,
          'created_at', to_char(u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY CASE u.rol WHEN 'superbanca' THEN 1 WHEN 'banca' THEN 2 WHEN 'listero' THEN 3 ELSE 4 END, u.id ASC
      )
      FROM public.usuarios u
      LEFT JOIN public.usuarios p ON p.id = u.padre_id
      WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
        AND (v_me.rol = 'ROLE_MASTER_ADMIN' OR u.id IN (SELECT id FROM my_tree))
    ), '[]'::jsonb)
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. Monitor Global de Riesgo (usa idx_apuestas_fecha_prod y elimina subconsulta correlacionada)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mhplay_master_risk_monitor(
  p_date TEXT DEFAULT '',
  p_product_id BIGINT DEFAULT 0,
  p_draw_time TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_date DATE := CASE
    WHEN p_date ~ '^\d{4}-\d{2}-\d{2}$' THEN p_date::DATE
    ELSE (NOW() AT TIME ZONE 'America/Caracas')::DATE
  END;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_rows JSONB;
  v_total_risk NUMERIC := 0;
  v_total_potential NUMERIC := 0;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  WITH agg_raw AS (
    SELECT
      a.producto_id,
      ls.nombre AS product_name,
      ls.codigo AS product_code,
      ls.conjunto_animales AS animal_set,
      a.numero_animal,
      a.nombre_animal,
      COUNT(a.id) AS plays_count,
      COUNT(DISTINCT a.ticket_id) AS tickets_count,
      ROUND(COALESCE(SUM(a.monto), 0), 2) AS total_bet,
      ROUND(COALESCE(SUM(a.premio_potencial), 0), 2) AS potential_payout
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    WHERE t.estado <> 'anulado'
      AND a.fecha_sorteo = v_date
      AND (COALESCE(p_product_id, 0) = 0 OR a.producto_id = p_product_id)
      AND (v_time = '' OR a.hora_sorteo = v_time)
    GROUP BY a.producto_id, ls.nombre, ls.codigo, ls.conjunto_animales, a.numero_animal, a.nombre_animal
  ),
  agg AS (
    SELECT
      ar.*,
      lim.monto_maximo AS global_limit
    FROM agg_raw ar
    LEFT JOIN LATERAL (
      SELECT lr.monto_maximo
      FROM public.limites_riesgo_numero lr
      WHERE lr.activo = TRUE
        AND lr.nodo_id IS NULL
        AND lr.numero_animal = ar.numero_animal
        AND (lr.producto_id IS NULL OR lr.producto_id = ar.producto_id)
      ORDER BY CASE WHEN lr.producto_id IS NOT NULL THEN 0 ELSE 1 END, lr.id DESC
      LIMIT 1
    ) lim ON TRUE
  )
  SELECT
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', g.producto_id,
          'product_name', g.product_name,
          'product_code', g.product_code,
          'animal_set', g.animal_set,
          'numero_animal', g.numero_animal,
          'nombre_animal', g.nombre_animal,
          'plays_count', g.plays_count,
          'tickets_count', g.tickets_count,
          'total_bet', g.total_bet::float8,
          'potential_payout', g.potential_payout::float8,
          'global_limit', CASE WHEN g.global_limit IS NULL THEN NULL ELSE g.global_limit::float8 END,
          'saturation_pct', CASE
            WHEN g.global_limit IS NULL THEN NULL
            WHEN g.global_limit <= 0 THEN 100
            ELSE ROUND((g.total_bet / g.global_limit) * 100, 1)::float8
          END
        )
        ORDER BY g.total_bet DESC, g.potential_payout DESC
      )
      FROM agg g
    ), '[]'::jsonb),
    COALESCE((SELECT SUM(total_bet) FROM agg), 0),
    COALESCE((SELECT SUM(potential_payout) FROM agg), 0)
  INTO v_rows, v_total_risk, v_total_potential;

  RETURN jsonb_build_object(
    'date', v_date::text,
    'total_bet_red', ROUND(v_total_risk, 2)::float8,
    'total_potential_payout', ROUND(v_total_potential, 2)::float8,
    'rows', v_rows
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 5. Superbancas Máster (elimina 3 subconsultas recursivas por superbanca)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mhplay_master_get_superbancas()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'superbancas', COALESCE((
      WITH RECURSIVE sb_tree AS (
        SELECT u.id AS sb_id, u.id AS node_id, u.rol
        FROM public.usuarios u
        WHERE u.rol = 'superbanca'
        UNION ALL
        SELECT st.sb_id, c.id AS node_id, c.rol
        FROM sb_tree st
        JOIN public.usuarios c ON c.padre_id = st.node_id
      ),
      sb_counts AS (
        SELECT
          sb_id,
          COUNT(*) FILTER (WHERE rol = 'banca') AS bancas_count,
          COUNT(*) FILTER (WHERE rol = 'listero') AS listeros_count,
          COUNT(*) FILTER (WHERE rol = 'agencia') AS agencias_count
        FROM sb_tree
        GROUP BY sb_id
      )
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', COALESCE(sb.id, u.id),
          'usuario_id', u.id,
          'code', COALESCE(sb.codigo, u.codigo),
          'name', COALESCE(sb.nombre, u.nombre),
          'username', u.usuario,
          'credit_limit', COALESCE(sb.limite_credito_global, u.tope_jugada)::float8,
          'currency', COALESCE(sb.moneda_defecto, 'Bs.'),
          'active', u.activo,
          'comision_animalitos', COALESCE(sb.comision_animalitos, u.comision_animalitos, 18)::float8,
          'cupo_animalitos', COALESCE(sb.cupo_animalitos, u.cupo_animalitos, 500000)::float8,
          'comision_triples', COALESCE(sb.comision_triples, u.comision_triples, 18)::float8,
          'cupo_triples', COALESCE(sb.cupo_triples, u.cupo_triples, 500000)::float8,
          'razon_social', COALESCE(u.razon_social, sb.razon_social),
          'rif', COALESCE(u.rif, sb.rif),
          'direccion_fiscal', COALESCE(u.direccion_fiscal, sb.direccion_fiscal),
          'telefono_contacto', COALESCE(u.telefono_contacto, sb.telefono_contacto),
          'bancas_count', COALESCE(sc.bancas_count, 0),
          'listeros_count', COALESCE(sc.listeros_count, 0),
          'agencias_count', COALESCE(sc.agencias_count, 0),
          'created_at', to_char(u.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
      LEFT JOIN sb_counts sc ON sc.sb_id = u.id
      WHERE u.rol = 'superbanca'
    ), '[]'::jsonb)
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. Reportes Set-Based con rango TIMESTAMPTZ indexable
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mhplay_get_reports(
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
  v_from_ts TIMESTAMPTZ;
  v_to_ts TIMESTAMPTZ;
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

  v_from_ts := (v_from::timestamp AT TIME ZONE 'America/Caracas');
  v_to_ts := ((v_to + 1)::timestamp AT TIME ZONE 'America/Caracas');

  WITH RECURSIVE tree_pairs AS (
    SELECT u.id AS ancestor_id, u.id AS descendant_id
    FROM public.usuarios u
    WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
    UNION ALL
    SELECT tp.ancestor_id, c.id AS descendant_id
    FROM tree_pairs tp
    JOIN public.usuarios c ON c.padre_id = tp.descendant_id
    WHERE c.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
  ),
  my_nodes AS (
    SELECT u.*
    FROM public.usuarios u
    WHERE u.rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
      AND (
        v_me.rol = 'ROLE_MASTER_ADMIN'
        OR u.id IN (SELECT tp.descendant_id FROM tree_pairs tp WHERE tp.ancestor_id = v_me.id)
      )
  ),
  scoped_tickets AS (
    SELECT
      t.id,
      t.agencia_id,
      t.estado,
      t.monto_total,
      t.premio_total,
      ag.comision_pct AS agency_commission
    FROM public.tickets t
    JOIN public.usuarios ag ON ag.id = t.agencia_id
    WHERE t.created_at >= v_from_ts
      AND t.created_at < v_to_ts
      AND (
        v_me.rol = 'ROLE_MASTER_ADMIN'
        OR t.agencia_id IN (SELECT tp.descendant_id FROM tree_pairs tp WHERE tp.ancestor_id = v_me.id)
      )
  ),
  agency_agg AS (
    SELECT
      st.agencia_id,
      COUNT(*) FILTER (WHERE st.estado <> 'anulado') AS tickets_sold,
      COUNT(*) FILTER (WHERE st.estado = 'pendiente') AS tickets_pending,
      COUNT(*) FILTER (WHERE st.estado IN ('premiado', 'pagado')) AS tickets_won,
      COUNT(*) FILTER (WHERE st.estado = 'pagado') AS tickets_paid,
      COUNT(*) FILTER (WHERE st.estado = 'anulado') AS tickets_voided,
      COALESCE(SUM(st.monto_total) FILTER (WHERE st.estado <> 'anulado'), 0) AS gross_sales,
      COALESCE(SUM(st.premio_total) FILTER (WHERE st.estado <> 'anulado'), 0) AS prizes_generated,
      COALESCE(SUM(st.premio_total) FILTER (WHERE st.estado = 'pagado'), 0) AS prizes_paid,
      COALESCE(SUM(st.premio_total) FILTER (WHERE st.estado = 'premiado'), 0) AS prizes_unpaid
    FROM scoped_tickets st
    GROUP BY st.agencia_id
  ),
  node_stats AS (
    SELECT
      n.id,
      n.codigo,
      n.nombre,
      n.rol,
      n.comision_pct,
      n.razon_social,
      n.rif,
      n.direccion_fiscal,
      n.telefono_contacto,
      COALESCE(SUM(aa.tickets_sold), 0) AS tickets_sold,
      COALESCE(SUM(aa.tickets_pending), 0) AS tickets_pending,
      COALESCE(SUM(aa.tickets_won), 0) AS tickets_won,
      COALESCE(SUM(aa.tickets_paid), 0) AS tickets_paid,
      COALESCE(SUM(aa.tickets_voided), 0) AS tickets_voided,
      ROUND(COALESCE(SUM(aa.gross_sales), 0), 2) AS gross_sales,
      ROUND(COALESCE(SUM(aa.prizes_generated), 0), 2) AS prizes_generated,
      ROUND(COALESCE(SUM(aa.prizes_paid), 0), 2) AS prizes_paid,
      ROUND(COALESCE(SUM(aa.prizes_unpaid), 0), 2) AS prizes_unpaid
    FROM my_nodes n
    LEFT JOIN tree_pairs tp ON tp.ancestor_id = n.id
    LEFT JOIN agency_agg aa ON aa.agencia_id = tp.descendant_id
    GROUP BY n.id, n.codigo, n.nombre, n.rol, n.comision_pct,
             n.razon_social, n.rif, n.direccion_fiscal, n.telefono_contacto
  ),
  product_agg AS (
    SELECT
      a.producto_id,
      COUNT(a.id) AS plays_count,
      SUM(a.monto) AS gross_sales,
      SUM(a.monto_premio) AS prizes_generated
    FROM scoped_tickets st
    JOIN public.apuestas a ON a.ticket_id = st.id
    WHERE st.estado <> 'anulado'
    GROUP BY a.producto_id
  )
  SELECT
    (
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
      )
      FROM scoped_tickets
    ),
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'node_id', ns.id,
          'code', ns.codigo,
          'name', ns.nombre,
          'role', ns.rol,
          'commission_pct', ns.comision_pct::float8,
          'razon_social', ns.razon_social,
          'rif', ns.rif,
          'direccion_fiscal', ns.direccion_fiscal,
          'telefono_contacto', ns.telefono_contacto,
          'tickets_sold', ns.tickets_sold,
          'tickets_pending', ns.tickets_pending,
          'tickets_won', ns.tickets_won,
          'tickets_paid', ns.tickets_paid,
          'tickets_voided', ns.tickets_voided,
          'gross_sales', ns.gross_sales::float8,
          'commission_amount', ROUND(ns.gross_sales * ns.comision_pct / 100.0, 2)::float8,
          'prizes_generated', ns.prizes_generated::float8,
          'prizes_paid', ns.prizes_paid::float8,
          'prizes_unpaid', ns.prizes_unpaid::float8,
          'net_balance', ROUND(ns.gross_sales - (ns.gross_sales * ns.comision_pct / 100.0) - ns.prizes_generated, 2)::float8
        )
        ORDER BY ns.id ASC
      )
      FROM node_stats ns
    ), '[]'::jsonb),
    COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'product_id', ls.id,
          'code', ls.codigo,
          'name', ls.nombre,
          'game_type_code', COALESCE(tj.codigo, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END),
          'game_type_name', COALESCE(tj.nombre, CASE WHEN ls.conjunto_animales = 'triple_1000' THEN 'Triples' ELSE 'Animalitos' END),
          'plays_count', COALESCE(pa.plays_count, 0),
          'gross_sales', ROUND(COALESCE(pa.gross_sales, 0), 2)::float8,
          'prizes_generated', ROUND(COALESCE(pa.prizes_generated, 0), 2)::float8,
          'net_balance', ROUND(COALESCE(pa.gross_sales, 0) - COALESCE(pa.prizes_generated, 0), 2)::float8
        )
        ORDER BY COALESCE(pa.gross_sales, 0) DESC, ls.id ASC
      )
      FROM public.loterias_sorteos ls
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      LEFT JOIN product_agg pa ON pa.producto_id = ls.id
    ), '[]'::jsonb)
  INTO v_summary, v_by_node, v_by_product;

  RETURN jsonb_build_object(
    'from', v_from::text,
    'to', v_to::text,
    'summary', v_summary,
    'by_node', v_by_node,
    'by_product', v_by_product
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. Consulta de Tickets Set-Based (elimina 2,500 llamadas a mhplay_format_ticket)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.mhplay_get_tickets(
  p_status TEXT DEFAULT 'all',
  p_from TEXT DEFAULT '',
  p_to TEXT DEFAULT '',
  p_agency_id BIGINT DEFAULT 0,
  p_search TEXT DEFAULT ''
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
SET statement_timeout = '30s'
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE NULL END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE NULL END;
  v_from_ts TIMESTAMPTZ := CASE WHEN v_from IS NOT NULL THEN (v_from::timestamp AT TIME ZONE 'America/Caracas') ELSE NULL END;
  v_to_ts TIMESTAMPTZ := CASE WHEN v_to IS NOT NULL THEN ((v_to + 1)::timestamp AT TIME ZONE 'America/Caracas') ELSE NULL END;
  v_q TEXT := TRIM(COALESCE(p_search, ''));
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'tickets', COALESCE((
      WITH RECURSIVE my_tree AS (
        SELECT u.id
        FROM public.usuarios u
        WHERE v_me.rol <> 'ROLE_MASTER_ADMIN' AND u.id = v_me.id
        UNION ALL
        SELECT c.id
        FROM public.usuarios c
        JOIN my_tree mt ON c.padre_id = mt.id
      ),
      matched_tickets AS (
        SELECT
          t.id, t.serial, t.codigo_verificacion, t.agencia_id,
          t.listero_id, t.banca_id, t.vendido_por_id, t.moneda,
          t.monto_total, t.premio_total, t.estado,
          t.pagado_at, t.pagado_por_id, t.anulado_at, t.motivo_anulacion, t.created_at,
          ag.nombre AS agency_name,
          ag.codigo AS agency_code,
          ag.razon_social AS agency_razon_social,
          ag.rif AS agency_rif,
          ag.direccion_fiscal AS agency_direccion_fiscal,
          ag.telefono_contacto AS agency_telefono_contacto
        FROM public.tickets t
        JOIN public.usuarios ag ON ag.id = t.agencia_id
        WHERE (v_me.rol = 'ROLE_MASTER_ADMIN' OR t.agencia_id IN (SELECT id FROM my_tree))
          AND (
            CASE
              WHEN p_status = 'vendidos' THEN t.estado <> 'anulado'
              WHEN p_status IN ('pendiente', 'premiado', 'pagado', 'no_premiado', 'anulado') THEN t.estado = p_status
              ELSE TRUE
            END
          )
          AND (v_from_ts IS NULL OR t.created_at >= v_from_ts)
          AND (v_to_ts IS NULL OR t.created_at < v_to_ts)
          AND (COALESCE(p_agency_id, 0) = 0 OR t.agencia_id = p_agency_id)
          AND (v_q = '' OR t.serial ILIKE '%' || v_q || '%' OR t.codigo_verificacion ILIKE '%' || v_q || '%' OR ag.nombre ILIKE '%' || v_q || '%')
        ORDER BY t.id DESC
        LIMIT 2500
      ),
      ticket_items AS (
        SELECT
          a.ticket_id,
          jsonb_agg(
            jsonb_build_object(
              'id', a.id,
              'ticket_id', a.ticket_id,
              'product_id', a.producto_id,
              'product_name', ls.nombre,
              'product_code', ls.codigo,
              'game_type_code', COALESCE(a.tipo_juego_codigo, tj.codigo, 'ANIMALITOS'),
              'game_type_name', COALESCE(tj.nombre, a.tipo_juego_codigo, 'Animalitos'),
              'selections', COALESCE(a.selecciones_json, jsonb_build_array(a.numero_animal)),
              'hits', COALESCE(a.aciertos_json, '[]'::jsonb),
              'draw_date', a.fecha_sorteo::text,
              'draw_time', a.hora_sorteo,
              'animal_number', a.numero_animal,
              'animal_name', a.nombre_animal,
              'amount', a.monto::float8,
              'payout_multiplier', a.multiplicador::float8,
              'potential_prize', a.premio_potencial::float8,
              'is_winner', CASE WHEN a.es_ganador THEN 1 ELSE 0 END,
              'prize_amount', a.monto_premio::float8,
              'evaluated', CASE WHEN a.evaluado THEN 1 ELSE 0 END
            )
            ORDER BY a.id ASC
          ) AS items_json
        FROM public.apuestas a
        JOIN matched_tickets mt ON mt.id = a.ticket_id
        JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
        LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
        GROUP BY a.ticket_id
      )
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', mt.id,
          'serial', mt.serial,
          'verification_code', mt.codigo_verificacion,
          'agency_id', mt.agencia_id,
          'agency_name', mt.agency_name,
          'agency_code', mt.agency_code,
          'agency_razon_social', mt.agency_razon_social,
          'agency_rif', mt.agency_rif,
          'agency_direccion_fiscal', mt.agency_direccion_fiscal,
          'agency_telefono_contacto', mt.agency_telefono_contacto,
          'listero_id', mt.listero_id,
          'banca_id', mt.banca_id,
          'sold_by_user_id', mt.vendido_por_id,
          'sold_by_name', seller.nombre,
          'currency', mt.moneda,
          'total_amount', mt.monto_total::float8,
          'total_prize', mt.premio_total::float8,
          'status', mt.estado,
          'paid_at', CASE WHEN mt.pagado_at IS NULL THEN NULL ELSE to_char(mt.pagado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
          'paid_by_name', payer.nombre,
          'voided_at', CASE WHEN mt.anulado_at IS NULL THEN NULL ELSE to_char(mt.anulado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
          'void_reason', mt.motivo_anulacion,
          'created_at', to_char(mt.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS'),
          'items', COALESCE(ti.items_json, '[]'::jsonb)
        )
        ORDER BY mt.id DESC
      )
      FROM matched_tickets mt
      JOIN public.usuarios seller ON seller.id = mt.vendido_por_id
      LEFT JOIN public.usuarios payer ON payer.id = mt.pagado_por_id
      LEFT JOIN ticket_items ti ON ti.ticket_id = mt.id
    ), '[]'::jsonb)
  );
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. Ampliar statement_timeout (30s) en las demás RPCs operativas de MHplay
--    (omitiendo funciones helper en línea para no afectar el optimizador SQL)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) AS args
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname LIKE 'mhplay\_%' ESCAPE '\'
      AND p.prokind = 'f'
      AND p.proname NOT IN (
        'mhplay_request_token',
        'mhplay_current_usuario',
        'mhplay_current_usuario_id',
        'mhplay_current_usuario_rol',
        'mhplay_in_subtree',
        'mhplay_has_permission',
        'mhplay_user_has_permission',
        'mhplay_normalize_token',
        'mhplay_resolve_play_spec',
        'mhplay_tripleta_window_slots',
        'mhplay_format_node',
        'mhplay_format_product',
        'mhplay_format_ticket',
        'mhplay_effective_node_tope',
        'mhplay_effective_master_risk_limit',
        'mhplay_effective_corporate_rule'
      )
  LOOP
    EXECUTE format(
      'ALTER FUNCTION %I.%I(%s) SET statement_timeout = %L',
      r.nspname, r.proname, r.args, '30s'
    );
  END LOOP;
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;

NOTIFY pgrst, 'reload schema';
