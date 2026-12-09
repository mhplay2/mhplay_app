-- ============================================================================
-- MHplay — Migración 024: Blindaje COALESCE en mhplay_format_product,
-- mhplay_get_topes y mhplay_get_printer_settings (sin nulos en campos numéricos)
-- ============================================================================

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
