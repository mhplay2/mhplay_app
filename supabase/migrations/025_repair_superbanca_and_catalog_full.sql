-- ============================================================================
-- MHplay — Migración 025: Reparación Integral de Catálogo, Productos en
-- Superbanca / Banca / Taquilla .exe y Blindaje de RPCs (Idempotente / Segura)
-- ============================================================================
-- Garantías de seguridad (NO destructiva):
--   * NO borra ni modifica tickets, apuestas, resultados, topes, comisiones,
--     cupos, usuarios ni configuraciones de API / cron.
--   * NO modifica mhplay_get_hierarchy ni las reglas de visibilidad por rol.
--   * Consolida 024 + reparación de superbanca_productos / banca_productos,
--     triggers de auto-asignación, columnas de loterias_sorteos / tipos_juego
--     y blindaje COALESCE para Web y Taquilla Windows (.exe).
-- ============================================================================

-- 1. Asegurar columnas de jerarquía y monedas (idempotente)
ALTER TABLE public.usuarios
  ADD COLUMN IF NOT EXISTS razon_social TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS rif TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS direccion_fiscal TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS telefono_contacto TEXT DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_animalitos NUMERIC(5, 2) DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_animalitos NUMERIC(12, 2) DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS comision_triples NUMERIC(5, 2) DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_triples NUMERIC(12, 2) DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS comision_tripletas NUMERIC(5, 2) DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_tripletas NUMERIC(12, 2) DEFAULT 2000;

ALTER TABLE public.topes_jugada
  ADD COLUMN IF NOT EXISTS moneda TEXT DEFAULT 'BOLIVARES';

-- 2. Asegurar tabla public.tipos_juego y sus 4 tipos base del sistema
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

INSERT INTO public.tipos_juego (
  codigo, nombre, descripcion, selecciones_por_jugada, orden_importa, permite_repetidos,
  formato_numero, conjunto_elementos, modo_evaluacion, multiplicador_defecto,
  comision_base_pct, cupo_base_max, activo, es_sistema
)
VALUES
  ('ANIMALITOS', 'Animalitos', 'Apuesta directa de 1 figura o número por sorteo (0, 00, 01–36 / 01–75).', 1, FALSE, FALSE, 'animalito_2d', 'standard_38', 'exacto', 30, 15, 5000, TRUE, TRUE),
  ('TRIPLES', 'Triples (000–999)', 'Apuesta directa de 3 dígitos (000 a 999) por sorteo.', 1, TRUE, FALSE, 'triple_3d', 'triple_1000', 'exacto', 600, 15, 5000, TRUE, TRUE),
  ('TRIPLETAS', 'Tripletas (3 Selecciones)', 'Combinación de 3 números/animalitos distintos en sorteos del día.', 3, FALSE, FALSE, 'animalito_2d', 'standard_38', 'conjunto_sorteos_dia', 50, 15, 2000, TRUE, TRUE),
  ('TERMINALES', 'Terminales (00–99)', 'Apuesta a los últimos 2 dígitos (00 a 99) del resultado ganador.', 1, TRUE, FALSE, 'dos_digitos', 'terminal_100', 'terminal_2d', 60, 15, 5000, TRUE, TRUE)
ON CONFLICT (codigo) DO NOTHING;

-- 3. Asegurar columnas dinámicas en public.loterias_sorteos
ALTER TABLE public.loterias_sorteos
  ADD COLUMN IF NOT EXISTS auto_premiar_api BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS tipo_juego_id BIGINT REFERENCES public.tipos_juego(id),
  ADD COLUMN IF NOT EXISTS selecciones_por_jugada INTEGER DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS comision_base_pct NUMERIC(5, 2) NOT NULL DEFAULT 15,
  ADD COLUMN IF NOT EXISTS cupo_base_max NUMERIC(12, 2) NOT NULL DEFAULT 5000,
  ADD COLUMN IF NOT EXISTS producto_referencia_id BIGINT REFERENCES public.loterias_sorteos(id) ON DELETE SET NULL;

