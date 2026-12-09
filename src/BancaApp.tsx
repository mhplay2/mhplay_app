import {useCallback, useEffect, useRef, useState} from 'react';
import {BancaLoginScreen} from './components/BancaLoginScreen';
import {BancaWorkspace} from './components/BancaWorkspace';
import {MasterAdminWorkspace} from './components/MasterAdminWorkspace';
import {SuperbancaMaestraWorkspace} from './components/SuperbancaMaestraWorkspace';
import {ThermalReceipt} from './components/ThermalReceipt';
import {api, clearApiStaticCache, SchemaNotMigratedError, setAuthToken} from './lib/api';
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
  header_title: 'MHPLAY',
  header_subtitle: 'Panel Administrativo',
  footer_note: 'Copia de control administrativo.',
  auto_print: 0,
  show_qr: 1,
  copies: 1,
};

export default function BancaApp() {
  const [booting, setBooting] = useState(true);
  const [needsSetup, setNeedsSetup] = useState(false);
  const [schemaMissing, setSchemaMissing] = useState(false);
  const [currentUser, setCurrentUser] = useState<HierarchyNode | null>(null);
  const [permissions, setPermissions] = useState<EffectivePermissions>(
    DEFAULT_EFFECTIVE_PERMISSIONS
  );

  const [nodes, setNodes] = useState<HierarchyNode[]>([]);
  const [products, setProducts] = useState<LotteryProduct[]>([]);
  const [printerSettings, setPrinterSettings] = useState<PrinterSettings>(DEFAULT_PRINTER);
  const [ticketToPrint, setTicketToPrint] = useState<Ticket | null>(null);
  const [refreshSignal, setRefreshSignal] = useState(0);
  const [workspaceError, setWorkspaceError] = useState<string | null>(null);
  const workspaceInFlightRef = useRef<Promise<void> | null>(null);

  const checkAuthStatus = useCallback(() => {
    setBooting(true);
    api
      .getAuthStatus()
      .then((res) => {
        setNeedsSetup(res.needsSetup);
        setSchemaMissing(false);
      })
      .catch((err) => {
        if (err instanceof SchemaNotMigratedError) {
          setSchemaMissing(true);
        }
      })
      .finally(() => setBooting(false));
  }, []);

  useEffect(() => {
    checkAuthStatus();
  }, [checkAuthStatus]);

  const loadWorkspaceData = useCallback(async (forceRefresh = false) => {
    if (!forceRefresh && workspaceInFlightRef.current) {
      return workspaceInFlightRef.current;
    }

    const run = (async () => {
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
        errors.push(`Red Jerárquica: ${msg}`);
      }

      if (pResult.status === 'fulfilled') {
        const pVal = pResult.value as {products?: LotteryProduct[]} | LotteryProduct[] | null;
        const nextProducts = Array.isArray(pVal)
          ? pVal
          : Array.isArray(pVal?.products)
          ? pVal.products
          : [];
        setProducts(nextProducts);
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
    })();

    workspaceInFlightRef.current = run;
    try {
      await run;
    } finally {
      if (workspaceInFlightRef.current === run) {
        workspaceInFlightRef.current = null;
      }
    }
  }, []);

  useEffect(() => {
    if (!currentUser) return;
    if (currentUser.role === 'ROLE_SUPERBANCA_MAESTRA') return;
    loadWorkspaceData().catch((err) => {
      setWorkspaceError(err instanceof Error ? err.message : 'Error cargando datos del panel.');
    });
  }, [currentUser, loadWorkspaceData]);

  const handleAuthenticated = (user: HierarchyNode) => {
    setNeedsSetup(false);
    setSchemaMissing(false);
    setWorkspaceError(null);
    setCurrentUser(user);
  };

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

  const handlePrintTicket = useCallback((ticket: Ticket) => {
    setTicketToPrint(ticket);
    setTimeout(() => {
      window.print();
    }, 80);
  }, []);

  const bumpRefresh = useCallback(async () => {
    setRefreshSignal((s) => s + 1);
  }, []);

  if (booting) {
    return (
      <div className="flex min-h-screen items-center justify-center text-sm text-slate-300">
        Conectando con Supabase MHplay...
      </div>
    );
  }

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
        <BancaLoginScreen
          needsSetup={needsSetup}
          schemaMissing={schemaMissing}
          onRetryStatus={checkAuthStatus}
          onAuthenticated={handleAuthenticated}
        />
      ) : currentUser.role === 'ROLE_MASTER_ADMIN' ? (
        <MasterAdminWorkspace
          currentUser={currentUser}
          nodes={nodes}
          products={products}
          onRefreshWorkspace={() => loadWorkspaceData(true)}
          onLogout={handleLogout}
        />
      ) : currentUser.role === 'ROLE_SUPERBANCA_MAESTRA' ? (
        <SuperbancaMaestraWorkspace
          currentUser={currentUser}
          onLogout={handleLogout}
        />
      ) : (
        <BancaWorkspace
          currentUser={currentUser}
          permissions={permissions}
          nodes={nodes}
          products={products}
          printerSettings={printerSettings}
          refreshSignal={refreshSignal}
          onRefreshWorkspace={() => loadWorkspaceData(true)}
          onBumpRefresh={bumpRefresh}
          onPrintTicket={handlePrintTicket}
          onLogout={handleLogout}
        />
      )}

      <ThermalReceipt
        ticket={ticketToPrint}
        settings={printerSettings}
        products={products}
        isPrintMount
      />
    </>
  );
}
