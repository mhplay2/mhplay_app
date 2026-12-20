import React, {useCallback, useEffect, useMemo, useState} from 'react';
import {
  ArrowLeft,
  Award,
  Ban,
  BarChart3,
  Building2,
  CheckCircle2,
  ChevronRight,
  Download,
  Eye,
  Grid2x2,
  Landmark,
  Layers,
  Printer,
  RefreshCw,
  Search,
  Store,
  Ticket as TicketIcon,
  Users,
  X,
} from 'lucide-react';
import {api} from '../lib/api';
import {getCaracasCurrentTime, getCaracasTodayISO} from '../shared/resultsParser';
import {
  DEFAULT_EFFECTIVE_PERMISSIONS,
  ROLE_LABELS,
  STATUS_LABELS,
  formatDrawTime12h,
  formatMoney,
  getLocalTodayISO,
  getProductGameTypeCode,
  getProductGameTypeLabel,
  type DrawResult,
  type EffectivePermissions,
  type HierarchyNode,
  type HierarchyReportRow,
  type LotteryProduct,
  type PrinterSettings,
  type ProductReportRow,
  type Role,
  type SalesReportResponse,
  type Ticket,
  type TicketStatus,
} from '../shared/animalitos';
import {ThermalReceipt} from './ThermalReceipt';

export type ReportCategorySection =
  | 'ventas_general'
  | 'ventas_productos'
  | 'tickets'
  | 'resultados';

type TicketFilterTab = 'vendidos' | 'premiado' | 'pendiente' | 'pagado' | 'anulado';

interface TicketsAndReportsPanelProps {
  mode?: 'banca' | 'taquilla';
  currentUser?: HierarchyNode;
  nodes?: HierarchyNode[];
  section?: ReportCategorySection;
  onSectionChange?: (section: ReportCategorySection) => void;
  products?: LotteryProduct[];
  permissions?: EffectivePermissions;
  printerSettings: PrinterSettings;
  onPrintTicket: (ticket: Ticket) => void;
  refreshSignal: number;
}

const TICKETS_PAGE_SIZE = 100;

function clampIsoRangeMax7Days(fromIso: string, toIso: string): {from: string; to: string} {
  const safeTo = /^\d{4}-\d{2}-\d{2}$/.test(toIso) ? toIso : getLocalTodayISO();
  const safeFrom = /^\d{4}-\d{2}-\d{2}$/.test(fromIso) ? fromIso : safeTo;
  const normalizedFrom = safeFrom <= safeTo ? safeFrom : safeTo;
  const endMs = Date.parse(`${safeTo}T00:00:00Z`);
  const startMs = Date.parse(`${normalizedFrom}T00:00:00Z`);
  if (!Number.isFinite(endMs) || !Number.isFinite(startMs)) {
    return {from: safeTo, to: safeTo};
  }
  const minStartMs = endMs - 6 * 86_400_000;
  if (startMs < minStartMs) {
    return {from: new Date(minStartMs).toISOString().slice(0, 10), to: safeTo};
  }
  return {from: normalizedFrom, to: safeTo};
}

const STATUS_TEXT_COLOR: Record<TicketStatus, string> = {
  pendiente: 'text-amber-300 font-semibold',
  premiado: 'text-emerald-300 font-bold',
  pagado: 'text-sky-300 font-semibold',
  no_premiado: 'text-slate-400',
  anulado: 'text-rose-400 font-semibold',
};

const TICKET_STATUS_TABS: {id: TicketFilterTab; label: string}[] = [
  {id: 'vendidos', label: 'Tickets Vendidos'},
  {id: 'premiado', label: 'Tickets Premiados'},
  {id: 'pendiente', label: 'Tickets Pendientes'},
  {id: 'pagado', label: 'Tickets Pagados'},
  {id: 'anulado', label: 'Tickets Anulados'},
];

