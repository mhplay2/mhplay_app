import React, {useCallback, useEffect, useMemo, useState} from 'react';
import {
  CheckSquare,
  Layers,
  PackageCheck,
  RefreshCw,
  Save,
  Search,
  Square,
  X,
} from 'lucide-react';
import {api} from '../lib/api';
import type {
  BancaProductItem,
  BancaProductSummary,
} from '../shared/animalitos';

interface BancaProductosModuleProps {
  initialBancaId?: number | null;
  hideBancaSelector?: boolean;
  onClose?: () => void;
  onSaved?: () => void | Promise<void>;
}

const GAME_TYPE_FILTERS: {key: string; label: string}[] = [
  {key: 'ALL', label: 'Todos'},
  {key: 'ANIMALITOS', label: 'Animalitos'},
  {key: 'TRIPLES', label: 'Triples'},
  {key: 'TERMINALES', label: 'Terminales'},
  {key: 'TRIPLETAS', label: 'Tripletas'},
];

export const BancaProductosModule: React.FC<BancaProductosModuleProps> = ({
  initialBancaId = null,
  hideBancaSelector = false,
  onClose,
  onSaved,
}) => {
  const [selectedBancaId, setSelectedBancaId] = useState<number | null>(initialBancaId);
  const [summaries, setSummaries] = useState<BancaProductSummary[]>([]);
  const [products, setProducts] = useState<BancaProductItem[]>([]);
  const [enabledSet, setEnabledSet] = useState<Set<number>>(new Set());
  const [initialEnabledSet, setInitialEnabledSet] = useState<Set<number>>(new Set());

  const [search, setSearch] = useState('');
  const [typeFilter, setTypeFilter] = useState<string>('ALL');
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [msg, setMsg] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  const loadData = useCallback(async (bancaId?: number | null) => {
    setLoading(true);
    setMsg(null);
    try {
      const res = await api.getBancaProducts(bancaId ?? undefined);
      setSummaries(res.summaries || []);
      setProducts(res.products || []);
      if (typeof res?.banca_id === 'number' && Number.isFinite(res.banca_id)) {
        setSelectedBancaId(res.banca_id);
      } else if (res?.banca_id === null) {
        setSelectedBancaId(null);
      }
      const nextEnabled = new Set<number>(
        (res.products || []).filter((p) => p.enabled).map((p) => p.product_id)
      );
      setEnabledSet(nextEnabled);
      setInitialEnabledSet(new Set(nextEnabled));
    } catch (err) {
      setMsg({
        type: 'err',
        text:
          err instanceof Error
            ? err.message
            : 'No se pudo cargar la configuración de productos por Banca. Verifica que la migración 021 esté aplicada.',
      });
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadData(initialBancaId);
  }, [initialBancaId, loadData]);

  useEffect(() => {
    if (!onClose) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && !saving) {
        onClose();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onClose, saving]);

  const currentSummary = useMemo(
    () => summaries.find((s) => s.banca_id === selectedBancaId) ?? null,
    [summaries, selectedBancaId]
  );

  const filteredProducts = useMemo(() => {
    const q = search.trim().toLowerCase();
    return products.filter((p) => {
      if (typeFilter !== 'ALL' && p.game_type_code !== typeFilter) {
        return false;
      }
      if (!q) return true;
      return (
        p.name.toLowerCase().includes(q) ||
        p.code.toLowerCase().includes(q) ||
        p.game_type_name.toLowerCase().includes(q)
      );
    });
  }, [products, search, typeFilter]);

  const hasChanges = useMemo(() => {
    if (enabledSet.size !== initialEnabledSet.size) return true;
    for (const id of enabledSet) {
      if (!initialEnabledSet.has(id)) return true;
    }
    return false;
  }, [enabledSet, initialEnabledSet]);

  const handleToggleProduct = (productId: number) => {
    setMsg(null);
    setEnabledSet((prev) => {
      const next = new Set(prev);
      if (next.has(productId)) {
        next.delete(productId);
      } else {
        next.add(productId);
      }
      return next;
    });
  };

  const handleBulkVisible = (enable: boolean) => {
    setMsg(null);
    setEnabledSet((prev) => {
      const next = new Set(prev);
      for (const p of filteredProducts) {
        if (enable) {
          next.add(p.product_id);
        } else {
          next.delete(p.product_id);
        }
      }
      return next;
    });
  };

  const handleSwitchBanca = (newBancaId: number) => {
    if (newBancaId === selectedBancaId) return;
    setSelectedBancaId(newBancaId);
    loadData(newBancaId);
  };

  const handleSave = async () => {
    if (selectedBancaId === null) return;
    setSaving(true);
    setMsg(null);
    try {
      const enabledIds = Array.from(enabledSet);
      const res = await api.setBancaProductsBulk({
        banca_id: selectedBancaId,
        enabled_product_ids: enabledIds,
      });
      setInitialEnabledSet(new Set(enabledSet));
      setSummaries((prev) =>
        prev.map((s) =>
          s.banca_id === selectedBancaId
            ? {...s, enabled_products: res.enabled_count}
            : s
        )
      );
      setMsg({
        type: 'ok',
        text: `Productos actualizados para "${currentSummary?.name ?? 'Banca'}": solo estos ${res.enabled_count} producto(s) aparecerán en sus Listeros, Agencias y Taquillas POS/.exe.`,
      });
      if (onSaved) {
        await onSaved();
      }
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error guardando la asignación de productos de la Banca.',
      });
    } finally {
      setSaving(false);
    }
  };

  const content = (
    <div
      className={`glass-surface flex flex-col overflow-hidden rounded-2xl border border-emerald-400/25 bg-[#0b131b] shadow-2xl ${
        onClose ? 'max-h-[90vh] w-full max-w-5xl' : 'w-full'
      }`}
    >
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-white/10 bg-white/[0.03] px-5 py-4">
        <div className="min-w-0">
          <div className="flex items-center gap-2">
            <PackageCheck className="h-5 w-5 shrink-0 text-emerald-400" />
            <h2 className="truncate font-display text-base font-bold text-white">
              Productos Activos por Banca
              {currentSummary ? ` — ${currentSummary.name}` : ''}
            </h2>
          </div>
          <p className="mt-0.5 text-xs text-slate-400">
            Marca únicamente los productos que deseas habilitar para esta Banca. Sus Listeros, Agencias y Taquillas POS/.exe mostrarán y permitirán vender solo los productos activos aquí.
          </p>
        </div>

        <div className="flex items-center gap-2">
          <button
            type="button"
            onClick={() => loadData(selectedBancaId)}
            disabled={loading || saving}
            className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-3 py-1.5 text-xs font-semibold text-white hover:bg-white/[0.12] disabled:opacity-50"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
            Recargar
          </button>
          {onClose && (
            <button
              type="button"
              onClick={onClose}
              disabled={saving}
              className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1.5 text-xs font-semibold text-slate-200 hover:bg-white/[0.12] disabled:opacity-50"
            >
              <X className="h-4 w-4" />
              Cerrar
            </button>
          )}
        </div>
      </div>

      {/* Selector de Banca + Buscador + Acciones masivas */}
      <div className="space-y-3 border-b border-white/10 bg-white/[0.02] px-5 py-3.5">
        <div className="grid grid-cols-1 gap-3 md:grid-cols-12 md:items-end">
          {!hideBancaSelector && (
            <div className="md:col-span-5">
              <label className="block text-[11px] font-semibold uppercase tracking-wider text-slate-400">
                Banca seleccionada
              </label>
              <select
                value={selectedBancaId ?? ''}
                onChange={(e) => {
                  const nextId = Number(e.target.value);
                  if (!Number.isNaN(nextId) && nextId > 0) {
                    handleSwitchBanca(nextId);
                  }
                }}
                disabled={loading || saving || summaries.length === 0}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#080f16] px-3 py-2 text-xs font-semibold text-white focus:border-emerald-400 focus:outline-none"
              >
                {summaries.length === 0 ? (
                  <option value="">Sin Bancas registradas en esta red</option>
                ) : (
                  summaries.map((s) => (
                    <option key={s.banca_id} value={s.banca_id}>
                      {s.code} — {s.name} ({s.enabled_products}/{s.total_products} activos)
                      {s.superbanca_name ? ` · ${s.superbanca_name}` : ''}
                      {s.active ? '' : ' [Inactiva]'}
                    </option>
                  ))
                )}
              </select>
            </div>
          )}

          <div className={hideBancaSelector ? 'md:col-span-7' : 'md:col-span-4'}>
            <label className="block text-[11px] font-semibold uppercase tracking-wider text-slate-400">
              Buscar producto o código
            </label>
            <div className="relative mt-1">
              <Search className="pointer-events-none absolute left-3 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-slate-500" />
              <input
                type="text"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Ej. Lotto Activo, Guácharo, Selva Plus, La Granjita..."
                className="w-full rounded-lg border border-white/15 bg-[#080f16] py-2 pl-8 pr-3 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
              />
            </div>
          </div>

          <div className={`flex flex-wrap items-center justify-end gap-2 ${hideBancaSelector ? 'md:col-span-5' : 'md:col-span-3'}`}>
            <button
              type="button"
              onClick={() => handleBulkVisible(true)}
              disabled={loading || saving || filteredProducts.length === 0}
              className="inline-flex items-center gap-1 rounded-lg border border-emerald-400/30 bg-emerald-500/15 px-2.5 py-2 text-[11px] font-semibold text-emerald-200 hover:bg-emerald-500/25 disabled:opacity-40"
            >
              <CheckSquare className="h-3.5 w-3.5" />
              Activar visibles
            </button>
            <button
              type="button"
              onClick={() => handleBulkVisible(false)}
              disabled={loading || saving || filteredProducts.length === 0}
              className="inline-flex items-center gap-1 rounded-lg border border-rose-400/30 bg-rose-500/15 px-2.5 py-2 text-[11px] font-semibold text-rose-200 hover:bg-rose-500/25 disabled:opacity-40"
            >
              <Square className="h-3.5 w-3.5" />
              Desactivar visibles
            </button>
          </div>
        </div>

        {/* Filter Tabs & Stats */}
        <div className="flex flex-wrap items-center justify-between gap-2 pt-1">
          <div className="flex flex-wrap items-center gap-1.5">
            {GAME_TYPE_FILTERS.map((f) => {
              const active = typeFilter === f.key;
              return (
                <button
                  key={f.key}
                  type="button"
                  onClick={() => setTypeFilter(f.key)}
                  className={`rounded-lg border px-2.5 py-1 text-[11px] font-semibold transition-colors ${
                    active
                      ? 'border-emerald-400/45 bg-emerald-500/20 text-emerald-200'
                      : 'border-white/10 bg-white/[0.04] text-slate-300 hover:bg-white/[0.08]'
                  }`}
                >
                  {f.label}
                </button>
              );
            })}
          </div>

          <div className="flex items-center gap-3 font-mono text-xs tabular-nums">
            <span className="text-slate-400">
              Disponibles: <strong className="text-white">{filteredProducts.length}</strong>
            </span>
            <span className="rounded-md border border-emerald-400/30 bg-emerald-500/15 px-2 py-0.5 font-semibold text-emerald-200">
              Activos en Banca: {enabledSet.size} / {products.length}
            </span>
          </div>
        </div>
      </div>

      {/* Product Grid */}
      <div className={`flex-1 overflow-y-auto p-5 ${onClose ? '' : 'max-h-[560px]'}`}>
        {loading ? (
          <div className="py-12 text-center text-xs text-slate-400">
            Cargando productos disponibles para la Banca...
          </div>
        ) : products.length === 0 ? (
          <div className="py-12 text-center text-xs text-slate-400">
            No hay productos habilitados para esta Banca en su Superbanca o catálogo global.
          </div>
        ) : filteredProducts.length === 0 ? (
          <div className="py-12 text-center text-xs text-slate-400">
            Ningún producto coincide con el filtro actual.
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-2.5 sm:grid-cols-2 lg:grid-cols-3">
            {filteredProducts.map((item) => {
              const isChecked = enabledSet.has(item.product_id);
              return (
                <label
                  key={item.product_id}
                  className={`group flex cursor-pointer items-start gap-3 rounded-xl border p-3.5 transition-all select-none ${
                    isChecked
                      ? 'border-emerald-400/45 bg-emerald-500/10 hover:bg-emerald-500/15'
                      : 'border-white/10 bg-white/[0.02] opacity-75 hover:border-white/20 hover:bg-white/[0.05] hover:opacity-100'
                  }`}
                >
                  <input
                    type="checkbox"
                    checked={isChecked}
                    onChange={() => handleToggleProduct(item.product_id)}
                    className="mt-0.5 h-4 w-4 shrink-0 cursor-pointer rounded border-white/25 bg-[#080f16] accent-emerald-500"
                  />

                  <div className="min-w-0 flex-1">
                    <div className="flex items-center justify-between gap-2">
                      <span className="truncate text-xs font-bold text-white" title={item.name}>
                        {item.name}
                      </span>
                      <span
                        className={`shrink-0 rounded px-1.5 py-0.5 font-mono text-[10px] font-bold ${
                          isChecked
                            ? 'bg-emerald-500/25 text-emerald-200'
                            : 'bg-white/10 text-slate-300'
                        }`}
                      >
                        {item.code}
                      </span>
                    </div>

                    <div className="mt-1.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-[11px] text-slate-400 tabular-nums">
                      <span className="inline-flex items-center gap-1 text-slate-300">
                        <Layers className="h-3 w-3 text-slate-500" />
                        {item.game_type_name}
                      </span>
                      <span>·</span>
                      <span className="font-mono text-amber-300">×{item.payout_multiplier}</span>
                      <span>·</span>
                      <span>{item.draw_times_count} sorteos</span>
                    </div>

                    <div className="mt-1.5 flex items-center justify-between text-[10px]">
                      <span
                        className={
                          isChecked ? 'font-semibold text-emerald-300' : 'font-semibold text-rose-300'
                        }
                      >
                        {isChecked ? 'Visible en sus taquillas' : 'Oculto en esta Banca'}
                      </span>
                    </div>
                  </div>
                </label>
              );
            })}
          </div>
        )}
      </div>

      {/* Footer / Save bar */}
      <div className="space-y-3 border-t border-white/10 bg-white/[0.03] px-5 py-3.5">
        {msg && (
          <div
            className={`rounded-lg border px-3.5 py-2 text-xs font-medium ${
              msg.type === 'ok'
                ? 'border-emerald-400/35 bg-emerald-500/15 text-emerald-200'
                : 'border-rose-500/35 bg-rose-500/15 text-rose-200'
            }`}
          >
            {msg.text}
          </div>
        )}

        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="text-xs text-slate-400">
            {hasChanges ? (
              <span className="font-semibold text-amber-300">
                Tienes cambios sin guardar para {currentSummary?.name ?? 'esta Banca'}.
              </span>
            ) : (
              <span>
                Solo afecta a {currentSummary?.name ?? 'esta Banca'} y sus Listeros/Agencias; no modifica otras Bancas.
              </span>
            )}
          </div>

          <div className="flex items-center gap-2">
            {onClose && (
              <button
                type="button"
                onClick={onClose}
                disabled={saving}
                className="rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12] disabled:opacity-50"
              >
                Cerrar
              </button>
            )}
            <button
              type="button"
              onClick={handleSave}
              disabled={loading || saving || selectedBancaId == null || summaries.length === 0}
              className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/35 px-4 py-2 text-xs font-semibold text-white disabled:opacity-50"
            >
              <Save className="h-3.5 w-3.5" />
              {saving ? 'Guardando...' : 'Guardar Productos de Banca'}
            </button>
          </div>
        </div>
      </div>
    </div>
  );

  if (onClose) {
    return (
      <div
        className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm"
        onClick={(e) => {
          if (e.target === e.currentTarget && !saving) {
            onClose();
          }
        }}
      >
        {content}
      </div>
    );
  }

  return content;
};
