import React, {useState} from 'react';
import {Building2, Lock, Store, User} from 'lucide-react';
import {api, setAuthToken} from '../lib/api';
import {getStationDeviceId, isCapacitorNative} from '../lib/mobileBridge';
import type {HierarchyNode} from '../shared/animalitos';
import {PWAInstallButton} from './InstallTaquillaModal';

interface TaquillaLoginScreenProps {
  onAuthenticated: (user: HierarchyNode) => void;
  onOpenInstallModal: () => void;
}

export const TaquillaLoginScreen: React.FC<TaquillaLoginScreenProps> = ({
  onAuthenticated,
  onOpenInstallModal,
}) => {
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const deviceId = await getStationDeviceId();
      const res = await api.login(username, password, 'taquilla', deviceId);
      setAuthToken(res.token);
      onAuthenticated(res.user);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Credenciales inválidas.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="flex min-h-screen flex-col text-slate-100">
      <header className="flex items-center justify-between gap-4 border-b border-white/10 bg-[#0d171d]/80 px-4 py-3 backdrop-blur-md sm:px-6 sm:py-4">
        <div className="flex items-center gap-2.5 whitespace-nowrap shrink-0">
          <img
            src="/assets/aistudio/image_ddb9b366.png"
            alt="MHplay"
            className="h-8 w-8 rounded-lg object-cover sm:h-9 sm:w-9"
          />
          <span className="font-display text-sm font-extrabold tracking-tight text-white sm:text-base">
            MHplay Taquilla
          </span>
        </div>
        {!isCapacitorNative() && (
          <div className="flex items-center gap-2 shrink-0">
            <a
              href="/"
              className="inline-flex min-h-[40px] items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-3 py-1.5 text-xs font-semibold text-slate-200 transition-colors hover:bg-white/[0.12] whitespace-nowrap shrink-0"
            >
              <Building2 className="h-3.5 w-3.5 text-slate-300" />
              <span className="hidden sm:inline">Panel de Banca</span>
              <span className="sm:hidden">Banca</span>
            </a>
            <div className="hidden md:block">
              <PWAInstallButton onOpenInstallGuide={onOpenInstallModal} />
            </div>
          </div>
        )}
      </header>

      <main className="mx-auto flex w-full max-w-md flex-1 flex-col items-center justify-center gap-6 px-5 py-10">
        <img
          src="/assets/aistudio/image_ddb9b366.png"
          alt="Logo MHplay"
          className="w-40 rounded-2xl border border-white/10 shadow-xl object-contain"
        />
        <div className="glass-surface w-full rounded-xl border border-white/15 p-7 shadow-2xl">
          <div className="flex items-center gap-2.5 text-emerald-400">
            <Store className="h-5 w-5" />
            <h1 className="font-display text-lg font-bold text-white">Acceso a Taquilla</h1>
          </div>
          <p className="mt-1 text-xs leading-relaxed text-slate-300">
            Ingresa el usuario y clave asignados a tu agencia para comenzar a vender e imprimir
            tickets térmicos.
          </p>

          <form onSubmit={handleLogin} className="mt-5 space-y-4">
            <div>
              <label className="block text-xs font-semibold text-slate-200">
                Usuario de Agencia
              </label>
              <div className="relative mt-1">
                <User className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-slate-400" />
                <input
                  type="text"
                  required
                  autoFocus
                  value={username}
                  onChange={(e) => setUsername(e.target.value)}
                  placeholder="Ej. agencia1"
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
              {loading ? 'Abriendo terminal...' : 'Abrir Taquilla'}
            </button>
          </form>
        </div>
      </main>
    </div>
  );
};
