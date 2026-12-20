import React, {useCallback, useEffect, useMemo, useState} from 'react';
import {
  Award,
  BarChart3,
  ChevronDown,
  ChevronRight,
  Grid2x2,
  LogOut,
  Menu,
  Network,
  Ticket as TicketIcon,
  TrendingUp,
  Users,
  X,
} from 'lucide-react';
import {
  DEFAULT_EFFECTIVE_PERMISSIONS,
  ROLE_LABELS,
  type EffectivePermissions,
  type HierarchyNode,
  type LotteryProduct,
  type PrinterSettings,
  type Role,
  type Ticket,
} from '../shared/animalitos';
import {HierarchyPanel, type HierarchyLevelFilter} from './HierarchyPanel';
import {PremiacionPanel} from './PremiacionPanel';
import {ProductsPanel} from './ProductsPanel';
import {
  TicketsAndReportsPanel,
  type ReportCategorySection,
} from './TicketsAndReportsPanel';

type BancaView = 'jerarquia' | 'premiacion' | 'productos' | 'reportes';

const BANCA_VIEW_TITLES: Record<BancaView, string> = {
  jerarquia: 'Red Jerárquica (Bancas · Listeros · Agencias)',
  premiacion: 'Premiación y Resultados',
  productos: 'Catálogo de Productos',
  reportes: 'Reportes y Tickets',
};

const REPORT_SECTION_TITLES: Record<ReportCategorySection, string> = {
  ventas_general: 'Reportes Financieros · Reporte General de Ventas',
  ventas_productos: 'Reportes Financieros · Ventas por Productos',
  tickets: 'Reporte de Tickets (Vendidos · Premiados · Pendientes · Pagados · Anulados)',
  resultados: 'Reporte de Resultados por Sorteo',
};

const HIERARCHY_LEVEL_TITLES: Record<HierarchyLevelFilter, string> = {
  ALL: 'Red Jerárquica (Toda la Red)',
  SUPERBANCA: 'Red Jerárquica · Superbanca',
  BANCA: 'Red Jerárquica · Bancas',
  LISTERO: 'Red Jerárquica · Listeros',
  AGENCIA: 'Red Jerárquica · Agencias / Taquillas',
};

const isHierarchyLevelAllowedForRole = (
  level: HierarchyLevelFilter,
  role: Role
): boolean => {
  if (role === 'listero') {
    return level === 'ALL' || level === 'LISTERO' || level === 'AGENCIA';
  }
  if (role === 'banca') {
    return level === 'ALL' || level === 'BANCA' || level === 'LISTERO' || level === 'AGENCIA';
  }
  return true;
};

const HASH_TO_ROUTE: Record<
  string,
  {view: BancaView; section?: ReportCategorySection; levelFilter?: HierarchyLevelFilter}
> = {
  '#/jerarquia': {view: 'jerarquia', levelFilter: 'ALL'},
  '#/jerarquia/superbanca': {view: 'jerarquia', levelFilter: 'SUPERBANCA'},
  '#/jerarquia/banca': {view: 'jerarquia', levelFilter: 'BANCA'},
  '#/jerarquia/listero': {view: 'jerarquia', levelFilter: 'LISTERO'},
  '#/jerarquia/agencia': {view: 'jerarquia', levelFilter: 'AGENCIA'},
  '#/premiacion': {view: 'premiacion'},
  '#/productos': {view: 'productos'},
  '#/reportes': {view: 'reportes', section: 'ventas_general'},
  '#/reportes/ventas-general': {view: 'reportes', section: 'ventas_general'},
  '#/reportes/ventas-productos': {view: 'reportes', section: 'ventas_productos'},
  '#/reportes/tickets': {view: 'reportes', section: 'tickets'},
  '#/reportes/resultados': {view: 'reportes', section: 'resultados'},
};

const ROUTE_TO_HASH = (
  view: BancaView,
  section: ReportCategorySection,
  levelFilter: HierarchyLevelFilter = 'ALL'
): string => {
  if (view === 'jerarquia') {
    switch (levelFilter) {
      case 'SUPERBANCA':
        return '#/jerarquia/superbanca';
      case 'BANCA':
        return '#/jerarquia/banca';
      case 'LISTERO':
        return '#/jerarquia/listero';
      case 'AGENCIA':
        return '#/jerarquia/agencia';
      default:
        return '#/jerarquia';
    }
  }
  if (view !== 'reportes') return `#/${view}`;
  switch (section) {
    case 'ventas_productos':
      return '#/reportes/ventas-productos';
    case 'tickets':
      return '#/reportes/tickets';
    case 'resultados':
      return '#/reportes/resultados';
    default:
      return '#/reportes/ventas-general';
  }
};

