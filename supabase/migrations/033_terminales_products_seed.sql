-- ============================================================================
-- MHplay — Migración 033: Catálogo Completo de Terminales (00–99) Vinculados
-- a Loterías de Triples + Sincronización de Horarios y Backfill de Cupos
-- ============================================================================
-- Garantías de seguridad (NO destructiva / Idempotente):
--   * NO borra ni modifica tickets, apuestas, resultados ni usuarios existentes.
--   * Crea productos de Terminales (60x, evaluación automática sobre los últimos
--     2 dígitos del Triple ganador vía producto_referencia_id) para cada
--     lotería de Triples (Trío Activo, Triple Fácil, Triple Zulia, Triple Chance,
--     Triple Zamora, etc.).
--   * Copia reglas base de topes_jugada desde la lotería de Triples padre
--     y sincroniza horarios/cierre/estado automáticamente mediante trigger.
-- ============================================================================

-- 1. Asegurar tipo de juego TERMINALES y relajar CHECK heredado en conjunto_animales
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

INSERT INTO public.tipos_juego (
  codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
  formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
  comision_base_pct, cupo_base_max, activo, es_sistema
)
VALUES (
  'TERMINALES',
  'Terminales (00–99)',
  'Apuesta a los últimos 2 dígitos (00 a 99) del resultado ganador.',
  1, TRUE, FALSE, 'dos_digitos', 'terminal_100', 'terminal_2d', 60, 15, 5000, TRUE, TRUE
)
ON CONFLICT (codigo) DO UPDATE SET
  formato_numero = 'dos_digitos',
  conjunto_elementos = 'terminal_100',
  modo_evaluacion = 'terminal_2d',
  selecciones_por_jugada = 1,
  activo = TRUE,
  updated_at = NOW();

-- 2. Generar productos TERMINALES vinculados a cada producto TRIPLES que aún no tenga uno
DO $$
DECLARE
  v_term_id BIGINT;
  v_trip RECORD;
  v_code TEXT;
  v_name TEXT;
  v_suffix INTEGER;
  v_new_prod_id BIGINT;
