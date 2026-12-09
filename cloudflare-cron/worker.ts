import type {ExtractedDrawItem} from '../src/shared/animalitos';
import {
  DEFAULT_DUAL_SYNC_ENDPOINTS,
  fetchExternalDrawSource,
  getCaracasCurrentTime,
  getCaracasTodayISO,
  reconcileExtractedDraws,
} from '../src/shared/resultsParser';

interface CronEnv {
  SUPABASE_URL: string;
  SUPABASE_PUBLISHABLE_KEY: string;
  MHPLAY_MASTER_USERNAME?: string;
  MHPLAY_MASTER_PASSWORD?: string;
}

interface ScheduledEvent {
  scheduledTime: number;
  cron: string;
}

async function callSupabaseRpc(
  env: CronEnv,
  fnName: string,
  token: string | null,
  params: Record<string, unknown> = {}
): Promise<unknown> {
  const headers: Record<string, string> = {
    apikey: env.SUPABASE_PUBLISHABLE_KEY,
    Authorization: `Bearer ${env.SUPABASE_PUBLISHABLE_KEY}`,
    'Content-Type': 'application/json',
  };
  if (token) headers['x-mhplay-token'] = token;

  const resp = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/${fnName}`, {
    method: 'POST',
    headers,
    body: JSON.stringify(params),
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    throw new Error((data as {message?: string})?.message || `RPC ${fnName} HTTP ${resp.status}`);
  }
  return data;
}

export default {
  async scheduled(_event: ScheduledEvent, env: CronEnv): Promise<void> {
    if (!env.SUPABASE_URL || !env.SUPABASE_PUBLISHABLE_KEY) {
      console.error('Faltan variables SUPABASE_URL o SUPABASE_PUBLISHABLE_KEY.');
      return;
    }
    if (!env.MHPLAY_MASTER_USERNAME || !env.MHPLAY_MASTER_PASSWORD) {
      console.error('Faltan secretos MHPLAY_MASTER_USERNAME / MHPLAY_MASTER_PASSWORD.');
      return;
    }

    const caracasNow = getCaracasCurrentTime();
    if (caracasNow >= '00:30' && caracasNow < '07:30') {
      return;
    }

    const loginRes = (await callSupabaseRpc(env, 'mhplay_login', null, {
      p_username: env.MHPLAY_MASTER_USERNAME,
      p_password: env.MHPLAY_MASTER_PASSWORD,
      p_portal: 'banca',
    })) as {token?: string};

    const masterToken = loginRes?.token;
    if (!masterToken) {
      console.error('No se pudo autenticar el Worker Cron con ROLE_MASTER_ADMIN.');
      return;
    }

    try {
      const targetDate = getCaracasTodayISO();
      const [provRes, prodRes, existingRes] = await Promise.all([
        callSupabaseRpc(env, 'mhplay_master_get_api_providers', masterToken) as Promise<{
          providers?: Array<{
            id: number;
            tipo: 'tuazar' | 'loteriadehoy' | 'custom_json' | 'scraping';
            endpoint_url: string;
            api_token?: string;
            mapeo_productos_json?: Record<string, string>;
            activo: boolean;
          }>;
        }>,
        callSupabaseRpc(env, 'mhplay_get_products_lite', masterToken).catch(() =>
          callSupabaseRpc(env, 'mhplay_get_products', masterToken)
        ) as Promise<{
          products?: Array<{
            id: number;
            code: string;
            active: number;
            auto_premiar_api?: boolean;
            draw_times?: string[];
          }>;
        }>,
        callSupabaseRpc(env, 'mhplay_master_get_sorteo_results', masterToken, {
          p_from: targetDate,
          p_to: targetDate,
          p_product_id: 0,
        }).catch(() => ({results: []})) as Promise<{
          results?: Array<{
            product_code: string;
            draw_date: string;
            draw_time: string;
            winning_number: string;
            origen?: string;
            conciliacion_estado?: string;
            numero_secundario?: string | null;
          }>;
        }>,
      ]);

      const activeProviders = (provRes.providers || []).filter((p) => p.activo);
      const primarySpecs =
        activeProviders.filter((p) => p.tipo !== 'tuazar' && !p.endpoint_url.toLowerCase().includes('tuazar.com')).length > 0
          ? activeProviders.filter((p) => p.tipo !== 'tuazar' && !p.endpoint_url.toLowerCase().includes('tuazar.com'))
          : DEFAULT_DUAL_SYNC_ENDPOINTS.primary.map((d) => ({
              id: undefined,
              tipo: d.tipo,
              endpoint_url: d.url,
              api_token: undefined,
              mapeo_productos_json: {},
            }));

      const secondarySpecs =
        activeProviders.filter((p) => p.tipo === 'tuazar' || p.endpoint_url.toLowerCase().includes('tuazar.com')).length > 0
          ? activeProviders.filter((p) => p.tipo === 'tuazar' || p.endpoint_url.toLowerCase().includes('tuazar.com'))
          : DEFAULT_DUAL_SYNC_ENDPOINTS.secondary.map((d) => ({
              id: undefined,
              tipo: d.tipo,
              endpoint_url: d.url,
              api_token: undefined,
              mapeo_productos_json: {},
            }));

      const [priSettled, secSettled] = await Promise.all([
        Promise.allSettled(
          primarySpecs.map((s) =>
            fetchExternalDrawSource({
              endpoint_url: s.endpoint_url,
              tipo: s.tipo,
              api_token: s.api_token,
              mapeo_productos_json: s.mapeo_productos_json,
              target_date: targetDate,
            })
          )
        ),
        Promise.allSettled(
          secondarySpecs.map((s) =>
            fetchExternalDrawSource({
              endpoint_url: s.endpoint_url,
              tipo: s.tipo,
              api_token: s.api_token,
              mapeo_productos_json: s.mapeo_productos_json,
              target_date: targetDate,
            })
          )
        ),
      ]);

      const primaryItems: ExtractedDrawItem[] = [];
      const secondaryItems: ExtractedDrawItem[] = [];
      const syncLogPromises: Promise<unknown>[] = [];

      priSettled.forEach((r, idx) => {
        const spec = primarySpecs[idx];
        if (r.status === 'fulfilled') {
          const withProv = r.value.extracted.map((item) => ({
            ...item,
            provider_id: spec.id ?? null,
          }));
          primaryItems.push(...withProv);
          if (spec.id) {
            syncLogPromises.push(
              callSupabaseRpc(env, 'mhplay_master_record_api_sync', masterToken, {
                p_provider_id: spec.id,
                p_estado: 'ok',
                p_detalle: `Worker Cron (${targetDate}): ${withProv.length} leídos.`,
              }).catch(() => {})
            );
          }
        } else {
          const errMsg = r.reason instanceof Error ? r.reason.message : 'Error consultando fuente primaria';
          console.error(`[Worker Cron] Error en ${spec.endpoint_url}:`, errMsg);
          if (spec.id) {
            syncLogPromises.push(
              callSupabaseRpc(env, 'mhplay_master_record_api_sync', masterToken, {
                p_provider_id: spec.id,
                p_estado: 'error',
                p_detalle: `Worker Cron (${targetDate}): ${errMsg}`,
              }).catch(() => {})
            );
          }
        }
      });

      secSettled.forEach((r, idx) => {
        const spec = secondarySpecs[idx];
        if (r.status === 'fulfilled') {
          const withProv = r.value.extracted.map((item) => ({
            ...item,
            provider_id: spec.id ?? null,
          }));
          secondaryItems.push(...withProv);
          if (spec.id) {
            syncLogPromises.push(
              callSupabaseRpc(env, 'mhplay_master_record_api_sync', masterToken, {
                p_provider_id: spec.id,
                p_estado: 'ok',
                p_detalle: `Worker Cron (${targetDate}): ${withProv.length} leídos.`,
              }).catch(() => {})
            );
          }
        } else {
          const errMsg = r.reason instanceof Error ? r.reason.message : 'Error consultando fuente secundaria';
          console.error(`[Worker Cron] Error en ${spec.endpoint_url}:`, errMsg);
          if (spec.id) {
            syncLogPromises.push(
              callSupabaseRpc(env, 'mhplay_master_record_api_sync', masterToken, {
                p_provider_id: spec.id,
                p_estado: 'error',
                p_detalle: `Worker Cron (${targetDate}): ${errMsg}`,
              }).catch(() => {})
            );
          }
        }
      });

      const reconciled = reconcileExtractedDraws(primaryItems, secondaryItems);
      const autoProducts = new Map(
        (prodRes.products || [])
          .filter((p) => p.active === 1 && p.auto_premiar_api)
          .map((p) => [p.code.toUpperCase(), p])
      );

      const existingMap = new Map(
        (existingRes.results || []).map((r) => [
          `${r.product_code.toUpperCase()}|${r.draw_date}|${r.draw_time}`,
          r,
        ])
      );

      let publishedOrUpdated = 0;
      for (const item of reconciled) {
        if (item.draw_date !== targetDate) continue;
        if (item.draw_time > caracasNow) continue;
        const prod = autoProducts.get(item.product_code.toUpperCase());
        if (!prod) continue;
        if (prod.draw_times && prod.draw_times.length > 0 && !prod.draw_times.includes(item.draw_time)) {
          continue;
        }
        const existing = existingMap.get(`${prod.code.toUpperCase()}|${item.draw_date}|${item.draw_time}`);
        if (existing) {
          if (existing.origen === 'manual') continue;
          const sameWinner = existing.winning_number === item.winning_number;
          const sameConc =
            (existing.conciliacion_estado || 'unico') === (item.conciliacion_estado ?? 'unico') &&
            (existing.numero_secundario || null) === (item.numero_secundario || null);
          if (sameWinner && sameConc) continue;
        }
        try {
          await callSupabaseRpc(env, 'mhplay_master_publish_or_edit_draw', masterToken, {
            p_product_id: prod.id,
            p_draw_date: item.draw_date,
            p_draw_time: item.draw_time,
            p_winning_number: item.winning_number,
            p_origen: 'api',
            p_provider_id: item.provider_id ?? primarySpecs[0]?.id ?? secondarySpecs[0]?.id ?? null,
            p_raw_payload: item,
            p_skip_if_manual: true,
            p_conciliacion_estado: item.conciliacion_estado ?? 'unico',
            p_fuente_secundaria: item.fuente_secundaria ?? null,
            p_numero_secundario: item.numero_secundario ?? null,
          });
          publishedOrUpdated += 1;
        } catch (pubErr) {
          // Ignorar silenciosamente errores menores de sorteos ya premiados o en curso para no saturar subpeticiones
        }
      }

      if (syncLogPromises.length > 0 && publishedOrUpdated > 0) {
        await Promise.all(syncLogPromises);
      }
    } finally {
      await callSupabaseRpc(env, 'mhplay_logout', masterToken).catch(() => {});
    }
  },
};
