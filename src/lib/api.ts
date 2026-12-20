import {
  getProductGameTypeCode,
  getProductGameTypeLabel,
  type AnimalSet,
  type AnimalitoEntry,
  type ApiProvider,
  type ApiProviderType,
  type BancaProductItem,
  type BancaProductSummary,
  type BancaProductsResponse,
  type ConciliacionEstado,
  CorporateBulkResponse,
  CorporateConfigRowPayload,
  CuposStatusResponse,
  DrawResult,
  EffectivePermissions,
  ExtractedDrawItem,
  GameEvaluationMode,
  GameNumberFormat,
  GameTypeDefinition,
  HierarchyNode,
  LotteryProduct,
  MaestraSalesReportResponse,
  MasterDrawResult,
  MasterMaestraAccount,
  MasterRiskLimit,
  MasterRiskMonitorResponse,
  MasterSuperbanca,
  MasterSuperbancaProductsResponse,
  PrinterSettings,
  RbacManageableRole,
  RbacPermissionKey,
  RbacPermissionRow,
  Role,
  SalesReportResponse,
  Ticket,
  TopeJugada,
} from '../shared/animalitos';
import {invalidateProductCache} from './productCache';
import {
  friendlyNetworkErrorMessage,
  getAuthToken,
  isTransientNetworkMessage,
  setAuthToken,
  supabase,
} from './supabase';

export {getAuthToken, setAuthToken};

export class SchemaNotMigratedError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'SchemaNotMigratedError';
  }
}

// ============================================================================
// Caché en memoria + deduplicación de peticiones para tablas estáticas
// Reduce al mínimo el consumo de Supabase Egress en sesiones activas.
// ============================================================================
interface StaticCacheEntry {
  expiresAt: number;
  tokenScope: string;
  value: unknown;
}

const staticMemCache = new Map<string, StaticCacheEntry>();
const inFlightRpcMap = new Map<string, Promise<unknown>>();

function getCurrentTokenScope(): string {
  return getAuthToken() || 'anon';
}

export function clearApiStaticCache(keyPrefix?: string): void {
  if (!keyPrefix) {
    staticMemCache.clear();
    inFlightRpcMap.clear();
    return;
  }
  const matchesKey = (k: string) => {
    if (k.startsWith(keyPrefix)) return true;
    const sepIdx = k.indexOf(':');
    return sepIdx !== -1 && k.slice(sepIdx + 1).startsWith(keyPrefix);
  };
  for (const k of Array.from(staticMemCache.keys())) {
    if (matchesKey(k)) staticMemCache.delete(k);
  }
  for (const k of Array.from(inFlightRpcMap.keys())) {
    if (matchesKey(k)) inFlightRpcMap.delete(k);
  }
}

async function cachedStaticRpc<T>(
  cacheKey: string,
  ttlMs: number,
  loader: () => Promise<T>,
  forceRefresh = false
): Promise<T> {
  const scope = getCurrentTokenScope();
  const fullKey = `${scope}:${cacheKey}`;
  const now = Date.now();

  if (!forceRefresh) {
    const cached = staticMemCache.get(fullKey);
    if (cached && cached.expiresAt > now && cached.tokenScope === scope) {
      return cached.value as T;
    }
    const pending = inFlightRpcMap.get(fullKey);
    if (pending) {
      return pending as Promise<T>;
    }
  }

  const reqPromise = loader()
    .then((res) => {
      staticMemCache.set(fullKey, {
        expiresAt: Date.now() + ttlMs,
        tokenScope: scope,
        value: res,
      });
      return res;
    })
    .finally(() => {
      inFlightRpcMap.delete(fullKey);
    });

  inFlightRpcMap.set(fullKey, reqPromise);
  return reqPromise;
}

