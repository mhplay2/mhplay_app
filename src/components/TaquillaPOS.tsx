import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {
  Ban,
  Check,
  CheckCircle2,
  ChevronDown,
  ChevronRight,
  CopyPlus,
  MessageCircle,
  Plus,
  Printer,
  RefreshCw,
  RotateCcw,
  Search,
  Trash2,
  Trophy,
  X,
} from 'lucide-react';
import {api} from '../lib/api';
import {shareTicketViaWhatsApp} from '../lib/mobileBridge';
import {
  DEFAULT_EFFECTIVE_PERMISSIONS,
  EXTENDED_77_ANIMALITOS,
  STANDARD_38_ANIMALITOS,
  STATUS_LABELS,
  TRIPLETA_DRAW_WINDOW,
  formatDrawTime12h,
  formatMoney,
  formatPlayCombination,
  getProductGameTypeCode,
  getProductGameTypeLabel,
  getRequiredSelections,
  getTripletaDrawWindow,
  isTerminalProduct,
  isTripleProduct,
  isTripletaProduct,
  normalizeTokenByFormat,
  sortCombinationTokens,
  type AnimalitoEntry,
  type DrawResult,
  type EffectivePermissions,
  type HierarchyNode,
  type LotteryProduct,
  type PrinterSettings,
  type Ticket,
  type TopeJugada,
} from '../shared/animalitos';
import {getCaracasCurrentTime, getCaracasTodayISO} from '../shared/resultsParser';

interface DraftPlay {
  key: string;
  product_id: number;
  product_name: string;
  product_code: string;
  game_type_code?: string;
  game_type_name?: string;
  selections?: string[];
  draw_date: string;
  draw_time: string;
  animal_number: string;
  animal_name: string;
  amount: number;
  payout_multiplier: number;
  currency: string;
}

interface DrawOption {
  key: string; // `${product.id}__${draw_time}`
  product: LotteryProduct;
  draw_time: string;
  period: 'M' | 'T' | 'N';
  closed: boolean;
}

interface TaquillaPOSProps {
  currentUser: HierarchyNode;
  permissions?: EffectivePermissions;
  nodes: HierarchyNode[];
  products: LotteryProduct[];
  printerSettings: PrinterSettings;
  onPrintTicket: (ticket: Ticket) => void;
  onTicketSold: () => Promise<void>;
  onSyncCatalog?: () => Promise<void>;
  onOpenResultsTab?: () => void;
}

type CenterMode = 'animalitos' | 'triples' | 'terminales' | 'tripleta' | 'otros';
type TripleSpecialMode = '' | 'serie' | 'permuta' | 'punta_cola' | 'barrida' | 'terminales' | 'extremo';
type QuickModalMode = 'resultados' | 'anula' | 'pagar' | 'traer' | null;

const TERMINAL_100_ENTRIES: AnimalitoEntry[] = Array.from({length: 100}, (_, i) => {
  const num = String(i).padStart(2, '0');
  return {number: num, name: `Terminal ${num}`};
});

function getTimePeriod(time24: string): 'M' | 'T' | 'N' {
  const hour = Number.parseInt(time24.split(':')[0] ?? '12', 10);
  if (hour < 12) return 'M';
  if (hour < 18) return 'T';
  return 'N';
}

function parseTimeToMinutes(timeStr: string): number | null {
  const clean = timeStr.trim().toUpperCase();
  const match = /^(\d{1,2}):(\d{2})(?:\s*(AM|PM))?$/.exec(clean);
  if (!match) return null;
  let h = Number.parseInt(match[1], 10);
  const m = Number.parseInt(match[2], 10);
  const ampm = match[3];
  if (ampm === 'PM' && h < 12) h += 12;
  if (ampm === 'AM' && h === 12) h = 0;
  if (!Number.isFinite(h) || !Number.isFinite(m) || h < 0 || h > 23 || m < 0 || m > 59) {
    return null;
  }
  return h * 60 + m;
}