BEGIN
  SELECT id INTO v_term_id FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1;
  IF v_term_id IS NULL THEN
    RETURN;
  END IF;

  -- Asegurar que productos terminal_100 existentes tengan tipo_juego_id = v_term_id
  UPDATE public.loterias_sorteos
  SET tipo_juego_id = v_term_id,
      selecciones_por_jugada = COALESCE(selecciones_por_jugada, 1)
  WHERE conjunto_animales = 'terminal_100'
    AND (tipo_juego_id IS NULL OR tipo_juego_id <> v_term_id);

  FOR v_trip IN
    SELECT ls.*
    FROM public.loterias_sorteos ls
    LEFT JOIN public.tipos_juego tj ON tj.id = ls.tipo_juego_id
    WHERE (ls.conjunto_animales = 'triple_1000' OR UPPER(COALESCE(tj.codigo, '')) = 'TRIPLES')
      AND COALESCE(ls.selecciones_por_jugada, 1) = 1
    ORDER BY ls.id ASC
  LOOP
    -- Si ya existe un producto de Terminales vinculado a este Triple, sincronizar referencia si hace falta y continuar
    IF EXISTS (
      SELECT 1
      FROM public.loterias_sorteos child
      LEFT JOIN public.tipos_juego ctj ON ctj.id = child.tipo_juego_id
      WHERE child.producto_referencia_id = v_trip.id
        AND (child.conjunto_animales = 'terminal_100' OR UPPER(COALESCE(ctj.codigo, '')) = 'TERMINALES')
    ) THEN
      CONTINUE;
    END IF;

    -- Asignar código y nombre limpios para los Triples conocidos o generar uno único
    CASE UPPER(TRIM(v_trip.codigo))
      WHEN 'TA'   THEN v_code := 'TTA';  v_name := 'Terminal Trío Activo';
      WHEN 'TF'   THEN v_code := 'TTF';  v_name := 'Terminal Triple Fácil';
      WHEN 'TZ'   THEN v_code := 'TTZ';  v_name := 'Terminal Triple Zulia';
      WHEN 'TC'   THEN v_code := 'TTC';  v_name := 'Terminal Triple Chance';
      WHEN 'TZM'  THEN v_code := 'TTZM'; v_name := 'Terminal Triple Zamora';
      WHEN 'TT'   THEN v_code := 'TTT';  v_name := 'Terminal Triple Táchira';
      WHEN 'TDR'  THEN v_code := 'TTDR'; v_name := 'Terminal Triple Dorado';
      WHEN 'TCC'  THEN v_code := 'TTCC'; v_name := 'Terminal Triple Caracas';
      WHEN 'TCL'  THEN v_code := 'TTCL'; v_name := 'Terminal Triple Caliente';
      WHEN 'LRT'  THEN v_code := 'TLRT'; v_name := 'Terminal La Ricachona';
      WHEN 'TPC'  THEN v_code := 'TTPC'; v_name := 'Terminal Triple Centena';
      WHEN 'TLG'  THEN v_code := 'TTLG'; v_name := 'Terminal Triple Lago';
      WHEN 'TGN3' THEN v_code := 'TTGN'; v_name := 'Terminal Triple Gana';
      WHEN 'TGT3' THEN v_code := 'TTGT'; v_name := 'Terminal Triple Gato';
      WHEN 'TFT'  THEN v_code := 'TTFT'; v_name := 'Terminal Triple Fortuna';
      WHEN 'SGN'  THEN v_code := 'TSGN'; v_name := 'Terminal Super Gana';
      WHEN 'NPG'  THEN v_code := 'TNPG'; v_name := 'Terminal Ñapa Gana';
      WHEN 'TPL'  THEN v_code := 'TTPL'; v_name := 'Terminal Triple Popular';
      WHEN 'ARJ3' THEN v_code := 'TARJ'; v_name := 'Terminal El Arrejuntao';
      ELSE
        v_code := LEFT('TM' || REGEXP_REPLACE(UPPER(COALESCE(v_trip.codigo, '')), '[^A-Z0-9]', '', 'g'), 8);
        v_name := LEFT('Terminal ' || TRIM(COALESCE(v_trip.nombre, v_trip.codigo)), 60);
    END CASE;

    -- Si ya existe un producto con ese código y sin referencia, evitar colisión o vincular si corresponde
    v_suffix := 2;
    WHILE EXISTS (SELECT 1 FROM public.loterias_sorteos ex WHERE ex.codigo = v_code) LOOP
      v_code := LEFT('TM' || REGEXP_REPLACE(UPPER(COALESCE(v_trip.codigo, '')), '[^A-Z0-9]', '', 'g'), 6) || v_suffix::TEXT;
      v_suffix := v_suffix + 1;
    END LOOP;

    INSERT INTO public.loterias_sorteos (
      codigo,
      nombre,
      multiplicador,
      conjunto_animales,
      animales_json,
      horarios_json,
      minutos_cierre,
      apuesta_min,
      apuesta_max,
      moneda,
      activo,
      es_default,
      auto_premiar_api,
      tipo_juego_id,
      selecciones_por_jugada,
      comision_base_pct,
      cupo_base_max,
      producto_referencia_id
    )
    VALUES (
      v_code,
      v_name,
      60,
      'terminal_100',
      '[]'::jsonb,
      COALESCE(v_trip.horarios_json, '[]'::jsonb),
      COALESCE(v_trip.minutos_cierre, 5),
      COALESCE(v_trip.apuesta_min, 1),
      COALESCE(v_trip.apuesta_max, 5000),
      COALESCE(v_trip.moneda, 'Bs.'),
      COALESCE(v_trip.activo, TRUE),
      COALESCE(v_trip.es_default, FALSE),
      COALESCE(v_trip.auto_premiar_api, FALSE),
      v_term_id,
      1,
      COALESCE(v_trip.comision_base_pct, 15),
      COALESCE(v_trip.cupo_base_max, v_trip.apuesta_max, 5000),
      v_trip.id
    )
    RETURNING id INTO v_new_prod_id;

    -- Asegurar habilitación en Superbancas y Bancas existentes (respaldo adicional al trigger)
    INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
    SELECT u.id, v_new_prod_id, COALESCE(sp_parent.habilitado, TRUE)
    FROM public.usuarios u
    LEFT JOIN public.superbanca_productos sp_parent
      ON sp_parent.superbanca_id = u.id AND sp_parent.producto_id = v_trip.id
    WHERE u.rol = 'superbanca'
    ON CONFLICT (superbanca_id, producto_id) DO NOTHING;

    INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
    SELECT u.id, v_new_prod_id, COALESCE(bp_parent.habilitado, TRUE)
    FROM public.usuarios u
    LEFT JOIN public.banca_productos bp_parent
      ON bp_parent.banca_id = u.id AND bp_parent.producto_id = v_trip.id
    WHERE u.rol = 'banca'
    ON CONFLICT (banca_id, producto_id) DO NOTHING;
  END LOOP;
