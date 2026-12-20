import React, {useEffect, useState} from 'react';
import {AlertCircle, Download, ExternalLink, Monitor, Printer, Smartphone, WifiOff, X} from 'lucide-react';
import {useOnlineStatus, usePWAInstall} from '../lib/pwa';

const DEFAULT_GITHUB_REPO = 'mhplay2/mhplay_app';
const WINDOWS_INSTALLER_FILENAME = 'MHplay-Taquilla-Setup.exe';
const ANDROID_RELEASE_TAG = 'taquilla-android-latest';
const ANDROID_APK_FILENAME = 'MHplay-Taquilla.apk';

function getGitHubRepo(): string {
  return (import.meta.env.VITE_GITHUB_REPO || DEFAULT_GITHUB_REPO)
    .trim()
    .replace(/^\/+|\/+$/g, '');
}

type ApkReleaseStatus = 'idle' | 'available' | 'missing' | 'unknown';

interface ApkReleaseState {
  status: ApkReleaseStatus;
  downloadUrl: string;
  versionLabel: string | null;
}

export const OfflineIndicator: React.FC = () => {
  const isOnline = useOnlineStatus();
  if (isOnline) return null;

  return (
    <div className="fixed bottom-4 left-4 z-50 flex items-center gap-2 rounded-lg border border-amber-400/40 bg-amber-600/90 px-3.5 py-2 text-xs font-medium text-white shadow-lg backdrop-blur-md">
      <WifiOff className="h-3.5 w-3.5 shrink-0" />
      <span>Sin conexión — Modo offline activo (los recursos de taquilla están en caché).</span>
    </div>
  );
};

interface PWAInstallButtonProps {
  onOpenInstallGuide?: () => void;
}

export const PWAInstallButton: React.FC<PWAInstallButtonProps> = ({onOpenInstallGuide}) => {
  const {isInstallable, isInstalled, isIOS, install} = usePWAInstall();
  const [showIOSGuide, setShowIOSGuide] = useState(false);

  if (isInstalled) {
    return null;
  }

  if (isInstallable) {
    return (
      <button
        type="button"
        onClick={install}
        className="btn-emerald inline-flex items-center gap-2 rounded-lg border border-emerald-400/30 px-3.5 py-2 text-xs font-semibold text-white transition-all whitespace-nowrap shrink-0"
      >
        <Download className="h-3.5 w-3.5 shrink-0" />
        Instalar Taquilla
      </button>
    );
  }

  if (isIOS) {
    return (
      <>
        <button
          type="button"
          onClick={() => setShowIOSGuide(true)}
          className="inline-flex items-center gap-2 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-2 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] whitespace-nowrap shrink-0"
        >
          <Smartphone className="h-3.5 w-3.5 shrink-0" />
          Instalar en iOS
        </button>

        {showIOSGuide && (
          <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/65 p-4 backdrop-blur-xs">
            <div className="glass-surface w-full max-w-sm rounded-xl border border-white/15 p-6 text-slate-100">
              <h3 className="font-display text-base font-bold text-white">
                Instalar Taquilla en iPhone / iPad
              </h3>
              <p className="mt-2 text-sm leading-relaxed text-slate-300">
                1. Pulsa el botón <strong>Compartir</strong> en la barra de Safari.
                <br />
                2. Desliza hacia abajo y selecciona <strong>Agregar a inicio</strong>.
                <br />
                3. Se abrirá como aplicación independiente sin barra del navegador.
              </p>
              <button
                type="button"
                onClick={() => setShowIOSGuide(false)}
                className="btn-emerald mt-5 w-full rounded-lg border border-emerald-400/30 py-2 text-sm font-semibold text-white"
              >
                Entendido
              </button>
            </div>
          </div>
        )}
      </>
    );
  }

  if (onOpenInstallGuide) {
    return (
      <button
        type="button"
        onClick={onOpenInstallGuide}
        className="inline-flex items-center gap-2 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-2 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] whitespace-nowrap shrink-0"
      >
        <Monitor className="h-3.5 w-3.5 shrink-0 text-emerald-400" />
        Taquilla de Escritorio
      </button>
    );
  }

  return null;
};

interface InstallTaquillaModalProps {
  open: boolean;
  onClose: () => void;
}

