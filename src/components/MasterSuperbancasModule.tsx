import React, {useCallback, useEffect, useState} from 'react';
import {Award, Building2, Edit3, Lock, PackageCheck, Plus, RefreshCw, X} from 'lucide-react';
import {api} from '../lib/api';
import {
  formatMoney,
  type MasterSuperbanca,
  type MasterSuperbancaProductSummary,
} from '../shared/animalitos';
import {
  EMPTY_FISCAL_FORM,
  FiscalDataAccordion,
  type FiscalFormValues,
} from './FiscalDataAccordion';
import {
  GameTypeConfigSection,
  getDefaultGameTypeConfigForRole,
  validateGameTypeConfig,
  type GameTypeConfigValues,
} from './GameTypeConfigSection';
import {MasterSuperbancaProductosModule} from './MasterSuperbancaProductosModule';

interface MasterSuperbancasModuleProps {
  onRefreshWorkspace: () => Promise<void>;
}

export const MasterSuperbancasModule: React.FC<MasterSuperbancasModuleProps> = ({
  onRefreshWorkspace,
}) => {
  const [superbancas, setSuperbancas] = useState<MasterSuperbanca[]>([]);
  const [productSummaries, setProductSummaries] = useState<
    Record<number, MasterSuperbancaProductSummary>
  >({});
  const [productsModalSbId, setProductsModalSbId] = useState<number | null>(null);
  const [loading, setLoading] = useState(false);

  // Create form
  const [name, setName] = useState('');
  const [code, setCode] = useState('');
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [creditLimit, setCreditLimit] = useState('50000');
  const [currency, setCurrency] = useState('Bs.');
  const [active, setActive] = useState(true);
  const [createGameConfig, setCreateGameConfig] = useState<GameTypeConfigValues>(() =>
    getDefaultGameTypeConfigForRole('superbanca')
  );
  const [createFiscal, setCreateFiscal] = useState<FiscalFormValues>(EMPTY_FISCAL_FORM);
  const [creating, setCreating] = useState(false);

  // Edit modal/inline panel
  const [editingSb, setEditingSb] = useState<MasterSuperbanca | null>(null);
  const [editName, setEditName] = useState('');
  const [editCreditLimit, setEditCreditLimit] = useState('');
  const [editCurrency, setEditCurrency] = useState('Bs.');
  const [editPassword, setEditPassword] = useState('');
  const [editGameConfig, setEditGameConfig] = useState<GameTypeConfigValues>(() =>
    getDefaultGameTypeConfigForRole('superbanca')
  );
  const [editFiscal, setEditFiscal] = useState<FiscalFormValues>(EMPTY_FISCAL_FORM);
  const [editPremiacionBloqueada, setEditPremiacionBloqueada] = useState(false);
  const [editSaving, setEditSaving] = useState(false);
  const [togglingPremiacionId, setTogglingPremiacionId] = useState<number | null>(null);

  const [msg, setMsg] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  const loadProductSummaries = useCallback(async () => {
    try {
      const prodRes = await api.masterGetSuperbancaProducts();
      const map: Record<number, MasterSuperbancaProductSummary> = {};
      for (const s of prodRes.summaries || []) {
        map[s.superbanca_id] = s;
      }
      setProductSummaries(map);
    } catch {
      // Si la migración 020 aún no se ejecuta en Supabase, no bloquea el módulo
    }
  }, []);

  const loadSuperbancas = useCallback(async () => {
    setLoading(true);
    try {
      const res = await api.masterGetSuperbancas();
      setSuperbancas(res.superbancas || []);
      await loadProductSummaries();
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error cargando lista de Superbancas.',
      });
    } finally {
      setLoading(false);
    }
  }, [loadProductSummaries]);

  useEffect(() => {
    loadSuperbancas();
  }, [loadSuperbancas]);

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    setMsg(null);
    const parsedLimit = Number(creditLimit);
    if (Number.isNaN(parsedLimit) || parsedLimit <= 0) {
      setMsg({type: 'err', text: 'El límite global de crédito/cupo debe ser mayor a 0.'});
      return;
    }
    const gameConfigErr = validateGameTypeConfig(createGameConfig);
    if (gameConfigErr) {
      setMsg({type: 'err', text: gameConfigErr});
      return;
    }

    setCreating(true);
    try {
      const res = await api.masterCreateSuperbanca({
        name: name.trim(),
        code: code.trim().toUpperCase(),
        username: username.trim().toLowerCase(),
        password,
        credit_limit: parsedLimit,
        currency,
        active,
        comision_animalitos: Number(createGameConfig.comision_animalitos),
        cupo_animalitos: Number(createGameConfig.cupo_animalitos),
        comision_triples: Number(createGameConfig.comision_triples),
        cupo_triples: Number(createGameConfig.cupo_triples),
        razon_social: createFiscal.razon_social.trim() || null,
        rif: createFiscal.rif.trim() || null,
        direccion_fiscal: createFiscal.direccion_fiscal.trim() || null,
        telefono_contacto: createFiscal.telefono_contacto.trim() || null,
      });
      setMsg({
        type: 'ok',
        text: `Superbanca "${res.superbanca.name}" (${res.superbanca.code}) creada. Ya puede iniciar sesión con "${res.superbanca.username}" para gestionar sus Bancas, Listeros y Agencias.`,
      });
      setName('');
      setCode('');
      setUsername('');
      setPassword('');
      setCreditLimit('50000');
      setCurrency('Bs.');
      setActive(true);
      setCreateGameConfig(getDefaultGameTypeConfigForRole('superbanca'));
      setCreateFiscal(EMPTY_FISCAL_FORM);
      await Promise.all([loadSuperbancas(), onRefreshWorkspace()]);
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo crear la Superbanca.',
      });
    } finally {
      setCreating(false);
    }
  };

  const startEdit = (sb: MasterSuperbanca) => {
    setEditingSb(sb);
    setEditName(sb.name);
    setEditCreditLimit(String(sb.credit_limit));
    setEditCurrency(sb.currency || 'Bs.');
    setEditPassword('');
    setEditGameConfig({
      comision_animalitos: String(sb.comision_animalitos ?? 18),
      cupo_animalitos: String(sb.cupo_animalitos ?? 500000),
      comision_triples: String(sb.comision_triples ?? 18),
      cupo_triples: String(sb.cupo_triples ?? 500000),
    });
    setEditFiscal({
      razon_social: sb.razon_social ?? '',
      rif: sb.rif ?? '',
      direccion_fiscal: sb.direccion_fiscal ?? '',
      telefono_contacto: sb.telefono_contacto ?? '',
    });
    setEditPremiacionBloqueada(Boolean(sb.premiacion_bloqueada));
    setMsg(null);
  };

  const handleSaveEdit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingSb) return;
    const parsedLimit = Number(editCreditLimit);
    if (Number.isNaN(parsedLimit) || parsedLimit <= 0) {
      setMsg({type: 'err', text: 'El límite global debe ser mayor a 0.'});
      return;
    }
    const gameConfigErr = validateGameTypeConfig(editGameConfig);
    if (gameConfigErr) {
      setMsg({type: 'err', text: gameConfigErr});
      return;
    }
    setEditSaving(true);
    setMsg(null);
    try {
      await api.masterUpdateSuperbanca(editingSb.usuario_id, {
        name: editName.trim(),
        credit_limit: parsedLimit,
        currency: editCurrency,
        password: editPassword.trim() ? editPassword : undefined,
        comision_animalitos: Number(editGameConfig.comision_animalitos),
        cupo_animalitos: Number(editGameConfig.cupo_animalitos),
        comision_triples: Number(editGameConfig.comision_triples),
        cupo_triples: Number(editGameConfig.cupo_triples),
        razon_social: editFiscal.razon_social.trim(),
        rif: editFiscal.rif.trim(),
        direccion_fiscal: editFiscal.direccion_fiscal.trim(),
        telefono_contacto: editFiscal.telefono_contacto.trim(),
      });
      if (Boolean(editingSb.premiacion_bloqueada) !== editPremiacionBloqueada) {
        await api.masterSetSuperbancaPremiacionBloqueada(
          editingSb.usuario_id,
          editPremiacionBloqueada
        );
      }
      setMsg({
        type: 'ok',
        text: `Superbanca "${editName.trim()}" actualizada correctamente.`,
      });
      setEditingSb(null);
      await Promise.all([loadSuperbancas(), onRefreshWorkspace()]);
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo actualizar la Superbanca.',
      });
    } finally {
      setEditSaving(false);
    }
  };

  const handleToggleActive = async (sb: MasterSuperbanca) => {
    setMsg(null);
    try {
      await api.masterUpdateSuperbanca(sb.usuario_id, {active: !sb.active});
      await Promise.all([loadSuperbancas(), onRefreshWorkspace()]);
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error cambiando el estado de la Superbanca.',
      });
    }
  };

  const handleTogglePremiacion = async (sb: MasterSuperbanca) => {
    const nextBlocked = !Boolean(sb.premiacion_bloqueada);
    setMsg(null);
    setTogglingPremiacionId(sb.usuario_id);
    try {
      await api.masterSetSuperbancaPremiacionBloqueada(sb.usuario_id, nextBlocked);
      setMsg({
        type: 'ok',
        text: nextBlocked
          ? `Premiación bloqueada para "${sb.name}". Sus usuarios de Banca ya no verán Premiación ni podrán acceder a /#/premiacion ni a su API.`
          : `Premiación habilitada nuevamente para "${sb.name}".`,
      });
      if (editingSb?.usuario_id === sb.usuario_id) {
        setEditPremiacionBloqueada(nextBlocked);
      }
      await Promise.all([loadSuperbancas(), onRefreshWorkspace()]);
    } catch (err) {
      setMsg({
        type: 'err',
        text:
          err instanceof Error
            ? err.message
            : 'Error cambiando el bloqueo de Premiación de la Superbanca.',
      });
    } finally {
      setTogglingPremiacionId(null);
    }
  };

  return (
    <div className="space-y-6">
      {/* Formulario de Creación */}
      <form
        onSubmit={handleCreate}
        className="glass-surface space-y-4 rounded-xl border border-white/10 p-5"
      >
        <div>
          <h2 className="flex items-center gap-2 font-display text-base font-bold text-white">
            <Building2 className="h-4 w-4 text-emerald-400" />
            Crear Nueva Superbanca (Nivel Superior de Red)
          </h2>
          <p className="mt-0.5 text-xs text-slate-400">
            Registra una nueva Superbanca independiente con su propio usuario administrador y límite global. Quedará lista para crear sus propias Bancas, Listeros y Taquillas.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <div>
            <label className="block text-xs font-semibold text-slate-300">
              Nombre de la Superbanca
            </label>
            <input
              type="text"
              required
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="Ej. Superbanca Central"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">
              Código Único de Identificación
            </label>
            <input
              type="text"
              required
              value={code}
              onChange={(e) => setCode(e.target.value.toUpperCase())}
              placeholder="Ej. SB-02"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">
              Usuario Administrador Inicial
            </label>
            <input
              type="text"
              required
              value={username}
              onChange={(e) => setUsername(e.target.value.toLowerCase())}
              placeholder="Ej. sb_central"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Contraseña Inicial</label>
            <input
              type="password"
              required
              minLength={6}
              autoComplete="new-password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              placeholder="Mínimo 6 caracteres"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
          <div>
            <label className="block text-xs font-semibold text-slate-300">
              Límite Global de Crédito / Cupo
            </label>
            <input
              type="number"
              min={1}
              step="1"
              required
              value={creditLimit}
              onChange={(e) => setCreditLimit(e.target.value)}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Moneda por Defecto</label>
            <select
              value={currency}
              onChange={(e) => setCurrency(e.target.value)}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
            >
              <option value="Bs.">Bs. (Bolívares)</option>
              <option value="USD">USD (Dólares)</option>
              <option value="COP">COP (Pesos)</option>
              <option value="EUR">EUR (Euros)</option>
            </select>
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Estado Inicial</label>
            <select
              value={active ? 'active' : 'inactive'}
              onChange={(e) => setActive(e.target.value === 'active')}
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
            >
              <option value="active">Activo</option>
              <option value="inactive">Inactivo</option>
            </select>
          </div>
        </div>

        <GameTypeConfigSection value={createGameConfig} onChange={setCreateGameConfig} compact />

        <FiscalDataAccordion value={createFiscal} onChange={setCreateFiscal} />

        {msg && (
          <div
            className={`rounded-lg border px-3.5 py-2.5 text-xs font-medium ${
              msg.type === 'ok'
                ? 'border-emerald-400/35 bg-emerald-500/15 text-emerald-200'
                : 'border-rose-500/35 bg-rose-500/15 text-rose-200'
            }`}
          >
            {msg.text}
          </div>
        )}

        <div className="flex justify-end">
          <button
            type="submit"
            disabled={creating}
            className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-50 whitespace-nowrap shrink-0"
          >
            <Plus className="h-3.5 w-3.5" />
            {creating ? 'Creando Superbanca...' : 'Registrar Superbanca'}
          </button>
        </div>
      </form>

      {/* Panel de Edición Rápida */}
      {editingSb && (
        <form
          onSubmit={handleSaveEdit}
          className="glass-surface space-y-4 rounded-xl border border-amber-400/35 p-5"
        >
          <div className="flex items-center justify-between gap-3">
            <h3 className="font-display text-sm font-bold text-amber-200">
              Editando Superbanca: {editingSb.name} ({editingSb.code})
            </h3>
            <button
              type="button"
              onClick={() => setEditingSb(null)}
              className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs text-slate-200 hover:bg-white/[0.12] whitespace-nowrap shrink-0"
            >
              <X className="h-3.5 w-3.5" />
              Cerrar
            </button>
          </div>

          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <div>
              <label className="block text-xs font-semibold text-slate-300">Nombre</label>
              <input
                type="text"
                required
                value={editName}
                onChange={(e) => setEditName(e.target.value)}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">
                Nuevo Límite Global
              </label>
              <input
                type="number"
                min={1}
                step="1"
                required
                value={editCreditLimit}
                onChange={(e) => setEditCreditLimit(e.target.value)}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
              />
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">Moneda</label>
              <select
                value={editCurrency}
                onChange={(e) => setEditCurrency(e.target.value)}
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="Bs.">Bs. (Bolívares)</option>
                <option value="USD">USD (Dólares)</option>
                <option value="COP">COP (Pesos)</option>
                <option value="EUR">EUR (Euros)</option>
              </select>
            </div>

            <div>
              <label className="block text-xs font-semibold text-slate-300">
                Restablecer Contraseña (opcional)
              </label>
              <input
                type="password"
                autoComplete="new-password"
                value={editPassword}
                onChange={(e) => setEditPassword(e.target.value)}
                placeholder="Dejar vacío para no cambiar"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
              />
            </div>
          </div>

          <div className="rounded-lg border border-white/10 bg-[#0b131b]/70 p-3.5">
            <label className="flex cursor-pointer items-start gap-2.5">
              <input
                type="checkbox"
                checked={editPremiacionBloqueada}
                onChange={(e) => setEditPremiacionBloqueada(e.target.checked)}
                className="mt-0.5 h-4 w-4 rounded border-white/20 bg-[#0b131b] text-rose-500 focus:ring-rose-400"
              />
              <div>
                <div className="text-xs font-semibold text-white">
                  Bloquear módulo de Premiación para esta Superbanca
                </div>
                <p className="mt-0.5 text-[11px] text-slate-400">
                  Oculta Premiación del menú lateral y bloquea /#/premiacion y su API para todos los usuarios de Banca de esta Superbanca. Reportes, Resultados y Red Jerárquica siguen funcionando normalmente.
                </p>
              </div>
            </label>
          </div>

          <GameTypeConfigSection value={editGameConfig} onChange={setEditGameConfig} compact />

          <FiscalDataAccordion value={editFiscal} onChange={setEditFiscal} />

          <div className="flex justify-end">
            <button
              type="submit"
              disabled={editSaving}
              className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-50 whitespace-nowrap shrink-0"
            >
              {editSaving ? 'Guardando...' : 'Guardar Cambios'}
            </button>
          </div>
        </form>
      )}

      {/* Tabla General de Control de Superbancas */}
      <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
        <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
          <div className="text-xs font-bold text-white">
            Control Global de Superbancas ({superbancas.length})
          </div>
          <button
            type="button"
            onClick={loadSuperbancas}
            className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
          >
            <RefreshCw className={`h-3 w-3 ${loading ? 'animate-spin' : ''}`} />
            Actualizar
          </button>
        </div>

        <table className="w-full text-left text-xs">
          <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
            <tr>
              <th className="px-4 py-3">Superbanca / Código</th>
              <th className="px-4 py-3">Datos Fiscales</th>
              <th className="px-4 py-3">Usuario Admin</th>
              <th className="px-4 py-3 text-right">Límite Global</th>
              <th className="px-4 py-3 text-right">Comisión / Cupos Base</th>
              <th className="px-4 py-3 text-right">Estructura Subordinada</th>
              <th className="px-4 py-3">Premiación</th>
              <th className="px-4 py-3">Estado</th>
              <th className="px-4 py-3 text-right">Acciones</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-white/[0.06]">
            {superbancas.length === 0 ? (
              <tr>
                <td colSpan={9} className="px-4 py-8 text-center text-slate-400">
                  No hay Superbancas registradas.
                </td>
              </tr>
            ) : (
              superbancas.map((sb) => (
                <tr key={sb.usuario_id} className="hover:bg-white/[0.03]">
                  <td className="px-4 py-3">
                    <div className="font-semibold text-white">{sb.name}</div>
                    <div className="font-mono text-[11px] text-emerald-300">
                      {sb.code} · {sb.currency}
                    </div>
                  </td>
                  <td className="px-4 py-3">
                    {sb.razon_social || sb.rif || sb.telefono_contacto || sb.direccion_fiscal ? (
                      <div className="space-y-0.5 max-w-[200px]">
                        {sb.razon_social && (
                          <div className="truncate font-medium text-slate-200" title={sb.razon_social}>
                            {sb.razon_social}
                          </div>
                        )}
                        <div className="flex flex-wrap gap-x-2 font-mono text-[11px] text-slate-400">
                          {sb.rif && <span>RIF: {sb.rif}</span>}
                          {sb.telefono_contacto && <span>{sb.telefono_contacto}</span>}
                        </div>
                        {sb.direccion_fiscal && (
                          <div className="truncate text-[11px] text-slate-500" title={sb.direccion_fiscal}>
                            {sb.direccion_fiscal}
                          </div>
                        )}
                      </div>
                    ) : (
                      <span className="text-slate-500">—</span>
                    )}
                  </td>
                  <td className="px-4 py-3 font-mono text-slate-200">{sb.username}</td>
                  <td className="px-4 py-3 text-right font-mono font-bold text-white tabular-nums">
                    {formatMoney(sb.credit_limit, sb.currency)}
                  </td>
                  <td className="px-4 py-3 text-right font-mono text-[11px] tabular-nums">
                    <div className="text-emerald-300">
                      Anim: {(sb.comision_animalitos ?? 18).toFixed(1)}% · {(sb.cupo_animalitos ?? 500000).toLocaleString('es-VE')}
                    </div>
                    <div className="text-amber-300">
                      Trip: {(sb.comision_triples ?? 18).toFixed(1)}% · {(sb.cupo_triples ?? 500000).toLocaleString('es-VE')}
                    </div>
                  </td>
                  <td className="px-4 py-3 text-right font-mono text-[11px] text-slate-300 tabular-nums">
                    {sb.bancas_count} Bancas · {sb.listeros_count} Listeros · {sb.agencias_count} Agencias
                  </td>
                  <td className="px-4 py-3">
                    <button
                      type="button"
                      disabled={togglingPremiacionId === sb.usuario_id}
                      onClick={() => handleTogglePremiacion(sb)}
                      title={
                        sb.premiacion_bloqueada
                          ? 'Premiación bloqueada para esta Superbanca. Clic para habilitar.'
                          : 'Premiación permitida para esta Superbanca. Clic para bloquear.'
                      }
                      className={`inline-flex items-center gap-1 rounded-md border px-2.5 py-1 text-[11px] font-semibold transition-colors disabled:opacity-50 whitespace-nowrap shrink-0 ${
                        sb.premiacion_bloqueada
                          ? 'border-rose-400/35 bg-rose-500/15 text-rose-200 hover:bg-rose-500/25'
                          : 'border-emerald-400/30 bg-emerald-500/15 text-emerald-200 hover:bg-emerald-500/25'
                      }`}
                    >
                      {sb.premiacion_bloqueada ? (
                        <Lock className="h-3 w-3" />
                      ) : (
                        <Award className="h-3 w-3" />
                      )}
                      {sb.premiacion_bloqueada ? 'Bloqueada' : 'Permitida'}
                    </button>
                  </td>
                  <td className="px-4 py-3">
                    <button
                      type="button"
                      onClick={() => handleToggleActive(sb)}
                      className={`rounded-md border px-2.5 py-1 text-[11px] font-semibold whitespace-nowrap shrink-0 ${
                        sb.active
                          ? 'border-emerald-400/35 bg-emerald-500/20 text-emerald-200'
                          : 'border-rose-400/35 bg-rose-500/15 text-rose-200'
                      }`}
                    >
                      {sb.active ? 'Activo' : 'Deshabilitada'}
                    </button>
                  </td>
                  <td className="px-4 py-3 text-right">
                    <div className="inline-flex items-center justify-end gap-1.5">
                      <button
                        type="button"
                        onClick={() => setProductsModalSbId(sb.usuario_id)}
                        className="inline-flex items-center gap-1 rounded-md border border-emerald-400/30 bg-emerald-500/15 px-2.5 py-1 text-[11px] font-semibold text-emerald-200 hover:bg-emerald-500/25 whitespace-nowrap shrink-0 tabular-nums"
                      >
                        <PackageCheck className="h-3 w-3" />
                        {productSummaries[sb.usuario_id]
                          ? `Productos (${productSummaries[sb.usuario_id].enabled_products}/${productSummaries[sb.usuario_id].total_products})`
                          : 'Productos'}
                      </button>
                      <button
                        type="button"
                        onClick={() => startEdit(sb)}
                        className="inline-flex items-center gap-1 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-[11px] font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
                      >
                        <Edit3 className="h-3 w-3" />
                        Editar / Clave
                      </button>
                    </div>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>

      {productsModalSbId !== null && (
        <MasterSuperbancaProductosModule
          initialSuperbancaId={productsModalSbId}
          onClose={() => setProductsModalSbId(null)}
          onSaved={async () => {
            await Promise.all([loadProductSummaries(), onRefreshWorkspace()]);
          }}
        />
      )}
    </div>
  );
};
