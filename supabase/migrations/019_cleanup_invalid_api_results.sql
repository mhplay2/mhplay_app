-- ============================================================================
-- MHplay — Migración 019: Limpieza segura de resultados API erróneos/futuros
-- ============================================================================
-- Elimina únicamente resultados con origen = 'api' de la fecha actual (Caracas)
-- que correspondan a horas futuras, horarios fuera de catálogo o que no tengan
-- tickets pagados, para que el motor corregido Lotería de Hoy ↔ TuAzar
-- publique únicamente los resultados oficiales reales.
-- ============================================================================

DO $$
DECLARE
  v_caracas_today DATE := (NOW() AT TIME ZONE 'America/Caracas')::DATE;
  v_caracas_time TEXT := to_char(NOW() AT TIME ZONE 'America/Caracas', 'HH24:MI');
BEGIN
  -- 1. Eliminar resultados futuros o fuera de horario oficial (origen = 'api')
  DELETE FROM public.resultados_sorteos r
  USING public.sorteo_results sr
  JOIN public.loterias_sorteos ls ON ls.id = sr.producto_id
  WHERE r.producto_id = sr.producto_id
    AND r.fecha_sorteo = sr.fecha_sorteo
    AND r.hora_sorteo = sr.hora_sorteo
    AND sr.origen = 'api'
    AND sr.fecha_sorteo = v_caracas_today
    AND (
      sr.hora_sorteo > v_caracas_time
      OR (
        jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)) > 0
        AND NOT EXISTS (
          SELECT 1
          FROM jsonb_array_elements_text(ls.horarios_json) h
          WHERE h = sr.hora_sorteo
        )
      )
      OR NOT EXISTS (
        SELECT 1
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE a.producto_id = sr.producto_id
          AND a.fecha_sorteo = sr.fecha_sorteo
          AND a.hora_sorteo = sr.hora_sorteo
          AND t.estado = 'pagado'
      )
    );

  DELETE FROM public.sorteo_results sr
  USING public.loterias_sorteos ls
  WHERE ls.id = sr.producto_id
    AND sr.origen = 'api'
    AND sr.fecha_sorteo = v_caracas_today
    AND (
      sr.hora_sorteo > v_caracas_time
      OR (
        jsonb_array_length(COALESCE(ls.horarios_json, '[]'::jsonb)) > 0
        AND NOT EXISTS (
          SELECT 1
          FROM jsonb_array_elements_text(ls.horarios_json) h
          WHERE h = sr.hora_sorteo
        )
      )
      OR NOT EXISTS (
        SELECT 1
        FROM public.apuestas a
        JOIN public.tickets t ON t.id = a.ticket_id
        WHERE a.producto_id = sr.producto_id
          AND a.fecha_sorteo = sr.fecha_sorteo
          AND a.hora_sorteo = sr.hora_sorteo
          AND t.estado = 'pagado'
      )
    );

  -- 2. Actualizar endpoint oficial de El Guacharito Millonario si existía en api_providers
  UPDATE public.api_providers
  SET
    endpoint_url = 'https://api.lotterly.co/v1/results/el-guacharito-millonario/',
    tipo = 'custom_json'
  WHERE LOWER(endpoint_url) LIKE '%elguacharitomillonario.com%';
END $$;
