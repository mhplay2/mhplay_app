import React, {useCallback, useState} from 'react';
import {BarChart3, Download, Eye, LogOut, Menu, Printer, RefreshCw, X} from 'lucide-react';
import {api} from '../lib/api';
import {
  formatMoney,
  getLocalTodayISO,
  type HierarchyNode,
  type MaestraSalesReportResponse,
} from '../shared/animalitos';

interface SuperbancaMaestraWorkspaceProps {
  currentUser: HierarchyNode;
  onLogout: () => void;
}

export const SuperbancaMaestraWorkspace: React.FC<SuperbancaMaestraWorkspaceProps> = ({
  currentUser,
  onLogout,
}) => {
  const [mobileNavOpen, setMobileNavOpen] = useState(false);
  const [fromDate, setFromDate] = useState(getLocalTodayISO());
  const [toDate, setToDate] = useState(getLocalTodayISO());
  const [selectedSuperbancaId, setSelectedSuperbancaId] = useState<number>(0);
  const [report, setReport] = useState<MaestraSalesReportResponse | null>(null);
  const [assignedSuperbancas, setAssignedSuperbancas] = useState<
    MaestraSalesReportResponse['assigned_superbancas']
  >([]);
  const [accesoTodas, setAccesoTodas] = useState<boolean>(false);
  const [hasLoaded, setHasLoaded] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const clearLoadedReport = () => {
    setReport(null);
    setHasLoaded(false);
    setError(null);
  };

  const loadSalesReport = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await api.getMaestraSalesReport({
        from: fromDate,
        to: toDate,
        superbanca_id: selectedSuperbancaId,
      });
      setReport(res);
      setAssignedSuperbancas(res.assigned_superbancas || []);
      setAccesoTodas(Boolean(res.acceso_todas));
      setHasLoaded(true);
    } catch (err) {
      setError(
        err instanceof Error ? err.message : 'No se pudo cargar el reporte consolidado de ventas.'
      );
    } finally {
      setLoading(false);
    }
  }, [fromDate, toDate, selectedSuperbancaId]);

  const clampRangeMax7Days = (fIso: string, tIso: string): {from: string; to: string} => {
    const safeTo = /^\d{4}-\d{2}-\d{2}$/.test(tIso) ? tIso : getLocalTodayISO();
    const safeFrom = /^\d{4}-\d{2}-\d{2}$/.test(fIso) ? fIso : safeTo;
    const normFrom = safeFrom <= safeTo ? safeFrom : safeTo;
    const endMs = Date.parse(`${safeTo}T00:00:00Z`);
    const startMs = Date.parse(`${normFrom}T00:00:00Z`);
    if (!Number.isFinite(endMs) || !Number.isFinite(startMs)) return {from: safeTo, to: safeTo};
    const minStart = endMs - 6 * 86_400_000;
    return startMs < minStart
      ? {from: new Date(minStart).toISOString().slice(0, 10), to: safeTo}
      : {from: normFrom, to: safeTo};
  };

  const setPresetRange = (daysBack: number) => {
    const safeDays = Math.min(Math.max(daysBack, 0), 6);
    const end = new Date();
    const start = new Date();
    start.setDate(end.getDate() - safeDays);
    const fmt = (d: Date) =>
      `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    clearLoadedReport();
    if (safeDays === 1) {
      const y = fmt(start);
      setFromDate(y);
      setToDate(y);
    } else {
      setFromDate(fmt(start));
      setToDate(fmt(end));
    }
  };

  const csvCell = (val: string | number | null | undefined) => {
    const s = String(val ?? '');
    return `"${s.replace(/"/g, '""')}"`;
  };

  const exportCsv = () => {
    if (!hasLoaded || !report || (report.by_superbanca.length === 0 && report.by_banca.length === 0)) {
      return;
    }
    const headers = [
      'Tipo',
      'Codigo',
      'Entidad',
      'Razon_Social',
      'RIF',
      'Direccion_Fiscal',
      'Telefono_Contacto',
      'Superbanca_Padre',
      'Tickets_Vendidos',
      'Ventas_Brutas',
      'Comisiones',
      'Premios_Generados',
      'Utilidad_Neta',
      'Ticket_Promedio',
    ];
    const rows = [
      ...report.by_superbanca.map((sb) => [
        'Superbanca',
        sb.code,
        csvCell(sb.name),
        csvCell(sb.razon_social || ''),
        csvCell(sb.rif || ''),
        csvCell(sb.direccion_fiscal || ''),
        csvCell(sb.telefono_contacto || ''),
        '-',
        sb.tickets_sold,
        sb.gross_sales.toFixed(2),
        sb.commission_amount.toFixed(2),
        sb.prizes_generated.toFixed(2),
        sb.net_profit.toFixed(2),
        sb.avg_ticket.toFixed(2),
      ]),
      ...report.by_banca.map((bn) => [
        'Banca',
        bn.code,
        csvCell(bn.name),
        csvCell(bn.razon_social || ''),
        csvCell(bn.rif || ''),
        csvCell(bn.direccion_fiscal || ''),
        csvCell(bn.telefono_contacto || ''),
        csvCell(bn.superbanca_name),
        bn.tickets_sold,
        bn.gross_sales.toFixed(2),
        bn.commission_amount.toFixed(2),
        bn.prizes_generated.toFixed(2),
        bn.net_profit.toFixed(2),
        bn.avg_ticket.toFixed(2),
      ]),
    ];
    const csv = [headers.join(','), ...rows.map((r) => r.join(','))].join('\n');
    const blob = new Blob([csv], {type: 'text/csv;charset=utf-8;'});
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `mhplay-ventas-maestra-${fromDate}-${toDate}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const handlePrintPdf = () => {
    if (!hasLoaded || !report || (report.by_superbanca.length === 0 && report.by_banca.length === 0)) {
      return;
    }
    document.body.setAttribute('data-print-mode', 'report');
    const cleanup = () => {
      document.body.removeAttribute('data-print-mode');
      window.removeEventListener('afterprint', cleanup);
    };
    window.addEventListener('afterprint', cleanup);
    setTimeout(() => {
      window.print();
      setTimeout(cleanup, 1200);
    }, 60);
  };

  const sidebarContent = (
    <div className="flex h-full flex-col border-r border-white/10 bg-[#101821]/95 backdrop-blur-xl text-slate-100">
      <div className="border-b border-white/10 px-5 py-5">
        <div className="flex items-center gap-3">
          <img
            src="/assets/aistudio/image_ddb9b366.png"
            alt="MHplay"
            className="h-10 w-10 shrink-0 rounded-lg border border-white/10 object-cover"
          />
          <div className="min-w-0">
            <div className="font-display text-base font-extrabold tracking-tight text-white">
              MHplay Auditoría
            </div>
            <div className="truncate text-xs text-emerald-300">
              {currentUser.name}
            </div>
          </div>
        </div>
      </div>

      <nav className="flex-1 space-y-1.5 p-3">
        <button
          type="button"
          onClick={() => setMobileNavOpen(false)}
          className="btn-emerald flex w-full items-center gap-3 rounded-lg border border-emerald-400/30 px-3.5 py-2.5 text-left text-sm font-semibold text-white whitespace-nowrap"
        >
          <BarChart3 className="h-4 w-4 shrink-0" />
          <span>Reportes de Ventas</span>
        </button>

        <div className="mt-4 rounded-lg border border-white/10 bg-white/[0.03] p-3 text-[11px] leading-relaxed text-slate-400">
          <div className="mb-1 flex items-center gap-1.5 font-semibold text-slate-200">
            <Eye className="h-3.5 w-3.5 text-emerald-400" />
            Modo Solo Lectura
          </div>
          Acceso exclusivo a cifras consolidadas de venta, comisiones, utilidades y ticket promedio de las Superbancas asignadas.
        </div>
      </nav>

      <div className="border-t border-white/10 p-3">
        <button
          type="button"
          onClick={onLogout}
          className="flex w-full items-center gap-2.5 rounded-lg px-3.5 py-2.5 text-xs font-semibold text-slate-400 transition-colors hover:bg-red-500/15 hover:text-red-300 whitespace-nowrap"
        >
          <LogOut className="h-4 w-4 shrink-0" />
          <span>Cerrar Sesión ({currentUser.code})</span>
        </button>
      </div>
    </div>
  );

  return (
    <div className="flex min-h-screen text-slate-100">
      <aside className="hidden w-[272px] shrink-0 lg:block">
        <div className="sticky top-0 h-screen">{sidebarContent}</div>
      </aside>

      {mobileNavOpen && (
        <div className="fixed inset-0 z-50 flex lg:hidden">
          <div className="w-[272px] bg-[#101821] shadow-2xl">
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
        <header className="sticky top-0 z-30 flex items-center justify-between gap-6 border-b border-white/10 bg-[#0d171d]/85 px-6 py-4 backdrop-blur-md">
          <div className="flex min-w-0 items-center gap-3">
            <button
              type="button"
              aria-label="Abrir navegación"
              onClick={() => setMobileNavOpen(true)}
              className="rounded-lg p-1.5 text-slate-300 hover:bg-white/10 lg:hidden"
            >
              <Menu className="h-5 w-5" />
            </button>
            <div className="flex min-w-0 items-center gap-2 text-sm">
              <span className="hidden text-slate-400 sm:inline">Superbanca Maestra</span>
              <span className="hidden text-slate-600 sm:inline">/</span>
              <h1 className="truncate font-display font-bold text-white">
                Consolidado de Reportes de Ventas
              </h1>
            </div>
          </div>

          <div className="text-xs font-medium text-slate-300 whitespace-nowrap shrink-0">
            {currentUser.username} · <span className="font-mono text-emerald-300">Solo Ventas</span>
          </div>
        </header>

        <main className="mx-auto w-full max-w-[1440px] flex-1 space-y-6 p-5 lg:p-7">
          {/* Barra de Filtros */}
          <div className="glass-surface flex flex-wrap items-end justify-between gap-4 rounded-xl border border-white/10 p-4">
            <div className="flex flex-wrap items-end gap-3">
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Desde</label>
                <input
                  type="date"
                  value={fromDate}
                  onChange={(e) => {
                    const clamped = clampRangeMax7Days(e.target.value, toDate);
                    setFromDate(clamped.from);
                    setToDate(clamped.to);
                    clearLoadedReport();
                  }}
                  className="mt-1 rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Hasta</label>
                <input
                  type="date"
                  value={toDate}
                  onChange={(e) => {
                    const clamped = clampRangeMax7Days(fromDate, e.target.value);
                    setFromDate(clamped.from);
                    setToDate(clamped.to);
                    clearLoadedReport();
                  }}
                  className="mt-1 rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">
                  Superbanca Asignada
                </label>
                <select
                  value={selectedSuperbancaId}
                  onChange={(e) => {
                    setSelectedSuperbancaId(Number(e.target.value));
                    clearLoadedReport();
                  }}
                  className="mt-1 rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
                >
                  <option value={0}>
                    {accesoTodas
                      ? 'Todas las Superbancas de la red'
                      : assignedSuperbancas.length > 0
                      ? `Todas mis asignadas (${assignedSuperbancas.length})`
                      : 'Todas las Superbancas asignadas'}
                  </option>
                  {assignedSuperbancas.map((sb) => (
                    <option key={sb.id} value={sb.id}>
                      {sb.name} ({sb.code})
                    </option>
                  ))}
                </select>
              </div>
              <div className="flex items-center gap-1.5 pb-0.5">
                {[
                  {label: 'Hoy', days: 0},
                  {label: 'Ayer', days: 1},
                  {label: '3 días', days: 2},
                  {label: '7 días', days: 6},
                ].map((preset) => (
                  <button
                    key={preset.label}
                    type="button"
                    onClick={() => setPresetRange(preset.days)}
                    className="rounded-lg border border-white/10 bg-white/[0.04] px-2.5 py-1.5 text-xs font-medium text-slate-200 transition-colors hover:bg-white/[0.1] whitespace-nowrap shrink-0"
                  >
                    {preset.label}
                  </button>
                ))}
              </div>
            </div>

            <div className="flex items-center gap-2">
              <button
                type="button"
                disabled={loading}
                onClick={() => void loadSalesReport()}
                className={`inline-flex items-center gap-1.5 rounded-lg border px-3.5 py-2 text-xs font-semibold text-white whitespace-nowrap shrink-0 disabled:opacity-60 ${
                  !hasLoaded
                    ? 'btn-emerald border-emerald-400/40'
                    : 'border-white/15 bg-white/[0.06] hover:bg-white/[0.12]'
                }`}
              >
                <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
                Actualizar
              </button>
              <button
                type="button"
                onClick={handlePrintPdf}
                disabled={
                  loading ||
                  !hasLoaded ||
                  !report ||
                  (report.by_superbanca.length === 0 && report.by_banca.length === 0)
                }
                className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-2 text-xs font-semibold text-white hover:bg-white/[0.12] disabled:cursor-not-allowed disabled:opacity-45 whitespace-nowrap shrink-0"
              >
                <Printer className="h-3.5 w-3.5" />
                Exportar PDF / Imprimir
              </button>
              <button
                type="button"
                onClick={exportCsv}
                disabled={
                  loading ||
                  !hasLoaded ||
                  !report ||
                  (report.by_superbanca.length === 0 && report.by_banca.length === 0)
                }
                className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:cursor-not-allowed disabled:opacity-45 whitespace-nowrap shrink-0"
              >
                <Download className="h-3.5 w-3.5" />
                Exportar CSV
              </button>
            </div>
          </div>

          {error && (
            <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-4 py-3 text-xs font-medium text-rose-200">
              {error}
            </div>
          )}

          {!hasLoaded || !report ? (
            <div className="glass-surface flex flex-col items-center justify-center rounded-xl border border-dashed border-white/15 px-6 py-16 text-center">
              <BarChart3 className="h-9 w-9 text-slate-500" />
              <h2 className="mt-3 font-display text-sm font-bold text-white">
                {loading
                  ? 'Consultando cifras consolidadas...'
                  : 'Seleccione el alcance y las fechas para consultar'}
              </h2>
              <p className="mt-1.5 max-w-md text-xs text-slate-400">
                {loading
                  ? 'Por favor espere mientras se cargan los consolidados de Superbancas, Bancas y Productos.'
                  : 'Elija el alcance (todas o una superbanca específica) y el rango de fechas. Los KPIs, consolidados y tablas solo se consultarán y mostrarán al pulsar Actualizar.'}
              </p>
            </div>
          ) : (
            <>
          {/* KPI Strip */}
          <div className="grid grid-cols-2 gap-4 lg:grid-cols-5">
            <div className="kpi-glow rounded-xl border border-white/10 p-4">
              <div className="text-xs text-slate-400">Ventas Brutas</div>
              <div className="mt-1 font-mono text-xl font-bold text-white tabular-nums">
                {formatMoney(report?.summary.gross_sales ?? 0)}
              </div>
            </div>
            <div className="kpi-glow rounded-xl border border-white/10 p-4">
              <div className="text-xs text-slate-400">Comisiones</div>
              <div className="mt-1 font-mono text-xl font-bold text-sky-300 tabular-nums">
                {formatMoney(report?.summary.total_commission ?? 0)}
              </div>
            </div>
            <div className="kpi-glow rounded-xl border border-white/10 p-4">
              <div className="text-xs text-slate-400">Premios Generados</div>
              <div className="mt-1 font-mono text-xl font-bold text-amber-300 tabular-nums">
                {formatMoney(report?.summary.prizes_generated ?? 0)}
              </div>
            </div>
            <div className="kpi-glow rounded-xl border border-white/10 p-4">
              <div className="text-xs text-slate-400">Utilidades Netas</div>
              <div
                className={`mt-1 font-mono text-xl font-bold tabular-nums ${
                  (report?.summary.net_profit ?? 0) >= 0 ? 'text-emerald-300' : 'text-rose-400'
                }`}
              >
                {formatMoney(report?.summary.net_profit ?? 0)}
              </div>
            </div>
            <div className="kpi-glow rounded-xl border border-white/10 p-4">
              <div className="text-xs text-slate-400">Ticket Promedio</div>
              <div className="mt-1 font-mono text-xl font-bold text-white tabular-nums">
                {formatMoney(report?.summary.avg_ticket ?? 0)}
              </div>
              <div className="mt-0.5 font-mono text-[11px] text-slate-400 tabular-nums">
                {report?.summary.tickets_sold ?? 0} tickets válidos
              </div>
            </div>
          </div>

          {/* Consolidado por Superbanca */}
          <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
            <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
              <h2 className="font-display text-sm font-bold text-white">
                Consolidado de Ventas por Superbanca
              </h2>
              <span className="font-mono text-[11px] text-slate-400 tabular-nums">
                {report?.by_superbanca.length ?? 0} entidades
              </span>
            </div>
            <table className="w-full text-left text-xs">
              <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
                <tr>
                  <th className="px-4 py-3">Superbanca</th>
                  <th className="px-4 py-3">Datos Fiscales</th>
                  <th className="px-4 py-3 text-right">Bancas</th>
                  <th className="px-4 py-3 text-right">Tickets</th>
                  <th className="px-4 py-3 text-right">Ventas Brutas</th>
                  <th className="px-4 py-3 text-right">Comisiones</th>
                  <th className="px-4 py-3 text-right">Premios</th>
                  <th className="px-4 py-3 text-right">Utilidad Neta</th>
                  <th className="px-4 py-3 text-right">Ticket Promedio</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-white/[0.06]">
                {loading ? (
                  <tr>
                    <td colSpan={9} className="px-4 py-8 text-center text-slate-400">
                      Calculando cifras consolidadas...
                    </td>
                  </tr>
                ) : !report || report.by_superbanca.length === 0 ? (
                  <tr>
                    <td colSpan={9} className="px-4 py-8 text-center text-slate-400">
                      No hay ventas registradas para las Superbancas asignadas en este período.
                    </td>
                  </tr>
                ) : (
                  report.by_superbanca.map((sb) => (
                    <tr key={sb.superbanca_id} className="hover:bg-white/[0.03]">
                      <td className="px-4 py-3">
                        <div className="font-semibold text-white">{sb.name}</div>
                        <div className="font-mono text-[11px] text-slate-400">
                          {sb.code} · {sb.currency}
                        </div>
                      </td>
                      <td className="px-4 py-3">
                        {sb.razon_social || sb.rif || sb.telefono_contacto ? (
                          <div className="space-y-0.5 max-w-[190px]">
                            {sb.razon_social && (
                              <div className="truncate font-medium text-slate-200">{sb.razon_social}</div>
                            )}
                            <div className="font-mono text-[11px] text-slate-400">
                              {[sb.rif ? `RIF: ${sb.rif}` : null, sb.telefono_contacto]
                                .filter(Boolean)
                                .join(' · ')}
                            </div>
                          </div>
                        ) : (
                          <span className="text-slate-500">—</span>
                        )}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-slate-300 tabular-nums">
                        {sb.bancas_count}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-slate-300 tabular-nums">
                        {sb.tickets_sold}
                      </td>
                      <td className="px-4 py-3 text-right font-mono font-bold text-white tabular-nums">
                        {formatMoney(sb.gross_sales, sb.currency)}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-sky-300 tabular-nums">
                        {formatMoney(sb.commission_amount, sb.currency)}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-amber-300 tabular-nums">
                        {formatMoney(sb.prizes_generated, sb.currency)}
                      </td>
                      <td
                        className={`px-4 py-3 text-right font-mono font-bold tabular-nums ${
                          sb.net_profit >= 0 ? 'text-emerald-300' : 'text-rose-400'
                        }`}
                      >
                        {formatMoney(sb.net_profit, sb.currency)}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-slate-200 tabular-nums">
                        {formatMoney(sb.avg_ticket, sb.currency)}
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>

          {/* Consolidado por Banca */}
          <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
            <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
              <h2 className="font-display text-sm font-bold text-white">
                Consolidado de Ventas por Banca
              </h2>
              <span className="font-mono text-[11px] text-slate-400 tabular-nums">
                {report?.by_banca.length ?? 0} bancas
              </span>
            </div>
            <table className="w-full text-left text-xs">
              <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
                <tr>
                  <th className="px-4 py-3">Banca</th>
                  <th className="px-4 py-3">Datos Fiscales</th>
                  <th className="px-4 py-3">Superbanca</th>
                  <th className="px-4 py-3 text-right">Tickets</th>
                  <th className="px-4 py-3 text-right">Ventas Brutas</th>
                  <th className="px-4 py-3 text-right">Comisiones</th>
                  <th className="px-4 py-3 text-right">Premios</th>
                  <th className="px-4 py-3 text-right">Utilidad Neta</th>
                  <th className="px-4 py-3 text-right">Ticket Promedio</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-white/[0.06]">
                {!report || report.by_banca.length === 0 ? (
                  <tr>
                    <td colSpan={9} className="px-4 py-8 text-center text-slate-400">
                      Sin movimientos de Bancas en el rango seleccionado.
                    </td>
                  </tr>
                ) : (
                  report.by_banca.map((bn) => (
                    <tr key={bn.banca_id} className="hover:bg-white/[0.03]">
                      <td className="px-4 py-3">
                        <span className="font-semibold text-white">{bn.name}</span>{' '}
                        <span className="font-mono text-[11px] text-slate-400">({bn.code})</span>
                      </td>
                      <td className="px-4 py-3">
                        {bn.razon_social || bn.rif || bn.telefono_contacto ? (
                          <div className="space-y-0.5 max-w-[190px]">
                            {bn.razon_social && (
                              <div className="truncate font-medium text-slate-200">{bn.razon_social}</div>
                            )}
                            <div className="font-mono text-[11px] text-slate-400">
                              {[bn.rif ? `RIF: ${bn.rif}` : null, bn.telefono_contacto]
                                .filter(Boolean)
                                .join(' · ')}
                            </div>
                          </div>
                        ) : (
                          <span className="text-slate-500">—</span>
                        )}
                      </td>
                      <td className="px-4 py-3 text-slate-300">{bn.superbanca_name}</td>
                      <td className="px-4 py-3 text-right font-mono text-slate-300 tabular-nums">
                        {bn.tickets_sold}
                      </td>
                      <td className="px-4 py-3 text-right font-mono font-bold text-white tabular-nums">
                        {formatMoney(bn.gross_sales)}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-sky-300 tabular-nums">
                        {formatMoney(bn.commission_amount)}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-amber-300 tabular-nums">
                        {formatMoney(bn.prizes_generated)}
                      </td>
                      <td
                        className={`px-4 py-3 text-right font-mono font-bold tabular-nums ${
                          bn.net_profit >= 0 ? 'text-emerald-300' : 'text-rose-400'
                        }`}
                      >
                        {formatMoney(bn.net_profit)}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-slate-200 tabular-nums">
                        {formatMoney(bn.avg_ticket)}
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>

          {/* Desglose por Producto */}
          <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
            <div className="border-b border-white/10 bg-white/[0.03] px-4 py-3">
              <h2 className="font-display text-sm font-bold text-white">
                Ventas por Producto / Lotería
              </h2>
            </div>
            <table className="w-full text-left text-xs">
              <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
                <tr>
                  <th className="px-4 py-3">Producto</th>
                  <th className="px-4 py-3 text-right">Jugadas</th>
                  <th className="px-4 py-3 text-right">Ventas Brutas</th>
                  <th className="px-4 py-3 text-right">Premios</th>
                  <th className="px-4 py-3 text-right">Balance</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-white/[0.06]">
                {!report || report.by_product.length === 0 ? (
                  <tr>
                    <td colSpan={5} className="px-4 py-8 text-center text-slate-400">
                      Sin datos de productos.
                    </td>
                  </tr>
                ) : (
                  report.by_product.map((pr) => (
                    <tr key={pr.product_id} className="hover:bg-white/[0.03]">
                      <td className="px-4 py-3">
                        <span className="font-semibold text-white">{pr.name}</span>{' '}
                        <span className="font-mono text-[11px] text-slate-400">({pr.code})</span>
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-slate-300 tabular-nums">
                        {pr.plays_count}
                      </td>
                      <td className="px-4 py-3 text-right font-mono font-bold text-white tabular-nums">
                        {formatMoney(pr.gross_sales)}
                      </td>
                      <td className="px-4 py-3 text-right font-mono text-amber-300 tabular-nums">
                        {formatMoney(pr.prizes_generated)}
                      </td>
                      <td
                        className={`px-4 py-3 text-right font-mono font-bold tabular-nums ${
                          pr.net_profit >= 0 ? 'text-emerald-300' : 'text-rose-400'
                        }`}
                      >
                        {formatMoney(pr.net_profit)}
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>

          {report && (
            <div id="report-print-area" className="hidden">
              <div className="mb-4 border-b-2 border-slate-800 pb-3">
                <h1 className="text-lg font-bold text-slate-900">
                  MHplay Auditoría · Consolidado de Ventas y Datos Fiscales
                </h1>
                <p className="text-xs text-slate-600">
                  Período: {fromDate} al {toDate}
                </p>
              </div>
              <table className="w-full border-collapse text-left text-[10px]">
                <thead>
                  <tr className="border-b border-slate-400 bg-slate-100">
                    <th className="p-1.5">Tipo / Entidad</th>
                    <th className="p-1.5">Razón Social / RIF / Dirección Fiscal</th>
                    <th className="p-1.5 text-right">Tickets</th>
                    <th className="p-1.5 text-right">Ventas Brutas</th>
                    <th className="p-1.5 text-right">Comisiones</th>
                    <th className="p-1.5 text-right">Premios</th>
                    <th className="p-1.5 text-right">Utilidad Neta</th>
                  </tr>
                </thead>
                <tbody>
                  {report.by_superbanca.map((sb) => (
                    <tr key={`sb-${sb.superbanca_id}`} className="border-b border-slate-200 font-semibold">
                      <td className="p-1.5">Superbanca · {sb.name} ({sb.code})</td>
                      <td className="p-1.5 font-normal">
                        {[sb.razon_social, sb.rif ? `RIF: ${sb.rif}` : null, sb.telefono_contacto, sb.direccion_fiscal]
                          .filter(Boolean)
                          .join(' · ') || '—'}
                      </td>
                      <td className="p-1.5 text-right font-mono">{sb.tickets_sold}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(sb.gross_sales, sb.currency)}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(sb.commission_amount, sb.currency)}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(sb.prizes_generated, sb.currency)}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(sb.net_profit, sb.currency)}</td>
                    </tr>
                  ))}
                  {report.by_banca.map((bn) => (
                    <tr key={`bn-${bn.banca_id}`} className="border-b border-slate-200">
                      <td className="p-1.5">Banca · {bn.name} ({bn.code})</td>
                      <td className="p-1.5">
                        {[bn.razon_social, bn.rif ? `RIF: ${bn.rif}` : null, bn.telefono_contacto, bn.direccion_fiscal]
                          .filter(Boolean)
                          .join(' · ') || '—'}
                      </td>
                      <td className="p-1.5 text-right font-mono">{bn.tickets_sold}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(bn.gross_sales)}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(bn.commission_amount)}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(bn.prizes_generated)}</td>
                      <td className="p-1.5 text-right font-mono">{formatMoney(bn.net_profit)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
            </>
          )}
        </main>
      </div>
    </div>
  );
};
