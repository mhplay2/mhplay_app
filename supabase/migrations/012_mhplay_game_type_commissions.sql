-- ============================================================================
-- MHplay — Migración 012: Separación de Comisiones y Cupos por Tipo de Juego
-- (Animalitos vs Triples) en Superbanca, Banca, Listero y Agencia +
-- Propagación Automática a topes_jugada
-- ============================================================================

-- 1. Agregar columnas comision_animalitos, cupo_animalitos, comision_triples, cupo_triples
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.superbancas
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.bancas
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.listeros
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

ALTER TABLE public.agencias
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT NULL;

-- Backfill seguro desde los valores existentes de cada entidad
UPDATE public.usuarios
SET
  comision_animalitos = COALESCE(comision_animalitos, comision_pct, 0),
  cupo_animalitos = COALESCE(cupo_animalitos, GREATEST(1, tope_jugada), 5000),
  comision_triples = COALESCE(comision_triples, comision_pct, 0),
  cupo_triples = COALESCE(cupo_triples, GREATEST(1, tope_jugada), 5000)
WHERE comision_animalitos IS NULL
   OR cupo_animalitos IS NULL
   OR comision_triples IS NULL
   OR cupo_triples IS NULL;

UPDATE public.superbancas sb
SET
  comision_animalitos = COALESCE(sb.comision_animalitos, u.comision_animalitos, 18),
  cupo_animalitos = COALESCE(sb.cupo_animalitos, u.cupo_animalitos, 500000),
  comision_triples = COALESCE(sb.comision_triples, u.comision_triples, 18),
  cupo_triples = COALESCE(sb.cupo_triples, u.cupo_triples, 500000)
FROM public.usuarios u
WHERE sb.usuario_id = u.id;

UPDATE public.bancas b
SET
  comision_animalitos = COALESCE(b.comision_animalitos, b.comision_pct, 10),
  cupo_animalitos = COALESCE(b.cupo_animalitos, GREATEST(1, b.limite_riesgo), 20000),
  comision_triples = COALESCE(b.comision_triples, b.comision_pct, 10),
  cupo_triples = COALESCE(b.cupo_triples, GREATEST(1, b.limite_riesgo), 20000);

UPDATE public.listeros l
SET
  comision_animalitos = COALESCE(l.comision_animalitos, l.comision_pct, 5),
  cupo_animalitos = COALESCE(l.cupo_animalitos, GREATEST(1, l.limite_riesgo), 10000),
  comision_triples = COALESCE(l.comision_triples, l.comision_pct, 5),
  cupo_triples = COALESCE(l.cupo_triples, GREATEST(1, l.limite_riesgo), 10000);

UPDATE public.agencias a
SET
  comision_animalitos = COALESCE(a.comision_animalitos, a.comision_pct, 15),
  cupo_animalitos = COALESCE(a.cupo_animalitos, GREATEST(1, a.tope_jugada), 5000),
  comision_triples = COALESCE(a.comision_triples, a.comision_pct, 15),
  cupo_triples = COALESCE(a.cupo_triples, GREATEST(1, a.tope_jugada), 5000);

ALTER TABLE public.usuarios
  ALTER COLUMN comision_animalitos SET DEFAULT 15,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 5000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 15,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 5000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.superbancas
  ALTER COLUMN comision_animalitos SET DEFAULT 18,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 500000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 18,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 500000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.bancas
  ALTER COLUMN comision_animalitos SET DEFAULT 10,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 20000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 10,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 20000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.listeros
  ALTER COLUMN comision_animalitos SET DEFAULT 5,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 10000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 5,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 10000,
  ALTER COLUMN cupo_triples SET NOT NULL;

ALTER TABLE public.agencias
  ALTER COLUMN comision_animalitos SET DEFAULT 15,
  ALTER COLUMN comision_animalitos SET NOT NULL,
  ALTER COLUMN cupo_animalitos SET DEFAULT 5000,
  ALTER COLUMN cupo_animalitos SET NOT NULL,
  ALTER COLUMN comision_triples SET DEFAULT 15,
  ALTER COLUMN comision_triples SET NOT NULL,
  ALTER COLUMN cupo_triples SET DEFAULT 5000,
  ALTER COLUMN cupo_triples SET NOT NULL;

