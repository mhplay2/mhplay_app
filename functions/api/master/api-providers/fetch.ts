import type {ApiProviderType, ExtractedDrawItem} from '../../../../src/shared/animalitos';
import {
  DEFAULT_DUAL_SYNC_ENDPOINTS,
  fetchExternalDrawSource,
  getCaracasTodayISO,
  reconcileExtractedDraws,
} from '../../../../src/shared/resultsParser';

interface PagesEnv {
  SUPABASE_URL?: string;
  SUPABASE_PUBLISHABLE_KEY?: string;
  VITE_SUPABASE_URL?: string;
  VITE_SUPABASE_PUBLISHABLE_KEY?: string;
}

interface PagesContext {
  request: Request;
  env: PagesEnv;
}

interface ProviderFetchSpec {
  id?: number;
  tipo: ApiProviderType;
  endpoint_url: string;
  api_token?: string;
  mapeo_productos_json?: Record<string, string>;
}

const DEFAULT_SUPABASE_URL = 'https://lvzbizypfunuluawljcv.supabase.co';
const DEFAULT_SUPABASE_KEY = 'sb_publishable_LyD5A3hRvRx5ePhVyXyjCA_7Fn7rpg4';

const tokenVerifyCache = new Map<string, {valid: boolean; expiresAt: number}>();
const crossSyncResultCache = new Map<string, {body: Record<string, unknown>; expiresAt: number}>();
const CROSS_SYNC_CACHE_TTL_MS = 60_000;
const TOKEN_CACHE_TTL_MS = 60_000;

function jsonResponse(body: unknown, status = 200, cacheControl = 'no-store'): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': cacheControl,
    },
  });
}

async function verifyMasterAdminToken(env: PagesEnv, token: string): Promise<boolean> {
  if (!token) return false;
  const now = Date.now();
  const cached = tokenVerifyCache.get(token);
  if (cached && now < cached.expiresAt) {
    return cached.valid;
  }

  const supabaseUrl = env.SUPABASE_URL || env.VITE_SUPABASE_URL || DEFAULT_SUPABASE_URL;
  const supabaseKey =
    env.SUPABASE_PUBLISHABLE_KEY || env.VITE_SUPABASE_PUBLISHABLE_KEY || DEFAULT_SUPABASE_KEY;

  try {
    const resp = await fetch(`${supabaseUrl}/rest/v1/rpc/mhplay_get_my_permissions`, {
      method: 'POST',
      headers: {
        apikey: supabaseKey,
        Authorization: `Bearer ${supabaseKey}`,
        'Content-Type': 'application/json',
        'x-mhplay-token': token,
      },
      body: JSON.stringify({}),
    });
    if (!resp.ok) return false;
    const data = (await resp.json().catch(() => ({}))) as {role?: string};
    const valid = data?.role === 'ROLE_MASTER_ADMIN';
    if (tokenVerifyCache.size > 50) tokenVerifyCache.clear();
    tokenVerifyCache.set(token, {valid, expiresAt: now + TOKEN_CACHE_TTL_MS});
    return valid;
  } catch {
    return false;
  }
}

