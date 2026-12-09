import React, {useCallback, useEffect, useState} from 'react';
import {Edit3, Eye, Plus, RefreshCw, X} from 'lucide-react';
import {api} from '../lib/api';
import type {MasterMaestraAccount, MasterSuperbanca} from '../shared/animalitos';

export const MasterSuperbancaMaestraModule: React.FC = () => {
  const [maestras, setMaestras] = useState<MasterMaestraAccount[]>([]);
  const [superbancas, setSuperbancas] = useState<MasterSuperbanca[]>([]);
  const [loading, setLoading] = useState(false);

  // Create form
  const [name, setName] = useState('');
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [active, setActive] = useState(true);
  const [accesoTodas, setAccesoTodas] = useState(true);
  const [selectedSbIds, setSelectedSbIds] = useState<number[]>([]);
  const [saving, setSaving] = useState(false);

  // Edit coverage/password state
  const [editingAccount, setEditingAccount] = useState<MasterMaestraAccount | null>(null);
  const [editName, setEditName] = useState('');
  const [editPassword, setEditPassword] = useState('');
  const [editAccesoTodas, setEditAccesoTodas] = useState(true);
  const [editSelectedSbIds, setEditSelectedSbIds] = useState<number[]>([]);
  const [editSaving, setEditSaving] = useState(false);

  const [msg, setMsg] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  const loadData = useCallback(async () => {
    setLoading(true);
    try {
      const [mRes, sbRes] = await Promise.all([
        api.masterGetMaestras(),
        api.masterGetSuperbancas(),
      ]);
      setMaestras(mRes.maestras || []);
      setSuperbancas(sbRes.superbancas || []);
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error cargando cuentas de Superbanca Maestra.',
      });
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadData();
  }, [loadData]);

  const toggleCreateSb = (id: number) => {
    setSelectedSbIds((prev) =>
      prev.includes(id) ? prev.filter((item) => item !== id) : [...prev, id]
    );
  };

  const toggleEditSb = (id: number) => {
    setEditSelectedSbIds((prev) =>
      prev.includes(id) ? prev.filter((item) => item !== id) : [...prev, id]
    );
  };

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    setMsg(null);
    if (!accesoTodas && selectedSbIds.length === 0) {
      setMsg({
        type: 'err',
        text: 'Selecciona al menos una Superbanca específica o marca acceso a todas.',
      });
      return;
    }

    setSaving(true);
    try {
      const res = await api.masterCreateMaestra({
        name: name.trim(),
        username: username.trim().toLowerCase(),
        password,
        acceso_todas: accesoTodas,
        superbanca_ids: accesoTodas ? [] : selectedSbIds,
        active,
      });
      setMsg({
        type: 'ok',
        text: `Superbanca Maestra (${res.code}) creada. Su acceso está restringido exclusivamente a Reportes de Ventas.`,
      });
      setName('');
      setUsername('');
      setPassword('');
      setActive(true);
      setAccesoTodas(true);
      setSelectedSbIds([]);
      await loadData();
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo crear la Superbanca Maestra.',
      });
    } finally {
      setSaving(false);
    }
  };

  const startEdit = (acc: MasterMaestraAccount) => {
    setEditingAccount(acc);
    setEditName(acc.name);
    setEditPassword('');
    setEditAccesoTodas(acc.acceso_todas);
    setEditSelectedSbIds(acc.superbancas.map((s) => s.id));
    setMsg(null);
  };

  const handleSaveEdit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingAccount) return;
    if (!editAccesoTodas && editSelectedSbIds.length === 0) {
      setMsg({
        type: 'err',
        text: 'Selecciona al menos una Superbanca o marca acceso a todas.',
      });
      return;
    }

    setEditSaving(true);
    setMsg(null);
    try {
      await api.masterUpdateMaestra(editingAccount.usuario_id, {
        name: editName.trim(),
        password: editPassword.trim() ? editPassword : undefined,
        acceso_todas: editAccesoTodas,
        superbanca_ids: editAccesoTodas ? [] : editSelectedSbIds,
      });
      setMsg({
        type: 'ok',
        text: `Cobertura y datos actualizados para "${editName.trim()}".`,
      });
      setEditingAccount(null);
      await loadData();
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'Error actualizando Superbanca Maestra.',
      });
    } finally {
      setEditSaving(false);
    }
  };

  const handleToggleActive = async (acc: MasterMaestraAccount) => {
    setMsg(null);
    try {
      await api.masterUpdateMaestra(acc.usuario_id, {active: !acc.active});
      await loadData();
    } catch (err) {
      setMsg({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo cambiar el estado.',
      });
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
            <Eye className="h-4 w-4 text-sky-400" />
            Crear Superbanca Maestra (Monitoreo Exclusivo de Reportes de Ventas)
          </h2>
          <p className="mt-0.5 text-xs text-slate-400">
            El rol <span className="font-mono text-sky-300">ROLE_SUPERBANCA_MAESTRA</span> solo puede auditar cifras de ventas brutas, comisiones, utilidades y ticket promedio de las Superbancas asignadas. No puede crear nodos, modificar cupos ni premiar sorteos.
          </p>
        </div>

        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <div>
            <label className="block text-xs font-semibold text-slate-300">
              Nombre del Auditor / Maestra
            </label>
            <input
              type="text"
              required
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="Ej. Auditoría Corporativa"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Usuario</label>
            <input
              type="text"
              required
              value={username}
              onChange={(e) => setUsername(e.target.value.toLowerCase())}
              placeholder="Ej. auditor_ventas"
              className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
            />
          </div>

          <div>
            <label className="block text-xs font-semibold text-slate-300">Contraseña</label>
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

          <div>
            <label className="block text-xs font-semibold text-slate-300">Estado</label>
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

        {/* Selección de Cobertura */}
        <div className="space-y-3 rounded-lg border border-white/10 bg-[#0b131b]/70 p-4">
          <div className="text-xs font-semibold text-slate-200">
            Asignación de Cobertura de Superbancas
          </div>
          <div className="flex flex-wrap gap-3">
            <label className="inline-flex cursor-pointer items-center gap-2 rounded-lg border border-white/15 bg-white/[0.04] px-3 py-2 text-xs text-white">
              <input
                type="radio"
                name="coverage_create"
                checked={accesoTodas}
                onChange={() => setAccesoTodas(true)}
              />
              <span>Acceso a Todas las Superbancas de la red</span>
            </label>
            <label className="inline-flex cursor-pointer items-center gap-2 rounded-lg border border-white/15 bg-white/[0.04] px-3 py-2 text-xs text-white">
              <input
                type="radio"
                name="coverage_create"
                checked={!accesoTodas}
                onChange={() => setAccesoTodas(false)}
              />
              <span>Seleccionar Superbancas específicas</span>
            </label>
          </div>

          {!accesoTodas && (
            <div className="grid grid-cols-1 gap-2 pt-1 sm:grid-cols-2 lg:grid-cols-3">
              {superbancas.map((sb) => {
                const checked = selectedSbIds.includes(sb.usuario_id);
                return (
                  <label
                    key={sb.usuario_id}
                    className={`flex cursor-pointer items-center gap-2 rounded-lg border px-3 py-2 text-xs transition-colors ${
                      checked
                        ? 'border-emerald-400/45 bg-emerald-500/15 text-white'
                        : 'border-white/10 bg-white/[0.02] text-slate-300'
                    }`}
                  >
                    <input
                      type="checkbox"
                      checked={checked}
                      onChange={() => toggleCreateSb(sb.usuario_id)}
                    />
                    <span className="font-semibold">{sb.name}</span>
                    <span className="font-mono text-[11px] text-slate-400">({sb.code})</span>
                  </label>
                );
              })}
            </div>
          )}
        </div>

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
            disabled={saving}
            className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:opacity-50 whitespace-nowrap shrink-0"
          >
            <Plus className="h-3.5 w-3.5" />
            {saving ? 'Creando Cuenta...' : 'Crear Superbanca Maestra'}
          </button>
        </div>
      </form>

      {/* Panel de Edición de Cobertura / Clave */}
      {editingAccount && (
        <form
          onSubmit={handleSaveEdit}
          className="glass-surface space-y-4 rounded-xl border border-amber-400/35 p-5"
        >
          <div className="flex items-center justify-between gap-3">
            <h3 className="font-display text-sm font-bold text-amber-200">
              Editando Cobertura: {editingAccount.name} ({editingAccount.username})
            </h3>
            <button
              type="button"
              onClick={() => setEditingAccount(null)}
              className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs text-slate-200 hover:bg-white/[0.12] whitespace-nowrap shrink-0"
            >
              <X className="h-3.5 w-3.5" />
              Cerrar
            </button>
          </div>

          <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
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
                Nueva Contraseña (opcional)
              </label>
              <input
                type="password"
                autoComplete="new-password"
                value={editPassword}
                onChange={(e) => setEditPassword(e.target.value)}
                placeholder="Dejar vacío para conservar actual"
                className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
              />
            </div>
          </div>

          <div className="space-y-3 rounded-lg border border-white/10 bg-[#0b131b]/70 p-4">
            <div className="flex flex-wrap gap-3">
              <label className="inline-flex cursor-pointer items-center gap-2 rounded-lg border border-white/15 bg-white/[0.04] px-3 py-2 text-xs text-white">
                <input
                  type="radio"
                  name="coverage_edit"
                  checked={editAccesoTodas}
                  onChange={() => setEditAccesoTodas(true)}
                />
                <span>Todas las Superbancas</span>
              </label>
              <label className="inline-flex cursor-pointer items-center gap-2 rounded-lg border border-white/15 bg-white/[0.04] px-3 py-2 text-xs text-white">
                <input
                  type="radio"
                  name="coverage_edit"
                  checked={!editAccesoTodas}
                  onChange={() => setEditAccesoTodas(false)}
                />
                <span>Superbancas específicas</span>
              </label>
            </div>

            {!editAccesoTodas && (
              <div className="grid grid-cols-1 gap-2 pt-1 sm:grid-cols-2 lg:grid-cols-3">
                {superbancas.map((sb) => {
                  const checked = editSelectedSbIds.includes(sb.usuario_id);
                  return (
                    <label
                      key={sb.usuario_id}
                      className={`flex cursor-pointer items-center gap-2 rounded-lg border px-3 py-2 text-xs ${
                        checked
                          ? 'border-emerald-400/45 bg-emerald-500/15 text-white'
                          : 'border-white/10 bg-white/[0.02] text-slate-300'
                      }`}
                    >
                      <input
                        type="checkbox"
                        checked={checked}
                        onChange={() => toggleEditSb(sb.usuario_id)}
                      />
                      <span className="font-semibold">{sb.name}</span>
                      <span className="font-mono text-[11px] text-slate-400">({sb.code})</span>
                    </label>
                  );
                })}
              </div>
            )}
          </div>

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

      {/* Listado de Cuentas Superbanca Maestra */}
      <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
        <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
          <div className="text-xs font-bold text-white">
            Cuentas de Superbanca Maestra ({maestras.length})
          </div>
          <button
            type="button"
            onClick={loadData}
            className="inline-flex items-center gap-1 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
          >
            <RefreshCw className={`h-3 w-3 ${loading ? 'animate-spin' : ''}`} />
            Actualizar
          </button>
        </div>

        <table className="w-full text-left text-xs">
          <thead className="border-b border-white/10 bg-white/[0.02] text-slate-300">
            <tr>
              <th className="px-4 py-3">Código / Nombre</th>
              <th className="px-4 py-3">Usuario</th>
              <th className="px-4 py-3">Cobertura Asignada</th>
              <th className="px-4 py-3">Estado</th>
              <th className="px-4 py-3 text-right">Acciones</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-white/[0.06]">
            {maestras.length === 0 ? (
              <tr>
                <td colSpan={5} className="px-4 py-8 text-center text-slate-400">
                  No hay cuentas de Superbanca Maestra registradas.
                </td>
              </tr>
            ) : (
              maestras.map((m) => (
                <tr key={m.usuario_id} className="hover:bg-white/[0.03]">
                  <td className="px-4 py-3">
                    <div className="font-semibold text-white">{m.name}</div>
                    <div className="font-mono text-[11px] text-sky-300">{m.code}</div>
                  </td>
                  <td className="px-4 py-3 font-mono text-slate-200">{m.username}</td>
                  <td className="px-4 py-3">
                    {m.acceso_todas ? (
                      <span className="inline-flex items-center rounded border border-emerald-400/35 bg-emerald-500/15 px-2.5 py-0.5 text-[11px] font-semibold text-emerald-200">
                        Todas las Superbancas
                      </span>
                    ) : m.superbancas.length === 0 ? (
                      <span className="text-[11px] text-slate-500">Sin cobertura asignada</span>
                    ) : (
                      <div className="text-slate-200">
                        {m.superbancas.map((s) => `${s.name} (${s.code})`).join(', ')}
                      </div>
                    )}
                  </td>
                  <td className="px-4 py-3">
                    <button
                      type="button"
                      onClick={() => handleToggleActive(m)}
                      className={`rounded-md border px-2.5 py-1 text-[11px] font-semibold whitespace-nowrap shrink-0 ${
                        m.active
                          ? 'border-emerald-400/35 bg-emerald-500/20 text-emerald-200'
                          : 'border-rose-400/35 bg-rose-500/15 text-rose-200'
                      }`}
                    >
                      {m.active ? 'Activo' : 'Inactivo'}
                    </button>
                  </td>
                  <td className="px-4 py-3 text-right">
                    <button
                      type="button"
                      onClick={() => startEdit(m)}
                      className="inline-flex items-center gap-1 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-[11px] font-semibold text-white hover:bg-white/[0.12] whitespace-nowrap shrink-0"
                    >
                      <Edit3 className="h-3 w-3" />
                      Editar Cobertura
                    </button>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
};