-- 2. Actualizar mhplay_format_node para exponer los 4 campos por tipo de juego
CREATE OR REPLACE FUNCTION public.mhplay_format_node(p_u public.usuarios)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_u.id,
    'code', p_u.codigo,
    'name', p_u.nombre,
    'role', p_u.rol,
    'parent_id', p_u.padre_id,
    'parent_name', (SELECT p.nombre FROM public.usuarios p WHERE p.id = p_u.padre_id),
    'username', p_u.usuario,
    'commission_pct', p_u.comision_pct::float8,
    'max_bet_limit', p_u.tope_jugada::float8,
    'comision_animalitos', p_u.comision_animalitos::float8,
    'cupo_animalitos', p_u.cupo_animalitos::float8,
    'comision_triples', p_u.comision_triples::float8,
    'cupo_triples', p_u.cupo_triples::float8,
    'active', CASE WHEN p_u.activo THEN 1 ELSE 0 END,
    'device_id', p_u.device_id,
    'locked_at', to_char(p_u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'),
    'razon_social', p_u.razon_social,
    'rif', p_u.rif,
    'direccion_fiscal', p_u.direccion_fiscal,
    'telefono_contacto', p_u.telefono_contacto,
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

-- 3. Actualizar mhplay_clamp_descendant_rules para mantener consistentes ambos tipos de juego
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

-- 4. Helper para propagar automáticamente los valores base de Animalitos y Triples a topes_jugada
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
          monto_maximo = v_cupo,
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
    END LOOP;
  END LOOP;

  RETURN v_count;
END;
$$;

-- 5. Actualizar mhplay_sync_node_base_commission_and_limit para alinear también Animalitos y Triples
DROP FUNCTION IF EXISTS public.mhplay_sync_node_base_commission_and_limit(BIGINT, NUMERIC, NUMERIC);
CREATE OR REPLACE FUNCTION public.mhplay_sync_node_base_commission_and_limit(
  p_node_id BIGINT,
  p_commission_pct NUMERIC,
  p_max_bet_limit NUMERIC,
  p_game_scope TEXT DEFAULT 'ALL'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_updated public.usuarios;
  v_pct NUMERIC := CASE
    WHEN p_commission_pct IS NULL THEN NULL
    ELSE ROUND(GREATEST(0, LEAST(100, p_commission_pct)), 2)
  END;
  v_max NUMERIC := CASE
    WHEN p_max_bet_limit IS NULL THEN NULL
    ELSE ROUND(GREATEST(1, p_max_bet_limit), 2)
  END;
  v_scope TEXT := UPPER(COALESCE(p_game_scope, 'ALL'));
BEGIN
  IF p_node_id IS NULL THEN
    RETURN;
  END IF;

  UPDATE public.usuarios
  SET
    comision_animalitos = CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_pct, comision_animalitos) ELSE comision_animalitos END,
    cupo_animalitos = CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_max, cupo_animalitos) ELSE cupo_animalitos END,
    comision_triples = CASE WHEN v_scope IN ('ALL', 'TRIPLE') THEN COALESCE(v_pct, comision_triples) ELSE comision_triples END,
    cupo_triples = CASE WHEN v_scope IN ('ALL', 'TRIPLE') THEN COALESCE(v_max, cupo_triples) ELSE cupo_triples END,
    comision_pct = CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_pct, comision_pct) ELSE comision_pct END,
    tope_jugada = GREATEST(
      CASE WHEN v_scope IN ('ALL', 'ANIMAL') THEN COALESCE(v_max, cupo_animalitos) ELSE cupo_animalitos END,
      CASE WHEN v_scope IN ('ALL', 'TRIPLE') THEN COALESCE(v_max, cupo_triples) ELSE cupo_triples END
    )
  WHERE id = p_node_id
    AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA')
  RETURNING * INTO v_updated;

  IF v_updated.id IS NULL THEN
    RETURN;
  END IF;

  IF v_updated.rol = 'superbanca' THEN
    UPDATE public.superbancas
    SET
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'banca' THEN
    UPDATE public.bancas
    SET
      comision_pct = v_updated.comision_pct,
      limite_riesgo = v_updated.tope_jugada,
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'listero' THEN
    UPDATE public.listeros
    SET
      comision_pct = v_updated.comision_pct,
      limite_riesgo = v_updated.tope_jugada,
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  ELSIF v_updated.rol = 'agencia' THEN
    UPDATE public.agencias
    SET
      comision_pct = v_updated.comision_pct,
      tope_jugada = v_updated.tope_jugada,
      comision_animalitos = v_updated.comision_animalitos,
      cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples,
      cupo_triples = v_updated.cupo_triples
    WHERE usuario_id = p_node_id;
  END IF;
END;
$$;