function getTodayISO(): string {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(
    now.getDate()
  ).padStart(2, '0')}`;
}

function clampDateRangeMax7Days(from?: string, to?: string): {from: string; to: string} {
  const isoRe = /^\d{4}-\d{2}-\d{2}$/;
  const today = getTodayISO();
  const endStr = to && isoRe.test(to) ? to : today;
  const endDate = new Date(`${endStr}T12:00:00Z`);
  const minDate = new Date(endDate);
  minDate.setUTCDate(minDate.getUTCDate() - 6);
  const minStr = minDate.toISOString().slice(0, 10);

  if (!from || !isoRe.test(from)) {
    return {from: minStr, to: endStr};
  }
  if (from > endStr) {
    return {from: endStr, to: endStr};
  }
  if (from < minStr) {
    return {from: minStr, to: endStr};
  }
  return {from, to: endStr};
}

async function rpc<T>(fnName: string, params?: Record<string, unknown>): Promise<T> {
  const {data, error} = await supabase.rpc(fnName, params ?? {});
  if (error) {
    const code = (error as {code?: string}).code || '';
    const msg = error.message || 'Error al comunicarse con Supabase.';
    if (
      code === 'PGRST202' ||
      code === 'PGRST205' ||
      code === '42883' ||
      msg.includes('Could not find the function') ||
      msg.includes('Could not find the table')
    ) {
      const hint = fnName === 'mhplay_create_ticket' && msg.includes('p_currency')
        ? 'Falta ejecutar el script SQL 014_mhplay_rbac_vender_dolares.sql en el SQL Editor de tu proyecto Supabase.'
        : fnName.includes('game_type')
        ? 'Falta ejecutar el script SQL 013_mhplay_tripletas_dynamic_products.sql en el SQL Editor de tu proyecto Supabase.'
        : fnName.includes('corporate')
        ? 'Falta ejecutar el script SQL 010_mhplay_corporate_config_bulk.sql en el SQL Editor de tu proyecto Supabase.'
        : 'Falta ejecutar el script SQL 001_mhplay_schema.sql en el SQL Editor de tu proyecto Supabase.';
      throw new SchemaNotMigratedError(hint);
    }
    if (isTransientNetworkMessage(msg)) {
      throw new Error(friendlyNetworkErrorMessage(msg.toLowerCase().includes('tiempo de espera')));
    }
    throw new Error(msg);
  }
  return data as T;
}

export const api = {
  getAuthStatus: () =>
    rpc<{needsSetup: boolean; hasEnvPasscode: boolean}>('mhplay_auth_status'),

  setupSuperbanca: (payload: {
    superbancaName: string;
    username: string;
    password: string;
    seedStarterNetwork: boolean;
  }) =>
    rpc<{token: string; user: HierarchyNode}>('mhplay_setup_superbanca', {
      p_superbanca_name: payload.superbancaName,
      p_username: payload.username,
      p_password: payload.password,
      p_seed_starter_network: payload.seedStarterNetwork,
    }),

  login: async (username: string, password: string, portal?: 'banca' | 'taquilla', device_id?: string) => {
    clearApiStaticCache();
    return rpc<{token: string; user: HierarchyNode}>('mhplay_login', {
      p_username: username,
      p_password: password,
      p_portal: portal ?? null,
      p_device_id: device_id ?? null,
    });
  },

  getMyPermissions: (forceRefresh = false) =>
    cachedStaticRpc(
      'permissions',
      10 * 60_000,
      () => rpc<{role: Role; permissions: EffectivePermissions}>('mhplay_get_my_permissions'),
      forceRefresh
    ),

  releaseStation: async (agenciaId: number) => {
    const res = await rpc<{ok: boolean; message: string}>('mhplay_release_station', {
      p_agencia_id: agenciaId,
    });
    clearApiStaticCache('hierarchy');
    return res;
  },

  logout: async () => {
    clearApiStaticCache();
    return rpc<{ok: boolean}>('mhplay_logout');
  },

  getHierarchy: (forceRefresh = false) =>
    cachedStaticRpc(
      'hierarchy',
      5 * 60_000,
      () => rpc<{nodes: HierarchyNode[]}>('mhplay_get_hierarchy'),
      forceRefresh
    ),

  createNode: async (payload: {
    name: string;
    role: Role;
    parent_id: number;
    username: string;
    password: string;
    commission_pct: number;
    max_bet_limit: number;
    comision_animalitos?: number;
    cupo_animalitos?: number;
    comision_triples?: number;
    cupo_triples?: number;
    razon_social?: string | null;
    rif?: string | null;
    direccion_fiscal?: string | null;
    telefono_contacto?: string | null;
  }) => {
    const res = await rpc<{node: HierarchyNode}>('mhplay_create_node', {
      p_name: payload.name,
      p_role: payload.role,
      p_parent_id: payload.parent_id,
      p_username: payload.username,
      p_password: payload.password,
      p_commission_pct: payload.commission_pct,
      p_max_bet_limit: payload.max_bet_limit,
      p_comision_animalitos: payload.comision_animalitos ?? payload.commission_pct,
      p_cupo_animalitos: payload.cupo_animalitos ?? payload.max_bet_limit,
      p_comision_triples: payload.comision_triples ?? payload.commission_pct,
      p_cupo_triples: payload.cupo_triples ?? payload.max_bet_limit,
      p_razon_social: payload.razon_social ?? null,
      p_rif: payload.rif ?? null,
      p_direccion_fiscal: payload.direccion_fiscal ?? null,
      p_telefono_contacto: payload.telefono_contacto ?? null,
    });
    clearApiStaticCache('hierarchy');
    clearApiStaticCache('topes');
    return res;
  },

  updateNode: async (
    id: number,
    payload: Partial<{
      name: string;
      commission_pct: number;
      max_bet_limit: number;
      comision_animalitos: number;
      cupo_animalitos: number;
      comision_triples: number;
      cupo_triples: number;
      active: boolean;
      password: string;
      razon_social: string | null;
      rif: string | null;
      direccion_fiscal: string | null;
      telefono_contacto: string | null;
    }>
  ) => {
    const res = await rpc<{node: HierarchyNode}>('mhplay_update_node', {
      p_id: id,
      p_name: payload.name ?? null,
      p_commission_pct: payload.commission_pct ?? null,
      p_max_bet_limit: payload.max_bet_limit ?? null,
      p_comision_animalitos: payload.comision_animalitos ?? null,
      p_cupo_animalitos: payload.cupo_animalitos ?? null,
      p_comision_triples: payload.comision_triples ?? null,
      p_cupo_triples: payload.cupo_triples ?? null,
      p_active: payload.active ?? null,
      p_password: payload.password ?? null,
      p_razon_social: payload.razon_social === undefined ? null : payload.razon_social,
      p_rif: payload.rif === undefined ? null : payload.rif,
      p_direccion_fiscal: payload.direccion_fiscal === undefined ? null : payload.direccion_fiscal,
      p_telefono_contacto: payload.telefono_contacto === undefined ? null : payload.telefono_contacto,
    });
    clearApiStaticCache('hierarchy');
    clearApiStaticCache('topes');
    return res;
  },

  getGameTypes: (forceRefresh = false) =>
    cachedStaticRpc(
      'game_types',
      15 * 60_000,
      () => rpc<{game_types: GameTypeDefinition[]}>('mhplay_get_game_types'),
      forceRefresh
    ),

  upsertGameType: async (payload: {
    id?: number | null;
    code: string;
    name: string;
    description?: string;
    selecciones_por_jugada: number;
    orden_importa: boolean;
    permite_repetidos: boolean;
    formato_numero: GameNumberFormat;
    conjunto_elementos: string;
    modo_evaluacion: GameEvaluationMode;
    multiplicador_defecto: number;
    comision_base_pct: number;
    cupo_base_max: number;
    activo?: boolean;
  }) => {
    const res = await rpc<{game_type: GameTypeDefinition}>('mhplay_upsert_game_type', {
      p_id: payload.id ?? null,
      p_code: payload.code,
      p_name: payload.name,
      p_description: payload.description ?? '',
      p_selecciones_por_jugada: payload.selecciones_por_jugada,
      p_orden_importa: payload.orden_importa,
      p_permite_repetidos: payload.permite_repetidos,
      p_formato_numero: payload.formato_numero,
      p_conjunto_elementos: payload.conjunto_elementos,
      p_modo_evaluacion: payload.modo_evaluacion,
      p_multiplicador_defecto: payload.multiplicador_defecto,
      p_comision_base_pct: payload.comision_base_pct,
      p_cupo_base_max: payload.cupo_base_max,
      p_activo: payload.activo ?? true,
    });
    clearApiStaticCache('game_types');
    return res;
  },

  getProducts: (forceRefresh = false) =>
    cachedStaticRpc(
      'products_full',
      10 * 60_000,
      () => rpc<{products: LotteryProduct[]}>('mhplay_get_products'),
      forceRefresh
    ),

  getProductsLite: (forceRefresh = false): Promise<{products: LotteryProduct[]}> =>
    cachedStaticRpc(
      'products_lite',
      10 * 60_000,
      async () => {
        try {
          return await rpc<{products: LotteryProduct[]}>('mhplay_get_products_lite');
        } catch (err) {
          if (err instanceof SchemaNotMigratedError) {
            return rpc<{products: LotteryProduct[]}>('mhplay_get_products');
          }
          throw err;
        }
      },
      forceRefresh
    ),

  getProductAnimals: async (
    productId: number
  ): Promise<{product_id: number; animals: AnimalitoEntry[]} | null> => {
    try {
      return await rpc<{product_id: number; animals: AnimalitoEntry[]}>(
        'mhplay_get_product_animals',
        {p_product_id: productId}
      );
    } catch (err) {
      if (err instanceof SchemaNotMigratedError) {
        return null;
      }
      throw err;
    }
  },

  createProduct: async (payload: {
    name: string;
    code: string;
    payout_multiplier: number;
    animal_set: AnimalSet;
    animals?: AnimalitoEntry[];
    draw_times: string[];
    close_minutes_before: number;
    min_bet: number;
    max_bet: number;
    currency: string;
    tipo_juego_id?: number | null;
    selecciones_por_jugada?: number | null;
    comision_base_pct?: number | null;
    cupo_base_max?: number | null;
    producto_referencia_id?: number | null;
  }) => {
    const res = await rpc<{product: LotteryProduct}>('mhplay_create_product', {
      p_name: payload.name,
      p_code: payload.code,
      p_payout_multiplier: payload.payout_multiplier,
      p_animal_set: payload.animal_set,
      p_animals: payload.animals ?? null,
      p_draw_times: payload.draw_times,
      p_close_minutes_before: payload.close_minutes_before,
      p_min_bet: payload.min_bet,
      p_max_bet: payload.max_bet,
      p_currency: payload.currency,
      p_tipo_juego_id: payload.tipo_juego_id ?? null,
      p_selecciones_por_jugada: payload.selecciones_por_jugada ?? null,
      p_comision_base_pct: payload.comision_base_pct ?? null,
      p_cupo_base_max: payload.cupo_base_max ?? null,
      p_producto_referencia_id: payload.producto_referencia_id ?? null,
    });
    invalidateProductCache(res?.product?.id);
    clearApiStaticCache('products_');
    clearApiStaticCache('topes');
    return res;
  },

  updateProduct: async (
    id: number,
    payload: Partial<{
      name: string;
      payout_multiplier: number;
      active: boolean;
      min_bet: number;
      max_bet: number;
      currency: string;
      draw_times: string[];
      tipo_juego_id: number | null;
      selecciones_por_jugada: number | null;
      comision_base_pct: number | null;
      cupo_base_max: number | null;
      producto_referencia_id: number | null;
    }>
  ) => {
    const res = await rpc<{product: LotteryProduct}>('mhplay_update_product', {
      p_id: id,
      p_name: payload.name ?? null,
      p_payout_multiplier: payload.payout_multiplier ?? null,
      p_active: payload.active ?? null,
      p_min_bet: payload.min_bet ?? null,
      p_max_bet: payload.max_bet ?? null,
      p_currency: payload.currency ?? null,
      p_draw_times: payload.draw_times ?? null,
      p_tipo_juego_id: payload.tipo_juego_id ?? null,
      p_selecciones_por_jugada: payload.selecciones_por_jugada ?? null,
      p_comision_base_pct: payload.comision_base_pct ?? null,
      p_cupo_base_max: payload.cupo_base_max ?? null,
      p_producto_referencia_id:
        payload.producto_referencia_id === undefined
          ? null
          : payload.producto_referencia_id === null
          ? 0
          : payload.producto_referencia_id,
    });
    invalidateProductCache(id);
    clearApiStaticCache('products_');
    clearApiStaticCache('topes');
    return res;
  },

  updateProductAnimals: async (
    id: number,
    payload: {
      animals: AnimalitoEntry[];
      animal_set?: AnimalSet | null;
    }
  ) => {
    const res = await rpc<{product: LotteryProduct}>('mhplay_update_product_animals', {
      p_id: id,
      p_animals: payload.animals,
      p_animal_set: payload.animal_set ?? null,
    });
    invalidateProductCache(id);
    clearApiStaticCache('products_');
    return res;
  },

  getTopes: (forceRefresh = false) =>
    cachedStaticRpc(
      'topes',
      5 * 60_000,
      () => rpc<{topes: TopeJugada[]}>('mhplay_get_topes'),
      forceRefresh
    ),

  upsertTope: async (payload: {
    nodo_id: number | null;
    producto_id: number | null;
    numero_animal: string | null;
    monto_maximo: number;
    activo?: boolean;
    moneda?: string;
    porcentaje?: number;
    participa?: number;
    limite_minimo?: number;
    venta_fraccion?: number;
    limite_tiempo?: number;
    limite_final?: number;
    limite_terminal?: number;
  }) => {
    const res = await rpc<{ok: boolean; id: number; clamped_count?: number}>('mhplay_upsert_tope', {
      p_nodo_id: payload.nodo_id,
      p_producto_id: payload.producto_id,
      p_numero_animal: payload.numero_animal,
      p_monto_maximo: payload.monto_maximo,
      p_activo: payload.activo ?? true,
      p_moneda: payload.moneda ?? 'BOLIVARES',
      p_porcentaje: payload.porcentaje ?? 0,
      p_participa: payload.participa ?? 0,
      p_limite_minimo: payload.limite_minimo ?? 0,
      p_venta_fraccion: payload.venta_fraccion ?? 0,
      p_limite_tiempo: payload.limite_tiempo ?? 0,
      p_limite_final: payload.limite_final ?? 0,
      p_limite_terminal: payload.limite_terminal ?? 0,
    });
    clearApiStaticCache('topes');
    clearApiStaticCache('hierarchy');
    return res;
  },

  bulkUpsertCorporateConfig: async (payload: {
    banca_id?: number | null;
    listero_id?: number | null;
    agencia_id?: number | null;
    product_ids?: number[] | null;
    monedas?: string[];
    porcentaje: number;
    participa: number;
    limite_minimo: number;
    venta_fraccion: number;
    monto_maximo: number;
    limite_tiempo: number;
    limite_final: number;
    limite_terminal: number;
    cascade_children?: boolean;
  }) => {
    const res = await rpc<CorporateBulkResponse>('mhplay_bulk_upsert_corporate_config', {
      p_banca_id: payload.banca_id ?? null,
      p_listero_id: payload.listero_id ?? null,
      p_agencia_id: payload.agencia_id ?? null,
      p_product_ids: payload.product_ids && payload.product_ids.length > 0 ? payload.product_ids : null,
      p_monedas: payload.monedas && payload.monedas.length > 0 ? payload.monedas : ['BOLIVARES', 'DOLARES'],
      p_porcentaje: payload.porcentaje,
      p_participa: payload.participa,
      p_limite_minimo: payload.limite_minimo,
      p_venta_fraccion: payload.venta_fraccion,
      p_monto_maximo: payload.monto_maximo,
      p_limite_tiempo: payload.limite_tiempo,
      p_limite_final: payload.limite_final,
      p_limite_terminal: payload.limite_terminal,
      p_cascade_children: payload.cascade_children ?? false,
    });
    clearApiStaticCache('topes');
    clearApiStaticCache('hierarchy');
    return res;
  },

  batchSaveCorporateRows: async (payload: {
    banca_id?: number | null;
    listero_id?: number | null;
    agencia_id?: number | null;
    rows: CorporateConfigRowPayload[];
  }) => {
    const res = await rpc<CorporateBulkResponse>('mhplay_batch_save_corporate_rows', {
      p_banca_id: payload.banca_id ?? null,
      p_listero_id: payload.listero_id ?? null,
      p_agencia_id: payload.agencia_id ?? null,
      p_rows: payload.rows,
    });
    clearApiStaticCache('topes');
    clearApiStaticCache('hierarchy');
    return res;
  },

  deleteTope: async (id: number) => {
    const res = await rpc<{ok: boolean}>('mhplay_delete_tope', {p_id: id});
    clearApiStaticCache('topes');
    clearApiStaticCache('hierarchy');
    return res;
  },

  checkTopes: (payload: {
    agency_id?: number;
    currency?: string;
    items: {
      product_id: number;
      draw_date: string;
      draw_time: string;
      animal_number: string;
      selections?: string[];
      amount: number;
    }[];
  }) =>
    rpc<{valid: boolean; errors: string[]}>('mhplay_check_topes', {
      p_agency_id: payload.agency_id ?? null,
      p_items: payload.items,
      ...(payload.currency ? {p_currency: payload.currency} : {}),
    }),

  getCuposStatus: (params?: {date?: string; product_id?: number}) =>
    rpc<CuposStatusResponse>('mhplay_get_cupos_status', {
      p_date: params?.date || '',
      p_product_id: params?.product_id || 0,
    }),

  getTickets: (params?: {
    status?: string;
    from?: string;
    to?: string;
    agency_id?: number;
    search?: string;
    limit?: number;
    offset?: number;
  }) => {
    const {from, to} = clampDateRangeMax7Days(params?.from, params?.to);
    return rpc<{tickets: Ticket[]; limit?: number; offset?: number}>('mhplay_get_tickets', {
      p_status: params?.status || 'all',
      p_from: from,
      p_to: to,
      p_agency_id: params?.agency_id || 0,
      p_search: params?.search || '',
      p_limit: Math.min(Math.max(params?.limit ?? 100, 1), 300),
      p_offset: Math.max(params?.offset ?? 0, 0),
    });
  },

  createTicket: (payload: {
    agency_id?: number;
    currency?: string;
    items: {
      product_id: number;
      draw_date: string;
      draw_time: string;
      animal_number: string;
      selections?: string[];
      amount: number;
    }[];
  }) =>
    rpc<{ticket: Ticket}>('mhplay_create_ticket', {
      p_agency_id: payload.agency_id ?? null,
      p_items: payload.items,
      ...(payload.currency === '$' ? {p_currency: '$'} : {}),
    }),

  verifyTicket: (q: string) =>
    rpc<{ticket: Ticket}>('mhplay_verify_ticket', {p_query: q}),

  payTicket: (id: number) =>
    rpc<{ticket: Ticket}>('mhplay_pay_ticket', {p_ticket_id: id}),

  voidTicket: (id: number, reason: string) =>
    rpc<{ticket: Ticket}>('mhplay_void_ticket', {p_ticket_id: id, p_reason: reason}),

  getDraws: (params?: {
    date?: string;
    product_id?: number;
    from?: string;
    to?: string;
    limit?: number;
    offset?: number;
  }) => {
    const rawFrom = params?.from || params?.date;
    const rawTo = params?.to || params?.date;
    const {from, to} = clampDateRangeMax7Days(rawFrom, rawTo);
    return rpc<{draws: DrawResult[]}>('mhplay_get_draws', {
      p_date: params?.date || '',
      p_product_id: params?.product_id || 0,
      p_from: from,
      p_to: to,
      p_limit: Math.min(Math.max(params?.limit ?? 250, 1), 500),
      p_offset: Math.max(params?.offset ?? 0, 0),
    });
  },

  publishDraw: (payload: {
    product_id: number;
    draw_date: string;
    draw_time: string;
    winning_number: string;
  }) =>
    rpc<{draw: DrawResult}>('mhplay_publish_draw', {
      p_product_id: payload.product_id,
      p_draw_date: payload.draw_date,
      p_draw_time: payload.draw_time,
      p_winning_number: payload.winning_number,
    }),

  getReports: (from: string, to: string) => {
    const clamped = clampDateRangeMax7Days(from, to);
    return rpc<SalesReportResponse>('mhplay_get_reports', {p_from: clamped.from, p_to: clamped.to});
  },

  getPrinterSettings: (forceRefresh = false) =>
    cachedStaticRpc(
      'printer_settings',
      15 * 60_000,
      () => rpc<{settings: PrinterSettings}>('mhplay_get_printer_settings'),
      forceRefresh
    ),

  savePrinterSettings: async (payload: Omit<PrinterSettings, 'node_id'>) => {
    const res = await rpc<{settings: PrinterSettings}>('mhplay_save_printer_settings', {
      p_paper_width: payload.paper_width,
      p_header_title: payload.header_title,
      p_header_subtitle: payload.header_subtitle,
      p_footer_note: payload.footer_note,
      p_auto_print: payload.auto_print,
      p_show_qr: payload.show_qr,
      p_copies: payload.copies,
    });
    clearApiStaticCache('printer_settings');
    return res;
  },

  masterGetRiskMonitor: (params?: {date?: string; product_id?: number; draw_time?: string}) =>
    rpc<MasterRiskMonitorResponse>('mhplay_master_risk_monitor', {
      p_date: params?.date || '',
      p_product_id: params?.product_id || 0,
      p_draw_time: params?.draw_time || '',
    }),

  masterGetRiskLimits: () =>
    rpc<{limits: MasterRiskLimit[]}>('mhplay_master_get_risk_limits'),

  masterUpsertRiskLimits: (payload: {
    producto_id: number | null;
    nodo_id: number | null;
    numeros: string[];
    monto_maximo: number;
    activo?: boolean;
  }) =>
    rpc<{ok: boolean; updated_count: number}>('mhplay_master_upsert_risk_limits', {
      p_producto_id: payload.producto_id,
      p_nodo_id: payload.nodo_id,
      p_numeros: payload.numeros,
      p_monto_maximo: payload.monto_maximo,
      p_activo: payload.activo ?? true,
    }),

  masterDeleteRiskLimit: (id: number) =>
    rpc<{ok: boolean}>('mhplay_master_delete_risk_limit', {p_id: id}),

  masterGetRbac: () =>
    rpc<{permissions: RbacPermissionRow[]}>('mhplay_master_get_rbac'),

  masterSetRbac: async (payload: {rol: RbacManageableRole; permiso_key: RbacPermissionKey; habilitado: boolean}) => {
    const res = await rpc<{ok: boolean}>('mhplay_master_set_rbac', {
      p_rol: payload.rol,
      p_permiso_key: payload.permiso_key,
      p_habilitado: payload.habilitado,
    });
    clearApiStaticCache('permissions');
    return res;
  },

  // ---- Módulo Máster 1: Premiación Manual/Edición y APIs Automáticas ----
  masterGetSorteoResults: (params?: {
    date?: string;
    product_id?: number;
    from?: string;
    to?: string;
    limit?: number;
    offset?: number;
  }) => {
    const rawFrom = params?.from || params?.date;
    const rawTo = params?.to || params?.date;
    const {from, to} = clampDateRangeMax7Days(rawFrom, rawTo);
    return rpc<{results: MasterDrawResult[]}>('mhplay_master_get_sorteo_results', {
      p_date: params?.date || '',
      p_product_id: params?.product_id || 0,
      p_from: from,
      p_to: to,
      p_limit: Math.min(Math.max(params?.limit ?? 250, 1), 500),
      p_offset: Math.max(params?.offset ?? 0, 0),
    });
  },

  masterPublishOrEditDraw: (payload: {
    product_id: number;
    draw_date: string;
    draw_time: string;
    winning_number: string;
    origen?: 'manual' | 'api';
    provider_id?: number | null;
    raw_payload?: unknown;
    skip_if_manual?: boolean;
    conciliacion_estado?: ConciliacionEstado;
    fuente_secundaria?: string | null;
    numero_secundario?: string | null;
  }) =>
    rpc<{edited: boolean; skipped_manual?: boolean; result: MasterDrawResult}>(
      'mhplay_master_publish_or_edit_draw',
      {
        p_product_id: payload.product_id,
        p_draw_date: payload.draw_date,
        p_draw_time: payload.draw_time,
        p_winning_number: payload.winning_number,
        p_origen: payload.origen ?? 'manual',
        p_provider_id: payload.provider_id ?? null,
        p_raw_payload: payload.raw_payload ?? null,
        p_skip_if_manual: payload.skip_if_manual ?? false,
        p_conciliacion_estado: payload.conciliacion_estado ?? null,
        p_fuente_secundaria: payload.fuente_secundaria ?? null,
        p_numero_secundario: payload.numero_secundario ?? null,
      }
    ),

  masterToggleProductAutoApi: async (productId: number, enabled: boolean) => {
    const res = await rpc<{ok: boolean; product_id: number; auto_premiar_api: boolean}>(
      'mhplay_master_toggle_product_auto_api',
      {
        p_product_id: productId,
        p_enabled: enabled,
      }
    );
    clearApiStaticCache('products_');
    return res;
  },

  masterGetApiProviders: (forceRefresh = false) =>
    cachedStaticRpc(
      'api_providers',
      10 * 60_000,
      () => rpc<{providers: ApiProvider[]}>('mhplay_master_get_api_providers'),
      forceRefresh
    ),

  masterUpsertApiProvider: async (payload: {
    id?: number | null;
    nombre: string;
    tipo: ApiProviderType;
    endpoint_url: string;
    api_token?: string | null;
    intervalo_minutos: number;
    mapeo_productos_json: Record<string, string>;
    activo: boolean;
  }) => {
    const res = await rpc<{provider: ApiProvider}>('mhplay_master_upsert_api_provider', {
      p_id: payload.id ?? null,
      p_nombre: payload.nombre,
      p_tipo: payload.tipo,
      p_endpoint_url: payload.endpoint_url,
      p_api_token: payload.api_token ?? null,
      p_intervalo_minutos: payload.intervalo_minutos,
      p_mapeo_productos_json: payload.mapeo_productos_json,
      p_activo: payload.activo,
    });
    clearApiStaticCache('api_providers');
    return res;
  },

  masterDeleteApiProvider: async (id: number) => {
    const res = await rpc<{ok: boolean}>('mhplay_master_delete_api_provider', {p_id: id});
    clearApiStaticCache('api_providers');
    return res;
  },

  masterRecordApiSync: (payload: {provider_id: number; estado: string; detalle?: string}) =>
    rpc<{ok: boolean}>('mhplay_master_record_api_sync', {
      p_provider_id: payload.provider_id,
      p_estado: payload.estado,
      p_detalle: payload.detalle ?? null,
    }),

  masterFetchExternalResults: async (payload: {
    mode?: 'single' | 'cross_sync';
    provider_id?: number;
    tipo?: ApiProviderType;
    endpoint_url?: string;
    api_token?: string;
    mapeo_productos_json?: Record<string, string>;
    providers?: Array<{
      id?: number;
      tipo: ApiProviderType;
      endpoint_url: string;
      api_token?: string;
      mapeo_productos_json?: Record<string, string>;
    }>;
    target_date?: string;
  }): Promise<{
    ok: boolean;
    target_date?: string;
    extracted: ExtractedDrawItem[];
    stats?: {
      primary_count: number;
      secondary_count: number;
      coincided: number;
      discrepancies: number;
      single_source: number;
      source_errors: string[];
    };
    message?: string;
  }> => {
    const token = getAuthToken();
    const res = await fetch('/api/master/api-providers/fetch', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(token ? {'x-mhplay-token': token} : {}),
      },
      body: JSON.stringify(payload),
    });
    const data = await res.json();
    if (!res.ok) {
      throw new Error(data?.error || 'Error consultando el endpoint externo.');
    }
    return data;
  },

  // ---- Módulo Máster 2: Creación y Gestión Global de Superbancas ----
  masterGetSuperbancas: () =>
    rpc<{superbancas: MasterSuperbanca[]}>('mhplay_master_get_superbancas'),

  masterCreateSuperbanca: async (payload: {
    name: string;
    code: string;
    username: string;
    password: string;
    credit_limit: number;
    currency: string;
    active: boolean;
    comision_animalitos?: number;
    cupo_animalitos?: number;
    comision_triples?: number;
    cupo_triples?: number;
    razon_social?: string | null;
    rif?: string | null;
    direccion_fiscal?: string | null;
    telefono_contacto?: string | null;
  }) => {
    const res = await rpc<{superbanca: MasterSuperbanca}>('mhplay_master_create_superbanca', {
      p_name: payload.name,
      p_code: payload.code,
      p_username: payload.username,
      p_password: payload.password,
      p_credit_limit: payload.credit_limit,
      p_currency: payload.currency,
      p_active: payload.active,
      p_comision_animalitos: payload.comision_animalitos ?? 18,
      p_cupo_animalitos: payload.cupo_animalitos ?? 500000,
      p_comision_triples: payload.comision_triples ?? 18,
      p_cupo_triples: payload.cupo_triples ?? 500000,
      p_razon_social: payload.razon_social ?? null,
      p_rif: payload.rif ?? null,
      p_direccion_fiscal: payload.direccion_fiscal ?? null,
      p_telefono_contacto: payload.telefono_contacto ?? null,
    });
    clearApiStaticCache('hierarchy');
    clearApiStaticCache('topes');
    return res;
  },

  masterUpdateSuperbanca: async (
    usuarioId: number,
    payload: {
      name?: string;
      credit_limit?: number;
      currency?: string;
      active?: boolean;
      password?: string;
      comision_animalitos?: number;
      cupo_animalitos?: number;
      comision_triples?: number;
      cupo_triples?: number;
      razon_social?: string | null;
      rif?: string | null;
      direccion_fiscal?: string | null;
      telefono_contacto?: string | null;
    }
  ) => {
    const res = await rpc<{superbanca: MasterSuperbanca}>('mhplay_master_update_superbanca', {
      p_usuario_id: usuarioId,
      p_name: payload.name ?? null,
      p_credit_limit: payload.credit_limit ?? null,
      p_currency: payload.currency ?? null,
      p_active: payload.active ?? null,
      p_password: payload.password ?? null,
      p_comision_animalitos: payload.comision_animalitos ?? null,
      p_cupo_animalitos: payload.cupo_animalitos ?? null,
      p_comision_triples: payload.comision_triples ?? null,
      p_cupo_triples: payload.cupo_triples ?? null,
      p_razon_social: payload.razon_social === undefined ? null : payload.razon_social,
      p_rif: payload.rif === undefined ? null : payload.rif,
      p_direccion_fiscal: payload.direccion_fiscal === undefined ? null : payload.direccion_fiscal,
      p_telefono_contacto: payload.telefono_contacto === undefined ? null : payload.telefono_contacto,
    });
    clearApiStaticCache('hierarchy');
    clearApiStaticCache('topes');
    return res;
  },

  masterSetSuperbancaPremiacionBloqueada: async (usuarioId: number, bloqueada: boolean) => {
    const res = await rpc<{ok: boolean; usuario_id: number; premiacion_bloqueada: boolean}>(
      'mhplay_master_set_superbanca_premiacion_bloqueada',
      {
        p_usuario_id: usuarioId,
        p_bloqueada: bloqueada,
      }
    );
    clearApiStaticCache('hierarchy');
    clearApiStaticCache('permissions');
    return res;
  },

  masterGetSuperbancaProducts: (superbancaId?: number) =>
    rpc<MasterSuperbancaProductsResponse>('mhplay_master_get_superbanca_products', {
      p_superbanca_id: superbancaId ?? null,
    }),

  masterSetSuperbancaProduct: (payload: {
    superbanca_id: number;
    producto_id: number;
    habilitado: boolean;
  }) =>
    rpc<{ok: boolean; superbanca_id: number; producto_id: number; habilitado: boolean}>(
      'mhplay_master_set_superbanca_product',
      {
        p_superbanca_id: payload.superbanca_id,
        p_producto_id: payload.producto_id,
        p_habilitado: payload.habilitado,
      }
    ),

  masterSetSuperbancaProductsBulk: (payload: {
    superbanca_id: number;
    enabled_product_ids: number[];
  }) =>
    rpc<{ok: boolean; superbanca_id: number; enabled_count: number}>(
      'mhplay_master_set_superbanca_products_bulk',
      {
        p_superbanca_id: payload.superbanca_id,
        p_enabled_product_ids: payload.enabled_product_ids,
      }
    ),

  getBancaProducts: async (bancaId?: number): Promise<BancaProductsResponse> => {
    const raw = await rpc<unknown>('mhplay_get_banca_products', {
      p_banca_id: bancaId ?? null,
    });

    if (
      raw &&
      !Array.isArray(raw) &&
      typeof raw === 'object' &&
      Array.isArray((raw as BancaProductsResponse).summaries) &&
      Array.isArray((raw as BancaProductsResponse).products)
    ) {
      return raw as BancaProductsResponse;
    }

    // Fallback cuando Supabase aún tiene la firma antigua RETURNS TABLE (array) o []
    type LegacyBancaProductRow = {
      product_id: number;
      code?: string;
      name?: string;
      active?: boolean;
      habilitado?: boolean;
      superbanca_habilitado?: boolean;
    };

    const [hierarchyRes, catalogRes, bpRes, spRes] = await Promise.all([
      api.getHierarchy(),
      api.getProductsLite(),
      supabase
        .from('banca_productos')
        .select('banca_id, producto_id, habilitado, updated_at')
        .limit(500),
      supabase
        .from('superbanca_productos')
        .select('superbanca_id, producto_id, habilitado')
        .limit(500),
    ]);

    const nodes = Array.isArray(hierarchyRes?.nodes) ? hierarchyRes.nodes : [];
    const nodeById = new Map<number, HierarchyNode>(nodes.map((n) => [n.id, n]));
    const findSuperbanca = (node: HierarchyNode): HierarchyNode | null => {
      let cursor: HierarchyNode | undefined = node;
      const visited = new Set<number>();
      while (cursor && !visited.has(cursor.id)) {
        visited.add(cursor.id);
        if (cursor.role === 'superbanca') return cursor;
        cursor = cursor.parent_id ? nodeById.get(cursor.parent_id) : undefined;
      }
      return null;
    };

    const bancas = nodes
      .filter((n) => n.role === 'banca')
      .sort((a, b) => a.id - b.id);

    if (bancas.length === 0) {
      return {banca_id: null, summaries: [], products: []};
    }

    const targetBancaId =
      bancaId != null && bancas.some((b) => b.id === bancaId)
        ? bancaId
        : bancas[0].id;

    let legacyRows: LegacyBancaProductRow[] = Array.isArray(raw)
      ? (raw as LegacyBancaProductRow[])
      : [];
    if (legacyRows.length === 0 && targetBancaId != null) {
      const retryRaw = await rpc<unknown>('mhplay_get_banca_products', {
        p_banca_id: targetBancaId,
      }).catch(() => []);
      if (Array.isArray(retryRaw)) {
        legacyRows = retryRaw as LegacyBancaProductRow[];
      }
    }

    const legacyByProdId = new Map<number, LegacyBancaProductRow>(
      legacyRows
        .filter((r) => typeof r?.product_id === 'number')
        .map((r) => [r.product_id, r])
    );

    const catalogById = new Map<number, LotteryProduct>();
    for (const p of Array.isArray(catalogRes?.products) ? catalogRes.products : []) {
      catalogById.set(p.id, p);
    }

    const bpMap = new Map<string, {habilitado: boolean; updated_at: string | null}>();
    if (!bpRes.error && Array.isArray(bpRes.data)) {
      for (const row of bpRes.data as Array<{
        banca_id: number;
        producto_id: number;
        habilitado: boolean;
        updated_at?: string | null;
      }>) {
        bpMap.set(`${row.banca_id}:${row.producto_id}`, {
          habilitado: row.habilitado !== false,
          updated_at: row.updated_at ?? null,
        });
      }
    }

    const spMap = new Map<string, boolean>();
    if (!spRes.error && Array.isArray(spRes.data)) {
      for (const row of spRes.data as Array<{
        superbanca_id: number;
        producto_id: number;
        habilitado: boolean;
      }>) {
        spMap.set(`${row.superbanca_id}:${row.producto_id}`, row.habilitado !== false);
      }
    }

    // Unir catálogo completo (incluye productos deshabilitados si el usuario es Banca)
    const allIds = new Set<number>([
      ...catalogById.keys(),
      ...legacyByProdId.keys(),
    ]);

    const activeBaseProducts = Array.from(allIds)
      .map((id) => {
        const cat = catalogById.get(id);
        const leg = legacyByProdId.get(id);
        const isActive = cat ? cat.active === 1 : leg?.active !== false;
        return {id, cat, leg, isActive};
      })
      .filter((entry) => entry.isActive)
      .sort((a, b) => {
        const da = a.cat?.is_default ?? 0;
        const db = b.cat?.is_default ?? 0;
        if (da !== db) return db - da;
        return a.id - b.id;
      });

    const isSuperbancaAllowed = (sbId: number | null, prodId: number, useLegacy: boolean): boolean => {
      if (useLegacy && legacyByProdId.has(prodId)) {
        const leg = legacyByProdId.get(prodId)!;
        if (leg.superbanca_habilitado === false) return false;
      }
      if (sbId !== null) {
        const spVal = spMap.get(`${sbId}:${prodId}`);
        if (spVal === false) return false;
      }
      return true;
    };

    const summaries: BancaProductSummary[] = bancas.map((b) => {
      const sb = findSuperbanca(b);
      const sbId = sb?.id ?? null;
      const available = activeBaseProducts.filter((entry) =>
        isSuperbancaAllowed(sbId, entry.id, b.id === targetBancaId)
      );
      const enabledCount = available.filter((entry) => {
        const bpRow = bpMap.get(`${b.id}:${entry.id}`);
        if (bpRow !== undefined) return bpRow.habilitado;
        if (b.id === targetBancaId && entry.leg?.habilitado !== undefined) {
          return entry.leg.habilitado !== false;
        }
        return true;
      }).length;

      return {
        banca_id: b.id,
        superbanca_id: sbId,
        superbanca_name: sb?.name ?? null,
        code: b.code,
        name: b.name,
        active: b.active === 1,
        total_products: available.length,
        enabled_products: enabledCount,
      };
    });

    const targetNode = nodeById.get(targetBancaId);
    const targetSbId = targetNode ? findSuperbanca(targetNode)?.id ?? null : null;

    const products: BancaProductItem[] = activeBaseProducts
      .filter((entry) => isSuperbancaAllowed(targetSbId, entry.id, true))
      .map((entry) => {
        const {id, cat, leg} = entry;
        const bpRow = bpMap.get(`${targetBancaId}:${id}`);
        const enabled =
          bpRow !== undefined
            ? bpRow.habilitado
            : leg?.habilitado !== undefined
            ? leg.habilitado !== false
            : true;

        return {
          product_id: id,
          code: cat?.code ?? leg?.code ?? `P${id}`,
          name: cat?.name ?? leg?.name ?? `Producto #${id}`,
          payout_multiplier: cat?.payout_multiplier ?? 30,
          global_active: true,
          superbanca_enabled: true,
          game_type_code: cat ? getProductGameTypeCode(cat) : 'ANIMALITOS',
          game_type_name: cat ? getProductGameTypeLabel(cat) : 'Animalitos',
          draw_times_count: Array.isArray(cat?.draw_times) ? cat.draw_times.length : 0,
          enabled,
          updated_at: bpRow?.updated_at ?? null,
        };
      });

    return {
      banca_id: targetBancaId,
      summaries,
      products,
    };
  },

  setBancaProduct: async (payload: {
    banca_id: number;
    producto_id: number;
    habilitado: boolean;
  }) => {
    const raw = await rpc<Record<string, unknown>>('mhplay_set_banca_product', {
      p_banca_id: payload.banca_id,
      p_producto_id: payload.producto_id,
      p_habilitado: payload.habilitado,
    });
    if (raw && raw.ok === true && typeof raw.banca_id === 'number') {
      return raw as {ok: boolean; banca_id: number; producto_id: number; habilitado: boolean};
    }

    const {error} = await supabase.from('banca_productos').upsert(
      {
        banca_id: payload.banca_id,
        producto_id: payload.producto_id,
        habilitado: payload.habilitado,
        updated_at: new Date().toISOString(),
      },
      {onConflict: 'banca_id,producto_id'}
    );
    if (error) {
      throw new Error(
        error.message ||
          'No se pudo guardar el producto en la Banca. Ejecuta la migración 027 en Supabase.'
      );
    }
    return {
      ok: true,
      banca_id: payload.banca_id,
      producto_id: payload.producto_id,
      habilitado: payload.habilitado,
    };
  },

  setBancaProductsBulk: async (payload: {
    banca_id: number;
    enabled_product_ids: number[];
  }) => {
    const raw = await rpc<Record<string, unknown>>('mhplay_set_banca_products_bulk', {
      p_banca_id: payload.banca_id,
      p_enabled_product_ids: payload.enabled_product_ids,
    });
    if (raw && raw.ok === true && typeof raw.enabled_count === 'number') {
      return raw as {ok: boolean; banca_id: number; enabled_count: number};
    }

    const current = await api.getBancaProducts(payload.banca_id);
    const enabledSet = new Set(payload.enabled_product_ids);
    const nowIso = new Date().toISOString();
    const rows = current.products.map((p) => ({
      banca_id: payload.banca_id,
      producto_id: p.product_id,
      habilitado: enabledSet.has(p.product_id) && p.global_active && p.superbanca_enabled,
      updated_at: nowIso,
    }));

    if (rows.length > 0) {
      const {error} = await supabase
        .from('banca_productos')
        .upsert(rows, {onConflict: 'banca_id,producto_id'});
      if (error) {
        throw new Error(
          error.message ||
            'No se pudieron guardar los productos de la Banca. Ejecuta la migración 027 en Supabase.'
        );
      }
    }

    return {
      ok: true,
      banca_id: payload.banca_id,
      enabled_count: rows.filter((r) => r.habilitado).length,
    };
  },

  // ---- Módulo Máster 3: Superbanca Maestra (Solo Ventas) ----
  masterGetMaestras: () =>
    rpc<{maestras: MasterMaestraAccount[]}>('mhplay_master_get_maestras'),

  masterCreateMaestra: (payload: {
    name: string;
    username: string;
    password: string;
    acceso_todas: boolean;
    superbanca_ids: number[];
    active: boolean;
  }) =>
    rpc<{usuario_id: number; code: string}>('mhplay_master_create_maestra', {
      p_name: payload.name,
      p_username: payload.username,
      p_password: payload.password,
      p_acceso_todas: payload.acceso_todas,
      p_superbanca_ids: payload.superbanca_ids,
      p_active: payload.active,
    }),

  masterUpdateMaestra: (
    usuarioId: number,
    payload: {
      name?: string;
      active?: boolean;
      password?: string;
      acceso_todas?: boolean;
      superbanca_ids?: number[];
    }
  ) =>
    rpc<{ok: boolean}>('mhplay_master_update_maestra', {
      p_usuario_id: usuarioId,
      p_name: payload.name ?? null,
      p_active: payload.active ?? null,
      p_password: payload.password ?? null,
      p_acceso_todas: payload.acceso_todas ?? null,
      p_superbanca_ids: payload.superbanca_ids ?? null,
    }),

  getMaestraSalesReport: (params: {from: string; to: string; superbanca_id?: number}) => {
    const clamped = clampDateRangeMax7Days(params.from, params.to);
    return rpc<MaestraSalesReportResponse>('mhplay_maestra_sales_report', {
      p_from: clamped.from,
      p_to: clamped.to,
      p_superbanca_id: params.superbanca_id ?? 0,
    });
  },
};
