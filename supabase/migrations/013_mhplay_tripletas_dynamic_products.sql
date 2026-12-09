-- ============================================================================
-- MHplay — Migración 013: Módulo de Venta de Tripletas y Arquitectura
-- Dinámica/Escalable de Productos y Tipos de Juego
-- ============================================================================

-- 1. Tabla dinámica de Tipos de Juego (Animalitos, Triples, Tripletas, Terminales, futuros...)
CREATE TABLE IF NOT EXISTS public.tipos_juego (
  id BIGSERIAL PRIMARY KEY,
  codigo TEXT NOT NULL UNIQUE,
  nombre TEXT NOT NULL,
  descripcion TEXT NOT NULL DEFAULT '',
  selecciones_por_jugada INTEGER NOT NULL DEFAULT 1 CHECK (selecciones_por_jugada BETWEEN 1 AND 10),
  orden_importa BOOLEAN NOT NULL DEFAULT FALSE,
  permite_repetidos BOOLEAN NOT NULL DEFAULT FALSE,
  formato_numero TEXT NOT NULL DEFAULT 'animalito_2d',
  conjunto_elementos TEXT NOT NULL DEFAULT 'standard_38',
  modo_evaluacion TEXT NOT NULL DEFAULT 'exacto',
  multiplicador_defecto NUMERIC(10, 2) NOT NULL DEFAULT 30,
  comision_base_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  cupo_base_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  activo BOOLEAN NOT NULL DEFAULT TRUE,
  es_sistema BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Seed inicial de tipos de juego (idempotente)
INSERT INTO public.tipos_juego (
  codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
  formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
  comision_base_pct, cupo_base_max, activo, es_sistema
)
VALUES
  (
    'ANIMALITOS',
    'Animalitos',
    'Apuesta directa de 1 figura o número por sorteo (0, 00, 01–36 / 01–75).',
    1, FALSE, FALSE, 'animalito_2d', 'standard_38', 'exacto', 30, 15, 5000, TRUE, TRUE
  ),
  (
    'TRIPLES',
    'Triples (000–999)',
    'Apuesta directa de 3 dígitos (000 a 999) por sorteo.',
    1, TRUE, FALSE, 'triple_3d', 'triple_1000', 'exacto', 600, 15, 5000, TRUE, TRUE
  ),
  (
    'TRIPLETAS',
    'Tripletas (3 Selecciones)',
    'Combinación de 3 números/animalitos distintos; gana cuando los 3 salen en los sorteos del día.',
    3, FALSE, FALSE, 'animalito_2d', 'standard_38', 'conjunto_sorteos_dia', 50, 15, 2000, TRUE, TRUE
  ),
  (
    'TERMINALES',
    'Terminales (00–99)',
    'Apuesta a los últimos 2 dígitos (00 a 99) del resultado ganador.',
    1, TRUE, FALSE, 'dos_digitos', 'terminal_100', 'terminal_2d', 60, 15, 5000, TRUE, TRUE
  )
ON CONFLICT (codigo) DO NOTHING;

-- 2. Relajar CHECK estático en loterias_sorteos y agregar columnas dinámicas por producto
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
  ADD COLUMN IF NOT EXISTS tipo_juego_id BIGINT REFERENCES public.tipos_juego(id),
  ADD COLUMN IF NOT EXISTS selecciones_por_jugada INTEGER DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_base_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_base_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS producto_referencia_id BIGINT REFERENCES public.loterias_sorteos(id) ON DELETE SET NULL;

-- Backfill de tipo_juego_id y selecciones_por_jugada en productos existentes
UPDATE public.loterias_sorteos ls
SET
  tipo_juego_id = COALESCE(
    ls.tipo_juego_id,
    CASE
      WHEN ls.conjunto_animales = 'triple_1000' THEN (SELECT id FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1)
      ELSE (SELECT id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1)
    END
  ),
  selecciones_por_jugada = COALESCE(ls.selecciones_por_jugada, 1),
  cupo_base_max = COALESCE(NULLIF(ls.cupo_base_max, 0), ls.apuesta_max, 5000);

-- 3. Extender columnas opcionales de Tripletas en jerarquía (compatibles con 012)
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.superbancas
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.bancas
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.listeros
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.agencias
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT NULL;

UPDATE public.usuarios
SET
  comision_tripletas = COALESCE(comision_tripletas, comision_animalitos, comision_pct, 15),
  cupo_tripletas = COALESCE(cupo_tripletas, LEAST(GREATEST(1, COALESCE(cupo_animalitos, tope_jugada, 2000)), 500000), 2000)
WHERE comision_tripletas IS NULL OR cupo_tripletas IS NULL;

-- 4. Extender public.apuestas para almacenar combinaciones estructuradas y aciertos parciales
ALTER TABLE public.apuestas
  ADD COLUMN IF NOT EXISTS tipo_juego_codigo TEXT NOT NULL DEFAULT 'ANIMALITOS',
  ADD COLUMN IF NOT EXISTS selecciones_json JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS aciertos_json JSONB NOT NULL DEFAULT '[]'::jsonb;

UPDATE public.apuestas a
SET
  tipo_juego_codigo = COALESCE(tj.codigo, 'ANIMALITOS'),
  selecciones_json = CASE
    WHEN jsonb_typeof(a.selecciones_json) = 'array' AND jsonb_array_length(a.selecciones_json) > 0 THEN a.selecciones_json
    ELSE jsonb_build_array(a.numero_animal)
  END
FROM public.loterias_sorteos ls
LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
WHERE a.producto_id = ls.id
  AND (a.selecciones_json = '[]'::jsonb OR a.tipo_juego_codigo = 'ANIMALITOS');

-- 5. Seed inicial de Productos de Tripletas vinculados a loterías base (idempotente)
DO $$
DECLARE
  v_trip_id BIGINT;
  v_la RECORD;
  v_gr RECORD;
  v_ga RECORD;
  v_std_animals JSONB;
  v_ext_animals JSONB;
BEGIN
  SELECT id INTO v_trip_id FROM public.tipos_juego WHERE codigo = 'TRIPLETAS' LIMIT 1;
  SELECT * INTO v_la FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  SELECT * INTO v_gr FROM public.loterias_sorteos WHERE codigo = 'GR' LIMIT 1;
  SELECT * INTO v_ga FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;

  v_std_animals := COALESCE(v_la.animales_json, v_gr.animales_json, '[]'::jsonb);
  v_ext_animals := COALESCE(v_ga.animales_json, v_std_animals, '[]'::jsonb);

  IF v_trip_id IS NOT NULL THEN
    IF v_la.id IS NOT NULL THEN
      INSERT INTO public.loterias_sorteos (
        codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
        minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
        tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
      )
      VALUES (
        'TLA', 'Tripleta Lotto Activo', 50, 'standard_38', v_std_animals,
        COALESCE(v_la.horarios_json, '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb),
        5, 1, 2000, COALESCE(v_la.moneda, 'Bs.'), TRUE, TRUE, FALSE,
        v_trip_id, 3, 15, 2000, v_la.id
      )
      ON CONFLICT (codigo) DO NOTHING;
    END IF;

    IF v_gr.id IS NOT NULL THEN
      INSERT INTO public.loterias_sorteos (
        codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
        minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
        tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
      )
      VALUES (
        'TGR', 'Tripleta La Granjita', 50, 'standard_38', v_std_animals,
        COALESCE(v_gr.horarios_json, '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb),
        5, 1, 2000, COALESCE(v_gr.moneda, 'Bs.'), TRUE, TRUE, FALSE,
        v_trip_id, 3, 15, 2000, v_gr.id
      )
      ON CONFLICT (codigo) DO NOTHING;
    END IF;

    IF v_ga.id IS NOT NULL THEN
      INSERT INTO public.loterias_sorteos (
        codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
        minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
        tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
      )
      VALUES (
        'TGA', 'Tripleta Guácharo Activo', 100, 'extended_77', v_ext_animals,
        COALESCE(v_ga.horarios_json, '["09:00","10:00","11:00","12:00","13:00","14:00","15:00","16:00","17:00","18:00","19:00"]'::jsonb),
        5, 1, 2000, COALESCE(v_ga.moneda, 'Bs.'), TRUE, TRUE, FALSE,
        v_trip_id, 3, 15, 2000, v_ga.id
      )
      ON CONFLICT (codigo) DO NOTHING;
    END IF;
  END IF;
END $$;

-- 6. Funciones auxiliares dinámicas de normalización y validación de combinaciones
CREATE OR REPLACE FUNCTION public.mhplay_normalize_token(
  p_raw TEXT,
  p_formato TEXT DEFAULT 'animalito_2d',
  p_conjunto TEXT DEFAULT 'standard_38'
)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_t TEXT := TRIM(COALESCE(p_raw, ''));
  v_num INTEGER;
BEGIN
  IF p_formato = 'triple_3d' OR p_conjunto = 'triple_1000' THEN
    IF v_t ~ '^\d{1,3}$' THEN
      v_num := v_t::INTEGER;
      IF v_num >= 0 AND v_num <= 999 THEN
        RETURN LPAD(v_num::TEXT, 3, '0');
      END IF;
    END IF;
    RETURN v_t;
  ELSIF p_formato = 'dos_digitos' OR p_conjunto = 'terminal_100' THEN
    IF v_t ~ '^\d{1,2}$' THEN
      v_num := v_t::INTEGER;
      IF v_num >= 0 AND v_num <= 99 THEN
        RETURN LPAD(v_num::TEXT, 2, '0');
      END IF;
    END IF;
    RETURN v_t;
  END IF;

  RETURN public.mhplay_normalize_animal(v_t);
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_resolve_play_spec(
  p_prod public.loterias_sorteos,
  p_raw_number TEXT,
  p_raw_selections JSONB DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_tj public.tipos_juego;
  v_req_count INTEGER;
  v_formato TEXT;
  v_orden BOOLEAN;
  v_rep BOOLEAN;
  v_raw_tokens TEXT[] := ARRAY[]::TEXT[];
  v_norm_tokens TEXT[] := ARRAY[]::TEXT[];
  v_names TEXT[] := ARRAY[]::TEXT[];
  v_tok TEXT;
  v_norm TEXT;
  v_name TEXT;
  v_sorted TEXT[];
  v_idx INTEGER;
BEGIN
  IF p_prod.tipo_juego_id IS NOT NULL THEN
    SELECT * INTO v_tj FROM public.tipos_juego WHERE id = p_prod.tipo_juego_id;
  END IF;

  v_req_count := GREATEST(1, COALESCE(p_prod.selecciones_por_jugada, v_tj.selecciones_por_jugada, 1));
  v_formato := COALESCE(
    v_tj.formato_numero,
    CASE WHEN p_prod.conjunto_animales = 'triple_1000' THEN 'triple_3d' ELSE 'animalito_2d' END
  );
  v_orden := COALESCE(v_tj.orden_importa, FALSE);
  v_rep := COALESCE(v_tj.permite_repetidos, FALSE);

  IF p_raw_selections IS NOT NULL AND jsonb_typeof(p_raw_selections) = 'array' AND jsonb_array_length(p_raw_selections) > 0 THEN
    SELECT ARRAY_AGG(TRIM(val)) INTO v_raw_tokens
    FROM jsonb_array_elements_text(p_raw_selections) AS val
    WHERE TRIM(val) <> '';
  ELSE
    SELECT ARRAY_AGG(tok) INTO v_raw_tokens
    FROM regexp_split_to_table(TRIM(COALESCE(p_raw_number, '')), '[-,\s|;/]+') AS tok
    WHERE TRIM(tok) <> '';
  END IF;

  v_raw_tokens := COALESCE(v_raw_tokens, ARRAY[]::TEXT[]);

  IF array_length(v_raw_tokens, 1) IS DISTINCT FROM v_req_count THEN
    RETURN jsonb_build_object(
      'valid', FALSE,
      'error', format('%s requiere exactamente %s selecciones por jugada.', p_prod.nombre, v_req_count),
      'normalized', TRIM(COALESCE(p_raw_number, '')),
      'selections', '[]'::jsonb,
      'display_name', '',
      'game_type_code', COALESCE(v_tj.codigo, 'ANIMALITOS')
    );
  END IF;

  FOREACH v_tok IN ARRAY v_raw_tokens LOOP
    v_norm := public.mhplay_normalize_token(v_tok, v_formato, p_prod.conjunto_animales);

    IF v_formato = 'triple_3d' THEN
      IF v_norm !~ '^\d{3}$' THEN
        RETURN jsonb_build_object(
          'valid', FALSE,
          'error', format('Número "%s" no válido para %s (debe ser 000 a 999).', v_tok, p_prod.nombre),
          'normalized', v_norm,
          'selections', '[]'::jsonb,
          'display_name', '',
          'game_type_code', COALESCE(v_tj.codigo, 'TRIPLES')
        );
      END IF;
      v_name := 'Triple ' || v_norm;
    ELSIF v_formato = 'dos_digitos' THEN
      IF v_norm !~ '^\d{2}$' THEN
        RETURN jsonb_build_object(
          'valid', FALSE,
          'error', format('Terminal "%s" no válido para %s (debe ser 00 a 99).', v_tok, p_prod.nombre),
          'normalized', v_norm,
          'selections', '[]'::jsonb,
          'display_name', '',
          'game_type_code', COALESCE(v_tj.codigo, 'TERMINALES')
        );
      END IF;
      v_name := 'Terminal ' || v_norm;
    ELSE
      IF jsonb_typeof(p_prod.animales_json) = 'array' AND jsonb_array_length(p_prod.animales_json) > 0 THEN
        SELECT a ->> 'name' INTO v_name
        FROM jsonb_array_elements(p_prod.animales_json) a
        WHERE a ->> 'number' = v_norm
        LIMIT 1;
        IF v_name IS NULL THEN
          RETURN jsonb_build_object(
            'valid', FALSE,
            'error', format('Número "%s" no válido para %s.', v_norm, p_prod.nombre),
            'normalized', v_norm,
            'selections', '[]'::jsonb,
            'display_name', '',
            'game_type_code', COALESCE(v_tj.codigo, 'ANIMALITOS')
          );
        END IF;
      ELSE
        IF v_norm = '' THEN
          RETURN jsonb_build_object(
            'valid', FALSE,
            'error', format('Selección vacía para %s.', p_prod.nombre),
            'normalized', '',
            'selections', '[]'::jsonb,
            'display_name', '',
            'game_type_code', COALESCE(v_tj.codigo, 'ANIMALITOS')
          );
        END IF;
        v_name := '#' || v_norm;
      END IF;
    END IF;

    IF NOT v_rep AND v_norm = ANY(v_norm_tokens) THEN
      RETURN jsonb_build_object(
        'valid', FALSE,
        'error', format('No se permiten números repetidos en %s (%s).', p_prod.nombre, v_norm),
        'normalized', v_norm,
        'selections', '[]'::jsonb,
        'display_name', '',
        'game_type_code', COALESCE(v_tj.codigo, 'TRIPLETAS')
      );
    END IF;

    v_norm_tokens := array_append(v_norm_tokens, v_norm);
  END LOOP;

  IF NOT v_orden AND v_req_count > 1 THEN
    SELECT ARRAY_AGG(x ORDER BY CASE WHEN x = '0' THEN -2 WHEN x = '00' THEN -1 WHEN x ~ '^\d+$' THEN x::INTEGER ELSE 999999 END, x)
    INTO v_sorted
    FROM unnest(v_norm_tokens) AS x;
    v_norm_tokens := COALESCE(v_sorted, v_norm_tokens);
  END IF;

  IF v_req_count = 1 THEN
    IF v_formato = 'triple_3d' THEN
      v_name := 'Triple';
    ELSIF v_formato = 'dos_digitos' THEN
      v_name := 'Terminal ' || v_norm_tokens[1];
    ELSE
      SELECT a ->> 'name' INTO v_name
      FROM jsonb_array_elements(p_prod.animales_json) a
      WHERE a ->> 'number' = v_norm_tokens[1]
      LIMIT 1;
      v_name := COALESCE(v_name, '#' || v_norm_tokens[1]);
    END IF;
  ELSE
    FOR v_idx IN 1..array_length(v_norm_tokens, 1) LOOP
      v_tok := v_norm_tokens[v_idx];
      IF v_formato IN ('triple_3d', 'dos_digitos') THEN
        v_names := array_append(v_names, v_tok);
      ELSE
        SELECT COALESCE(a ->> 'name', '#' || v_tok) INTO v_name
        FROM jsonb_array_elements(p_prod.animales_json) a
        WHERE a ->> 'number' = v_tok
        LIMIT 1;
        v_names := array_append(v_names, COALESCE(v_name, '#' || v_tok));
      END IF;
    END LOOP;
    v_name := COALESCE(UPPER(v_tj.codigo), 'COMB') || ': ' || array_to_string(v_names, ' · ');
  END IF;

  RETURN jsonb_build_object(
    'valid', TRUE,
    'error', NULL,
    'normalized', array_to_string(v_norm_tokens, '-'),
    'selections', to_jsonb(v_norm_tokens),
    'display_name', v_name,
    'game_type_code', COALESCE(v_tj.codigo, CASE WHEN p_prod.conjunto_animales = 'triple_1000' THEN 'TRIPLES' ELSE 'ANIMALITOS' END)
  );
END;
$$;

-- 7. RPCs para gestionar Tipos de Juego dinámicos (Máster / Superbanca / Banca)
CREATE OR REPLACE FUNCTION public.mhplay_get_game_types()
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
    'game_types', COALESCE((
      SELECT jsonb_agg(
        jsonb_build_object(
          'id', tj.id,
          'code', tj.codigo,
          'name', tj.nombre,
          'description', tj.descripcion,
          'selecciones_por_jugada', tj.selecciones_por_jugada,
          'orden_importa', tj.orden_importa,
          'permite_repetidos', tj.permite_repetidos,
          'formato_numero', tj.formato_numero,
          'conjunto_elementos', tj.conjunto_elementos,
          'modo_evaluacion', tj.modo_evaluacion,
          'multiplicador_defecto', tj.multiplicador_defecto::float8,
          'comision_base_pct', tj.comision_base_pct::float8,
          'cupo_base_max', tj.cupo_base_max::float8,
          'activo', tj.activo,
          'es_sistema', tj.es_sistema,
          'created_at', to_char(tj.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY tj.es_sistema DESC, tj.id ASC
      )
      FROM public.tipos_juego tj
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_upsert_game_type(
  p_id BIGINT DEFAULT NULL,
  p_code TEXT DEFAULT '',
  p_name TEXT DEFAULT '',
  p_description TEXT DEFAULT '',
  p_selecciones_por_jugada INTEGER DEFAULT 1,
  p_orden_importa BOOLEAN DEFAULT FALSE,
  p_permite_repetidos BOOLEAN DEFAULT FALSE,
  p_formato_numero TEXT DEFAULT 'animalito_2d',
  p_conjunto_elementos TEXT DEFAULT 'standard_38',
  p_modo_evaluacion TEXT DEFAULT 'exacto',
  p_multiplicador_defecto NUMERIC DEFAULT 30,
  p_comision_base_pct NUMERIC DEFAULT 15,
  p_cupo_base_max NUMERIC DEFAULT 5000,
  p_activo BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9_]', '', 'g'), 24);
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_desc TEXT := LEFT(TRIM(COALESCE(p_description, '')), 240);
  v_sel INTEGER := GREATEST(1, LEAST(10, COALESCE(p_selecciones_por_jugada, 1)));
  v_fmt TEXT := CASE WHEN p_formato_numero IN ('animalito_2d', 'triple_3d', 'dos_digitos', 'libre') THEN p_formato_numero ELSE 'animalito_2d' END;
  v_conj TEXT := COALESCE(NULLIF(TRIM(p_conjunto_elementos), ''), 'standard_38');
  v_eval TEXT := CASE WHEN p_modo_evaluacion IN ('exacto', 'terminal_2d', 'conjunto_sorteos_dia') THEN p_modo_evaluacion ELSE 'exacto' END;
  v_mult NUMERIC := ROUND(GREATEST(1, LEAST(10000, COALESCE(p_multiplicador_defecto, 30))), 2);
  v_com NUMERIC := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_base_pct, 15))), 2);
  v_cupo NUMERIC := ROUND(GREATEST(1, COALESCE(p_cupo_base_max, 5000)), 2);
  v_row public.tipos_juego;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Sin permisos para configurar tipos de juego.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos y tipos de juego fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para el tipo de juego.' USING ERRCODE = 'P0001';
  END IF;

  IF p_id IS NOT NULL AND p_id > 0 THEN
    UPDATE public.tipos_juego
    SET
      nombre = v_name,
      descripcion = v_desc,
      selecciones_por_jugada = v_sel,
      orden_importa = COALESCE(p_orden_importa, FALSE),
      permite_repetidos = COALESCE(p_permite_repetidos, FALSE),
      formato_numero = v_fmt,
      conjunto_elementos = v_conj,
      modo_evaluacion = v_eval,
      multiplicador_defecto = v_mult,
      comision_base_pct = v_com,
      cupo_base_max = v_cupo,
      activo = COALESCE(p_activo, TRUE),
      updated_at = NOW()
    WHERE id = p_id
    RETURNING * INTO v_row;

    IF v_row.id IS NULL THEN
      RAISE EXCEPTION 'Tipo de juego no encontrado.' USING ERRCODE = 'P0001';
    END IF;
  ELSE
    IF LENGTH(v_code) < 2 THEN
      RAISE EXCEPTION 'Ingresa un código válido (ej. TRIPLETAS, TERMINALES).' USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM public.tipos_juego WHERE codigo = v_code) THEN
      RAISE EXCEPTION 'Ya existe un tipo de juego con el código "%".', v_code USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO public.tipos_juego (
      codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
      formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
      comision_base_pct, cupo_base_max, activo, es_sistema
    )
    VALUES (
      v_code, v_name, v_desc, v_sel, COALESCE(p_orden_importa, FALSE), COALESCE(p_permite_repetidos, FALSE),
      v_fmt, v_conj, v_eval, v_mult, v_com, v_cupo, COALESCE(p_activo, TRUE), FALSE
    )
    RETURNING * INTO v_row;
  END IF;

  RETURN jsonb_build_object(
    'game_type', jsonb_build_object(
      'id', v_row.id,
      'code', v_row.codigo,
      'name', v_row.nombre,
      'description', v_row.descripcion,
      'selecciones_por_jugada', v_row.selecciones_por_jugada,
      'orden_importa', v_row.orden_importa,
      'permite_repetidos', v_row.permite_repetidos,
      'formato_numero', v_row.formato_numero,
      'conjunto_elementos', v_row.conjunto_elementos,
      'modo_evaluacion', v_row.modo_evaluacion,
      'multiplicador_defecto', v_row.multiplicador_defecto::float8,
      'comision_base_pct', v_row.comision_base_pct::float8,
      'cupo_base_max', v_row.cupo_base_max::float8,
      'activo', v_row.activo,
      'es_sistema', v_row.es_sistema,
      'created_at', to_char(v_row.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

-- 8. Actualizar mhplay_get_products, mhplay_create_product y mhplay_update_product
CREATE OR REPLACE FUNCTION public.mhplay_format_product(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', p_ls.codigo,
    'name', p_ls.nombre,
    'payout_multiplier', p_ls.multiplicador::float8,
    'animal_set', p_ls.conjunto_animales,
    'animals', p_ls.animales_json,
    'draw_times', p_ls.horarios_json,
    'close_minutes_before', p_ls.minutos_cierre,
    'min_bet', p_ls.apuesta_min::float8,
    'max_bet', p_ls.apuesta_max::float8,
    'currency', p_ls.moneda,
    'active', CASE WHEN p_ls.activo THEN 1 ELSE 0 END,
    'is_default', CASE WHEN p_ls.es_default THEN 1 ELSE 0 END,
    'auto_premiar_api', p_ls.auto_premiar_api,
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

CREATE OR REPLACE FUNCTION public.mhplay_get_products()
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
    'products', COALESCE((
      SELECT jsonb_agg(public.mhplay_format_product(ls) ORDER BY ls.es_default DESC, ls.id ASC)
      FROM public.loterias_sorteos ls
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_create_product(TEXT, TEXT, NUMERIC, TEXT, JSONB, JSONB, INTEGER, NUMERIC, NUMERIC, TEXT);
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
  p_currency TEXT DEFAULT 'Bs.',
  p_tipo_juego_id BIGINT DEFAULT NULL,
  p_selecciones_por_jugada INTEGER DEFAULT NULL,
  p_comision_base_pct NUMERIC DEFAULT NULL,
  p_cupo_base_max NUMERIC DEFAULT NULL,
  p_producto_referencia_id BIGINT DEFAULT NULL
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
  v_tj public.tipos_juego;
  v_ref public.loterias_sorteos;
  v_set TEXT;
  v_animals JSONB;
  v_sel INTEGER;
  v_com NUMERIC;
  v_cupo NUMERIC;
  v_created public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden agregar productos de lotería.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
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

  IF p_tipo_juego_id IS NOT NULL THEN
    SELECT * INTO v_tj FROM public.tipos_juego WHERE id = p_tipo_juego_id;
  END IF;
  IF v_tj.id IS NULL THEN
    IF p_animal_set = 'triple_1000' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1;
    ELSIF p_animal_set = 'terminal_100' THEN
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
    ELSE
      SELECT * INTO v_tj FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1;
    END IF;
  END IF;

  IF p_producto_referencia_id IS NOT NULL THEN
    SELECT * INTO v_ref FROM public.loterias_sorteos WHERE id = p_producto_referencia_id;
  END IF;

  v_set := COALESCE(
    NULLIF(TRIM(COALESCE(p_animal_set, '')), ''),
    v_ref.conjunto_animales,
    v_tj.conjunto_elementos,
    'standard_38'
  );

  IF v_set IN ('triple_1000', 'terminal_100') OR v_tj.formato_numero IN ('triple_3d', 'dos_digitos') THEN
    v_animals := '[]'::jsonb;
  ELSIF v_ref.id IS NOT NULL AND jsonb_array_length(COALESCE(v_ref.animales_json, '[]'::jsonb)) > 0 AND p_animals IS NULL THEN
    v_animals := v_ref.animales_json;
    v_set := v_ref.conjunto_animales;
  ELSIF v_set = 'extended_77' THEN
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'GA' LIMIT 1;
  ELSIF v_set = 'custom' AND p_animals IS NOT NULL AND jsonb_array_length(p_animals) > 0 THEN
    v_animals := p_animals;
  ELSE
    SELECT animales_json INTO v_animals FROM public.loterias_sorteos WHERE codigo = 'LA' LIMIT 1;
  END IF;

  v_sel := GREATEST(1, LEAST(10, COALESCE(p_selecciones_por_jugada, v_tj.selecciones_por_jugada, 1)));
  v_com := ROUND(GREATEST(0, LEAST(100, COALESCE(p_comision_base_pct, v_tj.comision_base_pct, 15))), 2);
  v_cupo := ROUND(GREATEST(1, COALESCE(p_cupo_base_max, p_max_bet, v_tj.cupo_base_max, 5000)), 2);

  INSERT INTO public.loterias_sorteos (
    codigo, nombre, multiplicador, conjunto_animales, animales_json, horarios_json,
    minutos_cierre, apuesta_min, apuesta_max, moneda, activo, es_default, auto_premiar_api,
    tipo_juego_id, selecciones_por_jugada, comision_base_pct, cupo_base_max, producto_referencia_id
  )
  VALUES (
    v_code, v_name, GREATEST(1, LEAST(10000, COALESCE(p_payout_multiplier, v_tj.multiplicador_defecto, 30))),
    v_set, COALESCE(v_animals, '[]'::jsonb), p_draw_times,
    GREATEST(0, LEAST(60, COALESCE(p_close_minutes_before, 5))),
    GREATEST(0.01, COALESCE(p_min_bet, 1)),
    GREATEST(COALESCE(p_min_bet, 1), COALESCE(p_max_bet, v_cupo, 5000)),
    COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), TRUE, FALSE, FALSE,
    v_tj.id, v_sel, v_com, v_cupo, v_ref.id
  )
  RETURNING * INTO v_created;

  RETURN jsonb_build_object('product', public.mhplay_format_product(v_created));
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_update_product(BIGINT, TEXT, NUMERIC, BOOLEAN, NUMERIC, NUMERIC, TEXT, JSONB);
CREATE OR REPLACE FUNCTION public.mhplay_update_product(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_payout_multiplier NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_min_bet NUMERIC DEFAULT NULL,
  p_max_bet NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_draw_times JSONB DEFAULT NULL,
  p_tipo_juego_id BIGINT DEFAULT NULL,
  p_selecciones_por_jugada INTEGER DEFAULT NULL,
  p_comision_base_pct NUMERIC DEFAULT NULL,
  p_cupo_base_max NUMERIC DEFAULT NULL,
  p_producto_referencia_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_existing public.loterias_sorteos;
  v_updated public.loterias_sorteos;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'No tienes permisos para editar productos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_gestionar_productos') THEN
    RAISE EXCEPTION 'La gestión de productos fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_existing FROM public.loterias_sorteos WHERE id = p_id;
  IF v_existing.id IS NULL THEN
    RAISE EXCEPTION 'Producto no encontrado.' USING ERRCODE = 'P0001';
  END IF;

  UPDATE public.loterias_sorteos
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_existing.nombre),
    multiplicador = COALESCE(GREATEST(1, LEAST(10000, p_payout_multiplier)), v_existing.multiplicador),
    activo = COALESCE(p_active, v_existing.activo),
    apuesta_min = COALESCE(GREATEST(0.01, p_min_bet), v_existing.apuesta_min),
    apuesta_max = COALESCE(GREATEST(0.01, p_max_bet), v_existing.apuesta_max),
    moneda = COALESCE(NULLIF(TRIM(p_currency), ''), v_existing.moneda),
    horarios_json = COALESCE(p_draw_times, v_existing.horarios_json),
    tipo_juego_id = COALESCE(p_tipo_juego_id, v_existing.tipo_juego_id),
    selecciones_por_jugada = COALESCE(GREATEST(1, LEAST(10, p_selecciones_por_jugada)), v_existing.selecciones_por_jugada),
    comision_base_pct = COALESCE(ROUND(GREATEST(0, LEAST(100, p_comision_base_pct)), 2), v_existing.comision_base_pct),
    cupo_base_max = COALESCE(ROUND(GREATEST(1, p_cupo_base_max), 2), v_existing.cupo_base_max),
    producto_referencia_id = CASE WHEN p_producto_referencia_id = 0 THEN NULL ELSE COALESCE(p_producto_referencia_id, v_existing.producto_referencia_id) END
  WHERE id = p_id
  RETURNING * INTO v_updated;

  RETURN jsonb_build_object('product', public.mhplay_format_product(v_updated));
END;
$$;

-- 9. Actualizar mhplay_format_ticket para exponer tipo de juego, selecciones y aciertos
CREATE OR REPLACE FUNCTION public.mhplay_format_ticket(p_ticket_id BIGINT)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', t.id,
    'serial', t.serial,
    'verification_code', t.codigo_verificacion,
    'agency_id', t.agencia_id,
    'agency_name', ag.nombre,
    'agency_code', ag.codigo,
    'agency_razon_social', ag.razon_social,
    'agency_rif', ag.rif,
    'agency_direccion_fiscal', ag.direccion_fiscal,
    'agency_telefono_contacto', ag.telefono_contacto,
    'listero_id', t.listero_id,
    'banca_id', t.banca_id,
    'sold_by_user_id', t.vendido_por_id,
    'sold_by_name', seller.nombre,
    'currency', t.moneda,
    'total_amount', t.monto_total::float8,
    'total_prize', t.premio_total::float8,
    'status', t.estado,
    'paid_at', CASE WHEN t.pagado_at IS NULL THEN NULL ELSE to_char(t.pagado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'paid_by_name', payer.nombre,
    'voided_at', CASE WHEN t.anulado_at IS NULL THEN NULL ELSE to_char(t.anulado_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') END,
    'void_reason', t.motivo_anulacion,
    'created_at', to_char(t.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS'),
    'items', COALESCE((
      SELECT jsonb_agg(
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
      )
      FROM public.apuestas a
      JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
      LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
      WHERE a.ticket_id = t.id
    ), '[]'::jsonb)
  )
  FROM public.tickets t
  JOIN public.usuarios ag ON ag.id = t.agencia_id
  JOIN public.usuarios seller ON seller.id = t.vendido_por_id
  LEFT JOIN public.usuarios payer ON payer.id = t.pagado_por_id
  WHERE t.id = p_ticket_id;
$$;

-- 10. Actualizar mhplay_check_topes y mhplay_create_ticket para soportar Tripletas y tipos dinámicos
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
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT AND ls.activo = TRUE
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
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
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        v_errors := v_errors || jsonb_build_array(
          'Número sobrepasado de cupo global (' || v_slot.product_name || ' #' || v_slot.norm_num || ' · ' || v_slot.draw_time ||
          '): tope global Bs. ' || ROUND(v_master_global_cap, 2) || ', disponible Bs. ' || ROUND(GREATEST(0, v_master_global_cap - v_sold), 2) || '.'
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
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          v_errors := v_errors || jsonb_build_array(
            'Número sobrepasado de cupo global en ' || v_entity_name || ' (' || v_slot.product_name || ' #' || v_slot.norm_num ||
            '): tope Bs. ' || ROUND(v_master_entity_cap, 2) || ', disponible Bs. ' || ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2) || '.'
          );
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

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
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Listero para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_listero_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_listero_cap - v_sold), 2) || '.'
          );
          CONTINUE;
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
          v_errors := v_errors || jsonb_build_array(
            'Cupo agotado en Banca para ' || v_slot.product_name || ' #' || v_slot.norm_num || ' (' || v_slot.draw_time ||
            '): cupo ' || ROUND(v_banca_cap, 2) || ', vendido en red ' || ROUND(v_sold, 2) ||
            ', disponible ' || ROUND(GREATEST(0, v_banca_cap - v_sold), 2) || '.'
          );
          CONTINUE;
        END IF;
      END IF;
    END IF;

    -- Nivel 4: Superbanca / Global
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
  v_spec JSONB;
  v_draw_date DATE;
  v_draw_time TEXT;
  v_num TEXT;
  v_animal_name TEXT;
  v_sels JSONB;
  v_game_type_code TEXT;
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
  v_total NUMERIC := 0;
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

    v_currency := v_prod.moneda;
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
      (x.elem ->> 'draw_date')::DATE AS draw_date,
      TRIM(COALESCE(x.elem ->> 'draw_time', '')) AS draw_time,
      (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized') AS norm_num,
      SUM(ROUND(COALESCE((x.elem ->> 'amount')::NUMERIC, 0), 2)) AS batch_amt
    FROM jsonb_array_elements(p_items) x(elem)
    JOIN public.loterias_sorteos ls ON ls.id = (x.elem ->> 'product_id')::BIGINT
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    GROUP BY ls.id, ls.nombre, ls.apuesta_max, ls.cupo_base_max, ls.conjunto_animales,
             COALESCE(tj.codigo, 'ANIMALITOS'),
             (x.elem ->> 'draw_date')::DATE,
             TRIM(COALESCE(x.elem ->> 'draw_time', '')),
             (public.mhplay_resolve_play_spec(ls.*, x.elem ->> 'animal_number', x.elem -> 'selections') ->> 'normalized')
    ORDER BY ls.id, draw_date, draw_time, norm_num
  LOOP
    PERFORM pg_advisory_xact_lock(
      hashtext('mhplay_cupo:' || v_slot.product_id::text || ':' || v_slot.draw_date::text || ':' || v_slot.draw_time || ':' || v_slot.norm_num)
    );

    -- Nivel 0 (Máster)
    v_master_global_cap := public.mhplay_effective_master_risk_limit(NULL, v_slot.product_id, v_slot.norm_num);
    IF v_master_global_cap IS NOT NULL THEN
      SELECT COALESCE(SUM(a.monto), 0) INTO v_sold
      FROM public.apuestas a
      JOIN public.tickets t ON t.id = a.ticket_id
      WHERE t.estado <> 'anulado'
        AND a.producto_id = v_slot.product_id
        AND a.fecha_sorteo = v_slot.draw_date
        AND a.hora_sorteo = v_slot.draw_time
        AND a.numero_animal = v_slot.norm_num;

      IF (v_sold + v_slot.batch_amt) > v_master_global_cap THEN
        RAISE EXCEPTION 'Número sobrepasado de cupo global (% #% · %): límite global Bs. %, vendido Bs. %, disponible Bs. %.',
          v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
          ROUND(v_master_global_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_master_global_cap - v_sold), 2)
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
          AND a.producto_id = v_slot.product_id
          AND a.fecha_sorteo = v_slot.draw_date
          AND a.hora_sorteo = v_slot.draw_time
          AND a.numero_animal = v_slot.norm_num
          AND public.mhplay_in_subtree(v_entity_id, t.agencia_id);

        IF (v_sold + v_slot.batch_amt) > v_master_entity_cap THEN
          RAISE EXCEPTION 'Número sobrepasado de cupo global en % (% #% · %): límite Bs. %, vendido Bs. %, disponible Bs. %.',
            v_entity_name, v_slot.product_name, v_slot.norm_num, v_slot.draw_time,
            ROUND(v_master_entity_cap, 2), ROUND(v_sold, 2), ROUND(GREATEST(0, v_master_entity_cap - v_sold), 2)
            USING ERRCODE = 'P0001';
        END IF;
      END IF;
    END LOOP;

    -- Nivel 1: Agencia / Taquilla
    v_agency_rule := public.mhplay_effective_node_tope(v_agency.id, v_slot.product_id, v_slot.norm_num);
    v_agency_type_cap := CASE
      WHEN v_slot.game_type_code = 'TRIPLES' OR v_slot.conjunto_animales = 'triple_1000' THEN COALESCE(v_agency.cupo_triples, v_agency.tope_jugada)
      WHEN v_slot.game_type_code = 'TRIPLETAS' THEN COALESCE(v_agency.cupo_tripletas, v_agency.cupo_animalitos, v_agency.tope_jugada)
      ELSE COALESCE(v_agency.cupo_animalitos, v_agency.tope_jugada)
    END;
    v_agency_cap := LEAST(
      v_slot.apuesta_max,
      COALESCE(v_slot.cupo_base_max, v_slot.apuesta_max),
      v_agency_type_cap,
      COALESCE(v_agency_rule, v_agency_type_cap)
    );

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
    v_spec := public.mhplay_resolve_play_spec(v_prod, v_item ->> 'animal_number', v_item -> 'selections');
    v_num := v_spec ->> 'normalized';
    v_animal_name := v_spec ->> 'display_name';
    v_sels := COALESCE(v_spec -> 'selections', jsonb_build_array(v_num));
    v_game_type_code := COALESCE(v_spec ->> 'game_type_code', 'ANIMALITOS');
    v_amt := ROUND((v_item ->> 'amount')::NUMERIC, 2);

    INSERT INTO public.apuestas (
      ticket_id, producto_id, fecha_sorteo, hora_sorteo,
      numero_animal, nombre_animal, tipo_juego_codigo, selecciones_json, aciertos_json,
      monto, multiplicador, premio_potencial
    )
    VALUES (
      v_ticket_id, v_prod.id, (v_item ->> 'draw_date')::DATE, TRIM(v_item ->> 'draw_time'),
      v_num, v_animal_name, v_game_type_code, v_sels, '[]'::jsonb,
      v_amt, v_prod.multiplicador, ROUND(v_amt * v_prod.multiplicador, 2)
    );
  END LOOP;

  UPDATE public.agencias SET saldo_caja = saldo_caja + ROUND(v_total, 2) WHERE usuario_id = v_agency.id;

  RETURN jsonb_build_object('ticket', public.mhplay_format_ticket(v_ticket_id));
END;
$$;

-- 11. Motor unificado de evaluación de sorteos (Directos, Terminales y Tripletas Multi-Sorteo)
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
    AND (
      a.producto_id = p_product_id
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d')
    );

  -- 2) Evaluar jugadas Multi-Sorteo (Tripletas) vinculadas a este producto o directas
  FOR v_bet IN
    SELECT
      a.id AS apuesta_id,
      a.ticket_id,
      a.producto_id,
      a.hora_sorteo,
      a.numero_animal,
      a.selecciones_json,
      a.premio_potencial,
      COALESCE(ls.producto_referencia_id, ls.id) AS ref_prod_id,
      COALESCE(ls.selecciones_por_jugada, tj.selecciones_por_jugada, 3) AS req_sel
    FROM public.apuestas a
    JOIN public.tickets t ON t.id = a.ticket_id
    JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
    JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    WHERE t.estado NOT IN ('anulado', 'pagado')
      AND a.fecha_sorteo = p_draw_date
      AND tj.modo_evaluacion = 'conjunto_sorteos_dia'
      AND COALESCE(ls.producto_referencia_id, ls.id) = p_product_id
  LOOP
    v_req := GREATEST(1, v_bet.req_sel);
    v_target_prod_id := v_bet.ref_prod_id;

    SELECT horarios_json INTO v_target_horarios
    FROM public.loterias_sorteos
    WHERE id = v_target_prod_id;

    SELECT COALESCE(jsonb_agg(sel_val), '[]'::jsonb)
    INTO v_matched
    FROM (
      SELECT DISTINCT sel_val
      FROM jsonb_array_elements_text(COALESCE(v_bet.selecciones_json, '[]'::jsonb)) AS sel_val
      WHERE EXISTS (
        SELECT 1
        FROM public.resultados_sorteos rs
        WHERE rs.producto_id = v_target_prod_id
          AND rs.fecha_sorteo = p_draw_date
          AND rs.hora_sorteo >= v_bet.hora_sorteo
          AND rs.numero_ganador = sel_val
      )
    ) sub;

    v_hits := COALESCE(jsonb_array_length(v_matched), 0);

    SELECT COUNT(*)
    INTO v_remaining
    FROM jsonb_array_elements_text(COALESCE(v_target_horarios, '[]'::jsonb)) AS h
    WHERE h >= v_bet.hora_sorteo
      AND NOT EXISTS (
        SELECT 1
        FROM public.resultados_sorteos rs
        WHERE rs.producto_id = v_target_prod_id
          AND rs.fecha_sorteo = p_draw_date
          AND rs.hora_sorteo = h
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

  -- Contar ganadores directos + tripletas/terminales ganadoras que cerraron en este sorteo
  SELECT
    COUNT(DISTINCT a.ticket_id),
    COALESCE(SUM(a.monto_premio), 0)
  INTO v_win_cnt, v_tot_pay
  FROM public.apuestas a
  JOIN public.tickets t ON t.id = a.ticket_id
  JOIN public.loterias_sorteos ls ON ls.id = a.producto_id
  LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
  WHERE t.estado <> 'anulado'
    AND a.fecha_sorteo = p_draw_date
    AND a.es_ganador = TRUE
    AND (
      (a.producto_id = p_product_id AND a.hora_sorteo = p_draw_time)
      OR (ls.producto_referencia_id = p_product_id AND COALESCE(tj.modo_evaluacion, 'exacto') = 'terminal_2d' AND a.hora_sorteo = p_draw_time)
      OR (
        ls.producto_referencia_id = p_product_id
        AND COALESCE(tj.modo_evaluacion, 'exacto') = 'conjunto_sorteos_dia'
        AND p_winning_number = ANY(
          SELECT jsonb_array_elements_text(COALESCE(a.selecciones_json, '[]'::jsonb))
        )
      )
    );

  RETURN QUERY SELECT COALESCE(v_win_cnt, 0), ROUND(COALESCE(v_tot_pay, 0), 2);
END;
$$;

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
  v_spec JSONB;
  v_date DATE;
  v_time TEXT := TRIM(COALESCE(p_draw_time, ''));
  v_num TEXT;
  v_animal TEXT;
  v_win_count INTEGER := 0;
  v_total_payout NUMERIC := 0;
  v_draw_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol NOT IN ('ROLE_MASTER_ADMIN', 'superbanca', 'banca') THEN
    RAISE EXCEPTION 'Solo Superbanca o Banca pueden cargar resultados y premiar sorteos.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_publicar_resultados') THEN
    RAISE EXCEPTION 'La carga de resultados fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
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

  IF EXISTS (SELECT 1 FROM public.resultados_sorteos WHERE producto_id = p_product_id AND fecha_sorteo = v_date AND hora_sorteo = v_time) THEN
    RAISE EXCEPTION 'Este sorteo ya fue premiado anteriormente.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.resultados_sorteos (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal, 0, 0, v_me.id
  )
  RETURNING id INTO v_draw_id;

  SELECT c.winning_tickets_count, c.total_payout
  INTO v_win_count, v_total_payout
  FROM public.mhplay_evaluate_draw_cascade(p_product_id, v_date, v_time, v_num) c;

  UPDATE public.resultados_sorteos
  SET tickets_ganadores = v_win_count, total_premios = v_total_payout
  WHERE id = v_draw_id;

  INSERT INTO public.sorteo_results (
    producto_id, fecha_sorteo, hora_sorteo, numero_ganador, animal_ganador,
    tickets_ganadores, total_premios, origen, publicado_por_id
  )
  VALUES (
    p_product_id, v_date, v_time, v_num, v_animal,
    v_win_count, v_total_payout, 'manual', v_me.id
  )
  ON CONFLICT (producto_id, fecha_sorteo, hora_sorteo) DO UPDATE SET
    numero_ganador = EXCLUDED.numero_ganador,
    animal_ganador = EXCLUDED.animal_ganador,
    tickets_ganadores = EXCLUDED.tickets_ganadores,
    total_premios = EXCLUDED.total_premios;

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
      WHERE a.fecha_sorteo = v_date
        AND t.estado = 'pagado'
        AND (
          (a.producto_id = p_product_id AND a.hora_sorteo = v_time)
          OR ls.producto_referencia_id = p_product_id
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

-- 12. Actualizar reportes (Ventas por Producto) para incluir game_type_code y game_type_name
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
  v_from DATE := CASE WHEN p_from ~ '^\d{4}-\d{2}-\d{2}$' THEN p_from::DATE ELSE v_today END;
  v_to DATE := CASE WHEN p_to ~ '^\d{4}-\d{2}-\d{2}$' THEN p_to::DATE ELSE v_today END;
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

  WITH scoped_tickets AS (
    SELECT t.*, ag.comision_pct AS agency_commission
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

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;
