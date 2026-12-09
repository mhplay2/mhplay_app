import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {
  Activity,
  AlertTriangle,
  Building2,
  Eye,
  Flame,
  Grid2x2,
  Lock,
  LogOut,
  Menu,
  RefreshCw,
  Shield,
  ShieldAlert,
  Sliders,
  Trash2,
  Trophy,
  X,
} from 'lucide-react';
import {api} from '../lib/api';
import {
  MasterPremiacionApiModule,
  type MasterAutoSyncController,
} from './MasterPremiacionApiModule';
import {MasterSuperbancaMaestraModule} from './MasterSuperbancaMaestraModule';
import {MasterSuperbancasModule} from './MasterSuperbancasModule';
import {ProductsPanel} from './ProductsPanel';
import {getCaracasCurrentTime, getCaracasTodayISO} from '../shared/resultsParser';
import {
  RBAC_PERMISSION_CATALOG,
  ROLE_LABELS,
  STANDARD_38_ANIMALITOS,
  formatDrawTime12h,
  formatMoney,
  type HierarchyNode,
  type LotteryProduct,
  type MasterDrawResult,
  type MasterRiskLimit,
  type MasterRiskMonitorResponse,
  type MasterRiskMonitorRow,
  type RbacManageableRole,
  type RbacPermissionKey,
  type RbacPermissionRow,
} from '../shared/animalitos';

type MasterTab =
  | 'monitor'
  | 'limites'
  | 'premiacion'
  | 'superbancas'
  | 'maestras'
  | 'rbac'
  | 'productos';

interface MasterAdminWorkspaceProps {
  currentUser: HierarchyNode;
  nodes: HierarchyNode[];
  products: LotteryProduct[];
  onRefreshWorkspace: () => Promise<void>;
  onLogout: () => void;
}