UPDATE public.loterias_sorteos ls
SET
  tipo_juego_id = COALESCE(
    ls.tipo_juego_id,
    CASE
      WHEN ls.conjunto_animales = 'triple_1000' THEN (SELECT id FROM public.tipos_juego WHERE codigo = 'TRIPLES' LIMIT 1)
      WHEN ls.conjunto_animales IN ('terminal_100', 'centena_100') THEN (SELECT id FROM public.tipos_juego WHERE codigo = 'TERMINALES' LIMIT 1)
      ELSE (SELECT id FROM public.tipos_juego WHERE codigo = 'ANIMALITOS' LIMIT 1)
    END
  ),
  selecciones_por_jugada = COALESCE(ls.selecciones_por_jugada, 1),
  cupo_base_max = COALESCE(NULLIF(ls.cupo_base_max, 0), ls.apuesta_max, 5000)
WHERE ls.tipo_juego_id IS NULL
   OR ls.selecciones_por_jugada IS NULL
   OR ls.cupo_base_max IS NULL
   OR ls.cupo_base_max = 0;

-- 4. Asegurar tablas, RLS y triggers de superbanca_productos y banca_productos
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

-- Triggers automáticos para nuevas Superbancas, Bancas y Productos
CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  IF NEW.rol = 'superbanca' THEN
    INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
    SELECT NEW.id, ls.id, TRUE
    FROM public.loterias_sorteos ls
    ON CONFLICT (superbanca_id, producto_id) DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_superbanca_productos_user ON public.usuarios;
CREATE TRIGGER trg_seed_superbanca_productos_user
AFTER INSERT OR UPDATE OF rol ON public.usuarios
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_user();

CREATE OR REPLACE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_product()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
  INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
  SELECT u.id, NEW.id, TRUE
  FROM public.usuarios u
  WHERE u.rol = 'superbanca'
  ON CONFLICT (superbanca_id, producto_id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_superbanca_productos_product ON public.loterias_sorteos;
CREATE TRIGGER trg_seed_superbanca_productos_product
AFTER INSERT ON public.loterias_sorteos
FOR EACH ROW
EXECUTE FUNCTION public.mhplay_trg_seed_superbanca_productos_on_product();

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

-- Backfill seguro de filas faltantes
INSERT INTO public.superbanca_productos (superbanca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'superbanca'
ON CONFLICT (superbanca_id, producto_id) DO NOTHING;

INSERT INTO public.banca_productos (banca_id, producto_id, habilitado)
SELECT u.id, ls.id, TRUE
FROM public.usuarios u
CROSS JOIN public.loterias_sorteos ls
WHERE u.rol = 'banca'
ON CONFLICT (banca_id, producto_id) DO NOTHING;

-- Auto-reparación NO destructiva:
-- Solo si una Superbanca o Banca quedó con 0 productos habilitados (todos en FALSE),
-- los rehabilita automáticamente sin tocar Superbancas/Bancas con selección parcial.
DO $$
DECLARE
  v_sb RECORD;
  v_bn RECORD;
  v_sb_id BIGINT;
BEGIN
  FOR v_sb IN SELECT id FROM public.usuarios WHERE rol = 'superbanca' LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM public.superbanca_productos sp
      JOIN public.loterias_sorteos ls ON ls.id = sp.producto_id
      WHERE sp.superbanca_id = v_sb.id
        AND sp.habilitado = TRUE
    ) THEN
      UPDATE public.superbanca_productos
      SET habilitado = TRUE, updated_at = NOW()
      WHERE superbanca_id = v_sb.id;
    END IF;
  END LOOP;

  FOR v_bn IN SELECT id FROM public.usuarios WHERE rol = 'banca' LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM public.banca_productos bp
      JOIN public.loterias_sorteos ls ON ls.id = bp.producto_id
      WHERE bp.banca_id = v_bn.id
        AND bp.habilitado = TRUE
        AND ls.activo = TRUE
    ) THEN
      v_sb_id := public.mhplay_get_user_superbanca_id(v_bn.id);
      UPDATE public.banca_productos bp
      SET habilitado = TRUE, updated_at = NOW()
      FROM public.loterias_sorteos ls
      LEFT JOIN public.superbanca_productos sp
        ON sp.superbanca_id = v_sb_id AND sp.producto_id = ls.id
      WHERE bp.banca_id = v_bn.id
        AND bp.producto_id = ls.id
        AND (v_sb_id IS NULL OR COALESCE(sp.habilitado, TRUE) = TRUE);
    END IF;
  END LOOP;
