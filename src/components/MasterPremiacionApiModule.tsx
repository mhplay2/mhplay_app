import React, {useCallback, useEffect, useMemo, useState} from 'react';
import {
  AlertTriangle,
  Bot,
  CheckCheck,
  CheckCircle2,
  Edit3,
  Globe,
  Pause,
  Play,
  Plus,
  Power,
  RefreshCw,
  Trash2,
  Trophy,
  X,
} from 'lucide-react';
import {api} from '../lib/api';
import {getCaracasCurrentTime, getCaracasTodayISO} from '../shared/resultsParser';
import {
  formatDrawTime12h,
  formatMoney,
  isTerminalProduct,
  isTripleProduct,
  type ApiProvider,
  type ApiProviderType,
  type ConciliacionEstado,
  type LotteryProduct,
  type MasterDrawResult,
} from '../shared/animalitos';

export interface MasterAutoSyncStatus {
  enabled: boolean;
  intervalMin: number;
  targetDate: string;
  running: boolean;
  lastRunAt: string | null;
  lastSummary: string | null;
  lastError: string | null;
}

export interface MasterAutoSyncController {
  status: MasterAutoSyncStatus;
  setEnabled: (val: boolean) => void;
  setIntervalMin: (mins: number) => void;
  setTargetDate: (dateIso: string) => void;
  runCrossSyncNow: (overrideDate?: string) => Promise<void>;
  refreshToken: number;
}

interface MasterPremiacionApiModuleProps {
  products: LotteryProduct[];
  onRefreshWorkspace: () => Promise<void>;
  autoSyncController: MasterAutoSyncController;
}

const PROVIDER_TYPE_LABELS: Record<ApiProviderType, string> = {
  tuazar: 'TuAzar',
  loteriadehoy: 'Lotería de Hoy',
  custom_json: 'JSON Personalizado',
  scraping: 'Scraping HTML',
};

const CONCILIACION_TEXT: Record<ConciliacionEstado, {label: string; cls: string}> = {
  coincide: {label: 'Coincide 2 fuentes', cls: 'text-emerald-300'},
  discrepancia: {label: 'Discrepancia entre fuentes', cls: 'text-amber-300'},
  unico: {label: 'Fuente única', cls: 'text-sky-300'},
  manual: {label: 'Manual root@', cls: 'text-slate-300'},
};

function offsetCaracasDateISO(daysBack: number): string {
  const today = getCaracasTodayISO();
  const [y, m, d] = today.split('-').map((n) => Number.parseInt(n, 10));
  const dt = new Date(Date.UTC(y, m - 1, d - daysBack));
  return dt.toISOString().slice(0, 10);
}

function clampResultsRangeMax7Days(fromIso: string, toIso: string): {from: string; to: string} {
  const today = getCaracasTodayISO();
  const safeTo = /^\d{4}-\d{2}-\d{2}$/.test(toIso) ? toIso : today;
  const safeFrom = /^\d{4}-\d{2}-\d{2}$/.test(fromIso) ? fromIso : safeTo;
  const normFrom = safeFrom <= safeTo ? safeFrom : safeTo;
  const endMs = Date.parse(`${safeTo}T00:00:00Z`);
  const startMs = Date.parse(`${normFrom}T00:00:00Z`);
  if (!Number.isFinite(endMs) || !Number.isFinite(startMs)) return {from: safeTo, to: safeTo};
  const minStart = endMs - 6 * 86_400_000;
  return startMs < minStart
    ? {from: new Date(minStart).toISOString().slice(0, 10), to: safeTo}
    : {from: normFrom, to: safeTo};
}

function parseMappingText(raw: string): Record<string, string> {
  const trimmed = raw.trim();
  if (!trimmed) return {};
  if (trimmed.startsWith('{')) {
    const parsed = JSON.parse(trimmed);
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      const out: Record<string, string> = {};
      for (const [k, v] of Object.entries(parsed)) {
        if (k.trim() && typeof v === 'string' && v.trim()) {
          out[k.trim().toLowerCase()] = v.trim().toUpperCase();
        }
      }
      return out;
    }
    throw new Error('El mapeo JSON debe ser un objeto clave → código de producto.');
  }
  const out: Record<string, string> = {};
  for (const line of trimmed.split(/\r?\n/)) {
    const clean = line.trim();
    if (!clean) continue;
    const sepIdx = clean.indexOf('=') >= 0 ? clean.indexOf('=') : clean.indexOf(':');
    if (sepIdx <= 0) {
      throw new Error(`Línea de mapeo inválida: "${clean}". Usa formato externo=CODIGO (ej. lotto activo=LA).`);
    }
    const k = clean.slice(0, sepIdx).trim().toLowerCase();
    const v = clean.slice(sepIdx + 1).trim().toUpperCase();
    if (k && v) out[k] = v;
  }
  return out;
}

function formatMappingText(mapObj: Record<string, string> | undefined): string {
  if (!mapObj || Object.keys(mapObj).length === 0) return 'lotto activo=LA\nla granjita=GR\nguacharo activo=GA';
  return Object.entries(mapObj)
    .map(([k, v]) => `${k}=${v}`)
    .join('\n');
}