export const TicketsAndReportsPanel: React.FC<TicketsAndReportsPanelProps> = ({
  mode = 'banca',
  currentUser,
  nodes: propNodes,
  section,
  onSectionChange,
  products = [],
  permissions = DEFAULT_EFFECTIVE_PERMISSIONS,
  printerSettings,
  onPrintTicket,
  refreshSignal,
}) => {
  const [internalSection, setInternalSection] = useState<ReportCategorySection>(
    mode === 'taquilla' ? 'tickets' : 'ventas_general'
  );
  const activeSection = section ?? internalSection;

  const setActiveSection = (next: ReportCategorySection) => {
    if (onSectionChange) {
      onSectionChange(next);
    } else {
      setInternalSection(next);
    }
  };

  // Persistent Top Filters: Date range (max 7 days) + Cascading Hierarchy
  const [fromDate, setFromDate] = useState(getLocalTodayISO());
  const [toDate, setToDate] = useState(getLocalTodayISO());
  const [nodes, setNodes] = useState<HierarchyNode[]>(propNodes ?? []);
  const [reportLevelFilter, setReportLevelFilter] = useState<
    'all' | 'banca' | 'listero' | 'agencia'
  >('all');
  const [reportBancaId, setReportBancaId] = useState<string>('all');
  const [reportListeroId, setReportListeroId] = useState<string>('all');
  const [reportAgenciaId, setReportAgenciaId] = useState<string>('all');

  // Category 1 (Financial / Sales) state
  const [report, setReport] = useState<SalesReportResponse | null>(null);
  const [scopedSalesTickets, setScopedSalesTickets] = useState<Ticket[]>([]);
  const [productSearch, setProductSearch] = useState('');
  const [hasLoadedGeneral, setHasLoadedGeneral] = useState(false);
  const [hasLoadedProducts, setHasLoadedProducts] = useState(false);

  // Category 2 (Tickets) state
  const [ticketStatusTab, setTicketStatusTab] = useState<TicketFilterTab>('vendidos');
  const [ticketPage, setTicketPage] = useState(0);
  const [tickets, setTickets] = useState<Ticket[]>([]);
  const [hasLoadedTickets, setHasLoadedTickets] = useState(false);
  const [search, setSearch] = useState('');
  const [selectedTicket, setSelectedTicket] = useState<Ticket | null>(null);
  const [actionMsg, setActionMsg] = useState<string | null>(null);

  // Category 3 (Results) state
  const [draws, setDraws] = useState<DrawResult[]>([]);
  const [resultDate, setResultDate] = useState(getCaracasTodayISO());
  const [resultProductId, setResultProductId] = useState<string>('0');
  const [resultDrawTime, setResultDrawTime] = useState<string>('');
  const [resultSearch, setResultSearch] = useState('');

  const [loading, setLoading] = useState(false);

  useEffect(() => {
    if (propNodes !== undefined) {
      setNodes(propNodes);
      return;
    }
    api
      .getHierarchy()
      .then((res) => setNodes(res.nodes || []))
      .catch(() => {});
  }, [propNodes]);

  const isInSubtree = useCallback(
    (targetId: number, rootId: number): boolean => {
      if (targetId === rootId) return true;
      let curr = nodes.find((n) => n.id === targetId)?.parent_id ?? null;
      const visited = new Set<number>();
      while (curr !== null && !visited.has(curr)) {
        if (curr === rootId) return true;
        visited.add(curr);
        curr = nodes.find((n) => n.id === curr)?.parent_id ?? null;
      }
      return false;
    },
    [nodes]
  );

  const reportBancasOptions = useMemo(() => nodes.filter((n) => n.role === 'banca'), [nodes]);

  const reportListerosOptions = useMemo(() => {
    return nodes.filter((n) => {
      if (n.role !== 'listero') return false;
      if (reportBancaId === 'all') return true;
      return isInSubtree(n.id, Number(reportBancaId));
    });
  }, [nodes, reportBancaId, isInSubtree]);

  const reportAgenciasOptions = useMemo(() => {
    return nodes.filter((n) => {
      if (n.role !== 'agencia') return false;
      if (reportListeroId !== 'all') {
        return isInSubtree(n.id, Number(reportListeroId));
      }
      if (reportBancaId !== 'all') {
        return isInSubtree(n.id, Number(reportBancaId));
      }
      return true;
    });
  }, [nodes, reportBancaId, reportListeroId, isInSubtree]);

  const activeHierarchyRootId = useMemo<number | null>(() => {
    if (reportAgenciaId !== 'all') return Number(reportAgenciaId);
    if (reportListeroId !== 'all') return Number(reportListeroId);
    if (reportBancaId !== 'all') return Number(reportBancaId);
    return null;
  }, [reportAgenciaId, reportListeroId, reportBancaId]);

  const activeHierarchyLabel = useMemo(() => {
    if (activeHierarchyRootId === null) return 'Toda la red';
    const node = nodes.find((n) => n.id === activeHierarchyRootId);
    return node ? `${ROLE_LABELS[node.role]}: ${node.name}` : 'Filtro activo';
  }, [activeHierarchyRootId, nodes]);

  const ticketMatchesHierarchy = useCallback(
    (t: Ticket): boolean => {
      if (mode !== 'banca') return true;
      if (activeHierarchyRootId !== null) {
        return isInSubtree(t.agency_id, activeHierarchyRootId);
      }
      return true;
    },
    [mode, activeHierarchyRootId, isInSubtree]
  );

  const clearLoadedReports = useCallback(() => {
    setReport(null);
    setScopedSalesTickets([]);
    setHasLoadedGeneral(false);
    setHasLoadedProducts(false);
    setTickets([]);
    setHasLoadedTickets(false);
    setTicketPage(0);
  }, []);

  const clearLoadedTickets = useCallback(() => {
    setTickets([]);
    setHasLoadedTickets(false);
    setTicketPage(0);
  }, []);

  const loadData = useCallback(
    async (overrideTicketPage?: number) => {
      setLoading(true);
      try {
        const clamped = clampIsoRangeMax7Days(fromDate, toDate);
        if (activeSection === 'ventas_general' || activeSection === 'ventas_productos') {
          const needsScopedTickets =
            activeSection === 'ventas_productos' && activeHierarchyRootId !== null;
          const [repRes, tkRes] = await Promise.all([
            api.getReports(clamped.from, clamped.to),
            needsScopedTickets
              ? api.getTickets({status: 'vendidos', from: clamped.from, to: clamped.to, limit: 300})
              : Promise.resolve(null),
          ]);
          setReport(repRes);
          if (activeSection === 'ventas_general') {
            setHasLoadedGeneral(true);
          } else {
            setScopedSalesTickets(tkRes?.tickets || []);
            setHasLoadedProducts(true);
          }
        } else if (activeSection === 'tickets') {
          const targetPage =
            typeof overrideTicketPage === 'number' ? overrideTicketPage : ticketPage;
          const res = await api.getTickets({
            status: ticketStatusTab,
            from: clamped.from,
            to: clamped.to,
            search: search.trim() || undefined,
            limit: TICKETS_PAGE_SIZE,
            offset: targetPage * TICKETS_PAGE_SIZE,
          });
          setTicketPage(targetPage);
          setTickets(res.tickets || []);
          setHasLoadedTickets(true);
        } else if (activeSection === 'resultados') {
          const res = await api.getDraws({
            from: resultDate,
            to: resultDate,
            product_id: Number(resultProductId) || 0,
            limit: 250,
          });
          setDraws(res.draws || []);
        }
      } finally {
        setLoading(false);
      }
    },
    [
      activeSection,
      activeHierarchyRootId,
      fromDate,
      toDate,
      ticketStatusTab,
      ticketPage,
      search,
      resultProductId,
      resultDate,
    ]
  );

  // Solo consultar automáticamente la sección de resultados; los reportes de
  // ventas generales, ventas por productos y tickets se cargan al pulsar Actualizar.
  useEffect(() => {
    if (activeSection !== 'resultados') return;
    void loadData();
  }, [activeSection, resultDate, resultProductId, refreshSignal]);

  useEffect(() => {
    if (activeSection !== 'resultados') return;
    if (resultDate !== getCaracasTodayISO()) return;
    let cancelled = false;
    const POLL_MS = 300_000;
    const timer = window.setInterval(() => {
      if (typeof document !== 'undefined' && document.visibilityState === 'hidden') return;
      const hhmm = getCaracasCurrentTime();
      if (hhmm >= '00:30' && hhmm < '07:30') return;
      api
        .getDraws({
          from: resultDate,
          to: resultDate,
          product_id: Number(resultProductId) || 0,
          limit: 250,
        })
        .then((res) => {
          if (!cancelled) setDraws(res.draws || []);
        })
        .catch(() => {});
    }, POLL_MS);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [activeSection, resultDate, resultProductId]);

  const setPresetRange = (daysBack: number) => {
    const safeDaysBack = Math.min(Math.max(daysBack, 0), 6);
    const end = new Date();
    const start = new Date();
    start.setDate(end.getDate() - safeDaysBack);
    const fmt = (d: Date) =>
      `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    setTicketPage(0);
    clearLoadedReports();
    if (safeDaysBack === 1) {
      const y = fmt(start);
      setFromDate(y);
      setToDate(y);
    } else {
      setFromDate(fmt(start));
      setToDate(fmt(end));
    }
  };

  // Drill-down Hierarchy Navigation State for Sales Report
  const userRootNode = useMemo<HierarchyNode | null>(() => {
    if (currentUser) {
      const found = nodes.find((n) => n.id === currentUser.id);
      if (found) return found;
      return currentUser;
    }
    const top = nodes.find((n) => n.parent_id === null) || nodes[0] || null;
    return top;
  }, [currentUser, nodes]);

  const [drillPath, setDrillPath] = useState<HierarchyNode[]>([]);

  useEffect(() => {
    if (userRootNode) {
      setDrillPath((prev) => {
        if (prev.length === 0 || prev[0].id !== userRootNode.id) {
          return [userRootNode];
        }
        return prev;
      });
    }
  }, [userRootNode]);

  // Keep node references refreshed when nodes list is fetched/updated
  useEffect(() => {
    if (nodes.length > 0 && drillPath.length > 0) {
      const refreshed = drillPath.map((item) => nodes.find((n) => n.id === item.id) || item);
      const isDifferent = refreshed.some((item, i) => item !== drillPath[i]);
      if (isDifferent) {
        setDrillPath(refreshed);
      }
    }
  }, [nodes]);

  const currentDrillNode = useMemo<HierarchyNode | null>(() => {
    if (drillPath.length > 0) {
      return drillPath[drillPath.length - 1];
    }
    return userRootNode;
  }, [drillPath, userRootNode]);

  const currentLevelTargetRole = useMemo<Role | 'none'>(() => {
    if (!currentDrillNode) return 'none';
    const role = currentDrillNode.role;
    if (
      role === 'ROLE_MASTER_ADMIN' ||
      role === 'ROLE_SUPERBANCA_MAESTRA' ||
      role === 'superbanca'
    ) {
      return 'banca';
    }
    if (role === 'banca') {
      const hasListeros = nodes.some(
        (n) =>
          n.role === 'listero' &&
          (n.parent_id === currentDrillNode.id || isInSubtree(n.id, currentDrillNode.id))
      );
      return hasListeros ? 'listero' : 'agencia';
    }
    if (role === 'listero') {
      return 'agencia';
    }
    return 'none';
  }, [currentDrillNode, nodes, isInSubtree]);

  const currentLevelChildrenNodes = useMemo<HierarchyNode[]>(() => {
    if (!currentDrillNode) return [];

    if (currentLevelTargetRole === 'none') {
      return [currentDrillNode];
    }

    return nodes.filter((n) => {
      if (n.role !== currentLevelTargetRole) return false;
      return n.parent_id === currentDrillNode.id || isInSubtree(n.id, currentDrillNode.id);
    });
  }, [currentDrillNode, currentLevelTargetRole, nodes, isInSubtree]);

  const currentLevelReportRows = useMemo<HierarchyReportRow[]>(() => {
    if (!currentLevelChildrenNodes.length) return [];
    const map = new Map<number, HierarchyReportRow>();
    if (report?.by_node) {
      for (const r of report.by_node) {
        map.set(r.node_id, r);
      }
    }

    const rows: HierarchyReportRow[] = currentLevelChildrenNodes.map((node) => {
      const existing = map.get(node.id);
      if (existing) return existing;
      return {
        node_id: node.id,
        code: node.code,
        name: node.name,
        role: node.role,
        commission_pct: node.commission_pct ?? 0,
        razon_social: node.razon_social ?? null,
        rif: node.rif ?? null,
        direccion_fiscal: node.direccion_fiscal ?? null,
        telefono_contacto: node.telefono_contacto ?? null,
        tickets_sold: 0,
        tickets_pending: 0,
        tickets_won: 0,
        tickets_paid: 0,
        tickets_voided: 0,
        gross_sales: 0,
        commission_amount: 0,
        prizes_generated: 0,
        prizes_paid: 0,
        prizes_unpaid: 0,
        net_balance: 0,
      };
    });

    return rows.sort((a, b) => b.gross_sales - a.gross_sales || a.name.localeCompare(b.name));
  }, [currentLevelChildrenNodes, report]);

  const currentLevelSummary = useMemo(() => {
    return {
      tickets_sold: currentLevelReportRows.reduce((acc, r) => acc + r.tickets_sold, 0),
      tickets_pending: currentLevelReportRows.reduce((acc, r) => acc + r.tickets_pending, 0),
      tickets_won: currentLevelReportRows.reduce((acc, r) => acc + r.tickets_won, 0),
      tickets_paid: currentLevelReportRows.reduce((acc, r) => acc + r.tickets_paid, 0),
      tickets_voided: currentLevelReportRows.reduce((acc, r) => acc + r.tickets_voided, 0),
      gross_sales: currentLevelReportRows.reduce((acc, r) => acc + r.gross_sales, 0),
      total_commission: currentLevelReportRows.reduce((acc, r) => acc + r.commission_amount, 0),
      prizes_generated: currentLevelReportRows.reduce((acc, r) => acc + r.prizes_generated, 0),
      prizes_paid: currentLevelReportRows.reduce((acc, r) => acc + r.prizes_paid, 0),
      prizes_unpaid: currentLevelReportRows.reduce((acc, r) => acc + r.prizes_unpaid, 0),
      net_profit: currentLevelReportRows.reduce((acc, r) => acc + r.net_balance, 0),
    };
  }, [currentLevelReportRows]);

  const handleDrillDown = useCallback(
    (nodeId: number) => {
      const targetNode = nodes.find((n) => n.id === nodeId);
      if (!targetNode || targetNode.role === 'agencia') return;

      setDrillPath((prev) => {
        if (prev.some((p) => p.id === targetNode.id)) return prev;
        return [...prev, targetNode];
      });

      if (targetNode.role === 'banca') {
        setReportBancaId(String(targetNode.id));
        setReportListeroId('all');
        setReportAgenciaId('all');
      } else if (targetNode.role === 'listero') {
        setReportListeroId(String(targetNode.id));
        setReportAgenciaId('all');
      }
      clearLoadedReports();
    },
    [nodes, clearLoadedReports]
  );

  const handleNavigateBreadcrumb = useCallback(
    (index: number) => {
      setDrillPath((prev) => {
        if (index >= prev.length) return prev;
        const newPath = prev.slice(0, index + 1);
        const targetNode = newPath[newPath.length - 1];

        if (targetNode) {
          if (targetNode.role === 'banca') {
            setReportBancaId(String(targetNode.id));
            setReportListeroId('all');
            setReportAgenciaId('all');
          } else if (targetNode.role === 'listero') {
            setReportListeroId(String(targetNode.id));
            setReportAgenciaId('all');
          } else {
            setReportBancaId('all');
            setReportListeroId('all');
            setReportAgenciaId('all');
          }
        }

        return newPath;
      });
      clearLoadedReports();
    },
    [clearLoadedReports]
  );

  const handleGoBackOneLevel = useCallback(() => {
    if (drillPath.length <= 1) return;
    handleNavigateBreadcrumb(drillPath.length - 2);
  }, [drillPath.length, handleNavigateBreadcrumb]);

  const getRoleIcon = (role: Role) => {
    switch (role) {
      case 'ROLE_MASTER_ADMIN':
      case 'ROLE_SUPERBANCA_MAESTRA':
      case 'superbanca':
        return <Building2 className="h-4 w-4 text-emerald-400 shrink-0" />;
      case 'banca':
        return <Landmark className="h-4 w-4 text-sky-400 shrink-0" />;
      case 'listero':
        return <Users className="h-4 w-4 text-amber-400 shrink-0" />;
      case 'agencia':
        return <Store className="h-4 w-4 text-purple-400 shrink-0" />;
      default:
        return <Layers className="h-4 w-4 text-slate-400 shrink-0" />;
    }
  };

  const resetHierarchyFilters = () => {
    setReportLevelFilter('all');
    setReportBancaId('all');
    setReportListeroId('all');
    setReportAgenciaId('all');
    if (userRootNode) {
      setDrillPath([userRootNode]);
    }
    clearLoadedReports();
  };

  const filteredReport = useMemo(() => {
    if (!hasLoadedGeneral || !report) return null;
    return {
      ...report,
      summary: currentLevelSummary,
      by_node: currentLevelReportRows,
    };
  }, [hasLoadedGeneral, report, currentLevelSummary, currentLevelReportRows]);

  const productBreakdownRows = useMemo<ProductReportRow[]>(() => {
    let base: ProductReportRow[] = [];
    if (activeHierarchyRootId !== null) {
      const map = new Map<number, ProductReportRow>();
      for (const p of products) {
        map.set(p.id, {
          product_id: p.id,
          code: p.code,
          name: p.name,
          game_type_code: getProductGameTypeCode(p),
          game_type_name: getProductGameTypeLabel(p),
          plays_count: 0,
          gross_sales: 0,
          prizes_generated: 0,
          net_balance: 0,
        });
      }
      for (const t of scopedSalesTickets) {
        if (!ticketMatchesHierarchy(t)) continue;
        for (const item of t.items) {
          const matchedProd = products.find((p) => p.id === item.product_id);
          const existing = map.get(item.product_id) ?? {
            product_id: item.product_id,
            code: item.product_code,
            name: item.product_name,
            game_type_code:
              item.game_type_code ?? (matchedProd ? getProductGameTypeCode(matchedProd) : 'ANIMALITOS'),
            game_type_name:
              item.game_type_name ?? (matchedProd ? getProductGameTypeLabel(matchedProd) : 'Animalitos'),
            plays_count: 0,
            gross_sales: 0,
            prizes_generated: 0,
            net_balance: 0,
          };
          existing.plays_count += 1;
          existing.gross_sales += item.amount;
          existing.prizes_generated += item.prize_amount;
          existing.net_balance = existing.gross_sales - existing.prizes_generated;
          map.set(item.product_id, existing);
        }
      }
      base = Array.from(map.values()).sort((a, b) => b.gross_sales - a.gross_sales);
    } else {
      base = report?.by_product ?? [];
    }

    const q = productSearch.trim().toLowerCase();
    if (!q) return base;
    return base.filter(
      (p) =>
        p.name.toLowerCase().includes(q) ||
        p.code.toLowerCase().includes(q) ||
        (p.game_type_name || '').toLowerCase().includes(q)
    );
  }, [
    activeHierarchyRootId,
    products,
    scopedSalesTickets,
    ticketMatchesHierarchy,
    report,
    productSearch,
  ]);

  const productTotals = useMemo(() => {
    return productBreakdownRows.reduce(
      (acc, p) => {
        acc.plays += p.plays_count;
        acc.sales += p.gross_sales;
        acc.prizes += p.prizes_generated;
        acc.balance += p.net_balance;
        return acc;
      },
      {plays: 0, sales: 0, prizes: 0, balance: 0}
    );
  }, [productBreakdownRows]);

  const filteredTickets = useMemo(() => {
    return tickets.filter((t) => ticketMatchesHierarchy(t));
  }, [tickets, ticketMatchesHierarchy]);

  const availableDrawTimesForResults = useMemo(() => {
    const pid = Number(resultProductId);
    if (pid > 0) {
      return products.find((p) => p.id === pid)?.draw_times ?? [];
    }
    const set = new Set<string>();
    for (const p of products) {
      for (const t of p.draw_times) set.add(t);
    }
    return Array.from(set).sort();
  }, [products, resultProductId]);

  const filteredDraws = useMemo(() => {
    const q = resultSearch.trim().toLowerCase();
    const map = new Map<string, DrawResult>();
    const todayIso = getCaracasTodayISO();
    const currentTime = getCaracasCurrentTime();
    for (const d of draws) {
      if (d.draw_date !== resultDate) continue;
      if (resultDate === todayIso && d.draw_time > currentTime) continue;
      if (Number(resultProductId) > 0 && d.product_id !== Number(resultProductId)) continue;
      if (resultDrawTime && d.draw_time !== resultDrawTime) continue;

      // Validate against product's official schedule times
      const prod = products.find((p) => p.id === d.product_id);
      if (prod && prod.draw_times && prod.draw_times.length > 0) {
        if (!prod.draw_times.includes(d.draw_time)) continue;
      }

      if (q) {
        const hay = `${d.product_name} ${d.product_code} ${d.winning_number} ${d.winning_animal}`.toLowerCase();
        if (!hay.includes(q)) continue;
      }
      const key = `${d.product_id}-${d.draw_date}-${d.draw_time}`;
      if (!map.has(key)) {
        map.set(key, d);
      }
    }
    return Array.from(map.values());
  }, [draws, resultDate, resultProductId, resultDrawTime, resultSearch, products]);

  const groupedDraws = useMemo(() => {
    const map = new Map<string, { productName: string; productCode: string; draws: DrawResult[] }>();
    const sorted = [...filteredDraws].sort((a, b) => a.draw_time.localeCompare(b.draw_time));
    for (const d of sorted) {
      const key = `${d.product_id}-${d.product_name}`;
      if (!map.has(key)) {
        map.set(key, { productName: d.product_name, productCode: d.product_code, draws: [] });
      }
      map.get(key)!.draws.push(d);
    }
    return Array.from(map.values());
  }, [filteredDraws]);

  const handlePayTicket = async (ticket: Ticket) => {
    setActionMsg(null);
    try {
      const res = await api.payTicket(ticket.id);
      setSelectedTicket(res.ticket);
      setActionMsg(
        `Ticket ${ticket.serial} pagado por ${formatMoney(res.ticket.total_prize, res.ticket.currency)}.`
      );
      await loadData();
    } catch (err) {
      setActionMsg(err instanceof Error ? err.message : 'Error al pagar ticket.');
    }
  };

  const handleVoidTicket = async (ticket: Ticket) => {
    setActionMsg(null);
    try {
      const res = await api.voidTicket(ticket.id, 'Anulado desde reporte');
      setSelectedTicket(res.ticket);
      setActionMsg(`Ticket ${ticket.serial} anulado correctamente.`);
      await loadData();
    } catch (err) {
      setActionMsg(err instanceof Error ? err.message : 'No se pudo anular el ticket.');
    }
  };

  const csvCell = (val: string | number | null | undefined) => {
    const s = String(val ?? '');
    return `"${s.replace(/"/g, '""')}"`;
  };

  const exportCsvGeneral = () => {
    if (
      !hasLoadedGeneral ||
      !filteredReport ||
      filteredReport.by_node.length === 0 ||
      !permissions.rep_exportar_csv
    ) {
      return;
    }
    const headers = [
      'Codigo',
      'Nombre',
      'Nivel',
      'Razon_Social',
      'RIF',
      'Direccion_Fiscal',
      'Telefono_Contacto',
      'Comision_%',
      'Tickets_Vendidos',
      'Pendientes',
      'Premiados',
      'Pagados',
      'Ventas_Brutas',
      ...(permissions.rep_ver_comisiones ? ['Comision_Monto'] : []),
      'Premios_Generados',
      'Premios_Pagados',
      'Premios_Por_Pagar',
      ...(permissions.rep_ver_utilidad ? ['Balance_Neto'] : []),
    ];
    const rows = filteredReport.by_node.map((r) => [
      csvCell(r.code),
      csvCell(r.name),
      csvCell(ROLE_LABELS[r.role]),
      csvCell(r.razon_social || ''),
      csvCell(r.rif || ''),
      csvCell(r.direccion_fiscal || ''),
      csvCell(r.telefono_contacto || ''),
      r.commission_pct,
      r.tickets_sold,
      r.tickets_pending,
      r.tickets_won,
      r.tickets_paid,
      r.gross_sales.toFixed(2),
      ...(permissions.rep_ver_comisiones ? [r.commission_amount.toFixed(2)] : []),
      r.prizes_generated.toFixed(2),
      r.prizes_paid.toFixed(2),
      r.prizes_unpaid.toFixed(2),
      ...(permissions.rep_ver_utilidad ? [r.net_balance.toFixed(2)] : []),
    ]);
    const totalRow = [
      csvCell('TOTAL'),
      csvCell(`Consolidado (${filteredReport.by_node.length} registros)`),
      csvCell(''),
      csvCell(''),
      csvCell(''),
      csvCell(''),
      csvCell(''),
      '',
      filteredReport.summary.tickets_sold,
      filteredReport.summary.tickets_pending,
      filteredReport.summary.tickets_won,
      filteredReport.summary.tickets_paid,
      filteredReport.summary.gross_sales.toFixed(2),
      ...(permissions.rep_ver_comisiones ? [filteredReport.summary.total_commission.toFixed(2)] : []),
      filteredReport.summary.prizes_generated.toFixed(2),
      filteredReport.summary.prizes_paid.toFixed(2),
      filteredReport.summary.prizes_unpaid.toFixed(2),
      ...(permissions.rep_ver_utilidad ? [filteredReport.summary.net_profit.toFixed(2)] : []),
    ];
    const csv = [headers.join(','), ...rows.map((r) => r.join(',')), totalRow.join(',')].join('\n');
    const blob = new Blob([csv], {type: 'text/csv;charset=utf-8'});
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `reporte-ventas-general-${fromDate}-a-${toDate}.csv`;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
  };

  const handlePrintPdfReport = () => {
    if (!hasLoadedGeneral || !filteredReport || filteredReport.by_node.length === 0) return;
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

  const exportCsvProducts = () => {
    if (
      !hasLoadedProducts ||
      productBreakdownRows.length === 0 ||
      !permissions.rep_exportar_csv
    ) {
      return;
    }
    const headers = ['Codigo', 'Producto', 'Tipo_Juego', 'Jugadas', 'Total_Jugado', 'Premios', 'Saldo_Neto'];
    const rows = productBreakdownRows.map((p) => [
      p.code,
      `"${p.name.replace(/"/g, '""')}"`,
      `"${(p.game_type_name || 'Animalitos').replace(/"/g, '""')}"`,
      p.plays_count,
      p.gross_sales.toFixed(2),
      p.prizes_generated.toFixed(2),
      p.net_balance.toFixed(2),
    ]);
    const csv = [headers.join(','), ...rows.map((r) => r.join(','))].join('\n');
    const blob = new Blob([csv], {type: 'text/csv;charset=utf-8'});
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `ventas-por-productos-${fromDate}-a-${toDate}.csv`;
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    URL.revokeObjectURL(url);
  };

  const isFinancialCategory =
    activeSection === 'ventas_general' || activeSection === 'ventas_productos';
  const canExportGeneral =
    hasLoadedGeneral && Boolean(filteredReport) && (filteredReport?.by_node.length ?? 0) > 0 && !loading;
  const canExportProducts =
    hasLoadedProducts && productBreakdownRows.length > 0 && !loading;
  const isCurrentSectionPendingLoad =
    (activeSection === 'ventas_general' && !hasLoadedGeneral) ||
    (activeSection === 'ventas_productos' && !hasLoadedProducts) ||
    (activeSection === 'tickets' && !hasLoadedTickets);

  return (
    <div className="space-y-5">
      {/* Barra Superior Fija: Rango de Fechas + Selectores de Jerarquía en Cascada */}
      <div className="glass-surface space-y-3.5 rounded-xl border border-white/10 p-4">
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div>
            <h2 className="font-display text-xl font-bold text-white">
              {mode === 'taquilla'
                ? 'Mis Tickets y Reportes'
                : activeSection === 'ventas_general'
                ? 'Reportes Financieros · Reporte General de Ventas'
                : activeSection === 'ventas_productos'
                ? 'Reportes Financieros · Ventas por Productos'
                : activeSection === 'tickets'
                ? 'Reporte y Gestión de Tickets'
                : 'Reporte de Resultados por Sorteo'}
            </h2>
            <p className="mt-0.5 text-xs text-slate-400">
              Rango: {fromDate} a {toDate} · Alcance: {activeHierarchyLabel}
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <div className="inline-flex items-center gap-1 rounded-lg border border-white/10 bg-[#141e28] p-1">
              <button
                type="button"
                onClick={() => setPresetRange(0)}
                className="rounded-md px-2.5 py-1 text-xs font-semibold text-slate-300 transition-colors hover:bg-[#283645] hover:text-white whitespace-nowrap shrink-0"
              >
                Hoy
              </button>
              <button
                type="button"
                onClick={() => setPresetRange(1)}
                className="rounded-md px-2.5 py-1 text-xs font-semibold text-slate-300 transition-colors hover:bg-[#283645] hover:text-white whitespace-nowrap shrink-0"
              >
                Ayer
              </button>
              <button
                type="button"
                onClick={() => setPresetRange(6)}
                className="rounded-md px-2.5 py-1 text-xs font-semibold text-slate-300 transition-colors hover:bg-[#283645] hover:text-white whitespace-nowrap shrink-0"
              >
                7 días
              </button>
            </div>
            <input
              type="date"
              value={fromDate}
              onChange={(e) => {
                const clamped = clampIsoRangeMax7Days(e.target.value, toDate);
                setFromDate(clamped.from);
                setToDate(clamped.to);
                clearLoadedReports();
              }}
              className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
            />
            <span className="text-xs text-slate-400">a</span>
            <input
              type="date"
              value={toDate}
              onChange={(e) => {
                const clamped = clampIsoRangeMax7Days(fromDate, e.target.value);
                setFromDate(clamped.from);
                setToDate(clamped.to);
                clearLoadedReports();
              }}
              className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 font-mono text-xs text-white focus:border-emerald-400 focus:outline-none"
            />
            <button
              type="button"
              disabled={loading}
              onClick={() => void loadData()}
              className={`inline-flex items-center gap-1.5 rounded-lg border px-3 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 disabled:opacity-60 ${
                isCurrentSectionPendingLoad
                  ? 'btn-emerald border-emerald-400/40 text-white shadow-sm'
                  : 'border-white/15 bg-white/[0.06] text-slate-200 hover:bg-white/[0.12] hover:text-white'
              }`}
            >
              <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
              Actualizar
            </button>
          </div>
        </div>

        {/* Selectores de Jerarquía en Cascada (en modo banca) + Selector Rápido de las 3 Categorías */}
        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-white/10 pt-3">
          {mode === 'banca' ? (
            <div className="flex flex-wrap items-center gap-2">
              <select
                value={reportBancaId}
                onChange={(e) => {
                  const val = e.target.value;
                  setReportBancaId(val);
                  setReportListeroId('all');
                  setReportAgenciaId('all');
                  if (val === 'all') {
                    if (userRootNode) setDrillPath([userRootNode]);
                  } else {
                    const bNode = nodes.find((n) => n.id === Number(val));
                    if (bNode) {
                      setDrillPath(
                        userRootNode && userRootNode.id !== bNode.id
                          ? [userRootNode, bNode]
                          : [bNode]
                      );
                    }
                  }
                  clearLoadedReports();
                }}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="all">Todas las Bancas</option>
                {reportBancasOptions.map((b) => (
                  <option key={b.id} value={String(b.id)}>
                    Banca: {b.name} ({b.code})
                  </option>
                ))}
              </select>

              <select
                value={reportListeroId}
                onChange={(e) => {
                  const val = e.target.value;
                  setReportListeroId(val);
                  setReportAgenciaId('all');
                  if (val === 'all') {
                    if (reportBancaId !== 'all') {
                      const bNode = nodes.find((n) => n.id === Number(reportBancaId));
                      if (bNode) {
                        setDrillPath(
                          userRootNode && userRootNode.id !== bNode.id
                            ? [userRootNode, bNode]
                            : [bNode]
                        );
                      }
                    } else if (userRootNode) {
                      setDrillPath([userRootNode]);
                    }
                  } else {
                    const lNode = nodes.find((n) => n.id === Number(val));
                    if (lNode) {
                      const bNode = nodes.find((n) => n.id === lNode.parent_id);
                      const path: HierarchyNode[] = [];
                      if (
                        userRootNode &&
                        userRootNode.id !== lNode.id &&
                        (!bNode || userRootNode.id !== bNode.id)
                      ) {
                        path.push(userRootNode);
                      }
                      if (bNode && (!userRootNode || bNode.id !== userRootNode.id)) {
                        path.push(bNode);
                      }
                      path.push(lNode);
                      setDrillPath(path);
                    }
                  }
                  clearLoadedReports();
                }}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="all">Todos los Listeros</option>
                {reportListerosOptions.map((l) => (
                  <option key={l.id} value={String(l.id)}>
                    Listero: {l.name} ({l.code})
                  </option>
                ))}
              </select>

              <select
                value={reportAgenciaId}
                onChange={(e) => {
                  setReportAgenciaId(e.target.value);
                  clearLoadedReports();
                }}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="all">Todas las Agencias</option>
                {reportAgenciasOptions.map((a) => (
                  <option key={a.id} value={String(a.id)}>
                    Agencia: {a.name} ({a.code})
                  </option>
                ))}
              </select>

              {(reportBancaId !== 'all' ||
                reportListeroId !== 'all' ||
                reportAgenciaId !== 'all' ||
                reportLevelFilter !== 'all') && (
                <button
                  type="button"
                  onClick={resetHierarchyFilters}
                  className="rounded-lg border border-white/15 bg-white/[0.04] px-2.5 py-1.5 text-xs font-medium text-slate-300 hover:bg-white/[0.1] hover:text-white whitespace-nowrap shrink-0"
                >
                  Limpiar jerarquía
                </button>
              )}
            </div>
          ) : (
            <div className="text-xs font-medium text-slate-400">
              Categoría de Reporte
            </div>
          )}

          {/* Selector Rápido de las 3 Categorías */}
          <div className="flex flex-wrap items-center gap-1 rounded-lg border border-white/10 bg-[#141e28] p-1">
            <button
              type="button"
              onClick={() =>
                setActiveSection(
                  activeSection === 'ventas_productos' ? 'ventas_productos' : 'ventas_general'
                )
              }
              className={`inline-flex items-center gap-1.5 rounded-md px-3 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                isFinancialCategory
                  ? 'bg-emerald-600/85 text-white'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              <BarChart3 className="h-3.5 w-3.5" />
              Financieros / Ventas
            </button>
            <button
              type="button"
              onClick={() => setActiveSection('tickets')}
              className={`inline-flex items-center gap-1.5 rounded-md px-3 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                activeSection === 'tickets'
                  ? 'bg-emerald-600/85 text-white'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              <TicketIcon className="h-3.5 w-3.5" />
              Reporte de Tickets
            </button>
            <button
              type="button"
              onClick={() => setActiveSection('resultados')}
              className={`inline-flex items-center gap-1.5 rounded-md px-3 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                activeSection === 'resultados'
                  ? 'bg-emerald-600/85 text-white'
                  : 'text-slate-400 hover:text-white'
              }`}
            >
              <Award className="h-3.5 w-3.5" />
              Reporte de Resultados
            </button>
          </div>
        </div>
      </div>

      {actionMsg && (
        <div className="rounded-lg border border-emerald-400/35 bg-emerald-500/15 px-4 py-2.5 text-xs font-medium text-emerald-100">
          {actionMsg}
        </div>
      )}

      {/* ===================================================================== */}
      {/* CATEGORÍA 1: REPORTES FINANCIEROS / VENTAS                            */}
      {/* ===================================================================== */}
      {isFinancialCategory && (
        <div className="space-y-5">
          {/* Sub-vistas de Categoría 1 + Exportar CSV */}
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-white/10 pb-3">
            <div className="inline-flex items-center gap-1 rounded-lg border border-white/10 bg-[#141e28] p-1">
              <button
                type="button"
                onClick={() => setActiveSection('ventas_general')}
                className={`inline-flex items-center gap-1.5 rounded-md px-3 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                  activeSection === 'ventas_general'
                    ? 'bg-[#283645] text-white'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                <BarChart3 className="h-3.5 w-3.5" />
                {mode === 'taquilla' ? 'Cuadre de Caja' : 'Reporte General de Ventas'}
              </button>
              <button
                type="button"
                onClick={() => setActiveSection('ventas_productos')}
                className={`inline-flex items-center gap-1.5 rounded-md px-3 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                  activeSection === 'ventas_productos'
                    ? 'bg-[#283645] text-white'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                <Grid2x2 className="h-3.5 w-3.5" />
                Ventas por Productos
              </button>
            </div>

            {activeSection === 'ventas_general' && (
              <div className="flex flex-wrap items-center gap-2">
                <button
                  type="button"
                  disabled={!canExportGeneral}
                  onClick={handlePrintPdfReport}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-1.5 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] disabled:cursor-not-allowed disabled:opacity-45 disabled:hover:bg-white/[0.06] whitespace-nowrap shrink-0"
                >
                  <Printer className="h-3.5 w-3.5" />
                  Exportar PDF / Imprimir
                </button>
                {permissions.rep_exportar_csv && (
                  <button
                    type="button"
                    disabled={!canExportGeneral}
                    onClick={exportCsvGeneral}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-1.5 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] disabled:cursor-not-allowed disabled:opacity-45 disabled:hover:bg-white/[0.06] whitespace-nowrap shrink-0"
                  >
                    <Download className="h-3.5 w-3.5" />
                    Exportar CSV
                  </button>
                )}
              </div>
            )}

            {activeSection === 'ventas_productos' && (
              <div className="flex flex-wrap items-center gap-2">
                <div className="relative w-56">
                  <Search className="pointer-events-none absolute top-1/2 left-3 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
                  <input
                    type="text"
                    value={productSearch}
                    onChange={(e) => setProductSearch(e.target.value)}
                    placeholder="Filtrar producto o código..."
                    className="w-full rounded-lg border border-white/15 bg-[#0b131b] py-1.5 pr-3 pl-8 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
                  />
                </div>
                {permissions.rep_exportar_csv && (
                  <button
                    type="button"
                    disabled={!canExportProducts}
                    onClick={exportCsvProducts}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-1.5 text-xs font-semibold text-slate-100 transition-colors hover:bg-white/[0.12] disabled:cursor-not-allowed disabled:opacity-45 disabled:hover:bg-white/[0.06] whitespace-nowrap shrink-0"
                  >
                    <Download className="h-3.5 w-3.5" />
                    Exportar CSV
                  </button>
                )}
              </div>
            )}
          </div>

          {/* Sub-vista 1A: Reporte General de Ventas */}
          {activeSection === 'ventas_general' && !filteredReport && (
            <div className="glass-surface flex flex-col items-center justify-center rounded-xl border border-dashed border-white/15 px-6 py-14 text-center">
              <BarChart3 className="h-9 w-9 text-slate-500" />
              <h3 className="mt-3 font-display text-sm font-bold text-white">
                {loading
                  ? 'Consultando Reporte General de Ventas...'
                  : 'Seleccione el alcance y las fechas para consultar'}
              </h3>
              <p className="mt-1.5 max-w-md text-xs text-slate-400">
                {loading
                  ? 'Por favor espere mientras se obtienen los totales y consolidados.'
                  : 'Elija el alcance deseado (toda la red o una banca, listero o agencia específica) y el rango de fechas. Los indicadores, consolidados y tablas solo se consultarán y mostrarán al pulsar Actualizar.'}
              </p>
            </div>
          )}

          {activeSection === 'ventas_general' && filteredReport && (
            <div className="space-y-6">
              <div className="grid grid-cols-2 gap-4 lg:grid-cols-6">
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Ventas Brutas</div>
                  <div className="mt-1 font-mono text-lg font-bold text-white tabular-nums">
                    {formatMoney(filteredReport.summary.gross_sales)}
                  </div>
                  <div className="mt-1 text-[11px] text-slate-400 tabular-nums">
                    {filteredReport.summary.tickets_sold} tickets vendidos
                  </div>
                </div>
                {permissions.rep_ver_comisiones && (
                  <div className="kpi-glow rounded-xl border border-white/10 p-4">
                    <div className="text-xs text-slate-300">Comisiones</div>
                    <div className="mt-1 font-mono text-lg font-bold text-white tabular-nums">
                      {formatMoney(filteredReport.summary.total_commission)}
                    </div>
                    <div className="mt-1 text-[11px] text-slate-400">Comisión de red</div>
                  </div>
                )}
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Premios Generados</div>
                  <div className="mt-1 font-mono text-lg font-bold text-amber-300 tabular-nums">
                    {formatMoney(filteredReport.summary.prizes_generated)}
                  </div>
                  <div className="mt-1 text-[11px] text-slate-400 tabular-nums">
                    {filteredReport.summary.tickets_won} tickets ganadores
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Premios Pagados</div>
                  <div className="mt-1 font-mono text-lg font-bold text-white tabular-nums">
                    {formatMoney(filteredReport.summary.prizes_paid)}
                  </div>
                  <div className="mt-1 text-[11px] text-slate-400 tabular-nums">
                    {filteredReport.summary.tickets_paid} pagados
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Premios Por Pagar</div>
                  <div className="mt-1 font-mono text-lg font-bold text-rose-400 tabular-nums">
                    {formatMoney(filteredReport.summary.prizes_unpaid)}
                  </div>
                  <div className="mt-1 text-[11px] text-slate-400 tabular-nums">
                    {filteredReport.summary.tickets_pending} pendientes de sorteo
                  </div>
                </div>
                {permissions.rep_ver_utilidad && (
                  <div className="kpi-glow rounded-xl border border-white/10 p-4">
                    <div className="text-xs text-slate-300">Utilidad Neta</div>
                    <div
                      className={`mt-1 font-mono text-lg font-bold tabular-nums ${
                        filteredReport.summary.net_profit >= 0 ? 'text-emerald-300' : 'text-rose-400'
                      }`}
                    >
                      {formatMoney(filteredReport.summary.net_profit)}
                    </div>
                    <div className="mt-1 text-[11px] text-slate-400 tabular-nums">
                      {filteredReport.summary.tickets_voided} anulados
                    </div>
                  </div>
                )}
              </div>

              {mode === 'banca' && (
                <div className="space-y-3.5">
                  {/* Breadcrumb Navigation Bar for Hierarchical Drill-down */}
                  <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-white/10 bg-[#101720] px-4 py-3">
                    <div className="flex flex-wrap items-center gap-2">
                      {drillPath.length > 1 && (
                        <button
                          type="button"
                          onClick={handleGoBackOneLevel}
                          className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.08] px-3 py-1.5 text-xs font-semibold text-white transition-colors hover:bg-white/[0.15] hover:text-white"
                          title="Volver al nivel anterior"
                        >
                          <ArrowLeft className="h-3.5 w-3.5" />
                          <span>Volver</span>
                        </button>
                      )}

                      <nav aria-label="Ruta de jerarquía" className="flex flex-wrap items-center gap-1 text-xs">
                        {drillPath.map((node, index) => {
                          const isLast = index === drillPath.length - 1;
                          return (
                            <React.Fragment key={node.id}>
                              {index > 0 && (
                                <ChevronRight className="h-3.5 w-3.5 text-slate-500 shrink-0" />
                              )}
                              <button
                                type="button"
                                onClick={() => handleNavigateBreadcrumb(index)}
                                disabled={isLast}
                                className={`inline-flex items-center gap-1.5 rounded-md px-2.5 py-1 text-xs transition-colors ${
                                  isLast
                                    ? 'bg-emerald-500/15 text-emerald-300 font-semibold border border-emerald-500/30 cursor-default'
                                    : 'text-slate-300 hover:bg-white/10 hover:text-white font-medium'
                                }`}
                              >
                                {getRoleIcon(node.role)}
                                <span className="truncate max-w-[150px] sm:max-w-[200px]">{node.name}</span>
                                <span className="font-mono text-[10px] text-slate-400">({node.code})</span>
                              </button>
                            </React.Fragment>
                          );
                        })}
                      </nav>
                    </div>

                    <div className="flex items-center gap-2">
                      <span className="inline-flex items-center gap-1.5 rounded-md border border-white/10 bg-white/[0.04] px-2.5 py-1 text-xs text-slate-300">
                        <span className="text-slate-400">Nivel activo:</span>
                        <span className="font-semibold text-white">
                          {currentLevelTargetRole === 'banca'
                            ? 'Bancas'
                            : currentLevelTargetRole === 'listero'
                            ? 'Listeros'
                            : currentLevelTargetRole === 'agencia'
                            ? 'Agencias / Taquillas'
                            : 'Taquilla'}
                        </span>
                        <span className="font-mono text-emerald-400 font-bold">
                          ({filteredReport.by_node.length})
                        </span>
                      </span>
                    </div>
                  </div>

                  <div className="flex items-center justify-between">
                    <div>
                      <h3 className="font-display text-sm font-bold text-white">
                        {currentLevelTargetRole === 'banca'
                          ? 'Consolidado de Bancas'
                          : currentLevelTargetRole === 'listero'
                          ? `Consolidado de Listeros · ${currentDrillNode?.name || ''}`
                          : currentLevelTargetRole === 'agencia'
                          ? `Consolidado de Agencias y Taquillas · ${currentDrillNode?.name || ''}`
                          : `Consolidado de Ventas · ${currentDrillNode?.name || ''}`}
                      </h3>
                      <p className="text-[11px] text-slate-400">
                        {currentLevelTargetRole === 'banca'
                          ? 'Haga clic en una banca para ver sus listeros asociados.'
                          : currentLevelTargetRole === 'listero'
                          ? 'Haga clic en un listero para ver sus agencias y taquillas.'
                          : 'Nivel terminal de taquillas y puntos de venta.'}
                      </p>
                    </div>
                    <span className="font-mono text-xs text-slate-400 tabular-nums">
                      {filteredReport.by_node.length} {filteredReport.by_node.length === 1 ? 'cuenta' : 'cuentas'}
                    </span>
                  </div>

                  <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
                    <table className="w-full text-left text-xs">
                      <thead className="border-b border-white/10 bg-white/[0.04] font-semibold text-slate-300">
                        <tr>
                          <th className="px-4 py-3.5">Cuenta / Nivel</th>
                          <th className="px-4 py-3.5">Datos Fiscales</th>
                          <th className="px-4 py-3.5 text-right">Vendidos</th>
                          <th className="px-4 py-3.5 text-right">Pend.</th>
                          <th className="px-4 py-3.5 text-right">Prem.</th>
                          <th className="px-4 py-3.5 text-right">Pagados</th>
                          <th className="px-4 py-3.5 text-right">Venta Bruta</th>
                          {permissions.rep_ver_comisiones && (
                            <th className="px-4 py-3.5 text-right">Comisión</th>
                          )}
                          <th className="px-4 py-3.5 text-right">Premios</th>
                          {permissions.rep_ver_utilidad && (
                            <th className="px-4 py-3.5 text-right">Balance Neto</th>
                          )}
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-white/[0.08] font-mono tabular-nums">
                        {filteredReport.by_node.length === 0 ? (
                          <tr>
                            <td
                              colSpan={
                                8 +
                                (permissions.rep_ver_comisiones ? 1 : 0) +
                                (permissions.rep_ver_utilidad ? 1 : 0)
                              }
                              className="px-4 py-8 text-center font-sans text-slate-400"
                            >
                              No hay cuentas registradas en este nivel para la jerarquía seleccionada.
                            </td>
                          </tr>
                        ) : (
                          filteredReport.by_node.map((row) => {
                            const isDrillable = row.role === 'banca' || row.role === 'listero';
                            return (
                              <tr
                                key={row.node_id}
                                onClick={() => {
                                  if (isDrillable) handleDrillDown(row.node_id);
                                }}
                                className={`transition-colors ${
                                  isDrillable
                                    ? 'cursor-pointer hover:bg-emerald-500/[0.08] group'
                                    : 'hover:bg-white/[0.03]'
                                }`}
                              >
                                <td className="px-4 py-3.5 font-sans">
                                  <div className="flex items-center justify-between gap-3">
                                    <div className="flex items-center gap-2 min-w-0">
                                      {getRoleIcon(row.role)}
                                      <div className="min-w-0">
                                        <div
                                          className={`font-semibold text-white truncate ${
                                            isDrillable ? 'group-hover:text-emerald-300' : ''
                                          }`}
                                        >
                                          {row.name}
                                        </div>
                                        <div className="text-[11px] text-slate-400">
                                          {row.code} · {ROLE_LABELS[row.role]} ({row.commission_pct}%)
                                        </div>
                                      </div>
                                    </div>
                                    {isDrillable ? (
                                      <span className="inline-flex items-center gap-1 rounded-full border border-emerald-500/30 bg-emerald-500/10 px-2 py-0.5 text-[10px] font-semibold text-emerald-300 group-hover:bg-emerald-500/25 group-hover:border-emerald-400/60 shrink-0">
                                        {row.role === 'banca' ? 'Ver Listeros' : 'Ver Agencias'}
                                        <ChevronRight className="h-3 w-3" />
                                      </span>
                                    ) : (
                                      <span className="inline-flex items-center rounded-full border border-white/10 bg-white/[0.04] px-2 py-0.5 text-[10px] font-medium text-slate-400 shrink-0">
                                        Taquilla
                                      </span>
                                    )}
                                  </div>
                                </td>
                                <td className="px-4 py-3.5 font-sans text-xs">
                                  {row.razon_social || row.rif || row.telefono_contacto ? (
                                    <div className="space-y-0.5 max-w-[190px]">
                                      {row.razon_social && (
                                        <div className="truncate font-medium text-slate-200" title={row.razon_social}>
                                          {row.razon_social}
                                        </div>
                                      )}
                                      <div className="font-mono text-[11px] text-slate-400">
                                        {[row.rif ? `RIF: ${row.rif}` : null, row.telefono_contacto]
                                          .filter(Boolean)
                                          .join(' · ')}
                                      </div>
                                    </div>
                                  ) : (
                                    <span className="text-slate-500">—</span>
                                  )}
                                </td>
                                <td className="px-4 py-3.5 text-right text-slate-200">
                                  {row.tickets_sold}
                                </td>
                                <td className="px-4 py-3.5 text-right text-amber-300">
                                  {row.tickets_pending}
                                </td>
                                <td className="px-4 py-3.5 text-right text-emerald-300">
                                  {row.tickets_won}
                                </td>
                                <td className="px-4 py-3.5 text-right text-slate-200">
                                  {row.tickets_paid}
                                </td>
                                <td className="px-4 py-3.5 text-right font-semibold text-white">
                                  {formatMoney(row.gross_sales)}
                                </td>
                                {permissions.rep_ver_comisiones && (
                                  <td className="px-4 py-3.5 text-right text-slate-300">
                                    {formatMoney(row.commission_amount)}
                                  </td>
                                )}
                                <td className="px-4 py-3.5 text-right text-amber-300">
                                  {formatMoney(row.prizes_generated)}
                                </td>
                                {permissions.rep_ver_utilidad && (
                                  <td
                                    className={`px-4 py-3.5 text-right font-bold ${
                                      row.net_balance >= 0 ? 'text-emerald-300' : 'text-rose-400'
                                    }`}
                                  >
                                    {formatMoney(row.net_balance)}
                                  </td>
                                )}
                              </tr>
                            );
                          })
                        )}
                      </tbody>
                      {filteredReport.by_node.length > 0 && (
                        <tfoot className="border-t-2 border-white/20 bg-white/[0.05] font-mono font-bold tabular-nums text-white">
                          <tr>
                            <td colSpan={2} className="px-4 py-3.5 font-sans text-xs uppercase tracking-wider text-slate-300">
                              <div className="flex items-center gap-1.5">
                                <Layers className="h-4 w-4 text-emerald-400" />
                                <span>
                                  Total Consolidado ({filteredReport.by_node.length}{' '}
                                  {currentLevelTargetRole === 'banca'
                                    ? 'Bancas'
                                    : currentLevelTargetRole === 'listero'
                                    ? 'Listeros'
                                    : 'Agencias'}
                                  )
                                </span>
                              </div>
                            </td>
                            <td className="px-4 py-3.5 text-right text-slate-200">
                              {filteredReport.summary.tickets_sold}
                            </td>
                            <td className="px-4 py-3.5 text-right text-amber-300">
                              {filteredReport.summary.tickets_pending}
                            </td>
                            <td className="px-4 py-3.5 text-right text-emerald-300">
                              {filteredReport.summary.tickets_won}
                            </td>
                            <td className="px-4 py-3.5 text-right text-slate-200">
                              {filteredReport.summary.tickets_paid}
                            </td>
                            <td className="px-4 py-3.5 text-right text-white">
                              {formatMoney(filteredReport.summary.gross_sales)}
                            </td>
                            {permissions.rep_ver_comisiones && (
                              <td className="px-4 py-3.5 text-right text-slate-300">
                                {formatMoney(filteredReport.summary.total_commission)}
                              </td>
                            )}
                            <td className="px-4 py-3.5 text-right text-amber-300">
                              {formatMoney(filteredReport.summary.prizes_generated)}
                            </td>
                            {permissions.rep_ver_utilidad && (
                              <td
                                className={`px-4 py-3.5 text-right ${
                                  filteredReport.summary.net_profit >= 0
                                    ? 'text-emerald-300'
                                    : 'text-rose-400'
                                }`}
                              >
                                {formatMoney(filteredReport.summary.net_profit)}
                              </td>
                            )}
                          </tr>
                        </tfoot>
                      )}
                    </table>
                  </div>
                </div>
              )}

              {/* Área oculta en pantalla para Exportar PDF / Imprimir Reporte General con Datos Fiscales */}
              <div id="report-print-area" className="hidden">
                <div className="mb-4 border-b-2 border-slate-800 pb-3">
                  <h1 className="text-lg font-bold text-slate-900">
                    MHplay · Reporte General de Ventas y Estructura Fiscal
                  </h1>
                  <p className="text-xs text-slate-600">
                    Período: {fromDate} al {toDate} · Nivel:{' '}
                    {drillPath.length > 0 ? drillPath.map((n) => n.name).join(' > ') : activeHierarchyLabel}
                  </p>
                </div>

                <div className="mb-4 grid grid-cols-4 gap-2 border border-slate-300 p-2 text-xs">
                  <div>
                    <div className="text-slate-500">Ventas Brutas</div>
                    <div className="font-mono font-bold">{formatMoney(filteredReport.summary.gross_sales)}</div>
                  </div>
                  {permissions.rep_ver_comisiones && (
                    <div>
                      <div className="text-slate-500">Comisiones</div>
                      <div className="font-mono font-bold">{formatMoney(filteredReport.summary.total_commission)}</div>
                    </div>
                  )}
                  <div>
                    <div className="text-slate-500">Premios Generados</div>
                    <div className="font-mono font-bold">{formatMoney(filteredReport.summary.prizes_generated)}</div>
                  </div>
                  {permissions.rep_ver_utilidad && (
                    <div>
                      <div className="text-slate-500">Utilidad Neta</div>
                      <div className="font-mono font-bold">{formatMoney(filteredReport.summary.net_profit)}</div>
                    </div>
                  )}
                </div>

                <table className="w-full border-collapse text-left text-[10px]">
                  <thead>
                    <tr className="border-b border-slate-400 bg-slate-100">
                      <th className="p-1.5">Código / Nombre</th>
                      <th className="p-1.5">Nivel</th>
                      <th className="p-1.5">Razón Social / RIF / Dirección Fiscal</th>
                      <th className="p-1.5 text-right">Tickets</th>
                      <th className="p-1.5 text-right">Venta Bruta</th>
                      {permissions.rep_ver_comisiones && <th className="p-1.5 text-right">Comisión</th>}
                      <th className="p-1.5 text-right">Premios</th>
                      {permissions.rep_ver_utilidad && <th className="p-1.5 text-right">Balance Neto</th>}
                    </tr>
                  </thead>
                  <tbody>
                    {filteredReport.by_node.map((row) => (
                      <tr key={row.node_id} className="border-b border-slate-200">
                        <td className="p-1.5">
                          <div className="font-semibold">{row.name}</div>
                          <div className="font-mono text-[9px] text-slate-600">{row.code}</div>
                        </td>
                        <td className="p-1.5">{ROLE_LABELS[row.role]}</td>
                        <td className="p-1.5">
                          {row.razon_social || row.rif || row.direccion_fiscal || row.telefono_contacto ? (
                            <div>
                              {row.razon_social && <div className="font-semibold">{row.razon_social}</div>}
                              <div className="font-mono text-[9px]">
                                {[row.rif ? `RIF: ${row.rif}` : null, row.telefono_contacto]
                                  .filter(Boolean)
                                  .join(' · ')}
                              </div>
                              {row.direccion_fiscal && <div className="text-[9px]">{row.direccion_fiscal}</div>}
                            </div>
                          ) : (
                            '—'
                          )}
                        </td>
                        <td className="p-1.5 text-right font-mono">{row.tickets_sold}</td>
                        <td className="p-1.5 text-right font-mono">{formatMoney(row.gross_sales)}</td>
                        {permissions.rep_ver_comisiones && (
                          <td className="p-1.5 text-right font-mono">{formatMoney(row.commission_amount)}</td>
                        )}
                        <td className="p-1.5 text-right font-mono">{formatMoney(row.prizes_generated)}</td>
                        {permissions.rep_ver_utilidad && (
                          <td className="p-1.5 text-right font-mono font-bold">{formatMoney(row.net_balance)}</td>
                        )}
                      </tr>
                    ))}
                  </tbody>
                  {filteredReport.by_node.length > 0 && (
                    <tfoot className="border-t-2 border-slate-700 bg-slate-100 font-bold">
                      <tr>
                        <td colSpan={3} className="p-1.5 uppercase">
                          Total Consolidado ({filteredReport.by_node.length} registros)
                        </td>
                        <td className="p-1.5 text-right font-mono">{filteredReport.summary.tickets_sold}</td>
                        <td className="p-1.5 text-right font-mono">{formatMoney(filteredReport.summary.gross_sales)}</td>
                        {permissions.rep_ver_comisiones && (
                          <td className="p-1.5 text-right font-mono">{formatMoney(filteredReport.summary.total_commission)}</td>
                        )}
                        <td className="p-1.5 text-right font-mono">{formatMoney(filteredReport.summary.prizes_generated)}</td>
                        {permissions.rep_ver_utilidad && (
                          <td className="p-1.5 text-right font-mono">{formatMoney(filteredReport.summary.net_profit)}</td>
                        )}
                      </tr>
                    </tfoot>
                  )}
                </table>
              </div>
            </div>
          )}

          {/* Sub-vista 1B: Ventas por Productos */}
          {activeSection === 'ventas_productos' && !hasLoadedProducts && (
            <div className="glass-surface flex flex-col items-center justify-center rounded-xl border border-dashed border-white/15 px-6 py-14 text-center">
              <Grid2x2 className="h-9 w-9 text-slate-500" />
              <h3 className="mt-3 font-display text-sm font-bold text-white">
                {loading
                  ? 'Calculando ventas por producto...'
                  : 'Seleccione el alcance y las fechas para consultar'}
              </h3>
              <p className="mt-1.5 max-w-md text-xs text-slate-400">
                {loading
                  ? 'Por favor espere mientras se consolida el movimiento por producto y lotería.'
                  : 'Elija el alcance deseado (toda la red o una banca, listero o agencia específica) y el rango de fechas. Los indicadores y el desglose por producto solo se mostrarán al pulsar Actualizar.'}
              </p>
            </div>
          )}

          {activeSection === 'ventas_productos' && hasLoadedProducts && (
            <div className="space-y-5">
              <div className="grid grid-cols-2 gap-4 lg:grid-cols-4">
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Productos con Movimiento</div>
                  <div className="mt-1 font-mono text-lg font-bold text-white tabular-nums">
                    {productBreakdownRows.filter((p) => p.plays_count > 0).length} /{' '}
                    {productBreakdownRows.length}
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Total Jugadas</div>
                  <div className="mt-1 font-mono text-lg font-bold text-white tabular-nums">
                    {productTotals.plays}
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Total Apostado</div>
                  <div className="mt-1 font-mono text-lg font-bold text-white tabular-nums">
                    {formatMoney(productTotals.sales)}
                  </div>
                </div>
                <div className="kpi-glow rounded-xl border border-white/10 p-4">
                  <div className="text-xs text-slate-300">Saldo Neto Productos</div>
                  <div
                    className={`mt-1 font-mono text-lg font-bold tabular-nums ${
                      productTotals.balance >= 0 ? 'text-emerald-300' : 'text-rose-400'
                    }`}
                  >
                    {formatMoney(productTotals.balance)}
                  </div>
                </div>
              </div>

              <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
                <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
                  <h3 className="font-display text-sm font-bold text-white">
                    Desglose de Ventas y Premios por Lotería / Producto
                  </h3>
                  <span className="font-mono text-[11px] text-slate-400 tabular-nums">
                    {productBreakdownRows.length} productos
                  </span>
                </div>
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-white/10 bg-white/[0.04] font-semibold text-slate-300">
                    <tr>
                      <th className="px-4 py-3.5">Producto / Lotería</th>
                      <th className="px-4 py-3.5 text-right">Jugadas</th>
                      <th className="px-4 py-3.5 text-right">Total Jugado</th>
                      <th className="px-4 py-3.5 text-right">% Participación</th>
                      <th className="px-4 py-3.5 text-right">Premios Generados</th>
                      <th className="px-4 py-3.5 text-right">Saldo Producto</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/[0.08] font-mono tabular-nums">
                    {loading ? (
                      <tr>
                        <td colSpan={6} className="px-4 py-8 text-center font-sans text-slate-400">
                          Calculando ventas por producto...
                        </td>
                      </tr>
                    ) : productBreakdownRows.length === 0 ? (
                      <tr>
                        <td colSpan={6} className="px-4 py-8 text-center font-sans text-slate-400">
                          No hay productos registrados para los filtros aplicados.
                        </td>
                      </tr>
                    ) : (
                      productBreakdownRows.map((p) => {
                        const sharePct =
                          productTotals.sales > 0
                            ? (p.gross_sales / productTotals.sales) * 100
                            : 0;
                        return (
                          <tr key={p.product_id} className="transition-colors hover:bg-white/[0.03]">
                            <td className="px-4 py-3.5 font-sans font-semibold text-white">
                              <div className="flex flex-wrap items-center gap-1.5">
                                <span>{p.name}</span>
                                <span className="font-mono text-[11px] font-normal text-slate-400">
                                  ({p.code})
                                </span>
                                {(p.game_type_name || p.game_type_code) && (
                                  <span
                                    className={`rounded px-1.5 py-0.5 text-[10px] font-bold ${
                                      p.game_type_code === 'TRIPLETAS'
                                        ? 'bg-amber-500/20 text-amber-300'
                                        : p.game_type_code === 'TRIPLES'
                                        ? 'bg-indigo-500/20 text-indigo-300'
                                        : p.game_type_code === 'TERMINALES'
                                        ? 'bg-sky-500/20 text-sky-300'
                                        : 'bg-emerald-500/15 text-emerald-300'
                                    }`}
                                  >
                                    {p.game_type_name || p.game_type_code}
                                  </span>
                                )}
                              </div>
                            </td>
                            <td className="px-4 py-3.5 text-right text-slate-200">{p.plays_count}</td>
                            <td className="px-4 py-3.5 text-right font-semibold text-white">
                              {formatMoney(p.gross_sales)}
                            </td>
                            <td className="px-4 py-3.5 text-right text-slate-300">
                              {sharePct.toFixed(1)}%
                            </td>
                            <td className="px-4 py-3.5 text-right text-amber-300">
                              {formatMoney(p.prizes_generated)}
                            </td>
                            <td
                              className={`px-4 py-3.5 text-right font-bold ${
                                p.net_balance >= 0 ? 'text-emerald-300' : 'text-rose-400'
                              }`}
                            >
                              {formatMoney(p.net_balance)}
                            </td>
                          </tr>
                        );
                      })
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          )}
        </div>
      )}

      {/* ===================================================================== */}
      {/* CATEGORÍA 2: REPORTE DE TICKETS                                       */}
      {/* ===================================================================== */}
      {activeSection === 'tickets' && (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-white/10 pb-3">
            <div className="flex flex-wrap items-center gap-1 rounded-lg border border-white/10 bg-[#141e28] p-1">
              {TICKET_STATUS_TABS.map((tab) => (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => {
                    setTicketStatusTab(tab.id);
                    clearLoadedTickets();
                  }}
                  className={`rounded-md px-3 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap shrink-0 ${
                    ticketStatusTab === tab.id
                      ? 'bg-[#283645] text-white shadow-xs'
                      : 'text-slate-400 hover:text-white'
                  }`}
                >
                  {tab.label}
                </button>
              ))}
            </div>

            <div className="relative w-full sm:w-64">
              <Search className="pointer-events-none absolute top-1/2 left-3 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
              <input
                type="text"
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value);
                  clearLoadedTickets();
                }}
                placeholder="Buscar serial, PIN o agencia..."
                className="w-full rounded-lg border border-white/15 bg-[#0b131b] py-1.5 pr-3 pl-8 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
              />
            </div>
          </div>

          {!hasLoadedTickets ? (
            <div className="glass-surface flex flex-col items-center justify-center rounded-xl border border-dashed border-white/15 px-6 py-14 text-center">
              <TicketIcon className="h-9 w-9 text-slate-500" />
              <h3 className="mt-3 font-display text-sm font-bold text-white">
                {loading
                  ? 'Consultando tickets...'
                  : 'Seleccione el alcance, estado y fechas para consultar'}
              </h3>
              <p className="mt-1.5 max-w-md text-xs text-slate-400">
                {loading
                  ? 'Por favor espere mientras se obtienen los tickets del período seleccionado.'
                  : 'Elija el alcance deseado (toda la red o una banca, listero o agencia específica), el estado del ticket y el rango de fechas. La tabla de tickets solo se consultará y mostrará al pulsar Actualizar.'}
              </p>
            </div>
          ) : (
            <>
              <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-white/10 bg-white/[0.04] font-semibold text-slate-300">
                    <tr>
                      <th className="px-4 py-3.5">Serial / PIN</th>
                      <th className="px-4 py-3.5">Fecha / Agencia</th>
                      <th className="px-4 py-3.5">Resumen Jugadas</th>
                      <th className="px-4 py-3.5 text-right">Apostado</th>
                      <th className="px-4 py-3.5 text-right">Premio</th>
                      <th className="px-4 py-3.5">Estado</th>
                      <th className="px-4 py-3.5 text-right">Acciones</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/[0.08]">
                    {loading ? (
                      <tr>
                        <td colSpan={7} className="px-4 py-8 text-center text-slate-400">
                          Consultando tickets...
                        </td>
                      </tr>
                    ) : filteredTickets.length === 0 ? (
                      <tr>
                        <td colSpan={7} className="px-4 py-10 text-center text-sm text-slate-400">
                          No se encontraron tickets en esta categoría para las fechas y jerarquía seleccionadas.
                        </td>
                      </tr>
                    ) : (
                      filteredTickets.map((t) => (
                        <tr key={t.id} className="transition-colors hover:bg-white/[0.03]">
                          <td className="px-4 py-3.5 font-mono tabular-nums">
                            <div className="font-bold text-white">{t.serial}</div>
                            <div className="text-[11px] text-slate-400">PIN {t.verification_code}</div>
                          </td>
                          <td className="px-4 py-3.5">
                            <div className="font-semibold text-white">{t.agency_name}</div>
                            <div className="font-mono text-[11px] text-slate-400 tabular-nums">
                              {t.created_at.slice(0, 16)}
                            </div>
                          </td>
                          <td className="max-w-xs px-4 py-3.5 text-slate-300">
                            <div className="space-y-0.5">
                              <div className="truncate font-medium">
                                {t.items.length} jugada{t.items.length === 1 ? '' : 's'}:{' '}
                                {t.items
                                  .slice(0, 3)
                                  .map((i) => {
                                    const isMulti =
                                      (Array.isArray(i.selections) && i.selections.length > 1) ||
                                      i.game_type_code === 'TRIPLETAS';
                                    const prefix = isMulti ? `[${i.game_type_code || 'COMB'}] ` : '';
                                    return `${prefix}${i.product_code} #${i.animal_number} (${formatDrawTime12h(
                                      i.draw_time
                                    )})`;
                                  })
                                  .join(', ')}
                                {t.items.length > 3 ? ` +${t.items.length - 3}` : ''}
                              </div>
                              {t.items.some((i) => Array.isArray(i.selections) && i.selections.length > 1) && (
                                <div className="flex flex-wrap gap-1">
                                  {t.items
                                    .filter((i) => Array.isArray(i.selections) && i.selections.length > 1)
                                    .slice(0, 2)
                                    .map((i) => (
                                      <span
                                        key={i.id}
                                        className="inline-flex items-center gap-1 rounded bg-amber-500/15 px-1.5 py-0.5 font-mono text-[10px] text-amber-200"
                                      >
                                        TRIPLETA #{i.animal_number}
                                        {Array.isArray(i.hits) && i.hits.length > 0 && (
                                          <span className="text-emerald-300">
                                            ({i.hits.length}/{i.selections?.length})
                                          </span>
                                        )}
                                      </span>
                                    ))}
                                </div>
                              )}
                            </div>
                          </td>
                          <td className="px-4 py-3.5 text-right font-mono font-semibold text-white tabular-nums">
                            {formatMoney(t.total_amount, t.currency)}
                          </td>
                          <td className="px-4 py-3.5 text-right font-mono font-bold text-emerald-300 tabular-nums">
                            {t.total_prize > 0 ? formatMoney(t.total_prize, t.currency) : '—'}
                          </td>
                          <td className={`px-4 py-3.5 ${STATUS_TEXT_COLOR[t.status]}`}>
                            <div>{STATUS_LABELS[t.status]}</div>
                            {t.paid_at && (
                              <div className="font-mono text-[10px] font-normal text-slate-400">
                                {t.paid_at.slice(0, 16)}
                              </div>
                            )}
                          </td>
                          <td className="px-4 py-3.5 text-right">
                            <div className="inline-flex items-center gap-1.5">
                              <button
                                type="button"
                                onClick={() => setSelectedTicket(t)}
                                className="inline-flex items-center gap-1 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 font-medium text-slate-200 transition-colors hover:bg-white/[0.12] hover:text-white whitespace-nowrap shrink-0"
                              >
                                <Eye className="h-3.5 w-3.5" />
                                Ver
                              </button>
                              <button
                                type="button"
                                onClick={() => onPrintTicket(t)}
                                className="inline-flex items-center gap-1 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 font-medium text-slate-200 transition-colors hover:bg-white/[0.12] hover:text-white whitespace-nowrap shrink-0"
                              >
                                <Printer className="h-3.5 w-3.5" />
                                Imprimir
                              </button>
                              {t.status === 'premiado' && permissions.act_pagar_ticket && (
                                <button
                                  type="button"
                                  onClick={() => handlePayTicket(t)}
                                  className="btn-emerald inline-flex items-center gap-1 rounded-md border border-emerald-400/30 px-2.5 py-1 font-semibold text-white whitespace-nowrap shrink-0"
                                >
                                  <CheckCircle2 className="h-3.5 w-3.5" />
                                  Pagar
                                </button>
                              )}
                            </div>
                          </td>
                        </tr>
                      ))
                    )}
                  </tbody>
                </table>
              </div>

              <div className="flex flex-wrap items-center justify-between gap-2 text-xs text-slate-400">
                <span className="font-mono tabular-nums">
                  Página {ticketPage + 1} · {filteredTickets.length} ticket(s) mostrados (máx. {TICKETS_PAGE_SIZE} por página)
                </span>
                <div className="inline-flex items-center gap-2">
                  <button
                    type="button"
                    disabled={loading || ticketPage === 0}
                    onClick={() => void loadData(Math.max(0, ticketPage - 1))}
                    className="rounded-lg border border-white/15 bg-white/[0.05] px-3 py-1.5 font-semibold text-slate-200 transition-colors hover:bg-white/[0.1] disabled:cursor-not-allowed disabled:opacity-40"
                  >
                    Anterior
                  </button>
                  <button
                    type="button"
                    disabled={loading || tickets.length < TICKETS_PAGE_SIZE}
                    onClick={() => void loadData(ticketPage + 1)}
                    className="rounded-lg border border-white/15 bg-white/[0.05] px-3 py-1.5 font-semibold text-slate-200 transition-colors hover:bg-white/[0.1] disabled:cursor-not-allowed disabled:opacity-40"
                  >
                    Siguiente
                  </button>
                </div>
              </div>
            </>
          )}
        </div>
      )}

      {/* ===================================================================== */}
      {/* CATEGORÍA 3: REPORTE DE RESULTADOS                                    */}
      {/* ===================================================================== */}
      {activeSection === 'resultados' && (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3 border-b border-white/10 pb-3">
            <div className="flex flex-wrap items-center gap-2">
              <input
                type="date"
                value={resultDate}
                onChange={(e) => setResultDate(e.target.value)}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              />

              <select
                value={resultProductId}
                onChange={(e) => {
                  setResultProductId(e.target.value);
                  setResultDrawTime('');
                }}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="0">Todos los Productos</option>
                {products.map((p) => (
                  <option key={p.id} value={String(p.id)}>
                    {p.name} ({p.code})
                  </option>
                ))}
              </select>

              <select
                value={resultDrawTime}
                onChange={(e) => setResultDrawTime(e.target.value)}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="">Todos los Horarios</option>
                {availableDrawTimesForResults.map((t) => (
                  <option key={t} value={t}>
                    {formatDrawTime12h(t)} ({t})
                  </option>
                ))}
              </select>

              <button
                type="button"
                onClick={() => loadData()}
                className="btn-emerald inline-flex items-center gap-1.5 rounded-lg px-4 py-1.5 text-xs font-semibold text-white shadow-md"
              >
                <Search className="h-3.5 w-3.5" />
                Buscar
              </button>
            </div>

            <div className="relative w-full sm:w-64">
              <Search className="pointer-events-none absolute top-1/2 left-3 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
              <input
                type="text"
                value={resultSearch}
                onChange={(e) => setResultSearch(e.target.value)}
                placeholder="Buscar número o animalito..."
                className="w-full rounded-lg border border-white/15 bg-[#0b131b] py-1.5 pr-3 pl-8 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
              />
            </div>
          </div>

          <div className="glass-surface overflow-hidden rounded-xl border border-white/10">
            <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.03] px-4 py-3">
              <h3 className="font-display text-sm font-bold text-white">
                Resultados Ganadores para el {resultDate}
              </h3>
              <span className="font-mono text-[11px] text-slate-400 tabular-nums">
                {filteredDraws.length} sorteos
              </span>
            </div>

            {loading ? (
              <div className="px-4 py-12 text-center text-xs text-slate-400">
                Consultando resultados oficiales del día...
              </div>
            ) : groupedDraws.length === 0 ? (
              <div className="px-4 py-12 text-center text-sm text-slate-400">
                No hay resultados ganadores publicados para la fecha {resultDate} y filtros seleccionados.
              </div>
            ) : (
              <div className="divide-y divide-white/10">
                {groupedDraws.map((group) => (
                  <div key={group.productName} className="bg-[#080e14]">
                    <div className="flex items-center justify-between bg-white/[0.05] px-4 py-2.5 text-xs font-bold text-white tracking-wide">
                      <span>{group.productName} ({group.productCode})</span>
                      <span className="font-mono text-[11px] text-slate-400">{group.draws.length} sorteos</span>
                    </div>
                    <table className="w-full text-left text-xs">
                      <thead className="border-b border-white/10 bg-white/[0.02] text-[11px] font-semibold text-slate-400">
                        <tr>
                          <th className="px-4 py-2.5 w-1/3">Horario</th>
                          <th className="px-4 py-2.5 w-2/3">Número / Animalito Ganador</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-white/[0.06]">
                        {group.draws.map((d) => (
                          <tr key={d.id} className="transition-colors hover:bg-white/[0.03]">
                            <td className="px-4 py-3 font-mono text-slate-300 tabular-nums whitespace-nowrap">
                              {formatDrawTime12h(d.draw_time)} <span className="text-[10px] text-slate-500">({d.draw_time})</span>
                            </td>
                            <td className="px-4 py-3 font-mono text-sm font-bold text-emerald-300 tabular-nums">
                              #{d.winning_number} {d.winning_animal}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>
      )}

      {/* Ticket Detail & Thermal Receipt Modal */}
      {selectedTicket && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-xs">
          <div className="glass-surface max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 pb-3">
              <div>
                <h3 className="font-display text-base font-bold text-white">
                  Detalle de Ticket ·{' '}
                  <span className="font-mono text-emerald-300">{selectedTicket.serial}</span>
                </h3>
                <p className="text-xs text-slate-400">
                  {selectedTicket.agency_name} · {STATUS_LABELS[selectedTicket.status]}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setSelectedTicket(null)}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <div className="mt-5 grid grid-cols-1 gap-6 md:grid-cols-2">
              <div className="space-y-3">
                <div className="text-xs font-semibold text-slate-300">Jugadas registradas</div>
                <div className="divide-y divide-white/[0.08] rounded-lg border border-white/10 bg-[#0b131b]">
                  {selectedTicket.items.map((item) => {
                    const isMulti =
                      (Array.isArray(item.selections) && item.selections.length > 1) ||
                      item.game_type_code === 'TRIPLETAS';
                    const hitsSet = new Set(item.hits || []);
                    return (
                      <div
                        key={item.id}
                        className="flex items-start justify-between gap-2 px-3 py-2 text-xs"
                      >
                        <div className="min-w-0">
                          <div className="flex flex-wrap items-center gap-1.5 font-semibold text-white">
                            {item.game_type_code && item.game_type_code !== 'ANIMALITOS' && (
                              <span className="rounded bg-amber-500/20 px-1.5 py-0.5 font-mono text-[10px] font-bold text-amber-300">
                                {item.game_type_name || item.game_type_code}
                              </span>
                            )}
                            <span>
                              #{item.animal_number} {!isMulti && item.animal_name}
                            </span>
                            {item.is_winner === 1 && (
                              <span className="font-bold text-emerald-400">GANADOR</span>
                            )}
                          </div>
                          {isMulti && (
                            <div className="mt-1 flex flex-wrap items-center gap-1">
                              {(item.selections || []).map((sel) => (
                                <span
                                  key={sel}
                                  className={`rounded border px-1.5 py-0.5 font-mono text-[10px] font-bold ${
                                    hitsSet.has(sel)
                                      ? 'border-emerald-400/50 bg-emerald-500/20 text-emerald-200'
                                      : 'border-white/15 bg-white/[0.05] text-slate-300'
                                  }`}
                                >
                                  #{sel}
                                  {hitsSet.has(sel) ? ' ✓' : ''}
                                </span>
                              ))}
                              <span className="text-[10px] text-slate-400">
                                ({hitsSet.size}/{item.selections?.length ?? 3} aciertos)
                              </span>
                            </div>
                          )}
                          <div className="mt-0.5 text-[11px] text-slate-400">
                            {item.product_name} · {formatDrawTime12h(item.draw_time)} ·{' '}
                            {item.draw_date}
                            {isMulti && ' · Vigencia: 11 sorteos consecutivos'}
                          </div>
                        </div>
                        <div className="shrink-0 text-right font-mono tabular-nums">
                          <div className="font-semibold text-white">
                            {formatMoney(item.amount, selectedTicket.currency)}
                          </div>
                          {item.prize_amount > 0 && (
                            <div className="text-[11px] font-bold text-emerald-300">
                              +{formatMoney(item.prize_amount, selectedTicket.currency)}
                            </div>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>

                <div className="flex flex-wrap gap-2 pt-2">
                  <button
                    type="button"
                    onClick={() => onPrintTicket(selectedTicket)}
                    className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.08] px-3.5 py-2 text-xs font-semibold text-white hover:bg-white/[0.15]"
                  >
                    <Printer className="h-3.5 w-3.5" />
                    Reimprimir ({printerSettings.paper_width})
                  </button>
                  {selectedTicket.status === 'premiado' && permissions.act_pagar_ticket && (
                    <button
                      type="button"
                      onClick={() => handlePayTicket(selectedTicket)}
                      className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-3.5 py-2 text-xs font-semibold text-white"
                    >
                      <CheckCircle2 className="h-3.5 w-3.5" />
                      Confirmar Pago de Premio
                    </button>
                  )}
                  {selectedTicket.status === 'pendiente' && permissions.act_anular_ticket && (
                    <button
                      type="button"
                      onClick={() => handleVoidTicket(selectedTicket)}
                      className="inline-flex items-center gap-1.5 rounded-lg border border-rose-400/35 bg-rose-500/10 px-3.5 py-2 text-xs font-semibold text-rose-200 hover:bg-rose-500/20"
                    >
                      <Ban className="h-3.5 w-3.5" />
                      Anular Ticket
                    </button>
                  )}
                </div>
              </div>

              <div className="rounded-lg border border-white/10 bg-[#0b131b] p-4">
                <ThermalReceipt
                  ticket={selectedTicket}
                  settings={printerSettings}
                  products={products}
                />
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
