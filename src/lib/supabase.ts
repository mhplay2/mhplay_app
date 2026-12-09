import {createClient} from '@supabase/supabase-js';

export const SUPABASE_URL =
  import.meta.env.VITE_SUPABASE_URL || 'https://gfyklenmryccqyfgxqxq.supabase.co';

export const SUPABASE_PUBLISHABLE_KEY =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
  'sb_publishable_rVQ51cVdyeaNUjvikCSutA_R4cv1Nnu';

// Session token held strictly in memory (never in localStorage or sessionStorage)
let authToken: string | null = null;

export function setAuthToken(token: string | null): void {
  authToken = token;
}

export function getAuthToken(): string | null {
  return authToken;
}

// Custom fetch injects x-mhplay-token without sending sb_publishable_ in Authorization: Bearer
const mhplayFetch: typeof fetch = (input, init) => {
  const headers = new Headers(init?.headers || {});
  if (authToken) {
    headers.set('x-mhplay-token', authToken);
  }
  return fetch(input, {
    ...init,
    headers,
  });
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
