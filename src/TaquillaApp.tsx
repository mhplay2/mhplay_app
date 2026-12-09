import {useCallback, useEffect, useState} from 'react';
import {MessageCircle, Printer, Share2, X} from 'lucide-react';
import {InstallTaquillaModal, OfflineIndicator} from './components/InstallTaquillaModal';
import {TaquillaLoginScreen} from './components/TaquillaLoginScreen';
import {TaquillaWorkspace} from './components/TaquillaWorkspace';
import {ThermalReceipt} from './components/ThermalReceipt';
import {api, clearApiStaticCache, setAuthToken} from './lib/api';
import {hydrateProductsFromCache, setCachedProductAnimals} from './lib/productCache';
import {
  getSavedBluetoothPrinter,
  isAndroidNative,
  printTicketViaBluetooth,
  shareTicketViaWhatsApp,
} from './lib/mobileBridge';
import {
  DEFAULT_EFFECTIVE_PERMISSIONS,
  type EffectivePermissions,
  type HierarchyNode,
  type LotteryProduct,
  type PrinterSettings,
  type Ticket,
} from './shared/animalitos';

const DEFAULT_PRINTER: PrinterSettings = {
  node_id: 0,
  paper_width: '58mm',
  header_title: 'MHPLAY TAQUILLA',
  header_subtitle: 'Taquilla Oficial de Animalitos',
  footer_note: 'Conserve su ticket. Valido por 3 dias.',
  auto_print: 1,
  show_qr: 1,
  copies: 1,
};

