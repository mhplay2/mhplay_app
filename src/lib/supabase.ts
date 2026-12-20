import {createClient} from '@supabase/supabase-js';

export const SUPABASE_URL =
  import.meta.env.VITE_SUPABASE_URL || 'https://lvzbizypfunuluawljcv.supabase.co';

export const SUPABASE_PUBLISHABLE_KEY =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  'sb_publishable_LyD5A3hRvRx5ePhVyXyjCA_7Fn7rpg4';

// Session token held strictly in memory (never in localStorage or sessionStorage)
let authToken: string | null = null;

export function setAuthToken(token: string | null): void {
  authToken = token;
}

export function getAuthToken(): string | null {
  return authToken;
}

const SAFE_RETRY_RPCS = new Set([
  'mhplay_login',
  'mhplay_auth_status',
  'mhplay_check_topes',
  'mhplay_maestra_sales_report',
  'mhplay_master_risk_monitor',
  'mhplay_verify_ticket',
]);

const RETRYABLE_HTTP_STATUS = new Set([502, 503, 504, 520, 522, 524]);
const READ_TIMEOUT_MS = 25_000;
const WRITE_TIMEOUT_MS = 45_000;
const MAX_SAFE_RETRIES = 2;

export function isTransientNetworkMessage(message: string): boolean {
  const m = message.toLowerCase();
  return (
    m.includes('failed to fetch') ||
    m.includes('networkerror') ||
    m.includes('load failed') ||
    m.includes('fetch failed') ||
    m.includes('network request failed') ||
    m.includes('tiempo de espera agotado')
  );
}

export function friendlyNetworkErrorMessage(isTimeout: boolean): string {
  return isTimeout
    ? 'Tiempo de espera agotado al conectar con el servidor. Tu conexión a internet está lenta o inestable; intenta nuevamente.'
    : 'No se pudo conectar con el servidor (conexión lenta o inestable). Verifica tu internet e intenta nuevamente.';
}

function getRequestUrlString(input: RequestInfo | URL): string {
  if (typeof input === 'string') return input;
  if (input instanceof URL) return input.toString();
  return input.url;
}

function isSafeToRetryRequest(input: RequestInfo | URL, init?: RequestInit): boolean {
  const method = (init?.method || (input instanceof Request ? input.method : 'GET')).toUpperCase();
  if (method === 'GET' || method === 'HEAD' || method === 'OPTIONS') {
    return true;
  }
  if (method !== 'POST') return false;

  try {
    const pathname = new URL(getRequestUrlString(input)).pathname;
    const rpcMatch = pathname.match(/\/rest\/v1\/rpc\/([a-z0-9_]+)$/i);
    if (!rpcMatch) return false;
    const fnName = rpcMatch[1].toLowerCase();
    return (
      SAFE_RETRY_RPCS.has(fnName) ||
      fnName.startsWith('mhplay_get_') ||
      fnName.startsWith('mhplay_master_get_')
    );
  } catch {
    return false;
  }
}

function sleep(ms: number, externalSignal?: AbortSignal | null): Promise<void> {
  return new Promise((resolve, reject) => {
    if (externalSignal?.aborted) {
      reject(externalSignal.reason ?? new DOMException('Aborted', 'AbortError'));
      return;
    }
    const timer = setTimeout(() => {
      externalSignal?.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    const onAbort = () => {
      clearTimeout(timer);
      reject(externalSignal?.reason ?? new DOMException('Aborted', 'AbortError'));
    };
    externalSignal?.addEventListener('abort', onAbort, {once: true});
  });
}

// Custom fetch injects x-mhplay-token without sending sb_publishable_ in Authorization: Bearer,
// adds timeouts, and retries safe reads/login when internet is slow or drops packets.
const mhplayFetch: typeof fetch = async (input, init) => {
  const headers = new Headers(init?.headers || {});
  if (authToken) {
    headers.set('x-mhplay-token', authToken);
  }

  const externalSignal = init?.signal ?? (input instanceof Request ? input.signal : undefined);
  const canRetry = isSafeToRetryRequest(input, init);
  const maxAttempts = canRetry ? MAX_SAFE_RETRIES + 1 : 1;
  const timeoutMs = canRetry ? READ_TIMEOUT_MS : WRITE_TIMEOUT_MS;

  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    const controller = new AbortController();
    let timedOut = false;
    const onExternalAbort = () => controller.abort(externalSignal?.reason);

    if (externalSignal) {
      if (externalSignal.aborted) {
        throw externalSignal.reason ?? new DOMException('Aborted', 'AbortError');
      }
      externalSignal.addEventListener('abort', onExternalAbort, {once: true});
    }

    const timeoutId = setTimeout(() => {
      timedOut = true;
      controller.abort();
    }, timeoutMs);

    try {
      const requestTarget = input instanceof Request && canRetry ? input.clone() : input;
      const response = await fetch(requestTarget, {
        ...init,
        headers,
        signal: controller.signal,
      });

      if (canRetry && RETRYABLE_HTTP_STATUS.has(response.status) && attempt < maxAttempts) {
        await sleep(800 * attempt, externalSignal);
        continue;
      }

      return response;
    } catch (err) {
      if (externalSignal?.aborted) {
        throw err;
      }
      const errMsg = err instanceof Error ? err.message : String(err);
      const isNetworkErr = timedOut || isTransientNetworkMessage(errMsg);
      if (canRetry && isNetworkErr && attempt < maxAttempts) {
        await sleep(800 * attempt, externalSignal);
        continue;
      }
      if (isNetworkErr) {
        throw new Error(friendlyNetworkErrorMessage(timedOut));
      }
      throw err;
    } finally {
      clearTimeout(timeoutId);
      externalSignal?.removeEventListener('abort', onExternalAbort);
    }
  }

  throw new Error(friendlyNetworkErrorMessage(false));
};

export const supabase = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
  auth: {
    persistSession: false,
    autoRefreshToken: false,
    detectSessionInUrl: false,
  },
  global: {
    fetch: mhplayFetch,
  },
});