export const InstallTaquillaModal: React.FC<InstallTaquillaModalProps> = ({open, onClose}) => {
  const githubRepo = getGitHubRepo();
  const windowsInstallerUrl =
    (import.meta.env.VITE_TAQUILLA_INSTALLER_URL || '').trim() ||
    `https://github.com/${githubRepo}/releases/latest/download/${WINDOWS_INSTALLER_FILENAME}`;
  const customAndroidApkUrl = (import.meta.env.VITE_TAQUILLA_APK_URL || '').trim();
  const defaultAndroidApkUrl =
    customAndroidApkUrl ||
    `https://github.com/${githubRepo}/releases/download/${ANDROID_RELEASE_TAG}/${ANDROID_APK_FILENAME}`;
  const allReleasesUrl = `https://github.com/${githubRepo}/releases`;
  const androidWorkflowUrl = `https://github.com/${githubRepo}/actions/workflows/build-taquilla-apk.yml`;

  const [apkRelease, setApkRelease] = useState<ApkReleaseState>({
    status: 'idle',
    downloadUrl: defaultAndroidApkUrl,
    versionLabel: null,
  });

  useEffect(() => {
    if (!open) return;

    if (customAndroidApkUrl) {
      setApkRelease({
        status: 'available',
        downloadUrl: customAndroidApkUrl,
        versionLabel: null,
      });
      return;
    }

    let cancelled = false;
    const controller = new AbortController();
    const timeoutId = window.setTimeout(() => controller.abort(), 5000);

    setApkRelease({
      status: 'idle',
      downloadUrl: defaultAndroidApkUrl,
      versionLabel: null,
    });

    fetch(`https://api.github.com/repos/${githubRepo}/releases/tags/${ANDROID_RELEASE_TAG}`, {
      headers: {Accept: 'application/vnd.github+json'},
      signal: controller.signal,
    })
      .then(async (res) => {
        if (cancelled) return;
        if (res.status === 404) {
          setApkRelease({
            status: 'missing',
            downloadUrl: defaultAndroidApkUrl,
            versionLabel: null,
          });
          return;
        }
        if (!res.ok) {
          setApkRelease({
            status: 'unknown',
            downloadUrl: defaultAndroidApkUrl,
            versionLabel: null,
          });
          return;
        }
        const data = (await res.json()) as {
          name?: string;
          assets?: Array<{name?: string; browser_download_url?: string}>;
        };
        const apkAsset = data.assets?.find((asset) => asset.name === ANDROID_APK_FILENAME);
        if (!apkAsset?.browser_download_url) {
          setApkRelease({
            status: 'missing',
            downloadUrl: defaultAndroidApkUrl,
            versionLabel: null,
          });
          return;
        }
        const verMatch = data.name?.match(/v(\d+\.\d+\.\d+)/i);
        setApkRelease({
          status: 'available',
          downloadUrl: apkAsset.browser_download_url,
          versionLabel: verMatch ? `v${verMatch[1]}` : null,
        });
      })
      .catch(() => {
        if (cancelled) return;
        setApkRelease({
          status: 'unknown',
          downloadUrl: defaultAndroidApkUrl,
          versionLabel: null,
        });
      })
      .finally(() => {
        window.clearTimeout(timeoutId);
      });

    return () => {
      cancelled = true;
      window.clearTimeout(timeoutId);
      controller.abort();
    };
  }, [open, customAndroidApkUrl, defaultAndroidApkUrl, githubRepo]);

  if (!open) return null;

  const isApkMissing = apkRelease.status === 'missing';

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-xs">
      <div className="glass-surface max-h-[90vh] w-full max-w-xl overflow-y-auto rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
        <div className="flex items-start justify-between gap-4 border-b border-white/10 pb-4">
          <div>
            <h2 className="font-display text-lg font-bold text-white">
              Instalar MHplay Taquilla
            </h2>
            <p className="mt-1 text-sm text-slate-300">
              Descarga e instala la aplicación nativa para Windows (.exe) o Android (.apk) con
              soporte de impresión térmica.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Cerrar ventana"
            className="rounded-lg p-1.5 text-slate-400 transition-colors hover:bg-white/10 hover:text-white"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="mt-5 space-y-3">
          <div className="rounded-xl border border-emerald-400/35 bg-emerald-500/10 p-5">
            <div className="flex flex-wrap items-center justify-between gap-4">
              <div className="max-w-sm space-y-1.5">
                <div className="flex items-center gap-2 text-sm font-bold text-white">
                  <Monitor className="h-4 w-4 text-emerald-400" />
                  Instalador Windows 7 / 8 / 10 / 11
                </div>
                <p className="text-xs leading-relaxed text-slate-200">
                  Se instala en 1 clic sin permisos de Administrador, incluye impresión térmica
                  directa ESC/POS / GDI y recibe actualizaciones automáticas conservando tu
                  estación vinculada y configuración.
                </p>
              </div>
              <a
                href={windowsInstallerUrl}
                target="_blank"
                rel="noopener noreferrer"
                className="btn-emerald inline-flex items-center justify-center gap-2 rounded-lg border border-emerald-400/30 px-4 py-2.5 text-xs font-semibold text-white whitespace-nowrap shrink-0"
              >
                <Download className="h-4 w-4" />
                Descargar Instalador (.exe)
              </a>
            </div>
          </div>

          <div className="rounded-xl border border-indigo-400/30 bg-indigo-500/10 p-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="max-w-sm space-y-1">
                <div className="text-xs font-bold text-indigo-200">
                  Paquete Actualizado + Compilador Directo (.zip)
                </div>
                <p className="text-[11px] leading-relaxed text-slate-300">
                  Contiene el código más reciente de la Taquilla Windows. Descomprime y ejecuta{' '}
                  <code className="font-mono text-indigo-200">COMPILAR-EXE-WINDOWS.bat</code> para
                  generar al instante el <code className="font-mono text-indigo-200">.exe</code>{' '}
                  actualizado en tu PC.
                </p>
              </div>
              <a
                href="/api/downloads/taquilla-win7.zip"
                download="MHplay-Taquilla-Win7-11.zip"
                className="inline-flex items-center justify-center gap-2 rounded-lg border border-indigo-400/35 bg-indigo-500/20 px-3.5 py-2 text-xs font-semibold text-indigo-100 transition-colors hover:bg-indigo-500/35 whitespace-nowrap shrink-0"
              >
                <Download className="h-3.5 w-3.5" />
                Descargar ZIP Actualizado
              </a>
            </div>
          </div>

          <div className="rounded-xl border border-cyan-400/35 bg-cyan-500/10 p-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="max-w-sm space-y-1">
                <div className="flex items-center gap-2 text-sm font-bold text-white">
                  <Smartphone className="h-4 w-4 text-cyan-300" />
                  <span>Android 7 / 8 / 9 / 10 / 11+ (.apk)</span>
                  {apkRelease.versionLabel && (
                    <span className="font-mono text-[11px] font-semibold text-cyan-300">
                      {apkRelease.versionLabel}
                    </span>
                  )}
                </div>
                <p className="text-xs leading-relaxed text-slate-200">
                  Descarga directa de{' '}
                  <code className="font-mono text-cyan-200">{ANDROID_APK_FILENAME}</code> listo para
                  instalar sin descomprimir, con soporte nativo de impresión térmica Bluetooth
                  ESC/POS.
                </p>
              </div>
              <a
                href={isApkMissing ? allReleasesUrl : apkRelease.downloadUrl}
                target="_blank"
                rel="noopener noreferrer"
                className="inline-flex items-center justify-center gap-2 rounded-lg border border-cyan-400/40 bg-cyan-500/20 px-4 py-2.5 text-xs font-semibold text-cyan-50 transition-colors hover:bg-cyan-500/35 whitespace-nowrap shrink-0"
              >
                {isApkMissing ? (
                  <>
                    <ExternalLink className="h-4 w-4" />
                    Ver Releases Android
                  </>
                ) : (
                  <>
                    <Download className="h-4 w-4" />
                    Descargar APK (.apk)
                  </>
                )}
              </a>
            </div>

            {isApkMissing ? (
              <div className="mt-3 flex flex-wrap items-center gap-x-3 gap-y-1 border-t border-amber-400/20 pt-2.5 text-[11px] text-amber-200">
                <span className="inline-flex items-center gap-1.5">
                  <AlertCircle className="h-3.5 w-3.5 shrink-0 text-amber-300" />
                  Aún no hay un release Android publicado.
                </span>
                <a
                  href={androidWorkflowUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="underline decoration-amber-300/60 underline-offset-2 transition-colors hover:text-white"
                >
                  Abrir workflow en GitHub Actions
                </a>
                <a
                  href={defaultAndroidApkUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="text-slate-300 underline decoration-slate-400/50 underline-offset-2 transition-colors hover:text-white"
                >
                  Probar enlace directo
                </a>
              </div>
            ) : (
              <div className="mt-3 flex flex-wrap items-center justify-between gap-2 border-t border-white/10 pt-2.5 text-[11px] text-slate-300">
                <span>
                  En Android activa “Instalar apps desconocidas” la primera vez y empareja la
                  impresora por Bluetooth.
                </span>
                <a
                  href={allReleasesUrl}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex items-center gap-1 text-cyan-200 underline decoration-cyan-300/50 underline-offset-2 transition-colors hover:text-white whitespace-nowrap shrink-0"
                >
                  ¿No descarga? Ver Releases
                  <ExternalLink className="h-3 w-3" />
                </a>
              </div>
            )}
          </div>
        </div>

        <div className="mt-5 flex items-center justify-between border-t border-white/10 pt-4 text-xs text-slate-300">
          <div className="flex items-center gap-2">
            <Printer className="h-4 w-4 text-emerald-400" />
            <span>Compatible con impresoras térmicas USB/Bluetooth de 58mm y 80mm (ESC/POS).</span>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] whitespace-nowrap shrink-0"
          >
            Cerrar
          </button>
        </div>
      </div>
    </div>
  );
};