export default function TaquillaApp() {
  const [currentUser, setCurrentUser] = useState<HierarchyNode | null>(null);
  const [permissions, setPermissions] = useState<EffectivePermissions>(
    DEFAULT_EFFECTIVE_PERMISSIONS
  );
  const [installModalOpen, setInstallModalOpen] = useState(false);
  const [nodes, setNodes] = useState<HierarchyNode[]>([]);
  const [products, setProducts] = useState<LotteryProduct[]>([]);
  const [printerSettings, setPrinterSettings] = useState<PrinterSettings>(DEFAULT_PRINTER);
  const [ticketToPrint, setTicketToPrint] = useState<Ticket | null>(null);
  const [mobileTicketModal, setMobileTicketModal] = useState<Ticket | null>(null);
  const [btPrintBusy, setBtPrintBusy] = useState(false);
  const [btPrintStatus, setBtPrintStatus] = useState<{type: 'ok' | 'err'; text: string} | null>(null);
  const [refreshSignal, setRefreshSignal] = useState(0);
  const [workspaceError, setWorkspaceError] = useState<string | null>(null);

  const loadWorkspaceData = useCallback(async (forceRefresh = false) => {
    setWorkspaceError(null);
    const [hResult, pResult, prResult, permResult] = await Promise.allSettled([
      api.getHierarchy(forceRefresh),
      api.getProductsLite(forceRefresh),
      api.getPrinterSettings(forceRefresh),
      api.getMyPermissions(forceRefresh),
    ]);

    const errors: string[] = [];

    if (hResult.status === 'fulfilled') {
      const hVal = hResult.value as {nodes?: HierarchyNode[]} | HierarchyNode[] | null;
      const nextNodes = Array.isArray(hVal)
        ? hVal
        : Array.isArray(hVal?.nodes)
        ? hVal.nodes
        : [];
      setNodes(nextNodes);
    } else {
      const msg = hResult.reason instanceof Error ? hResult.reason.message : String(hResult.reason);
      errors.push(`Jerarquía: ${msg}`);
    }

    if (pResult.status === 'fulfilled') {
      const pVal = pResult.value as {products?: LotteryProduct[]} | LotteryProduct[] | null;
      const rawProducts = Array.isArray(pVal)
        ? pVal
        : Array.isArray(pVal?.products)
        ? pVal.products
        : [];
      const activeOnly = rawProducts.filter((prod) => prod.active === 1);
      const nextProducts = hydrateProductsFromCache(activeOnly);
      setProducts(nextProducts);

      const productsNeedingImages = nextProducts.filter((prod) =>
        prod.animals?.some((a) => a.has_image && !a.image_url)
      );
      if (productsNeedingImages.length > 0) {
        void (async () => {
          for (const prod of productsNeedingImages) {
            try {
              const res = await api.getProductAnimals(prod.id);
              if (res && Array.isArray(res.animals)) {
                setCachedProductAnimals(prod.id, prod.code, res.animals);
                setProducts((prev) =>
                  prev.map((item) =>
                    item.id === prod.id ? {...item, animals: res.animals} : item
                  )
                );
              }
            } catch {
              // Keep lite animals if single product image fetch fails
            }
          }
        })();
      }
    } else {
      const msg = pResult.reason instanceof Error ? pResult.reason.message : String(pResult.reason);
      errors.push(`Productos: ${msg}`);
    }

    if (prResult.status === 'fulfilled' && prResult.value?.settings) {
      setPrinterSettings(prResult.value.settings);
    } else {
      setPrinterSettings(DEFAULT_PRINTER);
    }

    if (permResult.status === 'fulfilled' && permResult.value?.permissions) {
      setPermissions(permResult.value.permissions);
    } else {
      setPermissions(DEFAULT_EFFECTIVE_PERMISSIONS);
    }

    if (errors.length > 0) {
      setWorkspaceError(errors.join(' · '));
    }
  }, []);

  useEffect(() => {
    if (!currentUser) return;
    loadWorkspaceData().catch((err) => {
      setWorkspaceError(err instanceof Error ? err.message : 'Error cargando datos de taquilla.');
    });
  }, [currentUser, loadWorkspaceData]);

  const handleLogout = async () => {
    try {
      await api.logout();
    } catch {
      // Ignore network errors on logout
    }
    setAuthToken(null);
    clearApiStaticCache();
    setCurrentUser(null);
    setPermissions(DEFAULT_EFFECTIVE_PERMISSIONS);
    setNodes([]);
    setProducts([]);
    setWorkspaceError(null);
  };

  const runBluetoothPrint = useCallback(
    async (ticket: Ticket) => {
      setBtPrintBusy(true);
      setBtPrintStatus(null);
      try {
        const saved = getSavedBluetoothPrinter();
        await printTicketViaBluetooth(ticket, printerSettings);
        setBtPrintStatus({
          type: 'ok',
          text: `Impreso en ${saved?.name || saved?.address || 'impresora Bluetooth'}.`,
        });
      } catch (err) {
        setBtPrintStatus({
          type: 'err',
          text: err instanceof Error ? err.message : 'No se pudo imprimir por Bluetooth.',
        });
      } finally {
        setBtPrintBusy(false);
      }
    },
    [printerSettings]
  );

  const handlePrintTicket = useCallback(
    (ticket: Ticket) => {
      setTicketToPrint(ticket);
      const isMobileViewport = typeof window !== 'undefined' && window.innerWidth < 1024;
      if (isAndroidNative()) {
        setBtPrintStatus(null);
        setMobileTicketModal(ticket);
        const saved = getSavedBluetoothPrinter();
        if (saved?.address) {
          void runBluetoothPrint(ticket);
        } else {
          setBtPrintStatus({
            type: 'err',
            text: 'No hay impresora Bluetooth seleccionada. Puedes enviarlo por WhatsApp o configurar tu impresora en Ajustes.',
          });
        }
        return;
      }
      if (isMobileViewport) {
        setBtPrintStatus(null);
        setMobileTicketModal(ticket);
        return;
      }
      setTimeout(() => {
        window.print();
      }, 80);
    },
    [runBluetoothPrint]
  );

  const bumpRefresh = useCallback(async () => {
    setRefreshSignal((s) => s + 1);
  }, []);

  const syncWorkspaceData = useCallback(async () => {
    setRefreshSignal((s) => s + 1);
    await loadWorkspaceData(true);
  }, [loadWorkspaceData]);

  return (
    <>
      {currentUser && workspaceError && (
        <div
          role="alert"
          className="sticky top-0 z-50 flex flex-wrap items-center justify-between gap-3 border-b border-rose-500/40 bg-rose-950/95 px-4 py-2.5 text-xs text-rose-100 backdrop-blur-md"
        >
          <span className="font-medium">
            Error cargando datos desde Supabase: {workspaceError}
          </span>
          <div className="flex items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={() => loadWorkspaceData()}
              className="rounded border border-rose-300/40 bg-rose-500/25 px-2.5 py-1 font-semibold text-white hover:bg-rose-500/40"
            >
              Reintentar
            </button>
            <button
              type="button"
              onClick={() => setWorkspaceError(null)}
              className="rounded border border-white/15 bg-white/10 px-2 py-1 text-rose-200 hover:bg-white/20"
            >
              Cerrar
            </button>
          </div>
        </div>
      )}

      {!currentUser ? (
        <TaquillaLoginScreen
          onAuthenticated={setCurrentUser}
          onOpenInstallModal={() => setInstallModalOpen(true)}
        />
      ) : (
        <TaquillaWorkspace
          currentUser={currentUser}
          permissions={permissions}
          nodes={nodes}
          products={products}
          printerSettings={printerSettings}
          refreshSignal={refreshSignal}
          onPrinterSettingsChange={setPrinterSettings}
          onBumpRefresh={bumpRefresh}
          onSyncCatalog={syncWorkspaceData}
          onPrintTicket={handlePrintTicket}
          onOpenInstallModal={() => setInstallModalOpen(true)}
          onLogout={handleLogout}
        />
      )}

      <ThermalReceipt
        ticket={ticketToPrint}
        settings={printerSettings}
        products={products}
        isPrintMount
      />

      {mobileTicketModal && (
        <div
          role="dialog"
          aria-modal="true"
          className="fixed inset-0 z-50 flex items-end justify-center bg-black/75 p-3 backdrop-blur-xs sm:items-center"
        >
          <div className="flex max-h-[92vh] w-full max-w-md flex-col overflow-hidden rounded-2xl border border-white/15 bg-[#111827] shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 px-4 py-3">
              <div>
                <h3 className="font-display text-sm font-bold text-white">
                  Ticket {mobileTicketModal.serial}
                </h3>
                <p className="text-[11px] text-slate-400">
                  PIN: {mobileTicketModal.verification_code}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setMobileTicketModal(null)}
                className="rounded-lg border border-white/10 bg-white/5 p-1.5 text-slate-300 hover:text-white"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            {btPrintStatus && (
              <div
                className={`mx-4 mt-3 rounded-lg border px-3 py-2 text-xs font-medium ${
                  btPrintStatus.type === 'ok'
                    ? 'border-emerald-500/30 bg-emerald-500/15 text-emerald-200'
                    : 'border-amber-500/30 bg-amber-500/15 text-amber-200'
                }`}
              >
                {btPrintStatus.text}
              </div>
            )}

            <div className="flex-1 overflow-y-auto p-4">
              <ThermalReceipt
                ticket={mobileTicketModal}
                settings={printerSettings}
                products={products}
              />
            </div>

            <div className="grid grid-cols-2 gap-2 border-t border-white/10 bg-[#0d1320] p-3">
              <button
                type="button"
                disabled={btPrintBusy}
                onClick={() => {
                  if (isAndroidNative()) {
                    void runBluetoothPrint(mobileTicketModal);
                  } else {
                    setTicketToPrint(mobileTicketModal);
                    setTimeout(() => window.print(), 80);
                  }
                }}
                className="inline-flex min-h-[44px] items-center justify-center gap-1.5 rounded-lg border border-indigo-400/40 bg-indigo-600 px-3 py-2.5 text-xs font-bold text-white hover:bg-indigo-500 disabled:opacity-60"
              >
                <Printer className="h-4 w-4" />
                {isAndroidNative()
                  ? btPrintBusy
                    ? 'Imprimiendo...'
                    : 'Imprimir Bluetooth'
                  : 'Imprimir / PDF'}
              </button>
              <button
                type="button"
                onClick={() =>
                  void shareTicketViaWhatsApp(mobileTicketModal, printerSettings, 'whatsapp')
                }
                className="inline-flex items-center justify-center gap-1.5 rounded-lg border border-emerald-400/40 bg-emerald-600 px-3 py-2.5 text-xs font-bold text-white hover:bg-emerald-500"
              >
                <MessageCircle className="h-4 w-4" />
                WhatsApp
              </button>
              <button
                type="button"
                onClick={() =>
                  void shareTicketViaWhatsApp(mobileTicketModal, printerSettings, 'system')
                }
                className="inline-flex items-center justify-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.07] px-3 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12]"
              >
                <Share2 className="h-3.5 w-3.5" />
                Compartir...
              </button>
              <button
                type="button"
                onClick={() => setMobileTicketModal(null)}
                className="rounded-lg border border-white/15 bg-white/[0.05] px-3 py-2 text-xs font-semibold text-slate-300 hover:bg-white/[0.1]"
              >
                Cerrar
              </button>
            </div>
          </div>
        </div>
      )}

      <InstallTaquillaModal
        open={installModalOpen}
        onClose={() => setInstallModalOpen(false)}
      />

      <OfflineIndicator />
    </>
  );
}
