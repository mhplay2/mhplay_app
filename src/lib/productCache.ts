import type {AnimalitoEntry, LotteryProduct} from '../shared/animalitos';
import {SUPABASE_URL} from './supabase';

const CACHE_TTL_MS = 24 * 60 * 60 * 1000; // 24 horas

interface CachedAnimalsEntry {
  savedAt: number;
  code: string;
  count: number;
  animals: AnimalitoEntry[];
}

const memoryCache = new Map<number, CachedAnimalsEntry>();

function getHostScope(): string {
  try {
    return new URL(SUPABASE_URL).host.replace(/[^a-zA-Z0-9._-]/g, '_');
  } catch {
    return 'default';
  }
}

function getStorageKey(productId: number): string {
  return `mhplay_prod_animals_v1_${getHostScope()}_${productId}`;
}

export function getCachedProductAnimals(
  productId: number,
  code: string,
  expectedCount: number
): AnimalitoEntry[] | null {
  const now = Date.now();
  const mem = memoryCache.get(productId);
  if (
    mem &&
    now - mem.savedAt < CACHE_TTL_MS &&
    mem.code === code &&
    (expectedCount === 0 || mem.count === expectedCount)
  ) {
    return mem.animals;
  }

  try {
    const raw = window.localStorage.getItem(getStorageKey(productId));
    if (!raw) return null;
    const parsed = JSON.parse(raw) as CachedAnimalsEntry | null;
    if (
      !parsed ||
      !Array.isArray(parsed.animals) ||
      now - Number(parsed.savedAt || 0) >= CACHE_TTL_MS ||
      parsed.code !== code ||
      (expectedCount > 0 && parsed.count !== expectedCount)
    ) {
      return null;
    }
    memoryCache.set(productId, parsed);
    return parsed.animals;
  } catch {
    return null;
  }
}

export function setCachedProductAnimals(
  productId: number,
  code: string,
  animals: AnimalitoEntry[]
): void {
  if (!Array.isArray(animals) || animals.length === 0) return;
  const entry: CachedAnimalsEntry = {
    savedAt: Date.now(),
    code,
    count: animals.length,
    animals,
  };
  memoryCache.set(productId, entry);
  try {
    window.localStorage.setItem(getStorageKey(productId), JSON.stringify(entry));
  } catch {
    // Ignore localStorage quota exceeded on mobile WebViews; memoryCache still works
  }
}

export function invalidateProductCache(productId?: number): void {
  if (typeof productId === 'number' && Number.isFinite(productId)) {
    memoryCache.delete(productId);
    try {
      window.localStorage.removeItem(getStorageKey(productId));
    } catch {
      // Ignore storage errors
    }
    return;
  }

  memoryCache.clear();
  try {
    const prefix = `mhplay_prod_animals_v1_${getHostScope()}_`;
    for (let i = window.localStorage.length - 1; i >= 0; i--) {
      const k = window.localStorage.key(i);
      if (k && k.startsWith(prefix)) {
        window.localStorage.removeItem(k);
      }
    }
  } catch {
    // Ignore storage errors
  }
}

export function hydrateProductsFromCache(products: LotteryProduct[]): LotteryProduct[] {
  return products.map((prod) => {
    const animals = prod.animals || [];
    const hasEmbeddedImages = animals.some((a) => Boolean(a.image_url?.trim()));
    if (hasEmbeddedImages) {
      setCachedProductAnimals(prod.id, prod.code, animals);
      return prod;
    }
    const needsImages = animals.some((a) => a.has_image && !a.image_url);
    if (!needsImages) {
      return prod;
    }
    const cached = getCachedProductAnimals(prod.id, prod.code, animals.length);
    if (cached) {
      return {...prod, animals: cached};
    }
    return prod;
  });
}
