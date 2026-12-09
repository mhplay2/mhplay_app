import React, {useEffect, useMemo, useState} from 'react';
import {Award, CheckCircle2, Trophy} from 'lucide-react';
import {api} from '../lib/api';
import {getCaracasTodayISO} from '../shared/resultsParser';
import {
  formatDrawTime12h,
  formatMoney,
  isTerminalProduct,
  isTripleProduct,
  isTripletaProduct,
  normalizeTerminalNumber,
  normalizeTripleNumber,
  type DrawResult,
  type LotteryProduct,
  type Role,
} from '../shared/animalitos';

interface PremiacionPanelProps {
  products: LotteryProduct[];
  userRole: Role;
  canPublishOverride?: boolean;
  onDrawPublished: () => Promise<void>;
}

export const PremiacionPanel: React.FC<PremiacionPanelProps> = ({
  products,
  userRole,
  canPublishOverride = true,
  onDrawPublished,
}) => {
  const canPublish = (userRole === 'superbanca' || userRole === 'banca') && canPublishOverride;
  const [draws, setDraws] = useState<DrawResult[]>([]);
  const [loading, setLoading] = useState(true);
  const [filterDate, setFilterDate] = useState(getCaracasTodayISO());

  const [selectedProductId, setSelectedProductId] = useState<number>(products[0]?.id ?? 1);
  const [drawDate, setDrawDate] = useState(getCaracasTodayISO());
  const [drawTime, setDrawTime] = useState<string>(products[0]?.draw_times[0] ?? '09:00');
  const [winningNumber, setWinningNumber] = useState<string>('0');
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [lastPublished, setLastPublished] = useState<DrawResult | null>(null);

  const selectedProduct = useMemo(
    () => products.find((p) => p.id === selectedProductId) ?? products[0],
    [products, selectedProductId]
  );

  const loadDraws = async (dateStr = filterDate) => {
    setLoading(true);
    try {
      const res = await api.getDraws({date: dateStr || undefined});
      setDraws(res.draws);
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    loadDraws(filterDate);
  }, [filterDate]);

  const isDerivedCascadeProduct = Boolean(selectedProduct?.producto_referencia_id);
  const publishableProducts = useMemo(
    () => products.filter((p) => !isTripletaProduct(p) || !p.producto_referencia_id),
    [products]
  );

  useEffect(() => {
    if (!selectedProduct) return;
    if (!selectedProduct.draw_times.includes(drawTime)) {
      setDrawTime(selectedProduct.draw_times[0] ?? '09:00');
    }
    if (isTripleProduct(selectedProduct)) {
      if (!/^\d{1,3}$/.test(winningNumber.trim())) {
        setWinningNumber('000');
      }
    } else if (isTerminalProduct(selectedProduct)) {
      if (!/^\d{1,2}$/.test(winningNumber.trim())) {
        setWinningNumber('00');
      }
    } else if (!selectedProduct.animals.some((a) => a.number === winningNumber)) {
      setWinningNumber(selectedProduct.animals[0]?.number ?? '0');
    }
  }, [selectedProduct, drawTime, winningNumber]);

  const handlePublish = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedProduct || isDerivedCascadeProduct) return;
    setError(null);
    const finalWinningNumber = isTripleProduct(selectedProduct)
      ? normalizeTripleNumber(winningNumber)
      : isTerminalProduct(selectedProduct)
      ? normalizeTerminalNumber(winningNumber)
      : winningNumber;
    if (isTripleProduct(selectedProduct) && !/^\d{3}$/.test(finalWinningNumber)) {
      setError('Ingresa un triple ganador válido de 3 dígitos (000 a 999).');
      return;
    }
    if (isTerminalProduct(selectedProduct) && !/^\d{2}$/.test(finalWinningNumber)) {
      setError('Ingresa un terminal ganador válido de 2 dígitos (00 a 99).');
      return;
    }
    setSubmitting(true);
    try {
      const res = await api.publishDraw({
        product_id: selectedProduct.id,
        draw_date: drawDate,
        draw_time: drawTime,
        winning_number: finalWinningNumber,
      });
      setLastPublished(res.draw);
      await loadDraws(filterDate);
      await onDrawPublished();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error al publicar resultado.');
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div className="space-y-6">
      <div>
        <h2 className="font-display text-2xl font-bold text-white">
          Estructura de Premiación y Resultados Oficiales
        </h2>
        <p className="mt-1 text-xs text-slate-300">
          Al cargar un resultado oficial, el sistema liquida atómicamente todos los tickets vendidos
          de ese sorteo, marca los ganadores y calcula el premio según el multiplicador de cada
          lotería.
        </p>
      </div>

      {canPublish && selectedProduct && (
        <form
          onSubmit={handlePublish}
          className="glass-surface space-y-5 rounded-xl border border-white/10 p-6"
        >
          <div className="flex flex-wrap items-center justify-between gap-2 border-b border-white/10 pb-3">
            <div className="flex items-center gap-2 text-sm font-bold text-white">
              <Trophy className="h-4 w-4 text-emerald-400" />
              Cargar Resultado y Premiar Sorteo
            </div>
            <span className="font-mono text-xs text-emerald-300">
              Multiplicador: {selectedProduct.payout_multiplier}x
            </span>
          </div>

          <div className="grid grid-cols-1 gap-4 md:grid-cols-4">
            <div>
              <label className="block text-xs font-semibold text-slate-300">
                Lotería / Producto
              </label>
              <select
                value={selectedProduct.id}
                onChange={(e) => setSelectedProductId(Number(e.target.value))}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              >
                {publishableProducts.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name} ({p.payout_multiplier}x)
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">
                Fecha del Sorteo
              </label>
              <input
                type="date"
                value={drawDate}
                onChange={(e) => setDrawDate(e.target.value)}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">Horario</label>
              <select
                value={drawTime}
                onChange={(e) => setDrawTime(e.target.value)}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              >
                {selectedProduct.draw_times.map((t) => (
                  <option key={t} value={t}>
                    {formatDrawTime12h(t)}
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">
                {isTripleProduct(selectedProduct)
                  ? 'Triple Ganador (000–999)'
                  : isTerminalProduct(selectedProduct)
                  ? 'Terminal Ganador (00–99)'
                  : 'Animalito Ganador'}
              </label>
              {isTripleProduct(selectedProduct) ? (
                <input
                  type="text"
                  inputMode="numeric"
                  maxLength={3}
                  required
                  value={winningNumber}
                  onChange={(e) =>
                    setWinningNumber(e.target.value.replace(/\D/g, '').slice(0, 3))
                  }
                  placeholder="Ej. 123"
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm font-bold tracking-widest text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                />
              ) : isTerminalProduct(selectedProduct) ? (
                <input
                  type="text"
                  inputMode="numeric"
                  maxLength={2}
                  required
                  value={winningNumber}
                  onChange={(e) =>
                    setWinningNumber(e.target.value.replace(/\D/g, '').slice(0, 2))
                  }
                  placeholder="Ej. 45"
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm font-bold tracking-widest text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                />
              ) : (
                <select
                  value={winningNumber}
                  onChange={(e) => setWinningNumber(e.target.value)}
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                >
                  {selectedProduct.animals.map((a) => (
                    <option key={a.number} value={a.number}>
                      #{a.number} — {a.name}
                      {typeof a.multiplier === 'number' && a.multiplier > 0
                        ? ` (${a.multiplier}x)`
                        : ''}
                    </option>
                  ))}
                </select>
              )}
            </div>
          </div>

          <div className="rounded-lg border border-sky-400/25 bg-sky-500/10 px-3.5 py-2 text-[11px] text-sky-200">
            Al publicar un resultado oficial de lotería base (ej. Lotto Activo, La Granjita,
            Guácharo Activo), el motor evalúa automáticamente tanto jugadas directas como
            <strong> Tripletas y Terminales</strong> vinculados en cascada.
          </div>

          {error && (
            <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-3.5 py-2 text-xs font-medium text-rose-200">
              {error}
            </div>
          )}

          {lastPublished && (
            <div className="flex flex-wrap items-center justify-between gap-3 rounded-lg border border-emerald-400/35 bg-emerald-500/15 px-4 py-3 text-xs text-emerald-100">
              <div className="flex items-center gap-2 font-semibold">
                <CheckCircle2 className="h-4 w-4 text-emerald-400" />
                Premiación ejecutada: {lastPublished.product_name} (
                {formatDrawTime12h(lastPublished.draw_time)}) → #{lastPublished.winning_number}{' '}
                {lastPublished.winning_animal}
              </div>
              <div className="font-mono font-bold text-emerald-300 tabular-nums">
                {lastPublished.winning_tickets_count} tickets ganadores ·{' '}
                {formatMoney(lastPublished.total_payout)}
              </div>
            </div>
          )}

          <div className="flex justify-end">
            <button
              type="submit"
              disabled={submitting || isDerivedCascadeProduct}
              className="btn-emerald inline-flex items-center gap-2 rounded-lg border border-emerald-400/30 px-5 py-2.5 text-xs font-semibold text-white transition-all disabled:opacity-60 whitespace-nowrap shrink-0"
            >
              <Award className="h-4 w-4" />
              {submitting ? 'Calculando premios...' : 'Publicar Resultado y Premiar'}
            </button>
          </div>
        </form>
      )}

      {/* Published Draws History */}
      <div className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h3 className="font-display text-base font-bold text-white">
            Historial de Sorteos Premiados
          </h3>
          <div className="flex items-center gap-2">
            <label className="text-xs font-medium text-slate-300">Fecha:</label>
            <input
              type="date"
              value={filterDate}
              onChange={(e) => setFilterDate(e.target.value)}
              className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
            />
            {filterDate && (
              <button
                type="button"
                onClick={() => setFilterDate('')}
                className="rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1.5 text-xs font-medium text-slate-200 hover:bg-white/[0.12]"
              >
                Ver Todos
              </button>
            )}
          </div>
        </div>

        <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
          <table className="w-full text-left text-sm">
            <thead className="border-b border-white/10 bg-white/[0.04] text-xs font-semibold text-slate-300">
              <tr>
                <th className="px-4 py-3.5">Fecha / Hora</th>
                <th className="px-4 py-3.5">Producto</th>
                <th className="px-4 py-3.5">Número / Jugada Ganadora</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-white/[0.08]">
              {loading ? (
                <tr>
                  <td colSpan={3} className="px-4 py-8 text-center text-xs text-slate-400">
                    Cargando sorteos...
                  </td>
                </tr>
              ) : draws.length === 0 ? (
                <tr>
                  <td colSpan={3} className="px-4 py-10 text-center text-sm text-slate-400">
                    No hay resultados cargados para la fecha seleccionada.
                  </td>
                </tr>
              ) : (
                draws.map((d) => (
                  <tr key={d.id} className="transition-colors hover:bg-white/[0.03]">
                    <td className="px-4 py-3.5 font-mono text-xs text-slate-300 tabular-nums">
                      {d.draw_date} · {formatDrawTime12h(d.draw_time)}
                    </td>
                    <td className="px-4 py-3.5 font-semibold text-white">
                      {d.product_name}{' '}
                      <span className="font-mono text-xs font-normal text-slate-400">
                        ({d.product_code})
                      </span>
                    </td>
                    <td className="px-4 py-3.5 font-mono text-sm font-bold text-emerald-300 tabular-nums">
                      #{d.winning_number} {d.winning_animal}
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};