-- Actualizar mhplay_bulk_upsert_corporate_config para detectar si solo se guardó Animalitos, Triples o ambos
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
  v_target_ids BIGINT[];
  v_prod_ids BIGINT[];
  v_monedas TEXT[];
  v_prod_id BIGINT;
  v_moneda TEXT;
  v_node_id BIGINT;
  v_updated_count INTEGER := 0;
  v_clamped_count INTEGER := 0;
  v_row_id BIGINT;
  v_has_animal BOOLEAN := FALSE;
  v_has_triple BOOLEAN := FALSE;
  v_scope TEXT := 'ALL';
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
      p_monto_maximo,
      v_scope
    );
  END IF;

  IF COALESCE(p_cascade_children, FALSE) AND COALESCE(array_length(v_target_ids, 1), 0) > 0 THEN
    FOREACH v_node_id IN ARRAY v_target_ids LOOP
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_node_id,
        p_porcentaje,
        p_monto_maximo,
        v_scope
      );
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', ROUND(GREATEST(0, LEAST(100, COALESCE(p_porcentaje, 0))), 2),
    'synced_max_bet_limit', ROUND(GREATEST(1, COALESCE(p_monto_maximo, 500000)), 2)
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
  v_ani_max NUMERIC := 0;
  v_tri_cnt INTEGER := 0;
  v_tri_pct NUMERIC := 0;
  v_tri_max NUMERIC := 0;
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
      v_tri_max := v_tri_max + ROUND(GREATEST(1, v_max), 2);
    ELSE
      v_ani_cnt := v_ani_cnt + 1;
      v_ani_pct := v_ani_pct + ROUND(v_porcentaje, 2);
      v_ani_max := v_ani_max + ROUND(GREATEST(1, v_max), 2);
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
        ROUND(v_ani_max / v_ani_cnt, 2),
        'ANIMAL'
      );
    END IF;
    IF v_tri_cnt > 0 THEN
      PERFORM public.mhplay_sync_node_base_commission_and_limit(
        v_target_id,
        ROUND(v_tri_pct / v_tri_cnt, 2),
        ROUND(v_tri_max / v_tri_cnt, 2),
        'TRIPLE'
      );
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok', TRUE,
    'target_node_id', v_target_id,
    'updated_count', v_updated_count,
    'clamped_count', v_clamped_count,
    'sync_applied', TRUE,
    'synced_commission_pct', CASE WHEN v_ani_cnt > 0 THEN ROUND(v_ani_pct / v_ani_cnt, 2) WHEN v_tri_cnt > 0 THEN ROUND(v_tri_pct / v_tri_cnt, 2) ELSE NULL END,
    'synced_max_bet_limit', CASE WHEN v_ani_cnt > 0 THEN ROUND(v_ani_max / v_ani_cnt, 2) WHEN v_tri_cnt > 0 THEN ROUND(v_tri_max / v_tri_cnt, 2) ELSE NULL END
  );
END;
$$;