export const TaquillaPOS: React.FC<TaquillaPOSProps> = ({
  currentUser,
  permissions = DEFAULT_EFFECTIVE_PERMISSIONS,
  nodes,
  products,
  printerSettings,
  onPrintTicket,
  onTicketSold,
  onSyncCatalog,
  onOpenResultsTab,
}) => {
  const canSellDollars = permissions.act_vender_dolares !== false;
  const agencies = useMemo(() => {
    const ags = nodes.filter((n) => n.role === 'agencia' && n.active === 1);
    return ags.length > 0 ? ags : [currentUser];
  }, [nodes, currentUser]);

  const [selectedAgencyId, setSelectedAgencyId] = useState<number>(
    currentUser.role === 'agencia' ? currentUser.id : agencies[0]?.id ?? currentUser.id
  );
  const [bancaAllowedIds, setBancaAllowedIds] = useState<Set<number> | null>(null);
  const [clockTick, setClockTick] = useState<number>(() => Date.now());

  const selectedBancaId = useMemo<number | null>(() => {
    if (currentUser.role === 'banca') return currentUser.id;
    const agencyNode = nodes.find((n) => n.id === selectedAgencyId);
    let cursor: HierarchyNode | undefined = agencyNode;
    const visited = new Set<number>();
    while (cursor && !visited.has(cursor.id)) {
      visited.add(cursor.id);
      if (cursor.role === 'banca') return cursor.id;
      cursor = cursor.parent_id ? nodes.find((n) => n.id === cursor!.parent_id) : undefined;
    }
    return null;
  }, [currentUser, nodes, selectedAgencyId]);

  const activeProducts = useMemo(() => {
    const base = products.filter((p) => p.active === 1);
    if (bancaAllowedIds !== null) {
      return base.filter((p) => bancaAllowedIds.has(p.id));
    }
    return base;
  }, [products, bancaAllowedIds]);

  const [drawDate, setDrawDate] = useState<string>(() => getCaracasTodayISO());
  const [selectedDrawKeys, setSelectedDrawKeys] = useState<string[]>([]);
  const [centerMode, setCenterMode] = useState<CenterMode>('animalitos');
  const [tripleSpecialMode, setTripleSpecialMode] = useState<TripleSpecialMode>('');
  const [filterProductId, setFilterProductId] = useState<number | 'all'>('all');
  const [lastInteractedProductId, setLastInteractedProductId] = useState<number | null>(null);
  const [collapsedProductIds, setCollapsedProductIds] = useState<Record<number, boolean>>({});
  const [periodChecks, setPeriodChecks] = useState<{M: boolean; T: boolean; N: boolean}>({
    M: false,
    T: false,
    N: false,
  });

  const [currencyOverride, setCurrencyOverride] = useState<string>('Bs.');
  const [animalInput, setAnimalInput] = useState('');
  const [amountInput, setAmountInput] = useState('20');
  const [comboSlots, setComboSlots] = useState<string[]>([]);
  const [plays, setPlays] = useState<DraftPlay[]>([]);
  const [todayDraws, setTodayDraws] = useState<DrawResult[]>([]);
  const [topes, setTopes] = useState<TopeJugada[]>([]);
  const [syncingPos, setSyncingPos] = useState(false);
  const [selling, setSelling] = useState(false);
  const [feedback, setFeedback] = useState<{type: 'error' | 'success'; text: string} | null>(null);
  const [lastSoldTicket, setLastSoldTicket] = useState<Ticket | null>(null);
  const [mobileDrawsSheetOpen, setMobileDrawsSheetOpen] = useState(false);
  const [mobileNumbersSheetOpen, setMobileNumbersSheetOpen] = useState(false);
  const [mobileNumbersKeepOpenUntilDone, setMobileNumbersKeepOpenUntilDone] = useState(true);
  const [mobileNumberChecks, setMobileNumberChecks] = useState<string[]>([]);
  const [mobileNumberFilter, setMobileNumberFilter] = useState('');
  const [mobileTicketSheetOpen, setMobileTicketSheetOpen] = useState(false);
  const [showMobileKeypad, setShowMobileKeypad] = useState(false);
  const [mobileBoardExpanded, setMobileBoardExpanded] = useState(false);

  const handleMobileKeypadInput = (token: string) => {
    if (token === 'CLEAR') {
      setAnimalInput('');
      return;
    }
    if (token === 'BACK') {
      setAnimalInput((prev) => prev.slice(0, -1));
      return;
    }
    setAnimalInput((prev) => `${prev}${token}`);
  };

  // Unified Bottom Modal for RESULTADOS / ANULA / PAGAR / TRAER
  const [modalMode, setModalMode] = useState<QuickModalMode>(null);
  const [ticketQuery, setTicketQuery] = useState('');
  const [foundTicket, setFoundTicket] = useState<Ticket | null>(null);
  const [modalError, setModalError] = useState<string | null>(null);
  const [modalSuccess, setModalSuccess] = useState<string | null>(null);
  const [voidReason, setVoidReason] = useState('Error de digitación');
  const [modalBusy, setModalBusy] = useState(false);

  const animalInputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (!canSellDollars && currencyOverride !== 'Bs.') {
      setCurrencyOverride('Bs.');
      setPlays((prev) => prev.map((p) => ({...p, currency: 'Bs.'})));
    }
  }, [canSellDollars, currencyOverride]);

  useEffect(() => {
    if (currentUser.role === 'agencia') {
      setSelectedAgencyId(currentUser.id);
    } else if (!agencies.some((a) => a.id === selectedAgencyId) && agencies[0]) {
      setSelectedAgencyId(agencies[0].id);
    }
  }, [agencies, currentUser, selectedAgencyId]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      const now = Date.now();
      setClockTick(now);
      const todayCaracas = getCaracasTodayISO(new Date(now));
      setDrawDate((prev) => (prev !== todayCaracas ? todayCaracas : prev));
    }, 30_000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    let cancelled = false;
    const canQueryBancaCatalog =
      currentUser.role === 'superbanca' ||
      currentUser.role === 'banca' ||
      currentUser.role === 'ROLE_MASTER_ADMIN' ||
      currentUser.role === 'ROLE_SUPERBANCA_MAESTRA';
    if (!canQueryBancaCatalog || selectedBancaId === null) {
      setBancaAllowedIds(null);
      return;
    }
    api
      .getBancaProducts(selectedBancaId)
      .then((res) => {
        if (cancelled) return;
        if (res && res.banca_id !== null && Array.isArray(res.products)) {
          const allowed = new Set(
            res.products
              .filter((bp) => bp.global_active && bp.superbanca_enabled && bp.enabled)
              .map((bp) => bp.product_id)
          );
          setBancaAllowedIds(allowed);
        } else {
          setBancaAllowedIds(null);
        }
      })
      .catch(() => {
        if (!cancelled) setBancaAllowedIds(null);
      });
    return () => {
      cancelled = true;
    };
  }, [currentUser.role, selectedBancaId]);

  // Load draws once + silent visibility-aware auto-refresh every 3 min (today only)
  useEffect(() => {
    let cancelled = false;
    let lastFetchedAt = 0;
    const syncDraws = () => {
      lastFetchedAt = Date.now();
      api
        .getDraws({date: drawDate})
        .then((res) => {
          if (!cancelled) setTodayDraws(res.draws);
        })
        .catch(() => {});
    };
    syncDraws();

    const isToday = drawDate === getCaracasTodayISO();
    if (!isToday) {
      return () => {
        cancelled = true;
      };
    }

    const POLL_MS = 300_000;
    const isOvernightQuietWindow = () => {
      const hhmm = getCaracasCurrentTime();
      return hhmm >= '00:30' && hhmm < '07:30';
    };
    const timer = window.setInterval(() => {
      if (typeof document !== 'undefined' && document.visibilityState === 'hidden') return;
      if (isOvernightQuietWindow()) return;
      syncDraws();
    }, POLL_MS);
    const onVisibilityChange = () => {
      if (typeof document !== 'undefined' && document.visibilityState === 'visible') {
        if (!isOvernightQuietWindow() && Date.now() - lastFetchedAt >= POLL_MS) {
          syncDraws();
        }
      }
    };
    if (typeof document !== 'undefined') {
      document.addEventListener('visibilitychange', onVisibilityChange);
    }
    return () => {
      cancelled = true;
      window.clearInterval(timer);
      if (typeof document !== 'undefined') {
        document.removeEventListener('visibilitychange', onVisibilityChange);
      }
    };
  }, [drawDate]);

  useEffect(() => {
    api
      .getTopes()
      .then((res) => setTopes(res.topes))
      .catch(() => {});
  }, []);

  const closedSet = useMemo(() => {
    return new Set(
      todayDraws
        .filter((d) => d.draw_date === drawDate)
        .map((d) => `${d.product_id}__${d.draw_time}`)
    );
  }, [todayDraws, drawDate]);

  const isDrawTimePassed = useCallback(
    (drawTime: string, closeMinutesBefore?: number | null): boolean => {
      const now = new Date(clockTick);
      const caracasToday = getCaracasTodayISO(now);
      if (drawDate < caracasToday) return true;
      if (drawDate > caracasToday) return false;
      const drawMinutes = parseTimeToMinutes(drawTime);
      const nowMinutes = parseTimeToMinutes(getCaracasCurrentTime(now));
      if (drawMinutes === null || nowMinutes === null) return false;
      const closeBefore = Math.max(0, Number(closeMinutesBefore ?? 0) || 0);
      return nowMinutes >= drawMinutes - closeBefore;
    },
    [clockTick, drawDate]
  );

  const productMatchesMode = useCallback((product: LotteryProduct, mode: CenterMode): boolean => {
    if (mode === 'tripleta') return isTripletaProduct(product);
    if (mode === 'triples') return isTripleProduct(product) && !isTripletaProduct(product);
    if (mode === 'terminales') {
      return !isTripletaProduct(product) && !isTripleProduct(product) && isTerminalProduct(product);
    }
    if (mode === 'animalitos') {
      return (
        !isTripletaProduct(product) &&
        !isTripleProduct(product) &&
        !isTerminalProduct(product) &&
        getProductGameTypeCode(product) === 'ANIMALITOS'
      );
    }
    return (
      !isTripletaProduct(product) &&
      !isTripleProduct(product) &&
      !isTerminalProduct(product) &&
      getProductGameTypeCode(product) !== 'ANIMALITOS'
    );
  }, []);

  const terminalModeProducts = useMemo(
    () =>
      activeProducts
        .filter((p) => productMatchesMode(p, 'terminales'))
        .sort((a, b) => a.name.localeCompare(b.name, 'es')),
    [activeProducts, productMatchesMode]
  );

  const otherModeProducts = useMemo(
    () =>
      activeProducts
        .filter((p) => productMatchesMode(p, 'otros'))
        .sort((a, b) => a.name.localeCompare(b.name, 'es')),
    [activeProducts, productMatchesMode]
  );

  // Flatten all product + draw_time options grouped sequentially (producto_nombre ASC, hora_sorteo ASC)
  const allDrawOptions = useMemo<DrawOption[]>(() => {
    const list: DrawOption[] = [];
    for (const product of activeProducts) {
      for (const time of product.draw_times) {
        const key = `${product.id}__${time}`;
        const refClosed = product.producto_referencia_id
          ? closedSet.has(`${product.producto_referencia_id}__${time}`)
          : false;
        const passed = isDrawTimePassed(time, product.close_minutes_before);
        list.push({
          key,
          product,
          draw_time: time,
          period: getTimePeriod(time),
          closed: closedSet.has(key) || refClosed || passed,
        });
      }
    }
    list.sort((a, b) => {
      const nameCmp = a.product.name.localeCompare(b.product.name, 'es');
      if (nameCmp !== 0) return nameCmp;
      return a.draw_time.localeCompare(b.draw_time);
    });
    return list;
  }, [activeProducts, closedSet, isDrawTimePassed]);

  const tripletaProducts = useMemo(
    () => activeProducts.filter((p) => isTripletaProduct(p)),
    [activeProducts]
  );

  const modeProducts = useMemo(
    () =>
      activeProducts
        .filter(
          (p) =>
            productMatchesMode(p, centerMode) &&
            allDrawOptions.some((o) => !o.closed && o.product.id === p.id)
        )
        .sort((a, b) => a.name.localeCompare(b.name, 'es')),
    [activeProducts, allDrawOptions, centerMode, productMatchesMode]
  );

  useEffect(() => {
    if (filterProductId !== 'all' && !modeProducts.some((p) => p.id === filterProductId)) {
      setFilterProductId('all');
    }
  }, [filterProductId, modeProducts]);

  const visibleDrawOptions = useMemo(() => {
    const inMode = allDrawOptions.filter(
      (opt) => !opt.closed && productMatchesMode(opt.product, centerMode)
    );
    if (filterProductId !== 'all') {
      return inMode.filter((opt) => opt.product.id === filterProductId);
    }
    return inMode;
  }, [allDrawOptions, centerMode, filterProductId, productMatchesMode]);

  const groupedVisibleDraws = useMemo(() => {
    const map = new Map<
      number,
      {product: LotteryProduct; options: DrawOption[]; openKeys: string[]}
    >();
    for (const opt of visibleDrawOptions) {
      let group = map.get(opt.product.id);
      if (!group) {
        group = {product: opt.product, options: [], openKeys: []};
        map.set(opt.product.id, group);
      }
      group.options.push(opt);
      group.openKeys.push(opt.key);
    }
    return Array.from(map.values()).sort((a, b) =>
      a.product.name.localeCompare(b.product.name, 'es')
    );
  }, [visibleDrawOptions]);

  const openDrawOptions = visibleDrawOptions;

  const switchCenterMode = (nextMode: CenterMode) => {
    setCenterMode(nextMode);
    if (nextMode !== 'triples') {
      setTripleSpecialMode('');
    }
    setFilterProductId('all');
    setPeriodChecks({M: false, T: false, N: false});
    setFeedback(null);
    if (nextMode !== 'tripleta') {
      setComboSlots([]);
    }
    setSelectedDrawKeys((prev) =>
      prev.filter((k) =>
        allDrawOptions.some(
          (o) => o.key === k && !o.closed && productMatchesMode(o.product, nextMode)
        )
      )
    );
  };

  const extractTerminalsFromTriplesInPlay = useCallback((): string[] => {
    const result: string[] = [];
    const seen = new Set<string>();

    for (const p of plays) {
      const prod = activeProducts.find((pr) => pr.id === p.product_id);
      const isTriple =
        p.game_type_code === 'TRIPLES' ||
        (prod ? isTripleProduct(prod) && !isTripletaProduct(prod) : false);
      if (!isTriple) continue;

      const num = p.animal_number.trim();
      if (/^\d{3}$/.test(num)) {
        const term = num.slice(1);
        if (!seen.has(term)) {
          seen.add(term);
          result.push(term);
        }
      }
    }

    if (result.length === 0 && animalInput.trim()) {
      const typed = animalInput
        .split(/[-,\s;]+/)
        .map((s) => s.trim())
        .filter(Boolean);
      for (const tok of typed) {
        if (/^\d{3}$/.test(tok)) {
          const term = tok.slice(1);
          if (!seen.has(term)) {
            seen.add(term);
            result.push(term);
          }
        }
      }
    }

    return result;
  }, [plays, activeProducts, animalInput]);

  const toggleTripleSpecialMode = useCallback(
    (mode: TripleSpecialMode) => {
      if (mode === 'terminales') {
        const turningOn = tripleSpecialMode !== 'terminales';
        setTripleSpecialMode(turningOn ? 'terminales' : '');
        if (turningOn) {
          const extracted = extractTerminalsFromTriplesInPlay();
          if (extracted.length > 0) {
            const joined = extracted.join(',');
            setAnimalInput(joined);
            setFeedback({
              type: 'success',
              text: `[F9 Terminales] Terminales de tus triples: ${joined} · Presiona Enter o [+] para jugar al Terminal.`,
            });
          } else {
            setFeedback({
              type: 'error',
              text: '[F9 Terminales] Ingresa terminales de 2 dígitos (ej: 34 o 25,35) para jugar al Terminal (60x).',
            });
          }
        } else {
          setFeedback(null);
        }
        window.setTimeout(() => {
          animalInputRef.current?.focus();
        }, 0);
        return;
      }

      setTripleSpecialMode((prev) => (prev === mode ? '' : mode));
      setFeedback(null);
      animalInputRef.current?.focus();
    },
    [tripleSpecialMode, extractTerminalsFromTriplesInPlay]
  );

  const toggleProductDraws = (openKeys: string[]) => {
    if (openKeys.length === 0) return;
    const firstOpt = allDrawOptions.find((o) => o.key === openKeys[0]);
    setSelectedDrawKeys((prev) => {
      const allSelected = openKeys.every((k) => prev.includes(k));
      if (allSelected) {
        return prev.filter((k) => !openKeys.includes(k));
      }
      if (firstOpt) {
        setLastInteractedProductId(firstOpt.product.id);
      }
      return Array.from(new Set([...prev, ...openKeys]));
    });
  };

  const toggleProductCollapse = (productId: number) => {
    setCollapsedProductIds((prev) => ({...prev, [productId]: !prev[productId]}));
  };

  // Keep only explicitly selected open draws (none selected by default on load)
  useEffect(() => {
    setSelectedDrawKeys((prev) => {
      const validOpen = prev.filter((k) => visibleDrawOptions.some((o) => o.key === k && !o.closed));
      return validOpen.length === prev.length ? prev : validOpen;
    });
  }, [visibleDrawOptions]);

  const selectedDrawOptions = useMemo(
    () => allDrawOptions.filter((o) => !o.closed && selectedDrawKeys.includes(o.key)),
    [allDrawOptions, selectedDrawKeys]
  );

  const selectedComboDraws = useMemo(
    () => selectedDrawOptions.filter((o) => getRequiredSelections(o.product) > 1),
    [selectedDrawOptions]
  );

  const isComboModeActive = centerMode === 'tripleta' || selectedComboDraws.length > 0;
  const activeComboProduct = useMemo(
    () => selectedComboDraws[0]?.product ?? tripletaProducts[0] ?? null,
    [selectedComboDraws, tripletaProducts]
  );
  const requiredComboCount = useMemo(() => {
    if (selectedComboDraws.length > 0) {
      return Math.max(...selectedComboDraws.map((d) => getRequiredSelections(d.product)));
    }
    return activeComboProduct ? getRequiredSelections(activeComboProduct) : 3;
  }, [selectedComboDraws, activeComboProduct]);

  // Determine active board animals: show exact items only when a lottery/draw is explicitly selected
  const boardModel = useMemo(() => {
    const filteredProduct =
      filterProductId !== 'all'
        ? activeProducts.find((p) => p.id === filterProductId) ?? null
        : null;
    const selectedProducts = selectedDrawOptions.map((o) => o.product);
    const hasExplicitSelection = filteredProduct !== null || selectedProducts.length > 0;

    if (!hasExplicitSelection) {
      return {
        hasProduct: false,
        isTerminalBoard: false,
        productName: 'Ninguna lotería seleccionada',
        exactCount: 0,
        hasImages: false,
        zero: null,
        doubleZero: null,
        mainEntries: [] as AnimalitoEntry[],
        comodines: [] as AnimalitoEntry[],
      };
    }

    const lastSelectedProduct =
      lastInteractedProductId !== null
        ? selectedProducts.find((p) => p.id === lastInteractedProductId) ?? null
        : null;
    const activeTerminalProd =
      (filteredProduct && isTerminalProduct(filteredProduct) ? filteredProduct : null) ??
      (lastSelectedProduct && isTerminalProduct(lastSelectedProduct) ? lastSelectedProduct : null) ??
      selectedProducts.find((p) => isTerminalProduct(p)) ??
      null;

    const isTerminalBoard =
      centerMode === 'terminales' ||
      (filteredProduct !== null && isTerminalProduct(filteredProduct) && filteredProduct.animals.length === 0) ||
      (selectedProducts.length > 0 &&
        selectedProducts.every((p) => isTerminalProduct(p) && p.animals.length === 0));

    if (isTerminalBoard) {
      return {
        hasProduct: true,
        isTerminalBoard: true,
        productName: activeTerminalProd?.name ?? 'Terminales (00–99)',
        exactCount: TERMINAL_100_ENTRIES.length,
        hasImages: false,
        zero: null,
        doubleZero: null,
        mainEntries: TERMINAL_100_ENTRIES,
        comodines: [] as AnimalitoEntry[],
      };
    }

    const filteredWithAnimals =
      filteredProduct && filteredProduct.animals.length > 0 ? filteredProduct : null;
    const selectedWithAnimals = selectedProducts.filter((p) => p.animals.length > 0);
    const lastSelectedWithAnimals =
      lastInteractedProductId !== null
        ? selectedWithAnimals.find((p) => p.id === lastInteractedProductId) ?? null
        : null;
    const prioritizedProduct =
      filteredWithAnimals ??
      lastSelectedWithAnimals ??
      selectedWithAnimals[0] ??
      filteredProduct ??
      selectedProducts[0] ??
      null;

    const baseSource: AnimalitoEntry[] =
      prioritizedProduct && prioritizedProduct.animals.length > 0
        ? prioritizedProduct.animals
        : STANDARD_38_ANIMALITOS;

    const zero = baseSource.find((a) => a.number === '0') ?? null;
    const doubleZero = baseSource.find((a) => a.number === '00') ?? null;
    const numericEntries = baseSource.filter((a) => {
      if (a.number === '0' || a.number === '00') return false;
      return /^\d+$/.test(a.number.trim());
    });
    const comodines = baseSource.filter(
      (a) => a.number !== '0' && a.number !== '00' && !/^\d+$/.test(a.number.trim())
    );
    const hasImages = baseSource.some((a) => Boolean(a.image_url?.trim()));

    return {
      hasProduct: true,
      isTerminalBoard: false,
      productName: prioritizedProduct?.name ?? 'Tablero',
      exactCount: baseSource.length,
      hasImages,
      zero,
      doubleZero,
      mainEntries: numericEntries,
      comodines,
    };
  }, [
    centerMode,
    selectedDrawOptions,
    activeProducts,
    filterProductId,
    lastInteractedProductId,
  ]);

  const mobileDropdownEntries = useMemo(
    () => [
      ...(boardModel.zero ? [boardModel.zero] : []),
      ...(boardModel.doubleZero ? [boardModel.doubleZero] : []),
      ...boardModel.comodines,
      ...boardModel.mainEntries,
    ],
    [boardModel]
  );

  const filteredMobileEntries = useMemo(() => {
    const q = mobileNumberFilter.trim().toLowerCase();
    if (!q) return mobileDropdownEntries;
    return mobileDropdownEntries.filter(
      (entry) =>
        entry.number.toLowerCase().includes(q) || entry.name.toLowerCase().includes(q)
    );
  }, [mobileDropdownEntries, mobileNumberFilter]);

  useEffect(() => {
    setMobileNumberChecks([]);
    if (!boardModel.hasProduct) {
      setMobileNumbersSheetOpen(false);
    }
  }, [boardModel.hasProduct, boardModel.productName, centerMode]);

  const toggleMobileNumberCheck = (num: string) => {
    setMobileNumberChecks((prev) =>
      prev.includes(num) ? prev.filter((x) => x !== num) : [...prev, num]
    );
  };

  const allMobileNumbersChecked =
    mobileDropdownEntries.length > 0 &&
    mobileDropdownEntries.every((entry) => mobileNumberChecks.includes(entry.number));

  const toggleAllMobileNumbers = () => {
    if (allMobileNumbersChecked) {
      setMobileNumberChecks([]);
    } else {
      setMobileNumberChecks(mobileDropdownEntries.map((entry) => entry.number));
    }
  };

  const toggleDrawKey = (key: string) => {
    const opt = allDrawOptions.find((o) => o.key === key);
    if (!opt || opt.closed) return;
    setSelectedDrawKeys((prev) => {
      const exists = prev.includes(key);
      if (!exists) {
        setLastInteractedProductId(opt.product.id);
      }
      return exists ? prev.filter((k) => k !== key) : [...prev, key];
    });
  };

  const allOpenChecked =
    openDrawOptions.length > 0 && openDrawOptions.every((o) => selectedDrawKeys.includes(o.key));

  const toggleAllOpen = () => {
    if (allOpenChecked) {
      setSelectedDrawKeys([]);
      setPeriodChecks({M: false, T: false, N: false});
    } else {
      setSelectedDrawKeys(openDrawOptions.map((o) => o.key));
      setPeriodChecks({M: true, T: true, N: true});
    }
  };

  const togglePeriod = (period: 'M' | 'T' | 'N') => {
    const nextVal = !periodChecks[period];
    setPeriodChecks((prev) => ({...prev, [period]: nextVal}));
    const periodKeys = openDrawOptions.filter((o) => o.period === period).map((o) => o.key);
    setSelectedDrawKeys((prev) => {
      if (nextVal) {
        const merged = new Set([...prev, ...periodKeys]);
        return Array.from(merged);
      }
      return prev.filter((k) => !periodKeys.includes(k));
    });
  };

  const getEffectiveMaxBet = useCallback(
    (product: LotteryProduct, animalNumber: string) => {
      const agencyNode = nodes.find((n) => n.id === selectedAgencyId) ?? currentUser;
      const activeCurrency = canSellDollars ? currencyOverride : 'Bs.';
      const targetMoneda = activeCurrency === '$' ? 'DOLARES' : 'BOLIVARES';
      const typeDefaultCap = isTripleProduct(product)
        ? agencyNode.cupo_triples ?? agencyNode.max_bet_limit
        : isTripletaProduct(product)
        ? agencyNode.cupo_tripletas ?? agencyNode.cupo_animalitos ?? agencyNode.max_bet_limit
        : agencyNode.cupo_animalitos ?? agencyNode.max_bet_limit;
      const prodBaseCap =
        typeof product.cupo_base_max === 'number' && product.cupo_base_max > 0
          ? Math.min(product.max_bet, product.cupo_base_max)
          : product.max_bet;

      // Construir cadena válida (agencia seleccionada + sus ancestros visibles + reglas globales/superiores)
      const validNodeIds = new Set<number | null>([null, selectedAgencyId]);
      let cursorParent = agencyNode.parent_id;
      const visited = new Set<number>();
      while (cursorParent && !visited.has(cursorParent)) {
        visited.add(cursorParent);
        validNodeIds.add(cursorParent);
        const parentNode = nodes.find((n) => n.id === cursorParent);
        cursorParent = parentNode?.parent_id ?? null;
      }
      const ownSubtreeIds = new Set(nodes.map((n) => n.id));
      for (const t of topes) {
        if (t.nodo_id !== null && !ownSubtreeIds.has(t.nodo_id)) {
          validNodeIds.add(t.nodo_id);
        }
      }

      const pickBestForNode = (nodeId: number | null): TopeJugada | null => {
        const candidates = topes.filter((t) => {
          if (!t.activo || t.nodo_id !== nodeId) return false;
          const tMoneda = (t.moneda || 'BOLIVARES').trim().toUpperCase();
          if (tMoneda !== targetMoneda) return false;
          if (t.producto_id !== null && t.producto_id !== product.id) return false;
          if (t.numero_animal && t.numero_animal !== animalNumber) return false;
          return true;
        });
        if (candidates.length === 0) return null;
        candidates.sort((a, b) => {
          const pa = a.producto_id !== null ? 0 : 1;
          const pb = b.producto_id !== null ? 0 : 1;
          if (pa !== pb) return pa - pb;
          const na = a.numero_animal ? 0 : 1;
          const nb = b.numero_animal ? 0 : 1;
          if (na !== nb) return na - nb;
          return b.id - a.id;
        });
        return candidates[0];
      };

      const agencyRule = pickBestForNode(selectedAgencyId);
      let maxAllowed = agencyRule
        ? agencyRule.monto_maximo
        : targetMoneda === 'BOLIVARES' && typeDefaultCap > 0
        ? typeDefaultCap
        : prodBaseCap;

      // Cascada descendente: las reglas de niveles superiores o globales actúan como candado techo
      for (const nodeId of validNodeIds) {
        if (nodeId === selectedAgencyId) continue;
        const best = pickBestForNode(nodeId);
        if (best && best.monto_maximo < maxAllowed) {
          maxAllowed = best.monto_maximo;
        }
      }
      return maxAllowed;
    },
    [nodes, currentUser, topes, selectedAgencyId, canSellDollars, currencyOverride]
  );

  const handleSyncPos = useCallback(async () => {
    if (syncingPos) return;
    setSyncingPos(true);
    setClockTick(Date.now());
    try {
      const canQueryBancaCatalog =
        currentUser.role === 'superbanca' ||
        currentUser.role === 'banca' ||
        currentUser.role === 'ROLE_MASTER_ADMIN' ||
        currentUser.role === 'ROLE_SUPERBANCA_MAESTRA';
      const [drawsRes, topesRes, bancaCatalogRes] = await Promise.all([
        api.getDraws({date: drawDate}),
        api.getTopes(true),
        canQueryBancaCatalog && selectedBancaId !== null
          ? api.getBancaProducts(selectedBancaId).catch(() => null)
          : Promise.resolve(null),
        onSyncCatalog ? onSyncCatalog() : onTicketSold(),
      ]);
      setTodayDraws(drawsRes.draws);
      setTopes(topesRes.topes);
      if (bancaCatalogRes && bancaCatalogRes.banca_id !== null && Array.isArray(bancaCatalogRes.products)) {
        setBancaAllowedIds(
          new Set(
            bancaCatalogRes.products
              .filter((bp) => bp.global_active && bp.superbanca_enabled && bp.enabled)
              .map((bp) => bp.product_id)
          )
        );
      }
      setFeedback({
        type: 'success',
        text: 'Productos, cupos y horarios sincronizados correctamente.',
      });
    } catch (err) {
      setFeedback({
        type: 'error',
        text: err instanceof Error ? err.message : 'No se pudo sincronizar la taquilla.',
      });
    } finally {
      setSyncingPos(false);
    }
  }, [syncingPos, drawDate, onSyncCatalog, onTicketSold, currentUser.role, selectedBancaId]);

  const resolveTokenLabel = useCallback(
    (prod: LotteryProduct, rawToken: string): {valid: boolean; number: string; name: string; error?: string} => {
      const norm = normalizeTokenByFormat(rawToken, prod.formato_numero, prod.animal_set);
      if (isTripleProduct(prod)) {
        if (!/^\d{3}$/.test(norm)) {
          return {valid: false, number: norm, name: '', error: `#${rawToken} inválido para ${prod.name} (usa 000 a 999)`};
        }
        return {valid: true, number: norm, name: `Triple ${norm}`};
      }
      if (isTerminalProduct(prod)) {
        if (!/^\d{2}$/.test(norm)) {
          return {valid: false, number: norm, name: '', error: `#${rawToken} inválido para ${prod.name} (usa 00 a 99)`};
        }
        return {valid: true, number: norm, name: `Terminal ${norm}`};
      }
      if (prod.animals.length > 0) {
        const animal = prod.animals.find((a) => a.number === norm);
        if (!animal) {
          return {valid: false, number: norm, name: '', error: `#${norm} no existe en ${prod.name}`};
        }
        return {valid: true, number: animal.number, name: animal.name};
      }
      if (!norm) {
        return {valid: false, number: '', name: '', error: `Selección vacía para ${prod.name}`};
      }
      return {valid: true, number: norm, name: `#${norm}`};
    },
    []
  );

  const addComboPlay = useCallback(
    (rawTokens: string[], explicitDraws?: DrawOption[]) => {
      setFeedback(null);
      const targetDraws =
        explicitDraws ??
        selectedDrawOptions.filter((o) => getRequiredSelections(o.product) > 1);
      if (targetDraws.length === 0) {
        setFeedback({
          type: 'error',
          text:
            tripletaProducts.length === 0
              ? 'No hay productos de Tripletas activos. Actívalos en Productos o ejecuta el SQL 013.'
              : 'Marca al menos un sorteo de Tripleta disponible en la lista.',
        });
        return false;
      }

      const amt = Number(amountInput);
      if (!Number.isFinite(amt) || amt <= 0) {
        setFeedback({type: 'error', text: 'Ingresa un monto válido mayor a 0.'});
        return false;
      }

      const cleaned = rawTokens.map((t) => t.trim()).filter(Boolean);
      const errors: string[] = [];
      const additions: DraftPlay[] = [];

      for (const drawOpt of targetDraws) {
        const prod = drawOpt.product;
        const reqCount = getRequiredSelections(prod);
        if (cleaned.length !== reqCount) {
          errors.push(`${prod.name} requiere exactamente ${reqCount} selecciones.`);
          continue;
        }

        const resolvedTokens: string[] = [];
        const resolvedNames: string[] = [];
        let invalidReason: string | null = null;

        for (const rawTok of cleaned) {
          const res = resolveTokenLabel(prod, rawTok);
          if (!res.valid) {
            invalidReason = res.error || 'Selección inválida.';
            break;
          }
          if (!prod.permite_repetidos && resolvedTokens.includes(res.number)) {
            invalidReason = `No se permiten números repetidos en ${prod.name} (#${res.number}).`;
            break;
          }
          resolvedTokens.push(res.number);
          resolvedNames.push(res.name);
        }

        if (invalidReason) {
          errors.push(invalidReason);
          continue;
        }

        let orderedTokens = resolvedTokens;
        let orderedNames = resolvedNames;
        if (!prod.orden_importa) {
          const paired = resolvedTokens.map((num, idx) => ({num, name: resolvedNames[idx]}));
          const sortedNums = sortCombinationTokens(resolvedTokens);
          orderedTokens = sortedNums;
          orderedNames = sortedNums.map(
            (n) => paired.find((p) => p.num === n)?.name ?? n
          );
        }

        const comboCode = formatPlayCombination(orderedTokens);
        const gameCode = getProductGameTypeCode(prod);
        const gameLabel = getProductGameTypeLabel(prod);
        const comboDisplayName = `${gameCode}: ${orderedNames.join(' · ')}`;
        const playKey = `${prod.id}-${drawDate}-${drawOpt.draw_time}-${comboCode}`;
        const alreadyInSlip = plays.find((p) => p.key === playKey)?.amount ?? 0;
        const maxBet = getEffectiveMaxBet(prod, comboCode);

        if (amt < prod.min_bet || alreadyInSlip + amt > maxBet) {
          errors.push(
            `${prod.code} #${comboCode}: monto permitido ${prod.min_bet} a ${maxBet}`
          );
          continue;
        }

        additions.push({
          key: playKey,
          product_id: prod.id,
          product_name: prod.name,
          product_code: prod.code,
          game_type_code: gameCode,
          game_type_name: gameLabel,
          selections: orderedTokens,
          draw_date: drawDate,
          draw_time: drawOpt.draw_time,
          animal_number: comboCode,
          animal_name: comboDisplayName,
          amount: Math.round(amt * 100) / 100,
          payout_multiplier: prod.payout_multiplier,
          currency: currencyOverride || prod.currency,
        });
      }

      if (additions.length > 0) {
        setPlays((prev) => {
          const next = [...prev];
          for (const add of additions) {
            const idx = next.findIndex((p) => p.key === add.key);
            if (idx >= 0) {
              next[idx] = {
                ...next[idx],
                amount: Math.round((next[idx].amount + add.amount) * 100) / 100,
              };
            } else {
              next.push(add);
            }
          }
          return next;
        });
        setComboSlots([]);
      }

      if (errors.length > 0) {
        setFeedback({type: 'error', text: errors[0]});
        return false;
      }
      return additions.length > 0;
    },
    [
      selectedDrawOptions,
      tripletaProducts,
      amountInput,
      resolveTokenLabel,
      drawDate,
      plays,
      getEffectiveMaxBet,
      currencyOverride,
    ]
  );

  const toggleComboBoardToken = useCallback(
    (rawToken: string) => {
      setFeedback(null);
      const refProd = activeComboProduct;
      const norm = refProd
        ? normalizeTokenByFormat(rawToken, refProd.formato_numero, refProd.animal_set)
        : rawToken.trim();
      setComboSlots((prev) => {
        const allowRepeat = Boolean(refProd?.permite_repetidos);
        if (!allowRepeat && prev.includes(norm)) {
          return prev.filter((x) => x !== norm);
        }
        if (prev.length >= requiredComboCount) {
          setFeedback({
            type: 'error',
            text: `Ya seleccionaste ${requiredComboCount} figuras. Pulsa "Agregar Tripleta" o quita una.`,
          });
          return prev;
        }
        return [...prev, norm];
      });
    },
    [activeComboProduct, requiredComboCount]
  );

  const addAnimalPlay = useCallback(
    (animalNumbersRaw: string | string[]) => {
      setFeedback(null);
      const targetDraws = selectedDrawOptions;
      if (targetDraws.length === 0) {
        setFeedback({type: 'error', text: 'Marca al menos un sorteo disponible en la lista.'});
        return;
      }

      const amt = Number(amountInput);
      if (!Number.isFinite(amt) || amt <= 0) {
        setFeedback({type: 'error', text: 'Ingresa un monto válido mayor a 0.'});
        return;
      }

      const rawList = (Array.isArray(animalNumbersRaw) ? animalNumbersRaw : [animalNumbersRaw])
        .map((r) => r.trim())
        .filter(Boolean);

      const singleDraws = targetDraws.filter((d) => getRequiredSelections(d.product) === 1);
      const comboDraws = targetDraws.filter((d) => getRequiredSelections(d.product) > 1);

      if (comboDraws.length > 0 && rawList.length === getRequiredSelections(comboDraws[0].product)) {
        addComboPlay(rawList, comboDraws);
        if (singleDraws.length === 0) return;
      } else if (comboDraws.length > 0 && singleDraws.length === 0) {
        if (rawList.length === 1) {
          toggleComboBoardToken(rawList[0]);
          return;
        }
        setFeedback({
          type: 'error',
          text: `${comboDraws[0].product.name} requiere ${getRequiredSelections(comboDraws[0].product)} selecciones (ej. 05 12 24).`,
        });
        return;
      }

      const errors: string[] = [];
      const additions: DraftPlay[] = [];

      for (const rawToken of rawList) {
        for (const drawOpt of singleDraws) {
          const prod = drawOpt.product;
          const resolved = resolveTokenLabel(prod, rawToken);
          if (!resolved.valid) {
            errors.push(resolved.error || 'Número inválido.');
            continue;
          }
          const playNumber = resolved.number;
          const playName = isTripleProduct(prod) ? 'Triple' : resolved.name;
          const gameCode = getProductGameTypeCode(prod);
          const gameLabel = getProductGameTypeLabel(prod);

          const playKey = `${prod.id}-${drawDate}-${drawOpt.draw_time}-${playNumber}`;
          const alreadyInSlip = plays.find((p) => p.key === playKey)?.amount ?? 0;
          const maxBet = getEffectiveMaxBet(prod, playNumber);
          if (amt < prod.min_bet || alreadyInSlip + amt > maxBet) {
            errors.push(`${prod.code} #${playNumber}: monto permitido ${prod.min_bet} a ${maxBet}`);
            continue;
          }
          const matchedEntry = prod.animals.find((a) => a.number === playNumber);
          const itemMultiplier =
            typeof matchedEntry?.multiplier === 'number' && matchedEntry.multiplier > 0
              ? matchedEntry.multiplier
              : prod.payout_multiplier;
          additions.push({
            key: playKey,
            product_id: prod.id,
            product_name: prod.name,
            product_code: prod.code,
            game_type_code: gameCode,
            game_type_name: gameLabel,
            selections: [playNumber],
            draw_date: drawDate,
            draw_time: drawOpt.draw_time,
            animal_number: playNumber,
            animal_name: playName,
            amount: Math.round(amt * 100) / 100,
            payout_multiplier: itemMultiplier,
            currency: currencyOverride || prod.currency,
          });
        }
      }

      if (additions.length > 0) {
        setPlays((prev) => {
          const next = [...prev];
          for (const add of additions) {
            const idx = next.findIndex((p) => p.key === add.key);
            if (idx >= 0) {
              next[idx] = {
                ...next[idx],
                amount: Math.round((next[idx].amount + add.amount) * 100) / 100,
              };
            } else {
              next.push(add);
            }
          }
          return next;
        });
      }

      if (errors.length > 0) {
        setFeedback({type: 'error', text: errors[0]});
      }
    },
    [
      selectedDrawOptions,
      amountInput,
      drawDate,
      currencyOverride,
      getEffectiveMaxBet,
      plays,
      resolveTokenLabel,
      addComboPlay,
      toggleComboBoardToken,
    ]
  );

  const resolveLinkedTerminalDraws = useCallback(
    (sourceDraws: DrawOption[]): {draws: DrawOption[]; missing: string[]} => {
      const draws: DrawOption[] = [];
      const seenKeys = new Set<string>();
      const missing: string[] = [];

      for (const opt of sourceDraws) {
        if (isTerminalProduct(opt.product) && !opt.closed) {
          if (!seenKeys.has(opt.key)) {
            seenKeys.add(opt.key);
            draws.push(opt);
          }
          continue;
        }
        if (isTripleProduct(opt.product)) {
          const linked =
            allDrawOptions.find(
              (cand) =>
                !cand.closed &&
                isTerminalProduct(cand.product) &&
                cand.draw_time === opt.draw_time &&
                cand.product.producto_referencia_id === opt.product.id
            ) ??
            allDrawOptions.find(
              (cand) =>
                !cand.closed &&
                isTerminalProduct(cand.product) &&
                cand.draw_time === opt.draw_time &&
                cand.product.code.toUpperCase() === `T${opt.product.code.toUpperCase()}`
            );

          if (linked) {
            if (!seenKeys.has(linked.key)) {
              seenKeys.add(linked.key);
              draws.push(linked);
            }
          } else {
            missing.push(`${opt.product.name} (${formatDrawTime12h(opt.draw_time)})`);
          }
        }
      }

      return {draws, missing};
    },
    [allDrawOptions]
  );

  const addTerminalPlays = useCallback(
    (rawTerminals: string[]) => {
      setFeedback(null);
      if (selectedDrawOptions.length === 0) {
        setFeedback({type: 'error', text: 'Marca al menos un sorteo de Triple o Terminal en la lista.'});
        return false;
      }

      const amt = Number(amountInput);
      if (!Number.isFinite(amt) || amt <= 0) {
        setFeedback({type: 'error', text: 'Ingresa un monto válido mayor a 0.'});
        return false;
      }

      const {draws: terminalDraws, missing} = resolveLinkedTerminalDraws(selectedDrawOptions);
      if (terminalDraws.length === 0) {
        setFeedback({
          type: 'error',
          text:
            missing.length > 0
              ? `No hay producto Terminal activo/abierto para ${missing[0]}. Actívalo en Productos o ejecuta el SQL 033.`
              : 'Selecciona un sorteo de Triple con Terminal habilitado o cambia a la pestaña Terminales.',
        });
        return false;
      }

      const errors: string[] = [];
      const additions: DraftPlay[] = [];
      const addedNums: string[] = [];

      for (const rawTok of rawTerminals) {
        const clean = rawTok.trim();
        let termNum = clean;
        if (/^\d$/.test(termNum)) termNum = `0${termNum}`;
        if (!/^\d{2}$/.test(termNum)) {
          errors.push(`Terminal inválido (${rawTok}). Usa 2 dígitos entre 00 y 99.`);
          continue;
        }
        for (const drawOpt of terminalDraws) {
          const prod = drawOpt.product;
          const playKey = `${prod.id}-${drawDate}-${drawOpt.draw_time}-${termNum}`;
          const alreadyInSlip = plays.find((p) => p.key === playKey)?.amount ?? 0;
          const maxBet = getEffectiveMaxBet(prod, termNum);
          if (amt < prod.min_bet || alreadyInSlip + amt > maxBet) {
            errors.push(`${prod.code} #${termNum}: monto permitido ${prod.min_bet} a ${maxBet}`);
            continue;
          }
          additions.push({
            key: playKey,
            product_id: prod.id,
            product_name: prod.name,
            product_code: prod.code,
            game_type_code: 'TERMINALES',
            game_type_name: 'Terminales',
            selections: [termNum],
            draw_date: drawDate,
            draw_time: drawOpt.draw_time,
            animal_number: termNum,
            animal_name: `Terminal ${termNum}`,
            amount: Math.round(amt * 100) / 100,
            payout_multiplier: prod.payout_multiplier,
            currency: currencyOverride || prod.currency,
          });
          if (!addedNums.includes(termNum)) addedNums.push(termNum);
        }
      }

      if (additions.length > 0) {
        setPlays((prev) => {
          const next = [...prev];
          for (const add of additions) {
            const idx = next.findIndex((p) => p.key === add.key);
            if (idx >= 0) {
              next[idx] = {
                ...next[idx],
                amount: Math.round((next[idx].amount + add.amount) * 100) / 100,
              };
            } else {
              next.push(add);
            }
          }
          return next;
        });
      }

      if (errors.length > 0) {
        setFeedback({type: 'error', text: errors[0]});
      } else if (missing.length > 0 && additions.length > 0) {
        setFeedback({
          type: 'error',
          text: `Terminal #${addedNums.join(', #')} agregado, pero falta producto Terminal para ${missing[0]}.`,
        });
      } else if (additions.length > 0) {
        setFeedback({
          type: 'success',
          text: `Terminal #${addedNums.join(', #')} agregado (${terminalDraws[0].product.name} · ${terminalDraws[0].product.payout_multiplier}x).`,
        });
      }

      return additions.length > 0;
    },
    [
      selectedDrawOptions,
      amountInput,
      resolveLinkedTerminalDraws,
      drawDate,
      plays,
      getEffectiveMaxBet,
      currencyOverride,
    ]
  );

  const expandTripleSpecialTokens = (
    raw: string,
    mode: TripleSpecialMode
  ): {triples?: string[]; error?: string} => {
    const clean = raw.trim().toUpperCase();
    if (mode === 'permuta') {
      const norm = clean.length <= 2 ? clean.padStart(3, '0') : clean;
      if (!/^\d{3}$/.test(norm)) {
        return {error: 'Permuta requiere un número de 3 dígitos (ej: 123).'};
      }
      const [a, b, c] = norm.split('');
      const perms = new Set<string>([
        `${a}${b}${c}`,
        `${a}${c}${b}`,
        `${b}${a}${c}`,
        `${b}${c}${a}`,
        `${c}${a}${b}`,
        `${c}${b}${a}`,
      ]);
      return {triples: Array.from(perms).sort()};
    }

    if (mode === 'serie') {
      if (/^\d[X\-*?]\d$/.test(clean)) {
        const list: string[] = [];
        for (let d = 0; d <= 9; d++) list.push(`${clean[0]}${d}${clean[2]}`);
        return {triples: list};
      }
      if (/^[X\-*?]\d{2}$/.test(clean)) {
        const list: string[] = [];
        for (let d = 0; d <= 9; d++) list.push(`${d}${clean.slice(1)}`);
        return {triples: list};
      }
      let term = clean;
      if (term.length === 3) term = term.slice(1);
      else if (term.length === 1) term = `0${term}`;
      if (/^\d{2}$/.test(term)) {
        const list: string[] = [];
        for (let d = 0; d <= 9; d++) list.push(`${d}${term}`);
        return {triples: list};
      }
      return {error: 'Serie requiere terminal de 2 dígitos (ej: 25 -> 025..925) o 1X4.'};
    }

    if (mode === 'punta_cola') {
      const norm = clean.length <= 2 ? clean.padStart(3, '0') : clean;
      if (!/^\d{3}$/.test(norm)) {
        return {error: 'Punta y Cola requiere un número de 3 dígitos (ej: 456).'};
      }
      const punta = norm.slice(0, 2);
      const cola = norm.slice(1, 3);
      const set = new Set<string>();
      for (let d = 0; d <= 9; d++) {
        set.add(`${punta}${d}`);
        set.add(`${d}${cola}`);
      }
      return {triples: Array.from(set).sort()};
    }

    if (mode === 'barrida') {
      if (/[- .\/]/.test(clean)) {
        const parts = clean.split(/[- .\/]+/).filter(Boolean);
        if (parts.length >= 2) {
          let start = Number.parseInt(parts[0], 10);
          let end = Number.parseInt(parts[1], 10);
          if (Number.isFinite(start) && Number.isFinite(end)) {
            if (start > end) [start, end] = [end, start];
            if (end - start > 100) {
              return {error: 'El rango de la barrida no puede superar 100 triples.'};
            }
            const list: string[] = [];
            for (let i = start; i <= end; i++) {
              if (i >= 0 && i <= 999) list.push(String(i).padStart(3, '0'));
            }
            return {triples: list};
          }
        }
      }
      if (/^\d{2}$/.test(clean)) {
        const list: string[] = [];
        for (let d = 0; d <= 9; d++) list.push(`${clean}${d}`);
        return {triples: list};
      }
      if (/^\d$/.test(clean)) {
        const list: string[] = [];
        for (let d = 0; d <= 9; d++) list.push(`${clean}0${d}`);
        return {triples: list};
      }
      return {error: 'Barrida requiere un rango (ej: 100-110) o decena (ej: 12).'};
    }

    if (mode === 'terminales') {
      const tokens = clean
        .split(/[,\s;]+/)
        .map((t) => t.trim())
        .filter(Boolean);
      if (tokens.length === 0) {
        return {error: 'Terminales requiere al menos un número de 2 dígitos (ej: 25,35,98).'};
      }
      const unique = new Set<string>();
      const list: string[] = [];
      for (const tok of tokens) {
        let term = tok;
        if (/^\d$/.test(term)) term = `0${term}`;
        else if (/^\d{3}$/.test(term)) term = term.slice(1);
        if (!/^\d{2}$/.test(term)) {
          return {error: `Terminal inválido (${tok}). Usa terminales de 2 dígitos (ej: 25,35,98).`};
        }
        if (!unique.has(term)) {
          unique.add(term);
          list.push(term);
        }
      }
      return {triples: list};
    }

    if (mode === 'extremo') {
      let first = '';
      let last = '';
      if (/^\d[X\-* ?]\d$/.test(clean)) {
        first = clean[0];
        last = clean[2];
      } else if (/^\d{2}$/.test(clean)) {
        first = clean[0];
        last = clean[1];
      } else {
        const parts = clean.split(/\s+/).filter(Boolean);
        if (parts.length >= 2 && /^\d/.test(parts[0]) && /^\d/.test(parts[1])) {
          first = parts[0][0];
          last = parts[1][0];
        }
      }
      if (/^\d$/.test(first) && /^\d$/.test(last)) {
        const list: string[] = [];
        for (let d = 0; d <= 9; d++) list.push(`${first}${d}${last}`);
        return {triples: list};
      }
      return {error: 'Extremo requiere 2 dígitos extremos (ej: 1 3 o 1X3 -> 103..193).'};
    }

    return {error: 'Modalidad de triple no reconocida.'};
  };

  const handleQuickFormSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const raw = animalInput.trim();
    if (!raw) {
      if (isComboModeActive && comboSlots.length === requiredComboCount) {
        addComboPlay(comboSlots);
      }
      return;
    }

    if (centerMode === 'triples' && tripleSpecialMode) {
      const res = expandTripleSpecialTokens(raw, tripleSpecialMode);
      if (res.error || !res.triples || res.triples.length === 0) {
        setFeedback({
          type: 'error',
          text: res.error || 'No se generaron combinaciones válidas.',
        });
        return;
      }
      if (tripleSpecialMode === 'terminales') {
        const ok = addTerminalPlays(res.triples);
        if (ok) {
          setAnimalInput('');
        }
        animalInputRef.current?.focus();
        return;
      }
      addAnimalPlay(res.triples);
      setAnimalInput('');
      animalInputRef.current?.focus();
      return;
    }

    const tokens = raw
      .split(/[-,\s;]+/)
      .map((s) => s.trim())
      .filter(Boolean);

    if (isComboModeActive) {
      if (tokens.length === requiredComboCount) {
        const ok = addComboPlay(tokens);
        if (ok) setAnimalInput('');
      } else if (tokens.length === 1) {
        const nextCombined = [...comboSlots, tokens[0]];
        if (nextCombined.length === requiredComboCount) {
          const ok = addComboPlay(nextCombined);
          if (ok) setAnimalInput('');
        } else {
          toggleComboBoardToken(tokens[0]);
          setAnimalInput('');
        }
      } else {
        setFeedback({
          type: 'error',
          text: `Ingresa ${requiredComboCount} números separados por espacio (ej. 05 12 24).`,
        });
      }
      animalInputRef.current?.focus();
      return;
    }

    if (centerMode === 'triples') {
      const tripleTokens: string[] = [];
      const terminalTokens: string[] = [];
      for (const tok of tokens) {
        if (/^\d{3}$/.test(tok)) {
          tripleTokens.push(tok);
        } else if (/^\d{2}$/.test(tok)) {
          terminalTokens.push(tok);
        } else {
          setFeedback({
            type: 'error',
            text: `En Triples usa 3 dígitos para Triple (ej: 234, 001) o 2 dígitos para Terminal (ej: 34). ("${tok}" no es válido).`,
          });
          animalInputRef.current?.focus();
          return;
        }
      }
      if (tripleTokens.length > 0) {
        addAnimalPlay(tripleTokens);
      }
      if (terminalTokens.length > 0) {
        addTerminalPlays(terminalTokens);
      }
      setAnimalInput('');
      animalInputRef.current?.focus();
      return;
    }

    addAnimalPlay(tokens);
    setAnimalInput('');
    animalInputRef.current?.focus();
  };

  const totalAmount = useMemo(() => plays.reduce((sum, p) => sum + p.amount, 0), [plays]);
  const maxPotentialPrize = useMemo(
    () => plays.reduce((sum, p) => sum + p.amount * p.payout_multiplier, 0),
    [plays]
  );

  const comboPreviewStats = useMemo(() => {
    if (!activeComboProduct) return null;
    const amt = Number(amountInput);
    const validAmt = Number.isFinite(amt) && amt > 0 ? amt : 0;
    const comboNum =
      comboSlots.length === requiredComboCount
        ? formatPlayCombination(sortCombinationTokens(comboSlots))
        : '';
    const maxBet = getEffectiveMaxBet(activeComboProduct, comboNum);
    const refProd = activeComboProduct.producto_referencia_id
      ? activeProducts.find((p) => p.id === activeComboProduct.producto_referencia_id)
      : activeComboProduct;
    const firstSelectedTime = selectedComboDraws[0]?.draw_time;
    const windowInfo =
      refProd && firstSelectedTime
        ? getTripletaDrawWindow(
            refProd.draw_times,
            drawDate,
            firstSelectedTime,
            TRIPLETA_DRAW_WINDOW
          )
        : null;
    return {
      product: activeComboProduct,
      maxBet,
      potentialPayout: validAmt * activeComboProduct.payout_multiplier,
      windowInfo,
    };
  }, [
    activeComboProduct,
    amountInput,
    comboSlots,
    requiredComboCount,
    getEffectiveMaxBet,
    activeProducts,
    selectedComboDraws,
    drawDate,
  ]);

  const handleSellTicket = useCallback(async () => {
    if (plays.length === 0 || selling) return;
    if (!canSellDollars && currencyOverride !== 'Bs.') {
      setFeedback({
        type: 'error',
        text: 'La venta en dólares ($ USD) está deshabilitada para tu nivel por el Máster.',
      });
      return;
    }
    setFeedback(null);
    setSelling(true);
    try {
      const effectiveCurrency = canSellDollars ? currencyOverride : 'Bs.';
      const res = await api.createTicket({
        agency_id: selectedAgencyId,
        currency: effectiveCurrency,
        items: plays.map((p) => ({
          product_id: p.product_id,
          draw_date: p.draw_date,
          draw_time: p.draw_time,
          animal_number: p.animal_number,
          ...(p.selections && p.selections.length > 0 ? {selections: p.selections} : {}),
          amount: p.amount,
        })),
      });
      setLastSoldTicket(res.ticket);
      setPlays([]);
      setComboSlots([]);
      setFeedback({
        type: 'success',
        text: `Ticket ${res.ticket.serial} vendido · ${formatMoney(
          res.ticket.total_amount,
          res.ticket.currency
        )}`,
      });
      await onTicketSold();
      if (printerSettings.auto_print === 1) {
        onPrintTicket(res.ticket);
      }
      animalInputRef.current?.focus();
    } catch (err) {
      setFeedback({
        type: 'error',
        text: err instanceof Error ? err.message : 'No se pudo procesar la venta.',
      });
    } finally {
      setSelling(false);
    }
  }, [plays, selling, canSellDollars, currencyOverride, selectedAgencyId, onTicketSold, printerSettings.auto_print, onPrintTicket]);

  // Hotkeys: Triples modalities (F2..F11), Sell & Print (F2 outside Triples / F12), F8 Reprint Last
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (centerMode === 'triples') {
        if (e.key === 'F2') {
          e.preventDefault();
          toggleTripleSpecialMode('serie');
          return;
        }
        if (e.key === 'F3') {
          e.preventDefault();
          toggleTripleSpecialMode('permuta');
          return;
        }
        if (e.key === 'F4') {
          e.preventDefault();
          toggleTripleSpecialMode('punta_cola');
          return;
        }
        if (e.key === 'F6') {
          e.preventDefault();
          toggleTripleSpecialMode('barrida');
          return;
        }
        if (e.key === 'F9') {
          e.preventDefault();
          toggleTripleSpecialMode('terminales');
          return;
        }
        if (e.key === 'F11') {
          e.preventDefault();
          toggleTripleSpecialMode('extremo');
          return;
        }
        if (e.key === 'F12') {
          e.preventDefault();
          handleSellTicket();
          return;
        }
      } else {
        if (e.key === 'F2' || e.key === 'F12') {
          e.preventDefault();
          handleSellTicket();
          return;
        }
      }
      if (e.key === 'F8' && lastSoldTicket) {
        e.preventDefault();
        onPrintTicket(lastSoldTicket);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [centerMode, toggleTripleSpecialMode, handleSellTicket, lastSoldTicket, onPrintTicket]);

  const openActionModal = (mode: QuickModalMode) => {
    setModalMode(mode);
    setTicketQuery('');
    setFoundTicket(null);
    setModalError(null);
    setModalSuccess(null);
  };

  const handleModalTicketSearch = async (e: React.FormEvent) => {
    e.preventDefault();
    setModalError(null);
    setModalSuccess(null);
    setFoundTicket(null);
    setModalBusy(true);
    try {
      const res = await api.verifyTicket(ticketQuery);
      setFoundTicket(res.ticket);
    } catch (err) {
      setModalError(err instanceof Error ? err.message : 'Ticket no encontrado.');
    } finally {
      setModalBusy(false);
    }
  };

  const handleModalPay = async () => {
    if (!foundTicket) return;
    setModalBusy(true);
    setModalError(null);
    try {
      const res = await api.payTicket(foundTicket.id);
      setFoundTicket(res.ticket);
      setModalSuccess(`Premio pagado: ${formatMoney(res.ticket.total_prize, res.ticket.currency)}`);
      await onTicketSold();
    } catch (err) {
      setModalError(err instanceof Error ? err.message : 'Error al pagar premio.');
    } finally {
      setModalBusy(false);
    }
  };

  const handleModalVoid = async () => {
    if (!foundTicket) return;
    setModalBusy(true);
    setModalError(null);
    try {
      const res = await api.voidTicket(foundTicket.id, voidReason);
      setFoundTicket(res.ticket);
      setModalSuccess(`Ticket ${res.ticket.serial} anulado correctamente.`);
      await onTicketSold();
    } catch (err) {
      setModalError(err instanceof Error ? err.message : 'Error al anular ticket.');
    } finally {
      setModalBusy(false);
    }
  };

  const handleModalCloneToSlip = () => {
    if (!foundTicket || foundTicket.items.length === 0) return;
    const targetDraws = allDrawOptions.filter((o) => !o.closed && selectedDrawKeys.includes(o.key));
    const cloned: DraftPlay[] = [];

    for (const item of foundTicket.items) {
      // If user has checked draws, clone to first matching product draw or keep original open draws
      const matchingChecked = targetDraws.filter((d) => d.product.id === item.product_id);
      if (matchingChecked.length > 0) {
        for (const draw of matchingChecked) {
          cloned.push({
            key: `${draw.product.id}-${drawDate}-${draw.draw_time}-${item.animal_number}`,
            product_id: draw.product.id,
            product_name: draw.product.name,
            product_code: draw.product.code,
            game_type_code: item.game_type_code,
            game_type_name: item.game_type_name,
            selections: item.selections,
            draw_date: drawDate,
            draw_time: draw.draw_time,
            animal_number: item.animal_number,
            animal_name: item.animal_name,
            amount: item.amount,
            payout_multiplier: draw.product.payout_multiplier,
            currency: currencyOverride || draw.product.currency,
          });
        }
      } else {
        const prod = activeProducts.find((p) => p.id === item.product_id);
        const openForProd = allDrawOptions.find(
          (o) => !o.closed && o.product.id === item.product_id
        );
        const chosenTime = openForProd ? openForProd.draw_time : item.draw_time;
        cloned.push({
          key: `${item.product_id}-${drawDate}-${chosenTime}-${item.animal_number}`,
          product_id: item.product_id,
          product_name: prod?.name ?? item.product_name,
          product_code: prod?.code ?? item.product_code,
          game_type_code: item.game_type_code,
          game_type_name: item.game_type_name,
          selections: item.selections,
          draw_date: drawDate,
          draw_time: chosenTime,
          animal_number: item.animal_number,
          animal_name: item.animal_name,
          amount: item.amount,
          payout_multiplier: prod?.payout_multiplier ?? item.payout_multiplier,
          currency: currencyOverride || prod?.currency || 'Bs.',
        });
      }
    }

    setPlays(cloned);
    setFeedback({
      type: 'success',
      text: `Se cargaron ${cloned.length} jugadas del ticket ${foundTicket.serial}.`,
    });
    setModalMode(null);
  };

  const countAnimalInSlip = useCallback(
    (num: string) =>
      plays.filter(
        (p) =>
          p.animal_number === num ||
          (Array.isArray(p.selections) && p.selections.includes(num))
      ).length,
    [plays]
  );

  const handleBoardClick = (num: string) => {
    if (isComboModeActive) {
      toggleComboBoardToken(num);
    } else {
      addAnimalPlay(num);
    }
  };

  if (activeProducts.length === 0) {
    return (
      <div className="rounded-xl border border-white/10 bg-[#1c2033] p-10 text-center text-sm text-slate-300">
        No hay productos de lotería activos. Activa o agrega un producto en el panel de Banca.
      </div>
    );
  }

  return (
    <>
      {/* =====================================================================
          MOBILE THUMB-FIRST SINGLE-SCREEN POS (< 1024px)
          ===================================================================== */}
      <div className="flex flex-col gap-2.5 lg:hidden">
        {/* 1. Mode Switcher + Currency + Sync */}
        <div className="flex items-center justify-between gap-2">
          <div className="flex flex-1 items-center gap-1 overflow-x-auto rounded-xl border border-white/10 bg-[#1a1f33] p-1">
            {(
              [
                {id: 'animalitos', label: 'Animalitos'},
                {id: 'triples', label: 'Triples'},
                {id: 'tripleta', label: 'Tripleta'},
                ...(otherModeProducts.length > 0
                  ? [{id: 'otros' as CenterMode, label: 'Otros'}]
                  : []),
              ] as {id: CenterMode; label: string}[]
            ).map((m) => (
              <button
                key={m.id}
                type="button"
                onClick={() => {
                  switchCenterMode(m.id);
                  if (m.id === 'triples') setShowMobileKeypad(true);
                }}
                className={`min-h-[38px] flex-1 rounded-lg px-2.5 py-1.5 text-xs font-bold transition-colors whitespace-nowrap ${
                  centerMode === m.id
                    ? m.id === 'tripleta'
                      ? 'bg-amber-500 text-slate-950'
                      : 'bg-indigo-600 text-white'
                    : 'text-slate-300 hover:bg-white/[0.06]'
                }`}
              >
                {m.label}
              </button>
            ))}
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            {canSellDollars && (
              <button
                type="button"
                onClick={() => setCurrencyOverride((c) => (c === 'Bs.' ? '$' : 'Bs.'))}
                className="min-h-[42px] rounded-xl border border-white/15 bg-[#1a1f33] px-3 text-xs font-extrabold text-emerald-300 whitespace-nowrap"
              >
                {currencyOverride === '$' ? '$ USD' : 'Bs.'}
              </button>
            )}
            <button
              type="button"
              disabled={syncingPos}
              onClick={handleSyncPos}
              aria-label="Sincronizar sorteos y cupos"
              className="flex min-h-[42px] min-w-[42px] items-center justify-center rounded-xl border border-cyan-400/30 bg-cyan-500/10 text-cyan-200 disabled:opacity-50"
            >
              <RefreshCw className={`h-4 w-4 ${syncingPos ? 'animate-spin' : ''}`} />
            </button>
          </div>
        </div>

        {/* Agency selector for non-agencia roles */}
        {currentUser.role !== 'agencia' && (
          <select
            value={selectedAgencyId}
            onChange={(e) => setSelectedAgencyId(Number(e.target.value))}
            className="min-h-[42px] w-full rounded-xl border border-white/15 bg-[#1a1f33] px-3 text-xs font-semibold text-white"
          >
            {agencies.map((ag) => (
              <option key={ag.id} value={ag.id}>
                Taquilla: {ag.name}
              </option>
            ))}
          </select>
        )}

        {/* 2. Active Draws Summary + Prominent Choose Lotteries Button */}
        <div className="rounded-xl border border-white/10 bg-[#1a1f33] p-2.5 space-y-2.5">
          <div className="min-w-0">
            <div className="text-[11px] font-medium text-slate-400">
              Sorteos seleccionados · {selectedDrawOptions.length} activos
            </div>
            <div className="truncate text-xs font-bold text-white">
              {selectedDrawOptions.length === 0
                ? 'Toca Elegir loterías para comenzar'
                : selectedDrawOptions.length === 1
                ? `${selectedDrawOptions[0].product.name} · ${formatDrawTime12h(
                    selectedDrawOptions[0].draw_time
                  )}`
                : `${selectedDrawOptions[0].product.name} ${formatDrawTime12h(
                    selectedDrawOptions[0].draw_time
                  )} +${selectedDrawOptions.length - 1} más`}
            </div>
          </div>
          <button
            type="button"
            onClick={() => setMobileDrawsSheetOpen(true)}
            className="flex min-h-[48px] w-full items-center justify-center rounded-xl border border-indigo-400/50 bg-indigo-500/25 px-4 py-2.5 text-sm font-extrabold text-indigo-50 shadow-sm transition-colors hover:bg-indigo-500/35 active:scale-[0.99]"
          >
            Elegir loterías
          </button>
        </div>

        {/* 3. Fast Entry + Quick Amount Chips + Optional Built-In Keypad */}
        <div className="rounded-xl border border-white/10 bg-[#1b2034] p-2.5 space-y-2">
          <form onSubmit={handleQuickFormSubmit} className="flex items-center gap-2">
            <div className="flex-1">
              <input
                type="text"
                inputMode={centerMode === 'animalitos' ? 'numeric' : 'text'}
                value={animalInput}
                onChange={(e) => setAnimalInput(e.target.value)}
                placeholder={
                  isComboModeActive
                    ? 'Ej: 05 12 24'
                    : centerMode === 'triples'
                    ? 'Triple (234) o Term (34)'
                    : centerMode === 'terminales'
                    ? 'Terminal (ej. 34)'
                    : 'No. (0, 05, 12)'
                }
                className="min-h-[44px] w-full rounded-lg border border-white/15 bg-[#111524] px-3 font-mono text-base font-bold text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
              />
            </div>
            <div className="relative w-28 shrink-0">
              <span className="pointer-events-none absolute left-2.5 top-1/2 -translate-y-1/2 text-xs font-bold text-slate-400">
                {currencyOverride}
              </span>
              <input
                type="number"
                inputMode="decimal"
                step="1"
                min="1"
                value={amountInput}
                onChange={(e) => setAmountInput(e.target.value)}
                aria-label="Monto de apuesta"
                className="min-h-[44px] w-full rounded-lg border border-white/15 bg-[#111524] py-2 pl-9 pr-2 font-mono text-base font-bold text-white tabular-nums focus:border-emerald-400 focus:outline-none"
              />
            </div>
            <button
              type="submit"
              aria-label="Agregar jugada"
              className="flex min-h-[44px] min-w-[44px] shrink-0 items-center justify-center rounded-lg bg-emerald-500 text-white shadow hover:bg-emerald-400"
            >
              <Plus className="h-5 w-5" />
            </button>
          </form>

          {/* Keypad Toggle */}
          <button
            type="button"
            onClick={() => setShowMobileKeypad((v) => !v)}
            className={`min-h-[38px] w-full rounded-lg border px-3 text-xs font-bold transition-colors ${
              showMobileKeypad
                ? 'border-indigo-400 bg-indigo-500/25 text-indigo-100'
                : 'border-white/10 bg-[#121624] text-slate-300'
            }`}
          >
            {showMobileKeypad ? 'Ocultar teclado' : 'Teclado'}
          </button>

          {showMobileKeypad && (
            <div className="grid grid-cols-4 gap-1.5 pt-1">
              {['1', '2', '3', 'BACK', '4', '5', '6', ' ', '7', '8', '9', '-', 'CLEAR', '0', '00', 'ADD'].map(
                (key) => {
                  if (key === 'ADD') {
                    return (
                      <button
                        key={key}
                        type="button"
                        onClick={() =>
                          handleQuickFormSubmit({preventDefault: () => {}} as React.FormEvent)
                        }
                        className="min-h-[44px] rounded-lg bg-emerald-600 text-xs font-extrabold text-white active:scale-[0.98]"
                      >
                        Agregar
                      </button>
                    );
                  }
                  const label =
                    key === 'BACK'
                      ? '⌫'
                      : key === 'CLEAR'
                      ? 'Limpiar'
                      : key === ' '
                      ? 'Espacio'
                      : key;
                  return (
                    <button
                      key={key}
                      type="button"
                      onClick={() => handleMobileKeypadInput(key)}
                      className="min-h-[44px] rounded-lg border border-white/10 bg-[#121624] font-mono text-sm font-bold text-white active:bg-white/15"
                    >
                      {label}
                    </button>
                  );
                }
              )}
            </div>
          )}
        </div>

        {/* Inline feedback message */}
        {feedback && (
          <div
            className={`rounded-xl border px-3 py-2 text-xs font-medium ${
              feedback.type === 'error'
                ? 'border-rose-500/40 bg-rose-500/15 text-rose-200'
                : 'border-emerald-400/40 bg-emerald-500/15 text-emerald-100'
            }`}
          >
            {feedback.text}
          </div>
        )}

        {/* 4. Central Interactive Area: Triples Modes OR Touch Animalitos Board */}
        {centerMode === 'triples' ? (
          <section className="rounded-xl border border-indigo-400/30 bg-[#161426] p-3 space-y-2.5">
            <div className="flex items-center justify-between text-xs">
              <span className="font-bold text-white">Modalidad de Triples</span>
              {tripleSpecialMode && (
                <button
                  type="button"
                  onClick={() => setTripleSpecialMode('')}
                  className="rounded-md border border-indigo-400/35 bg-indigo-500/20 px-2.5 py-1 text-[11px] font-bold text-indigo-100"
                >
                  Modo Directo
                </button>
              )}
            </div>

            <div className="grid grid-cols-2 gap-2">
              {(
                [
                  {id: 'serie', label: 'Serie'},
                  {id: 'permuta', label: 'Permuta'},
                  {id: 'punta_cola', label: 'Punta y Cola'},
                  {id: 'barrida', label: 'Barrida'},
                  {id: 'terminales', label: 'Terminales (00-99)'},
                  {id: 'extremo', label: 'Extremo'},
                ] as const
              ).map((btn) => {
                const isActive = tripleSpecialMode === btn.id;
                return (
                  <button
                    key={btn.id}
                    type="button"
                    onClick={() => toggleTripleSpecialMode(btn.id)}
                    className={`min-h-[44px] rounded-xl border px-3 py-2 text-left text-xs font-bold transition-colors ${
                      isActive
                        ? 'border-indigo-400 bg-indigo-500/25 text-white'
                        : 'border-white/10 bg-[#1d1a33] text-slate-200'
                    }`}
                  >
                    {btn.label}
                  </button>
                );
              })}
            </div>

            <div className="rounded-lg border border-white/10 bg-[#111524] px-3 py-2 text-[11px] text-slate-300">
              {tripleSpecialMode === 'permuta'
                ? 'Permuta: escribe 3 dígitos (ej: 123) para generar sus combinaciones.'
                : tripleSpecialMode === 'serie'
                ? 'Serie: escribe 2 dígitos (ej: 25) para jugar 025..925.'
                : tripleSpecialMode === 'punta_cola'
                ? 'Punta y Cola: escribe 3 dígitos (ej: 456).'
                : tripleSpecialMode === 'barrida'
                ? 'Barrida: escribe un rango (ej: 100-110) o decena (12).'
                : tripleSpecialMode === 'terminales'
                ? 'Terminales (60x): escribe 2 dígitos (ej: 34) para apostar al Terminal.'
                : tripleSpecialMode === 'extremo'
                ? 'Extremo: escribe 2 dígitos extremos (ej: 1 3).'
                : 'Triples: 3 dígitos (234) = Triple · 2 dígitos (34) = Terminal.'}
            </div>
          </section>
        ) : !boardModel.hasProduct ? (
          <section className="rounded-xl border border-dashed border-white/15 bg-[#111724] p-4 text-center">
            <div className="text-xs font-bold text-slate-200">Ninguna lotería seleccionada</div>
            <div className="mt-1 text-[11px] text-slate-400">
              Toca <span className="font-semibold text-indigo-300">Elegir loterías</span> para seleccionar un sorteo y ver sus números.
            </div>
          </section>
        ) : (
          <section className="rounded-xl border border-white/15 bg-[#111724] p-2.5 space-y-2.5">
            <div className="flex items-center justify-between gap-2 text-xs text-slate-300">
              <div className="min-w-0">
                <div className="truncate font-bold text-white">{boardModel.productName}</div>
                <div className="font-mono text-[11px] text-emerald-300 tabular-nums">
                  {boardModel.exactCount} {boardModel.isTerminalBoard ? 'terminales' : 'figuras'}
                </div>
              </div>
              <button
                type="button"
                onClick={() => setMobileBoardExpanded((v) => !v)}
                className="inline-flex min-h-[36px] shrink-0 items-center gap-1 rounded-lg border border-white/15 bg-[#182032] px-2.5 py-1 text-[11px] font-bold text-slate-200 transition-colors hover:bg-[#202a42]"
              >
                <span>{mobileBoardExpanded ? 'Ocultar tablero' : 'Ver tablero'}</span>
                <ChevronDown
                  className={`h-3.5 w-3.5 transition-transform ${
                    mobileBoardExpanded ? 'rotate-180' : ''
                  }`}
                />
              </button>
            </div>

            {/* Combo / Tripleta progress bar on mobile */}
            {isComboModeActive && (
              <div className="space-y-2 rounded-xl border border-amber-400/35 bg-[#171c2e] p-2.5 text-xs">
                <div className="flex items-center justify-between">
                  <span className="font-bold text-amber-300">
                    Tripleta ({comboSlots.length}/{requiredComboCount})
                  </span>
                  {comboSlots.length > 0 && (
                    <button
                      type="button"
                      onClick={() => setComboSlots([])}
                      className="font-semibold text-rose-300"
                    >
                      Limpiar
                    </button>
                  )}
                </div>
                <div className="grid grid-cols-3 gap-1.5">
                  {Array.from({length: requiredComboCount}).map((_, idx) => {
                    const tok = comboSlots[idx];
                    return (
                      <button
                        key={idx}
                        type="button"
                        disabled={!tok}
                        onClick={() =>
                          tok &&
                          setComboSlots((prev) => prev.filter((_, slotIdx) => slotIdx !== idx))
                        }
                        className={`min-h-[44px] rounded-lg border px-2 py-1 text-left ${
                          tok
                            ? 'border-amber-400/60 bg-amber-500/15 text-white'
                            : 'border-dashed border-white/15 bg-[#111524] text-slate-500'
                        }`}
                      >
                        <div className="font-mono text-xs font-extrabold tabular-nums">
                          {tok ? `#${tok}` : `Sel. ${idx + 1}`}
                        </div>
                      </button>
                    );
                  })}
                </div>
                <button
                  type="button"
                  disabled={comboSlots.length !== requiredComboCount}
                  onClick={() => addComboPlay(comboSlots)}
                  className="btn-emerald min-h-[44px] w-full rounded-lg border border-emerald-400/30 px-3 py-2 text-xs font-bold text-white disabled:opacity-45"
                >
                  Agregar Tripleta al Ticket
                </button>
              </div>
            )}

            {/* Mobile Multi-Select Dropdown Trigger for Number/Animalito Selection */}
            <button
              type="button"
              onClick={() => {
                setMobileNumberFilter('');
                setMobileNumbersSheetOpen(true);
              }}
              aria-label="Lista desplegable de números"
              className="flex min-h-[46px] w-full items-center justify-between gap-2 rounded-xl border border-indigo-400/40 bg-[#182032] px-3.5 text-left text-sm font-bold text-white transition-colors hover:border-emerald-400"
            >
              <span className="truncate">
                {isComboModeActive
                  ? `Elegir figuras (${comboSlots.length}/${requiredComboCount})...`
                  : mobileNumberChecks.length > 0
                  ? `${mobileNumberChecks.length} seleccionados · Toca para agregar`
                  : boardModel.isTerminalBoard
                  ? 'Elegir terminales (uno, varios o todos)...'
                  : 'Elegir número o figura (varios o todos)...'}
              </span>
              <ChevronDown className="h-4 w-4 shrink-0 text-indigo-300" />
            </button>

            {mobileBoardExpanded && (
              <div className="space-y-2 pt-0.5">
                {/* 0 / 00 Top Touch Row */}
            {(boardModel.zero || boardModel.doubleZero) && (
              <div
                className={`grid gap-1.5 ${
                  boardModel.zero && boardModel.doubleZero ? 'grid-cols-2' : 'grid-cols-1'
                }`}
              >
                {[boardModel.zero, boardModel.doubleZero]
                  .filter((entry): entry is AnimalitoEntry => Boolean(entry))
                  .map((entry) => {
                    const count = countAnimalInSlip(entry.number);
                    const comboIdx = comboSlots.indexOf(entry.number);
                    return (
                      <button
                        key={entry.number}
                        type="button"
                        onClick={() => handleBoardClick(entry.number)}
                        className={`flex min-h-[52px] items-center justify-between rounded-xl border px-3 py-2 text-left transition-colors active:scale-[0.98] ${
                          comboIdx >= 0
                            ? 'border-amber-400 bg-amber-500/20 text-white'
                            : count > 0
                            ? 'border-emerald-400 bg-emerald-500/20 text-white'
                            : 'border-white/10 bg-[#182032] text-slate-100'
                        }`}
                      >
                        <div className="flex min-w-0 items-center gap-2">
                          {entry.image_url?.trim() && (
                            <img
                              src={entry.image_url}
                              alt={entry.name}
                              referrerPolicy="no-referrer"
                              className="h-8 w-8 shrink-0 rounded-full border border-indigo-400/50 object-cover"
                            />
                          )}
                          <div className="min-w-0">
                            <div className="font-mono text-base font-extrabold leading-none tabular-nums">
                              {entry.number}
                            </div>
                            <div className="mt-0.5 truncate text-[11px] font-semibold text-slate-300">
                              {entry.name}
                            </div>
                          </div>
                        </div>
                        {comboIdx >= 0 ? (
                          <span className="font-mono text-xs font-extrabold text-amber-300">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="font-mono text-xs font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </button>
                    );
                  })}
              </div>
            )}

            {/* Comodines */}
            {boardModel.comodines.length > 0 && (
              <div className="grid grid-cols-2 gap-1.5">
                {boardModel.comodines.map((entry) => {
                  const count = countAnimalInSlip(entry.number);
                  const comboIdx = comboSlots.indexOf(entry.number);
                  return (
                    <button
                      key={entry.number}
                      type="button"
                      onClick={() => handleBoardClick(entry.number)}
                      className={`flex min-h-[52px] items-center justify-between rounded-xl border px-3 py-2 text-left active:scale-[0.98] ${
                        comboIdx >= 0
                          ? 'border-amber-400 bg-amber-500/20 text-white'
                          : count > 0
                          ? 'border-emerald-400 bg-emerald-500/20 text-white'
                          : 'border-amber-400/30 bg-[#1b2234] text-amber-100'
                      }`}
                    >
                      <div className="min-w-0">
                        <div className="font-mono text-sm font-extrabold text-amber-300 tabular-nums">
                          {entry.number}
                        </div>
                        <div className="truncate text-[10px] font-semibold text-slate-200">
                          {entry.name}
                        </div>
                      </div>
                      {comboIdx >= 0 ? (
                        <span className="font-mono text-xs font-extrabold text-amber-300">
                          #{comboIdx + 1}
                        </span>
                      ) : (
                        count > 0 && (
                          <span className="font-mono text-xs font-extrabold text-emerald-300 tabular-nums">
                            x{count}
                          </span>
                        )
                      )}
                    </button>
                  );
                })}
              </div>
            )}

            {/* Main Touch Grid (5-col for 00-99 Terminals, 3-col for Animalitos) */}
            <div className={boardModel.isTerminalBoard ? 'grid grid-cols-5 gap-1.5' : 'grid grid-cols-3 gap-1.5'}>
              {boardModel.mainEntries.map((animal) => {
                const count = countAnimalInSlip(animal.number);
                const comboIdx = comboSlots.indexOf(animal.number);
                const hasImg = Boolean(animal.image_url?.trim());
                return (
                  <button
                    key={animal.number}
                    type="button"
                    onClick={() => handleBoardClick(animal.number)}
                    className={`relative flex transition-colors active:scale-[0.97] ${
                      boardModel.isTerminalBoard
                        ? 'min-h-[44px] flex-col items-center justify-center rounded-xl border px-1 py-1.5 text-center'
                        : hasImg
                        ? 'min-h-[54px] flex-col items-center justify-center rounded-xl border px-1.5 py-2 text-center'
                        : 'min-h-[54px] items-center justify-between rounded-xl border px-2.5 py-2 text-left'
                    } ${
                      comboIdx >= 0
                        ? 'border-amber-400 bg-amber-500/20 text-white'
                        : count > 0
                        ? 'border-emerald-400 bg-emerald-500/20 text-white'
                        : 'border-white/10 bg-[#182032] text-slate-100'
                    }`}
                  >
                    {boardModel.isTerminalBoard ? (
                      <>
                        <span className="font-mono text-sm font-extrabold leading-none text-white tabular-nums">
                          {animal.number}
                        </span>
                        {comboIdx >= 0 ? (
                          <span className="mt-0.5 font-mono text-[9px] font-extrabold text-amber-300">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="mt-0.5 font-mono text-[9px] font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    ) : hasImg ? (
                      <>
                        <div className="h-9 w-9 overflow-hidden rounded-full border border-indigo-400/50 bg-[#0d1322]">
                          <img
                            src={animal.image_url!}
                            alt={animal.name}
                            referrerPolicy="no-referrer"
                            className="h-full w-full object-cover"
                          />
                        </div>
                        <div className="mt-1 font-mono text-xs font-extrabold leading-none text-white tabular-nums">
                          {animal.number}
                        </div>
                        <div className="mt-0.5 w-full truncate text-[9px] font-semibold text-slate-300">
                          {animal.name}
                        </div>
                        {comboIdx >= 0 ? (
                          <span className="absolute right-1.5 top-1 font-mono text-[10px] font-extrabold text-amber-300">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="absolute right-1.5 top-1 font-mono text-[10px] font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    ) : (
                      <>
                        <div className="min-w-0">
                          <div className="font-mono text-sm font-extrabold leading-tight text-white tabular-nums">
                            {animal.number}
                          </div>
                          <div className="truncate text-[10px] font-medium leading-tight text-slate-300">
                            {animal.name}
                          </div>
                        </div>
                        {comboIdx >= 0 ? (
                          <span className="ml-1 shrink-0 font-mono text-[10px] font-extrabold text-amber-300">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="ml-1 shrink-0 font-mono text-[11px] font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    )}
                  </button>
                );
              })}
            </div>
              </div>
            )}
          </section>
        )}

        {/* 5. Quick Taquilla Actions Row */}
        <div className="grid grid-cols-4 gap-2">
          <button
            type="button"
            onClick={() => openActionModal('pagar')}
            className="flex min-h-[46px] flex-col items-center justify-center gap-0.5 rounded-xl border border-white/10 bg-[#1a1f33] px-1 py-1.5 text-[11px] font-bold text-slate-200"
          >
            <CheckCircle2 className="h-4 w-4 text-emerald-400" />
            Pagar
          </button>
          <button
            type="button"
            onClick={() => openActionModal('anula')}
            className="flex min-h-[46px] flex-col items-center justify-center gap-0.5 rounded-xl border border-white/10 bg-[#1a1f33] px-1 py-1.5 text-[11px] font-bold text-slate-200"
          >
            <Ban className="h-4 w-4 text-rose-400" />
            Anular
          </button>
          <button
            type="button"
            onClick={() => openActionModal('traer')}
            className="flex min-h-[46px] flex-col items-center justify-center gap-0.5 rounded-xl border border-white/10 bg-[#1a1f33] px-1 py-1.5 text-[11px] font-bold text-slate-200"
          >
            <Search className="h-4 w-4 text-indigo-300" />
            Traer
          </button>
          {lastSoldTicket ? (
            <button
              type="button"
              onClick={() => onPrintTicket(lastSoldTicket)}
              className="flex min-h-[46px] flex-col items-center justify-center gap-0.5 rounded-xl border border-emerald-400/30 bg-emerald-500/15 px-1 py-1.5 text-[11px] font-bold text-emerald-200"
            >
              <MessageCircle className="h-4 w-4" />
              Último
            </button>
          ) : (
            <button
              type="button"
              onClick={() => setMobileTicketSheetOpen(true)}
              className="flex min-h-[46px] flex-col items-center justify-center gap-0.5 rounded-xl border border-white/10 bg-[#1a1f33] px-1 py-1.5 text-[11px] font-bold text-slate-200"
            >
              <Printer className="h-4 w-4 text-slate-300" />
              Ticket ({plays.length})
            </button>
          )}
        </div>
      </div>

      {/* =====================================================================
          DESKTOP 3-COLUMN POS (>= 1024px) - PRESERVED INTACT
          ===================================================================== */}
      <div className="hidden lg:grid lg:grid-cols-12 lg:gap-3">
        {/* =====================================================================
            COLUMN 1: MODALIDADES DE TRIPLES (DINAMICO) O TABLERO DE ANIMALITOS
            ===================================================================== */}
        {centerMode === 'triples' ? (
          <section className="flex flex-col justify-between rounded-xl border border-indigo-400/35 bg-[#161426] p-3 lg:col-span-4">
          <div className="space-y-2.5">
            {(
              [
                {id: 'serie', label: 'Serie', hotkey: 'F2', icon: '〜'},
                {id: 'permuta', label: 'Permuta', hotkey: 'F3', icon: '⇄'},
                {id: 'punta_cola', label: 'Punta y Cola', hotkey: 'F4', icon: '◫'},
                {id: 'barrida', label: 'Barrida', hotkey: 'F6', icon: '⇉'},
                {id: 'terminales', label: 'Terminales (00-99)', hotkey: 'F9', icon: '◎'},
                {id: 'extremo', label: 'Extremo', hotkey: 'F11', icon: '⟷'},
              ] as const
            ).map((btn) => {
              const isActive = tripleSpecialMode === btn.id;
              return (
                <button
                  key={btn.id}
                  type="button"
                  onClick={() => toggleTripleSpecialMode(btn.id)}
                  className={`flex w-full items-center justify-between rounded-xl border px-4 py-3 text-left transition-all ${
                    isActive
                      ? 'border-indigo-400 bg-indigo-500/25 text-white shadow-md shadow-indigo-500/15'
                      : 'border-indigo-400/40 bg-[#1a182d] text-slate-100 hover:border-indigo-400/75 hover:bg-[#23203d]'
                  }`}
                >
                  <div className="flex items-center gap-3">
                    <span className="flex h-7 w-7 items-center justify-center rounded-lg bg-indigo-500/15 font-mono text-sm font-bold text-indigo-300">
                      {btn.icon}
                    </span>
                    <div>
                      <div className="text-sm font-bold leading-tight text-white">{btn.label}</div>
                    </div>
                  </div>
                  <span className="font-mono text-xs font-extrabold text-indigo-300">
                    {btn.hotkey}
                  </span>
                </button>
              );
            })}
          </div>

          <div className="mt-3 flex items-center justify-between gap-2 rounded-lg border border-white/10 bg-[#111524] px-3 py-2 text-[11px] text-slate-300">
            <span>
              {tripleSpecialMode === 'permuta'
                ? '[F3 Permuta] Ej: 123 → 6 triples'
                : tripleSpecialMode === 'serie'
                ? '[F2 Serie] Ej: 25 → 025..925 o 1X4'
                : tripleSpecialMode === 'punta_cola'
                ? '[F4 Punta y Cola] Ej: 456 → Punta y Cola'
                : tripleSpecialMode === 'barrida'
                ? '[F6 Barrida] Ej: 100-110 o 12'
                : tripleSpecialMode === 'terminales'
                ? '[F9 Terminales] Apuesta 2 dígitos al Terminal (60x)'
                : tripleSpecialMode === 'extremo'
                ? '[F11 Extremo] Ej: 1 3 o 1X3'
                : 'Triples: 3 dígitos (234) = Triple · 2 dígitos (34) = Terminal'}
            </span>
            {tripleSpecialMode && (
              <button
                type="button"
                onClick={() => setTripleSpecialMode('')}
                className="shrink-0 rounded border border-indigo-400/35 bg-indigo-500/15 px-2 py-0.5 text-[10px] font-bold text-indigo-200 hover:bg-indigo-500/30"
              >
                Normal
              </button>
            )}
          </div>
        </section>
      ) : (
        <section className="flex flex-col rounded-xl border border-white/15 bg-[#111724] p-2 lg:col-span-4">
          <div className="mb-1.5 flex items-center justify-between gap-2 rounded-md border border-white/10 bg-[#151c2e] px-2.5 py-1 text-[11px]">
            <span className="truncate font-bold text-slate-100">{boardModel.productName}</span>
            <span className="shrink-0 font-mono font-semibold text-emerald-300 tabular-nums">
              {boardModel.exactCount}{' '}
              {boardModel.isTerminalBoard
                ? 'terminales'
                : boardModel.exactCount === 1
                ? 'figura'
                : 'figuras'}
            </span>
          </div>

        {!boardModel.hasProduct ? (
          <div className="flex flex-1 flex-col items-center justify-center rounded-lg border border-dashed border-white/10 bg-[#0f1422] p-6 text-center">
            <div className="text-sm font-bold text-slate-200">Sin lotería seleccionada</div>
            <p className="mt-1.5 max-w-[240px] text-xs text-slate-400">
              Marca al menos un sorteo en la columna central para mostrar su tablero y comenzar a vender.
            </p>
          </div>
        ) : (
          <>

        {/* Top 0 / 00 row (solo si el producto seleccionado los incluye) */}
        {(boardModel.zero || boardModel.doubleZero) && (
          <div
            className={`mb-1.5 grid gap-1.5 ${
              boardModel.zero && boardModel.doubleZero ? 'grid-cols-2' : 'grid-cols-1'
            }`}
          >
            {[boardModel.zero, boardModel.doubleZero]
              .filter((entry): entry is AnimalitoEntry => Boolean(entry))
              .map((entry) => {
                const count = countAnimalInSlip(entry.number);
                const comboIdx = comboSlots.indexOf(entry.number);
                const hasImg = Boolean(entry.image_url?.trim());
                return (
                  <button
                    key={entry.number}
                    type="button"
                    onClick={() => handleBoardClick(entry.number)}
                    className={`relative flex transition-colors ${
                      hasImg
                        ? 'flex-col items-center justify-center rounded-lg border px-2 py-2 text-center'
                        : 'items-center justify-between rounded-md border px-2.5 py-2 text-left'
                    } ${
                      comboIdx >= 0
                        ? 'border-amber-400 bg-amber-500/20 text-white ring-1 ring-amber-400/50'
                        : count > 0
                        ? 'border-emerald-400 bg-emerald-500/20 text-white'
                        : 'border-white/10 bg-[#182032] text-slate-100 hover:border-emerald-400/50 hover:bg-[#1f2940]'
                    }`}
                  >
                    {hasImg ? (
                      <>
                        <span className="max-w-full truncate text-[9px] font-bold uppercase tracking-wide text-indigo-200">
                          {entry.name}
                        </span>
                        <div className="my-1 h-11 w-11 overflow-hidden rounded-full border-2 border-indigo-400/60 bg-[#0d1322] shadow-md">
                          <img
                            src={entry.image_url!}
                            alt={entry.name}
                            referrerPolicy="no-referrer"
                            className="h-full w-full object-cover"
                          />
                        </div>
                        <span className="font-mono text-xs font-extrabold leading-none text-white tabular-nums">
                          {entry.number}
                        </span>
                        {comboIdx >= 0 ? (
                          <span className="absolute right-1.5 top-1.5 rounded bg-amber-400 px-1 py-0.5 font-mono text-[9px] font-extrabold text-slate-950">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="absolute right-1.5 top-1.5 font-mono text-[10px] font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    ) : (
                      <>
                        <div className="min-w-0">
                          <div className="font-mono text-base font-extrabold leading-none text-white tabular-nums">
                            {entry.number}
                          </div>
                          <div className="mt-0.5 truncate text-[11px] font-semibold text-slate-300">
                            {entry.name}
                          </div>
                        </div>
                        {comboIdx >= 0 ? (
                          <span className="rounded bg-amber-400 px-1.5 py-0.5 font-mono text-[10px] font-extrabold text-slate-950">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="font-mono text-xs font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    )}
                  </button>
                );
              })}
          </div>
        )}

        {/* Comodines row (e.g. Selva Plus Comodín A 150x / Comodín B 200x) */}
        {boardModel.comodines.length > 0 && (
          <div className="mb-1.5 grid grid-cols-2 gap-1.5">
            {boardModel.comodines.map((entry) => {
              const count = countAnimalInSlip(entry.number);
              const comboIdx = comboSlots.indexOf(entry.number);
              const hasImg = Boolean(entry.image_url?.trim());
              return (
                <button
                  key={entry.number}
                  type="button"
                  onClick={() => handleBoardClick(entry.number)}
                  className={`relative flex items-center justify-between rounded-md border px-2.5 py-2 text-left transition-colors ${
                    comboIdx >= 0
                      ? 'border-amber-400 bg-amber-500/20 text-white ring-1 ring-amber-400/50'
                      : count > 0
                      ? 'border-emerald-400 bg-emerald-500/20 text-white'
                      : 'border-amber-400/35 bg-[#1b2234] text-amber-100 hover:border-amber-300/70 hover:bg-[#232c44]'
                  }`}
                >
                  <div className="flex min-w-0 items-center gap-2">
                    {hasImg && (
                      <img
                        src={entry.image_url!}
                        alt={entry.name}
                        referrerPolicy="no-referrer"
                        className="h-8 w-8 shrink-0 rounded-full border border-amber-400/60 bg-[#0d1322] object-cover"
                      />
                    )}
                    <div className="min-w-0">
                      <div className="flex items-center gap-1.5 font-mono text-sm font-extrabold leading-none text-amber-300 tabular-nums">
                        <span>{entry.number}</span>
                        {typeof entry.multiplier === 'number' && entry.multiplier > 0 && (
                          <span className="text-[10px] font-bold text-amber-200/85">
                            {entry.multiplier}x
                          </span>
                        )}
                      </div>
                      <div className="mt-0.5 truncate text-[10px] font-semibold text-slate-200">
                        {entry.name}
                      </div>
                    </div>
                  </div>
                  {comboIdx >= 0 ? (
                    <span className="rounded bg-amber-400 px-1.5 py-0.5 font-mono text-[10px] font-extrabold text-slate-950">
                      #{comboIdx + 1}
                    </span>
                  ) : (
                    count > 0 && (
                      <span className="font-mono text-xs font-extrabold text-emerald-300 tabular-nums">
                        x{count}
                      </span>
                    )
                  )}
                </button>
              );
            })}
          </div>
        )}

        {/* Exact product grid (10-col for 00-99 Terminals, 3-col for Animalitos) */}
        <div className="max-h-[600px] flex-1 overflow-y-auto pr-0.5">
          <div className={boardModel.isTerminalBoard ? 'grid grid-cols-10 gap-1' : 'grid grid-cols-3 gap-1'}>
            {boardModel.mainEntries.map((animal) => {
              const count = countAnimalInSlip(animal.number);
              const comboIdx = comboSlots.indexOf(animal.number);
              const hasImg = Boolean(animal.image_url?.trim());
              return (
                <button
                  key={animal.number}
                    type="button"
                    onClick={() => handleBoardClick(animal.number)}
                    className={`relative flex transition-colors ${
                      boardModel.isTerminalBoard
                        ? 'flex-col items-center justify-center rounded border px-1 py-1.5 text-center'
                        : hasImg
                        ? 'flex-col items-center justify-center rounded-lg border px-1.5 py-1.5 text-center'
                        : 'items-center justify-between rounded border px-2 py-1.5 text-left'
                    } ${
                      comboIdx >= 0
                        ? 'border-amber-400 bg-amber-500/20 text-white ring-1 ring-amber-400/50'
                        : count > 0
                        ? 'border-emerald-400 bg-emerald-500/20 text-white'
                        : 'border-white/10 bg-[#182032] text-slate-100 hover:border-emerald-400/50 hover:bg-[#1f2940]'
                    }`}
                  >
                    {boardModel.isTerminalBoard ? (
                      <>
                        <span className="font-mono text-xs font-extrabold leading-none text-white tabular-nums">
                          {animal.number}
                        </span>
                        {comboIdx >= 0 ? (
                          <span className="mt-0.5 rounded bg-amber-400 px-1 py-0.5 font-mono text-[8px] font-extrabold text-slate-950">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="mt-0.5 font-mono text-[9px] font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    ) : hasImg ? (
                      <>
                        <span className="max-w-full truncate text-[9px] font-bold uppercase leading-tight tracking-wide text-indigo-200">
                          {animal.name}
                        </span>
                        <div className="my-1 h-10 w-10 overflow-hidden rounded-full border-2 border-indigo-400/55 bg-[#0d1322] shadow-sm">
                          <img
                            src={animal.image_url!}
                            alt={animal.name}
                            referrerPolicy="no-referrer"
                            className="h-full w-full object-cover"
                          />
                        </div>
                        <span className="font-mono text-xs font-extrabold leading-none text-white tabular-nums">
                          {animal.number}
                        </span>
                        {comboIdx >= 0 ? (
                          <span className="absolute right-1 top-1 rounded bg-amber-400 px-1 py-0.5 font-mono text-[9px] font-extrabold text-slate-950">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="absolute right-1 top-1 font-mono text-[10px] font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    ) : (
                      <>
                        <div className="min-w-0">
                          <div className="font-mono text-sm font-extrabold leading-tight text-white tabular-nums">
                            {animal.number}
                          </div>
                          <div className="truncate text-[10px] font-medium leading-tight text-slate-300">
                            {animal.name}
                          </div>
                        </div>
                        {comboIdx >= 0 ? (
                          <span className="ml-1 shrink-0 rounded bg-amber-400 px-1 py-0.5 font-mono text-[9px] font-extrabold text-slate-950">
                            #{comboIdx + 1}
                          </span>
                        ) : (
                          count > 0 && (
                            <span className="ml-1 shrink-0 font-mono text-[10px] font-extrabold text-emerald-300 tabular-nums">
                              x{count}
                            </span>
                          )
                        )}
                      </>
                    )}
                  </button>
                );
              })}
            </div>
        </div>
          </>
        )}
      </section>
      )}

      {/* =====================================================================
          COLUMN 2: CAPTURA RAPIDA + LISTA UNIFICADA DE SORTEOS + 4 BOTONES
          ===================================================================== */}
      <section className="flex flex-col overflow-hidden rounded-xl border border-indigo-400/40 bg-[#1e2235] lg:col-span-4">
        {/* Top Green Entry Strip (No. / Monto / +) */}
        <form
          onSubmit={handleQuickFormSubmit}
          className="flex items-center gap-2 bg-gradient-to-r from-[#23324d] via-[#1c6458] to-[#1d8e5d] px-3 py-3"
        >
          <label className="flex flex-1 items-center gap-1.5">
            <span className="text-xs font-bold text-white whitespace-nowrap">No.:</span>
            <input
              ref={animalInputRef}
              type="text"
              value={animalInput}
              onChange={(e) => setAnimalInput(e.target.value)}
              placeholder={
                isComboModeActive
                  ? '05 12 24'
                  : centerMode === 'triples'
                  ? tripleSpecialMode === 'permuta'
                    ? 'Permuta (123)'
                    : tripleSpecialMode === 'serie'
                    ? 'Serie (25 o 1X4)'
                    : tripleSpecialMode === 'punta_cola'
                    ? 'Punta/Cola (456)'
                    : tripleSpecialMode === 'barrida'
                    ? '100-110 o 12'
                    : tripleSpecialMode === 'terminales'
                    ? 'Terminal (45)'
                    : tripleSpecialMode === 'extremo'
                    ? 'Extremo (1 3)'
                    : '234 (Triple) o 34 (Term)'
                  : centerMode === 'terminales'
                  ? 'Terminal 00-99 (ej. 34)'
                  : '0, 05, A, B'
              }
              className="w-full min-w-0 rounded-md border border-indigo-300/60 bg-[#252a42] px-2.5 py-2 font-mono text-base font-bold text-white placeholder:text-slate-400 focus:border-white focus:outline-none"
            />
          </label>

          <label className="flex flex-1 items-center gap-1.5">
            <span className="text-xs font-bold text-white whitespace-nowrap">Monto:</span>
            <div className="relative flex w-full items-center">
              <span className="pointer-events-none absolute left-2 text-xs font-semibold text-slate-300">
                {currencyOverride}
              </span>
              <input
                type="number"
                step="1"
                min="1"
                value={amountInput}
                onChange={(e) => setAmountInput(e.target.value)}
                className="w-full min-w-0 rounded-md border border-indigo-300/60 bg-[#252a42] py-2 pl-9 pr-2 font-mono text-base font-bold text-white focus:border-white focus:outline-none tabular-nums"
              />
            </div>
          </label>

          <button
            type="submit"
            title="Agregar jugada (Enter)"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-md bg-emerald-500 text-white shadow hover:bg-emerald-400"
          >
            <Plus className="h-5 w-5" />
          </button>
        </form>

        {/* Filter Bar: Todos + Animalitos / Triples / Tripleta (+ Otros) + M / T / N + Date */}
        <div className="space-y-2 border-b border-white/10 bg-[#252940] px-3 py-2.5">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <label className="inline-flex cursor-pointer items-center gap-1.5 text-xs font-bold text-white">
              <input
                type="checkbox"
                checked={allOpenChecked}
                onChange={toggleAllOpen}
                className="h-4 w-4 accent-indigo-500"
              />
              Todos
            </label>

            <div className="flex flex-wrap items-center gap-1">
              {(
                [
                  {id: 'animalitos', label: 'Animalitos'},
                  {id: 'triples', label: 'Triples'},
                  {id: 'tripleta', label: 'Tripleta'},
                  ...(otherModeProducts.length > 0
                    ? [{id: 'otros' as CenterMode, label: 'Otros'}]
                    : []),
                ] as {id: CenterMode; label: string}[]
              ).map((m) => (
                <button
                  key={m.id}
                  type="button"
                  onClick={() => switchCenterMode(m.id)}
                  className={`rounded-md border px-2.5 py-1 text-[11px] font-bold transition-colors whitespace-nowrap ${
                    centerMode === m.id
                      ? m.id === 'tripleta'
                        ? 'border-amber-400 bg-amber-500 text-slate-950'
                        : 'border-indigo-400 bg-indigo-500 text-white'
                      : 'border-indigo-400/50 bg-transparent text-slate-200 hover:bg-white/10'
                  }`}
                >
                  {m.label}
                </button>
              ))}
            </div>
          </div>

          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-3 text-xs font-bold text-slate-100">
              {(['M', 'T', 'N'] as const).map((period) => (
                <label key={period} className="inline-flex cursor-pointer items-center gap-1">
                  <input
                    type="checkbox"
                    checked={periodChecks[period]}
                    onChange={() => togglePeriod(period)}
                    className="h-3.5 w-3.5 accent-indigo-500"
                  />
                  {period}
                </label>
              ))}
              {selectedDrawKeys.length > 0 && (
                <button
                  type="button"
                  onClick={() => {
                    setSelectedDrawKeys([]);
                    setPeriodChecks({M: false, T: false, N: false});
                  }}
                  className="rounded bg-rose-500/20 px-2 py-0.5 text-[11px] font-semibold text-rose-300 hover:bg-rose-500/35 transition-colors"
                >
                  Limpiar horarios ({selectedDrawKeys.length})
                </button>
              )}
            </div>

            <div className="flex items-center gap-1.5">
              {currentUser.role !== 'agencia' && (
                <select
                  value={selectedAgencyId}
                  onChange={(e) => setSelectedAgencyId(Number(e.target.value))}
                  className="max-w-[130px] rounded border border-white/15 bg-[#171a2b] px-1.5 py-1 text-[11px] font-semibold text-white"
                >
                  {agencies.map((ag) => (
                    <option key={ag.id} value={ag.id}>
                      {ag.name}
                    </option>
                  ))}
                </select>
              )}

            </div>
          </div>

          {isComboModeActive && (
            <div className="space-y-2 rounded-lg border border-amber-400/35 bg-[#171c2e] p-2.5 text-[11px]">
              <div className="flex items-center justify-between gap-2">
                <span className="font-bold text-amber-300">
                  Armar {activeComboProduct ? getProductGameTypeLabel(activeComboProduct) : 'Tripleta'} (
                  {comboSlots.length}/{requiredComboCount})
                </span>
                {comboSlots.length > 0 && (
                  <button
                    type="button"
                    onClick={() => setComboSlots([])}
                    className="font-semibold text-rose-300 hover:text-rose-200 hover:underline"
                  >
                    Limpiar selección
                  </button>
                )}
              </div>

              <div className="grid grid-cols-3 gap-1.5">
                {Array.from({length: requiredComboCount}).map((_, idx) => {
                  const tok = comboSlots[idx];
                  const resolvedName =
                    tok && activeComboProduct
                      ? resolveTokenLabel(activeComboProduct, tok).name
                      : null;
                  return (
                    <button
                      key={idx}
                      type="button"
                      disabled={!tok}
                      onClick={() =>
                        tok &&
                        setComboSlots((prev) => prev.filter((_, slotIdx) => slotIdx !== idx))
                      }
                      className={`flex flex-col items-start rounded border px-2 py-1 text-left transition-colors ${
                        tok
                          ? 'border-amber-400/60 bg-amber-500/15 text-white hover:bg-rose-500/15'
                          : 'border-dashed border-white/15 bg-[#111524] text-slate-500'
                      }`}
                    >
                      <span className="font-mono text-xs font-extrabold tabular-nums">
                        {tok ? `#${tok}` : `Sel. ${idx + 1}`}
                      </span>
                      <span className="w-full truncate text-[10px] text-slate-300">
                        {resolvedName || 'Toca tablero'}
                      </span>
                    </button>
                  );
                })}
              </div>

              {comboPreviewStats && (
                <div className="flex flex-wrap items-center justify-between gap-2 border-t border-white/10 pt-1.5 text-[10px] text-slate-300 tabular-nums">
                  <span>
                    Cupo máx:{' '}
                    <strong className="font-mono text-white">
                      {formatMoney(comboPreviewStats.maxBet, currencyOverride)}
                    </strong>
                  </span>
                  <span>
                    Premio ({comboPreviewStats.product.payout_multiplier}x):{' '}
                    <strong className="font-mono text-emerald-300">
                      {formatMoney(comboPreviewStats.potentialPayout, currencyOverride)}
                    </strong>
                  </span>
                  {comboPreviewStats.windowInfo && (
                    <span className="font-medium text-amber-200/90">
                      Vigencia: {comboPreviewStats.windowInfo.summaryText}
                    </span>
                  )}
                </div>
              )}

              <button
                type="button"
                disabled={comboSlots.length !== requiredComboCount}
                onClick={() => addComboPlay(comboSlots)}
                className="btn-emerald flex w-full items-center justify-center gap-1.5 rounded-md border border-emerald-400/30 px-3 py-1.5 text-xs font-bold text-white disabled:cursor-not-allowed disabled:opacity-45"
              >
                <Plus className="h-3.5 w-3.5" />
                Agregar {activeComboProduct?.game_type_name || 'Tripleta'} al Ticket
              </button>
            </div>
          )}
        </div>

        {/* Grouped Checklist of Draws by Product (producto_nombre ASC, hora_sorteo ASC) */}
        <div className="max-h-[430px] flex-1 space-y-2 overflow-y-auto px-3 py-2.5">
          {groupedVisibleDraws.length === 0 ? (
            <div className="rounded-lg border border-dashed border-white/15 bg-[#171a2b] p-4 text-center text-xs text-slate-300">
              {centerMode === 'tripleta' ? (
                <>
                  No hay loterías de Tripleta configuradas. Ejecuta{' '}
                  <span className="font-mono text-amber-300">013_mhplay_tripletas_dynamic_products.sql</span>{' '}
                  o crea una en el catálogo de Productos.
                </>
              ) : (
                'No hay sorteos disponibles para esta categoría.'
              )}
            </div>
          ) : (
            groupedVisibleDraws.map((group) => {
              const isCollapsed = Boolean(collapsedProductIds[group.product.id]);
              const selectedCount = group.openKeys.filter((k) =>
                selectedDrawKeys.includes(k)
              ).length;
              const allGroupChecked =
                group.openKeys.length > 0 && selectedCount === group.openKeys.length;

              return (
                <div
                  key={group.product.id}
                  className="overflow-hidden rounded-lg border border-white/10 bg-[#171b2d]"
                >
                  <div className="flex items-center justify-between gap-2 border-b border-white/10 bg-[#131726] px-2.5 py-2">
                    <label className="flex min-w-0 flex-1 cursor-pointer items-center gap-2">
                      <input
                        type="checkbox"
                        disabled={group.openKeys.length === 0}
                        checked={allGroupChecked}
                        onChange={() => toggleProductDraws(group.openKeys)}
                        title="Seleccionar todas las horas de este producto"
                        className="h-4 w-4 shrink-0 accent-emerald-500"
                      />
                      <span className="truncate text-xs font-bold text-white">
                        {group.product.name}
                      </span>
                      <span className="shrink-0 font-mono text-[10px] text-slate-400 tabular-nums">
                        · {selectedCount}/{group.openKeys.length}
                      </span>
                    </label>

                    <div className="flex shrink-0 items-center gap-1.5">
                      <button
                        type="button"
                        disabled={group.openKeys.length === 0}
                        onClick={() => toggleProductDraws(group.openKeys)}
                        className="rounded px-1.5 py-0.5 text-[10px] font-semibold text-emerald-300 transition-colors hover:bg-emerald-500/15 disabled:opacity-40 whitespace-nowrap"
                      >
                        {allGroupChecked ? 'Quitar todo' : 'Todo'}
                      </button>
                      <button
                        type="button"
                        onClick={() => toggleProductCollapse(group.product.id)}
                        aria-label={isCollapsed ? 'Expandir horarios' : 'Contraer horarios'}
                        className="rounded p-0.5 text-slate-400 transition-colors hover:bg-white/10 hover:text-white"
                      >
                        {isCollapsed ? (
                          <ChevronRight className="h-3.5 w-3.5" />
                        ) : (
                          <ChevronDown className="h-3.5 w-3.5" />
                        )}
                      </button>
                    </div>
                  </div>

                  {!isCollapsed && (
                    <div className="divide-y divide-white/[0.04] p-1">
                      {group.options.map((opt) => {
                        const checked = selectedDrawKeys.includes(opt.key);
                        return (
                          <label
                            key={opt.key}
                            className={`flex cursor-pointer items-center justify-between rounded px-2 py-1 text-xs transition-colors ${
                              checked
                                ? 'bg-indigo-500/20 font-bold text-white'
                                : 'font-medium text-slate-200 hover:bg-white/[0.06]'
                            }`}
                          >
                            <span className="flex items-center gap-2 truncate">
                              <input
                                type="checkbox"
                                checked={checked}
                                onChange={() => toggleDrawKey(opt.key)}
                                className="h-4 w-4 accent-indigo-500"
                              />
                              <span className="truncate">
                                {opt.product.name} ·{' '}
                                <span className="font-mono tabular-nums">
                                  {formatDrawTime12h(opt.draw_time)}
                                </span>
                              </span>
                            </span>
                          </label>
                        );
                      })}
                    </div>
                  )}
                </div>
              );
            })
          )}
        </div>

        {/* Bottom 4 Action Buttons: RESULTADOS | ANULA | PAGAR | TRAER */}
        <div className="grid grid-cols-4 gap-2 border-t border-white/10 bg-[#171a2b] p-2.5">
          <button
            type="button"
            onClick={() => (onOpenResultsTab ? onOpenResultsTab() : openActionModal('resultados'))}
            className="flex flex-col items-center justify-center gap-1 rounded-lg bg-[#1d63b8] px-2 py-2.5 text-[11px] font-extrabold text-white transition-colors hover:bg-[#2473d3]"
          >
            <Trophy className="h-4 w-4" />
            RESULTADOS
          </button>
          <button
            type="button"
            onClick={() => openActionModal('anula')}
            className="flex flex-col items-center justify-center gap-1 rounded-lg bg-[#2c334d] px-2 py-2.5 text-[11px] font-extrabold text-slate-200 transition-colors hover:bg-rose-600 hover:text-white"
          >
            <Ban className="h-4 w-4" />
            ANULA
          </button>
          <button
            type="button"
            onClick={() => openActionModal('pagar')}
            className="flex flex-col items-center justify-center gap-1 rounded-lg bg-[#2c334d] px-2 py-2.5 text-[11px] font-extrabold text-slate-200 transition-colors hover:bg-emerald-600 hover:text-white"
          >
            <CheckCircle2 className="h-4 w-4" />
            PAGAR
          </button>
          <button
            type="button"
            onClick={() => openActionModal('traer')}
            className="flex flex-col items-center justify-center gap-1 rounded-lg bg-[#1d63b8] px-2 py-2.5 text-[11px] font-extrabold text-white transition-colors hover:bg-[#2473d3]"
          >
            <Search className="h-4 w-4" />
            TRAER
          </button>
        </div>
      </section>

      {/* =====================================================================
          COLUMN 3: TICKET SLIP + GRADIENT TOTAL/JUGADAS BANNER + VENDER (F2)
          ===================================================================== */}
      <section className="flex flex-col overflow-hidden rounded-xl border border-white/10 bg-[#181c2c] lg:col-span-4">
        {/* Ticket Header */}
        <div className="flex flex-wrap items-center justify-between gap-2 px-3.5 pt-3 pb-2">
          <div className="flex flex-wrap items-center gap-2">
            <span className="font-display text-sm font-extrabold tracking-wide text-indigo-400">
              TICKET
            </span>
            {canSellDollars ? (
              <select
                value={currencyOverride}
                onChange={(e) => setCurrencyOverride(e.target.value)}
                className="rounded border border-white/15 bg-[#121521] px-2 py-0.5 text-xs font-bold text-white"
              >
                <option value="Bs.">Bs.</option>
                <option value="$">$ USD</option>
              </select>
            ) : (
              <span
                title="Venta en dólares ($ USD) deshabilitada por el Máster"
                className="rounded border border-white/15 bg-[#121521] px-2 py-0.5 text-xs font-bold text-slate-300"
              >
                Bs.
              </span>
            )}
          </div>

          <div className="flex items-center gap-2">
            <button
              type="button"
              disabled={syncingPos}
              onClick={handleSyncPos}
              title="Sincronizar productos activos, cupos y horarios"
              className="inline-flex items-center gap-1 rounded border border-cyan-400/30 bg-cyan-500/10 px-2 py-1 text-[11px] font-semibold text-cyan-200 hover:bg-cyan-500/20 disabled:opacity-50"
            >
              <RefreshCw className={`h-3 w-3 ${syncingPos ? 'animate-spin' : ''}`} />
              {syncingPos ? '...' : 'Sincronizar'}
            </button>
            {lastSoldTicket && (
              <>
                <button
                  type="button"
                  onClick={() => onPrintTicket(lastSoldTicket)}
                  title="Reimprimir último ticket (F8)"
                  className="inline-flex items-center gap-1 rounded border border-white/15 bg-white/[0.06] px-2 py-1 text-[11px] font-semibold text-slate-200 hover:bg-white/[0.12]"
                >
                  <RotateCcw className="h-3 w-3" />
                  F8
                </button>
                <button
                  type="button"
                  onClick={() => void shareTicketViaWhatsApp(lastSoldTicket, printerSettings, 'whatsapp')}
                  title="Enviar último ticket por WhatsApp"
                  className="inline-flex items-center gap-1 rounded border border-emerald-400/35 bg-emerald-500/15 px-2 py-1 text-[11px] font-semibold text-emerald-200 hover:bg-emerald-500/30"
                >
                  <MessageCircle className="h-3 w-3" />
                  WA
                </button>
              </>
            )}
            {plays.length > 0 && (
              <button
                type="button"
                onClick={() => setPlays([])}
                className="text-xs font-semibold text-rose-400 hover:text-rose-300 hover:underline"
              >
                Limpiar
              </button>
            )}
          </div>
        </div>

        {/* Gradient TOTAL / JUGADAS Banner */}
        <div className="mx-3 mb-2 flex items-center justify-between rounded-xl bg-gradient-to-r from-[#0e6ad3] via-[#0d8b98] to-[#12a571] px-4 py-3 text-white shadow">
          <div className="flex items-baseline gap-2">
            <span className="text-xs font-bold uppercase tracking-wide text-white/90">TOTAL:</span>
            <span className="font-mono text-xl font-extrabold tabular-nums">
              {formatMoney(totalAmount, currencyOverride)}
            </span>
          </div>
          <div className="flex items-center gap-1.5">
            <span className="text-[11px] font-bold uppercase text-white/90">JUGADAS:</span>
            <span className="rounded bg-black/25 px-2 py-0.5 font-mono text-sm font-extrabold tabular-nums">
              {plays.length}
            </span>
          </div>
        </div>

        {/* Ticket Plays Table Header */}
        <div className="grid grid-cols-12 border-y border-white/10 bg-[#141725] px-3 py-1.5 text-[11px] font-semibold text-slate-300">
          <div className="col-span-5">Jugada</div>
          <div className="col-span-4">Sorteo</div>
          <div className="col-span-3 text-right">Apuesta</div>
        </div>

        {/* Ticket Plays Rows */}
        <div className="min-h-[260px] max-h-[380px] flex-1 divide-y divide-white/[0.06] overflow-y-auto px-3">
          {plays.length === 0 ? (
            <div className="flex h-full min-h-[220px] flex-col items-center justify-center text-center text-xs text-slate-400">
              <p className="font-semibold text-slate-300">Ticket vacío</p>
              <p className="mt-1 max-w-[230px]">
                Marca uno o varios sorteos en el centro y haz clic en cualquier animalito o ingresa{' '}
                <span className="font-mono">No.</span> + Enter.
              </p>
            </div>
          ) : (
            plays.map((p) => (
              <div
                key={p.key}
                className="grid grid-cols-12 items-center gap-1 py-2 text-xs hover:bg-white/[0.03]"
              >
                <div className="col-span-5 min-w-0">
                  <div className="flex items-center gap-1 truncate font-bold text-white">
                    {((p.selections && p.selections.length > 1) ||
                      (p.game_type_code && p.game_type_code !== 'ANIMALITOS')) && (
                      <span className="shrink-0 rounded bg-amber-500/20 px-1 py-0.5 font-mono text-[9px] font-bold text-amber-300">
                        {p.game_type_code === 'TRIPLETAS'
                          ? 'TRIPLETA'
                          : p.game_type_code}
                      </span>
                    )}
                    <span className="font-mono text-emerald-300">#{p.animal_number}</span>
                  </div>
                  <div className="truncate text-[10px] text-slate-300" title={p.animal_name}>
                    {p.animal_name}
                  </div>
                </div>
                <div className="col-span-4 truncate text-[11px] text-slate-300">
                  {p.product_code} {formatDrawTime12h(p.draw_time)}
                </div>
                <div className="col-span-3 flex items-center justify-end gap-1.5 font-mono font-bold text-white tabular-nums">
                  <span>{p.amount.toFixed(2)}</span>
                  <button
                    type="button"
                    aria-label="Quitar jugada"
                    onClick={() => setPlays((prev) => prev.filter((x) => x.key !== p.key))}
                    className="rounded p-0.5 text-slate-400 hover:bg-rose-500/20 hover:text-rose-300"
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </button>
                </div>
              </div>
            ))
          )}
        </div>

        {/* Bottom Sell & Feedback Area */}
        <div className="space-y-2.5 border-t border-white/10 bg-[#121521] p-3">
          {feedback && (
            <div
              className={`rounded-lg border px-3 py-2 text-xs font-medium ${
                feedback.type === 'error'
                  ? 'border-rose-500/40 bg-rose-500/15 text-rose-200'
                  : 'border-emerald-400/40 bg-emerald-500/15 text-emerald-100'
              }`}
            >
              {feedback.text}
            </div>
          )}



          <button
            type="button"
            disabled={plays.length === 0 || selling}
            onClick={handleSellTicket}
            className="btn-emerald flex w-full items-center justify-center gap-2 rounded-lg border border-emerald-400/30 px-4 py-3 text-sm font-extrabold text-white transition-all disabled:cursor-not-allowed disabled:opacity-50"
          >
            <Printer className="h-4 w-4" />
            {selling
              ? 'Registrando Ticket...'
              : printerSettings.auto_print === 1
              ? 'Vender e Imprimir (F2)'
              : 'Vender Ticket (F2)'}
          </button>
        </div>
      </section>

      </div>

      {/* =====================================================================
          MOBILE STICKY CHECKOUT BAR (ABOVE BOTTOM NAV, ONLY WHEN PLAYS > 0)
          ===================================================================== */}
      {plays.length > 0 && (
        <div className="fixed inset-x-0 bottom-14 z-20 border-t border-white/15 bg-[#151a2c]/95 px-3 py-2 backdrop-blur-md lg:hidden">
          <div className="flex items-center justify-between gap-3">
            <button
              type="button"
              onClick={() => setMobileTicketSheetOpen(true)}
              className="min-w-0 flex-1 text-left"
            >
              <div className="text-[11px] font-semibold text-indigo-300">
                {plays.length} {plays.length === 1 ? 'jugada' : 'jugadas'} · Ver detalle
              </div>
              <div className="font-mono text-base font-extrabold text-white tabular-nums">
                {formatMoney(totalAmount, currencyOverride)}
              </div>
            </button>

            <button
              type="button"
              disabled={selling}
              onClick={handleSellTicket}
              className="btn-emerald inline-flex min-h-[44px] shrink-0 items-center gap-1.5 rounded-xl border border-emerald-400/30 px-5 py-2 text-xs font-extrabold text-white disabled:opacity-50"
            >
              <Printer className="h-4 w-4" />
              {selling ? 'Vendiendo...' : 'Vender'}
            </button>
          </div>
        </div>
      )}

      {/* =====================================================================
          MOBILE BOTTOM SHEET: LOTERÍAS Y HORARIOS
          ===================================================================== */}
      {mobileDrawsSheetOpen && (
        <div
          role="dialog"
          aria-modal="true"
          className="fixed inset-0 z-50 flex items-end bg-black/70 backdrop-blur-xs lg:hidden"
        >
          <div className="flex max-h-[85vh] w-full flex-col rounded-t-2xl border-t border-white/15 bg-[#171b2d] text-slate-100 shadow-2xl">
            <div className="mx-auto my-2 h-1 w-10 rounded-full bg-white/20" />
            <div className="flex items-center justify-between border-b border-white/10 px-4 pb-3">
              <div>
                <h3 className="font-display text-sm font-bold text-white">Loterías y Horarios</h3>
                <p className="text-[11px] text-slate-400">
                  {selectedDrawOptions.length} sorteos seleccionados
                </p>
              </div>
              <button
                type="button"
                onClick={() => setMobileDrawsSheetOpen(false)}
                className="min-h-[40px] rounded-lg bg-emerald-600 px-4 text-xs font-bold text-white"
              >
                Listo
              </button>
            </div>

            <div className="flex flex-wrap items-center justify-between gap-2 border-b border-white/10 bg-[#121624] px-4 py-2.5">
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  onClick={toggleAllOpen}
                  className={`min-h-[36px] rounded-lg border px-3 text-xs font-bold ${
                    allOpenChecked
                      ? 'border-indigo-400 bg-indigo-500/25 text-white'
                      : 'border-white/15 bg-white/5 text-slate-200'
                  }`}
                >
                  Todos
                </button>
                {(['M', 'T', 'N'] as const).map((period) => (
                  <button
                    key={period}
                    type="button"
                    onClick={() => togglePeriod(period)}
                    className={`min-h-[36px] min-w-[36px] rounded-lg border px-2.5 text-xs font-bold ${
                      periodChecks[period]
                        ? 'border-indigo-400 bg-indigo-500/25 text-white'
                        : 'border-white/15 bg-white/5 text-slate-200'
                    }`}
                  >
                    {period}
                  </button>
                ))}
              </div>
              {selectedDrawKeys.length > 0 && (
                <button
                  type="button"
                  onClick={() => {
                    setSelectedDrawKeys([]);
                    setPeriodChecks({M: false, T: false, N: false});
                  }}
                  className="text-xs font-semibold text-rose-300"
                >
                  Limpiar
                </button>
              )}
            </div>

            <div className="flex-1 space-y-2.5 overflow-y-auto p-4">
              {groupedVisibleDraws.length === 0 ? (
                <p className="py-8 text-center text-xs text-slate-400">
                  No hay sorteos disponibles para esta categoría.
                </p>
              ) : (
                groupedVisibleDraws.map((group) => {
                  const selectedCount = group.openKeys.filter((k) =>
                    selectedDrawKeys.includes(k)
                  ).length;
                  const allGroupChecked =
                    group.openKeys.length > 0 && selectedCount === group.openKeys.length;
                  return (
                    <div
                      key={group.product.id}
                      className="overflow-hidden rounded-xl border border-white/10 bg-[#121624]"
                    >
                      <div className="flex items-center justify-between border-b border-white/10 px-3 py-2.5">
                        <span className="truncate text-xs font-bold text-white">
                          {group.product.name} · {selectedCount}/{group.openKeys.length}
                        </span>
                        <button
                          type="button"
                          disabled={group.openKeys.length === 0}
                          onClick={() => toggleProductDraws(group.openKeys)}
                          className="min-h-[32px] rounded-lg px-2.5 text-xs font-bold text-emerald-300 disabled:opacity-40"
                        >
                          {allGroupChecked ? 'Quitar todo' : 'Todas'}
                        </button>
                      </div>
                      <div className="grid grid-cols-3 gap-1.5 p-2">
                        {group.options.map((opt) => {
                          const checked = selectedDrawKeys.includes(opt.key);
                          return (
                            <button
                              key={opt.key}
                              type="button"
                              onClick={() => toggleDrawKey(opt.key)}
                              className={`min-h-[42px] rounded-lg border px-2 py-1.5 font-mono text-xs font-bold tabular-nums ${
                                checked
                                  ? 'border-emerald-400 bg-emerald-500/20 text-emerald-100'
                                  : 'border-white/10 bg-[#181d2f] text-slate-200'
                              }`}
                            >
                              {formatDrawTime12h(opt.draw_time)}
                            </button>
                          );
                        })}
                      </div>
                    </div>
                  );
                })
              )}
            </div>
          </div>
        </div>
      )}

      {/* =====================================================================
          MOBILE BOTTOM SHEET: MULTI-SELECT NÚMEROS / FIGURAS
          ===================================================================== */}
      {mobileNumbersSheetOpen && boardModel.hasProduct && (
        <div
          role="dialog"
          aria-modal="true"
          className="fixed inset-0 z-50 flex items-end bg-black/75 backdrop-blur-xs lg:hidden"
        >
          <div className="flex max-h-[88vh] w-full flex-col rounded-t-2xl border-t border-white/15 bg-[#171b2d] text-slate-100 shadow-2xl">
            <div className="mx-auto my-2 h-1 w-10 rounded-full bg-white/20" />
            <div className="flex items-center justify-between gap-2 border-b border-white/10 px-4 pb-3">
              <div className="min-w-0">
                <h3 className="truncate font-display text-sm font-bold text-white">
                  {boardModel.productName}
                </h3>
                <p className="text-[11px] text-slate-400">
                  {isComboModeActive
                    ? `Selecciona ${requiredComboCount} figuras (${comboSlots.length}/${requiredComboCount})`
                    : `${mobileNumberChecks.length} de ${mobileDropdownEntries.length} marcados · ${plays.length} en ticket`}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setMobileNumbersSheetOpen(false)}
                className="min-h-[40px] shrink-0 rounded-lg bg-emerald-600 px-4 text-xs font-extrabold text-white shadow hover:bg-emerald-500"
              >
                Listo
              </button>
            </div>

            <div className="space-y-2 border-b border-white/10 bg-[#121624] px-4 py-2.5">
              <div className="relative">
                <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
                <input
                  type="text"
                  value={mobileNumberFilter}
                  onChange={(e) => setMobileNumberFilter(e.target.value)}
                  placeholder="Buscar número o figura..."
                  className="min-h-[40px] w-full rounded-lg border border-white/15 bg-[#182032] pl-9 pr-3 text-xs font-semibold text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
                />
              </div>

              {!isComboModeActive ? (
                <div className="flex items-center justify-between gap-2">
                  <button
                    type="button"
                    onClick={toggleAllMobileNumbers}
                    className={`min-h-[36px] rounded-lg border px-3 text-xs font-bold transition-colors ${
                      allMobileNumbersChecked
                        ? 'border-indigo-400 bg-indigo-500/25 text-white'
                        : 'border-white/15 bg-white/5 text-slate-200'
                    }`}
                  >
                    {allMobileNumbersChecked
                      ? `Quitar todos (${mobileDropdownEntries.length})`
                      : `Seleccionar todos (${mobileDropdownEntries.length})`}
                  </button>
                  {mobileNumberChecks.length > 0 && (
                    <button
                      type="button"
                      onClick={() => setMobileNumberChecks([])}
                      className="text-xs font-semibold text-rose-300"
                    >
                      Limpiar ({mobileNumberChecks.length})
                    </button>
                  )}
                </div>
              ) : (
                comboSlots.length > 0 && (
                  <div className="flex items-center justify-between text-xs">
                    <span className="font-mono font-bold text-amber-300">
                      {comboSlots.map((t) => `#${t}`).join(' · ')}
                    </span>
                    <button
                      type="button"
                      onClick={() => setComboSlots([])}
                      className="font-semibold text-rose-300"
                    >
                      Limpiar
                    </button>
                  </div>
                )
              )}

              <label className="flex cursor-pointer items-center justify-between rounded-lg border border-white/10 bg-[#182032] px-3 py-2 text-xs font-semibold text-slate-200">
                <span>Cerrar solo al dar Listo</span>
                <input
                  type="checkbox"
                  checked={mobileNumbersKeepOpenUntilDone}
                  onChange={(e) => setMobileNumbersKeepOpenUntilDone(e.target.checked)}
                  className="h-4 w-4 accent-emerald-500"
                />
              </label>
            </div>

            <div className="flex-1 divide-y divide-white/[0.06] overflow-y-auto px-2">
              {filteredMobileEntries.length === 0 ? (
                <p className="py-8 text-center text-xs text-slate-400">
                  No se encontraron números para esa búsqueda.
                </p>
              ) : (
                filteredMobileEntries.map((entry) => {
                  const count = countAnimalInSlip(entry.number);
                  const comboIdx = comboSlots.indexOf(entry.number);
                  const isChecked = isComboModeActive
                    ? comboIdx >= 0
                    : mobileNumberChecks.includes(entry.number);
                  return (
                    <button
                      key={entry.number}
                      type="button"
                      onClick={() => {
                        if (isComboModeActive) {
                          toggleComboBoardToken(entry.number);
                        } else {
                          toggleMobileNumberCheck(entry.number);
                        }
                      }}
                      className={`flex min-h-[50px] w-full items-center justify-between gap-3 px-3 py-2 text-left transition-colors ${
                        isChecked ? 'bg-emerald-500/10' : 'hover:bg-white/[0.04]'
                      }`}
                    >
                      <div className="flex min-w-0 items-center gap-2.5">
                        <span className="font-mono text-sm font-extrabold text-white tabular-nums">
                          {entry.number}
                        </span>
                        <span className="truncate text-sm font-medium text-slate-200">
                          — {entry.name}
                        </span>
                        {count > 0 && !isComboModeActive && (
                          <span className="shrink-0 font-mono text-[11px] font-bold text-emerald-300 tabular-nums">
                            x{count}
                          </span>
                        )}
                      </div>

                      <div
                        className={`flex h-6 w-6 shrink-0 items-center justify-center rounded-md border transition-colors ${
                          isChecked
                            ? isComboModeActive
                              ? 'border-amber-400 bg-amber-400 text-slate-950'
                              : 'border-emerald-400 bg-emerald-500 text-white'
                            : 'border-white/30 bg-transparent text-transparent'
                        }`}
                      >
                        {isComboModeActive && comboIdx >= 0 ? (
                          <span className="font-mono text-[11px] font-extrabold">
                            {comboIdx + 1}
                          </span>
                        ) : (
                          <Check className="h-4 w-4 stroke-[3]" />
                        )}
                      </div>
                    </button>
                  );
                })
              )}
            </div>

            <div className="border-t border-white/10 bg-[#121624] p-4">
              {!isComboModeActive ? (
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    disabled={mobileNumberChecks.length === 0}
                    onClick={() => {
                      const selected = [...mobileNumberChecks];
                      if (selected.length === 0) return;
                      addAnimalPlay(selected);
                      setMobileNumberChecks([]);
                      if (!mobileNumbersKeepOpenUntilDone) {
                        setMobileNumbersSheetOpen(false);
                      }
                    }}
                    className="btn-emerald flex min-h-[46px] flex-1 items-center justify-center gap-1.5 rounded-xl border border-emerald-400/30 px-3 text-xs font-extrabold text-white disabled:cursor-not-allowed disabled:opacity-45"
                  >
                    <Plus className="h-4 w-4 shrink-0" />
                    <span className="truncate">
                      {mobileNumberChecks.length === 0
                        ? 'Selecciona números'
                        : allMobileNumbersChecked
                        ? `Agregar todos (${mobileNumberChecks.length}) · ${formatMoney(
                            Number(amountInput) || 0,
                            currencyOverride
                          )} c/u`
                        : `Agregar (${mobileNumberChecks.length}) · ${formatMoney(
                            Number(amountInput) || 0,
                            currencyOverride
                          )} c/u`}
                    </span>
                  </button>
                  <button
                    type="button"
                    onClick={() => setMobileNumbersSheetOpen(false)}
                    className="min-h-[46px] shrink-0 rounded-xl border border-white/20 bg-white/10 px-4 text-xs font-extrabold text-white transition-colors hover:bg-white/20"
                  >
                    Listo
                  </button>
                </div>
              ) : (
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    disabled={comboSlots.length !== requiredComboCount}
                    onClick={() => {
                      if (addComboPlay(comboSlots) && !mobileNumbersKeepOpenUntilDone) {
                        setMobileNumbersSheetOpen(false);
                      }
                    }}
                    className="btn-emerald flex min-h-[46px] flex-1 items-center justify-center gap-1.5 rounded-xl border border-emerald-400/30 px-3 text-xs font-extrabold text-white disabled:cursor-not-allowed disabled:opacity-45"
                  >
                    <Plus className="h-4 w-4 shrink-0" />
                    Agregar Tripleta ({comboSlots.length}/{requiredComboCount})
                  </button>
                  <button
                    type="button"
                    onClick={() => setMobileNumbersSheetOpen(false)}
                    className="min-h-[46px] shrink-0 rounded-xl border border-white/20 bg-white/10 px-4 text-xs font-extrabold text-white transition-colors hover:bg-white/20"
                  >
                    Listo
                  </button>
                </div>
              )}
            </div>
          </div>
        </div>
      )}

      {/* =====================================================================
          MOBILE BOTTOM SHEET: TICKET SLIP DETALLADO
          ===================================================================== */}
      {mobileTicketSheetOpen && (
        <div
          role="dialog"
          aria-modal="true"
          className="fixed inset-0 z-50 flex items-end bg-black/75 backdrop-blur-xs lg:hidden"
        >
          <div className="flex max-h-[88vh] w-full flex-col rounded-t-2xl border-t border-white/15 bg-[#171b2d] text-slate-100 shadow-2xl">
            <div className="mx-auto my-2 h-1 w-10 rounded-full bg-white/20" />
            <div className="flex items-center justify-between border-b border-white/10 px-4 pb-3">
              <div>
                <h3 className="font-display text-base font-bold text-white">
                  Ticket actual ({plays.length})
                </h3>
                <p className="font-mono text-xs text-emerald-300 tabular-nums">
                  Total: {formatMoney(totalAmount, currencyOverride)}
                </p>
              </div>
              <div className="flex items-center gap-2">
                {plays.length > 0 && (
                  <button
                    type="button"
                    onClick={() => setPlays([])}
                    className="min-h-[38px] rounded-lg border border-rose-500/30 bg-rose-500/15 px-3 text-xs font-bold text-rose-200"
                  >
                    Limpiar
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => setMobileTicketSheetOpen(false)}
                  aria-label="Cerrar ticket"
                  className="flex min-h-[38px] min-w-[38px] items-center justify-center rounded-lg border border-white/15 bg-white/5 text-slate-200"
                >
                  <X className="h-4 w-4" />
                </button>
              </div>
            </div>

            <div className="flex-1 divide-y divide-white/[0.06] overflow-y-auto px-4">
              {plays.length === 0 ? (
                <p className="py-10 text-center text-xs text-slate-400">
                  No hay jugadas agregadas todavía. Toca un animalito o agrega un número para comenzar.
                </p>
              ) : (
                plays.map((p) => (
                  <div key={p.key} className="flex items-center justify-between gap-3 py-3 text-xs">
                    <div className="min-w-0 flex-1">
                      <div className="font-bold text-white">
                        <span className="font-mono text-emerald-300">#{p.animal_number}</span>{' '}
                        {p.animal_name}
                      </div>
                      <div className="text-[11px] text-slate-400">
                        {p.product_name} · {formatDrawTime12h(p.draw_time)}
                      </div>
                    </div>
                    <div className="flex items-center gap-2 shrink-0">
                      <span className="font-mono text-sm font-bold text-white tabular-nums">
                        {formatMoney(p.amount, p.currency)}
                      </span>
                      <button
                        type="button"
                        aria-label="Quitar jugada"
                        onClick={() => setPlays((prev) => prev.filter((x) => x.key !== p.key))}
                        className="flex min-h-[40px] min-w-[40px] items-center justify-center rounded-lg bg-rose-500/15 text-rose-300"
                      >
                        <Trash2 className="h-4 w-4" />
                      </button>
                    </div>
                  </div>
                ))
              )}
            </div>

            <div className="border-t border-white/10 bg-[#121624] p-4 space-y-2">
              <div className="flex items-center justify-between text-xs text-slate-300">
                <span>Premio potencial máx.</span>
                <span className="font-mono font-bold text-emerald-300 tabular-nums">
                  {formatMoney(maxPotentialPrize, currencyOverride)}
                </span>
              </div>
              <button
                type="button"
                disabled={plays.length === 0 || selling}
                onClick={async () => {
                  await handleSellTicket();
                  setMobileTicketSheetOpen(false);
                }}
                className="btn-emerald flex min-h-[48px] w-full items-center justify-center gap-2 rounded-xl border border-emerald-400/30 px-4 py-3 text-sm font-extrabold text-white disabled:opacity-50"
              >
                <Printer className="h-4 w-4" />
                {selling ? 'Registrando Ticket...' : 'Vender Ticket'}
              </button>
            </div>
          </div>
        </div>
      )}

      {/* =====================================================================
          MODAL UNIFICADO PARA ANULA / PAGAR / TRAER / RESULTADOS
          ===================================================================== */}
      {modalMode && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-xs">
          <div className="w-full max-w-md rounded-xl border border-white/15 bg-[#1b1f30] p-5 text-slate-100 shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 pb-3">
              <h3 className="font-display text-base font-bold text-white">
                {modalMode === 'anula' && 'Anular Ticket Pendiente'}
                {modalMode === 'pagar' && 'Verificar y Pagar Premio'}
                {modalMode === 'traer' && 'Traer / Repetir o Reimprimir Ticket'}
                {modalMode === 'resultados' && `Resultados (${drawDate})`}
              </h3>
              <button
                type="button"
                onClick={() => setModalMode(null)}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            {modalMode === 'resultados' ? (
              <div className="mt-4 max-h-[360px] space-y-2 overflow-y-auto text-xs">
                {todayDraws.length === 0 ? (
                  <p className="py-6 text-center text-slate-400">
                    No hay resultados publicados para {drawDate}.
                  </p>
                ) : (
                  todayDraws.map((d) => (
                    <div
                      key={d.id}
                      className="flex items-center justify-between rounded-lg border border-white/10 bg-[#121521] px-3 py-2"
                    >
                      <div>
                        <div className="font-bold text-white">{d.product_name}</div>
                        <div className="text-[11px] text-slate-400">
                          {formatDrawTime12h(d.draw_time)}
                        </div>
                      </div>
                      <div className="text-right font-mono font-bold text-emerald-300">
                        #{d.winning_number} {d.winning_animal}
                      </div>
                    </div>
                  ))
                )}
              </div>
            ) : (
              <>
                <form onSubmit={handleModalTicketSearch} className="mt-4 flex gap-2">
                  <input
                    type="text"
                    autoFocus
                    required
                    value={ticketQuery}
                    onChange={(e) => setTicketQuery(e.target.value)}
                    placeholder="Serial (TK-...) o PIN de 6 dígitos"
                    className="flex-1 rounded-lg border border-white/15 bg-[#121521] px-3 py-2 font-mono text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
                  />
                  <button
                    type="submit"
                    disabled={modalBusy}
                    className="btn-emerald rounded-lg px-4 py-2 text-xs font-bold text-white disabled:opacity-50"
                  >
                    Buscar
                  </button>
                </form>

                {modalError && (
                  <div className="mt-3 rounded-lg border border-rose-500/40 bg-rose-500/15 px-3 py-2 text-xs text-rose-200">
                    {modalError}
                  </div>
                )}

                {modalSuccess && (
                  <div className="mt-3 rounded-lg border border-emerald-400/40 bg-emerald-500/15 px-3 py-2 text-xs text-emerald-100">
                    {modalSuccess}
                  </div>
                )}

                {foundTicket && (
                  <div className="mt-4 space-y-3 rounded-lg border border-white/10 bg-[#121521] p-4 text-xs">
                    <div className="flex items-center justify-between">
                      <span className="font-mono font-bold text-white">{foundTicket.serial}</span>
                      <span className="font-bold text-emerald-300">
                        {STATUS_LABELS[foundTicket.status]}
                      </span>
                    </div>
                    <div className="text-slate-300">
                      {foundTicket.agency_name} · {foundTicket.items.length} jugadas ·{' '}
                      <strong className="font-mono text-white">
                        {formatMoney(foundTicket.total_amount, foundTicket.currency)}
                      </strong>
                    </div>

                    {foundTicket.total_prize > 0 && (
                      <div className="rounded-md border border-emerald-400/40 bg-emerald-500/15 p-2.5 text-emerald-100">
                        <div className="text-[11px] font-bold text-emerald-300">PREMIO</div>
                        <div className="font-mono text-base font-extrabold text-white tabular-nums">
                          {formatMoney(foundTicket.total_prize, foundTicket.currency)}
                        </div>
                      </div>
                    )}

                    {modalMode === 'anula' && foundTicket.status === 'pendiente' && (
                      <input
                        type="text"
                        value={voidReason}
                        onChange={(e) => setVoidReason(e.target.value)}
                        placeholder="Motivo de anulación"
                        className="w-full rounded border border-white/15 bg-[#1b1f30] px-2.5 py-1.5 text-xs text-white"
                      />
                    )}

                    <div className="flex flex-wrap items-center justify-end gap-2 pt-1">
                      <button
                        type="button"
                        onClick={() => void shareTicketViaWhatsApp(foundTicket, printerSettings, 'whatsapp')}
                        className="inline-flex items-center gap-1 rounded-lg border border-emerald-400/35 bg-emerald-500/15 px-3 py-1.5 font-semibold text-emerald-200 hover:bg-emerald-500/30"
                      >
                        <MessageCircle className="h-3.5 w-3.5" />
                        WhatsApp
                      </button>

                      <button
                        type="button"
                        onClick={() => onPrintTicket(foundTicket)}
                        className="rounded-lg border border-white/15 bg-white/[0.06] px-3 py-1.5 font-semibold text-slate-200 hover:bg-white/[0.12]"
                      >
                        Reimprimir
                      </button>

                      {modalMode === 'traer' && (
                        <button
                          type="button"
                          onClick={handleModalCloneToSlip}
                          className="inline-flex items-center gap-1 rounded-lg bg-[#1d63b8] px-3 py-1.5 font-bold text-white hover:bg-[#2473d3]"
                        >
                          <CopyPlus className="h-3.5 w-3.5" />
                          Cargar al Ticket
                        </button>
                      )}

                      {modalMode === 'pagar' && foundTicket.status === 'premiado' && (
                        <button
                          type="button"
                          disabled={modalBusy}
                          onClick={handleModalPay}
                          className="btn-emerald inline-flex items-center gap-1 rounded-lg px-3.5 py-1.5 font-bold text-white"
                        >
                          <CheckCircle2 className="h-3.5 w-3.5" />
                          Pagar Premio
                        </button>
                      )}

                      {modalMode === 'anula' && foundTicket.status === 'pendiente' && (
                        <button
                          type="button"
                          disabled={modalBusy}
                          onClick={handleModalVoid}
                          className="inline-flex items-center gap-1 rounded-lg bg-rose-600 px-3.5 py-1.5 font-bold text-white hover:bg-rose-500"
                        >
                          <Ban className="h-3.5 w-3.5" />
                          Confirmar Anulación
                        </button>
                      )}
                    </div>
                  </div>
                )}
              </>
            )}
          </div>
        </div>
      )}
    </>
  );
};