END $$;

-- 5. Blindaje COALESCE en mhplay_format_node, mhplay_format_product,
--    mhplay_get_products, mhplay_get_topes y mhplay_get_printer_settings
CREATE OR REPLACE FUNCTION public.mhplay_format_node(p_u public.usuarios)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_u.id,
    'code', COALESCE(p_u.codigo, ''),
    'name', COALESCE(p_u.nombre, ''),
    'role', COALESCE(p_u.rol, 'agencia'),
    'parent_id', p_u.padre_id,
    'parent_name', (SELECT p.nombre FROM public.usuarios p WHERE p.id = p_u.padre_id),
    'username', COALESCE(p_u.usuario, ''),
    'commission_pct', COALESCE(p_u.comision_pct, 0)::float8,
    'max_bet_limit', COALESCE(p_u.tope_jugada, 5000)::float8,
    'comision_animalitos', COALESCE(p_u.comision_animalitos, p_u.comision_pct, 15)::float8,
    'cupo_animalitos', COALESCE(p_u.cupo_animalitos, p_u.tope_jugada, 5000)::float8,
    'comision_triples', COALESCE(p_u.comision_triples, p_u.comision_pct, 15)::float8,
    'cupo_triples', COALESCE(p_u.cupo_triples, p_u.tope_jugada, 5000)::float8,
    'comision_tripletas', COALESCE(p_u.comision_tripletas, p_u.comision_animalitos, p_u.comision_pct, 15)::float8,
    'cupo_tripletas', COALESCE(p_u.cupo_tripletas, p_u.cupo_animalitos, p_u.tope_jugada, 2000)::float8,
    'active', CASE WHEN COALESCE(p_u.activo, TRUE) THEN 1 ELSE 0 END,
    'device_id', p_u.device_id,
    'locked_at', CASE WHEN p_u.locked_at IS NOT NULL THEN to_char(p_u.locked_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS') ELSE NULL END,
    'razon_social', p_u.razon_social,
    'rif', p_u.rif,
    'direccion_fiscal', p_u.direccion_fiscal,
    'telefono_contacto', p_u.telefono_contacto,
    'created_at', to_char(p_u.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
  );
$$;

CREATE OR REPLACE FUNCTION public.mhplay_format_product(p_ls public.loterias_sorteos)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, extensions
AS $$
  SELECT jsonb_build_object(
    'id', p_ls.id,
    'code', COALESCE(p_ls.codigo, ''),
    'name', COALESCE(p_ls.nombre, ''),
    'payout_multiplier', COALESCE(p_ls.multiplicador, 30)::float8,
    'animal_set', COALESCE(p_ls.conjunto_animales, 'loto_activo_38'),
    'animals', COALESCE(p_ls.animales_json, '[]'::jsonb),
    'draw_times', COALESCE(p_ls.horarios_json, '[]'::jsonb),
    'close_minutes_before', COALESCE(p_ls.minutos_cierre, 5),
    'min_bet', COALESCE(p_ls.apuesta_min, 1)::float8,
    'max_bet', COALESCE(p_ls.apuesta_max, 5000)::float8,
    'currency', COALESCE(p_ls.moneda, 'Bs.'),
    'active', CASE WHEN COALESCE(p_ls.activo, TRUE) THEN 1 ELSE 0 END,
    'is_default', CASE WHEN COALESCE(p_ls.es_default, FALSE) THEN 1 ELSE 0 END,
    'auto_premiar_api', COALESCE(p_ls.auto_premiar_api, FALSE),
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

  IF v_me.rol = 'superbanca' THEN
    v_sb_id := COALESCE(public.mhplay_get_user_superbanca_id(v_me.id), v_me.id);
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

  v_sb_id := public.mhplay_get_user_superbanca_id(v_me.id);
  v_banca_id := CASE
    WHEN v_me.rol = 'banca' THEN v_me.id
    ELSE public.mhplay_get_user_banca_id(v_me.id)
  END;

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
          'moneda', COALESCE(tj.moneda, 'BOLIVARES'),
          'porcentaje', COALESCE(tj.porcentaje, 0)::float8,
          'participa', COALESCE(tj.participa, 0)::float8,
          'limite_minimo', COALESCE(tj.limite_minimo, 0)::float8,
          'venta_fraccion', COALESCE(tj.venta_fraccion, 0)::float8,
          'monto_maximo', COALESCE(tj.monto_maximo, 0)::float8,
          'limite_tiempo', COALESCE(tj.limite_tiempo, 0)::float8,
          'limite_final', COALESCE(tj.limite_final, 0)::float8,
          'limite_terminal', COALESCE(tj.limite_terminal, 0)::float8,
          'activo', COALESCE(tj.activo, TRUE),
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
          tj.moneda,
          tj.numero_animal NULLS FIRST,
          tj.id DESC
      )
      FROM public.topes_jugada tj
      LEFT JOIN public.usuarios u ON u.id = tj.nodo_id
      LEFT JOIN public.loterias_sorteos ls ON ls.id = tj.producto_id
      WHERE v_me.rol = 'ROLE_MASTER_ADMIN'
         OR tj.nodo_id IS NULL
         OR public.mhplay_in_subtree(v_me.id, tj.nodo_id)
         OR public.mhplay_in_subtree(tj.nodo_id, v_me.id)
    ), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.mhplay_get_printer_settings()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  v_me public.usuarios := public.mhplay_current_usuario();
  v_s public.config_impresora;
