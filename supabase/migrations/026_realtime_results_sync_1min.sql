-- MHplay — Migración 026: Sincronización de Resultados cada 1 minuto
-- Script seguro e idempotente (NO borra datos, cupos, usuarios ni configuraciones).

UPDATE public.api_providers
SET intervalo_minutos = 1
WHERE (tipo IN ('tuazar', 'loteriadehoy')
   OR endpoint_url ILIKE '%tuazar.com%'
   OR endpoint_url ILIKE '%loteriadehoy.com%')
  AND intervalo_minutos > 1;