-- 6. Actualizar mhplay_create_node con separación Animalitos/Triples + propagación a topes_jugada
DROP FUNCTION IF EXISTS public.mhplay_create_node(TEXT, TEXT, BIGINT, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_create_node(
  p_name TEXT,
  p_role TEXT,
  p_parent_id BIGINT,
  p_username TEXT,
  p_password TEXT,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT NULL,
  p_cupo_animalitos NUMERIC DEFAULT NULL,
  p_comision_triples NUMERIC DEFAULT NULL,
  p_cupo_triples NUMERIC DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_parent public.usuarios;
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_razon TEXT := NULLIF(LEFT(TRIM(COALESCE(p_razon_social, '')), 120), '');
  v_rif TEXT := NULLIF(LEFT(UPPER(TRIM(COALESCE(p_rif, ''))), 40), '');
  v_dir TEXT := NULLIF(LEFT(TRIM(COALESCE(p_direccion_fiscal, '')), 240), '');
  v_tel TEXT := NULLIF(LEFT(TRIM(COALESCE(p_telefono_contacto, '')), 40), '');
  v_com_ani NUMERIC := ROUND(COALESCE(p_comision_animalitos, p_commission_pct, 15), 2);
  v_cupo_ani NUMERIC := ROUND(COALESCE(p_cupo_animalitos, p_max_bet_limit, 5000), 2);
  v_com_tri NUMERIC := ROUND(COALESCE(p_comision_triples, p_commission_pct, 15), 2);
  v_cupo_tri NUMERIC := ROUND(COALESCE(p_cupo_triples, p_max_bet_limit, 5000), 2);
  v_prefix TEXT;
  v_code TEXT;
  v_hash TEXT;
  v_new public.usuarios;
  v_banca_id BIGINT;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Sin permisos para crear cuentas.' USING ERRCODE = 'P0001';
  END IF;
  IF NOT public.mhplay_has_permission(v_me.rol, 'act_crear_nodos') THEN
    RAISE EXCEPTION 'La creación de cuentas en la red fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF p_role NOT IN ('banca', 'listero', 'agencia') THEN
    RAISE EXCEPTION 'Rol destino inválido.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'banca' AND p_role = 'banca' THEN
    RAISE EXCEPTION 'No tienes permisos para crear Bancas.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol = 'listero' AND p_role <> 'agencia' THEN
    RAISE EXCEPTION 'Un Listero solo puede crear Agencias / Taquillas.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre comercial válido.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_user) < 3 THEN
    RAISE EXCEPTION 'El usuario debe tener al menos 3 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
    RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
  END IF;
  IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
    RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_parent_id) THEN
    RAISE EXCEPTION 'No puedes asignar cuentas fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_parent
  FROM public.usuarios
  WHERE id = p_parent_id AND activo = TRUE AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_parent.id IS NULL THEN
    RAISE EXCEPTION 'El superior seleccionado no existe o está suspendido.' USING ERRCODE = 'P0001';
  END IF;

  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_prefix := CASE p_role WHEN 'banca' THEN 'BN' WHEN 'listero' THEN 'LS' ELSE 'AG' END;
  v_code := v_prefix || '-' || UPPER(SUBSTR(encode(extensions.gen_random_bytes(3), 'hex'), 1, 5));
  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash,
    comision_pct, tope_jugada,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    activo, razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_code, v_name, p_role, v_parent.id, v_user, v_hash,
    v_com_ani, GREATEST(v_cupo_ani, v_cupo_tri),
    v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
    TRUE, v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_new;

  IF p_role = 'banca' THEN
    INSERT INTO public.bancas (
      usuario_id, superbanca_id, nombre, comision_pct, limite_riesgo,
      comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
      v_razon, v_rif, v_dir, v_tel
    );
  ELSIF p_role = 'listero' THEN
    INSERT INTO public.listeros (
      usuario_id, banca_id, nombre, comision_pct, limite_riesgo,
      comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
      v_razon, v_rif, v_dir, v_tel
    );
  ELSIF p_role = 'agencia' THEN
    v_banca_id := v_parent.padre_id;
    INSERT INTO public.agencias (
      usuario_id, listero_id, banca_id, nombre, comision_pct, tope_jugada,
      comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
      razon_social, rif, direccion_fiscal, telefono_contacto
    )
    VALUES (
      v_new.id, v_parent.id, v_banca_id, v_new.nombre, v_new.comision_pct, v_new.tope_jugada,
      v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
      v_razon, v_rif, v_dir, v_tel
    );
    INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
    VALUES (v_new.id, UPPER(v_new.nombre), 'Taquilla Oficial de Animalitos')
    ON CONFLICT (nodo_id) DO NOTHING;
  END IF;

  PERFORM public.mhplay_propagate_entity_game_type_defaults(
    v_new.id,
    v_me.id,
    v_com_ani,
    v_cupo_ani,
    v_com_tri,
    v_cupo_tri
  );

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_new));
END;
$$;

