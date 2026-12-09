import React, {useState} from 'react';
import {Building2, Database, Download, Lock, RefreshCw, ShieldCheck, User} from 'lucide-react';
import {api, setAuthToken} from '../lib/api';
import {SUPABASE_URL} from '../lib/supabase';
import type {HierarchyNode} from '../shared/animalitos';
import {InstallTaquillaModal} from './InstallTaquillaModal';

interface BancaLoginScreenProps {
  needsSetup: boolean;
  schemaMissing?: boolean;
  onRetryStatus?: () => void;
  onAuthenticated: (user: HierarchyNode) => void;
}

export const BancaLoginScreen: React.FC<BancaLoginScreenProps> = ({
  needsSetup,
  schemaMissing = false,
  onRetryStatus,
  onAuthenticated,
}) => {
  const [superbancaName, setSuperbancaName] = useState('Superbanca Principal');
  const [username, setUsername] = useState(needsSetup ? 'superbanca' : '');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [seedStarterNetwork, setSeedStarterNetwork] = useState(true);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [installModalOpen, setInstallModalOpen] = useState(false);

  const handleSetup = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    if (password.length < 6) {
      setError('La contraseña debe tener al menos 6 caracteres.');
      return;
    }
    if (password !== confirmPassword) {
      setError('Las contraseñas no coinciden.');
      return;
    }
    setLoading(true);
    try {
      const res = await api.setupSuperbanca({
        superbancaName,
        username,
        password,
        seedStarterNetwork,
      });
      setAuthToken(res.token);
      onAuthenticated(res.user);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error en configuración inicial.');
    } finally {
      setLoading(false);
    }
  };

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const res = await api.login(username, password, 'banca');
      setAuthToken(res.token);
      onAuthenticated(res.user);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Usuario o contraseña incorrectos.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="flex min-h-screen flex-col text-slate-100">
      <header className="flex items-center justify-between border-b border-white/10 bg-[#0d171d]/80 px-6 py-4 backdrop-blur-md">
        <div className="flex items-center gap-3 whitespace-nowrap shrink-0">
          <img
            src="/assets/aistudio/image_ddb9b366.png"
            alt="MHplay"
            className="h-9 w-9 rounded-lg object-cover"
          />
          <span className="font-display text-lg font-extrabold tracking-tight text-white">
            MHplay
          </span>
        </div>
        <div className="flex items-center gap-3 whitespace-nowrap shrink-0">
          <span className="hidden text-xs font-medium text-slate-400 sm:inline">
            Consola Administrativa
          </span>
          <button
            type="button"
            onClick={() => setInstallModalOpen(true)}
            className="inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/35 bg-emerald-500/15 px-3 py-1.5 text-xs font-semibold text-emerald-200 transition-colors hover:bg-emerald-500/25"
          >
            <Download className="h-3.5 w-3.5" />
            Descargar Taquilla
          </button>
        </div>
      </header>

      <main className="mx-auto flex w-full max-w-5xl flex-1 items-center px-6 py-10">
        <div className="grid w-full grid-cols-1 items-center gap-10 lg:grid-cols-12">
          <section className="flex flex-col items-center justify-center lg:col-span-6">
            <img
              src="/assets/aistudio/image_ddb9b366.png"
              alt="Logo MHplay"
              className="w-full max-w-[320px] rounded-2xl border border-white/10 shadow-2xl object-contain"
            />
          </section>

          <section className="flex flex-col justify-center lg:col-span-6">
            <div className="glass-surface rounded-xl border border-white/15 p-7 shadow-2xl">
              {schemaMissing ? (
                <div className="space-y-4">
                  <div className="flex items-center gap-2.5 text-amber-300">
                    <Database className="h-5 w-5 shrink-0" />
                    <h2 className="font-display text-lg font-bold text-white">
                      Falta inicializar tu base de datos Supabase
                    </h2>
                  </div>
                  <p className="text-xs leading-relaxed text-slate-300">
                    El cliente ya está conectado a{' '}
                    <code className="font-mono text-emerald-300">
                      {SUPABASE_URL.replace(/^https?:\/\//, '')}
                    </code>
                    , pero aún no se ha ejecutado el script SQL de migración en tu proyecto.
                  </p>
                  <div className="rounded-lg border border-white/10 bg-[#0b131b] p-3.5 text-xs leading-relaxed text-slate-200">
                    1. Abre el <strong>SQL Editor</strong> de Supabase.<br />
                    2. Pega y ejecuta el archivo <code className="font-mono text-emerald-300">supabase/migrations/001_mhplay_schema.sql</code>.<br />
                    3. Pulsa <strong>Reintentar conexión</strong> para crear tu Superbanca inicial.
                  </div>
                  <div className="flex flex-wrap gap-3">
                    <a
                      href="/supabase/001_mhplay_schema.sql"
                      download="001_mhplay_schema.sql"
                      className="rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2.5 text-xs font-semibold text-white transition-colors hover:bg-white/[0.12]"
                    >
                      Descargar Script SQL
                    </a>
                    {onRetryStatus && (
                      <button
                        type="button"
                        onClick={onRetryStatus}
                        className="btn-emerald inline-flex items-center gap-2 rounded-lg border border-emerald-400/30 px-4 py-2.5 text-xs font-semibold text-white"
                      >
                        <RefreshCw className="h-3.5 w-3.5" />
                        Reintentar conexión
                      </button>
                    )}
                  </div>
                </div>
              ) : needsSetup ? (
                <>
                  <div className="flex items-center gap-2.5 text-white">
                    <ShieldCheck className="h-5 w-5 text-emerald-400" />
                    <h2 className="font-display text-lg font-bold">
                      Configuración Inicial de Superbanca
                    </h2>
                  </div>
                  <p className="mt-1.5 text-xs leading-relaxed text-slate-300">
                    Define la cuenta administradora principal. Este registro se realiza una sola vez y
                    permanece cifrado en tu base de datos local.
                  </p>

                  <form onSubmit={handleSetup} className="mt-5 space-y-4">
                    <div>
                      <label className="block text-xs font-semibold text-slate-200">
                        Nombre de la Superbanca
                      </label>
                      <input
                        type="text"
                        required
                        value={superbancaName}
                        onChange={(e) => setSuperbancaName(e.target.value)}
                        placeholder="Ej. Superbanca Nacional"
                        className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3.5 py-2.5 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                      />
                    </div>

                    <div>
                      <label className="block text-xs font-semibold text-slate-200">
                        Usuario Superbanca
                      </label>
                      <input
                        type="text"
                        required
                        value={username}
                        onChange={(e) => setUsername(e.target.value)}
                        placeholder="superbanca"
                        className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3.5 py-2.5 font-mono text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                      />
                    </div>

                    <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                      <div>
                        <label className="block text-xs font-semibold text-slate-200">
                          Contraseña
                        </label>
                        <input
                          type="password"
                          required
                          minLength={6}
                          value={password}
                          onChange={(e) => setPassword(e.target.value)}
                          placeholder="Mínimo 6 caracteres"
                          className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3.5 py-2.5 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                        />
                      </div>
                      <div>
                        <label className="block text-xs font-semibold text-slate-200">
                          Confirmar contraseña
                        </label>
                        <input
                          type="password"
                          required
                          minLength={6}
                          value={confirmPassword}
                          onChange={(e) => setConfirmPassword(e.target.value)}
                          placeholder="Repite la contraseña"
                          className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3.5 py-2.5 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                        />
                      </div>
                    </div>

                    <label className="flex items-start gap-2.5 rounded-lg border border-white/10 bg-white/[0.04] p-3 text-xs text-slate-300">
                      <input
                        type="checkbox"
                        checked={seedStarterNetwork}
                        onChange={(e) => setSeedStarterNetwork(e.target.checked)}
                        className="mt-0.5 h-4 w-4 rounded border-white/25 bg-[#0b131b] text-emerald-500 focus:ring-emerald-400"
                      />
                      <span>
                        Crear estructura inicial de ejemplo:{' '}
                        <code className="font-mono text-emerald-300">banca1</code>,{' '}
                        <code className="font-mono text-emerald-300">listero1</code> y{' '}
                        <code className="font-mono text-emerald-300">agencia1</code> con tu misma
                        contraseña inicial.
                      </span>
                    </label>

                    {error && (
                      <div className="rounded-lg border border-red-400/30 bg-red-500/15 px-3.5 py-2.5 text-xs font-medium text-red-200">
                        {error}
                      </div>
                    )}

                    <button
                      type="submit"
                      disabled={loading}
                      className="btn-emerald w-full rounded-lg border border-emerald-400/30 px-4 py-2.5 text-sm font-semibold text-white transition-all disabled:opacity-60"
                    >
                      {loading ? 'Configurando Superbanca...' : 'Activar Panel de Banca'}
                    </button>
                  </form>
                </>
              ) : (
                <>
                  <div className="flex items-center gap-2.5 text-white">
                    <Building2 className="h-5 w-5 text-emerald-400" />
                    <h2 className="font-display text-lg font-bold">Panel de Banca</h2>
                  </div>
                  <p className="mt-1 text-xs text-slate-300">
                    Ingresa con tu usuario administrativo de Superbanca, Banca o Listero.
                  </p>

                  <form onSubmit={handleLogin} className="mt-5 space-y-4">
                    <div>
                      <label className="block text-xs font-semibold text-slate-200">
                        Usuario Administrativo
                      </label>
                      <div className="relative mt-1">
                        <User className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-slate-400" />
                        <input
                          type="text"
                          required
                          autoFocus
                          value={username}
                          onChange={(e) => setUsername(e.target.value)}
                          placeholder="superbanca · banca1 · listero1"
                          className="w-full rounded-lg border border-white/15 bg-[#0b131b] py-2.5 pr-3.5 pl-9 font-mono text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                        />
                      </div>
                    </div>

                    <div>
                      <label className="block text-xs font-semibold text-slate-200">Contraseña</label>
                      <div className="relative mt-1">
                        <Lock className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-slate-400" />
                        <input
                          type="password"
                          required
                          value={password}
                          onChange={(e) => setPassword(e.target.value)}
                          placeholder="Ingresa tu contraseña"
                          className="w-full rounded-lg border border-white/15 bg-[#0b131b] py-2.5 pr-3.5 pl-9 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                        />
                      </div>
                    </div>

                    {error && (
                      <div className="rounded-lg border border-red-400/30 bg-red-500/15 px-3.5 py-2.5 text-xs font-medium text-red-200">
                        {error}
                      </div>
                    )}

                    <button
                      type="submit"
                      disabled={loading}
                      className="btn-emerald w-full rounded-lg border border-emerald-400/30 px-4 py-2.5 text-sm font-semibold text-white transition-all disabled:opacity-60"
                    >
                      {loading ? 'Verificando acceso...' : 'Iniciar Sesión'}
                    </button>
                  </form>
                </>
              )}
            </div>
          </section>
        </div>
      </main>

      <InstallTaquillaModal
        open={installModalOpen}
        onClose={() => setInstallModalOpen(false)}
      />
    </div>
  );
};