interface BancaWorkspaceProps {
  currentUser: HierarchyNode;
  permissions?: EffectivePermissions;
  nodes: HierarchyNode[];
  products: LotteryProduct[];
  printerSettings: PrinterSettings;
  refreshSignal: number;
  onRefreshWorkspace: () => Promise<void>;
  onBumpRefresh: () => Promise<void>;
  onPrintTicket: (ticket: Ticket) => void;
  onLogout: () => void;
}

const EMPTY_NODES: HierarchyNode[] = [];
const EMPTY_PRODUCTS: LotteryProduct[] = [];

export const BancaWorkspace: React.FC<BancaWorkspaceProps> = ({
  currentUser,
  permissions = DEFAULT_EFFECTIVE_PERMISSIONS,
  nodes = EMPTY_NODES,
  products = EMPTY_PRODUCTS,
  printerSettings,
  refreshSignal,
  onRefreshWorkspace,
  onBumpRefresh,
  onPrintTicket,
  onLogout,
}) => {
  const canAccessPremiacion =
    permissions.mod_premiacion && !Boolean(currentUser.premiacion_bloqueada);
  const initialRoute = HASH_TO_ROUTE[window.location.hash];
  const sanitizeLevel = useCallback(
    (lvl?: HierarchyLevelFilter): HierarchyLevelFilter =>
      lvl && isHierarchyLevelAllowedForRole(lvl, currentUser.role) ? lvl : 'ALL',
    [currentUser.role]
  );

  const [activeView, setActiveView] = useState<BancaView>(() => {
    if (initialRoute?.view === 'premiacion' && !canAccessPremiacion) {
      return permissions.mod_jerarquia ? 'jerarquia' : permissions.mod_reportes ? 'reportes' : 'jerarquia';
    }
    return initialRoute?.view ?? 'jerarquia';
  });
  const [activeLevelFilter, setActiveLevelFilter] = useState<HierarchyLevelFilter>(() =>
    initialRoute?.levelFilter &&
    isHierarchyLevelAllowedForRole(initialRoute.levelFilter, currentUser.role)
      ? initialRoute.levelFilter
      : 'ALL'
  );
  const [hierarchyMenuOpen, setHierarchyMenuOpen] = useState<boolean>(
    (initialRoute?.view ?? 'jerarquia') === 'jerarquia'
  );
  const [reportSection, setReportSection] = useState<ReportCategorySection>(
    initialRoute?.section ?? 'ventas_general'
  );
  const [reportsMenuOpen, setReportsMenuOpen] = useState<boolean>(
    initialRoute?.view === 'reportes'
  );
  const [mobileNavOpen, setMobileNavOpen] = useState(false);

  useEffect(() => {
    if (!isHierarchyLevelAllowedForRole(activeLevelFilter, currentUser.role)) {
      setActiveLevelFilter('ALL');
      if (activeView === 'jerarquia' && window.location.hash !== '#/jerarquia') {
        window.location.hash = '#/jerarquia';
      }
    }
  }, [activeLevelFilter, activeView, currentUser.role]);

  const navigateToView = useCallback(
    (
      view: BancaView,
      section?: ReportCategorySection,
      levelFilter?: HierarchyLevelFilter
    ) => {
      const nextSection = section ?? reportSection;
      const nextLevel = sanitizeLevel(levelFilter ?? activeLevelFilter);
      setActiveView(view);
      if (view === 'jerarquia') {
        setActiveLevelFilter(nextLevel);
        setHierarchyMenuOpen(true);
      }
      if (view === 'reportes') {
        setReportSection(nextSection);
        setReportsMenuOpen(true);
      }
      const nextHash = ROUTE_TO_HASH(view, nextSection, nextLevel);
      if (window.location.hash !== nextHash) {
        window.location.hash = nextHash;
      }
      setMobileNavOpen(false);
    },
    [reportSection, activeLevelFilter, sanitizeLevel]
  );

  useEffect(() => {
    const onHashChange = () => {
      const parsed = HASH_TO_ROUTE[window.location.hash];
      if (!parsed) return;
      if (parsed.view === 'premiacion' && !canAccessPremiacion) {
        if (permissions.mod_jerarquia) {
          navigateToView('jerarquia', undefined, activeLevelFilter);
        } else if (permissions.mod_reportes) {
          navigateToView('reportes', 'ventas_general');
        }
        return;
      }
      setActiveView(parsed.view);
      if (parsed.view === 'jerarquia') {
        setActiveLevelFilter(sanitizeLevel(parsed.levelFilter));
        setHierarchyMenuOpen(true);
      }
      if (parsed.view === 'reportes' && parsed.section) {
        setReportSection(parsed.section);
        setReportsMenuOpen(true);
      }
    };
    if (!canAccessPremiacion && window.location.hash === '#/premiacion') {
      if (permissions.mod_jerarquia) {
        navigateToView('jerarquia', undefined, activeLevelFilter);
      } else if (permissions.mod_reportes) {
        navigateToView('reportes', 'ventas_general');
      }
    }
    window.addEventListener('hashchange', onHashChange);
    return () => window.removeEventListener('hashchange', onHashChange);
  }, [
    sanitizeLevel,
    canAccessPremiacion,
    permissions.mod_jerarquia,
    permissions.mod_reportes,
    activeLevelFilter,
    navigateToView,
  ]);

  const visibleTopItems = useMemo(() => {
    const items: {
      id: Exclude<BancaView, 'jerarquia' | 'reportes'>;
      label: string;
      icon: React.ReactNode;
      visible: boolean;
    }[] = [
      {
        id: 'premiacion',
        label: 'Premiación',
        icon: <Award className="h-4 w-4 shrink-0" />,
        visible: canAccessPremiacion,
      },
      {
        id: 'productos',
        label: 'Productos',
        icon: <Grid2x2 className="h-4 w-4 shrink-0" />,
        visible:
          permissions.mod_productos &&
          (currentUser.role === 'superbanca' || currentUser.role === 'banca'),
      },
    ];
    return items.filter((item) => item.visible);
  }, [canAccessPremiacion, permissions.mod_productos, currentUser.role]);
  const hasAnyVisibleModule =
    permissions.mod_jerarquia || visibleTopItems.length > 0 || permissions.mod_reportes;

  useEffect(() => {
    if (activeView === 'jerarquia') {
      if (!permissions.mod_jerarquia) {
        if (visibleTopItems.length > 0) {
          navigateToView(visibleTopItems[0].id);
        } else if (permissions.mod_reportes) {
          navigateToView('reportes', 'ventas_general');
        }
      }
      return;
    }
    if (activeView === 'reportes') {
      if (!permissions.mod_reportes) {
        if (permissions.mod_jerarquia) {
          navigateToView('jerarquia', undefined, activeLevelFilter);
        } else if (visibleTopItems.length > 0) {
          navigateToView(visibleTopItems[0].id);
        }
      }
      return;
    }
    if (!visibleTopItems.some((item) => item.id === activeView)) {
      if (permissions.mod_jerarquia) {
        navigateToView('jerarquia', undefined, activeLevelFilter);
      } else if (visibleTopItems.length > 0) {
        navigateToView(visibleTopItems[0].id);
      } else if (permissions.mod_reportes) {
        navigateToView('reportes', 'ventas_general');
      }
    }
  }, [
    visibleTopItems,
    permissions.mod_jerarquia,
    permissions.mod_reportes,
    activeView,
    activeLevelFilter,
    navigateToView,
  ]);

  const handleToggleHierarchyGroup = () => {
    if (activeView !== 'jerarquia') {
      navigateToView('jerarquia', undefined, activeLevelFilter);
    } else {
      setHierarchyMenuOpen((prev) => !prev);
    }
  };

  const handleToggleReportsGroup = () => {
    if (activeView !== 'reportes') {
      navigateToView('reportes', reportSection);
    } else {
      setReportsMenuOpen((prev) => !prev);
    }
  };

  const visibleHierarchyNodes =
    currentUser.role === 'banca' || currentUser.role === 'listero'
      ? nodes.filter((n) => {
          if (n.id === currentUser.id) return true;
          let curr = n.parent_id;
          const seen = new Set<number>();
          while (curr !== null && !seen.has(curr)) {
            if (curr === currentUser.id) return true;
            seen.add(curr);
            curr = nodes.find((x) => x.id === curr)?.parent_id ?? null;
          }
          return false;
        })
      : nodes;

  const hierarchySubmenuItems: {
    id: HierarchyLevelFilter;
    label: string;
    count: number;
  }[] = (
    [
      {id: 'ALL', label: 'Toda la Red', count: visibleHierarchyNodes.length},
      {
        id: 'SUPERBANCA',
        label: 'Superbanca',
        count: visibleHierarchyNodes.filter((n) => n.role === 'superbanca').length,
      },
      {
        id: 'BANCA',
        label: 'Bancas',
        count: visibleHierarchyNodes.filter((n) => n.role === 'banca').length,
      },
      {
        id: 'LISTERO',
        label: 'Listeros',
        count: visibleHierarchyNodes.filter((n) => n.role === 'listero').length,
      },
      {
        id: 'AGENCIA',
        label: 'Agencias / Taquillas',
        count: visibleHierarchyNodes.filter((n) => n.role === 'agencia').length,
      },
    ] as {id: HierarchyLevelFilter; label: string; count: number}[]
  ).filter((item) => isHierarchyLevelAllowedForRole(item.id, currentUser.role));

  const sidebarContent = (
    <div className="flex h-full flex-col border-r border-white/10 bg-[#101821]/90 backdrop-blur-xl text-slate-100">
      <div className="border-b border-white/10 px-5 py-5">
        <div className="flex items-center gap-3">
          <img
            src="/assets/aistudio/image_ddb9b366.png"
            alt="MHplay"
            className="h-10 w-10 shrink-0 rounded-lg border border-white/10 object-cover"
          />
          <div className="min-w-0">
            <div className="font-display text-lg font-extrabold tracking-tight text-white">
              MHplay
            </div>
            <div className="truncate text-xs text-slate-400">
              {currentUser.name} · {ROLE_LABELS[currentUser.role]}
            </div>
          </div>
        </div>
      </div>

      <nav className="flex-1 space-y-1.5 overflow-y-auto p-3">
        {/* Menú colapsable (Accordion) para Red Jerárquica por nivel */}
        {permissions.mod_jerarquia && (
          <div className="space-y-1">
            <button
              type="button"
              onClick={handleToggleHierarchyGroup}
              aria-expanded={hierarchyMenuOpen}
              className={`flex w-full items-center justify-between gap-2 rounded-lg px-3.5 py-2.5 text-left text-sm font-semibold transition-all whitespace-nowrap ${
                activeView === 'jerarquia'
                  ? 'btn-emerald text-white border border-emerald-400/30'
                  : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
              }`}
            >
              <span className="flex items-center gap-3 min-w-0">
                <Network className="h-4 w-4 shrink-0" />
                <span className="truncate">Red Jerárquica</span>
              </span>
              {hierarchyMenuOpen ? (
                <ChevronDown className="h-4 w-4 shrink-0 opacity-80" />
              ) : (
                <ChevronRight className="h-4 w-4 shrink-0 opacity-80" />
              )}
            </button>

            {hierarchyMenuOpen && (
              <div className="ml-4 space-y-0.5 border-l border-white/10 pl-2.5 pt-1 pb-1">
                {hierarchySubmenuItems.map((sub) => {
                  const isActiveSub =
                    activeView === 'jerarquia' && activeLevelFilter === sub.id;
                  return (
                    <button
                      key={sub.id}
                      type="button"
                      onClick={() => navigateToView('jerarquia', undefined, sub.id)}
                      className={`flex w-full items-center justify-between gap-2 rounded-md px-2.5 py-1.5 text-left text-xs font-medium transition-colors whitespace-nowrap ${
                        isActiveSub
                          ? 'bg-emerald-500/15 font-semibold text-emerald-300'
                          : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
                      }`}
                    >
                      <span className="flex items-center gap-2 min-w-0">
                        <Users className="h-3.5 w-3.5 shrink-0 opacity-80" />
                        <span className="truncate">{sub.label}</span>
                      </span>
                      <span className="font-mono text-[11px] opacity-75 tabular-nums">
                        {sub.count}
                      </span>
                    </button>
                  );
                })}
              </div>
            )}
          </div>
        )}

        {visibleTopItems.map((item) => {
          const active = activeView === item.id;
          return (
            <button
              key={item.id}
              type="button"
              onClick={() => navigateToView(item.id)}
              className={`flex w-full items-center gap-3 rounded-lg px-3.5 py-2.5 text-left text-sm font-semibold transition-all whitespace-nowrap ${
                active
                  ? 'btn-emerald text-white border border-emerald-400/30'
                  : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
              }`}
            >
              {item.icon}
              <span>{item.label}</span>
            </button>
          );
        })}

        {/* Menú colapsable (Accordion) para Reportes y Tickets */}
        {permissions.mod_reportes && (
          <div className="space-y-1">
            <button
              type="button"
              onClick={handleToggleReportsGroup}
              aria-expanded={reportsMenuOpen}
              className={`flex w-full items-center justify-between gap-2 rounded-lg px-3.5 py-2.5 text-left text-sm font-semibold transition-all whitespace-nowrap ${
                activeView === 'reportes'
                  ? 'btn-emerald text-white border border-emerald-400/30'
                  : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
              }`}
            >
              <span className="flex items-center gap-3 min-w-0">
                <BarChart3 className="h-4 w-4 shrink-0" />
                <span className="truncate">Reportes y Tickets</span>
              </span>
              {reportsMenuOpen ? (
                <ChevronDown className="h-4 w-4 shrink-0 opacity-80" />
              ) : (
                <ChevronRight className="h-4 w-4 shrink-0 opacity-80" />
              )}
            </button>

            {reportsMenuOpen && (
              <div className="ml-4 space-y-2 border-l border-white/10 pl-2.5 pt-1 pb-1">
                {/* Categoría 1: Reportes Financieros / Ventas */}
                <div className="space-y-0.5">
                  <div className="px-2 py-1 text-[11px] font-semibold text-slate-400">
                    Financieros / Ventas
                  </div>
                  <button
                    type="button"
                    onClick={() => navigateToView('reportes', 'ventas_general')}
                    className={`flex w-full items-center gap-2 rounded-md px-2.5 py-1.5 text-left text-xs font-medium transition-colors whitespace-nowrap ${
                      activeView === 'reportes' && reportSection === 'ventas_general'
                        ? 'bg-emerald-500/15 font-semibold text-emerald-300'
                        : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
                    }`}
                  >
                    <TrendingUp className="h-3.5 w-3.5 shrink-0" />
                    <span className="truncate">Reporte General de Ventas</span>
                  </button>
                  <button
                    type="button"
                    onClick={() => navigateToView('reportes', 'ventas_productos')}
                    className={`flex w-full items-center gap-2 rounded-md px-2.5 py-1.5 text-left text-xs font-medium transition-colors whitespace-nowrap ${
                      activeView === 'reportes' && reportSection === 'ventas_productos'
                        ? 'bg-emerald-500/15 font-semibold text-emerald-300'
                        : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
                    }`}
                  >
                    <Grid2x2 className="h-3.5 w-3.5 shrink-0" />
                    <span className="truncate">Ventas por Productos</span>
                  </button>
                </div>

                {/* Categoría 2: Reporte de Tickets */}
                <div className="space-y-0.5">
                  <div className="px-2 py-1 text-[11px] font-semibold text-slate-400">
                    Control de Jugadas
                  </div>
                  <button
                    type="button"
                    onClick={() => navigateToView('reportes', 'tickets')}
                    className={`flex w-full items-center gap-2 rounded-md px-2.5 py-1.5 text-left text-xs font-medium transition-colors whitespace-nowrap ${
                      activeView === 'reportes' && reportSection === 'tickets'
                        ? 'bg-emerald-500/15 font-semibold text-emerald-300'
                        : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
                    }`}
                  >
                    <TicketIcon className="h-3.5 w-3.5 shrink-0" />
                    <span className="truncate">Reporte de Tickets</span>
                  </button>
                </div>

                {/* Categoría 3: Reporte de Resultados */}
                <div className="space-y-0.5">
                  <div className="px-2 py-1 text-[11px] font-semibold text-slate-400">
                    Sorteos Oficiales
                  </div>
                  <button
                    type="button"
                    onClick={() => navigateToView('reportes', 'resultados')}
                    className={`flex w-full items-center gap-2 rounded-md px-2.5 py-1.5 text-left text-xs font-medium transition-colors whitespace-nowrap ${
                      activeView === 'reportes' && reportSection === 'resultados'
                        ? 'bg-emerald-500/15 font-semibold text-emerald-300'
                        : 'text-slate-300 hover:bg-white/[0.06] hover:text-white'
                    }`}
                  >
                    <Award className="h-3.5 w-3.5 shrink-0" />
                    <span className="truncate">Reporte de Resultados</span>
                  </button>
                </div>
              </div>
            )}
          </div>
        )}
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

  const safeActiveLevel = sanitizeLevel(activeLevelFilter);

  const headerTitle =
    activeView === 'reportes'
      ? REPORT_SECTION_TITLES[reportSection]
      : activeView === 'jerarquia'
      ? HIERARCHY_LEVEL_TITLES[safeActiveLevel]
      : BANCA_VIEW_TITLES[activeView];

  const workspaceBreadcrumb =
    currentUser.role === 'listero'
      ? 'Panel de Listero'
      : currentUser.role === 'superbanca'
      ? 'Panel de Superbanca'
      : 'Panel de Banca';

  return (
    <div className="flex min-h-screen text-slate-100">
      {/* Desktop Sidebar */}
      <aside className="hidden w-[272px] shrink-0 lg:block">
        <div className="sticky top-0 h-screen">{sidebarContent}</div>
      </aside>

      {/* Mobile Drawer */}
      {mobileNavOpen && (
        <div className="fixed inset-0 z-50 flex lg:hidden">
          <div className="w-[276px] bg-[#101821] shadow-2xl">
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

      {/* Main Administrative Content */}
      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-30 flex items-center justify-between gap-6 border-b border-white/10 bg-[#0d171d]/80 px-6 py-4 backdrop-blur-md">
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
              <span className="hidden text-slate-400 sm:inline">{workspaceBreadcrumb}</span>
              <span className="hidden text-slate-600 sm:inline">/</span>
              <h1 className="truncate font-display font-bold text-white">{headerTitle}</h1>
            </div>
          </div>

          <div className="flex items-center gap-3 shrink-0">
            <div className="text-xs font-medium text-slate-300 whitespace-nowrap">
              {currentUser.name} · <span className="font-mono text-emerald-300">{currentUser.code}</span>
            </div>
          </div>
        </header>

        <main className="mx-auto w-full max-w-[1440px] flex-1 p-5 lg:p-7">
          {!hasAnyVisibleModule ? (
            <div className="glass-surface rounded-xl border border-amber-400/25 p-8 text-center text-sm text-amber-200">
              Todos los módulos administrativos han sido restringidos temporalmente para este nivel.
            </div>
          ) : (
            <>
              {activeView === 'jerarquia' && permissions.mod_jerarquia && (
                <HierarchyPanel
                  nodes={nodes}
                  products={products}
                  currentUser={currentUser}
                  permissions={permissions}
                  activeLevelFilter={activeLevelFilter}
                  onLevelFilterChange={(lvl) => navigateToView('jerarquia', undefined, lvl)}
                  onRefresh={onRefreshWorkspace}
                />
              )}

              {activeView === 'premiacion' && canAccessPremiacion && (
                <PremiacionPanel
                  products={products}
                  userRole={currentUser.role}
                  canPublishOverride={permissions.act_publicar_resultados}
                  onDrawPublished={onBumpRefresh}
                />
              )}

              {activeView === 'productos' && permissions.mod_productos && (
                <ProductsPanel
                  products={products}
                  userRole={currentUser.role}
                  currentUserId={currentUser.id}
                  canManageOverride={permissions.act_gestionar_productos}
                  onRefresh={onRefreshWorkspace}
                />
              )}

              {activeView === 'reportes' && permissions.mod_reportes && (
                <TicketsAndReportsPanel
                  mode="banca"
                  currentUser={currentUser}
                  nodes={nodes}
                  section={reportSection}
                  onSectionChange={(sec) => navigateToView('reportes', sec)}
                  products={products}
                  permissions={permissions}
                  printerSettings={printerSettings}
                  onPrintTicket={onPrintTicket}
                  refreshSignal={refreshSignal}
                />
              )}
            </>
          )}
        </main>
      </div>
    </div>
  );
};