export const MasterAdminWorkspace: React.FC<MasterAdminWorkspaceProps> = ({
  currentUser,
  nodes,
  products,
  onRefreshWorkspace,
  onLogout,
}) => {
  const [activeTab, setActiveTab] = useState<MasterTab>('monitor');
  const [mobileNavOpen, setMobileNavOpen] = useState(false);

  // 1. Monitor Global de Riesgo
  const [monitorDate, setMonitorDate] = useState<string>(getCaracasTodayISO());
  const [monitorProductId, setMonitorProductId] = useState<string>('0');
  const [monitorDrawTime, setMonitorDrawTime] = useState<string>('');
  const [monitorData, setMonitorData] = useState<MasterRiskMonitorResponse | null>(null);
  const [monitorLoading, setMonitorLoading] = useState(false);
  const [monitorError, setMonitorError] = useState<string | null>(null);

  // 2. Cupos Especiales y Bloqueos por Número
  const [riskLimits, setRiskLimits] = useState<MasterRiskLimit[]>([]);
  const [limitScopeNodeId, setLimitScopeNodeId] = useState<string>('global');
  const [limitProductId, setLimitProductId] = useState<string>('all');
  const [limitNumbersRaw, setLimitNumbersRaw] = useState<string>('');
  const [limitMaxAmount, setLimitMaxAmount] = useState<string>('10000');
  const [limitSaving, setLimitSaving] = useState(false);
  const [limitMsg, setLimitMsg] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  // 3. Matriz RBAC
  const [rbacRows, setRbacRows] = useState<RbacPermissionRow[]>([]);
  const [rbacSavingKey, setRbacSavingKey] = useState<string | null>(null);
  const [rbacError, setRbacError] = useState<string | null>(null);

  // 4. Motor Automático Dual de Resultados (Lotería de Hoy ↔ TuAzar)
  const [autoSyncEnabled, setAutoSyncEnabled] = useState<boolean>(() => {
    try {
      const saved = window.localStorage.getItem('mhplay_master_autosync_enabled');
      return saved === null ? true : saved === '1';
    } catch {
      return true;
    }
  });
  const [autoSyncIntervalMin, setAutoSyncIntervalMin] = useState<number>(() => {
    try {
      const saved = Number(window.localStorage.getItem('mhplay_master_autosync_interval_min') || '5');
      return [1, 2, 3, 5, 10].includes(saved) ? saved : 5;
    } catch {
      return 5;
    }
  });
  const [syncTargetDate, setSyncTargetDate] = useState<string>(getCaracasTodayISO());
  const [autoSyncRunning, setAutoSyncRunning] = useState(false);
  const [autoSyncLastRunAt, setAutoSyncLastRunAt] = useState<string | null>(null);
  const [autoSyncLastSummary, setAutoSyncLastSummary] = useState<string | null>(null);
  const [autoSyncLastError, setAutoSyncLastError] = useState<string | null>(null);
  const [autoSyncRefreshToken, setAutoSyncRefreshToken] = useState(0);
  const crossSyncInFlightRef = useRef(false);

  const updateAutoSyncEnabled = useCallback((val: boolean) => {
    setAutoSyncEnabled(val);
    try {
      window.localStorage.setItem('mhplay_master_autosync_enabled', val ? '1' : '0');
    } catch {
      // Ignore storage errors
    }
  }, []);

  const updateAutoSyncIntervalMin = useCallback((mins: number) => {
    const clean = [1, 2, 3, 5, 10].includes(mins) ? mins : 5;
    setAutoSyncIntervalMin(clean);
    try {
      window.localStorage.setItem('mhplay_master_autosync_interval_min', String(clean));
    } catch {
      // Ignore storage errors
    }
  }, []);

  const runCrossSyncNow = useCallback(
    async (overrideDate?: string) => {
      if (crossSyncInFlightRef.current) return;
      crossSyncInFlightRef.current = true;
      setAutoSyncRunning(true);
      setAutoSyncLastError(null);

      const caracasToday = getCaracasTodayISO();
      const targetDate = overrideDate || syncTargetDate || caracasToday;
      const caracasCurrentTime = getCaracasCurrentTime();
      const timestamp = new Date().toLocaleTimeString('es-VE', {
        hour: '2-digit',
        minute: '2-digit',
        second: '2-digit',
      });

      try {
        const provRes = await api.masterGetApiProviders();
        const activeProviders = (provRes.providers || []).filter((p) => p.activo);
        if (activeProviders.length === 0) {
          setAutoSyncLastError(
            'No hay proveedores activos configurados (activa Lotería de Hoy o TuAzar).'
          );
          setAutoSyncLastRunAt(timestamp);
          return;
        }

        const [fetchRes, existingRes] = await Promise.all([
          api.masterFetchExternalResults({
            mode: 'cross_sync',
            target_date: targetDate,
            providers: activeProviders.map((p) => ({
              id: p.id,
              tipo: p.tipo,
              endpoint_url: p.endpoint_url,
              api_token: p.api_token || undefined,
              mapeo_productos_json: p.mapeo_productos_json || {},
            })),
          }),
          api.masterGetSorteoResults({date: targetDate}),
        ]);

        const existingByKey = new Map<string, MasterDrawResult>();
        for (const r of existingRes.results || []) {
          existingByKey.set(`${r.product_code.toUpperCase()}|${r.draw_date}|${r.draw_time}`, r);
        }

        const productsByCode = new Map<string, LotteryProduct>();
        for (const pr of products) {
          if (pr.active === 1) {
            productsByCode.set(pr.code.toUpperCase(), pr);
          }
        }

        let publishedCount = 0;
        let updatedConciliationCount = 0;
        let skippedManual = 0;
        let skippedAutoApiOff = 0;

        for (const item of fetchRes.extracted) {
          if (item.draw_date !== targetDate) continue;
          if (targetDate === caracasToday && item.draw_time > caracasCurrentTime) continue;

          const prod = productsByCode.get(item.product_code.toUpperCase());
          if (!prod) continue;
          if (prod.draw_times && prod.draw_times.length > 0 && !prod.draw_times.includes(item.draw_time)) {
            continue;
          }
          if (!prod.auto_premiar_api) {
            skippedAutoApiOff += 1;
            continue;
          }

          const key = `${prod.code.toUpperCase()}|${item.draw_date}|${item.draw_time}`;
          const existing = existingByKey.get(key);
          if (existing) {
            if (existing.origen === 'manual') {
              skippedManual += 1;
              continue;
            }
            const sameWinner = existing.winning_number === item.winning_number;
            const sameConc =
              (existing.conciliacion_estado || 'unico') === item.conciliacion_estado &&
              (existing.numero_secundario || null) === (item.numero_secundario || null);
            if (sameWinner && sameConc) {
              continue;
            }
          }

          const pubRes = await api.masterPublishOrEditDraw({
            product_id: prod.id,
            draw_date: item.draw_date,
            draw_time: item.draw_time,
            winning_number: item.winning_number,
            origen: 'api',
            provider_id: item.provider_id ?? activeProviders[0].id,
            raw_payload: item,
            skip_if_manual: true,
            conciliacion_estado: item.conciliacion_estado,
            fuente_secundaria: item.fuente_secundaria ?? null,
            numero_secundario: item.numero_secundario ?? null,
          });

          if (pubRes.skipped_manual) {
            skippedManual += 1;
          } else {
            existingByKey.set(key, pubRes.result);
            if (existing) updatedConciliationCount += 1;
            else publishedCount += 1;
          }
        }

        const stats = fetchRes.stats;
        const summary = [
          `Fecha ${targetDate}`,
          `Detectados: ${fetchRes.extracted.length}`,
          stats ? `Coinciden 2 fuentes: ${stats.coincided}` : null,
          stats && stats.discrepancies > 0 ? `Discrepancias: ${stats.discrepancies}` : null,
          `Nuevos premiados: ${publishedCount}`,
          updatedConciliationCount > 0 ? `Conciliación actualizada: ${updatedConciliationCount}` : null,
          skippedManual > 0 ? `Manuales protegidos: ${skippedManual}` : null,
          skippedAutoApiOff > 0 ? `Auto-API OFF: ${skippedAutoApiOff}` : null,
        ]
          .filter(Boolean)
          .join(' · ');

        await Promise.all(
          activeProviders.map((prov) =>
            api
              .masterRecordApiSync({
                provider_id: prov.id,
                estado: 'ok',
                detalle: summary,
              })
              .catch(() => {})
          )
        );

        setAutoSyncLastSummary(summary);
        setAutoSyncLastRunAt(timestamp);
        setAutoSyncRefreshToken((t) => t + 1);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Error durante la sincronización cruzada.';
        setAutoSyncLastError(msg);
        setAutoSyncLastRunAt(timestamp);
      } finally {
        crossSyncInFlightRef.current = false;
        setAutoSyncRunning(false);
      }
    },
    [products, syncTargetDate]
  );

  useEffect(() => {
    if (!autoSyncEnabled || products.length === 0) return;
    const isOvernightQuietWindow = (): boolean => {
      const hhmm = getCaracasCurrentTime();
      return hhmm >= '00:30' && hhmm < '07:30';
    };
    const runIfActive = () => {
      if (typeof document !== 'undefined' && document.visibilityState === 'hidden') return;
      if (isOvernightQuietWindow()) return;
      runCrossSyncNow().catch(() => {});
    };
    const initialTimer = window.setTimeout(runIfActive, 5000);
    const intervalTimer = window.setInterval(
      runIfActive,
      Math.max(1, autoSyncIntervalMin) * 60_000
    );
    return () => {
      window.clearTimeout(initialTimer);
      window.clearInterval(intervalTimer);
    };
  }, [autoSyncEnabled, autoSyncIntervalMin, products.length, runCrossSyncNow]);

  const autoSyncController: MasterAutoSyncController = useMemo(
    () => ({
      status: {
        enabled: autoSyncEnabled,
        intervalMin: autoSyncIntervalMin,
        targetDate: syncTargetDate,
        running: autoSyncRunning,
        lastRunAt: autoSyncLastRunAt,
        lastSummary: autoSyncLastSummary,
        lastError: autoSyncLastError,
      },
      setEnabled: updateAutoSyncEnabled,
      setIntervalMin: updateAutoSyncIntervalMin,
      setTargetDate: setSyncTargetDate,
      runCrossSyncNow,
      refreshToken: autoSyncRefreshToken,
    }),
    [
      autoSyncEnabled,
      autoSyncIntervalMin,
      syncTargetDate,
      autoSyncRunning,
      autoSyncLastRunAt,
      autoSyncLastSummary,
      autoSyncLastError,
      updateAutoSyncEnabled,
      updateAutoSyncIntervalMin,
      runCrossSyncNow,
      autoSyncRefreshToken,
    ]
  );

  const loadMonitor = useCallback(async () => {
    setMonitorLoading(true);
    setMonitorError(null);
    try {
      const res = await api.masterGetRiskMonitor({
        date: monitorDate,
        product_id: Number(monitorProductId) || 0,
        draw_time: monitorDrawTime,
      });
      setMonitorData(res);
    } catch (err) {
      setMonitorError(err instanceof Error ? err.message : 'Error al consultar monitor global.');
    } finally {
      setMonitorLoading(false);
    }
  }, [monitorDate, monitorProductId, monitorDrawTime]);

  const loadLimitsAndRbac = useCallback(async () => {
    try {
      const [limRes, rbacRes] = await Promise.all([
        api.masterGetRiskLimits(),
        api.masterGetRbac(),
      ]);
      setRiskLimits(limRes.limits || []);
      setRbacRows(rbacRes.permissions || []);
    } catch (err) {
      setRbacError(err instanceof Error ? err.message : 'Error cargando configuración Máster.');
    }
  }, []);

  useEffect(() => {
    loadMonitor();
  }, [loadMonitor]);

  useEffect(() => {
    loadLimitsAndRbac();
  }, [loadLimitsAndRbac]);

  const availableDrawTimes = useMemo(() => {
    const pid = Number(monitorProductId);
    if (pid > 0) {
      const prod = products.find((p) => p.id === pid);
      return prod?.draw_times ?? [];
    }
    const set = new Set<string>();
    for (const p of products) {
      for (const t of p.draw_times) set.add(t);
    }
    return Array.from(set).sort();
  }, [products, monitorProductId]);

  const targetEntities = useMemo(() => {
    return nodes.filter((n) => n.role !== 'ROLE_MASTER_ADMIN');
  }, [nodes]);

  const parsedNumbersList = useMemo(() => {
    return Array.from(
      new Set(
        limitNumbersRaw
          .split(/[\s,;]+/)
          .map((s) => s.trim())
          .filter(Boolean)
      )
    );
  }, [limitNumbersRaw]);

  const toggleNumberChip = (num: string) => {
    const exists = parsedNumbersList.includes(num);
    const next = exists
      ? parsedNumbersList.filter((n) => n !== num)
      : [...parsedNumbersList, num];
    setLimitNumbersRaw(next.join(', '));
  };

  const handleSaveRiskLimits = async (e: React.FormEvent) => {
    e.preventDefault();
    setLimitMsg(null);
    if (parsedNumbersList.length === 0) {
      setLimitMsg({type: 'err', text: 'Ingresa o selecciona al menos un número (ej. 26, 36, 40).'});
      return;
    }
    const amount = Number(limitMaxAmount);
    if (Number.isNaN(amount) || amount < 0) {
      setLimitMsg({type: 'err', text: 'El monto máximo debe ser 0 (bloqueo total) o mayor.'});
      return;
    }
    setLimitSaving(true);
    try {
      const res = await api.masterUpsertRiskLimits({
        producto_id: limitProductId === 'all' ? null : Number(limitProductId),
        nodo_id: limitScopeNodeId === 'global' ? null : Number(limitScopeNodeId),
        numeros: parsedNumbersList,
        monto_maximo: amount,
        activo: true,
      });
      setLimitMsg({
        type: 'ok',
        text: `Regla de riesgo aplicada a ${res.updated_count} número(s). Validación activa en todas las taquillas.`,
      });
      await Promise.all([loadLimitsAndRbac(), loadMonitor()]);
    } catch (err) {
      setLimitMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo guardar el límite de riesgo.',
      });
    } finally {
      setLimitSaving(false);
    }
  };

  const handleDeleteRiskLimit = async (id: number) => {
    setLimitMsg(null);
    try {
      await api.masterDeleteRiskLimit(id);
      await Promise.all([loadLimitsAndRbac(), loadMonitor()]);
    } catch (err) {
      setLimitMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error al eliminar límite.',
      });
    }
  };

  const handleQuickSetLimitFromMonitor = (row: MasterRiskMonitorRow) => {
    setLimitScopeNodeId('global');
    setLimitProductId(String(row.product_id));
    setLimitNumbersRaw(row.numero_animal);
    setLimitMaxAmount(
      row.global_limit !== null ? String(row.global_limit) : String(Math.max(1000, Math.round(row.total_bet)))
    );
    setLimitMsg(null);
    setActiveTab('limites');
  };

  const rbacLookup = useMemo(() => {
    const map = new Map<string, boolean>();
    for (const r of rbacRows) {
      map.set(`${r.rol}:${r.permiso_key}`, r.habilitado);
    }
    return map;
  }, [rbacRows]);

  const getRawRbac = (rol: RbacManageableRole, key: RbacPermissionKey): boolean => {
    return rbacLookup.get(`${rol}:${key}`) ?? true;
  };

  const getEffectiveRbac = (rol: RbacManageableRole, key: RbacPermissionKey): boolean => {
    const sb = getRawRbac('superbanca', key);
    if (rol === 'superbanca') return sb;
    const bn = getRawRbac('banca', key);
    if (rol === 'banca') return sb && bn;
    const ls = getRawRbac('listero', key);
    return sb && bn && ls;
  };

  const handleToggleRbac = async (rol: RbacManageableRole, key: RbacPermissionKey) => {
    const current = getRawRbac(rol, key);
    const id = `${rol}:${key}`;
    setRbacSavingKey(id);
    setRbacError(null);
    try {
      await api.masterSetRbac({
        rol,
        permiso_key: key,
        habilitado: !current,
      });
      await loadLimitsAndRbac();
    } catch (err) {
      setRbacError(err instanceof Error ? err.message : 'No se pudo actualizar el permiso.');
    } finally {
      setRbacSavingKey(null);
    }
  };

  const criticalAlertsCount = useMemo(() => {
    if (!monitorData) return 0;
    return monitorData.rows.filter((r) => r.saturation_pct !== null && r.saturation_pct >= 85).length;
  }, [monitorData]);

  const navItems: {id: MasterTab; label: string; icon: React.ReactNode}[] = [
    {
      id: 'monitor',
      label: 'Monitor Global de Riesgo',
      icon: <Activity className="h-4 w-4 shrink-0" />,
    },
    {
      id: 'limites',
      label: 'Cupos y Bloqueos por Número',
      icon: <ShieldAlert className="h-4 w-4 shrink-0" />,
    },
    {
      id: 'premiacion',
      label: 'Premiación y APIs Auto',
      icon: <Trophy className="h-4 w-4 shrink-0" />,
    },
    {
      id: 'superbancas',
      label: 'Gestión de Superbancas',
      icon: <Building2 className="h-4 w-4 shrink-0" />,
    },
    {
      id: 'maestras',
      label: 'Superbanca Maestra',
      icon: <Eye className="h-4 w-4 shrink-0" />,
    },
    {
      id: 'rbac',
      label: 'Matriz de Permisos (RBAC)',
      icon: <Sliders className="h-4 w-4 shrink-0" />,
    },
    {
      id: 'productos',
      label: 'Catálogo y Figuras (Productos)',
      icon: <Grid2x2 className="h-4 w-4 shrink-0" />,
    },
  ];

  const sidebarContent = (
    <div className="flex h-full flex-col border-r border-rose-500/20 bg-[#0d1117]/95 backdrop-blur-xl text-slate-100">
      <div className="border-b border-rose-500/20 px-5 py-5">
        <div className="flex items-center gap-3">
          <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg border border-rose-400/35 bg-rose-500/15 text-rose-300">
            <Shield className="h-5 w-5" />
          </div>
          <div className="min-w-0">
            <div className="font-display text-base font-extrabold tracking-tight text-white">
              MHplay Máster
            </div>
            <div className="truncate font-mono text-[11px] text-rose-300">
              ROLE_MASTER_ADMIN · Oculto
            </div>
          </div>
        </div>
      </div>

      <nav className="flex-1 space-y-1.5 p-3">
        {navItems.map((item) => {
          const active = activeTab === item.id;
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => {
                setActiveTab(item.id);
                setMobileNavOpen(false);
              }}
              className={`flex w-full items-center gap-3 rounded-lg px-3.5 py-2.5 text-left text-sm font-semibold transition-all whitespace-nowrap ${
                active
                  ? 'border border-rose-400/35 bg-rose-500/20 text-white'
                  : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
              }`}
            >
              {item.icon}
              <span>{item.label}</span>
            </button>
          );
        })}
      </nav>

      <div className="border-t border-white/10 p-3">
        <div className="mb-2 rounded-lg border border-white/10 bg-white/[0.03] px-3 py-2 text-[11px] text-slate-400">
          Modo Invisible activo: esta cuenta no aparece en listas ni reportes de la Superbanca.
        </div>
        <button
          type="button"
          onClick={onLogout}
          className="flex w-full items-center gap-2.5 rounded-lg px-3.5 py-2.5 text-xs font-semibold text-slate-400 transition-colors hover:bg-red-500/15 hover:text-red-300 whitespace-nowrap"
        >
          <LogOut className="h-4 w-4 shrink-0" />
          <span>Cerrar Sesión ({currentUser.username})</span>
        </button>
      </div>
    </div>
  );

  const rbacCategories = ['Módulos', 'Red y Hardware', 'Operación y Cupos', 'Reportes y Campos'] as const;

  return (
    <div className="flex min-h-screen text-slate-100">
      <aside className="hidden w-[280px] shrink-0 lg:block">
        <div className="sticky top-0 h-screen">{sidebarContent}</div>
      </aside>

      {mobileNavOpen && (
        <div className="fixed inset-0 z-50 flex lg:hidden">
          <div className="w-[280px] bg-[#0d1117] shadow-2xl">
            <div className="flex justify-end p-2">
              <button
                type="button"
                aria-label="Cerrar menú"
                onClick={() => setMobileNavOpen(false)}
                className="rounded-lg p-1.5 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>
            <div className="h-[calc(100%-48px)]">{sidebarContent}</div>
          </div>
          <div className="flex-1 bg-black/60 backdrop-blur-xs" onClick={() => setMobileNavOpen(false)} />
        </div>
      )}

      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-30 flex items-center justify-between gap-4 border-b border-rose-500/20 bg-[#0d141c]/90 px-6 py-4 backdrop-blur-md">
          <div className="flex items-center gap-3">
            <button
              type="button"
              onClick={() => setMobileNavOpen(true)}
              className="rounded-lg p-1.5 text-slate-300 hover:bg-white/10 lg:hidden"
            >
              <Menu className="h-5 w-5" />
            </button>
            <div>
              <h1 className="font-display text-base font-bold text-white">
                {activeTab === 'monitor'
                  ? 'Monitor Global de Números Jugados (Riesgo en Tiempo Real)'
                  : activeTab === 'limites'
                  ? 'Gestión de Cupos Especiales y Bloqueos por Número'
                  : activeTab === 'premiacion'
                  ? 'Premiación de Sorteos y Automatización por APIs'
                  : activeTab === 'superbancas'
                  ? 'Creación y Control Global de Superbancas'
                  : activeTab === 'maestras'
                  ? 'Superbanca Maestra (Auditoría Exclusiva de Ventas)'
                  : 'Matriz de Permisos Granulares y Visibilidad (RBAC)'}
              </h1>
            </div>
          </div>
          <div className="flex items-center gap-2 text-xs">
            <span className="inline-flex items-center gap-1.5 rounded-md border border-rose-400/30 bg-rose-500/15 px-2.5 py-1 font-mono font-semibold text-rose-200">
              <Lock className="h-3 w-3" />
              MÁSTER GLOBAL
            </span>
          </div>
        </header>

        <main className="mx-auto w-full max-w-[1440px] flex-1 space-y-6 p-5 lg:p-7">
          {/* TAB 1: MONITOR GLOBAL DE RIESGO */}
          {activeTab === 'monitor' && (
            <div className="space-y-6">
              <div className="grid grid-cols-2 gap-4 lg:grid-cols-4">
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-400">Total Jugado en Toda la Red</div>
                  <div className="mt-1 font-mono text-xl font-bold text-white tabular-nums">
                    {formatMoney(monitorData?.total_bet_red ?? 0)}
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-400">Exposición Máxima (Premios)</div>
                  <div className="mt-1 font-mono text-xl font-bold text-amber-300 tabular-nums">
                    {formatMoney(monitorData?.total_potential_payout ?? 0)}
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-400">Reglas Activas de Riesgo</div>
                  <div className="mt-1 font-mono text-xl font-bold text-emerald-300 tabular-nums">
                    {riskLimits.filter((l) => l.activo).length}
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-400">Alertas de Saturación (≥ 85%)</div>
                  <div className="mt-1 font-mono text-xl font-bold text-rose-400 tabular-nums">
                    {criticalAlertsCount}
                  </div>
                </div>
              </div>

              <div className="glass-surface flex flex-wrap items-end justify-between gap-3 rounded-xl border border-white/10 p-4">
                <div className="flex flex-wrap items-end gap-3">
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">Fecha</label>
                    <input
                      type="date"
                      value={monitorDate}
                      onChange={(e) => setMonitorDate(e.target.value)}
                      className="mt-1 rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
                    />
                  </div>
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">
                      Producto / Juego
                    </label>
                    <select
                      value={monitorProductId}
                      onChange={(e) => {
                        setMonitorProductId(e.target.value);
                        setMonitorDrawTime('');
                      }}
                      className="mt-1 rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
                    >
                      <option value="0">Todos los Productos</option>
                      {products.map((p) => (
                        <option key={p.id} value={String(p.id)}>
                          {p.name} ({p.code})
                        </option>
                      ))}
                    </select>
                  </div>
                  <div>
                    <label className="block text-[11px] font-semibold text-slate-300">
                      Sorteo / Horario
                    </label>
                    <select
                      value={monitorDrawTime}
                      onChange={(e) => setMonitorDrawTime(e.target.value)}
                      className="mt-1 rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
                    >
                      <option value="">Todos los Horarios</option>
                      {availableDrawTimes.map((t) => (
                        <option key={t} value={t}>
                          {formatDrawTime12h(t)} ({t})
                        </option>
                      ))}
                    </select>
                  </div>
                </div>

                <button
                  type="button"
                  onClick={loadMonitor}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-1.5 text-xs font-semibold text-white hover:bg-white/[0.12]"
                >
                  <RefreshCw className={`h-3.5 w-3.5 ${monitorLoading ? 'animate-spin' : ''}`} />
                  Actualizar Riesgo
                </button>
              </div>

              {monitorError && (
                <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-4 py-2.5 text-xs text-rose-200">
                  {monitorError}
                </div>
              )}

              <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
                <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
                  <div className="flex items-center gap-2 text-xs font-bold text-white">
                    <Flame className="h-4 w-4 text-rose-400" />
                    Consolidado Global de Números Jugados (Mayor a Menor Riesgo)
                  </div>
                  <span className="text-[11px] text-slate-400">
                    {monitorData?.rows.length ?? 0} combinaciones activas
                  </span>
                </div>
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
                    <tr>
                      <th className="px-4 py-3">#</th>
                      <th className="px-4 py-3">Número / Jugada</th>
                      <th className="px-4 py-3">Producto</th>
                      <th className="px-4 py-3 text-right">Jugadas / Tickets</th>
                      <th className="px-4 py-3 text-right">Total Red Apostado</th>
                      <th className="px-4 py-3 text-right">Premio Potencial</th>
                      <th className="px-4 py-3">Cupo Global Máster</th>
                      <th className="px-4 py-3 text-right">Control</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/[0.06]">
                    {!monitorData || monitorData.rows.length === 0 ? (
                      <tr>
                        <td colSpan={8} className="px-4 py-10 text-center text-slate-400">
                          No hay jugadas registradas para los filtros seleccionados.
                        </td>
                      </tr>
                    ) : (
                      monitorData.rows.map((row, idx) => {
                        const pct = row.saturation_pct ?? 0;
                        const barColor =
                          pct >= 90 ? 'bg-rose-500' : pct >= 70 ? 'bg-amber-400' : 'bg-emerald-400';
                        return (
                          <tr
                            key={`${row.product_id}-${row.numero_animal}`}
                            className="hover:bg-white/[0.03]"
                          >
                            <td className="px-4 py-3 font-mono text-slate-400">{idx + 1}</td>
                            <td className="px-4 py-3">
                              <span className="font-mono text-sm font-bold text-emerald-300">
                                N° {row.numero_animal}
                              </span>{' '}
                              <span className="font-semibold text-white">({row.nombre_animal})</span>
                            </td>
                            <td className="px-4 py-3">
                              <span className="font-medium text-slate-200">{row.product_name}</span>{' '}
                              <span className="font-mono text-[11px] text-slate-400">
                                ({row.product_code})
                              </span>
                            </td>
                            <td className="px-4 py-3 text-right font-mono text-slate-300 tabular-nums">
                              {row.plays_count} / {row.tickets_count}
                            </td>
                            <td className="px-4 py-3 text-right font-mono text-sm font-bold text-white tabular-nums">
                              {formatMoney(row.total_bet)}
                            </td>
                            <td className="px-4 py-3 text-right font-mono text-amber-300 tabular-nums">
                              {formatMoney(row.potential_payout)}
                            </td>
                            <td className="px-4 py-3 min-w-[170px]">
                              {row.global_limit === null ? (
                                <span className="text-[11px] text-slate-500">Sin límite global</span>
                              ) : row.global_limit === 0 ? (
                                <span className="inline-flex items-center gap-1 rounded border border-rose-500/40 bg-rose-500/20 px-2 py-0.5 text-[11px] font-bold text-rose-200">
                                  <AlertTriangle className="h-3 w-3" /> BLOQUEADO (0)
                                </span>
                              ) : (
                                <div className="space-y-1">
                                  <div className="flex justify-between font-mono text-[11px]">
                                    <span className="text-slate-200">
                                      Tope: {formatMoney(row.global_limit)}
                                    </span>
                                    <span className="text-slate-300">{pct.toFixed(0)}%</span>
                                  </div>
                                  <div className="h-1.5 w-full overflow-hidden rounded-full bg-white/10">
                                    <div
                                      className={`h-full ${barColor}`}
                                      style={{width: `${Math.min(100, pct)}%`}}
                                    />
                                  </div>
                                </div>
                              )}
                            </td>
                            <td className="px-4 py-3 text-right">
                              <button
                                type="button"
                                onClick={() => handleQuickSetLimitFromMonitor(row)}
                                className="rounded-md border border-rose-400/35 bg-rose-500/15 px-2.5 py-1 text-[11px] font-semibold text-rose-200 hover:bg-rose-500/25"
                              >
                                Fijar Tope
                              </button>
                            </td>
                          </tr>
                        );
                      })
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {/* TAB 2: CUPOS ESPECIALES Y BLOQUEOS POR NÚMERO */}
          {activeTab === 'limites' && (
            <div className="space-y-6">
              <form
                onSubmit={handleSaveRiskLimits}
                className="glass-surface space-y-5 rounded-xl border border-white/10 p-5"
              >
                <div>
                  <h2 className="font-display text-base font-bold text-white">
                    Configurar Tope Máximo o Bloqueo por Número(s)
                  </h2>
                  <p className="mt-1 text-xs text-slate-400">
                    Aplica un límite acumulado a toda la red global o a una entidad específica. Las taquillas rebotarán automáticamente las jugadas con «Número sobrepasado de cupo global».
                  </p>
                </div>

                <div className="grid grid-cols-1 gap-4 md:grid-cols-4">
                  <div>
                    <label className="block text-xs font-semibold text-slate-300">
                      Alcance (Global o Entidad)
                    </label>
                    <select
                      value={limitScopeNodeId}
                      onChange={(e) => setLimitScopeNodeId(e.target.value)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
                    >
                      <option value="global">Toda la Red Global</option>
                      {targetEntities.map((n) => (
                        <option key={n.id} value={String(n.id)}>
                          {ROLE_LABELS[n.role]}: {n.name} ({n.code})
                        </option>
                      ))}
                    </select>
                  </div>

                  <div>
                    <label className="block text-xs font-semibold text-slate-300">
                      Producto / Lotería
                    </label>
                    <select
                      value={limitProductId}
                      onChange={(e) => setLimitProductId(e.target.value)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
                    >
                      <option value="all">Todos los Productos</option>
                      {products.map((p) => (
                        <option key={p.id} value={String(p.id)}>
                          {p.name} ({p.code})
                        </option>
                      ))}
                    </select>
                  </div>

                  <div>
                    <label className="block text-xs font-semibold text-slate-300">
                      Números (separados por coma)
                    </label>
                    <input
                      type="text"
                      value={limitNumbersRaw}
                      onChange={(e) => setLimitNumbersRaw(e.target.value)}
                      placeholder="Ej. 26, 36, 40 o 123"
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
                    />
                  </div>

                  <div>
                    <label className="block text-xs font-semibold text-slate-300">
                      Tope Máximo Acumulado (Bs.)
                    </label>
                    <input
                      type="number"
                      min={0}
                      step="1"
                      required
                      value={limitMaxAmount}
                      onChange={(e) => setLimitMaxAmount(e.target.value)}
                      className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
                    />
                    <span className="mt-1 block text-[10px] text-slate-400">
                      Coloca 0 para bloqueo total del número.
                    </span>
                  </div>
                </div>

                {/* Selección rápida por chips de Animalitos */}
                <div className="space-y-2 rounded-lg border border-white/10 bg-[#0b131b]/70 p-3">
                  <div className="text-[11px] font-semibold text-slate-300">
                    Selección Rápida Múltiple (Animalitos 0–36):
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {STANDARD_38_ANIMALITOS.map((a) => {
                      const active = parsedNumbersList.includes(a.number);
                      return (
                        <button
                          key={a.number}
                          type="button"
                          onClick={() => toggleNumberChip(a.number)}
                          className={`rounded-md border px-2 py-1 font-mono text-[11px] transition-colors ${
                            active
                              ? 'border-rose-400 bg-rose-500/25 font-bold text-white'
                              : 'border-white/10 bg-white/[0.03] text-slate-300 hover:bg-white/[0.08]'
                          }`}
                          title={a.name}
                        >
                          {a.number}
                        </button>
                      );
                    })}
                  </div>
                </div>

                {limitMsg && (
                  <div
                    className={`rounded-lg border px-3.5 py-2.5 text-xs font-medium ${
                      limitMsg.type === 'ok'
                        ? 'border-emerald-400/35 bg-emerald-500/15 text-emerald-200'
                        : 'border-rose-500/35 bg-rose-500/15 text-rose-200'
                    }`}
                  >
                    {limitMsg.text}
                  </div>
                )}

                <div className="flex justify-end">
                  <button
                    type="submit"
                    disabled={limitSaving}
                    className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-50"
                  >
                    {limitSaving ? 'Aplicando Regla...' : 'Guardar Límite de Riesgo'}
                  </button>
                </div>
              </form>

              <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
                <div className="border-b border-white/10 bg-white/[0.03] px-4 py-3 text-xs font-bold text-white">
                  Límites de Riesgo Especiales Activos ({riskLimits.length})
                </div>
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
                    <tr>
                      <th className="px-4 py-3">Alcance / Entidad</th>
                      <th className="px-4 py-3">Producto</th>
                      <th className="px-4 py-3">Número</th>
                      <th className="px-4 py-3 text-right">Tope Máximo</th>
                      <th className="px-4 py-3">Actualizado</th>
                      <th className="px-4 py-3 text-right">Acción</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/[0.06]">
                    {riskLimits.length === 0 ? (
                      <tr>
                        <td colSpan={6} className="px-4 py-8 text-center text-slate-400">
                          No hay límites especiales configurados por el Máster todavía.
                        </td>
                      </tr>
                    ) : (
                      riskLimits.map((lim) => (
                        <tr key={lim.id} className="hover:bg-white/[0.03]">
                          <td className="px-4 py-3">
                            {lim.nodo_id === null ? (
                              <span className="inline-flex items-center rounded border border-rose-400/35 bg-rose-500/15 px-2 py-0.5 text-[11px] font-bold text-rose-200">
                                Toda la Red Global
                              </span>
                            ) : (
                              <span className="font-semibold text-white">
                                {lim.nodo_rol ? `${ROLE_LABELS[lim.nodo_rol]}: ` : ''}
                                {lim.nodo_nombre}
                              </span>
                            )}
                          </td>
                          <td className="px-4 py-3 text-slate-300">
                            {lim.producto_nombre
                              ? `${lim.producto_nombre} (${lim.producto_codigo})`
                              : 'Todos los Productos'}
                          </td>
                          <td className="px-4 py-3 font-mono text-sm font-bold text-emerald-300">
                            #{lim.numero_animal}
                          </td>
                          <td className="px-4 py-3 text-right font-mono font-bold text-white tabular-nums">
                            {lim.monto_maximo === 0 ? (
                              <span className="text-rose-400">BLOQUEADO (Bs. 0)</span>
                            ) : (
                              formatMoney(lim.monto_maximo)
                            )}
                          </td>
                          <td className="px-4 py-3 font-mono text-[11px] text-slate-400">
                            {lim.updated_at}
                          </td>
                          <td className="px-4 py-3 text-right">
                            <button
                              type="button"
                              onClick={() => handleDeleteRiskLimit(lim.id)}
                              className="inline-flex items-center gap-1 rounded border border-rose-400/30 bg-rose-500/10 px-2.5 py-1 text-[11px] text-rose-200 hover:bg-rose-500/20"
                            >
                              <Trash2 className="h-3 w-3" />
                              Eliminar
                            </button>
                          </td>
                        </tr>
                      ))
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {/* TAB 3: PREMIACIÓN DE SORTEOS Y APIS AUTOMÁTICAS */}
          {activeTab === 'premiacion' && (
            <MasterPremiacionApiModule
              products={products}
              onRefreshWorkspace={onRefreshWorkspace}
              autoSyncController={autoSyncController}
            />
          )}

          {/* TAB 4: CREACIÓN Y GESTIÓN DE SUPERBANCAS */}
          {activeTab === 'superbancas' && (
            <MasterSuperbancasModule onRefreshWorkspace={onRefreshWorkspace} />
          )}

          {/* TAB 5: SUPERBANCA MAESTRA (SOLO VENTAS) */}
          {activeTab === 'maestras' && <MasterSuperbancaMaestraModule />}

          {/* TAB 7: CATÁLOGO Y FIGURAS DE PRODUCTOS */}
          {activeTab === 'productos' && (
            <ProductsPanel
              products={products}
              userRole={currentUser.role}
              currentUserId={currentUser.id}
              canManageOverride={true}
              onRefresh={onRefreshWorkspace}
            />
          )}
          {activeTab === 'rbac' && (
            <div className="space-y-5">
              <div className="glass-surface rounded-xl border border-white/10 p-4">
                <h2 className="font-display text-base font-bold text-white">
                  Control Jerárquico de Permisos Granulares (Superbanca → Banca → Listero)
                </h2>
                <p className="mt-1 text-xs text-slate-400">
                  Activa o desactiva módulos, acciones, campos y reportes por nivel. Las reglas del Máster se aplican en backend y frontend y sobreescriben cualquier configuración inferior (si un nivel superior tiene restringido un permiso, los niveles debajo heredan el bloqueo).
                </p>
              </div>

              {rbacError && (
                <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-4 py-2.5 text-xs text-rose-200">
                  {rbacError}
                </div>
              )}

              <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-white/10 bg-white/[0.04] text-slate-300">
                    <tr>
                      <th className="px-4 py-3.5">Permiso / Módulo / Campo</th>
                      <th className="px-4 py-3.5 text-center">Superbanca</th>
                      <th className="px-4 py-3.5 text-center">Bancas</th>
                      <th className="px-4 py-3.5 text-center">Listeros</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/[0.06]">
                    {rbacCategories.map((cat) => (
                      <React.Fragment key={cat}>
                        <tr className="bg-white/[0.03]">
                          <td
                            colSpan={4}
                            className="px-4 py-2 font-display text-[11px] font-bold uppercase tracking-wider text-emerald-300"
                          >
                            {cat}
                          </td>
                        </tr>
                        {RBAC_PERMISSION_CATALOG.filter((item) => item.category === cat).map(
                          (item) => (
                            <tr key={item.key} className="hover:bg-white/[0.02]">
                              <td className="px-4 py-3">
                                <div className="font-semibold text-white">{item.label}</div>
                                <div className="text-[11px] text-slate-400">{item.description}</div>
                              </td>
                              {(['superbanca', 'banca', 'listero'] as RbacManageableRole[]).map(
                                (rol) => {
                                  const raw = getRawRbac(rol, item.key);
                                  const effective = getEffectiveRbac(rol, item.key);
                                  const inheritedBlock = raw && !effective;
                                  const busy = rbacSavingKey === `${rol}:${item.key}`;
                                  return (
                                    <td key={rol} className="px-4 py-3 text-center">
                                      <button
                                        type="button"
                                        disabled={busy}
                                        onClick={() => handleToggleRbac(rol, item.key)}
                                        className={`inline-flex items-center gap-1.5 rounded-md border px-3 py-1 text-[11px] font-semibold transition-colors disabled:opacity-50 ${
                                          effective
                                            ? 'border-emerald-400/35 bg-emerald-500/20 text-emerald-200 hover:bg-emerald-500/30'
                                            : inheritedBlock
                                            ? 'border-amber-400/35 bg-amber-500/15 text-amber-200'
                                            : 'border-rose-400/35 bg-rose-500/15 text-rose-200 hover:bg-rose-500/25'
                                        }`}
                                      >
                                        {effective
                                          ? 'Permitido'
                                          : inheritedBlock
                                          ? 'Bloqueado (Superior)'
                                          : 'Denegado'}
                                      </button>
                                    </td>
                                  );
                                }
                              )}
                            </tr>
                          )
                        )}
                      </React.Fragment>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}
        </main>
      </div>
    </div>
  );
};