-- 7. Actualizar mhplay_update_node con separación Animalitos/Triples + propagación a topes_jugada
DROP FUNCTION IF EXISTS public.mhplay_update_node(BIGINT, TEXT, NUMERIC, NUMERIC, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_update_node(
  p_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_commission_pct NUMERIC DEFAULT NULL,
  p_max_bet_limit NUMERIC DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT NULL,
  p_cupo_animalitos NUMERIC DEFAULT NULL,
  p_comision_triples NUMERIC DEFAULT NULL,
  p_cupo_triples NUMERIC DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_hash TEXT;
  v_razon TEXT;
  v_rif TEXT;
  v_dir TEXT;
  v_tel TEXT;
  v_has_game_config BOOLEAN := FALSE;
  v_com_ani NUMERIC;
  v_cupo_ani NUMERIC;
  v_com_tri NUMERIC;
  v_cupo_tri NUMERIC;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol IN ('agencia', 'ROLE_SUPERBANCA_MAESTRA') THEN
    RAISE EXCEPTION 'Sin permisos administrativos de modificación.' USING ERRCODE = 'P0001';
  END IF;
  IF p_id = v_me.id THEN
    RAISE EXCEPTION 'No puedes modificar tu propia cuenta desde aquí.' USING ERRCODE = 'P0001';
  END IF;
  IF p_active IS NOT NULL AND NOT public.mhplay_has_permission(v_me.rol, 'act_suspender_nodos') THEN
    RAISE EXCEPTION 'La suspensión o reactivación de cuentas fue restringida por el administrador Máster.' USING ERRCODE = 'P0001';
  END IF;
  IF v_me.rol <> 'ROLE_MASTER_ADMIN' AND NOT public.mhplay_in_subtree(v_me.id, p_id) THEN
    RAISE EXCEPTION 'Nodo fuera de tu red.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_id AND rol NOT IN ('ROLE_MASTER_ADMIN', 'ROLE_SUPERBANCA_MAESTRA');
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Cuenta no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  v_has_game_config :=
    p_comision_animalitos IS NOT NULL
    OR p_cupo_animalitos IS NOT NULL
    OR p_comision_triples IS NOT NULL
    OR p_cupo_triples IS NOT NULL
    OR p_commission_pct IS NOT NULL
    OR p_max_bet_limit IS NOT NULL;

  v_com_ani := ROUND(COALESCE(p_comision_animalitos, p_commission_pct, v_target.comision_animalitos), 2);
  v_cupo_ani := ROUND(COALESCE(p_cupo_animalitos, p_max_bet_limit, v_target.cupo_animalitos), 2);
  v_com_tri := ROUND(COALESCE(p_comision_triples, p_commission_pct, v_target.comision_triples), 2);
  v_cupo_tri := ROUND(COALESCE(p_cupo_triples, p_max_bet_limit, v_target.cupo_triples), 2);

  IF v_has_game_config THEN
    IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
      RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
    END IF;
    IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
      RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_razon := CASE WHEN p_razon_social IS NULL THEN v_target.razon_social ELSE NULLIF(LEFT(TRIM(p_razon_social), 120), '') END;
  v_rif   := CASE WHEN p_rif IS NULL THEN v_target.rif ELSE NULLIF(LEFT(UPPER(TRIM(p_rif)), 40), '') END;
  v_dir   := CASE WHEN p_direccion_fiscal IS NULL THEN v_target.direccion_fiscal ELSE NULLIF(LEFT(TRIM(p_direccion_fiscal), 240), '') END;
  v_tel   := CASE WHEN p_telefono_contacto IS NULL THEN v_target.telefono_contacto ELSE NULLIF(LEFT(TRIM(p_telefono_contacto), 40), '') END;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    comision_pct = CASE WHEN v_has_game_config THEN v_com_ani ELSE v_target.comision_pct END,
    tope_jugada = CASE WHEN v_has_game_config THEN GREATEST(v_cupo_ani, v_cupo_tri) ELSE v_target.tope_jugada END,
    comision_animalitos = v_com_ani,
    cupo_animalitos = v_cupo_ani,
    comision_triples = v_com_tri,
    cupo_triples = v_cupo_tri,
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash,
    razon_social = v_razon,
    rif = v_rif,
    direccion_fiscal = v_dir,
    telefono_contacto = v_tel
  WHERE id = p_id
  RETURNING * INTO v_updated;

  UPDATE public.superbancas
  SET nombre = v_updated.nombre, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.bancas
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.listeros
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, limite_riesgo = v_updated.tope_jugada, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  UPDATE public.agencias
  SET nombre = v_updated.nombre, comision_pct = v_updated.comision_pct, tope_jugada = v_updated.tope_jugada, activo = v_updated.activo,
      comision_animalitos = v_updated.comision_animalitos, cupo_animalitos = v_updated.cupo_animalitos,
      comision_triples = v_updated.comision_triples, cupo_triples = v_updated.cupo_triples,
      razon_social = v_updated.razon_social, rif = v_updated.rif,
      direccion_fiscal = v_updated.direccion_fiscal, telefono_contacto = v_updated.telefono_contacto
  WHERE usuario_id = p_id;

  IF v_has_game_config THEN
    PERFORM public.mhplay_propagate_entity_game_type_defaults(
      v_updated.id,
      v_me.id,
      v_updated.comision_animalitos,
      v_updated.cupo_animalitos,
      v_updated.comision_triples,
      v_updated.cupo_triples
    );
  END IF;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_id;
  END IF;

  RETURN jsonb_build_object('node', public.mhplay_format_node(v_updated));
END;
$$;

-- 8. Actualizar Módulo Máster Superbancas (get / create / update) con Animalitos & Triples
CREATE OR REPLACE FUNCTION public.mhplay_master_get_superbancas()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  RETURN jsonb_build_object(
    'superbancas', COALESCE((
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
          'bancas_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'banca' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'listeros_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'listero' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'agencias_count', (
            SELECT COUNT(*) FROM public.usuarios c
            WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(u.id, c.id)
          ),
          'created_at', to_char(u.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
        )
        ORDER BY u.id ASC
      )
      FROM public.usuarios u
      LEFT JOIN public.superbancas sb ON sb.usuario_id = u.id
      WHERE u.rol = 'superbanca'
    ), '[]'::jsonb)
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_master_create_superbanca(TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_master_create_superbanca(
  p_name TEXT,
  p_code TEXT,
  p_username TEXT,
  p_password TEXT,
  p_credit_limit NUMERIC DEFAULT 50000,
  p_currency TEXT DEFAULT 'Bs.',
  p_active BOOLEAN DEFAULT TRUE,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT 18,
  p_cupo_animalitos NUMERIC DEFAULT 500000,
  p_comision_triples NUMERIC DEFAULT 18,
  p_cupo_triples NUMERIC DEFAULT 500000
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_name TEXT := LEFT(TRIM(COALESCE(p_name, '')), 60);
  v_code TEXT := LEFT(REGEXP_REPLACE(UPPER(TRIM(COALESCE(p_code, ''))), '[^A-Z0-9_-]', '', 'g'), 20);
  v_user TEXT := LOWER(TRIM(COALESCE(p_username, '')));
  v_curr TEXT := LEFT(COALESCE(NULLIF(TRIM(p_currency), ''), 'Bs.'), 10);
  v_limit NUMERIC := ROUND(GREATEST(1, COALESCE(p_credit_limit, 50000)), 2);
  v_active BOOLEAN := COALESCE(p_active, TRUE);
  v_com_ani NUMERIC := ROUND(COALESCE(p_comision_animalitos, 18), 2);
  v_cupo_ani NUMERIC := ROUND(COALESCE(p_cupo_animalitos, 500000), 2);
  v_com_tri NUMERIC := ROUND(COALESCE(p_comision_triples, 18), 2);
  v_cupo_tri NUMERIC := ROUND(COALESCE(p_cupo_triples, 500000), 2);
  v_razon TEXT := NULLIF(LEFT(TRIM(COALESCE(p_razon_social, '')), 120), '');
  v_rif TEXT := NULLIF(LEFT(UPPER(TRIM(COALESCE(p_rif, ''))), 40), '');
  v_dir TEXT := NULLIF(LEFT(TRIM(COALESCE(p_direccion_fiscal, '')), 240), '');
  v_tel TEXT := NULLIF(LEFT(TRIM(COALESCE(p_telefono_contacto, '')), 40), '');
  v_hash TEXT;
  v_new public.usuarios;
  v_sb public.superbancas;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_name) < 2 THEN
    RAISE EXCEPTION 'Ingresa un nombre válido para la Superbanca.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(v_code) < 2 THEN
    RAISE EXCEPTION 'Ingresa un código único válido (ej. SB-02).' USING ERRCODE = 'P0001';
  END IF;
  IF v_user !~ '^[a-z0-9._-]{3,40}$' THEN
    RAISE EXCEPTION 'El usuario administrador debe tener entre 3 y 40 caracteres alfanuméricos.' USING ERRCODE = 'P0001';
  END IF;
  IF LENGTH(COALESCE(p_password, '')) < 6 THEN
    RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
  END IF;
  IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
    RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
  END IF;
  IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
    RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE codigo = v_code) OR EXISTS (SELECT 1 FROM public.superbancas WHERE codigo = v_code) THEN
    RAISE EXCEPTION 'Ya existe una entidad con el código "%".', v_code USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM public.usuarios WHERE usuario = v_user) THEN
    RAISE EXCEPTION 'El usuario "%" ya está en uso.', v_user USING ERRCODE = 'P0001';
  END IF;

  v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));

  INSERT INTO public.usuarios (
    codigo, nombre, rol, padre_id, usuario, clave_hash,
    comision_pct, tope_jugada,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    activo, razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_code, v_name, 'superbanca', NULL, v_user, v_hash,
    v_com_ani, v_limit,
    v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
    v_active, v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_new;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_new.id, v_code, v_name, v_limit, v_curr, v_active, v_me.id,
    v_com_ani, v_cupo_ani, v_com_tri, v_cupo_tri,
    v_razon, v_rif, v_dir, v_tel
  )
  RETURNING * INTO v_sb;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_new.id, UPPER(v_name), 'Superbanca · Red de Loterías')
  ON CONFLICT (nodo_id) DO NOTHING;

  PERFORM public.mhplay_propagate_entity_game_type_defaults(
    v_new.id,
    v_me.id,
    v_com_ani,
    v_cupo_ani,
    v_com_tri,
    v_cupo_tri
  );

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_new.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_new.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_new.activo,
      'comision_animalitos', v_sb.comision_animalitos::float8,
      'cupo_animalitos', v_sb.cupo_animalitos::float8,
      'comision_triples', v_sb.comision_triples::float8,
      'cupo_triples', v_sb.cupo_triples::float8,
      'razon_social', v_new.razon_social,
      'rif', v_new.rif,
      'direccion_fiscal', v_new.direccion_fiscal,
      'telefono_contacto', v_new.telefono_contacto,
      'bancas_count', 0,
      'listeros_count', 0,
      'agencias_count', 0,
      'created_at', to_char(v_new.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

DROP FUNCTION IF EXISTS public.mhplay_master_update_superbanca(BIGINT, TEXT, NUMERIC, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT, TEXT);
CREATE OR REPLACE FUNCTION public.mhplay_master_update_superbanca(
  p_usuario_id BIGINT,
  p_name TEXT DEFAULT NULL,
  p_credit_limit NUMERIC DEFAULT NULL,
  p_currency TEXT DEFAULT NULL,
  p_active BOOLEAN DEFAULT NULL,
  p_password TEXT DEFAULT NULL,
  p_razon_social TEXT DEFAULT NULL,
  p_rif TEXT DEFAULT NULL,
  p_direccion_fiscal TEXT DEFAULT NULL,
  p_telefono_contacto TEXT DEFAULT NULL,
  p_comision_animalitos NUMERIC DEFAULT NULL,
  p_cupo_animalitos NUMERIC DEFAULT NULL,
  p_comision_triples NUMERIC DEFAULT NULL,
  p_cupo_triples NUMERIC DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_target public.usuarios;
  v_updated public.usuarios;
  v_sb public.superbancas;
  v_hash TEXT;
  v_razon TEXT;
  v_rif TEXT;
  v_dir TEXT;
  v_tel TEXT;
  v_has_game_config BOOLEAN := FALSE;
  v_com_ani NUMERIC;
  v_cupo_ani NUMERIC;
  v_com_tri NUMERIC;
  v_cupo_tri NUMERIC;
BEGIN
  IF v_me.id IS NULL OR v_me.rol <> 'ROLE_MASTER_ADMIN' THEN
    RAISE EXCEPTION 'Acceso exclusivo para ROLE_MASTER_ADMIN.' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO v_target FROM public.usuarios WHERE id = p_usuario_id AND rol = 'superbanca';
  IF v_target.id IS NULL THEN
    RAISE EXCEPTION 'Superbanca no encontrada.' USING ERRCODE = 'P0001';
  END IF;

  IF p_password IS NOT NULL AND LENGTH(TRIM(p_password)) > 0 THEN
    IF LENGTH(p_password) < 6 THEN
      RAISE EXCEPTION 'La contraseña debe tener al menos 6 caracteres.' USING ERRCODE = 'P0001';
    END IF;
    v_hash := extensions.crypt(p_password, extensions.gen_salt('bf', 10));
  ELSE
    v_hash := v_target.clave_hash;
  END IF;

  v_has_game_config :=
    p_comision_animalitos IS NOT NULL
    OR p_cupo_animalitos IS NOT NULL
    OR p_comision_triples IS NOT NULL
    OR p_cupo_triples IS NOT NULL;

  v_com_ani := ROUND(COALESCE(p_comision_animalitos, v_target.comision_animalitos), 2);
  v_cupo_ani := ROUND(COALESCE(p_cupo_animalitos, v_target.cupo_animalitos), 2);
  v_com_tri := ROUND(COALESCE(p_comision_triples, v_target.comision_triples), 2);
  v_cupo_tri := ROUND(COALESCE(p_cupo_triples, v_target.cupo_triples), 2);

  IF v_has_game_config THEN
    IF v_com_ani < 0 OR v_com_ani > 100 OR v_com_tri < 0 OR v_com_tri > 100 THEN
      RAISE EXCEPTION 'Las comisiones de Animalitos y Triples deben estar entre 0%% y 100%%.' USING ERRCODE = 'P0001';
    END IF;
    IF v_cupo_ani < 1 OR v_cupo_tri < 1 THEN
      RAISE EXCEPTION 'Los cupos máximos de Animalitos y Triples deben ser mayores o iguales a 1.' USING ERRCODE = 'P0001';
    END IF;
  END IF;

  v_razon := CASE WHEN p_razon_social IS NULL THEN v_target.razon_social ELSE NULLIF(LEFT(TRIM(p_razon_social), 120), '') END;
  v_rif   := CASE WHEN p_rif IS NULL THEN v_target.rif ELSE NULLIF(LEFT(UPPER(TRIM(p_rif)), 40), '') END;
  v_dir   := CASE WHEN p_direccion_fiscal IS NULL THEN v_target.direccion_fiscal ELSE NULLIF(LEFT(TRIM(p_direccion_fiscal), 240), '') END;
  v_tel   := CASE WHEN p_telefono_contacto IS NULL THEN v_target.telefono_contacto ELSE NULLIF(LEFT(TRIM(p_telefono_contacto), 40), '') END;

  UPDATE public.usuarios
  SET
    nombre = COALESCE(NULLIF(LEFT(TRIM(p_name), 60), ''), v_target.nombre),
    tope_jugada = COALESCE(GREATEST(1, ROUND(p_credit_limit, 2)), v_target.tope_jugada),
    comision_pct = CASE WHEN v_has_game_config THEN v_com_ani ELSE v_target.comision_pct END,
    comision_animalitos = v_com_ani,
    cupo_animalitos = v_cupo_ani,
    comision_triples = v_com_tri,
    cupo_triples = v_cupo_tri,
    activo = COALESCE(p_active, v_target.activo),
    clave_hash = v_hash,
    razon_social = v_razon,
    rif = v_rif,
    direccion_fiscal = v_dir,
    telefono_contacto = v_tel
  WHERE id = p_usuario_id
  RETURNING * INTO v_updated;

  INSERT INTO public.superbancas (
    usuario_id, codigo, nombre, limite_credito_global, moneda_defecto, activo, creado_por_id,
    comision_animalitos, cupo_animalitos, comision_triples, cupo_triples,
    razon_social, rif, direccion_fiscal, telefono_contacto
  )
  VALUES (
    v_updated.id, v_updated.codigo, v_updated.nombre, v_updated.tope_jugada,
    COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), 'Bs.'), v_updated.activo, v_me.id,
    v_updated.comision_animalitos, v_updated.cupo_animalitos, v_updated.comision_triples, v_updated.cupo_triples,
    v_updated.razon_social, v_updated.rif, v_updated.direccion_fiscal, v_updated.telefono_contacto
  )
  ON CONFLICT (usuario_id) DO UPDATE SET
    nombre = v_updated.nombre,
    limite_credito_global = v_updated.tope_jugada,
    moneda_defecto = COALESCE(NULLIF(LEFT(TRIM(p_currency), 10), ''), public.superbancas.moneda_defecto),
    comision_animalitos = v_updated.comision_animalitos,
    cupo_animalitos = v_updated.cupo_animalitos,
    comision_triples = v_updated.comision_triples,
    cupo_triples = v_updated.cupo_triples,
    activo = v_updated.activo,
    razon_social = v_updated.razon_social,
    rif = v_updated.rif,
    direccion_fiscal = v_updated.direccion_fiscal,
    telefono_contacto = v_updated.telefono_contacto,
    updated_at = NOW()
  RETURNING * INTO v_sb;

  IF v_has_game_config THEN
    PERFORM public.mhplay_propagate_entity_game_type_defaults(
      v_updated.id,
      v_me.id,
      v_updated.comision_animalitos,
      v_updated.cupo_animalitos,
      v_updated.comision_triples,
      v_updated.cupo_triples
    );
  END IF;

  IF NOT v_updated.activo THEN
    DELETE FROM public.sesiones WHERE usuario_id = p_usuario_id;
  END IF;

  RETURN jsonb_build_object(
    'superbanca', jsonb_build_object(
      'id', v_sb.id,
      'usuario_id', v_updated.id,
      'code', v_sb.codigo,
      'name', v_sb.nombre,
      'username', v_updated.usuario,
      'credit_limit', v_sb.limite_credito_global::float8,
      'currency', v_sb.moneda_defecto,
      'active', v_updated.activo,
      'comision_animalitos', v_sb.comision_animalitos::float8,
      'cupo_animalitos', v_sb.cupo_animalitos::float8,
      'comision_triples', v_sb.comision_triples::float8,
      'cupo_triples', v_sb.cupo_triples::float8,
      'razon_social', v_updated.razon_social,
      'rif', v_updated.rif,
      'direccion_fiscal', v_updated.direccion_fiscal,
      'telefono_contacto', v_updated.telefono_contacto,
      'bancas_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'banca' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'listeros_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'listero' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'agencias_count', (SELECT COUNT(*) FROM public.usuarios c WHERE c.rol = 'agencia' AND public.mhplay_in_subtree(v_updated.id, c.id)),
      'created_at', to_char(v_updated.created_at AT TIME ZONE 'America/Caracas', 'YYYY-MM-DD HH24:MI:SS')
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;