export const onRequestPost = async (context: PagesContext): Promise<Response> => {
  const token = String(context.request.headers.get('x-mhplay-token') || '').trim();
  const isMaster = await verifyMasterAdminToken(context.env, token);
  if (!isMaster) {
    return jsonResponse({error: 'Acceso exclusivo para ROLE_MASTER_ADMIN autenticado.'}, 403);
  }

  let body: Record<string, unknown> = {};
  try {
    body = (await context.request.json()) as Record<string, unknown>;
  } catch {
    return jsonResponse({error: 'Cuerpo JSON inválido.'}, 400);
  }

  const mode = String(body.mode || 'single');
  const rawTargetDate = body.target_date ? String(body.target_date).slice(0, 10) : '';
  const targetDate = /^\d{4}-\d{2}-\d{2}$/.test(rawTargetDate)
    ? rawTargetDate
    : getCaracasTodayISO();

  if (mode === 'cross_sync') {
    const reqProviders = Array.isArray(body.providers)
      ? (body.providers as ProviderFetchSpec[])
      : [];

    const primarySpecs: ProviderFetchSpec[] = [];
    const secondarySpecs: ProviderFetchSpec[] = [];

    for (const p of reqProviders) {
      if (!p || typeof p.endpoint_url !== 'string' || !p.endpoint_url.trim()) continue;
      if (p.tipo === 'tuazar' || p.endpoint_url.toLowerCase().includes('tuazar.com')) {
        secondarySpecs.push(p);
      } else {
        primarySpecs.push(p);
      }
    }

    if (primarySpecs.length === 0) {
      for (const def of DEFAULT_DUAL_SYNC_ENDPOINTS.primary) {
        primarySpecs.push({tipo: def.tipo, endpoint_url: def.url});
      }
    }
    if (secondarySpecs.length === 0) {
      for (const def of DEFAULT_DUAL_SYNC_ENDPOINTS.secondary) {
        secondarySpecs.push({tipo: def.tipo, endpoint_url: def.url});
      }
    }

    const cacheKey = `${targetDate}|${primarySpecs.map((s) => s.endpoint_url).join(',')}|${secondarySpecs.map((s) => s.endpoint_url).join(',')}`;
    const cachedCross = crossSyncResultCache.get(cacheKey);
    if (cachedCross && Date.now() < cachedCross.expiresAt) {
      return jsonResponse(cachedCross.body, 200, 'private, max-age=60');
    }

    const primaryResults: ExtractedDrawItem[] = [];
    const secondaryResults: ExtractedDrawItem[] = [];
    const sourceErrors: string[] = [];

    const [priSettled, secSettled] = await Promise.all([
      Promise.allSettled(
        primarySpecs.map((spec) =>
          fetchExternalDrawSource({
            endpoint_url: spec.endpoint_url,
            tipo: spec.tipo,
            api_token: spec.api_token,
            mapeo_productos_json: spec.mapeo_productos_json,
            target_date: targetDate,
          })
        )
      ),
      Promise.allSettled(
        secondarySpecs.map((spec) =>
          fetchExternalDrawSource({
            endpoint_url: spec.endpoint_url,
            tipo: spec.tipo,
            api_token: spec.api_token,
            mapeo_productos_json: spec.mapeo_productos_json,
            target_date: targetDate,
          })
        )
      ),
    ]);

    priSettled.forEach((res, idx) => {
      if (res.status === 'fulfilled') {
        primaryResults.push(...res.value.extracted);
      } else {
        sourceErrors.push(
          `${primarySpecs[idx].endpoint_url}: ${
            res.reason instanceof Error ? res.reason.message : 'Error'
          }`
        );
      }
    });

    secSettled.forEach((res, idx) => {
      if (res.status === 'fulfilled') {
        secondaryResults.push(...res.value.extracted);
      } else {
        sourceErrors.push(
          `${secondarySpecs[idx].endpoint_url}: ${
            res.reason instanceof Error ? res.reason.message : 'Error'
          }`
        );
      }
    });

    const reconciled = reconcileExtractedDraws(primaryResults, secondaryResults);
    const coincided = reconciled.filter((r) => r.conciliacion_estado === 'coincide').length;
    const discrepancies = reconciled.filter((r) => r.conciliacion_estado === 'discrepancia').length;
    const singleSource = reconciled.filter((r) => r.conciliacion_estado === 'unico').length;

    const payloadBody = {
      ok: true,
      target_date: targetDate,
      extracted: reconciled,
      stats: {
        primary_count: primaryResults.length,
        secondary_count: secondaryResults.length,
        coincided,
        discrepancies,
        single_source: singleSource,
        source_errors: sourceErrors,
      },
      message: `${reconciled.length} sorteos conciliados (${coincided} coinciden en ambas fuentes, ${singleSource} respaldo/única, ${discrepancies} con diferencia).`,
    };
    if (crossSyncResultCache.size > 20) crossSyncResultCache.clear();
    crossSyncResultCache.set(cacheKey, {
      body: payloadBody,
      expiresAt: Date.now() + CROSS_SYNC_CACHE_TTL_MS,
    });

    return jsonResponse(payloadBody, 200, 'private, max-age=60');
  }

  // Modo proveedor individual
  const endpointUrl = String(body.endpoint_url || '').trim();
  const tipo = (body.tipo as ApiProviderType) || 'custom_json';
  const apiToken = body.api_token ? String(body.api_token) : undefined;
  const mapping =
    body.mapeo_productos_json && typeof body.mapeo_productos_json === 'object'
      ? (body.mapeo_productos_json as Record<string, string>)
      : {};

  try {
    const {extracted} = await fetchExternalDrawSource({
      endpoint_url: endpointUrl,
      tipo,
      api_token: apiToken,
      mapeo_productos_json: mapping,
      target_date: targetDate,
    });
    return jsonResponse({
      ok: true,
      target_date: targetDate,
      extracted,
      message: `${extracted.length} resultado(s) extraído(s) del proveedor.`,
    });
  } catch (err) {
    return jsonResponse(
      {
        error: err instanceof Error ? err.message : 'No se pudo consultar el endpoint externo.',
      },
      400
    );
  }
};