BEGIN
  IF v_me.id IS NULL THEN
    RAISE EXCEPTION 'Sesión no autenticada.' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO public.config_impresora (nodo_id, titulo_encabezado, subtitulo_encabezado)
  VALUES (v_me.id, UPPER(v_me.nombre), 'Taquilla Oficial de Animalitos')
  ON CONFLICT (nodo_id) DO NOTHING;

  SELECT * INTO v_s FROM public.config_impresora WHERE nodo_id = v_me.id;

  RETURN jsonb_build_object(
    'settings', jsonb_build_object(
      'node_id', COALESCE(v_s.nodo_id, v_me.id),
      'paper_width', COALESCE(v_s.ancho_papel, '58mm'),
      'header_title', COALESCE(v_s.titulo_encabezado, UPPER(v_me.nombre)),
      'header_subtitle', COALESCE(v_s.subtitulo_encabezado, 'Taquilla Oficial de Animalitos'),
      'footer_note', COALESCE(v_s.pie_pagina, 'Conserve su ticket. Valido por 3 dias.'),
      'auto_print', CASE WHEN COALESCE(v_s.auto_imprimir, TRUE) THEN 1 ELSE 0 END,
      'show_qr', CASE WHEN COALESCE(v_s.mostrar_qr, TRUE) THEN 1 ELSE 0 END,
      'copies', COALESCE(v_s.copias, 1)
    )
  );
END;
$$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO anon, authenticated;
NOTIFY pgrst, 'reload schema';
