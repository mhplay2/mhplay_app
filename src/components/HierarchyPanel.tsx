import React, {useCallback, useEffect, useMemo, useState} from 'react';
import {
  Activity,
  BarChart2,
  Edit3,
  KeyRound,
  Lock,
  Network,
  PackageCheck,
  Plus,
  Power,
  RefreshCw,
  RotateCcw,
  Save,
  Search,
  ShieldAlert,
  Trash2,
  Unlock,
  Users,
  X,
} from 'lucide-react';
import {api} from '../lib/api';
import {
  DEFAULT_EFFECTIVE_PERMISSIONS,
  ROLE_LABELS,
  formatDrawTime12h,
  getLocalTodayISO,
  getProductGameTypeCode,
  isTerminalProduct,
  isTripleProduct,
  isTripletaProduct,
  normalizePlayNumber,
  type CuposStatusResponse,
  type EffectivePermissions,
  type HierarchyNode,
  type LotteryProduct,
  type Role,
  type TopeJugada,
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
import {BancaProductosModule} from './BancaProductosModule';

export type HierarchyLevelFilter = 'ALL' | 'SUPERBANCA' | 'BANCA' | 'LISTERO' | 'AGENCIA';

const LEVEL_FILTER_TO_ROLE: Record<Exclude<HierarchyLevelFilter, 'ALL'>, Role> = {
  SUPERBANCA: 'superbanca',
  BANCA: 'banca',
  LISTERO: 'listero',
  AGENCIA: 'agencia',
};

interface HierarchyPanelProps {
  nodes: HierarchyNode[];
  products: LotteryProduct[];
  currentUser: HierarchyNode;
  permissions?: EffectivePermissions;
  activeLevelFilter?: HierarchyLevelFilter;
  onLevelFilterChange?: (level: HierarchyLevelFilter) => void;
  onRefresh: () => Promise<void>;
}

const NEXT_ROLES_BY_PARENT: Record<Role, Role[]> = {
  ROLE_MASTER_ADMIN: ['superbanca', 'banca', 'listero', 'agencia'],
  ROLE_SUPERBANCA_MAESTRA: [],
  superbanca: ['banca', 'listero', 'agencia'],
  banca: ['listero', 'agencia'],
  listero: ['agencia'],
  agencia: [],
};

const isLevelAllowedForRole = (level: HierarchyLevelFilter, role: Role): boolean => {
  if (role === 'listero') {
    return level === 'ALL' || level === 'LISTERO' || level === 'AGENCIA';
  }
  if (role === 'banca') {
    return level === 'ALL' || level === 'BANCA' || level === 'LISTERO' || level === 'AGENCIA';
  }
  return true;
};

const EMPTY_NODES: HierarchyNode[] = [];
const EMPTY_PRODUCTS: LotteryProduct[] = [];

export const HierarchyPanel: React.FC<HierarchyPanelProps> = ({
  nodes = EMPTY_NODES,
  products = EMPTY_PRODUCTS,
  currentUser,
  permissions = DEFAULT_EFFECTIVE_PERMISSIONS,
  activeLevelFilter: controlledLevelFilter,
  onLevelFilterChange,
  onRefresh,
}) => {
  const allowedChildRoles = NEXT_ROLES_BY_PARENT[currentUser.role];
  const [internalLevelFilter, setInternalLevelFilter] = useState<HierarchyLevelFilter>('ALL');
  const rawLevelFilter = controlledLevelFilter ?? internalLevelFilter;
  const activeLevelFilter = isLevelAllowedForRole(rawLevelFilter, currentUser.role)
    ? rawLevelFilter
    : 'ALL';
  const [showCreateModal, setShowCreateModal] = useState(false);
  const [role, setRole] = useState<Role>(allowedChildRoles[0] || 'agencia');
  const [parentId, setParentId] = useState<number>(currentUser.id);
  const [name, setName] = useState('');
  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [createGameConfig, setCreateGameConfig] = useState<GameTypeConfigValues>(() =>
    getDefaultGameTypeConfigForRole(allowedChildRoles[0] || 'agencia')
  );
  const [createFiscal, setCreateFiscal] = useState<FiscalFormValues>(EMPTY_FISCAL_FORM);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [editNode, setEditNode] = useState<HierarchyNode | null>(null);
  const [editName, setEditName] = useState('');
  const [editGameConfig, setEditGameConfig] = useState<GameTypeConfigValues>(() =>
    getDefaultGameTypeConfigForRole('agencia')
  );
  const [editPassword, setEditPassword] = useState('');
  const [editFiscal, setEditFiscal] = useState<FiscalFormValues>(EMPTY_FISCAL_FORM);
  const [editSaving, setEditSaving] = useState(false);
  const [editError, setEditError] = useState<string | null>(null);

  const [resetNode, setResetNode] = useState<HierarchyNode | null>(null);
  const [resetPasswordVal, setResetPasswordVal] = useState('');
  const [bancaProductosModalId, setBancaProductosModalId] = useState<number | null | undefined>(undefined);

  const [topes, setTopes] = useState<TopeJugada[]>([]);
  const [topeNodeId, setTopeNodeId] = useState<string>(
    currentUser.role === 'superbanca' ? 'global' : String(currentUser.id)
  );
  const [topeProductId, setTopeProductId] = useState<string>('all');
  const [topeAnimalNumber, setTopeAnimalNumber] = useState<string>('');
  const [topeMaxAmount, setTopeMaxAmount] = useState<string>('2500');
  const [topeSaving, setTopeSaving] = useState(false);
  const [topeError, setTopeError] = useState<string | null>(null);
  const [topeSuccess, setTopeSuccess] = useState<string | null>(null);
  const [topeRoleFilter, setTopeRoleFilter] = useState<'all' | 'global' | Role>('all');

  const [bancaFilterId, setBancaFilterId] = useState<string>('all');
  const [listeroFilterId, setListeroFilterId] = useState<string>('all');
  const [agenciaFilterId, setAgenciaFilterId] = useState<string>('all');

  const canSelectGlobal = currentUser.role === 'ROLE_MASTER_ADMIN';
  const canSelectBancaRoot =
    currentUser.role === 'superbanca' || currentUser.role === 'ROLE_MASTER_ADMIN';

  const bancasOptions = useMemo(() => nodes.filter((n) => n.role === 'banca'), [nodes]);

  const listerosOptions = useMemo(() => {
    return nodes.filter((n) => {
      if (n.role !== 'listero') return false;
      if (bancaFilterId !== 'all') return n.parent_id === Number(bancaFilterId);
      if (currentUser.role === 'banca') return n.parent_id === currentUser.id;
      return true;
    });
  }, [nodes, bancaFilterId, currentUser]);

  const agenciasOptions = useMemo(() => {
    return nodes.filter((n) => {
      if (n.role !== 'agencia') return false;
      if (listeroFilterId !== 'all') {
        return n.parent_id === Number(listeroFilterId);
      }
      if (currentUser.role === 'listero') {
        return n.parent_id === currentUser.id;
      }
      if (bancaFilterId !== 'all' || currentUser.role === 'banca') {
        const targetBancaId =
          bancaFilterId !== 'all' ? Number(bancaFilterId) : currentUser.id;
        const listeroIds = new Set(
          nodes
            .filter((x) => x.role === 'listero' && x.parent_id === targetBancaId)
            .map((x) => x.id)
        );
        return n.parent_id !== null && listeroIds.has(n.parent_id);
      }
      return true;
    });
  }, [nodes, bancaFilterId, listeroFilterId, currentUser]);

  const corpNodeId = useMemo(() => {
    if (agenciaFilterId !== 'all') return agenciaFilterId;
    if (listeroFilterId !== 'all') return listeroFilterId;
    if (bancaFilterId !== 'all') return bancaFilterId;
    return canSelectGlobal ? 'global' : String(currentUser.id);
  }, [agenciaFilterId, listeroFilterId, bancaFilterId, canSelectGlobal, currentUser]);

  const effectiveHierarchyParams = useMemo(() => {
    const bancaId =
      bancaFilterId !== 'all'
        ? Number(bancaFilterId)
        : currentUser.role === 'banca'
        ? currentUser.id
        : null;
    const listeroId =
      listeroFilterId !== 'all'
        ? Number(listeroFilterId)
        : currentUser.role === 'listero'
        ? currentUser.id
        : null;
    const agenciaId = agenciaFilterId !== 'all' ? Number(agenciaFilterId) : null;
    return {banca_id: bancaId, listero_id: listeroId, agencia_id: agenciaId};
  }, [bancaFilterId, listeroFilterId, agenciaFilterId, currentUser]);

  const targetScopeInfo = useMemo(() => {
    if (agenciaFilterId !== 'all') {
      const n = nodes.find((x) => x.id === Number(agenciaFilterId));
      return {
        level: 'Agencia / Taquilla',
        name: n ? `${n.name} (${n.code})` : `Agencia #${agenciaFilterId}`,
        isLeaf: true,
      };
    }
    if (listeroFilterId !== 'all') {
      const n = nodes.find((x) => x.id === Number(listeroFilterId));
      return {
        level: 'Listero',
        name: n ? `${n.name} (${n.code})` : `Listero #${listeroFilterId}`,
        isLeaf: false,
      };
    }
    if (bancaFilterId !== 'all') {
      const n = nodes.find((x) => x.id === Number(bancaFilterId));
      return {
        level: 'Banca',
        name: n ? `${n.name} (${n.code})` : `Banca #${bancaFilterId}`,
        isLeaf: false,
      };
    }
    if (canSelectGlobal) {
      return {
        level: 'Global / Red Completa',
        name: 'Toda la Red (Valor Base Predeterminado)',
        isLeaf: false,
      };
    }
    return {
      level: ROLE_LABELS[currentUser.role],
      name: `${currentUser.name} (${currentUser.code})`,
      isLeaf: false,
    };
  }, [agenciaFilterId, listeroFilterId, bancaFilterId, nodes, canSelectGlobal, currentUser]);

  const [corpMonedaFilter, setCorpMonedaFilter] = useState<string>('TODAS');
  const [corpTipoJuegoFilter, setCorpTipoJuegoFilter] = useState<string>('TODOS');

  const [quickPorcentaje, setQuickPorcentaje] = useState('18');
  const [quickParticipa, setQuickParticipa] = useState('35');
  const [quickMin, setQuickMin] = useState('');
  const [quickFraccion, setQuickFraccion] = useState('');
  const [quickMax, setQuickMax] = useState('500000');
  const [quickTiempo, setQuickTiempo] = useState('');
  const [quickFinal, setQuickFinal] = useState('');
  const [quickTerminal, setQuickTerminal] = useState('');
  const [quickMoneda, setQuickMoneda] = useState('BOLIVARES');
  const [quickCascadeChildren, setQuickCascadeChildren] = useState(false);

  type CorpRowValues = {
    porcentaje: string;
    participa: string;
    limite_minimo: string;
    venta_fraccion: string;
    monto_maximo: string;
    limite_tiempo: string;
    limite_final: string;
    limite_terminal: string;
  };
  type CorpRowMeta = {
    source: 'custom' | 'inherited' | 'default';
    inheritedFrom: string | null;
    topeId: number | null;
    maxCap: number | null;
    pctCap: number | null;
    partCap: number | null;
    sumCap: number | null;
    capOwner: string | null;
  };

  const [rowInputs, setRowInputs] = useState<Record<string, CorpRowValues>>({});
  const [savedRowSnapshots, setSavedRowSnapshots] = useState<Record<string, CorpRowValues>>({});
  const [rowMetaMap, setRowMetaMap] = useState<Record<string, CorpRowMeta>>({});

  useEffect(() => {
    const nextInputs: Record<string, CorpRowValues> = {};
    const nextSnapshots: Record<string, CorpRowValues> = {};
    const nextMeta: Record<string, CorpRowMeta> = {};

    const targetNumId = corpNodeId === 'global' ? null : Number(corpNodeId);
    const targetNode = targetNumId ? nodes.find((n) => n.id === targetNumId) : null;
    const isTopLevel =
      corpNodeId === 'global' || targetNode?.role === 'superbanca';

    // Cadena de ancestros desde el padre directo hasta Superbanca (o Global si no hay Superbanca)
    const ancestorChain: (number | null)[] = [];
    let hasSuperbancaAncestor = targetNode?.role === 'superbanca';
    if (targetNumId !== null) {
      let cursor = targetNode?.parent_id ?? null;
      const visited = new Set<number>();
      while (cursor && !visited.has(cursor)) {
        visited.add(cursor);
        ancestorChain.push(cursor);
        const pNode = nodes.find((n) => n.id === cursor);
        if (pNode?.role === 'superbanca') {
          hasSuperbancaAncestor = true;
        }
        cursor = pNode?.parent_id ?? null;
      }
      // Incluir superiores visibles en topes que estén arriba de currentUser (para banca/listero)
      const ownSubtreeIds = new Set(nodes.map((n) => n.id));
      const externalAncestors: {id: number; rank: number}[] = [];
      for (const t of topes) {
        if (
          t.nodo_id !== null &&
          !ownSubtreeIds.has(t.nodo_id) &&
          !ancestorChain.includes(t.nodo_id) &&
          !externalAncestors.some((x) => x.id === t.nodo_id)
        ) {
          const rank =
            t.nodo_rol === 'listero'
              ? 1
              : t.nodo_rol === 'banca'
              ? 2
              : t.nodo_rol === 'superbanca'
              ? 3
              : 4;
          if (t.nodo_rol === 'superbanca') {
            hasSuperbancaAncestor = true;
          }
          externalAncestors.push({id: t.nodo_id, rank});
        }
      }
      externalAncestors.sort((a, b) => a.rank - b.rank);
      for (const ext of externalAncestors) {
        ancestorChain.push(ext.id);
      }
      if (!hasSuperbancaAncestor) {
        ancestorChain.push(null);
      }
    }

    const findBestNodeRule = (nId: number | null, prodId: number, m: string) => {
      const candidates = topes.filter(
        (t) =>
          t.activo &&
          t.nodo_id === nId &&
          t.numero_animal === null &&
          (t.moneda || 'BOLIVARES') === m &&
          (t.producto_id === prodId || t.producto_id === null)
      );
      if (candidates.length === 0) return null;
      candidates.sort((a, b) => {
        const pa = a.producto_id !== null ? 0 : 1;
        const pb = b.producto_id !== null ? 0 : 1;
        if (pa !== pb) return pa - pb;
        return b.id - a.id;
      });
      return candidates[0];
    };

    for (const p of products) {
      for (const m of ['BOLIVARES', 'DOLARES']) {
        const key = `${corpNodeId}-${p.id}-${m}`;
        const directMatch = topes.find(
          (t) =>
            (t.nodo_id === null ? 'global' : String(t.nodo_id)) === corpNodeId &&
            t.producto_id === p.id &&
            t.numero_animal === null &&
            (t.moneda || 'BOLIVARES') === m
        );

        let inheritedMatch: TopeJugada | null = null;
        if (!directMatch) {
          for (const ancId of ancestorChain) {
            const candidate = findBestNodeRule(ancId, p.id, m);
            if (candidate) {
              inheritedMatch = candidate;
              break;
            }
          }
        }

        const chosen = directMatch || inheritedMatch;
        const vals: CorpRowValues = {
          porcentaje: chosen ? String(chosen.porcentaje ?? 18) : '18',
          participa: chosen ? String(chosen.participa ?? 35) : '35',
          limite_minimo: chosen && chosen.limite_minimo ? String(chosen.limite_minimo) : '',
          venta_fraccion: chosen && chosen.venta_fraccion ? String(chosen.venta_fraccion) : '',
          monto_maximo: chosen ? String(chosen.monto_maximo ?? (p.max_bet || 500000)) : String(p.max_bet || 500000),
          limite_tiempo: chosen && chosen.limite_tiempo ? String(chosen.limite_tiempo) : '',
          limite_final: chosen && chosen.limite_final ? String(chosen.limite_final) : '',
          limite_terminal: chosen && chosen.limite_terminal ? String(chosen.limite_terminal) : '',
        };

        // Calcular Candado Jerárquico máximo permitido para este nodo
        let maxCap: number | null = null;
        let pctCap: number | null = null;
        let partCap: number | null = null;
        let sumCap: number | null = null;
        let capOwner: string | null = null;
        if (!isTopLevel) {
          for (const ancId of ancestorChain) {
            const ancRule = findBestNodeRule(ancId, p.id, m);
            if (!ancRule) continue;
            const ownerName = ancRule.nodo_nombre || 'Superbanca / Global';
            if (maxCap === null || ancRule.monto_maximo < maxCap) {
              maxCap = ancRule.monto_maximo;
              capOwner = ownerName;
            }
            if (pctCap === null || ancRule.porcentaje < pctCap) {
              pctCap = ancRule.porcentaje;
            }
            if (partCap === null || ancRule.participa < partCap) {
              partCap = ancRule.participa;
            }
            const ancSum = (ancRule.porcentaje ?? 0) + (ancRule.participa ?? 0);
            if (sumCap === null || ancSum < sumCap) {
              sumCap = ancSum;
              if (!capOwner) capOwner = ownerName;
            }
          }
        }

        nextInputs[key] = vals;
        nextSnapshots[key] = {...vals};
        nextMeta[key] = {
          source: directMatch ? 'custom' : inheritedMatch ? 'inherited' : 'default',
          inheritedFrom: inheritedMatch
            ? inheritedMatch.nodo_nombre || 'Global / Superbanca'
            : null,
          topeId: directMatch ? directMatch.id : null,
          maxCap,
          pctCap,
          partCap,
          sumCap,
          capOwner,
        };
      }
    }

    setRowInputs(nextInputs);
    setSavedRowSnapshots(nextSnapshots);
    setRowMetaMap(nextMeta);
  }, [topes, products, corpNodeId, nodes]);

  const filteredCorpProducts = useMemo(() => {
    return products.filter((p) => {
      if (corpTipoJuegoFilter === 'TODOS') return true;
      const code = getProductGameTypeCode(p);
      if (corpTipoJuegoFilter === 'ANIMAL') return code === 'ANIMALITOS';
      if (corpTipoJuegoFilter === 'TRIPLE') return code === 'TRIPLES';
      return code === corpTipoJuegoFilter;
    });
  }, [products, corpTipoJuegoFilter]);

  const isRowDirty = useCallback(
    (key: string) => {
      const cur = rowInputs[key];
      const snap = savedRowSnapshots[key];
      if (!cur || !snap) return false;
      return (
        cur.porcentaje !== snap.porcentaje ||
        cur.participa !== snap.participa ||
        cur.limite_minimo !== snap.limite_minimo ||
        cur.venta_fraccion !== snap.venta_fraccion ||
        cur.monto_maximo !== snap.monto_maximo ||
        cur.limite_tiempo !== snap.limite_tiempo ||
        cur.limite_final !== snap.limite_final ||
        cur.limite_terminal !== snap.limite_terminal
      );
    },
    [rowInputs, savedRowSnapshots]
  );

  const dirtyRowEntries = useMemo(() => {
    const entries: {key: string; prodId: number; moneda: string; vals: CorpRowValues}[] = [];
    for (const p of products) {
      for (const m of ['BOLIVARES', 'DOLARES']) {
        const key = `${corpNodeId}-${p.id}-${m}`;
        if (isRowDirty(key) && rowInputs[key]) {
          entries.push({key, prodId: p.id, moneda: m, vals: rowInputs[key]});
        }
      }
    }
    return entries;
  }, [products, corpNodeId, isRowDirty, rowInputs]);

  const validateRowClientCandado = (
    prodName: string,
    moneda: string,
    vals: CorpRowValues,
    meta?: CorpRowMeta
  ): string | null => {
    const pct = Number(vals.porcentaje) || 0;
    const part = Number(vals.participa) || 0;
    const max = Number(vals.monto_maximo) || 0;
    const min = Number(vals.limite_minimo) || 0;
    if (max <= 0) {
      return `${prodName} (${moneda}): el límite máximo debe ser mayor a 0.`;
    }
    if (pct < 0 || pct > 100 || part < 0 || part > 100) {
      return `${prodName} (${moneda}): Porcentaje y Participa deben estar entre 0% y 100%.`;
    }
    if (pct + part > 100) {
      return `${prodName} (${moneda}): Porcentaje (${pct}%) + Participa (${part}%) supera el 100% permitido.`;
    }
    if (min > 0 && min > max) {
      return `${prodName} (${moneda}): el límite mínimo (${min}) no puede superar al límite máximo (${max}).`;
    }
    if (meta) {
      if (meta.maxCap !== null && max > meta.maxCap) {
        return `Candado jerárquico en ${prodName} (${moneda}): el cupo máximo (${max}) supera el tope de ${meta.capOwner || 'nivel superior'} (${meta.maxCap}).`;
      }
      if (meta.pctCap !== null && pct > meta.pctCap) {
        return `Candado jerárquico en ${prodName} (${moneda}): la comisión (${pct}%) supera el máximo permitido (${meta.pctCap}%).`;
      }
      if (meta.partCap !== null && part > meta.partCap) {
        return `Candado jerárquico en ${prodName} (${moneda}): la participación (${part}%) supera el máximo permitido (${meta.partCap}%).`;
      }
      if (meta.sumCap !== null && pct + part > meta.sumCap) {
        return `Candado jerárquico en ${prodName} (${moneda}): Porcentaje + Participa (${(pct + part).toFixed(2)}%) excede el margen permitido por Superbanca / superior (${meta.sumCap}%).`;
      }
    }
    return null;
  };

  const handleSaveProductCorp = async (prodId: number, moneda: string) => {
    const key = `${corpNodeId}-${prodId}-${moneda}`;
    const vals = rowInputs[key];
    if (!vals) return;
    const prod = products.find((p) => p.id === prodId);
    const clientErr = validateRowClientCandado(
      prod?.name || `Producto #${prodId}`,
      moneda,
      vals,
      rowMetaMap[key]
    );
    if (clientErr) {
      setTopeError(clientErr);
      setTopeSuccess(null);
      return;
    }

    setTopeError(null);
    setTopeSuccess(null);
    setTopeSaving(true);
    try {
      const res = await api.batchSaveCorporateRows({
        ...effectiveHierarchyParams,
        rows: [
          {
            producto_id: prodId,
            moneda,
            porcentaje: Number(vals.porcentaje) || 0,
            participa: Number(vals.participa) || 0,
            limite_minimo: Number(vals.limite_minimo) || 0,
            venta_fraccion: Number(vals.venta_fraccion) || 0,
            monto_maximo: Number(vals.monto_maximo) || 1000,
            limite_tiempo: Number(vals.limite_tiempo) || 0,
            limite_final: Number(vals.limite_final) || 0,
            limite_terminal: Number(vals.limite_terminal) || 0,
          },
        ],
      });
      const clampNote =
        res.clamped_count > 0
          ? ` (${res.clamped_count} regla(s) subordinada(s) ajustada(s) por Candado Jerárquico)`
          : '';
      if (res.target_node_id !== null && res.sync_applied !== true) {
        setTopeError(
          'Regla por producto guardada, pero falta ejecutar la migración 011_mhplay_sync_usuarios_corporate.sql en el SQL Editor de Supabase para sincronizar Comisión y Tope Jugada en la tabla superior.'
        );
      } else {
        const syncNote =
          res.target_node_id !== null && res.sync_applied
            ? ` · Tabla de usuarios sincronizada (${res.synced_commission_pct ?? 0}% · Tope Bs. ${Number(res.synced_max_bet_limit ?? 0).toLocaleString('es-VE')})`
            : '';
        setTopeSuccess(
          `Regla guardada para ${targetScopeInfo.level}: ${targetScopeInfo.name}.${syncNote}${clampNote}`
        );
      }
      await Promise.all([loadTopesAndStatus(true), onRefresh()]);
    } catch (err) {
      setTopeError(err instanceof Error ? err.message : 'Error al guardar.');
    } finally {
      setTopeSaving(false);
    }
  };

  const handleBatchSaveDirtyRows = async () => {
    if (dirtyRowEntries.length === 0) return;
    for (const entry of dirtyRowEntries) {
      const prod = products.find((p) => p.id === entry.prodId);
      const clientErr = validateRowClientCandado(
        prod?.name || `Producto #${entry.prodId}`,
        entry.moneda,
        entry.vals,
        rowMetaMap[entry.key]
      );
      if (clientErr) {
        setTopeError(clientErr);
        setTopeSuccess(null);
        return;
      }
    }

    setTopeError(null);
    setTopeSuccess(null);
    setTopeSaving(true);
    try {
      const res = await api.batchSaveCorporateRows({
        ...effectiveHierarchyParams,
        rows: dirtyRowEntries.map((entry) => ({
          producto_id: entry.prodId,
          moneda: entry.moneda,
          porcentaje: Number(entry.vals.porcentaje) || 0,
          participa: Number(entry.vals.participa) || 0,
          limite_minimo: Number(entry.vals.limite_minimo) || 0,
          venta_fraccion: Number(entry.vals.venta_fraccion) || 0,
          monto_maximo: Number(entry.vals.monto_maximo) || 1000,
          limite_tiempo: Number(entry.vals.limite_tiempo) || 0,
          limite_final: Number(entry.vals.limite_final) || 0,
          limite_terminal: Number(entry.vals.limite_terminal) || 0,
        })),
      });
      const clampNote =
        res.clamped_count > 0
          ? ` · ${res.clamped_count} subordinado(s) ajustado(s) por candado`
          : '';
      if (res.target_node_id !== null && res.sync_applied !== true) {
        setTopeError(
          `Se guardaron ${res.updated_count} cambio(s) en productos, pero falta ejecutar la migración 011_mhplay_sync_usuarios_corporate.sql en el SQL Editor de Supabase para sincronizar Comisión y Tope Jugada en la tabla superior.`
        );
      } else {
        const syncNote =
          res.target_node_id !== null && res.sync_applied
            ? ` · Tabla de usuarios sincronizada (${res.synced_commission_pct ?? 0}% · Tope Bs. ${Number(res.synced_max_bet_limit ?? 0).toLocaleString('es-VE')})`
            : '';
        setTopeSuccess(
          `Se guardaron ${res.updated_count} cambio(s) en ${targetScopeInfo.level}: ${targetScopeInfo.name}${syncNote}${clampNote}.`
        );
      }
      await Promise.all([loadTopesAndStatus(true), onRefresh()]);
    } catch (err) {
      setTopeError(err instanceof Error ? err.message : 'Error al guardar los cambios.');
    } finally {
      setTopeSaving(false);
    }
  };

  const handleDiscardDirtyRows = () => {
    setRowInputs({...savedRowSnapshots});
    setTopeError(null);
    setTopeSuccess(null);
  };

  const handleResetRowToInherited = async (topeId: number) => {
    setTopeError(null);
    setTopeSuccess(null);
    setTopeSaving(true);
    try {
      await api.deleteTope(topeId);
      setTopeSuccess('Regla personalizada eliminada: ahora hereda del nivel superior.');
      await Promise.all([loadTopesAndStatus(true), onRefresh()]);
    } catch (err) {
      setTopeError(err instanceof Error ? err.message : 'No se pudo restablecer la regla.');
    } finally {
      setTopeSaving(false);
    }
  };

  const handleApplyQuickConfig = async (e: React.FormEvent) => {
    e.preventDefault();
    const pct = Number(quickPorcentaje) || 0;
    const part = Number(quickParticipa) || 0;
    const max = quickMax.trim() === '' ? 500000 : Number(quickMax);
    const min = Number(quickMin) || 0;

    if (Number.isNaN(max) || max <= 0) {
      setTopeError('El límite máximo debe ser mayor a 0.');
      return;
    }
    if (pct < 0 || pct > 100 || part < 0 || part > 100 || pct + part > 100) {
      setTopeError(
        `Margen inválido: Porcentaje (${pct}%) + Participa (${part}%) no puede superar el 100%.`
      );
      return;
    }
    if (min > 0 && min > max) {
      setTopeError('El límite mínimo no puede ser mayor al límite máximo.');
      return;
    }
    if (filteredCorpProducts.length === 0) {
      setTopeError('No hay productos visibles para aplicar la configuración masiva.');
      return;
    }

    const targetMonedas = quickMoneda === 'TODAS' ? ['BOLIVARES', 'DOLARES'] : [quickMoneda];
    for (const p of filteredCorpProducts) {
      for (const m of targetMonedas) {
        const key = `${corpNodeId}-${p.id}-${m}`;
        const clientErr = validateRowClientCandado(
          p.name,
          m,
          {
            porcentaje: quickPorcentaje,
            participa: quickParticipa,
            limite_minimo: quickMin,
            venta_fraccion: quickFraccion,
            monto_maximo: quickMax.trim() === '' ? '500000' : quickMax,
            limite_tiempo: quickTiempo,
            limite_final: quickFinal,
            limite_terminal: quickTerminal,
          },
          rowMetaMap[key]
        );
        if (clientErr) {
          setTopeError(clientErr);
          setTopeSuccess(null);
          return;
        }
      }
    }

    setTopeError(null);
    setTopeSuccess(null);
    setTopeSaving(true);
    try {
      const res = await api.bulkUpsertCorporateConfig({
        ...effectiveHierarchyParams,
        product_ids: filteredCorpProducts.map((p) => p.id),
        monedas: targetMonedas,
        porcentaje: pct,
        participa: part,
        limite_minimo: min,
        venta_fraccion: Number(quickFraccion) || 0,
        monto_maximo: max,
        limite_tiempo: Number(quickTiempo) || 0,
        limite_final: Number(quickFinal) || 0,
        limite_terminal: Number(quickTerminal) || 0,
        cascade_children: !targetScopeInfo.isLeaf && quickCascadeChildren,
      });
      const clampMsg =
        res.clamped_count > 0
          ? ` · ${res.clamped_count} regla(s) subordinada(s) ajustada(s) por Candado Jerárquico`
          : '';
      if (res.target_node_id !== null && res.sync_applied !== true) {
        setTopeError(
          `Configuración masiva aplicada (${res.updated_count} reglas), pero falta ejecutar la migración 011_mhplay_sync_usuarios_corporate.sql en el SQL Editor de Supabase para actualizar Comisión y Tope Jugada en la tabla superior.`
        );
      } else {
        const syncNote =
          res.target_node_id !== null && res.sync_applied
            ? ` · Tabla de usuarios sincronizada (${res.synced_commission_pct ?? 0}% · Tope Bs. ${Number(res.synced_max_bet_limit ?? 0).toLocaleString('es-VE')})`
            : '';
        setTopeSuccess(
          `Configuración masiva aplicada a ${targetScopeInfo.level} (${targetScopeInfo.name}): ${res.updated_count} regla(s) actualizada(s)${syncNote}${clampMsg}.`
        );
      }
      await Promise.all([loadTopesAndStatus(true), onRefresh()]);
    } catch (err) {
      setTopeError(err instanceof Error ? err.message : 'Error al aplicar configuración rápida.');
    } finally {
      setTopeSaving(false);
    }
  };

  const [cupoDate, setCupoDate] = useState<string>(getLocalTodayISO());
  const [cupoProductFilter, setCupoProductFilter] = useState<string>('all');
  const [cuposStatus, setCuposStatus] = useState<CuposStatusResponse | null>(null);
  const [loadingStatus, setLoadingStatus] = useState(false);

  const loadTopesAndStatus = useCallback(async (forceRefresh = false) => {
    try {
      const [topesRes, statusRes] = await Promise.all([
        api.getTopes(forceRefresh),
        api
          .getCuposStatus({
            date: cupoDate,
            product_id: cupoProductFilter === 'all' ? 0 : Number(cupoProductFilter),
          })
          .catch(() => null),
      ]);
      setTopes(topesRes.topes || []);
      if (statusRes) setCuposStatus(statusRes);
    } catch {
      // Ignored until authenticated/migrated
    }
  }, [cupoDate, cupoProductFilter]);

  useEffect(() => {
    loadTopesAndStatus(false);
  }, [nodes.length, loadTopesAndStatus]);

  const refreshStatusOnly = async () => {
    setLoadingStatus(true);
    try {
      const statusRes = await api.getCuposStatus({
        date: cupoDate,
        product_id: cupoProductFilter === 'all' ? 0 : Number(cupoProductFilter),
      });
      setCuposStatus(statusRes);
    } catch {
      // ignore if RPC not yet migrated
    } finally {
      setLoadingStatus(false);
    }
  };

  // Calcular techo jerárquico (Candado Jerárquico) visible en cliente para el nodo/producto/número elegido
  const ancestorCeiling = useMemo(() => {
    if (topeNodeId === 'global') return null;
    const targetId = Number(topeNodeId);
    const targetNode = nodes.find((n) => n.id === targetId);
    if (!targetNode || targetNode.role === 'superbanca') return null;

    const prodId = topeProductId === 'all' ? null : Number(topeProductId);
    const prod = prodId ? products.find((p) => p.id === prodId) : undefined;
    const rawNum = topeAnimalNumber.trim();
    const normNum = rawNum
      ? prod
        ? normalizePlayNumber(rawNum, prod.animal_set)
        : rawNum
      : null;

    // Ancestros estrictos en `nodes` + Global (null) + ancestros fuera de subtree visibles en `topes`
    const ancestorIds: (number | null)[] = [null];
    let cursorParent = targetNode.parent_id;
    const visited = new Set<number>();
    while (cursorParent && !visited.has(cursorParent)) {
      visited.add(cursorParent);
      ancestorIds.push(cursorParent);
      const pNode = nodes.find((n) => n.id === cursorParent);
      cursorParent = pNode?.parent_id ?? null;
    }
    // También incluir reglas de superiores que estén en `topes` (para banca/listero que no ven nodos arriba de ellos en `nodes`)
    const ownSubtreeIds = new Set(nodes.map((n) => n.id));
    for (const t of topes) {
      if (t.nodo_id !== null && !ownSubtreeIds.has(t.nodo_id) && !ancestorIds.includes(t.nodo_id)) {
        ancestorIds.push(t.nodo_id);
      }
    }

    let minCap: {amount: number; label: string} | null = null;
    for (const ancId of ancestorIds) {
      const candidates = topes.filter(
        (t) =>
          t.activo &&
          t.nodo_id === ancId &&
          (t.producto_id === null || (prodId !== null && t.producto_id === prodId)) &&
          (t.numero_animal === null || (normNum !== null && t.numero_animal === normNum))
      );
      if (candidates.length === 0) continue;
      candidates.sort((a, b) => {
        const pa = a.producto_id !== null ? 0 : 1;
        const pb = b.producto_id !== null ? 0 : 1;
        if (pa !== pb) return pa - pb;
        const na = a.numero_animal !== null ? 0 : 1;
        const nb = b.numero_animal !== null ? 0 : 1;
        if (na !== nb) return na - nb;
        return b.id - a.id;
      });
      const best = candidates[0];
      if (!minCap || best.monto_maximo < minCap.amount) {
        minCap = {
          amount: best.monto_maximo,
          label: best.nodo_nombre || 'Superbanca / Red Global',
        };
      }
    }
    return minCap;
  }, [topeNodeId, topeProductId, topeAnimalNumber, nodes, products, topes]);

  const handleSaveTope = async (e: React.FormEvent) => {
    e.preventDefault();
    setTopeError(null);
    setTopeSuccess(null);
    setTopeSaving(true);
    try {
      await api.upsertTope({
        nodo_id: topeNodeId === 'global' ? null : Number(topeNodeId),
        producto_id: topeProductId === 'all' ? null : Number(topeProductId),
        numero_animal: topeAnimalNumber.trim() || null,
        monto_maximo: Number(topeMaxAmount),
      });
      setTopeAnimalNumber('');
      setTopeSuccess('Cupo en cascada guardado correctamente.');
      await loadTopesAndStatus(true);
    } catch (err) {
      setTopeError(err instanceof Error ? err.message : 'No se pudo guardar el cupo.');
    } finally {
      setTopeSaving(false);
    }
  };

  const handleEditTope = (t: TopeJugada) => {
    setTopeNodeId(t.nodo_id === null ? 'global' : String(t.nodo_id));
    setTopeProductId(t.producto_id === null ? 'all' : String(t.producto_id));
    setTopeAnimalNumber(t.numero_animal ?? '');
    setTopeMaxAmount(String(t.monto_maximo));
    setTopeError(null);
    setTopeSuccess(null);
  };

  const handleDeleteTope = async (id: number) => {
    setTopeError(null);
    setTopeSuccess(null);
    try {
      await api.deleteTope(id);
      await loadTopesAndStatus(true);
    } catch (err) {
      setTopeError(err instanceof Error ? err.message : 'No se pudo eliminar el cupo.');
    }
  };

  const getStrictParentsForRole = (targetRole: Role) =>
    nodes.filter((n) => {
      if (n.active !== 1) return false;
      if (targetRole === 'banca') return n.role === 'superbanca';
      if (targetRole === 'listero') return n.role === 'banca';
      if (targetRole === 'agencia') return n.role === 'listero';
      return false;
    });

  const validParentsForRole = useMemo(() => {
    return nodes.filter((n) => {
      if (n.active !== 1) return false;
      if (role === 'banca') return n.role === 'superbanca';
      if (role === 'listero') return n.role === 'banca';
      if (role === 'agencia') return n.role === 'listero';
      return false;
    });
  }, [nodes, role]);

  const getClampedGameDefaultsForParent = (
    targetRole: Role,
    parentNode?: HierarchyNode | null
  ) => {
    const base = getDefaultGameTypeConfigForRole(
      targetRole === 'banca' || targetRole === 'listero' || targetRole === 'agencia'
        ? targetRole
        : 'agencia'
    );
    if (!parentNode) return base;
    const pComAni = parentNode.comision_animalitos ?? parentNode.commission_pct;
    const pCupoAni = parentNode.cupo_animalitos ?? parentNode.max_bet_limit;
    const pComTri = parentNode.comision_triples ?? parentNode.commission_pct;
    const pCupoTri = parentNode.cupo_triples ?? parentNode.max_bet_limit;
    return {
      comision_animalitos: String(Math.min(Number(base.comision_animalitos), pComAni)),
      cupo_animalitos: String(Math.max(1, Math.min(Number(base.cupo_animalitos), pCupoAni))),
      comision_triples: String(Math.min(Number(base.comision_triples), pComTri)),
      cupo_triples: String(Math.max(1, Math.min(Number(base.cupo_triples), pCupoTri))),
    };
  };

  const openModalWithRole = (targetRole: Role) => {
    setRole(targetRole);
    const defaultParents = getStrictParentsForRole(targetRole);
    const firstParent = defaultParents[0] ?? null;
    setParentId(firstParent?.id ?? 0);
    setCreateGameConfig(getClampedGameDefaultsForParent(targetRole, firstParent));
    setCreateFiscal(EMPTY_FISCAL_FORM);
    setError(null);
    setShowCreateModal(true);
  };

  const handleCreate = async (e: React.FormEvent) => {
    e.preventDefault();
    const validationError = validateGameTypeConfig(createGameConfig);
    if (validationError) {
      setError(validationError);
      return;
    }
    const comAni = Number(createGameConfig.comision_animalitos);
    const cupoAni = Number(createGameConfig.cupo_animalitos);
    const comTri = Number(createGameConfig.comision_triples);
    const cupoTri = Number(createGameConfig.cupo_triples);

    setError(null);
    setSubmitting(true);
    try {
      await api.createNode({
        name,
        role,
        parent_id: parentId,
        username,
        password,
        commission_pct: comAni,
        max_bet_limit: Math.max(cupoAni, cupoTri),
        comision_animalitos: comAni,
        cupo_animalitos: cupoAni,
        comision_triples: comTri,
        cupo_triples: cupoTri,
        razon_social: createFiscal.razon_social.trim() || null,
        rif: createFiscal.rif.trim() || null,
        direccion_fiscal: createFiscal.direccion_fiscal.trim() || null,
        telefono_contacto: createFiscal.telefono_contacto.trim() || null,
      });
      setShowCreateModal(false);
      setName('');
      setUsername('');
      setPassword('');
      setCreateFiscal(EMPTY_FISCAL_FORM);
      await Promise.all([onRefresh(), loadTopesAndStatus(true)]);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Error al crear el nivel.');
    } finally {
      setSubmitting(false);
    }
  };

  const openEditModal = (node: HierarchyNode) => {
    setEditNode(node);
    setEditName(node.name);
    setEditGameConfig({
      comision_animalitos: String(node.comision_animalitos ?? node.commission_pct),
      cupo_animalitos: String(node.cupo_animalitos ?? node.max_bet_limit),
      comision_triples: String(node.comision_triples ?? node.commission_pct),
      cupo_triples: String(node.cupo_triples ?? node.max_bet_limit),
    });
    setEditPassword('');
    setEditFiscal({
      razon_social: node.razon_social ?? '',
      rif: node.rif ?? '',
      direccion_fiscal: node.direccion_fiscal ?? '',
      telefono_contacto: node.telefono_contacto ?? '',
    });
    setEditError(null);
  };

  const handleSaveEditNode = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editNode) return;
    const validationError = validateGameTypeConfig(editGameConfig);
    if (validationError) {
      setEditError(validationError);
      return;
    }
    const comAni = Number(editGameConfig.comision_animalitos);
    const cupoAni = Number(editGameConfig.cupo_animalitos);
    const comTri = Number(editGameConfig.comision_triples);
    const cupoTri = Number(editGameConfig.cupo_triples);

    setEditError(null);
    setEditSaving(true);
    try {
      await api.updateNode(editNode.id, {
        name: editName.trim(),
        commission_pct: comAni,
        max_bet_limit: Math.max(cupoAni, cupoTri),
        comision_animalitos: comAni,
        cupo_animalitos: cupoAni,
        comision_triples: comTri,
        cupo_triples: cupoTri,
        password: editPassword.trim() ? editPassword : undefined,
        razon_social: editFiscal.razon_social.trim(),
        rif: editFiscal.rif.trim(),
        direccion_fiscal: editFiscal.direccion_fiscal.trim(),
        telefono_contacto: editFiscal.telefono_contacto.trim(),
      });
      setEditNode(null);
      await Promise.all([onRefresh(), loadTopesAndStatus(true)]);
    } catch (err) {
      setEditError(err instanceof Error ? err.message : 'No se pudo actualizar la cuenta.');
    } finally {
      setEditSaving(false);
    }
  };

  const handleToggleActive = async (node: HierarchyNode) => {
    await api.updateNode(node.id, {active: node.active !== 1});
    await onRefresh();
  };

  const [releasingId, setReleasingId] = useState<number | null>(null);
  const [stationMessage, setStationMessage] = useState<{type: 'ok' | 'err'; text: string} | null>(null);

  const canReleaseStation = (node: HierarchyNode): boolean => {
    if (node.role !== 'agencia') return false;
    if (currentUser.role === 'superbanca') return true;
    if (currentUser.role === 'banca') return belongsToNode(node.id, currentUser.id);
    if (currentUser.role === 'listero') return node.parent_id === currentUser.id;
    return false;
  };

  const handleReleaseStation = async (node: HierarchyNode) => {
    setStationMessage(null);
    setReleasingId(node.id);
    try {
      const res = await api.releaseStation(node.id);
      setStationMessage({
        type: 'ok',
        text: res.message || `Estación de "${node.name}" liberada. Ya puede vincularse a un nuevo equipo.`,
      });
      await onRefresh();
    } catch (err) {
      setStationMessage({
        type: 'err',
        text: err instanceof Error ? err.message : 'No se pudo liberar la estación.',
      });
    } finally {
      setReleasingId(null);
    }
  };

  const handleResetPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!resetNode || resetPasswordVal.length < 6) return;
    await api.updateNode(resetNode.id, {password: resetPasswordVal});
    setResetNode(null);
    setResetPasswordVal('');
  };

  const [tableBancaId, setTableBancaId] = useState<string>('all');
  const [tableListeroId, setTableListeroId] = useState<string>('all');
  const [tableSearch, setTableSearch] = useState<string>('');

  const belongsToNode = useCallback(
    (nodeId: number, parentRootId: number): boolean => {
      if (nodeId === parentRootId) return true;
      let curr = nodes.find((n) => n.id === nodeId)?.parent_id ?? null;
      const visited = new Set<number>();
      while (curr !== null && !visited.has(curr)) {
        if (curr === parentRootId) return true;
        visited.add(curr);
        curr = nodes.find((n) => n.id === curr)?.parent_id ?? null;
      }
      return false;
    },
    [nodes]
  );

  const counts = useMemo(() => {
    const scoped =
      currentUser.role === 'banca' || currentUser.role === 'listero'
        ? nodes.filter((n) => belongsToNode(n.id, currentUser.id))
        : nodes;
    return {
      superbanca: scoped.filter((n) => n.role === 'superbanca').length,
      banca: scoped.filter((n) => n.role === 'banca').length,
      listero: scoped.filter((n) => n.role === 'listero').length,
      agencia: scoped.filter((n) => n.role === 'agencia').length,
    };
  }, [nodes, currentUser.id, currentUser.role, belongsToNode]);

  const tableBancasOptions = useMemo(() => nodes.filter((n) => n.role === 'banca'), [nodes]);

  const tableListerosOptions = useMemo(() => {
    return nodes.filter((n) => {
      if (n.role !== 'listero') return false;
      if (tableBancaId === 'all') return true;
      return belongsToNode(n.id, Number(tableBancaId));
    });
  }, [nodes, tableBancaId]);

  const handleLevelFilterChange = useCallback(
    (nextLevel: HierarchyLevelFilter) => {
      if (nextLevel === 'SUPERBANCA') {
        setTableBancaId('all');
        setTableListeroId('all');
      } else if (nextLevel === 'BANCA') {
        setTableListeroId('all');
      }
      if (onLevelFilterChange) {
        onLevelFilterChange(nextLevel);
      } else {
        setInternalLevelFilter(nextLevel);
      }
    },
    [onLevelFilterChange]
  );

  const filteredNodes = useMemo(() => {
    const expectedRole =
      activeLevelFilter === 'ALL' ? null : LEVEL_FILTER_TO_ROLE[activeLevelFilter];
    const query = tableSearch.trim().toLowerCase();
    return nodes.filter((n) => {
      if (currentUser.role === 'banca' || currentUser.role === 'listero') {
        if (!belongsToNode(n.id, currentUser.id)) return false;
      }
      if (expectedRole && n.role !== expectedRole) return false;
      if (activeLevelFilter !== 'SUPERBANCA' && tableBancaId !== 'all') {
        if (!belongsToNode(n.id, Number(tableBancaId))) return false;
      }
      if (
        activeLevelFilter !== 'SUPERBANCA' &&
        activeLevelFilter !== 'BANCA' &&
        tableListeroId !== 'all'
      ) {
        if (!belongsToNode(n.id, Number(tableListeroId))) return false;
      }
      if (query) {
        const haystack = [n.name, n.code, n.username, n.razon_social ?? '']
          .join(' ')
          .toLowerCase();
        if (!haystack.includes(query)) return false;
      }
      return true;
    });
  }, [nodes, activeLevelFilter, tableBancaId, tableListeroId, tableSearch, currentUser]);

  const searchPlaceholder =
    activeLevelFilter === 'SUPERBANCA'
      ? 'Buscar superbanca por nombre, código o usuario...'
      : activeLevelFilter === 'BANCA'
      ? 'Buscar banca por nombre, código o usuario...'
      : activeLevelFilter === 'LISTERO'
      ? 'Buscar listero por nombre, código o usuario...'
      : activeLevelFilter === 'AGENCIA'
      ? 'Buscar agencia por nombre, código o usuario...'
      : 'Buscar por nombre, código o usuario...';

  const summaryCards = (
    [
      {
        role: 'superbanca',
        level: 'SUPERBANCA' as HierarchyLevelFilter,
        label: 'Superbanca',
        count: counts.superbanca,
        icon: Network,
        iconTone: 'text-rose-400/80',
      },
      {
        role: 'banca',
        level: 'BANCA' as HierarchyLevelFilter,
        label: 'Bancas',
        count: counts.banca,
        icon: Users,
        iconTone: 'text-slate-400',
      },
      {
        role: 'listero',
        level: 'LISTERO' as HierarchyLevelFilter,
        label: 'Listeros',
        count: counts.listero,
        icon: BarChart2,
        iconTone: 'text-slate-400',
      },
      {
        role: 'agencia',
        level: 'AGENCIA' as HierarchyLevelFilter,
        label: 'Agencias / Taquillas',
        count: counts.agencia,
        icon: BarChart2,
        iconTone: 'text-slate-400',
      },
    ] as const
  ).filter((item) => isLevelAllowedForRole(item.level, currentUser.role));

  const levelFilterTabs = (
    [
      {id: 'ALL', label: 'Toda la Red'},
      {id: 'SUPERBANCA', label: 'Superbancas'},
      {id: 'BANCA', label: 'Bancas'},
      {id: 'LISTERO', label: 'Listeros'},
      {id: 'AGENCIA', label: 'Agencias'},
    ] as const
  ).filter((tab) => isLevelAllowedForRole(tab.id, currentUser.role));

  const hierarchySubtitle =
    currentUser.role === 'listero'
      ? 'Listero → Agencias / Taquillas. Controla comisiones, topes de apuesta y reportes de tus taquillas.'
      : currentUser.role === 'banca'
      ? 'Banca → Listeros → Agencias / Taquillas. Cada nivel controla comisiones, topes de apuesta y acceso independiente a sus reportes.'
      : 'Superbanca → Bancas → Listeros → Agencias / Taquillas. Cada nivel controla comisiones, topes de apuesta y acceso independiente a sus reportes.';

  const summaryGridColsClass =
    summaryCards.length <= 2
      ? 'lg:grid-cols-2'
      : summaryCards.length === 3
      ? 'lg:grid-cols-3'
      : 'lg:grid-cols-4';

  return (
    <div className="space-y-6">
      <div className="space-y-4">
        <div>
          <h2 className="font-display text-2xl font-bold text-white">
            Estructura Jerárquica de Ventas
          </h2>
          <p className="mt-1 text-xs text-slate-300">{hierarchySubtitle}</p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          {allowedChildRoles.length > 0 &&
            permissions.act_crear_nodos &&
            allowedChildRoles.map((r) => (
              <button
                key={r}
                type="button"
                onClick={() => openModalWithRole(r)}
                className="btn-emerald inline-flex items-center gap-1.5 rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white transition-all whitespace-nowrap shrink-0"
              >
                <Plus className="h-3.5 w-3.5" />
                Nueva {r === 'listero' ? 'Cuenta Listero' : ROLE_LABELS[r].split(' ')[0]}
              </button>
            ))}
          {(currentUser.role === 'ROLE_MASTER_ADMIN' ||
            currentUser.role === 'superbanca' ||
            currentUser.role === 'banca') && (
            <button
              type="button"
              onClick={() =>
                setBancaProductosModalId(
                  currentUser.role === 'banca'
                    ? currentUser.id
                    : bancasOptions[0]?.id ?? null
                )
              }
              className="inline-flex items-center gap-1.5 rounded-lg border border-cyan-400/35 bg-cyan-500/15 px-4 py-2 text-xs font-semibold text-cyan-100 transition-colors hover:bg-cyan-500/25 whitespace-nowrap shrink-0"
            >
              <PackageCheck className="h-3.5 w-3.5" />
              Productos por Banca
            </button>
          )}
        </div>
      </div>

      {/* Summary strip filtered by role */}
      <div className={`grid grid-cols-2 gap-4 ${summaryGridColsClass}`}>
        {summaryCards.map((item) => {
          const Icon = item.icon;
          const isSelected = activeLevelFilter === item.level;
          return (
            <button
              key={item.role}
              type="button"
              onClick={() => handleLevelFilterChange(isSelected ? 'ALL' : item.level)}
              className={`kpi-glow rounded-xl border p-4 text-left transition-all ${
                isSelected
                  ? 'border-emerald-400/50 bg-emerald-500/10 ring-1 ring-emerald-400/30'
                  : 'border-white/10 hover:border-white/25'
              }`}
            >
              <div className="flex items-start justify-between gap-2">
                <div className="text-xs font-medium text-slate-300">{item.label}</div>
                <Icon className={`h-4 w-4 shrink-0 ${item.iconTone}`} />
              </div>
              <div className="mt-2 font-mono text-2xl font-bold text-white tabular-nums">
                {item.count}
              </div>
            </button>
          );
        })}
      </div>

      {/* Filter segmented bar & Cascading Table Dropdowns */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <div className="inline-flex flex-wrap items-center gap-1 rounded-lg border border-white/10 bg-[#141e28] p-1">
            {levelFilterTabs.map((tab) => (
              <button
                key={tab.id}
                type="button"
                onClick={() => handleLevelFilterChange(tab.id)}
                className={`rounded-md px-3.5 py-1.5 text-xs font-semibold transition-colors whitespace-nowrap ${
                  activeLevelFilter === tab.id
                    ? 'bg-[#283645] text-white shadow-xs'
                    : 'text-slate-400 hover:text-white'
                }`}
              >
                {tab.label}
              </button>
            ))}
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {currentUser.role !== 'banca' && currentUser.role !== 'listero' && (
              <select
                value={tableBancaId}
                onChange={(e) => {
                  setTableBancaId(e.target.value);
                  setTableListeroId('all');
                }}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="all">Todas las Bancas</option>
                {tableBancasOptions.map((b) => (
                  <option key={b.id} value={String(b.id)}>
                    Banca: {b.name} ({b.code})
                  </option>
                ))}
              </select>
            )}

            {currentUser.role !== 'listero' && (
              <select
                value={tableListeroId}
                onChange={(e) => setTableListeroId(e.target.value)}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
              >
                <option value="all">Todos los Listeros</option>
                {tableListerosOptions.map((l) => (
                  <option key={l.id} value={String(l.id)}>
                    Listero: {l.name} ({l.code})
                  </option>
                ))}
              </select>
            )}

            <div className="relative min-w-[230px] flex-1 sm:w-64 sm:flex-none">
              <Search className="pointer-events-none absolute top-1/2 left-2.5 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
              <input
                type="text"
                value={tableSearch}
                onChange={(e) => setTableSearch(e.target.value)}
                placeholder={searchPlaceholder}
                aria-label={searchPlaceholder}
                className="w-full rounded-lg border border-white/15 bg-[#0b131b] py-1.5 pr-7 pl-8 text-xs text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none"
              />
              {tableSearch && (
                <button
                  type="button"
                  onClick={() => setTableSearch('')}
                  aria-label="Limpiar búsqueda"
                  className="absolute top-1/2 right-2 -translate-y-1/2 rounded p-0.5 text-slate-400 hover:bg-white/10 hover:text-white"
                >
                  <X className="h-3 w-3" />
                </button>
              )}
            </div>
          </div>
        </div>

        <div className="text-xs text-slate-400 tabular-nums">
          Mostrando {filteredNodes.length} nodos activos/registrados
        </div>
      </div>

      {stationMessage && (
        <div
          className={`rounded-lg border px-3.5 py-2.5 text-xs font-medium ${
            stationMessage.type === 'ok'
              ? 'border-emerald-400/35 bg-emerald-500/15 text-emerald-200'
              : 'border-rose-500/35 bg-rose-500/15 text-rose-200'
          }`}
        >
          {stationMessage.text}
        </div>
      )}

      {/* Table */}
      <div className="glass-surface overflow-x-auto rounded-xl border border-white/10">
        <table className="w-full text-left text-sm">
          <thead className="border-b border-white/10 bg-white/[0.04] text-xs font-semibold text-slate-300">
            <tr>
              <th className="px-4 py-3.5">Código / Nombre</th>
              <th className="px-4 py-3.5">Nivel</th>
              <th className="px-4 py-3.5">Datos Fiscales</th>
              <th className="px-4 py-3.5">Superior Directo</th>
              <th className="px-4 py-3.5">Usuario</th>
              <th className="px-4 py-3.5 text-right">Comisión</th>
              <th className="px-4 py-3.5 text-right">Tope Jugada</th>
              <th className="px-4 py-3.5">Estación / Equipo</th>
              <th className="px-4 py-3.5">Estado</th>
              <th className="px-4 py-3.5 text-right">Acciones</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-white/[0.08]">
            {filteredNodes.length === 0 ? (
              <tr>
                <td colSpan={10} className="px-4 py-10 text-center text-sm text-slate-400">
                  <Users className="mx-auto mb-2 h-6 w-6 text-slate-500" />
                  {tableSearch.trim()
                    ? `No se encontraron coincidencias para "${tableSearch.trim()}" en este nivel.`
                    : 'No hay cuentas en este nivel todavía.'}
                </td>
              </tr>
            ) : (
              filteredNodes.map((node) => (
                <tr key={node.id} className="transition-colors hover:bg-white/[0.03]">
                  <td className="px-4 py-3.5">
                    <div className="font-semibold text-white">{node.name}</div>
                    <div className="font-mono text-xs text-slate-400">{node.code}</div>
                  </td>
                  <td className="px-4 py-3.5 text-xs font-medium text-slate-200">
                    {ROLE_LABELS[node.role]}
                  </td>
                  <td className="px-4 py-3.5 text-xs">
                    {node.razon_social || node.rif || node.telefono_contacto || node.direccion_fiscal ? (
                      <div className="space-y-0.5 max-w-[210px]">
                        {node.razon_social && (
                          <div className="truncate font-medium text-slate-200" title={node.razon_social}>
                            {node.razon_social}
                          </div>
                        )}
                        <div className="flex flex-wrap gap-x-2 font-mono text-[11px] text-slate-400">
                          {node.rif && <span>RIF: {node.rif}</span>}
                          {node.telefono_contacto && <span>{node.telefono_contacto}</span>}
                        </div>
                        {node.direccion_fiscal && (
                          <div className="truncate text-[11px] text-slate-500" title={node.direccion_fiscal}>
                            {node.direccion_fiscal}
                          </div>
                        )}
                      </div>
                    ) : (
                      <span className="text-slate-500">—</span>
                    )}
                  </td>
                  <td className="px-4 py-3.5 text-xs text-slate-300">
                    {node.parent_name || 'Raíz'}
                  </td>
                  <td className="px-4 py-3.5 font-mono text-xs text-slate-200">{node.username}</td>
                  <td className="px-4 py-3.5 text-right font-mono text-xs font-semibold text-slate-100 tabular-nums">
                    <div>
                      <span className="text-[10px] text-emerald-300">A: </span>
                      {(node.comision_animalitos ?? node.commission_pct).toFixed(1)}%
                    </div>
                    <div className="text-[11px] text-amber-200/90">
                      <span className="text-[10px] text-amber-300">T: </span>
                      {(node.comision_triples ?? node.commission_pct).toFixed(1)}%
                    </div>
                  </td>
                  <td className="px-4 py-3.5 text-right font-mono text-xs text-slate-200 tabular-nums">
                    <div>
                      <span className="text-[10px] text-emerald-300">A: </span>
                      Bs. {(node.cupo_animalitos ?? node.max_bet_limit).toLocaleString('es-VE')}
                    </div>
                    <div className="text-[11px] text-amber-200/90">
                      <span className="text-[10px] text-amber-300">T: </span>
                      Bs. {(node.cupo_triples ?? node.max_bet_limit).toLocaleString('es-VE')}
                    </div>
                  </td>
                  <td className="px-4 py-3.5 text-xs">
                    {node.role !== 'agencia' ? (
                      <span className="text-slate-500">—</span>
                    ) : node.device_id ? (
                      <div className="flex flex-col gap-0.5">
                        <span className="inline-flex w-fit items-center gap-1 rounded-md border border-amber-400/30 bg-amber-500/15 px-2 py-0.5 text-[11px] font-semibold text-amber-300">
                          <Lock className="h-3 w-3" />
                          Vinculada
                        </span>
                        <span className="font-mono text-[10px] text-slate-400" title={node.device_id}>
                          ID: {node.device_id.slice(0, 12)}...
                        </span>
                      </div>
                    ) : (
                      <span className="inline-flex items-center gap-1 rounded-md border border-white/10 bg-white/[0.04] px-2 py-0.5 text-[11px] text-slate-400">
                        Libre
                      </span>
                    )}
                  </td>
                  <td className="px-4 py-3.5 text-xs font-semibold">
                    {node.active === 1 ? (
                      <span className="inline-block rounded-md border border-emerald-400/30 bg-emerald-500/20 px-2.5 py-0.5 text-emerald-300">
                        Activo
                      </span>
                    ) : (
                      <span className="inline-block rounded-md border border-rose-400/30 bg-rose-500/15 px-2.5 py-0.5 text-rose-300">
                        Suspendido
                      </span>
                    )}
                  </td>
                  <td className="px-4 py-3.5 text-right">
                    {node.id !== currentUser.id && node.role !== 'superbanca' ? (
                      <div className="inline-flex items-center gap-2">
                        {node.role === 'banca' &&
                          (currentUser.role === 'ROLE_MASTER_ADMIN' ||
                            currentUser.role === 'superbanca') && (
                            <button
                              type="button"
                              onClick={() => setBancaProductosModalId(node.id)}
                              className="inline-flex items-center gap-1.5 rounded-md border border-cyan-400/35 bg-cyan-500/15 px-2.5 py-1 text-xs font-medium text-cyan-200 transition-colors hover:bg-cyan-500/25 whitespace-nowrap"
                            >
                              <PackageCheck className="h-3.5 w-3.5" />
                              Productos
                            </button>
                          )}
                        {permissions.act_liberar_estacion && canReleaseStation(node) && node.device_id && (
                          <button
                            type="button"
                            disabled={releasingId === node.id}
                            onClick={() => handleReleaseStation(node)}
                            className="inline-flex items-center gap-1.5 rounded-md border border-amber-400/35 bg-amber-500/15 px-2.5 py-1 text-xs font-medium text-amber-200 transition-colors hover:bg-amber-500/25 disabled:opacity-50 whitespace-nowrap"
                          >
                            <Unlock className="h-3.5 w-3.5" />
                            {releasingId === node.id ? 'Liberando...' : 'Liberar Estación'}
                          </button>
                        )}
                        <button
                          type="button"
                          onClick={() => openEditModal(node)}
                          className="inline-flex items-center gap-1.5 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs font-medium text-slate-200 transition-colors hover:bg-white/[0.12] hover:text-white whitespace-nowrap"
                        >
                          <Edit3 className="h-3.5 w-3.5" />
                          Editar
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            setResetNode(node);
                            setResetPasswordVal('');
                          }}
                          className="inline-flex items-center gap-1.5 rounded-md border border-white/15 bg-white/[0.06] px-2.5 py-1 text-xs font-medium text-slate-200 transition-colors hover:bg-white/[0.12] hover:text-white whitespace-nowrap"
                        >
                          <KeyRound className="h-3.5 w-3.5" />
                          Clave
                        </button>
                        {permissions.act_suspender_nodos && (
                          <button
                            type="button"
                            onClick={() => handleToggleActive(node)}
                            className={`inline-flex items-center gap-1.5 rounded-md border px-2.5 py-1 text-xs font-medium transition-colors whitespace-nowrap ${
                              node.active === 1
                                ? 'border-rose-400/35 bg-white/[0.05] text-slate-200 hover:bg-rose-500/15 hover:text-rose-200'
                                : 'border-emerald-400/35 bg-emerald-500/10 text-emerald-200 hover:bg-emerald-500/20'
                            }`}
                          >
                            <Power className="h-3.5 w-3.5" />
                            {node.active === 1 ? 'Suspender' : 'Reactivar'}
                          </button>
                        )}
                      </div>
                    ) : node.id === currentUser.id && currentUser.role === 'banca' ? (
                      <button
                        type="button"
                        onClick={() => setBancaProductosModalId(node.id)}
                        className="inline-flex items-center gap-1.5 rounded-md border border-cyan-400/35 bg-cyan-500/15 px-2.5 py-1 text-xs font-medium text-cyan-200 transition-colors hover:bg-cyan-500/25 whitespace-nowrap"
                      >
                        <PackageCheck className="h-3.5 w-3.5" />
                        Mis Productos
                      </button>
                    ) : (
                      <span className="text-xs text-slate-400">Sesión actual</span>
                    )}
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>

      {/* Estructura Corporativa de Productos y Cupos en Cascada */}
      {currentUser.role !== 'agencia' && (permissions.act_config_corporativa || permissions.act_monitor_cupos) && (
        <div className="glass-surface space-y-6 rounded-xl border border-white/10 p-5">
          {permissions.act_config_corporativa && (
            <>
              <div className="flex flex-wrap items-start justify-between gap-3 border-b border-white/10 pb-4">
            <div>
              <div className="flex items-center gap-2">
                <ShieldAlert className="h-4 w-4 text-emerald-400" />
                <h3 className="font-display text-base font-bold text-white">
                  Configuración Corporativa y Cupos por Productos en Cascada
                </h3>
              </div>
              <p className="mt-1 text-xs text-slate-400">
                Estructura corporativa para Superbanca, Bancas, Listeros y Agencias: porcentaje de comisión/venta, participación de ganancias, límites mínimos, máximos (cupos), tiempos y terminales por producto y moneda.
              </p>
            </div>
            <div className="flex flex-wrap items-center gap-2.5">
              <span className="inline-flex items-center gap-1.5 rounded-md border border-emerald-400/25 bg-emerald-500/10 px-2.5 py-1 text-[11px] font-semibold text-emerald-300">
                <Lock className="h-3 w-3" />
                Candado Jerárquico Activo
              </span>

              {/* Selector 1: Banca */}
              {(canSelectBancaRoot || currentUser.role === 'banca') && (
                <div className="flex items-center gap-1">
                  <span className="text-[11px] font-semibold text-slate-300">Banca:</span>
                  <select
                    value={currentUser.role === 'banca' ? String(currentUser.id) : bancaFilterId}
                    disabled={currentUser.role === 'banca'}
                    onChange={(e) => {
                      setBancaFilterId(e.target.value);
                      setListeroFilterId('all');
                      setAgenciaFilterId('all');
                      setTopeError(null);
                      setTopeSuccess(null);
                    }}
                    className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 text-xs text-white focus:border-emerald-400 focus:outline-none disabled:opacity-80"
                  >
                    {canSelectGlobal && (
                      <option value="all">Todas (Global)</option>
                    )}
                    {!canSelectGlobal && currentUser.role === 'superbanca' && (
                      <option value="all">Mi Superbanca ({currentUser.name})</option>
                    )}
                    {bancasOptions.map((b) => (
                      <option key={b.id} value={String(b.id)}>
                        {b.name} ({b.code})
                      </option>
                    ))}
                  </select>
                </div>
              )}

              {/* Selector 2: Listero */}
              {(canSelectBancaRoot || currentUser.role === 'banca' || currentUser.role === 'listero') && (
                <div className="flex items-center gap-1">
                  <span className="text-[11px] font-semibold text-slate-300">Listero:</span>
                  <select
                    value={currentUser.role === 'listero' ? String(currentUser.id) : listeroFilterId}
                    disabled={currentUser.role === 'listero'}
                    onChange={(e) => {
                      setListeroFilterId(e.target.value);
                      setAgenciaFilterId('all');
                      setTopeError(null);
                      setTopeSuccess(null);
                    }}
                    className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 text-xs text-white focus:border-emerald-400 focus:outline-none disabled:opacity-80"
                  >
                    {currentUser.role !== 'listero' && (
                      <option value="all">Todos los Listeros</option>
                    )}
                    {listerosOptions.map((l) => (
                      <option key={l.id} value={String(l.id)}>
                        {l.name} ({l.code})
                      </option>
                    ))}
                  </select>
                </div>
              )}

              {/* Selector 3: Agencia */}
              <div className="flex items-center gap-1">
                <span className="text-[11px] font-semibold text-slate-300">Agencia:</span>
                <select
                  value={agenciaFilterId}
                  onChange={(e) => {
                    setAgenciaFilterId(e.target.value);
                    setTopeError(null);
                    setTopeSuccess(null);
                  }}
                  className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1 text-xs text-white focus:border-emerald-400 focus:outline-none"
                >
                  <option value="all">Todas las Agencias</option>
                  {agenciasOptions.map((a) => (
                    <option key={a.id} value={String(a.id)}>
                      {a.name} ({a.code})
                    </option>
                  ))}
                </select>
              </div>
            </div>
          </div>

          {/* Indicador del alcance jerárquico activo */}
          <div className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-emerald-400/20 bg-emerald-500/[0.06] px-3.5 py-2 text-xs">
            <div className="flex flex-wrap items-center gap-2">
              <span className="font-semibold text-emerald-300">Nivel seleccionado:</span>
              <span className="font-bold text-white">{targetScopeInfo.level}</span>
              <span className="text-slate-400">—</span>
              <span className="text-slate-200">{targetScopeInfo.name}</span>
            </div>
            <span className="text-[11px] text-slate-400">
              {corpNodeId === 'global'
                ? 'Define el techo máximo de cupos, % comisión y participación para toda la red.'
                : 'Los valores no personalizados se heredan automáticamente del nivel superior.'}
            </span>
          </div>

          {/* Configuración Rápida (Quick Configuration Banner) */}
          <form onSubmit={handleApplyQuickConfig} className="rounded-xl border border-white/15 bg-white/[0.03] p-4 space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="font-display text-xs font-bold text-emerald-300 uppercase tracking-wider">
                Configuración Rápida Masiva
              </span>
              <span className="text-[11px] text-slate-300">
                Destino: <strong className="text-white">{targetScopeInfo.level} · {targetScopeInfo.name}</strong> ({filteredCorpProducts.length} productos visibles)
              </span>
            </div>
            <div className="grid grid-cols-2 gap-3 sm:grid-cols-5 lg:grid-cols-10">
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Porcentaje</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickPorcentaje}
                  onChange={(e) => setQuickPorcentaje(e.target.value)}
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Participa %</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickParticipa}
                  onChange={(e) => setQuickParticipa(e.target.value)}
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Lím. Mínimo</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickMin}
                  onChange={(e) => setQuickMin(e.target.value)}
                  placeholder="0"
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Venta Fracc.</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickFraccion}
                  onChange={(e) => setQuickFraccion(e.target.value)}
                  placeholder="0"
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Límite Máximo</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickMax}
                  onChange={(e) => setQuickMax(e.target.value)}
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 font-mono text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Lím. Tiempo</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickTiempo}
                  onChange={(e) => setQuickTiempo(e.target.value)}
                  placeholder="0"
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Lím. Final</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickFinal}
                  onChange={(e) => setQuickFinal(e.target.value)}
                  placeholder="0"
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Lím. Terminal</label>
                <input
                  type="number"
                  step="0.01"
                  value={quickTerminal}
                  onChange={(e) => setQuickTerminal(e.target.value)}
                  placeholder="0"
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                />
              </div>
              <div>
                <label className="block text-[11px] font-semibold text-slate-300">Moneda</label>
                <select
                  value={quickMoneda}
                  onChange={(e) => setQuickMoneda(e.target.value)}
                  className="mt-1 w-full rounded border border-white/15 bg-[#0b131b] px-2 py-1 text-xs text-white"
                >
                  <option value="TODAS">TODAS</option>
                  <option value="BOLIVARES">BOLÍVARES</option>
                  <option value="DOLARES">DÓLARES</option>
                </select>
              </div>
              <div className="flex items-end">
                <button
                  type="submit"
                  disabled={topeSaving}
                  className="btn-emerald w-full shrink-0 rounded border border-emerald-400/30 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-60 whitespace-nowrap"
                >
                  {topeSaving ? 'Aplicando...' : 'Aplicar'}
                </button>
              </div>
            </div>
            {!targetScopeInfo.isLeaf && (
              <label className="flex items-center gap-2 pt-1 text-[11px] text-slate-300 select-none cursor-pointer">
                <input
                  type="checkbox"
                  checked={quickCascadeChildren}
                  onChange={(e) => setQuickCascadeChildren(e.target.checked)}
                  className="h-3.5 w-3.5 rounded border-white/25 bg-[#0b131b] text-emerald-500 focus:ring-emerald-400"
                />
                <span>
                  Propagar y sobrescribir también en nodos subordinados con configuración propia dentro de esta rama (si se deja desmarcado, solo se actualiza este nivel y se ajustan topes superiores al candado).
                </span>
              </label>
            )}
          </form>

          {topeError && (
            <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-3 py-2 text-xs text-rose-200">
              {topeError}
            </div>
          )}
          {topeSuccess && (
            <div className="rounded-lg border border-emerald-500/35 bg-emerald-500/15 px-3 py-2 text-xs text-emerald-200">
              {topeSuccess}
            </div>
          )}

          {/* Filtros de la tabla + Botón Guardar Cambios general */}
          <div className="flex flex-wrap items-center justify-between gap-3 pt-2">
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs font-semibold text-slate-300">Moneda:</span>
              <select
                value={corpMonedaFilter}
                onChange={(e) => setCorpMonedaFilter(e.target.value)}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1 text-xs text-white focus:outline-none"
              >
                <option value="TODAS">TODAS</option>
                <option value="BOLIVARES">BOLÍVARES</option>
                <option value="DOLARES">DÓLARES</option>
              </select>
              <span className="ml-2 text-xs font-semibold text-slate-300">Tipo Juego:</span>
              <select
                value={corpTipoJuegoFilter}
                onChange={(e) => setCorpTipoJuegoFilter(e.target.value)}
                className="rounded-lg border border-white/15 bg-[#0b131b] px-3 py-1 text-xs text-white focus:outline-none"
              >
                <option value="TODOS">TODOS</option>
                <option value="ANIMAL">ANIMALITOS</option>
                <option value="TRIPLE">TRIPLES</option>
                <option value="TRIPLETAS">TRIPLETAS</option>
                <option value="TERMINALES">TERMINALES</option>
              </select>
              <span className="ml-2 text-xs text-slate-400 tabular-nums">
                Mostrando {filteredCorpProducts.length} loterías activas
              </span>
            </div>

            <div className="flex items-center gap-2">
              {dirtyRowEntries.length > 0 && (
                <button
                  type="button"
                  disabled={topeSaving}
                  onClick={handleDiscardDirtyRows}
                  className="inline-flex shrink-0 items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.05] px-3 py-1.5 text-xs font-semibold text-slate-300 hover:bg-white/[0.1] hover:text-white whitespace-nowrap disabled:opacity-60"
                >
                  Descartar
                </button>
              )}
              <button
                type="button"
                disabled={topeSaving || dirtyRowEntries.length === 0}
                onClick={handleBatchSaveDirtyRows}
                className={`inline-flex shrink-0 items-center gap-1.5 rounded-lg border px-3.5 py-1.5 text-xs font-semibold whitespace-nowrap transition-colors ${
                  dirtyRowEntries.length > 0
                    ? 'btn-emerald border-emerald-400/40 text-white shadow-sm'
                    : 'border-white/10 bg-white/[0.04] text-slate-500 cursor-not-allowed'
                } disabled:opacity-60`}
              >
                <Save className="h-3.5 w-3.5" />
                {topeSaving
                  ? 'Guardando...'
                  : dirtyRowEntries.length > 0
                  ? `Guardar Cambios (${dirtyRowEntries.length})`
                  : 'Guardar Cambios'}
              </button>
            </div>
          </div>

          {/* Tabla de Productos Corporativa */}
          <div className="overflow-x-auto rounded-lg border border-white/10">
            <table className="w-full text-left text-xs">
              <thead className="border-b border-white/10 bg-white/[0.04] text-slate-300">
                <tr>
                  <th className="px-3.5 py-3">Producto / Lotería</th>
                  <th className="px-3.5 py-3">Moneda</th>
                  <th className="px-3.5 py-3">Porcentaje</th>
                  <th className="px-3.5 py-3">Participa</th>
                  <th className="px-3.5 py-3">Límite Mínimo</th>
                  <th className="px-3.5 py-3">Venta Fracción</th>
                  <th className="px-3.5 py-3">Límite Máximo</th>
                  <th className="px-3.5 py-3">Límite Tiempo</th>
                  <th className="px-3.5 py-3">Límite Final</th>
                  <th className="px-3.5 py-3">Límite Terminal</th>
                  <th className="px-3.5 py-3 text-right">Opciones</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-white/[0.06]">
                {filteredCorpProducts.flatMap((p) => {
                  const isTriple = isTripleProduct(p);
                  const isTripleta = isTripletaProduct(p);
                  const isTerminal = isTerminalProduct(p);
                  const gameCode = getProductGameTypeCode(p);
                  const monedas =
                    corpMonedaFilter === 'TODAS' ? ['BOLIVARES', 'DOLARES'] : [corpMonedaFilter];
                  return monedas.map((moneda) => {
                    const key = `${corpNodeId}-${p.id}-${moneda}`;
                    const vals = rowInputs[key] || {
                      porcentaje: '18',
                      participa: '35',
                      limite_minimo: '',
                      venta_fraccion: '',
                      monto_maximo: String(p.max_bet || 500000),
                      limite_tiempo: '',
                      limite_final: '',
                      limite_terminal: '',
                    };
                    const meta = rowMetaMap[key];
                    const dirty = isRowDirty(key);
                    const pctVal = Number(vals.porcentaje) || 0;
                    const partVal = Number(vals.participa) || 0;
                    const maxVal = Number(vals.monto_maximo) || 0;
                    const hasCandadoIssue =
                      pctVal + partVal > 100 ||
                      (meta?.maxCap !== null && meta?.maxCap !== undefined && maxVal > meta.maxCap) ||
                      (meta?.pctCap !== null && meta?.pctCap !== undefined && pctVal > meta.pctCap) ||
                      (meta?.partCap !== null && meta?.partCap !== undefined && partVal > meta.partCap) ||
                      (meta?.sumCap !== null && meta?.sumCap !== undefined && pctVal + partVal > meta.sumCap);

                    const inputBorderClass = hasCandadoIssue
                      ? 'border-rose-400/70'
                      : dirty
                      ? 'border-amber-400/70'
                      : 'border-white/15';

                    return (
                      <tr
                        key={`${p.id}-${moneda}`}
                        className={
                          hasCandadoIssue
                            ? 'bg-rose-500/[0.06]'
                            : dirty
                            ? 'bg-amber-500/[0.05]'
                            : 'hover:bg-white/[0.02]'
                        }
                      >
                        <td className="px-3.5 py-3 font-medium text-white">
                          <div className="flex items-center gap-1.5">
                            <span
                              className={`rounded px-1.5 py-0.5 text-[10px] font-bold ${
                                isTripleta
                                  ? 'bg-indigo-500/20 text-indigo-300'
                                  : isTriple
                                  ? 'bg-amber-500/20 text-amber-300'
                                  : isTerminal
                                  ? 'bg-sky-500/20 text-sky-300'
                                  : 'bg-emerald-500/15 text-emerald-300'
                              }`}
                            >
                              {isTripleta
                                ? 'TRIPLETA'
                                : isTriple
                                ? 'TRIPLE'
                                : isTerminal
                                ? 'TERMINAL'
                                : gameCode === 'ANIMALITOS'
                                ? 'ANIMAL'
                                : gameCode}
                            </span>
                            <span>{p.name}</span>
                          </div>
                          <div className="mt-0.5 flex flex-wrap items-center gap-1.5 text-[10px]">
                            <span className="font-mono text-slate-400">{p.code}</span>
                            <span className="text-slate-600">·</span>
                            {dirty ? (
                              <span className="font-semibold text-amber-300">Sin guardar</span>
                            ) : meta?.source === 'custom' ? (
                              <span className="font-semibold text-emerald-300">Personalizado</span>
                            ) : meta?.source === 'inherited' ? (
                              <span className="text-sky-300">
                                Heredado ({meta.inheritedFrom})
                              </span>
                            ) : (
                              <span className="text-slate-400">Base por defecto</span>
                            )}
                            {meta && (meta.maxCap !== null || meta.sumCap !== null) && (
                              <span className="text-slate-500">
                                · Tope: {meta.maxCap !== null ? meta.maxCap : '∞'} / Margen ≤{' '}
                                {meta.sumCap !== null ? `${meta.sumCap}%` : '100%'}
                              </span>
                            )}
                          </div>
                        </td>
                        <td className="px-3.5 py-3 font-semibold text-slate-200">
                          {moneda === 'BOLIVARES' ? 'BOLÍVARES' : 'DÓLARES'}
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.porcentaje}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, porcentaje: e.target.value},
                              })
                            }
                            className={`w-20 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 text-xs text-white`}
                          />
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.participa}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, participa: e.target.value},
                              })
                            }
                            className={`w-20 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 text-xs text-white`}
                          />
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.limite_minimo}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, limite_minimo: e.target.value},
                              })
                            }
                            placeholder="0"
                            className={`w-24 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 text-xs text-white`}
                          />
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.venta_fraccion}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, venta_fraccion: e.target.value},
                              })
                            }
                            placeholder="0"
                            className={`w-24 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 text-xs text-white`}
                          />
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.monto_maximo}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, monto_maximo: e.target.value},
                              })
                            }
                            className={`w-28 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 font-mono text-xs text-white font-semibold`}
                          />
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.limite_tiempo}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, limite_tiempo: e.target.value},
                              })
                            }
                            placeholder="0"
                            className={`w-24 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 text-xs text-white`}
                          />
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.limite_final}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, limite_final: e.target.value},
                              })
                            }
                            placeholder="0"
                            className={`w-24 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 text-xs text-white`}
                          />
                        </td>
                        <td className="px-3.5 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={vals.limite_terminal}
                            onChange={(e) =>
                              setRowInputs({
                                ...rowInputs,
                                [key]: {...vals, limite_terminal: e.target.value},
                              })
                            }
                            placeholder="0"
                            className={`w-24 rounded border ${inputBorderClass} bg-[#0b131b] px-2 py-1 text-xs text-white`}
                          />
                        </td>
                        <td className="px-3.5 py-3 text-right">
                          <div className="inline-flex items-center gap-1.5">
                            <button
                              type="button"
                              disabled={topeSaving}
                              onClick={() => handleSaveProductCorp(p.id, moneda)}
                              className={`inline-flex shrink-0 items-center gap-1 rounded px-2.5 py-1 text-xs font-semibold text-white whitespace-nowrap disabled:opacity-60 ${
                                dirty
                                  ? 'border border-amber-400/50 bg-amber-600/80 hover:bg-amber-600'
                                  : 'btn-emerald'
                              }`}
                            >
                              Aplicar
                            </button>
                            {meta?.source === 'custom' && meta.topeId && corpNodeId !== 'global' && (
                              <button
                                type="button"
                                disabled={topeSaving}
                                title="Eliminar personalización y heredar del nivel superior"
                                onClick={() => handleResetRowToInherited(meta.topeId!)}
                                className="inline-flex shrink-0 items-center rounded border border-white/15 bg-white/[0.05] p-1 text-slate-300 hover:bg-white/[0.12] hover:text-white disabled:opacity-50"
                              >
                                <RotateCcw className="h-3.5 w-3.5" />
                              </button>
                            )}
                          </div>
                        </td>
                      </tr>
                    );
                  });
                })}
              </tbody>
            </table>
          </div>
            </>
          )}

          {/* Monitor en vivo de números más jugados hoy en tu rama */}
          {permissions.act_monitor_cupos && currentUser.role === 'ROLE_MASTER_ADMIN' && (
            <div className="space-y-3 border-t border-white/10 pt-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div className="flex items-center gap-2">
                <Activity className="h-4 w-4 text-sky-400" />
                <h4 className="text-sm font-bold text-white">
                  Consumo en Vivo por Número y Sorteo
                </h4>
              </div>
              <div className="flex flex-wrap items-center gap-2">
                <input
                  type="date"
                  value={cupoDate}
                  onChange={(e) => setCupoDate(e.target.value)}
                  className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
                />
                <select
                  value={cupoProductFilter}
                  onChange={(e) => setCupoProductFilter(e.target.value)}
                  className="rounded-lg border border-white/15 bg-[#0b131b] px-2.5 py-1.5 text-xs text-white focus:border-emerald-400 focus:outline-none"
                >
                  <option value="all">Todos los productos</option>
                  {products.map((p) => (
                    <option key={p.id} value={String(p.id)}>
                      {p.name} ({p.code})
                    </option>
                  ))}
                </select>
                <button
                  type="button"
                  onClick={refreshStatusOnly}
                  disabled={loadingStatus}
                  className="inline-flex items-center gap-1.5 rounded-lg border border-white/15 bg-white/[0.06] px-2.5 py-1.5 text-xs font-semibold text-slate-200 hover:bg-white/[0.12] disabled:opacity-60"
                >
                  <RefreshCw className={`h-3.5 w-3.5 ${loadingStatus ? 'animate-spin' : ''}`} />
                  Actualizar
                </button>
              </div>
            </div>

            {!cuposStatus || cuposStatus.hot_plays.length === 0 ? (
              <div className="rounded-lg border border-white/10 bg-white/[0.02] px-4 py-5 text-center text-xs text-slate-400">
                No hay apuestas registradas en tu red para la fecha seleccionada ({cupoDate}).
              </div>
            ) : (
              <div className="overflow-x-auto rounded-lg border border-white/10">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-white/10 bg-white/[0.03] text-slate-300">
                    <tr>
                      <th className="px-3.5 py-2">Producto</th>
                      <th className="px-3.5 py-2">Sorteo</th>
                      <th className="px-3.5 py-2">Jugada</th>
                      <th className="px-3.5 py-2 text-right">Vendido en Red</th>
                      <th className="px-3.5 py-2 text-right">Cupo Tu Nivel</th>
                      <th className="px-3.5 py-2 text-right">Disponible</th>
                      <th className="px-3.5 py-2">Saturación</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-white/[0.06]">
                    {cuposStatus.hot_plays.map((hp) => {
                      const barCls =
                        hp.porcentaje >= 90
                          ? 'bg-rose-500'
                          : hp.porcentaje >= 65
                          ? 'bg-amber-400'
                          : 'bg-emerald-400';
                      return (
                        <tr
                          key={`${hp.producto_id}-${hp.hora_sorteo}-${hp.numero_animal}`}
                          className="hover:bg-white/[0.02]"
                        >
                          <td className="px-3.5 py-2 font-medium text-white">
                            {hp.producto_nombre}{' '}
                            <span className="font-mono text-[11px] text-slate-400">
                              ({hp.producto_codigo})
                            </span>
                          </td>
                          <td className="px-3.5 py-2 text-slate-300">
                            {formatDrawTime12h(hp.hora_sorteo)}
                          </td>
                          <td className="px-3.5 py-2 font-mono text-emerald-300">
                            #{hp.numero_animal}{' '}
                            <span className="font-sans text-slate-300">{hp.nombre_animal}</span>
                          </td>
                          <td className="px-3.5 py-2 text-right font-mono text-white tabular-nums">
                            Bs. {hp.vendido_red.toLocaleString('es-VE')}
                          </td>
                          <td className="px-3.5 py-2 text-right font-mono text-slate-300 tabular-nums">
                            Bs. {hp.cupo_mi_nivel.toLocaleString('es-VE')}
                          </td>
                          <td className="px-3.5 py-2 text-right font-mono font-semibold text-emerald-300 tabular-nums">
                            Bs. {hp.disponible.toLocaleString('es-VE')}
                          </td>
                          <td className="px-3.5 py-2 min-w-[130px]">
                            <div className="flex items-center gap-2">
                              <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-white/10">
                                <div
                                  className={`h-full ${barCls}`}
                                  style={{width: `${Math.min(100, hp.porcentaje)}%`}}
                                />
                              </div>
                              <span className="w-10 text-right font-mono text-[11px] text-slate-300 tabular-nums">
                                {hp.porcentaje.toFixed(0)}%
                              </span>
                            </div>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
            </div>
          )}
        </div>
      )}

      {/* Create Node Modal */}
      {showCreateModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/70 p-4 backdrop-blur-xs">
          <div className="glass-surface my-auto w-full max-w-xl rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 pb-3">
              <h3 className="font-display text-lg font-bold text-white">
                Registrar {ROLE_LABELS[role]}
              </h3>
              <button
                type="button"
                onClick={() => setShowCreateModal(false)}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <form onSubmit={handleCreate} className="mt-4 space-y-4">
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Nivel</label>
                  <select
                    value={role}
                    onChange={(e) => {
                      const nextRole = e.target.value as Role;
                      setRole(nextRole);
                      const nextParents = getStrictParentsForRole(nextRole);
                      const firstParent = nextParents[0] ?? null;
                      setParentId(firstParent?.id ?? 0);
                      setCreateGameConfig(
                        getClampedGameDefaultsForParent(nextRole, firstParent)
                      );
                      setError(null);
                    }}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                  >
                    {allowedChildRoles.map((r) => (
                      <option key={r} value={r}>
                        {ROLE_LABELS[r]}
                      </option>
                    ))}
                  </select>
                </div>

                <div>
                  <label className="block text-xs font-semibold text-slate-300">
                    Depende de (
                    {role === 'banca'
                      ? 'Superbanca'
                      : role === 'listero'
                      ? 'Banca'
                      : 'Listero'}
                    )
                  </label>
                  <select
                    value={parentId}
                    disabled={validParentsForRole.length === 0}
                    onChange={(e) => {
                      const nextParentId = Number(e.target.value);
                      setParentId(nextParentId);
                      const nextParent =
                        validParentsForRole.find((p) => p.id === nextParentId) ?? null;
                      setCreateGameConfig(
                        getClampedGameDefaultsForParent(role, nextParent)
                      );
                    }}
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25 disabled:bg-white/[0.04] disabled:text-slate-500"
                  >
                    {validParentsForRole.length === 0 ? (
                      <option value={0}>
                        {role === 'listero'
                          ? 'Crea primero una Banca activa'
                          : role === 'agencia'
                          ? 'Crea primero un Listero activo'
                          : 'Sin Superbanca disponible'}
                      </option>
                    ) : (
                      validParentsForRole.map((p) => (
                        <option key={p.id} value={p.id}>
                          {p.name} ({p.code})
                        </option>
                      ))
                    )}
                  </select>
                </div>
              </div>

              <div>
                <label className="block text-xs font-semibold text-slate-300">
                  Nombre comercial / Taquilla
                </label>
                <input
                  type="text"
                  required
                  value={name}
                  onChange={(e) => setName(e.target.value)}
                  placeholder="Ej. Taquilla 02 - Mercado"
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                />
              </div>

              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <div>
                  <label className="block text-xs font-semibold text-slate-300">
                    Usuario de acceso
                  </label>
                  <input
                    type="text"
                    required
                    value={username}
                    onChange={(e) => setUsername(e.target.value.toLowerCase())}
                    placeholder="Ej. taquilla02"
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 font-mono text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                  />
                </div>
                <div>
                  <label className="block text-xs font-semibold text-slate-300">Contraseña</label>
                  <input
                    type="password"
                    required
                    minLength={6}
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder="Mínimo 6 caracteres"
                    className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                  />
                </div>
              </div>

              <GameTypeConfigSection value={createGameConfig} onChange={setCreateGameConfig} />

              <FiscalDataAccordion value={createFiscal} onChange={setCreateFiscal} />

              {error && (
                <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-3 py-2 text-xs font-medium text-rose-200">
                  {error}
                </div>
              )}

              <div className="flex justify-end gap-3 border-t border-white/10 pt-4">
                <button
                  type="button"
                  onClick={() => setShowCreateModal(false)}
                  className="rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12]"
                >
                  Cancelar
                </button>
                <button
                  type="submit"
                  disabled={submitting || validParentsForRole.length === 0}
                  className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:cursor-not-allowed disabled:opacity-60"
                >
                  {submitting ? 'Registrando...' : 'Crear Cuenta'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Edit Node Modal */}
      {editNode && (
        <div className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/70 p-4 backdrop-blur-xs">
          <div className="glass-surface my-auto w-full max-w-xl rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <div className="flex items-center justify-between border-b border-white/10 pb-3">
              <div>
                <h3 className="font-display text-lg font-bold text-white">
                  Editar {ROLE_LABELS[editNode.role]}
                </h3>
                <p className="text-xs text-slate-400">
                  {editNode.code} · Usuario:{' '}
                  <span className="font-mono text-slate-200">{editNode.username}</span>
                </p>
              </div>
              <button
                type="button"
                onClick={() => setEditNode(null)}
                className="rounded-lg p-1 text-slate-400 hover:bg-white/10 hover:text-white"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <form onSubmit={handleSaveEditNode} className="mt-4 space-y-4">
              <div>
                <label className="block text-xs font-semibold text-slate-300">
                  Nombre comercial
                </label>
                <input
                  type="text"
                  required
                  value={editName}
                  onChange={(e) => setEditName(e.target.value)}
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                />
              </div>

              <GameTypeConfigSection value={editGameConfig} onChange={setEditGameConfig} />

              <div>
                <label className="block text-xs font-semibold text-slate-300">
                  Nueva contraseña (opcional)
                </label>
                <input
                  type="password"
                  minLength={6}
                  autoComplete="new-password"
                  value={editPassword}
                  onChange={(e) => setEditPassword(e.target.value)}
                  placeholder="Dejar en blanco para mantener la actual"
                  className="mt-1 w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
                />
              </div>

              <FiscalDataAccordion value={editFiscal} onChange={setEditFiscal} />

              {editError && (
                <div className="rounded-lg border border-rose-500/35 bg-rose-500/15 px-3 py-2 text-xs font-medium text-rose-200">
                  {editError}
                </div>
              )}

              <div className="flex justify-end gap-3 border-t border-white/10 pt-4">
                <button
                  type="button"
                  onClick={() => setEditNode(null)}
                  className="rounded-lg border border-white/15 bg-white/[0.06] px-4 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12]"
                >
                  Cancelar
                </button>
                <button
                  type="submit"
                  disabled={editSaving}
                  className="btn-emerald rounded-lg border border-emerald-400/30 px-4 py-2 text-xs font-semibold text-white disabled:cursor-not-allowed disabled:opacity-60"
                >
                  {editSaving ? 'Guardando...' : 'Guardar Cambios'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Password Reset Modal */}
      {resetNode && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-xs">
          <div className="glass-surface w-full max-w-sm rounded-xl border border-white/15 p-6 text-slate-100 shadow-2xl">
            <h3 className="font-display text-base font-bold text-white">
              Cambiar Clave · {resetNode.name}
            </h3>
            <p className="mt-1 text-xs text-slate-400">
              Usuario: <span className="font-mono text-slate-200">{resetNode.username}</span>
            </p>
            <form onSubmit={handleResetPassword} className="mt-4 space-y-4">
              <input
                type="password"
                required
                minLength={6}
                value={resetPasswordVal}
                onChange={(e) => setResetPasswordVal(e.target.value)}
                placeholder="Nueva contraseña (mín. 6 caracteres)"
                className="w-full rounded-lg border border-white/15 bg-[#0b131b] px-3 py-2 text-sm text-white placeholder:text-slate-500 focus:border-emerald-400 focus:outline-none focus:ring-2 focus:ring-emerald-400/25"
              />
              <div className="flex justify-end gap-2">
                <button
                  type="button"
                  onClick={() => setResetNode(null)}
                  className="rounded-lg border border-white/15 bg-white/[0.06] px-3.5 py-2 text-xs font-semibold text-slate-200 hover:bg-white/[0.12]"
                >
                  Cancelar
                </button>
                <button
                  type="submit"
                  className="btn-emerald rounded-lg border border-emerald-400/30 px-3.5 py-2 text-xs font-semibold text-white"
                >
                  Actualizar Clave
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {bancaProductosModalId !== undefined && (
        <BancaProductosModule
          initialBancaId={bancaProductosModalId}
          hideBancaSelector={currentUser.role === 'banca'}
          onClose={() => setBancaProductosModalId(undefined)}
          onSaved={onRefresh}
        />
      )}
    </div>
  );
};
