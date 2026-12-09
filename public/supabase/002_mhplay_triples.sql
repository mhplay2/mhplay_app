-- ============================================================================
-- MHplay — Migración Incremental 002: Estructura de Venta de Triples (000–999)
-- Seguro para ejecutar sobre una base de datos ya inicializada con 001_mhplay_schema.sql
-- Incluye: Trío Activo, Triple Fácil, Triple Zulia, Triple Chance, Triple Zamora
-- y soporte ilimitado para agregar nuevos Triples desde el panel de Banca.
-- ============================================================================

-- 1. Ampliar conjunto_animales en loterias_sorteos para soportar 'triple_1000'
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN
    SELECT conname
    FROM pg_constraint
    WHERE conrelid = 'public.loterias_sorteos'::regclass
      AND contype = 'c'
      AND pg_get_constraintdef(oid) LIKE '%conjunto_animales%'
  LOOP
    EXECUTE format('ALTER TABLE public.loterias_sorteos DROP CONSTRAINT %I', r.conname);
  END LOOP;
END $$;

ALTER TABLE public.loterias_sorteos
  ADD CONSTRAINT loterias_sorteos_conjunto_animales_check
  CHECK (conjunto_animales IN ('standard_38', 'extended_77', 'custom', 'triple_1000'));

-- 2. Normalización de jugadas según modalidad (Animalitos 0/00/01-75 vs Triples 000-999)
CREATE OR REPLACE FUNCTION public.mhplay_normalize_play(
  p_raw TEXT,
  p_animal_set TEXT DEFAULT 'standard_38'
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_num INTEGER;
BEGIN
  IF p_animal_set = 'triple_1000' THEN
    IF v_t ~ '^\d{1,3}$' THEN
      v_num := v_t::INTEGER;
      IF v_num >= 0 AND v_num <= 999 THEN
        RETURN LPAD(v_num::TEXT, 3, '0');
      END IF;
    END IF;
    RETURN v_t;
  END IF;
  RETURN public.mhplay_normalize_animal(v_t);
END;
$$;

-- 3. Seed Inicial de Loterías de Triples Venezolanos (idempotente)
INSERT INTO public.loterias_sorteos (
  codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
  minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
)
VALUES
  (
    'TA', 'Trío Activo', 600, 'triple_1000', '[]'::jsonb,
    '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TF', 'Triple Fácil', 600, 'triple_1000', '[]'::jsonb,
    '["13:00","16:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TZ', 'Triple Zulia', 600, 'triple_1000', '[]'::jsonb,
    '["12:45","16:45","19:05"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TC', 'Triple Chance', 600, 'triple_1000', '[]'::jsonb,
    '["13:00","16:30","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  ),
  (
    'TZM', 'Triple Zamora', 600, 'triple_1000', '[]'::jsonb,
    '["12:00","16:00","19:00"]'::jsonb,
    5, 1, 5000, 'Bs.', TRUE, TRUE
  )
ON CONFLICT (codigo) DO NOTHING;

-- 4. Actualizar mhplay_create_product para soportar 'triple_1000' y multiplicadores hasta 2000x
CREATE OR REPLACE FUNCTION public.mhplay_create_product(
  p_name TEXT,
  p_code TEXT,
  p_payout_multiplier NUMERIC,
  p_animal_set TEXT DEFAULT 'standard_38',
  p_animals JSONB DEFAULT NULL,
  p_draw_times JSONB DEFAULT '[]'::jsonb,
  p_close_minutes_before INTEGER DEFAULT 5,
  p_min_bet NUMERIC DEFAULT 1,
  p_max_bet NUMERIC DEFAULT 5000,
  p_currency TEXT DEFAULT 'Bs.'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9]', '', 'g'), 8);
  v_set TEXT := CASE
    WHEN p_animal_set IN ('standard_38', 'extended_77', 'custom', 'triple_1000') THEN p_animal_set
    ELSE 'standard_38'
  END;
  v_animals JSONB;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el producto.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código corto de 2 a 8 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.loterias_sorteos WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe un producto con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF jsonb_array_length(COALESCE(p_draw_times, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Debes configurar al menos un horario de sorteo.' USING ERRCODE = 'P0001';
  END IF;

  IF v_set = 'triple_1000' THEN
    v_animals := '[]'::jsonb;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(2000, p_payout_multiplier)),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object(
    'product', jsonb_build_object(
      'id', v_created.id,
      'code', v_created.codigo,
      'name', v_created.nombre,
      'payout_multiplier', v_created.multiplicador::float8,
      'animal_set', v_created.conjunto_animales,
      'animals', v_created.animales_json,
      'draw_times', v_created.horarios_json,
      'close_minutes_before', v_created.minutos_cierre,
      'min_bet', v_created.apuesta_min::float8,
      'max_bet', v_created.apuesta_max::float8,
      'currency', v_created.moneda,
      'active', 1,
      'is_default', 0,
      'created_at', to_char(v_created.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- 5. Actualizar mhplay_upsert_tope para conservar formato de 3 dígitos en Triples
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
  v_prod_set TEXT;
  v_raw_num TEXT := TRIM(COALESCE(p_numero_animal, ''));
  v_norm_num TEXT;
  v_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca', 'listero') THEN
    RAISE EXCEPTION 'Sin permisos para gestionar topes.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NULL AND v_me.rol <> 'superbanca' THEN
    RAISE EXCEPTION 'Solo Superbanca puede configurar topes globales.' USING ERRCODE = 'P0001';
  END IF;
  IF p_nodo_id IS NOT NULL AND NOT public.mhplay_in_subtree(v_me.id, p_nodo_id) THEN
    RAISE EXCEPTION 'El nodo seleccionado está fuera de tu zona.' USING ERRCODE = 'P0001';
  END IF;
  IF COALESCE(p_monto_maximo, 0) <= 0 THEN
    RAISE EXCEPTION 'El monto máximo del tope debe ser mayor a 0.' USING ERRCODE = 'P0001';
  END IF;

  IF p_producto_id IS NOT NULL THEN
    SELECT conjunto_animales INTO v_prod_set FROM public.loterias_sorteos WHERE id = p_producto_id;
  END IF;

  IF v_raw_num = '' THEN
    v_norm_num := NULL;
  ELSIF v_prod_set = 'triple_1000' OR (p_producto_id IS NULL AND v_raw_num ~ '^\d{3}$') THEN
    v_norm_num := public.mhplay_normalize_play(v_raw_num, 'triple_1000');
  ELSE
    v_norm_num := public.mhplay_normalize_animal(v_raw_num);
  END IF;

  INSERT INTO public.topes_jugada (nodo_id, producto_id, numero_animal, monto_maximo, activo, creado_por_id)
  VALUES (p_nodo_id, p_producto_id, v_norm_num, p_monto_maximo, COALESCE(p_activo, TRUE), v_me.id)
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('ok', TRUE, 'id', v_id);
END;
$$;

-- 6. Actualizar mhplay_check_topes para soportar Triples (000-999)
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
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_amt NUMERIC;
  v_cap NUMERIC;
  v_already NUMERIC;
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

  v_listero_id := v_agency.padre_id;
  SELECT padre_id INTO v_banca_id FROM public.usuarios WHERE id = v_listero_id;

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

    IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = v_prod.id AND fecha_sorteo = v_draw_date AND hora_sorteo = v_draw_time) THEN
      v_errors := v_errors || jsonb_build_array('Sorteo cerrado/premiado: ' || v_prod.nombre || ' ' || v_draw_time);
    END IF;

    SELECT LEAST(
      v_prod.apuesta_max,
      v_agency.tope_jugada,
      COALESCE((
        SELECT MIN(tj.monto_maximo)
        FROM public.topes_jugada tj
        WHERE tj.activo = TRUE
          AND (tj.nodo_id IS NULL OR tj.nodo_id IN (v_agency.id, v_listero_id, v_banca_id))
          AND (tj.producto_id IS NULL OR tj.producto_id = v_prod.id)
          AND (tj.numero_animal IS NULL OR tj.numero_animal = v_num)
      ), v_agency.tope_jugada)
    ) INTO v_cap;

    SELECT COALESCE(SUM(a.monto), 0)
    INTO v_already
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_prod.id
      AND a.fecha_sorteo = v_draw_date
      AND a.hora_sorteo = v_draw_time
      AND a.numero_animal = v_num;

    IF v_amt < v_prod.apuesta_min OR (v_already + v_amt) > v_cap THEN
      v_errors := v_errors || jsonb_build_array(
        'Tope superado para ' || v_prod.nombre || ' #' || v_num || ' (máximo acumulado ' || v_cap || ').'
      );
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'valid', jsonb_array_length(v_errors) = 0,
    'errors', v_errors
  );
END;
$$;

-- 7. Actualizar mhplay_create_ticket para vender Animalitos y Triples (000-999)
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
  v_item JSONB;
  v_prod public.loterias_sorteos;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_amt NUMERIC;
  v_cap NUMERIC;
  v_already NUMERIC;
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

  v_listero_id := v_agency.padre_id;
  SELECT padre_id INTO v_banca_id FROM public.usuarios WHERE id = v_listero_id;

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
      v_animal_name := 'Triple';
    ELSE
      SELECT a ->> 'name'
      INTO v_animal_name
      FROM jsonb_array_elements(v_prod.animales_json) a
      WHERE a ->> 'number' = v_num
      LIMIT 1;

      IF v_animal_name IS NULL THEN
        RAISE EXCEPTION 'Número "%" no válido para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
      END IF;
    END IF;

    SELECT LEAST(
      v_prod.apuesta_max,
      v_agency.tope_jugada,
      COALESCE((
        SELECT MIN(tj.monto_maximo)
        FROM public.topes_jugada tj
        WHERE tj.activo = TRUE
          AND (tj.nodo_id IS NULL OR tj.nodo_id IN (v_agency.id, v_listero_id, v_banca_id))
          AND (tj.producto_id IS NULL OR tj.producto_id = v_prod.id)
          AND (tj.numero_animal IS NULL OR tj.numero_animal = v_num)
      ), v_agency.tope_jugada)
    ) INTO v_cap;

    SELECT COALESCE(SUM(a.monto), 0)
    INTO v_already
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.agencia_id = v_agency.id
      AND t.estado <> 'anulado'
      AND a.producto_id = v_prod.id
      AND a.fecha_sorteo = v_draw_date
      AND a.hora_sorteo = v_draw_time
      AND a.numero_animal = v_num;

    IF v_amt < v_prod.apuesta_min OR (v_already + v_amt) > v_cap THEN
      RAISE EXCEPTION 'Monto inválido o tope superado para #% % (%). Rango/acumulado máx: % - %.',
        v_num, v_animal_name, v_prod.nombre, v_prod.apuesta_min, v_cap USING ERRCODE = 'P0001';
    END IF;

    v_total := v_total + v_amt;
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

-- 8. Actualizar mhplay_publish_draw para premiar Triples (000-999) y Animalitos
CREATE OR REPLACE FUNCTION public.mhplay_publish_draw(
  p_product_id BIGINT,
  p_draw_date TEXT,
  p_draw_time TEXT,
  p_winning_number TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_prod public.loterias_sorteos;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_draw_id BIGINT;
  v_tid BIGINT;
  v_prize NUMERIC;
  v_pending INTEGER;
  v_status TEXT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.' USING ERRCODE = 'P0001';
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

  v_num := public.mhplay_normalize_play(p_winning_number, v_prod.conjunto_animales);

  IF v_prod.conjunto_animales = 'triple_1000' THEN
    IF v_num !~ '^\d{3}$' THEN
      RAISE EXCEPTION 'El triple ganador "%" debe tener 3 dígitos (000 a 999) para %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
    v_animal := 'Triple';
  ELSE
    SELECT a ->> 'name' INTO v_animal
    FROM jsonb_array_elements(v_prod.animales_json) a
    WHERE a ->> 'number' = v_num
    LIMIT 1;
    IF v_animal IS NULL THEN
      RAISE EXCEPTION 'El número "%" no existe en %.', v_num, v_prod.nombre USING ERRCODE = 'P0001';
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time) THEN
    RAISE EXCEPTION 'Este sorteo ya fue premiado anteriormente.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.apuestas a
  SET
    evaluado = TRUE,
    es_ganador = (a.numero_animal = v_num),
    monto_premio = CASE WHEN a.numero_animal = v_num THEN a.premio_potencial ELSE 0 END
  FROM public.tickets t
  WHERE t.id = a.ticket_id
    AND t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time;

  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_count, v_total_payout
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  WHERE t.estado <> 'anulado'
    AND a.producto_id = p_product_id
    AND a.fecha_sorteo = v_date
    AND a.hora_sorteo = v_time
    AND a.es_ganador = TRUE;

  FOR v_tid IN
    SELECT DISTINCT a.ticket_id
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.producto_id = p_product_id
      AND a.fecha_sorteo = v_date
      AND a.hora_sorteo = v_time
  LOOP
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
    WHERE id = v_tid;
  END LOOP;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    COALESCE(v_win_count, 0), ROUND(COALESCE(v_total_payout, 0), 2), v_me.id
  )
  RETURNING id INTO v_draw_id;

  RETURN jsonb_build_object(
    'draw', (
      SELECT jsonb_build_object(
        'id', r.id,
        'product_id', r.producto_id,
        'product_name', v_prod.nombre,
        'product_code', v_prod.codigo,
        'draw_date', r.fecha_sorteo::text,
        'draw_time', r.hora_sorteo,
        'winning_number', r.numero_ganador,
        'winning_animal', r.animal_ganador,
        'winning_tickets_count', r.tickets_ganadores,
        'total_payout', r.total_premios::float8,
        'published_by_name', v_me.nombre,
        'created_at', to_char(r.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
      )
      FROM public.resultados_sorteos r WHERE r.id = v_draw_id
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;