export const MasterPremiacionApiModule: React.FC<MasterPremiacionApiModuleProps> = ({
  products,
  onRefreshWorkspace,
  autoSyncController,
}) => {
  // ---- Subsección 1: Premiación Manual / Edición ----
  const [results, setResults] = useState<MasterDrawResult[]>([]);
  const [resultsFromDate, setResultsFromDate] = useState<string>(getCaracasTodayISO());
  const [resultsToDate, setResultsToDate] = useState<string>(getCaracasTodayISO());
  const [resultsProdFilter, setResultsProdFilter] = useState<number>(0);
  const [loadingResults, setLoadingResults] = useState(false);

  const [drawProductId, setDrawProductId] = useState<number>(0);
  const [drawDate, setDrawDate] = useState<string>(getCaracasTodayISO());
  const [drawTime, setDrawTime] = useState<string>('');
  const [winningNumber, setWinningNumber] = useState<string>('');
  const [editingResultId, setEditingResultId] = useState<number | null>(null);
  const [drawSaving, setDrawSaving] = useState(false);
  const [drawMsg, setDrawMsg] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  // ---- Subsección 2: Toggle Auto-API por Producto ----
  const [togglingProdId, setTogglingProdId] = useState<number | null>(null);

  // ---- Subsección 3: Proveedores de API / Scraping ----
  const [providers, setProviders] = useState<ApiProvider[]>([]);
  const [loadingProviders, setLoadingProviders] = useState(false);
  const [editingProviderId, setEditingProviderId] = useState<number | null>(null);
  const [provName, setProvName] = useState('');
  const [provType, setProvType] = useState<ApiProviderType>('tuazar');
  const [provUrl, setProvUrl] = useState('');
  const [provToken, setProvToken] = useState('');
  const [provClearToken, setProvClearToken] = useState(false);
  const [provInterval, setProvInterval] = useState('5');
  const [provMappingRaw, setProvMappingRaw] = useState('lotto activo=LA\nla granjita=GR\nguacharo activo=GA');
  const [provActive, setProvActive] = useState(true);
  const [provSaving, setProvSaving] = useState(false);
  const [syncingProvId, setSyncingProvId] = useState<number | null>(null);
  const [provMsg, setProvMsg] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  useEffect(() => {
    if (products.length > 0 && drawProductId === 0) {
      const first = products[0];
      setDrawProductId(first.id);
      setDrawTime(first.draw_times[0] || '');
      if (!isTripleProduct(first) && !isTerminalProduct(first) && first.animals.length > 0) {
        setWinningNumber(first.animals[0].number);
      }
    }
  }, [products, drawProductId]);

  const selectedDrawProduct = useMemo(
    () => products.find((p) => p.id === drawProductId) || null,
    [products, drawProductId]
  );

  const loadResults = useCallback(async () => {
    setLoadingResults(true);
    try {
      const clamped = clampResultsRangeMax7Days(resultsFromDate, resultsToDate);
      const res = await api.masterGetSorteoResults({
        from: clamped.from,
        to: clamped.to,
        product_id: resultsProdFilter,
        limit: 250,
      });
      setResults(res.results || []);
    } catch (err) {
      setDrawMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error cargando resultados.',
      });
    } finally {
      setLoadingResults(false);
    }
  }, [resultsFromDate, resultsToDate, resultsProdFilter]);

  const loadProviders = useCallback(async () => {
    setLoadingProviders(true);
    try {
      const res = await api.masterGetApiProviders();
      setProviders(res.providers || []);
    } catch (err) {
      setProvMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error cargando APIs configuradas.',
      });
    } finally {
      setLoadingProviders(false);
    }
  }, []);

  useEffect(() => {
    loadResults();
  }, [loadResults, autoSyncController.refreshToken]);

  useEffect(() => {
    loadProviders();
  }, [loadProviders, autoSyncController.refreshToken]);

  const applyResultsPreset = (daysBack: number) => {
    const safeDays = Math.min(Math.max(daysBack, 0), 6);
    setResultsFromDate(offsetCaracasDateISO(safeDays));
    setResultsToDate(getCaracasTodayISO());
  };

  const handleSelectDrawProduct = (pid: number) => {
    setDrawProductId(pid);
    const prod = products.find((p) => p.id === pid);
    if (prod) {
      setDrawTime(prod.draw_times[0] || '');
      if (isTripleProduct(prod) || isTerminalProduct(prod)) {
        setWinningNumber('');
      } else {
        setWinningNumber(prod.animals[0]?.number || '0');
      }
    }
  };

  const startEditResult = (r: MasterDrawResult) => {
    setEditingResultId(r.id);
    setDrawProductId(r.product_id);
    setDrawDate(r.draw_date);
    setDrawTime(r.draw_time);
    setWinningNumber(r.winning_number);
    setDrawMsg(null);
  };

  const cancelEditResult = () => {
    setEditingResultId(null);
    setDrawMsg(null);
  };

  const handlePublishOrEditDraw = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!drawProductId || !drawTime || !winningNumber.trim()) {
      setDrawMsg({type: 'err', text: 'Completa producto, horario y número ganador.'});
      return;
    }
    setDrawSaving(true);
    setDrawMsg(null);
    try {
      const res = await api.masterPublishOrEditDraw({
        product_id: drawProductId,
        draw_date: drawDate,
        draw_time: drawTime,
        winning_number: winningNumber.trim(),
        origen: 'manual',
        conciliacion_estado: 'manual',
      });
      setDrawMsg({
        type: 'ok',
        text: res.edited
          ? `Resultado actualizado (${res.result.product_name} ${formatDrawTime12h(res.result.draw_time)}). Tickets re-liquidados: ${res.result.winning_tickets_count} ganador(es).`
          : `Resultado publicado (${res.result.product_name} ${formatDrawTime12h(res.result.draw_time)}). Tickets premiados en la red: ${res.result.winning_tickets_count}.`,
      });
      setEditingResultId(null);
      await loadResults();
    } catch (err) {
      setDrawMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo procesar la premiación.',
      });
    } finally {
      setDrawSaving(false);
    }
  };

  const handleToggleProductAutoApi = async (prod: LotteryProduct) => {
    setTogglingProdId(prod.id);
    setProvMsg(null);
    try {
      await api.masterToggleProductAutoApi(prod.id, !prod.auto_premiar_api);
      await onRefreshWorkspace();
    } catch (err) {
      setProvMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error actualizando interruptor Auto-API.',
      });
    } finally {
      setTogglingProdId(null);
    }
  };

  const resetProviderForm = () => {
    setEditingProviderId(null);
    setProvName('');
    setProvType('tuazar');
    setProvUrl('');
    setProvToken('');
    setProvClearToken(false);
    setProvInterval('5');
    setProvMappingRaw('lotto activo=LA\nla granjita=GR\nguacharo activo=GA');
    setProvActive(true);
  };

  const startEditProvider = (p: ApiProvider) => {
    setEditingProviderId(p.id);
    setProvName(p.nombre);
    setProvType(p.tipo);
    setProvUrl(p.endpoint_url);
    setProvToken('');
    setProvClearToken(false);
    setProvInterval(String(p.intervalo_minutos));
    setProvMappingRaw(formatMappingText(p.mapeo_productos_json));
    setProvActive(p.activo);
    setProvMsg(null);
  };

  const handleSaveProvider = async (e: React.FormEvent) => {
    e.preventDefault();
    setProvMsg(null);
    let mapping: Record<string, string>;
    try {
      mapping = parseMappingText(provMappingRaw);
    } catch (err) {
      setProvMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Formato de mapeo inválido.',
      });
      return;
    }

    const intervalNum = Number.parseInt(provInterval, 10);
    if (Number.isNaN(intervalNum) || intervalNum < 1) {
      setProvMsg({type: 'err', text: 'El intervalo de consulta debe ser de al menos 1 minuto.'});
      return;
    }

    setProvSaving(true);
    try {
      let tokenParam: string | null = null;
      if (editingProviderId) {
        if (provClearToken) tokenParam = '';
        else if (provToken.trim()) tokenParam = provToken.trim();
        else tokenParam = null;
      } else {
        tokenParam = provToken.trim() || '';
      }

      await api.masterUpsertApiProvider({
        id: editingProviderId,
        nombre: provName.trim(),
        tipo: provType,
        endpoint_url: provUrl.trim(),
        api_token: tokenParam,
        intervalo_minutos: intervalNum,
        mapeo_productos_json: mapping,
        activo: provActive,
      });

      setProvMsg({
        type: 'ok',
        text: editingProviderId
          ? 'Configuración de API actualizada correctamente.'
          : 'Proveedor de API registrado correctamente.',
      });
      resetProviderForm();
      await loadProviders();
    } catch (err) {
      setProvMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo guardar el proveedor.',
      });
    } finally {
      setProvSaving(false);
    }
  };

  const handleToggleProviderActive = async (p: ApiProvider) => {
    setProvMsg(null);
    try {
      await api.masterUpsertApiProvider({
        id: p.id,
        nombre: p.nombre,
        tipo: p.tipo,
        endpoint_url: p.endpoint_url,
        api_token: null,
        intervalo_minutos: p.intervalo_minutos,
        mapeo_productos_json: p.mapeo_productos_json,
        activo: !p.activo,
      });
      await loadProviders();
    } catch (err) {
      setProvMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo cambiar el estado del proveedor.',
      });
    }
  };

  const handleDeleteProvider = async (p: ApiProvider) => {
    setProvMsg(null);
    try {
      await api.masterDeleteApiProvider(p.id);
      if (editingProviderId === p.id) resetProviderForm();
      await loadProviders();
    } catch (err) {
      setProvMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo eliminar el proveedor.',
      });
    }
  };

  const handleSyncProviderNow = async (p: ApiProvider) => {
    setSyncingProvId(p.id);
    setProvMsg(null);
    const caracasToday = getCaracasTodayISO();
    const targetDate = autoSyncController.status.targetDate || caracasToday;
    const caracasCurrentTime = getCaracasCurrentTime();
    try {
      const [fetchRes, existingRes] = await Promise.all([
        api.masterFetchExternalResults({
          mode: 'single',
          provider_id: p.id,
          tipo: p.tipo,
          endpoint_url: p.endpoint_url,
          api_token: p.api_token || undefined,
          mapeo_productos_json: p.mapeo_productos_json || {},
          target_date: targetDate,
        }),
        api.masterGetSorteoResults({date: targetDate}),
      ]);

      const existingByKey = new Map<string, MasterDrawResult>();
      for (const r of existingRes.results || []) {
        existingByKey.set(`${r.product_code.toUpperCase()}|${r.draw_date}|${r.draw_time}`, r);
      }

      let awardedCount = 0;
      let skippedInactive = 0;
      let skippedManual = 0;

      for (const item of fetchRes.extracted) {
        if (item.draw_date !== targetDate) continue;
        if (targetDate === caracasToday && item.draw_time > caracasCurrentTime) continue;

        const prod = products.find(
          (pr) => pr.code.toUpperCase() === item.product_code.toUpperCase() && pr.active === 1
        );
        if (!prod) continue;
        if (prod.draw_times && prod.draw_times.length > 0 && !prod.draw_times.includes(item.draw_time)) {
          continue;
        }
        if (!prod.auto_premiar_api) {
          skippedInactive += 1;
          continue;
        }
        const key = `${prod.code.toUpperCase()}|${item.draw_date}|${item.draw_time}`;
        const existing = existingByKey.get(key);
        if (existing) {
          if (existing.origen === 'manual') {
            skippedManual += 1;
            continue;
          }
          if (existing.winning_number === item.winning_number) {
            continue;
          }
        }

        const pubRes = await api.masterPublishOrEditDraw({
          product_id: prod.id,
          draw_date: item.draw_date,
          draw_time: item.draw_time,
          winning_number: item.winning_number,
          origen: 'api',
          provider_id: p.id,
          raw_payload: item,
          skip_if_manual: true,
          conciliacion_estado: 'unico',
        });
        if (!pubRes.skipped_manual) {
          existingByKey.set(key, pubRes.result);
          awardedCount += 1;
        } else {
          skippedManual += 1;
        }
      }

      const detailMsg = `Fecha ${targetDate} · Detectados: ${fetchRes.extracted.length} · Premiados: ${awardedCount}${
        skippedInactive > 0 ? ` · Auto-API OFF: ${skippedInactive}` : ''
      }${skippedManual > 0 ? ` · Manuales protegidos: ${skippedManual}` : ''}`;

      await api.masterRecordApiSync({
        provider_id: p.id,
        estado: 'ok',
        detalle: detailMsg,
      });

      setProvMsg({
        type: 'ok',
        text: `Sincronización completada para "${p.nombre}". ${detailMsg}`,
      });
      await Promise.all([loadProviders(), loadResults()]);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Error consultando el endpoint.';
      await api
        .masterRecordApiSync({provider_id: p.id, estado: 'error', detalle: msg})
        .catch(() => {});
      setProvMsg({type: 'err', text: msg});
      await loadProviders();
    } finally {
      setSyncingProvId(null);
    }
  };

  const syncStatus = autoSyncController.status;
  const todayIso = getCaracasTodayISO();

  return (
    <div className="space-y-6">
      {/* SUBSECCIÓN 0: MOTOR AUTOMÁTICO DUAL (LOTERÍA DE HOY ↔ TUAZAR) */}
      <div className="glass-surface space-y-4 rounded-xl border border-emerald-400/25 bg-[#0e1923]/90 p-5">
        <div className="flex flex-wrap items-start justify-between gap-4">
          <div className="max-w-2xl">
            <h2 className="flex items-center gap-2 font-display text-base font-bold text-white">
              <Bot className="h-4 w-4 text-emerald-400" />
              Motor Automático de Resultados (Lotería de Hoy ↔ TuAzar)
            </h2>
            <p className="mt-0.5 text-xs text-slate-300">
              Consulta y cruza ambas fuentes oficiales automáticamente para todos los productos con Auto-API activo. Si editas un sorteo manualmente desde root@, el motor respeta tu corrección y nunca la sobrescribe.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button
              type="button"
              onClick={() => autoSyncController.setEnabled(!syncStatus.enabled)}
              className={`inline-flex items-center gap-1.5 rounded-lg border px-3 py-2 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                syncStatus.enabled
                  ? 'border-amber-400/35 bg-amber-500/15 text-amber-200 hover:bg-amber-500/25'
                  : 'border-emerald-400/35 bg-emerald-500/20 text-emerald-200 hover:bg-emerald-500/30'
              }`}
            >
              {syncStatus.enabled ? (
                <>
                  <Pause className="h-3.5 w-3.5" />
                  Pausar Auto-Sync ({syncStatus.intervalMin} min)
                </>
              ) : (
                <>
                  <Play className="h-3.5 w-3.5" />
                  Activar Auto-Sync
                </>
              )}
            </button>

            <button
              type="button"
              disabled={syncStatus.running}
              onClick={() => autoSyncController.runCrossSyncNow()}
              className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-3.5 py-2 text-xs font-semibold text-white disabled:opacity-50 whitespace-nowrap shrink-0"
            >
              <RefreshCw className={`h-3.5 w-3.5 ${syncStatus.running ? 'animate-spin' : ''}`} />
              {syncStatus.running ? 'Sincronizando Fuentes...' : 'Sincronizar y Cruzar Ahora'}
            </button>
          </div>
        </div>

        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-white/10 pt-3">
          <div className="flex flex-wrap items-center gap-3 text-xs">
            <label className="inline-flex items-center gap-2 text-slate-300">
              <span>Frecuencia:</span>
              <select
                value={syncStatus.intervalMin}
                onChange={(e) => autoSyncController.setIntervalMin(Number(e.target.value) || 5)}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value={5}>Cada 5 min</option>
                <option value={10}>Cada 10 min</option>
                <option value={15}>Cada 15 min</option>
                <option value={30}>Cada 30 min</option>
              </select>
            </label>

            <label className="inline-flex items-center gap-2 text-slate-300">
              <span>Fecha objetivo (Backfill / Hoy):</span>
              <input
                type="date"
                max={todayIso}
                value={syncStatus.targetDate}
                onChange={(e) => autoSyncController.setTargetDate(e.target.value || todayIso)}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
              />
            </label>

            {syncStatus.targetDate !== todayIso && (
              <button
                type="button"
                onClick={() => autoSyncController.setTargetDate(todayIso)}
                className="rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-[11px] font-semibold text-slate-200 hover:bg-white/[0.12] whitespace-nowrap shrink-0"
              >
                Volver a Hoy
              </button>
            )}
          </div>

          <div className="text-[11px] text-slate-400">
            {syncStatus.lastRunAt ? (
              <span>
                Última ejecución:{' '}
                <span className="font-mono text-slate-200">{syncStatus.lastRunAt}</span>
              </span>
            ) : (
              <span>Auto-Sync listo en sesión Máster</span>
            )}
          </div>
        </div>

        {(syncStatus.lastSummary || syncStatus.lastError) && (
          <div
            className={`rounded-lg border px-3.5 py-2 text-xs font-medium ${
              syncStatus.lastError
                ? 'border-rose-500/35 bg-rose-500/15 text-rose-200'
                : 'border-emerald-400/25 bg-emerald-500/10 text-emerald-200'
            }`}
          >
            {syncStatus.lastError || syncStatus.lastSummary}
          </div>
        )}
      </div>

      {/* SUBSECCIÓN 1: GESTIÓN MANUAL Y EDICIÓN DE PREMIADOS */}
      <form
        onSubmit={handlePublishOrEditDraw}
        className="glass-surface space-y-4 rounded-xl border border-white/10 p-5"
      >
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="flex items-center gap-2 font-display text-base font-bold text-white">
              <Trophy className="h-4 w-4 text-amber-400" />
              {editingResultId
                ? 'Editar Resultado de Sorteo (Re-liquidación Global)'
                : 'Gestión Manual de Resultados y Premiación en Cascada'}
            </h2>
            <p className="mt-0.5 text-xs text-slate-400">
              Registra o corrige el número ganador de cualquier juego y horario. Liquida automáticamente todos los tickets pendientes en la red.
            </p>
          </div>
          {editingResultId && (
            <button
              type="button"
              onClick={cancelEditResult}
              className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-3 py-1.5 text-xs font-semibold text-slate-200 hover:bg-white/[0.12] whitespace-nowrap shrink-0"
            >
              <X className="h-3.5 w-3.5" />
              Cancelar Edición
            </button>
          )}
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <div>
            <label className="block text-xs font-semibold text-slate-300">Producto / Lotería</label>
            <select
              value={drawProductId}
              disabled={editingResultId !== null}
              onChange={(e) => handleSelectDrawProduct(Number(e.target.value))}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none disabled:opacity-60"
            >
              {products.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name} ({p.code})
                </option>
              ))}
            </select>
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Fecha de Sorteo</label>
            <input
              type="date"
              value={drawDate}
              disabled={editingResultId !== null}
              onChange={(e) => setDrawDate(e.target.value)}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none disabled:opacity-60"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Horario</label>
            <select
              value={drawTime}
              disabled={editingResultId !== null}
              onChange={(e) => setDrawTime(e.target.value)}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none disabled:opacity-60"
            >
              {(selectedDrawProduct?.draw_times || []).map((t) => (
                <option key={t} value={t}>
                  {formatDrawTime12h(t)} ({t})
                </option>
              ))}
            </select>
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">
              {selectedDrawProduct && isTripleProduct(selectedDrawProduct)
                ? 'Triple Ganador (000–999)'
                : selectedDrawProduct && isTerminalProduct(selectedDrawProduct)
                ? 'Terminal Ganador (00–99)'
                : 'Número / Animalito Ganador'}
            </label>
            {selectedDrawProduct && isTripleProduct(selectedDrawProduct) ? (
              <input
                type="text"
                maxLength={3}
                value={winningNumber}
                onChange={(e) => setWinningNumber(e.target.value.replace(/\D/g, '').slice(0, 3))}
                placeholder="Ej. 427"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
              />
            ) : selectedDrawProduct && isTerminalProduct(selectedDrawProduct) ? (
              <input
                type="text"
                maxLength={2}
                value={winningNumber}
                onChange={(e) => setWinningNumber(e.target.value.replace(/\D/g, '').slice(0, 2))}
                placeholder="Ej. 42"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
              />
            ) : selectedDrawProduct && selectedDrawProduct.animals.length > 0 ? (
              <select
                value={winningNumber}
                onChange={(e) => setWinningNumber(e.target.value)}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                {winningNumber &&
                  !selectedDrawProduct.animals.some((a) => a.number === winningNumber) && (
                    <option value={winningNumber}>{winningNumber}</option>
                  )}
                {selectedDrawProduct.animals.map((a) => (
                  <option key={a.number} value={a.number}>
                    {a.number} — {a.name}
                    {typeof a.multiplier === 'number' && a.multiplier > 0 ? ` (${a.multiplier}x)` : ''}
                  </option>
                ))}
              </select>
            ) : (
              <input
                type="text"
                maxLength={4}
                value={winningNumber}
                onChange={(e) => setWinningNumber(e.target.value.trim())}
                placeholder="Número ganador"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
              />
            )}
          </div>
        </div>

        {drawMsg && (
          <div
            className={`rounded-lg border px-3.5 py-2.5 text-xs font-medium ${
              drawMsg.type === 'ok'
                ? 'border-emerald-400/35 bg-emerald-500/15 text-emerald-200'
                : 'border-rose-500/35 bg-rose-500/15 text-rose-200'
            }`}
          >
            {drawMsg.text}
          </div>
        )}

        <div className="flex justify-end">
          <button
            type="submit"
            disabled={drawSaving}
            className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-50 whitespace-nowrap shrink-0"
          >
            <CheckCircle2 className="h-3.5 w-3.5" />
            {drawSaving
              ? 'Liquidando Sorteo...'
              : editingResultId
              ? 'Guardar Edición y Re-liquidar'
              : 'Publicar Resultado Oficial'}
          </button>
        </div>
      </form>

      {/* Tabla de Resultados Registrados (Retención 15+ días) */}
      <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
        <div className="flex flex-wrap items-center justify-between gap-3 border-b border-white/10 bg-white/[0.03] px-4 py-3">
          <div>
            <div className="text-xs font-bold text-white">
              Historial Global de Sorteos Premiados ({results.length})
            </div>
            <div className="text-[11px] text-slate-400">
              Archivo permanente indexado por fecha y sorteo (retención mínima garantizada 15+ días).
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <div className="inline-flex items-center gap-1 rounded-lg border border-white/10 bg-[#0b131b] p-0.5">
              <button
                type="button"
                onClick={() => applyResultsPreset(0)}
                className="rounded px-2 py-1 text-[11px] font-semibold text-slate-300 hover:bg-white/10 hover:text-white whitespace-nowrap shrink-0"
              >
                Hoy
              </button>
              <button
                type="button"
                onClick={() => applyResultsPreset(2)}
                className="rounded px-2 py-1 text-[11px] font-semibold text-slate-300 hover:bg-white/10 hover:text-white whitespace-nowrap shrink-0"
              >
                3 días
              </button>
              <button
                type="button"
                onClick={() => applyResultsPreset(6)}
                className="rounded px-2 py-1 text-[11px] font-semibold text-slate-300 hover:bg-white/10 hover:text-white whitespace-nowrap shrink-0"
              >
                7 días
              </button>
            </div>
            <input
              type="date"
              value={resultsFromDate}
              onChange={(e) => {
                const clamped = clampResultsRangeMax7Days(e.target.value, resultsToDate);
                setResultsFromDate(clamped.from);
                setResultsToDate(clamped.to);
              }}
              className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
            />
            <span className="text-xs text-slate-400">a</span>
            <input
              type="date"
              value={resultsToDate}
              onChange={(e) => {
                const clamped = clampResultsRangeMax7Days(resultsFromDate, e.target.value);
                setResultsFromDate(clamped.from);
                setResultsToDate(clamped.to);
              }}
              className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
            />
            <select
              value={resultsProdFilter}
              onChange={(e) => setResultsProdFilter(Number(e.target.value))}
              className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 text-xs text-white focus:border-emerald-400 focus:outline-none"
            >
              <option value={0}>Todos los Productos</option>
              {products.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
            </select>
            <button
              type="button"
              onClick={loadResults}
              className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
            >
              <RefreshCw className={`h-3 w-3 ${loadingResults ? 'animate-spin' : ''}`} />
              Actualizar
            </button>
          </div>
        </div>

        <table className="w-full text-left text-xs">
          <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
            <tr>
              <th className="px-4 py-3">Fecha / Hora</th>
              <th className="px-4 py-3">Producto</th>
              <th className="px-4 py-3">Ganador</th>
              <th className="px-4 py-3">Origen / Conciliación</th>
              <th className="px-4 py-3 text-right">Premiados</th>
              <th className="px-4 py-3 text-right">Total Premios</th>
              <th className="px-4 py-3">Auditoría</th>
              <th className="px-4 py-3 text-right">Acción</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-white/[0.06]">
            {results.length === 0 ? (
              <tr>
                <td colSpan={8} className="px-4 py-8 text-center text-slate-400">
                  No hay resultados registrados para los filtros actuales.
                </td>
              </tr>
            ) : (
              results.map((r) => {
                const concState: ConciliacionEstado =
                  r.conciliacion_estado || (r.origen === 'manual' ? 'manual' : 'unico');
                const concInfo = CONCILIACION_TEXT[concState] || CONCILIACION_TEXT.unico;
                return (
                  <tr key={r.id} className="hover:bg-white/[0.03]">
                    <td className="px-4 py-3 font-mono text-slate-200 whitespace-nowrap tabular-nums">
                      {r.draw_date} · {formatDrawTime12h(r.draw_time)}
                    </td>
                    <td className="px-4 py-3">
                      <span className="font-semibold text-white">{r.product_name}</span>{' '}
                      <span className="font-mono text-[11px] text-slate-400">({r.product_code})</span>
                    </td>
                    <td className="px-4 py-3">
                      <span className="font-mono text-sm font-bold text-amber-300 tabular-nums">
                        #{r.winning_number}
                      </span>{' '}
                      <span className="font-medium text-white">{r.winning_animal}</span>
                    </td>
                    <td className="px-4 py-3">
                      {r.origen === 'api' ? (
                        <div className="space-y-0.5">
                          <div className="inline-flex items-center gap-1 text-[11px] font-semibold text-sky-200">
                            <Bot className="h-3 w-3 shrink-0" />
                            <span>API: {r.provider_name || 'Auto'}</span>
                          </div>
                          <div className={`flex items-center gap-1 text-[11px] ${concInfo.cls}`}>
                            {concState === 'coincide' ? (
                              <CheckCheck className="h-3 w-3 shrink-0" />
                            ) : concState === 'discrepancia' ? (
                              <AlertTriangle className="h-3 w-3 shrink-0" />
                            ) : null}
                            <span>
                              {concState === 'discrepancia' && r.numero_secundario
                                ? `Dif (${r.fuente_secundaria || 'Alt'}: #${r.numero_secundario})`
                                : concInfo.label}
                            </span>
                          </div>
                        </div>
                      ) : (
                        <div className="text-[11px] font-medium text-slate-300">Manual root@</div>
                      )}
                    </td>
                    <td className="px-4 py-3 text-right font-mono text-slate-200 tabular-nums">
                      {r.winning_tickets_count}
                    </td>
                    <td className="px-4 py-3 text-right font-mono font-bold text-emerald-300 tabular-nums">
                      {formatMoney(r.total_payout)}
                    </td>
                    <td className="px-4 py-3 text-[11px] text-slate-400">
                      <div>Pub: {r.published_by_name}</div>
                      {r.editado_by_name && (
                        <div className="text-amber-300">
                          Edit: {r.editado_by_name} ({r.editado_at})
                        </div>
                      )}
                    </td>
                    <td className="px-4 py-3 text-right">
                      <button
                        type="button"
                        onClick={() => startEditResult(r)}
                        className="inline-flex items-center gap-1 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-[11px] font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
                      >
                        <Edit3 className="h-3 w-3" />
                        Editar
                      </button>
                    </td>
                  </tr>
                );
              })
            )}
          </tbody>
        </table>
      </div>

      {/* SUBSECCIÓN 2: INTERRUPTORES DE PREMIACIÓN AUTOMÁTICA POR PRODUCTO */}
      <div className="glass-surface space-y-4 rounded-xl border border-white/10 p-5">
        <div>
          <h2 className="flex items-center gap-2 font-display text-base font-bold text-white">
            <Power className="h-4 w-4 text-emerald-400" />
            Premiación Automática por API según Producto / Lotería
          </h2>
          <p className="mt-0.5 text-xs text-slate-400">
            Activa o desactiva qué loterías se liquidan automáticamente cuando una API externa devuelve el resultado ganador.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {products.map((p) => {
            const enabled = Boolean(p.auto_premiar_api);
            const busy = togglingProdId === p.id;
            return (
              <div
                key={p.id}
                className="flex items-center justify-between gap-3 rounded-lg border border-white/10 bg-[#0b131b]/70 px-3.5 py-2.5"
              >
                <div className="min-w-0">
                  <div className="truncate text-xs font-semibold text-white">{p.name}</div>
                  <div className="font-mono text-[11px] text-slate-400">
                    Código: {p.code} · {p.active === 1 ? 'Activo' : 'Pausado'}
                  </div>
                </div>
                <button
                  type="button"
                  disabled={busy}
                  onClick={() => handleToggleProductAutoApi(p)}
                  className={`rounded-md border px-3 py-1 text-[11px] font-semibold transition-colors disabled:opacity-50 whitespace-nowrap shrink-0 ${
                    enabled
                      ? 'border-emerald-400/40 bg-emerald-500/20 text-emerald-200 hover:bg-emerald-500/30'
                      : 'border-white/15 bg-white/[0.04] text-slate-400 hover:bg-white/[0.1] hover:text-white'
                  }`}
                >
                  {busy ? '...' : enabled ? 'Auto-API ON' : 'Auto-API OFF'}
                </button>
              </div>
            );
          })}
        </div>
      </div>

      {/* SUBSECCIÓN 3: CONFIGURACIÓN DE APIS EXTERNAS / SCRAPING */}
      <form
        onSubmit={handleSaveProvider}
        className="glass-surface space-y-4 rounded-xl border border-white/10 p-5"
      >
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="flex items-center gap-2 font-display text-base font-bold text-white">
              <Globe className="h-4 w-4 text-sky-400" />
              {editingProviderId
                ? 'Editar Proveedor de API / Scraping'
                : 'Registrar Proveedor de API Externa o Scraping'}
            </h2>
            <p className="mt-0.5 text-xs text-slate-400">
              Configura endpoints (TuAzar, Lotería de Hoy, JSON o HTML), intervalo de consulta automática y mapeo hacia los códigos de producto MHplay.
            </p>
          </div>
          {editingProviderId && (
            <button
              type="button"
              onClick={resetProviderForm}
              className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-3 py-1.5 text-xs font-semibold text-slate-200 hover:bg-white/[0.12] whitespace-nowrap shrink-0"
            >
              <X className="h-3.5 w-3.5" />
              Cancelar
            </button>
          )}
        </div>

        <div className="grid grid-cols-1 gap-4 md:grid-cols-2 lg:grid-cols-4">
          <div>
            <label className="block text-xs font-semibold text-slate-300">Nombre del Proveedor</label>
            <input
              type="text"
              required
              value={provName}
              onChange={(e) => setProvName(e.target.value)}
              placeholder="Ej. TuAzar Oficial"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Tipo de Fuente</label>
            <select
              value={provType}
              onChange={(e) => setProvType(e.target.value as ApiProviderType)}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
            >
              <option value="tuazar">TuAzar</option>
              <option value="loteriadehoy">Lotería de Hoy</option>
              <option value="custom_json">JSON Personalizado</option>
              <option value="scraping">Scraping HTML</option>
            </select>
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">
              Intervalo de Consulta (min)
            </label>
            <input
              type="number"
              min={1}
              max={1440}
              required
              value={provInterval}
              onChange={(e) => setProvInterval(e.target.value)}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Estado del Cron</label>
            <select
              value={provActive ? 'active' : 'paused'}
              onChange={(e) => setProvActive(e.target.value === 'active')}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
            >
              <option value="active">Activo (Polling Automático)</option>
              <option value="paused">Pausado</option>
            </select>
          </div>
        </div>

        <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
          <div>
            <label className="block text-xs font-semibold text-slate-300">URL del Endpoint</label>
            <input
              type="url"
              required
              value={provUrl}
              onChange={(e) => setProvUrl(e.target.value)}
              placeholder="https://ejemplo.com/api/resultados"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">
              API Key / Token Bearer {editingProviderId ? '(dejar vacío para conservar actual)' : '(opcional)'}
            </label>
            <input
              type="password"
              autoComplete="new-password"
              disabled={provClearToken}
              value={provToken}
              onChange={(e) => setProvToken(e.target.value)}
              placeholder={editingProviderId ? '••••••••••••' : 'Token de autenticación'}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none disabled:opacity-50"
            />
            {editingProviderId && (
              <label className="mt-1.5 inline-flex items-center gap-1.5 text-[11px] text-slate-400">
                <input
                  type="checkbox"
                  checked={provClearToken}
                  onChange={(e) => setProvClearToken(e.target.checked)}
                />
                Eliminar token almacenado
              </label>
            )}
          </div>
        </div>

        <div>
          <label className="block text-xs font-semibold text-slate-300">
            Mapeo de Juegos / Sorteos (una línea por juego: nombre_externo=CODIGO_MHPLAY o JSON)
          </label>
          <textarea
            rows={3}
            value={provMappingRaw}
            onChange={(e) => setProvMappingRaw(e.target.value)}
            placeholder={'lotto activo=LA\nla granjita=GR\nguacharo activo=GA'}
            className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
          />
          <div className="mt-1 text-[11px] text-slate-400">
            Códigos disponibles: {products.map((p) => `${p.code} (${p.name})`).join(' · ')}
          </div>
        </div>

        {provMsg && (
          <div
            className={`rounded-lg border px-3.5 py-2.5 text-xs font-medium ${
              provMsg.type === 'ok'
                ? 'border-emerald-400/35 bg-emerald-500/15 text-emerald-200'
                : 'border-rose-500/35 bg-rose-500/15 text-rose-200'
            }`}
          >
            {provMsg.text}
          </div>
        )}

        <div className="flex justify-end">
          <button
            type="submit"
            disabled={provSaving}
            className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-50 whitespace-nowrap shrink-0"
          >
            <Plus className="h-3.5 w-3.5" />
            {provSaving
              ? 'Guardando...'
              : editingProviderId
              ? 'Actualizar Proveedor API'
              : 'Guardar Proveedor API'}
          </button>
        </div>
      </form>

      {/* Tabla de Proveedores Configurados */}
      <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
        <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
          <div className="text-xs font-bold text-white">
            Proveedores de API y Scraping Configurados ({providers.length})
          </div>
          <button
            type="button"
            onClick={loadProviders}
            className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
          >
            <RefreshCw className={`h-3 w-3 ${loadingProviders ? 'animate-spin' : ''}`} />
            Recargar
          </button>
        </div>

        <table className="w-full text-left text-xs">
          <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
            <tr>
              <th className="px-4 py-3">Proveedor / Tipo</th>
              <th className="px-4 py-3">Endpoint & Token</th>
              <th className="px-4 py-3">Intervalo</th>
              <th className="px-4 py-3">Última Ejecución</th>
              <th className="px-4 py-3">Estado</th>
              <th className="px-4 py-3 text-right">Acciones</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-white/[0.06]">
            {providers.length === 0 ? (
              <tr>
                <td colSpan={6} className="px-4 py-8 text-center text-slate-400">
                  No hay APIs externas configuradas todavía.
                </td>
              </tr>
            ) : (
              providers.map((p) => {
                const syncing = syncingProvId === p.id;
                return (
                  <tr key={p.id} className="hover:bg-white/[0.03]">
                    <td className="px-4 py-3">
                      <div className="font-semibold text-white">{p.nombre}</div>
                      <div className="text-[11px] text-sky-300">{PROVIDER_TYPE_LABELS[p.tipo]}</div>
                    </td>
                    <td className="px-4 py-3 max-w-[260px]">
                      <div className="truncate font-mono text-[11px] text-slate-200" title={p.endpoint_url}>
                        {p.endpoint_url}
                      </div>
                      <div className="text-[11px] text-slate-400">
                        Token: {p.api_token ? 'Configurado (••••••••)' : 'Sin token'} ·{' '}
                        {Object.keys(p.mapeo_productos_json || {}).length} mapeos
                      </div>
                    </td>
                    <td className="px-4 py-3 font-mono text-slate-200 whitespace-nowrap">
                      Cada {p.intervalo_minutos} min
                    </td>
                    <td className="px-4 py-3 text-[11px]">
                      {p.ultimo_sync_at ? (
                        <div>
                          <span
                            className={`font-semibold ${
                              p.ultimo_estado === 'error' ? 'text-rose-300' : 'text-emerald-300'
                            }`}
                          >
                            {p.ultimo_estado?.toUpperCase()}
                          </span>{' '}
                          <span className="font-mono text-slate-400">· {p.ultimo_sync_at}</span>
                          {p.ultimo_detalle && (
                            <div className="mt-0.5 max-w-[260px] truncate text-slate-400" title={p.ultimo_detalle}>
                              {p.ultimo_detalle}
                            </div>
                          )}
                        </div>
                      ) : (
                        <span className="text-slate-500">Sin ejecuciones</span>
                      )}
                    </td>
                    <td className="px-4 py-3">
                      <button
                        type="button"
                        onClick={() => handleToggleProviderActive(p)}
                        className={`rounded-md border px-2.5 py-1 text-[11px] font-semibold whitespace-nowrap shrink-0 ${
                          p.activo
                            ? 'border-emerald-400/35 bg-emerald-500/20 text-emerald-200'
                            : 'border-rose-400/35 bg-rose-500/15 text-rose-200'
                        }`}
                      >
                        {p.activo ? 'Activo' : 'Pausado'}
                      </button>
                    </td>
                    <td className="px-4 py-3 text-right">
                      <div className="inline-flex items-center gap-1.5">
                        <button
                          type="button"
                          disabled={syncing}
                          onClick={() => handleSyncProviderNow(p)}
                          className="inline-flex items-center gap-1 rounded-md border border-sky-400/35 bg-sky-500/15 px-2.5 py-1 text-[11px] font-semibold text-sky-200 hover:bg-sky-500/25 disabled:opacity-50 whitespace-nowrap shrink-0"
                        >
                          {syncing ? (
                            <RefreshCw className="h-3 w-3 animate-spin" />
                          ) : (
                            <Play className="h-3 w-3" />
                          )}
                          {syncing ? 'Consultando...' : 'Sincronizar Ahora'}
                        </button>
                        <button
                          type="button"
                          onClick={() => startEditProvider(p)}
                          className="inline-flex items-center gap-1 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-[11px] font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
                        >
                          <Edit3 className="h-3 w-3" />
                          Editar
                        </button>
                        <button
                          type="button"
                          onClick={() => handleDeleteProvider(p)}
                          className="inline-flex items-center gap-1 rounded-md border border-rose-400/30 bg-rose-500/10 px-2 py-1 text-[11px] text-rose-200 hover:bg-rose-500/20 whitespace-nowrap shrink-0"
                          aria-label="Eliminar proveedor"
                        >
                          <Trash2 className="h-3 w-3" />
                        </button>
                      </div>
                    </td>
                  </tr>
                );
              })
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
};
