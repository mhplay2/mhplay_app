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

interface CachedProvider {
  id: number;
  tipo: 'tuazar' | 'loteriadehoy' | 'custom_json' | 'scraping';
  endpoint_url: string;
  api_token?: string;
  mapeo_productos_json?: Record<string, string>;
  activo: boolean;
}

interface CachedProduct {
  id: number;
  code: string;
  active: number;
  auto_premiar_api?: boolean;
  draw_times?: string[];
}

// Caché en memoria del isolate para evitar repetir login/logout y catálogos estáticos cada 5 min
let cachedToken: string | null = null;
let cachedTokenExpiresAt = 0;
let cachedProviders: CachedProvider[] | null = null;
let cachedProvidersExpiresAt = 0;
let cachedProducts: CachedProduct[] | null = null;
let cachedProductsExpiresAt = 0;

const TOKEN_TTL_MS = 15 * 60_000;
const CATALOG_TTL_MS = 15 * 60_000;

async function callSupabaseRpc(
  env: CronEnv,
  fnName: string,
  token: string | null,
  params: Record<string, unknown> = {}
): Promise<unknown> {
  const baseUrl = env.SUPABASE_URL.trim().replace(/\/+$/, '');
  const apiKey = env.SUPABASE_PUBLISHABLE_KEY.trim();
  const headers: Record<string, string> = {
    apikey: apiKey,
    'Content-Type': 'application/json',
  };
  if (token) headers['x-mhplay-token'] = token;

  const resp = await fetch(`${baseUrl}/rest/v1/rpc/${fnName}`, {
    method: 'POST',
    headers,
    body: JSON.stringify(params),
  });
  const data = await resp.json().catch(() => ({}));
  if (!resp.ok) {
    const errMsg = (data as {message?: string})?.message || `RPC ${fnName} HTTP ${resp.status}`;
    const err = new Error(errMsg) as Error & {status?: number};
    err.status = resp.status;
    throw err;
  }
  return data;
}

async function getMasterToken(env: CronEnv, forceNew = false): Promise<string | null> {
  const now = Date.now();
  if (!forceNew && cachedToken && now < cachedTokenExpiresAt) {
    return cachedToken;
  }

  const loginRes = (await callSupabaseRpc(env, 'mhplay_login', null, {
    p_username: env.MHPLAY_MASTER_USERNAME,
    p_password: env.MHPLAY_MASTER_PASSWORD,
    p_portal: 'banca',
    p_device_id: null,
  })) as {token?: string};

  if (!loginRes?.token) {
    cachedToken = null;
    cachedTokenExpiresAt = 0;
    return null;
  }

  cachedToken = loginRes.token;
  cachedTokenExpiresAt = now + TOKEN_TTL_MS;
  return cachedToken;
}

function invalidateSessionCache() {
  cachedToken = null;
  cachedTokenExpiresAt = 0;
}

async function withMasterSession<T>(
  env: CronEnv,
  runner: (token: string) => Promise<T>
): Promise<T | null> {
  const token = await getMasterToken(env, false);
  if (!token) return null;
  try {
    return await runner(token);
  } catch (err) {
    const status = (err as {status?: number})?.status;
    const msg = err instanceof Error ? err.message.toLowerCase() : '';
    if (status === 401 || status === 403 || msg.includes('sesión') || msg.includes('token')) {
      invalidateSessionCache();
      const freshToken = await getMasterToken(env, true);
      if (!freshToken) return null;
      return await runner(freshToken);
    }
    throw err;
  }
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

    const targetDate = getCaracasTodayISO();

    const setup = await withMasterSession(env, async (masterToken) => {
      const now = Date.now();
      const needProviders = !cachedProviders || now >= cachedProvidersExpiresAt;
      const needProducts = !cachedProducts || now >= cachedProductsExpiresAt;

      const [provRes, prodRes, existingRes] = await Promise.all([
        needProviders
          ? (callSupabaseRpc(env, 'mhplay_master_get_api_providers', masterToken) as Promise<{
              providers?: CachedProvider[];
            }>)
          : Promise.resolve({providers: cachedProviders ?? []}),
        needProducts
          ? (callSupabaseRpc(env, 'mhplay_get_products_lite', masterToken).catch(() =>
              callSupabaseRpc(env, 'mhplay_get_products', masterToken)
            ) as Promise<{products?: CachedProduct[]}>)
          : Promise.resolve({products: cachedProducts ?? []}),
        callSupabaseRpc(env, 'mhplay_master_get_sorteo_results', masterToken, {
          p_date: targetDate,
          p_product_id: 0,
          p_from: targetDate,
          p_to: targetDate,
          p_limit: 250,
          p_offset: 0,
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

      if (needProviders && Array.isArray(provRes.providers)) {
        cachedProviders = provRes.providers;
        cachedProvidersExpiresAt = Date.now() + CATALOG_TTL_MS;
      }
      if (needProducts && Array.isArray(prodRes.products)) {
        cachedProducts = prodRes.products;
        cachedProductsExpiresAt = Date.now() + CATALOG_TTL_MS;
      }

      return {
        masterToken,
        providers: cachedProviders ?? [],
        products: cachedProducts ?? [],
        existingResults: existingRes.results || [],
      };
    });

    if (!setup) {
      console.error('No se pudo autenticar el Worker Cron con ROLE_MASTER_ADMIN.');
      return;
    }

    const {masterToken, providers, products, existingResults} = setup;
    const activeProviders = providers.filter((p) => p.activo);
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
      products
        .filter((p) => p.active === 1 && p.auto_premiar_api)
        .map((p) => [p.code.toUpperCase(), p])
    );

    const existingMap = new Map(
      existingResults.map((r) => [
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
      } catch {
        // Ignorar errores menores de sorteos ya premiados o en curso
      }
    }

    if (syncLogPromises.length > 0 && publishedOrUpdated > 0) {
      await Promise.all(syncLogPromises);
    }
  },
};