END $$;

-- 3. Backfill de reglas generales de topes_jugada desde el Triple padre hacia su Terminal hijo
INSERT INTO public.topes_jugada (
  nodo_id,
  producto_id,
  numero_animal,
  monto_maximo,
  activo,
  creado_por_id,
  moneda,
  porcentaje,
  participa,
  limite_minimo,
  venta_fraccion,
  limite_tiempo,
  limite_final,
  limite_terminal
)
SELECT
  tj.nodo_id,
  term.id,
  NULL,
  tj.monto_maximo,
  tj.activo,
  tj.creado_por_id,
  COALESCE(tj.moneda, 'BOLIVARES'),
  COALESCE(tj.porcentaje, 0),
  COALESCE(tj.participa, 0),
  COALESCE(tj.limite_minimo, 0),
  COALESCE(tj.venta_fraccion, 0),
  COALESCE(tj.limite_tiempo, 0),
  COALESCE(tj.limite_final, 0),
  COALESCE(tj.limite_terminal, 0)
FROM public.topes_jugada tj
JOIN public.loterias_sorteos term
  ON term.producto_referencia_id = tj.producto_id
JOIN public.tipos_juego tterm
  ON tterm.id = term.tipo_juego_id
WHERE tj.numero_animal IS NULL
  AND tj.nodo_id IS NOT NULL
  AND UPPER(tterm.codigo) = 'TERMINALES'
  AND NOT EXISTS (
    SELECT 1
    FROM public.topes_jugada ex
    WHERE ex.nodo_id = tj.nodo_id
      AND ex.producto_id = term.id
      AND COALESCE(ex.moneda, 'BOLIVARES') = COALESCE(tj.moneda, 'BOLIVARES')
      AND COALESCE(ex.numero_animal, '') = ''
  )
ON CONFLICT DO NOTHING;

-- 4. Trigger automático: cuando cambia horario/cierre/moneda/estado de un Triple, sincronizar sus Terminales vinculados
CREATE OR REPLACE FUNCTION public.mhplay_trg_sync_triple_to_terminal_schedule()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_is_triple BOOLEAN := FALSE;
BEGIN
  IF pg_trigger_depth() > 1 THEN
    RETURN NEW;
  END IF;

  SELECT (
    NEW.conjunto_animales = 'triple_1000'
    OR EXISTS (
      SELECT 1 FROM public.tipos_juego tj
      WHERE tj.id = NEW.tipo_juego_id AND UPPER(tj.codigo) = 'TRIPLES'
    )
  )
  INTO v_is_triple;

  IF v_is_triple THEN
    UPDATE public.loterias_sorteos child
    SET
      horarios_json = NEW.horarios_json,
      minutos_cierre = NEW.minutos_cierre,
      moneda = NEW.moneda,
      activo = NEW.activo
    FROM public.tipos_juego ctj
    WHERE child.producto_referencia_id = NEW.id
      AND ctj.id = child.tipo_juego_id
      AND (child.conjunto_animales = 'terminal_100' OR UPPER(ctj.codigo) = 'TERMINALES')
      AND (
        child.horarios_json IS DISTINCT FROM NEW.horarios_json
        OR child.minutos_cierre IS DISTINCT FROM NEW.minutos_cierre
        OR child.moneda IS DISTINCT FROM NEW.moneda
        OR child.activo IS DISTINCT FROM NEW.activo
      );
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_triple_to_terminal_schedule ON public.loterias_sorteos;
CREATE TRIGGER trg_sync_triple_to_terminal_schedule
AFTER UPDATE OF horarios_json, minutos_cierre, moneda, activo ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_sync_triple_to_terminal_schedule();

NOTIFY pgrst, 'reload schema';
